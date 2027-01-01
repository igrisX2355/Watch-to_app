use super::*;
use moq_net::{frame::Frame, Timescale, Timestamp};

pub(super) fn client(config: &Value) -> anyhow::Result<(moq_tokio::Client, url::Url)> {
    let url = url::Url::parse(config["url"].as_str().unwrap_or_default())?;
    anyhow::ensure!(
        matches!(url.scheme(), "moql" | "https" | "wss"),
        "secure MoQ URL required"
    );
    let token = config["ticket"].as_str().unwrap_or_default();
    let mut options = moq_tokio::connect::Config::default();
    #[cfg(test)]
    if let Some(path) = config["test_root"].as_str() {
        options.tls.root = vec![path.into()];
    }
    if url.scheme() == "moql" {
        options.version = vec!["moq-lite-07".parse().map_err(anyhow::Error::msg)?];
    }
    let client = options
        .init(Default::default())?
        .with_credentials(vec![token.parse::<moq_net::auth::Token>()?]);
    Ok((client, url))
}

pub(super) async fn run(
    media: Arc<Media>,
    mut config: Value,
    input: watch::Receiver<Vec<u8>>,
) -> anyhow::Result<()> {
    // Reuse OS capture and the latest credential after relay/network loss.
    let mut failures = 0u32;
    loop {
        if media.screen_denied.load(Ordering::Acquire) { anyhow::bail!("screen access ended"); }
        #[cfg(windows)]
        if media.capture_failed.load(Ordering::Acquire) { anyhow::bail!("hardware screen capture unavailable"); }
        if let Some(ticket) = media.screen_ticket.lock().unwrap().clone() { config["ticket"] = ticket.into(); }
        let _ = session(media.clone(), config.clone(), input.clone()).await;
        if media.screen_ready.swap(false, Ordering::AcqRel) { failures = 0; }
        media.screen_tokens.lock().unwrap().take();
        media.frame.lock().unwrap().take();
        tokio::time::sleep(std::time::Duration::from_millis(250 << failures.min(4))).await;
        failures = failures.saturating_add(1);
    }
}

async fn session(
    media: Arc<Media>,
    config: Value,
    mut input: watch::Receiver<Vec<u8>>,
) -> anyhow::Result<()> {
    let (client, url) = client(&config)?;
    let origin = moq_tokio::origin::spawn();
    if config["publisher"] == true {
        let route = origin.route("screen", Default::default())?;
        let mut track = route
            .broadcast()
            .create_track(
                if config["codec"] == "avc" { "avc" } else { "jpeg" },
                moq_net::track::Info::default().with_timescale(Timescale::MILLI),
            )
            .ok_or_else(|| anyhow::anyhow!("track"))?;
        let connection = tokio::time::timeout(std::time::Duration::from_secs(5), client.with_publisher(&origin).connect(url)).await??;
        *media.screen_tokens.lock().unwrap() = Some(connection.tokens());
        let start = std::time::Instant::now();
        loop {
            #[cfg(windows)]
            if media.capture_failed.load(Ordering::Acquire) { anyhow::bail!("hardware screen capture unavailable"); }
            tokio::select! {
                _=connection.closed()=>break,
                _=tokio::time::sleep(std::time::Duration::from_millis(250))=>{},
                next=input.changed()=>{
                    next?;
                    let frame=input.borrow_and_update().clone();
                    if !frame.is_empty() && media.active.load(Ordering::Acquire){track.write_frame(Frame::new(Timestamp::from_millis(start.elapsed().as_millis() as u64)?,bytes::Bytes::from(frame)))?;media.screen_ready.store(true, Ordering::Release);}
                }
            }
        }
    } else {
        let consumer = origin.consume();
        let mut announcements = consumer.routes();
        let session = tokio::time::timeout(std::time::Duration::from_secs(5), client.with_subscriber(origin).connect(url)).await??;
        *media.screen_tokens.lock().unwrap() = Some(session.tokens());
        let mut readers = tokio::task::JoinSet::new();
        loop {
            tokio::select! {
                _ = session.closed() => break,
                result = readers.join_next(), if !readers.is_empty() => {
                    // An absent compatibility track may wait forever. It must
                    // not keep a session alive after the actual video ends.
                    if matches!(result, Some(Ok((true, _))) | Some(Err(_))) {
                        anyhow::bail!("active screen subscription ended");
                    }
                    if readers.is_empty() { anyhow::bail!("screen subscriptions ended"); }
                }
                event = announcements.next() => {
                    let Some(event) = event else { break };
                    if event.announce.prefix.to_string() != "screen" { continue; }
                    if matches!(event.kind, moq_net::origin::RouteKind::End | moq_net::origin::RouteKind::Offline) {
                        anyhow::bail!("screen publisher offline");
                    }
                    if !matches!(event.kind, moq_net::origin::RouteKind::Start | moq_net::origin::RouteKind::Restart) { continue; }
                    // New AVC and existing JPEG senders share room authorization.
                    // An absent codec track cannot block subscribing to the other.
                    readers = tokio::task::JoinSet::new();
                    for name in ["avc", "jpeg"] {
                        let consumer = consumer.clone();
                        let media = media.clone();
                        readers.spawn(async move {
                            let mut subscribed = false;
                            let result: anyhow::Result<()> = async {
                                let broadcast = consumer.request("screen", None).await?;
                                let track = broadcast.track(name)?.subscribe(None).await?;
                                subscribed = true;
                                media.screen_ready.store(true, Ordering::Release);
                                receive_latest(&media, track).await
                            }.await;
                            (subscribed, result)
                        });
                    }
                }
            }
        }
    }
    Ok(())
}

