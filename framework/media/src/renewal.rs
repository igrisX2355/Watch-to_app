//! Credentials belong to the media lifetime, not the foreground UI timer.
use super::*;
use std::time::Duration;

pub(super) fn spawn(media: Arc<Media>, config: &Value, screen: bool) -> anyhow::Result<Option<JoinHandle<()>>> {
    let Some(token) = config["api_token"].as_str().filter(|token| !token.is_empty()) else {
        return Ok(None);
    };
    let base = url::Url::parse(config["api_url"].as_str().unwrap_or_default())?;
    anyhow::ensure!(base.scheme() == "https" || matches!(base.host_str(), Some("127.0.0.1" | "localhost" | "::1")), "HTTPS API required");
    anyhow::ensure!(base.username().is_empty() && base.password().is_none() && base.query().is_none() && base.fragment().is_none(), "invalid API origin");
    let room = uuid::Uuid::parse_str(config["room"].as_str().unwrap_or_default())?;
    let endpoint = base.join(&format!("/api/rooms/{room}/{}", if screen { "screen" } else { "voice/relay" }))?;
    let sharing = base.join(&format!("/api/rooms/{room}/sharing"))?;
    let client = reqwest::Client::builder()
        .redirect(reqwest::redirect::Policy::none())
        .connect_timeout(Duration::from_secs(4))
        .timeout(Duration::from_secs(8))
        .build()?;
    let token = token.to_owned();
    let publisher = config["publisher"] == true;
    Ok(Some(RUNTIME.spawn(async move {
        let mut delay = initial_delay();
        let mut failures = 0u32;
        loop {
            tokio::time::sleep(delay).await;
            let request = if screen { client.post(endpoint.clone()) } else { client.get(endpoint.clone()) };
            let response = match request.bearer_auth(&token).send().await {
                Ok(response) => response,
                Err(_) => {
                    delay = retry_delay(failures);
                    failures = failures.saturating_add(1);
                    continue;
                }
            };
            if matches!(response.status().as_u16(), 401 | 403 | 404) {
                deny(&media, screen);
                return;
            }
            let grant = if response.status().is_success() { response.json::<Value>().await.ok() } else { None };
            let Some(grant) = grant.filter(|grant| grant["ticket"].as_str().is_some()) else {
                delay = retry_delay(failures);
                failures = failures.saturating_add(1);
                continue;
            };
            if screen && grant["publisher"] != publisher {
                deny(&media, true);
                return;
            }
            let ticket = grant["ticket"].as_str().unwrap();
            let Ok(parsed) = ticket.parse::<moq_net::auth::Token>() else {
                delay = retry_delay(failures);
                failures = failures.saturating_add(1);
                continue;
            };
            let (saved, tokens) = if screen { (&media.screen_ticket, &media.screen_tokens) } else { (&media.voice_ticket, &media.voice_tokens) };
            *saved.lock().unwrap() = Some(ticket.to_owned());
            if !screen {
                if grant["publisher"] != true { media.mic.store(false, Ordering::Release); }
                media.voice_publisher.store(grant["publisher"] == true, Ordering::Release);
            }
            if let Some(tokens) = tokens.lock().unwrap().as_ref() { tokens.set(vec![parsed]); }
            if screen && publisher && media.screen_ready.load(Ordering::Acquire) {
                // Also works with the existing deployed server, whose lease is
                // refreshed by /sharing rather than by issuing a new grant.
                let status = if media.active.load(Ordering::Acquire) { "live" } else { "paused" };
                let body = json!({"status":status,"width":media.screen_width.load(Ordering::Acquire),"height":media.screen_height.load(Ordering::Acquire)});
                match client.post(sharing.clone()).bearer_auth(&token).json(&body).send().await {
                    Ok(response) if matches!(response.status().as_u16(), 401 | 403 | 404) => { deny(&media, true); return; }
                    Ok(response) if response.status().is_success() => {}
                    _ => { delay = retry_delay(failures); failures = failures.saturating_add(1); continue; }
                }
            }
            failures = 0;
            delay = Duration::from_secs((grant["expires_in"].as_u64().unwrap_or(30) / 3).clamp(1, 10));
        }
    })))
}

fn initial_delay() -> Duration {
    if cfg!(test) { Duration::from_millis(20) } else { Duration::from_secs(10) }
}

fn retry_delay(failures: u32) -> Duration {
    Duration::from_millis(500 << failures.min(3))
}

