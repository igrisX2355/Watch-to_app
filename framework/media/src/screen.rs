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
                "jpeg",
                moq_net::track::Info::default().with_timescale(Timescale::MILLI),
            )
            .ok_or_else(|| anyhow::anyhow!("track"))?;
        let connection = client.with_publisher(&origin).connect(url).await?;
        *media.screen_tokens.lock().unwrap() = Some(connection.tokens());
        #[cfg(windows)]
        super::windows::screen(media.clone(), config);
        let start = std::time::Instant::now();
        loop {
            tokio::select! {
                _=connection.closed()=>break,
                next=input.changed()=>next?,
                _=tokio::time::sleep(std::time::Duration::from_secs(1))=>{}
            }
            let frame = input.borrow_and_update().clone();
            if !frame.is_empty() && media.active.load(Ordering::Acquire) {
                track.write_frame(Frame::new(
                    Timestamp::from_millis(start.elapsed().as_millis() as u64)?,
                    bytes::Bytes::from(frame),
                ))?;
                media.screen_ready.store(true, Ordering::Release);
            }
        }
    } else {
        let consumer = origin.consume();
        let mut announcements = consumer.routes();
        let session = client.with_subscriber(origin).connect(url).await?;
        *media.screen_tokens.lock().unwrap() = Some(session.tokens());
        while let Some(event) = announcements.next().await {
            if !matches!(
                event.kind,
                moq_net::origin::RouteKind::Start | moq_net::origin::RouteKind::Restart
            ) || event.announce.prefix.to_string() != "screen"
            {
                continue;
            }
            let broadcast = consumer.request("screen", None).await?;
            let mut track = broadcast.track("jpeg")?.subscribe(None).await?;
            media.screen_ready.store(true, Ordering::Release);
            while let Some(mut group) = tokio::select! {
                _ = session.closed() => None,
                group = track.recv_group() => group?,
            } {
                while let Some(frame) = group.read_frame().await? {
                    let mut latest = media.frame.lock().unwrap();
                    if frame.payload.len() <= 2_000_000 && media.active.load(Ordering::Acquire) {
                        *latest = Some(frame.payload.to_vec());
                    }
                }
            }
            break;
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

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