async fn receive_latest(media: &Media, mut track: moq_net::track::Subscriber) -> anyhow::Result<()> {
    let mut pending: Option<moq_net::group::Consumer> = None;
    let mut deadline = tokio::time::Instant::now();
    loop {
        tokio::select! {
            biased;
            next = track.recv_group() => {
                let Some(group) = next? else { return Ok(()); };
                // Dropping a superseded read releases the old QUIC group now,
                // instead of spending its entire timeout ahead of a fresh frame.
                pending = Some(group);
                deadline = tokio::time::Instant::now() + std::time::Duration::from_millis(100);
            }
            frame = async { pending.as_mut().unwrap().read_frame().await }, if pending.is_some() => {
                if let Ok(Some(frame)) = frame {
                    if !frame.payload.is_empty() && frame.payload.len() <= 2_000_000 && media.active.load(Ordering::Acquire) {
                        *media.frame.lock().unwrap() = Some(frame.payload.to_vec());
                    }
                }
                pending = None;
            }
            _ = tokio::time::sleep_until(deadline), if pending.is_some() => { pending = None; }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

    #[tokio::test]
    async fn newer_frame_preempts_an_incomplete_group() -> anyhow::Result<()> {
        let origin = moq_tokio::origin::spawn();
        let route = origin.route("screen", Default::default())?;
        let mut producer = route.broadcast().create_track("avc",
            moq_net::track::Info::default().with_timescale(Timescale::MILLI).with_max_age(None)).unwrap();
        let subscription = moq_net::track::Subscription::default().with_ranges([moq_net::track::Range::ALL]);
        let track = producer.subscribe(subscription);
        let _stalled = producer.append_frame(moq_net::frame::Info { size: 100, timestamp: Timestamp::from_millis(0)? })?;
        let media = Arc::new(Media::default());
        media.active.store(true, Ordering::Release);
        let output = media.clone();
        let worker = tokio::spawn(async move { receive_latest(&output, track).await });
        tokio::time::sleep(Duration::from_millis(10)).await;
        producer.write_frame(Frame::new(Timestamp::from_millis(16)?, bytes::Bytes::from_static(&[9])))?;
        tokio::time::timeout(Duration::from_millis(50), async {
            loop {
                if media.frame.lock().unwrap().as_deref() == Some(&[9]) { break; }
                tokio::task::yield_now().await;
            }
        }).await?;
        worker.abort();
        Ok(())
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 3)]
    #[ignore = "requires short-lived room grants on stdin from tool/check_managed_media.dart"]
    async fn managed_delivery() -> anyhow::Result<()> {
        let mut line = String::new();
        std::io::stdin().read_line(&mut line)?;
        let grants: Value = serde_json::from_str(&line)?;
        let publisher = Arc::new(Media::default());
        let viewer = Arc::new(Media::default());
        let (frames, receiver) = watch::channel(Vec::new());
        let mut tasks = Vec::new();
        for (role, media) in [("host", &publisher), ("guest", &viewer)] {
            media.active.store(true, Ordering::Release);
            media.mic.store(true, Ordering::Release);
            media.speaker.store(true, Ordering::Release);
            media.volume.store(80, Ordering::Release);
            tasks.push(tokio::spawn(run(
                media.clone(),
                grants[role]["screen"].clone(),
                receiver.clone(),
            )));
            tasks.push(tokio::spawn(audio::run(
                media.clone(),
                grants[role]["voice"].clone(),
            )));
        }
        let mut heard = [false; 2];
        let picture = vec![8, 5, 2];
        for sequence in 0..750 {
            frames.send_replace(picture.clone());
            for (index, (media, peer)) in [(&publisher, "guest"), (&viewer, "host")]
                .into_iter()
                .enumerate()
            {
                media.push(
                    (0..960)
                        .map(|offset| {
                            if (offset + sequence * 960) % 41 < 20 {
                                3500
                            } else {
                                -3500
                            }
                        })
                        .collect(),
                );
                let remote = grants[peer]["voice"]["user"].as_str().unwrap();
                heard[index] |= media
                    .levels
                    .lock()
                    .unwrap()
                    .get(remote)
                    .is_some_and(|level| *level > 0.001);
            }
            if heard == [true, true] && viewer.frame.lock().unwrap().as_ref() == Some(&picture) {
                break;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        for (index, task) in tasks.into_iter().enumerate() {
            if task.is_finished() {
                if let Ok(Err(error)) = task.await {
                    let reason = error.to_string();
                    let category = [
                        "unauthorized",
                        "forbidden",
                        "timeout",
                        "certificate",
                        "denied",
                        "closed",
                        "dns",
                        "refused",
                        "version",
                        "connect",
                    ]
                    .into_iter()
                    .find(|word| reason.to_lowercase().contains(word))
                    .unwrap_or("other");
                    println!("media task {index} failed: {category}");
                } else {
                    println!("media task {index} ended");
                }
            } else {
                task.abort();
            }
        }
        let received = viewer.frame.lock().unwrap().as_ref() == Some(&picture);
        println!("screen received={received}, remote Opus decoded={heard:?}");
        anyhow::ensure!(
            received && heard == [true, true],
            "media delivery incomplete"
        );
        Ok(())
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 3)]
    async fn quic_screen_and_three_opus_publishers() -> anyhow::Result<()> {
        loopback("moql").await
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 3)]
    async fn webtransport_screen_and_three_opus_publishers() -> anyhow::Result<()> {
        loopback("https").await
    }

    async fn loopback(scheme: &str) -> anyhow::Result<()> {
        let dir = std::env::temp_dir().join(format!("watchto-media-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir(&dir)?;
        let cert = rcgen::generate_simple_self_signed(vec!["127.0.0.1".into()])?;
        let root = dir.join("root.pem");
        let key = dir.join("key.pem");
        std::fs::write(&root, cert.cert.pem())?;
        std::fs::write(&key, cert.signing_key.serialize_pem())?;
        let mut config = moq_tokio::listen::Config::default();
        config.bind = Some("127.0.0.1:0".parse()?);
        config.tls.cert = vec![root.clone()];
        config.tls.key = vec![key];
        config.version = vec!["moq-lite-07".parse().unwrap()];
        let mut listener = config.init(Default::default())?.listen().await?;
        let url = format!("{scheme}://{}/", listener.local_addr().unwrap());
        let mut options = moq_net::origin::Config::default();
        options.proxy = true;
        let relay = moq_tokio::origin::spawn_config(options);
        let server = tokio::spawn(async move {
            let mut sessions = Vec::new();
            while let Ok(request) = listener.accept().await {
                assert!(request.token().is_some());
                sessions.push(
                    request
                        .with_publisher(&relay)
                        .with_subscriber(relay.clone())
                        .ok()
                        .await
                        .unwrap(),
                );
            }
        });
        let publisher = Arc::new(Media::default());
        let viewer = Arc::new(Media::default());
        let mut voices = Vec::new();
        let room = uuid::Uuid::new_v4();
        let mut audio_tasks = Vec::new();
        for _ in 0..3 {
            let audio = Arc::new(Media::default());
            audio.mic.store(true, Ordering::Release);
            audio.speaker.store(true, Ordering::Release);
            audio.volume.store(80, Ordering::Release);
            let user = uuid::Uuid::new_v4();
            let command = json!({"transport":"moq","room":room,"user":user,"publisher":true,"ticket":"unit-test","url":url,"test_root":root});
            audio_tasks.push(tokio::spawn(audio::run(audio.clone(), command)));
            voices.push((user, audio));
        }
        let (sender, frames) = watch::channel(Vec::new());
        let mut tasks = Vec::new();
        for (media, publish) in [(publisher, true), (viewer.clone(), false)] {
            media.active.store(true, Ordering::Release);
            let command =
                json!({"publisher":publish,"ticket":"unit-test","url":url,"test_root":root});
            tasks.push(tokio::spawn(run(media, command, frames.clone())));
        }
        let mut heard = vec![std::collections::HashSet::new(); 3];
        for sequence in 0..250 {
            sender.send_replace(vec![8, 5, 2]);
            for (index, (user, audio)) in voices.iter().enumerate() {
                let pcm = (0..960)
                    .map(|offset| {
                        if (offset + sequence * 960) % (37 + index * 8) < 18 {
                            3500
                        } else {
                            -3500
                        }
                    })
                    .collect();
                audio.push(pcm);
                for (speaker, level) in audio.levels.lock().unwrap().iter() {
                    if speaker != &user.to_string() && *level > 0.001 {
                        heard[index].insert(speaker.clone());
                    }
                }
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
            if viewer.frame.lock().unwrap().is_some() && heard.iter().all(|peers| peers.len() == 2)
            {
                break;
            }
            if tasks.iter().any(|task| task.is_finished()) {
                break;
            }
        }
        for task in tasks.into_iter().chain(audio_tasks) {
            if task.is_finished() {
                task.await??;
            } else {
                task.abort();
            }
        }
        server.abort();
        std::fs::remove_dir_all(dir)?;
        assert_eq!(*viewer.frame.lock().unwrap(), Some(vec![8, 5, 2]));
        assert!(
            heard.iter().all(|peers| peers.len() == 2),
            "heard: {heard:?}"
        );
        Ok(())
    }
}
