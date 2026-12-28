use crate::{rusttube, Result};
use serde_json::Value;
use std::process::{Output, Stdio};
use tokio::{io::AsyncReadExt, process::Command, sync::Semaphore};

#[cfg(windows)]
fn command() -> Result<Command> {
    #[cfg(not(test))]
    let root = crate::bundle_dir().ok_or("RUNTIME")?.join("yt-dlp");
    #[cfg(test)]
    let root =
        std::path::PathBuf::from(std::env::var_os("WATCHTO_TEST_HELPER_DIR").ok_or("RUNTIME")?);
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
    classify(stderr, false)
}

fn classify(stderr: &[u8], public_video: bool) -> &'static str {
    let text = String::from_utf8_lossy(stderr).to_ascii_lowercase();
    if text.contains("captcha challenge")
        || (rusttube::verification_requested(&text) && !text.contains("login_required"))
    {
        "VERIFICATION_REQUIRED"
    } else if rusttube::needs_sign_in(&text)
        || text.contains("sign in")
        || text.contains("private video")
        || text.contains("video is private")
        || text.contains("members-only")
        || text.contains("available to this channel's members")
    {
        "LOGIN_REQUIRED"
    } else if text.lines().any(|line| {
        (line.contains("http error 429") || line.contains("rate-limit"))
            && !(public_video && line.starts_with("warning: unable to download subtitles:"))
    }) {
        "RATE_LIMITED"
    } else if text.contains("http error 403") || text.contains("http error 401") {
        "UNPLAYABLE"
    } else if rusttube::is_unavailable(&text) {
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
    let formats = response["formats"]
        .as_array()
        .map(Vec::as_slice)
        .unwrap_or_default();
    let video = formats
        .iter()
        .filter(|item| {
            item["vcodec"]
                .as_str()
                .is_some_and(|codec| !codec.is_empty() && codec != "none")
                && item["has_drm"] != true
                && (item["url"].is_string() || item["manifest_url"].is_string())
                && matches!(
                    item["protocol"].as_str(),
                    Some("https" | "m3u8" | "m3u8_native")
                )
        })
        .count();
    let public = matches!(
        response["availability"].as_str(),
        Some("public" | "unlisted")
    );
    if std::env::var_os("WATCHTO_TEST_PUBLIC_VIDEO").is_some() {
        eprintln!(
            "Windows acquisition: helper=ok public={public} listed={} video_candidates={video}",
            formats.len()
        );
    }
    if !errors.is_empty() {
        match classify(errors, public && video != 0) {
            reason @ ("VERIFICATION_REQUIRED" | "LOGIN_REQUIRED" | "RATE_LIMITED") => {
                return Err(reason)
            }
            _ if video != 0 => (),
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

pub async fn lookup(id: &str) -> Result<Output> {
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
    if !status.success() && std::env::var_os("WATCHTO_TEST_PUBLIC_VIDEO").is_some() {
        eprintln!("Windows acquisition: helper=failed");
    }
    Ok(Output {
        status,
        stdout: data,
        stderr: errors,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn upstream_unavailability_is_distinct_from_verification() {
        assert_eq!(failure(b"Player (UNPLAYABLE)"), "UNAVAILABLE");
        assert_eq!(
            failure(b"Player (UNPLAYABLE): Confirm your age"),
            "VERIFICATION_REQUIRED"
        );
    }

    #[test]
    fn empty_inventory_with_verification_stops_before_selection() {
        for data in [br#"{"formats":[]}"#.as_slice(), br#"{}"#] {
            assert_eq!(
                decode(true, data, b"WARNING: Sign in to confirm you're not a bot"),
                Err("VERIFICATION_REQUIRED")
            );
            assert!(decode(true, data, b"").is_ok());
        }
    }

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
        let valid = br#"{"formats":[{"protocol":"https","vcodec":"vp9","url":"https://v.googlevideo.com/videoplayback"}]}"#;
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
    fn separate_subtitle_warning_does_not_reject_public_media() {
        let data = br#"{"availability":"public","formats":[{"protocol":"https","vcodec":"vp9","acodec":"opus","height":2160,"url":"https://v.googlevideo.com/videoplayback"}]}"#;
        let subtitles = b"WARNING: Unable to download subtitles: HTTP Error 429";
        assert!(decode(true, data, subtitles).is_ok());
        assert_eq!(decode(false, data, subtitles), Err("RATE_LIMITED"));
        assert_eq!(
            decode(true, data, b"WARNING: HTTP Error 429"),
            Err("RATE_LIMITED")
        );
        assert_eq!(
            decode(true, data, b"WARNING: Unable to download subtitles: HTTP Error 429\nWARNING: Sign in to confirm you're not a bot"),
            Err("VERIFICATION_REQUIRED")
        );
        assert_eq!(failure(b"This video has been removed"), "UNAVAILABLE");
        assert_eq!(failure(b"This video is private"), "LOGIN_REQUIRED");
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