fn deny(media: &Media, screen: bool) {
    if screen {
        media.screen_denied.store(true, Ordering::Release);
        media.active.store(false, Ordering::Release);
        media.screen_enabled.store(false, Ordering::Release);
        media.screen_ready.store(false, Ordering::Release);
        media.publishing.store(false, Ordering::Release);
    } else {
        media.voice_denied.store(true, Ordering::Release);
        media.mic.store(false, Ordering::Release);
        media.connected.store(false, Ordering::Release);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn retry_is_short_and_bounded_without_extending_grant_expiry() {
        assert_eq!(retry_delay(0), Duration::from_millis(500));
        assert_eq!(retry_delay(1), Duration::from_secs(1));
        assert_eq!(retry_delay(u32::MAX), Duration::from_secs(4));
    }
    #[test]
    fn terminal_denial_revokes_publish_without_affecting_other_media() {
        let media = Media::default();
        media.screen_enabled.store(true, Ordering::Release);
        media.publishing.store(true, Ordering::Release);
        media.connected.store(true, Ordering::Release);
        deny(&media, true);
        assert!(!media.screen_enabled.load(Ordering::Acquire));
        assert!(!media.publishing.load(Ordering::Acquire));
        assert!(media.connected.load(Ordering::Acquire));
    }
    #[test]
    fn background_renewal_retries_transient_failure_then_stops_revoked_screen() {
        use std::io::{Read, Write};
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let address = listener.local_addr().unwrap();
        listener.set_nonblocking(true).unwrap();
        let server = std::thread::spawn(move || {
            let deadline = std::time::Instant::now() + Duration::from_secs(5);
            let mut requests = 0;
            while requests < 2 && std::time::Instant::now() < deadline {
                let (mut stream, _) = match listener.accept() {
                    Ok(value) => value,
                    Err(error) if error.kind() == std::io::ErrorKind::WouldBlock => { std::thread::sleep(Duration::from_millis(5)); continue; }
                    Err(error) => panic!("{error}"),
                };
                // Windows inherits the listener's nonblocking mode on accept.
                // Poll accept only; request reads must wait for the client.
                stream.set_nonblocking(false).unwrap();
                stream.set_read_timeout(Some(Duration::from_secs(1))).unwrap();
                let mut data = [0; 4096];
                let size = stream.read(&mut data).unwrap();
                let request = String::from_utf8_lossy(&data[..size]).to_ascii_lowercase();
                assert!(request.starts_with("post /api/rooms/"));
                assert!(request.contains("authorization: bearer fixture-token"));
                let status = if requests == 0 { "503 Service Unavailable" } else { "403 Forbidden" };
                write!(stream, "HTTP/1.1 {status}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n").unwrap();
                requests += 1;
            }
            assert_eq!(requests, 2);
        });
        let media = Arc::new(Media::default());
        media.screen_enabled.store(true, Ordering::Release);
        media.publishing.store(true, Ordering::Release);
        media.connected.store(true, Ordering::Release);
        let config = json!({"api_url":format!("http://{address}"),"api_token":"fixture-token","room":uuid::Uuid::new_v4(),"publisher":true});
        let task = spawn(media.clone(), &config, true).unwrap().unwrap();
        RUNTIME.block_on(async { tokio::time::timeout(Duration::from_secs(5), task).await.unwrap().unwrap(); });
        server.join().unwrap();
        assert!(media.screen_denied.load(Ordering::Acquire));
        assert!(!media.screen_enabled.load(Ordering::Acquire));
        assert!(media.connected.load(Ordering::Acquire));
    }
    #[test]
    fn renewal_rejects_plaintext_remote_origins() {
        let config = json!({"api_url":"http://example.invalid","api_token":"fixture-token","room":uuid::Uuid::new_v4()});
        assert!(spawn(Arc::new(Media::default()), &config, false).is_err());
    }

    #[test]
    fn background_voice_downgrade_keeps_listening_and_replaces_ticket() {
        use std::io::{Read, Write};
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        listener.set_nonblocking(true).unwrap();
        let address = listener.local_addr().unwrap();
        let server = std::thread::spawn(move || {
            let deadline = std::time::Instant::now() + Duration::from_secs(5);
            while std::time::Instant::now() < deadline {
                let Ok((mut stream, _)) = listener.accept() else { std::thread::sleep(Duration::from_millis(5)); continue; };
                // Accepted sockets may inherit nonblocking mode on Windows.
                stream.set_nonblocking(false).unwrap();
                stream.set_read_timeout(Some(Duration::from_secs(1))).unwrap();
                let mut data = [0;4096];
                let size = stream.read(&mut data).unwrap();
                assert!(String::from_utf8_lossy(&data[..size]).starts_with("GET /api/rooms/"));
                let body = r#"{"ticket":"listener-ticket","publisher":false,"expires_in":60}"#;
                write!(stream, "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}", body.len()).unwrap();
                return;
            }
            panic!("renewal request did not arrive");
        });
        let media = Arc::new(Media::default());
        media.voice_publisher.store(true, Ordering::Release);
        media.mic.store(true, Ordering::Release);
        media.connected.store(true, Ordering::Release);
        media.speaker.store(true, Ordering::Release);
        let config = json!({"api_url":format!("http://{address}"),"api_token":"fixture-token","room":uuid::Uuid::new_v4(),"publisher":true});
        let task = spawn(media.clone(), &config, false).unwrap().unwrap();
        let deadline = std::time::Instant::now() + Duration::from_secs(5);
        while media.voice_publisher.load(Ordering::Acquire) && std::time::Instant::now() < deadline { std::thread::sleep(Duration::from_millis(5)); }
        task.abort();
        server.join().unwrap();
        assert!(!media.voice_publisher.load(Ordering::Acquire));
        assert!(!media.voice_denied.load(Ordering::Acquire));
        assert!(!media.mic.load(Ordering::Acquire));
        assert!(media.connected.load(Ordering::Acquire));
        assert!(media.speaker.load(Ordering::Acquire));
        assert_eq!(media.voice_ticket.lock().unwrap().as_deref(), Some("listener-ticket"));
    }

}
