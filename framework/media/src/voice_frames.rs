include!("lib.rs");

#[cfg(test)]
mod voice_reader_tests {
    use super::*;
    use moq_net::{frame::Frame, Timescale, Timestamp};
    use std::{collections::HashMap, sync::{Mutex, OnceLock}, time::Duration};
    use tokio::sync::mpsc;

    static ATTEMPTS: OnceLock<Mutex<HashMap<uuid::Uuid, mpsc::UnboundedSender<u32>>>> = OnceLock::new();

    struct AttemptProbe {
        room: uuid::Uuid,
        incoming: mpsc::UnboundedReceiver<u32>,
    }

    impl AttemptProbe {
        fn new(room: uuid::Uuid) -> Self {
            let (sender, incoming) = mpsc::unbounded_channel();
            ATTEMPTS.get_or_init(Default::default).lock().unwrap().insert(room, sender);
            Self { room, incoming }
        }
    }

    impl Drop for AttemptProbe {
        fn drop(&mut self) {
            ATTEMPTS.get().unwrap().lock().unwrap().remove(&self.room);
        }
    }

    pub(crate) fn record_attempt(room: uuid::Uuid, failures: u32) {
        if let Some(sender) = ATTEMPTS.get_or_init(Default::default).lock().unwrap().get(&room) {
            let _ = sender.send(failures);
        }
    }

    enum Scenario {
        Recover,
        Exhaust,
        Cancel,
        Restart,
    }

    struct RelayFixture {
        directory: std::path::PathBuf,
        server: tokio::task::JoinHandle<()>,
    }

