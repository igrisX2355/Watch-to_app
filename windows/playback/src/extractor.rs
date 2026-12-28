use crate::Result;
use serde_json::Value;
use std::process::Stdio;
use tokio::{io::AsyncReadExt, process::Command, sync::Semaphore};

#[cfg(windows)]
fn command() -> Result<Command> {
    let root = crate::bundle_dir().ok_or("RUNTIME")?.join("yt-dlp");
    let mut command = Command::new(root.join("yt-dlp.exe"));
    command.current_dir(root).creation_flags(0x08000000);
    Ok(command)
}

#[cfg(not(windows))]
fn command() -> Result<Command> {
    let path = std::env::var_os("WATCHTO_TEST_YTDLP").ok_or("RUNTIME")?;
    let mut command = Command::new("python3");
    command.arg(path);
    Ok(command)
}

fn failure(stderr: &[u8]) -> &'static str {
    let text = String::from_utf8_lossy(stderr).to_ascii_lowercase();
    if text.contains("http error 429") || text.contains("rate-limit") {
        "RATE_LIMITED"
    } else if text.contains("not a bot")
        || text.contains("captcha challenge")
        || text.contains("confirm your age")
        || text.contains("age_check_required")
    {
        "VERIFICATION_REQUIRED"
    } else if text.contains("sign in")
        || text.contains("login_required")
        || text.contains("age-restricted")
        || text.contains("private video")
        || text.contains("members-only")
    {
        "LOGIN_REQUIRED"
    } else if text.contains("http error 403") || text.contains("http error 401") {
        "UNPLAYABLE"
    } else if text.contains("video unavailable") || text.contains("video is unavailable") {
        "UNAVAILABLE"
    } else if text.contains("certificate_verify_failed") {
        "CERTIFICATE_FAILED"
    } else if text.contains("no such option") || text.contains("unrecognized arguments") {
        "EXTRACTOR_OPTIONS"
    } else if text.contains("timed out") {
        "TIMEOUT"
    } else if text.contains("unable to download") || text.contains("connection") {
        "NETWORK"
    } else if text.contains("no video formats") {
        "NO_FORMAT"
    } else {
        "EXTRACTOR_FAILED"
    }
}

pub(crate) fn decode(success: bool, data: &[u8], errors: &[u8]) -> Result<Value> {
    if !success {
        return Err(failure(errors));
    }
    let response: Value = serde_json::from_slice(data).map_err(|_| "INVALID_RESPONSE")?;
    let video = response["formats"].as_array().is_some_and(|formats| {
        formats.iter().any(|item| {
            item["vcodec"]
                .as_str()
                .is_some_and(|codec| !codec.is_empty() && codec != "none")
                && item["has_drm"] != true
                && matches!(
                    item["protocol"].as_str(),
                    Some("https" | "m3u8" | "m3u8_native")
                )
        })
    });
    if !errors.is_empty() {
        match failure(errors) {
            reason @ ("VERIFICATION_REQUIRED" | "LOGIN_REQUIRED" | "RATE_LIMITED") => {
                return Err(reason)
            }
            _ if video => (),
            "EXTRACTOR_FAILED" | "NO_FORMAT" => (),
            reason => return Err(reason),
        }
    }
    Ok(response)
}

async fn read(pipe: impl tokio::io::AsyncRead + Unpin, limit: u64) -> Result<Vec<u8>> {
    let mut data = Vec::new();
    pipe.take(limit + 1)
        .read_to_end(&mut data)
        .await
        .map_err(|_| "RUNTIME")?;
    if data.len() as u64 > limit {
        return Err("INVALID_RESPONSE");
    }
    Ok(data)
}

pub async fn lookup(id: &str) -> Result<Value> {
    static SLOTS: Semaphore = Semaphore::const_new(2);
    let _slot = SLOTS.acquire().await.map_err(|_| "RUNTIME")?;
    let mut child = command()?
        .args([
            "--ignore-config",
            "--no-plugin-dirs",
            "--no-js-runtimes",
            "--no-remote-components",
            "--no-cache-dir",
            "--no-playlist",
            "--simulate",
            "--no-update",
            "--ignore-no-formats-error",
            "--extractor-retries",
            "0",
            "--socket-timeout",
            "5",
            "--dump-single-json",
        ])
        .arg(format!("https://www.youtube.com/watch?v={id}"))
        .env("PYTHONIOENCODING", "utf-8")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .kill_on_drop(true)
        .spawn()
        .map_err(|_| "RUNTIME")?;
    let stdout = child.stdout.take().ok_or("RUNTIME")?;
    let stderr = child.stderr.take().ok_or("RUNTIME")?;
    let (data, errors) = tokio::try_join!(read(stdout, 8 << 20), read(stderr, 64 << 10))?;
    let status = child.wait().await.map_err(|_| "RUNTIME")?;
    decode(status.success(), &data, &errors)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn metadata_only_does_not_hide_the_reason_for_missing_video() {
        let metadata = br#"{"formats":[{"protocol":"mhtml","vcodec":"none"}]}"#;
        let warning =
            b"WARNING: Sign in to confirm you're not a bot\nWARNING: No video formats found!";
        assert_eq!(
            decode(true, metadata, warning),
            Err("VERIFICATION_REQUIRED")
        );
        assert_eq!(
            decode(true, metadata, b"WARNING: HTTP Error 429"),
            Err("RATE_LIMITED")
        );
        assert_eq!(
            decode(false, b"", b"ERROR: unexpected https://private.local"),
            Err("EXTRACTOR_FAILED")
        );
        assert_eq!(
            decode(false, b"", b"ERROR: Video unavailable"),
            Err("UNAVAILABLE")
        );
        let valid = br#"{"formats":[{"protocol":"https","vcodec":"vp9"}]}"#;
        assert!(decode(true, valid, b"WARNING: connection failed for thumbnails").is_ok());
        assert_eq!(
            decode(true, valid, b"AGE_CHECK_REQUIRED"),
            Err("VERIFICATION_REQUIRED")
        );
    }

    #[tokio::test]
    async fn bounded_output_and_redacted_errors() {
        assert_eq!(read(&b"test"[..], 3).await, Err("INVALID_RESPONSE"));
        assert_eq!(read(&b"test"[..], 4).await.unwrap(), b"test");
        assert_eq!(failure(b"ERROR: Sign in to confirm"), "LOGIN_REQUIRED");
        assert_eq!(
            failure(b"Unable to download: HTTP Error 429"),
            "RATE_LIMITED"
        );
        assert_eq!(
            failure(b"HTTP Error 403: https://private.local"),
            "UNPLAYABLE"
        );
    }

    #[test]
    fn structured_verification_survives_incomplete_inventory() {
        let partial = br#"{"formats":[{"protocol":"https","acodec":"opus"}]}"#;
        for message in [
            "AGE_CHECK_REQUIRED",
            "Sign in to confirm your age",
            "Captcha challenge",
        ] {
            assert_eq!(
                decode(true, partial, message.as_bytes()),
                Err("VERIFICATION_REQUIRED")
            );
        }
        for message in ["LOGIN_REQUIRED", "age-restricted video"] {
            assert_eq!(
                decode(true, partial, message.as_bytes()),
                Err("LOGIN_REQUIRED")
            );
        }
    }
}