    impl Drop for RelayFixture {
        fn drop(&mut self) {
            self.server.abort();
            let _ = std::fs::remove_dir_all(&self.directory);
        }
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 3)]
    async fn quic_reader_recovers_without_route_restart() -> anyhow::Result<()> {
        reader_scenario("moql", Scenario::Recover).await
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 3)]
    async fn webtransport_reader_recovers_without_route_restart() -> anyhow::Result<()> {
        reader_scenario("https", Scenario::Recover).await
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 3)]
    async fn exhausted_reader_closes_session_after_three_retries() -> anyhow::Result<()> {
        reader_scenario("moql", Scenario::Exhaust).await
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 3)]
    async fn webtransport_exhausted_reader_closes_session_after_three_retries() -> anyhow::Result<()> {
        reader_scenario("https", Scenario::Exhaust).await
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 3)]
    async fn leaving_voice_cancels_pending_reader_recovery() -> anyhow::Result<()> {
        reader_scenario("moql", Scenario::Cancel).await
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 3)]
    async fn webtransport_leaving_voice_cancels_pending_reader_recovery() -> anyhow::Result<()> {
        reader_scenario("https", Scenario::Cancel).await
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 3)]
    async fn obsolete_reader_completion_does_not_end_restarted_route() -> anyhow::Result<()> {
        reader_scenario("moql", Scenario::Restart).await
    }

    async fn reader_scenario(scheme: &str, scenario: Scenario) -> anyhow::Result<()> {
        let directory = std::env::temp_dir().join(format!("watchto-voice-reader-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir(&directory)?;
        let certificate = rcgen::generate_simple_self_signed(vec!["127.0.0.1".into()])?;
        let root = directory.join("root.pem");
        let key = directory.join("key.pem");
        std::fs::write(&root, certificate.cert.pem())?;
        std::fs::write(&key, certificate.signing_key.serialize_pem())?;
        let mut options = moq_tokio::listen::Config::default();
        options.bind = Some("127.0.0.1:0".parse()?);
        options.tls.cert = vec![root.clone()];
        options.tls.key = vec![key];
        options.version = vec!["moq-lite-07".parse().unwrap()];
        let mut listener = options.init(Default::default())?.listen().await?;
        let url = format!("{scheme}://{}/", listener.local_addr().unwrap());
        let mut origin_options = moq_net::origin::Config::default();
        origin_options.proxy = true;
        let relay = moq_tokio::origin::spawn_config(origin_options);
        let server = tokio::spawn(async move {
            let mut sessions = Vec::new();
            while let Ok(request) = listener.accept().await {
                sessions.push(request.with_publisher(&relay).with_subscriber(relay.clone()).ok().await.unwrap());
            }
        });
        let _fixture = RelayFixture { directory, server };
        let room = uuid::Uuid::new_v4();
        let sender = uuid::Uuid::new_v4();
        let user = uuid::Uuid::new_v4();
        let config = json!({"transport":"moq","publisher":false,"ticket":"unit-test","url":url,"test_root":root});
        let publisher = moq_tokio::origin::spawn();
        let mut route = publisher.route(format!("voice/{sender}").as_str(), Default::default())?;
        let mut requests = route.broadcast().requests();
        let (client, address) = screen::client(&config)?;
        let _connection = client.with_publisher(&publisher).connect(address).await?;
        let media = Media::default();
        let mut attempts = AttemptProbe::new(room);
        let mut voice = managed::Voice::connect(&media, &config, room, user).await?;
        assert_eq!(tokio::time::timeout(Duration::from_secs(3), attempts.incoming.recv()).await?, Some(0));
        let first = tokio::time::timeout(Duration::from_secs(3), requests.requested_track()).await??;
        first.reject(moq_net::Error::Closed);
        match scenario {
            Scenario::Cancel => {
                drop(voice);
                assert!(tokio::time::timeout(Duration::from_millis(650), attempts.incoming.recv()).await.is_err(),
                    "leaving voice must abort reader retries, independently of queued SDK requests");
                return Ok(());
            }
            Scenario::Exhaust => {
                tokio::time::timeout(Duration::from_secs(5), async {
                    loop {
                        tokio::select! {
                            packet = voice.recv() => {
                                assert!(packet.is_err(), "rejected tracks cannot produce voice frames");
                                return Ok::<(), anyhow::Error>(());
                            }
                            request = requests.requested_track() => request?.reject(moq_net::Error::Closed),
                        }
                    }
                }).await??;
                let mut retries = Vec::new();
                while let Ok(attempt) = attempts.incoming.try_recv() {
                    retries.push(attempt);
                }
                assert_eq!(retries, vec![1, 2, 3], "reader must make exactly three retries");
                assert!(tokio::time::timeout(Duration::from_millis(300), attempts.incoming.recv()).await.is_err(),
                    "reader retry budget must be finite");
                return Ok(());
            }
            Scenario::Restart => {
                drop(route);
                route = publisher.route(format!("voice/{sender}").as_str(), Default::default())?;
                requests = route.broadcast().requests();
            }
            Scenario::Recover => {
                tokio::time::timeout(Duration::from_secs(3), async {
                    loop {
                        tokio::select! {
                            biased;
                            attempt = attempts.incoming.recv() => {
                                assert_eq!(attempt, Some(1), "recovery must exercise the application retry");
                                return Ok::<(), anyhow::Error>(());
                            }
                            request = requests.requested_track() => request?.reject(moq_net::Error::Closed),
                        }
                    }
                }).await??;
            }
        }
        let second = tokio::time::timeout(Duration::from_secs(3), requests.requested_track()).await;
        assert!(second.is_ok(), "failed voice reader never resubscribed while its route stayed advertised");
        let request = second??;
        let mut track = request.accept(moq_net::track::Info::default().with_timescale(Timescale::MILLI));
        let mut codec = voice_transport::OpusCodec::new()?;
        let pcm: Vec<i16> = (0..960).map(|offset| if offset % 40 < 20 { 3000 } else { -3000 }).collect();
        let payload = codec.encode(&pcm)?;
        for timestamp in 0..10 {
            track.write_frame(Frame::new(Timestamp::from_millis(timestamp * 20)?, bytes::Bytes::from(payload.clone())))?;
        }
        let packet = tokio::time::timeout(Duration::from_secs(3), voice.recv()).await??;
        assert_eq!(packet.room_id, room);
        assert_eq!(packet.sender_id, sender);
        assert!(voice_transport::frame_level(&codec.decode(&packet.payload)?) > 0.001);
        drop(voice);
        Ok(())
    }
}
