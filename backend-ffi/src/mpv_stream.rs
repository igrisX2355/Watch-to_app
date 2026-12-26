use std::ffi::{c_char, c_int, c_void, CStr};
use std::sync::{Mutex, OnceLock};
use std::time::Duration;

use bytes::Bytes;
use reqwest::{header, Client, StatusCode, Url};
use tokio::sync::watch;

const BLOCK_SIZE: u64 = 1024 * 1024;
const LOADING_FAILED: c_int = -13;
const MEDIA_USER_AGENT: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";
static FAILURES: Mutex<Vec<(usize, u16)>> = Mutex::new(Vec::new());

#[no_mangle]
pub extern "C" fn watchto_mpv_take_status(handle: usize) -> u16 {
    let Ok(mut failures) = FAILURES.lock() else {
        return 0;
    };
    match failures.iter().position(|(owner, _)| *owner == handle) {
        Some(index) => failures.swap_remove(index).1,
        None => 0,
    }
}

#[repr(C)]
pub struct StreamInfo {
    cookie: *mut c_void,
    read: unsafe extern "C" fn(*mut c_void, *mut u8, u64) -> i64,
    seek: unsafe extern "C" fn(*mut c_void, i64) -> i64,
    size: unsafe extern "C" fn(*mut c_void) -> i64,
    close: unsafe extern "C" fn(*mut c_void),
    cancel: unsafe extern "C" fn(*mut c_void),
}

struct Stream {
    reader: Mutex<Reader>,
    cancelled: watch::Sender<bool>,
}

struct Reader {
    owner: usize,
    url: Url,
    block_size: u64,
    denied: bool,
    position: u64,
    length: Option<u64>,
    start: u64,
    block: Bytes,
}

fn media_url(uri: &str) -> Option<Url> {
    let url = Url::parse(&format!("https://{}", uri.strip_prefix("watchto://")?)).ok()?;
    media_endpoint(&url).then_some(url)
}

fn media_endpoint(url: &Url) -> bool {
    url.scheme() == "https"
        && url
            .host_str()
            .is_some_and(|host| host.ends_with(".googlevideo.com"))
        && url.path() == "/videoplayback"
        && url.port().is_none()
        && url.username().is_empty()
        && url.password().is_none()
}

fn parse_range(value: &str, requested: u64, limit: u64) -> Option<(u64, u64)> {
    let (range, total) = value.strip_prefix("bytes ")?.split_once('/')?;
    let (start, end) = range.split_once('-')?;
    let start: u64 = start.parse().ok()?;
    let end: u64 = end.parse().ok()?;
    let total: u64 = total.parse().ok()?;
    if start != requested || end < start || end > limit || end >= total || total > i64::MAX as u64 {
        return None;
    }
    Some((end - start + 1, total))
}

impl Reader {
    async fn fetch(&mut self) -> Option<()> {
        if self.denied {
            return None;
        }
        static CLIENT: OnceLock<Option<Client>> = OnceLock::new();
        let client = CLIENT
            .get_or_init(|| {
                Client::builder()
                    .timeout(Duration::from_secs(10))
                    .user_agent(MEDIA_USER_AGENT)
                    .referer(false)
                    .redirect(reqwest::redirect::Policy::custom(|attempt| {
                        if attempt.previous().len() <= 4 && media_endpoint(attempt.url()) {
                            attempt.follow()
                        } else {
                            attempt.stop()
                        }
                    }))
                    .build()
                    .ok()
            })
            .as_ref()?;
        let start = self.position;
        let block_size = if self.length.is_some() {
            self.block_size
        } else {
            self.block_size.min(256 * 1024)
        };
        let end = (start + block_size - 1).min(self.length.unwrap_or(u64::MAX) - 1);
        let response = client
            .get(self.url.clone())
            .header(header::RANGE, format!("bytes={start}-{end}"))
            .header(header::ACCEPT_ENCODING, "identity")
            .send()
            .await
            .ok()?;
        if response.status() != StatusCode::PARTIAL_CONTENT {
            self.denied = matches!(
                response.status(),
                StatusCode::FORBIDDEN | StatusCode::UNAUTHORIZED
            );
            if let Ok(mut failures) = FAILURES.lock() {
                if !failures.iter().any(|(owner, _)| *owner == self.owner) {
                    failures.push((self.owner, response.status().as_u16()));
                }
            }
            return None;
        }
        let range = response
            .headers()
            .get(header::CONTENT_RANGE)?
            .to_str()
            .ok()?;
        let (count, total) = parse_range(range, start, end)?;
        if self.length.is_some_and(|length| length != total)
            || response.content_length() != Some(count)
        {
            return None;
        }
        let block = response.bytes().await.ok()?;
        if block.len() as u64 != count {
            return None;
        }
        self.block = block;
        self.start = start;
        self.length = Some(total);
        Some(())
    }

    fn fill(&mut self, stream: &Stream) -> bool {
        let mut cancelled = stream.cancelled.subscribe();
        if *cancelled.borrow() {
            return false;
        }
        if (self.start..self.start + self.block.len() as u64).contains(&self.position) {
            return true;
        }
        super::rt().block_on(async {
            tokio::select! {
                _ = cancelled.changed() => false,
                result = self.fetch() => result.is_some(),
            }
        })
    }
}

#[no_mangle]
pub unsafe extern "C" fn watchto_mpv_open(
    user_data: *mut c_void,
    uri: *const c_char,
    info: *mut StreamInfo,
) -> c_int {
    if uri.is_null() || info.is_null() {
        return LOADING_FAILED;
    }
    let Some(url) = CStr::from_ptr(uri).to_str().ok().and_then(media_url) else {
        return LOADING_FAILED;
    };
    let stream = Box::new(Stream {
        reader: Mutex::new(Reader {
            owner: user_data as usize,
            denied: false,
            block_size: if url
                .query_pairs()
                .any(|(key, value)| key == "mime" && value.starts_with("audio/"))
            {
                128 * 1024
            } else if url.query_pairs().any(|(key, value)| {
                key == "clen"
                    && value
                        .parse::<u64>()
                        .is_ok_and(|size| size < 64 * BLOCK_SIZE)
            }) {
                256 * 1024
            } else {
                BLOCK_SIZE
            },
            url,
            position: 0,
            length: None,
            start: 0,
            block: Bytes::new(),
        }),
        cancelled: watch::channel(false).0,
    });
    info.write(StreamInfo {
        cookie: Box::into_raw(stream).cast(),
        read,
        seek,
        size,
        close,
        cancel,
    });
    0
}

unsafe extern "C" fn read(cookie: *mut c_void, buffer: *mut u8, size: u64) -> i64 {
    let stream = &*cookie.cast::<Stream>();
    let Ok(mut reader) = stream.reader.lock() else {
        return -1;
    };
    if size == 0
        || reader
            .length
            .is_some_and(|length| reader.position >= length)
    {
        return 0;
    }
    if buffer.is_null() || !reader.fill(stream) {
        return -1;
    }
    let offset = (reader.position - reader.start) as usize;
    let count = (reader.block.len() - offset).min(size as usize);
    std::ptr::copy_nonoverlapping(reader.block[offset..].as_ptr(), buffer, count);
    reader.position += count as u64;
    count as i64
}

unsafe extern "C" fn seek(cookie: *mut c_void, position: i64) -> i64 {
    let stream = &*cookie.cast::<Stream>();
    if position < 0 || *stream.cancelled.borrow() {
        return -1;
    }
    let Ok(mut reader) = stream.reader.lock() else {
        return -1;
    };
    reader.position = position as u64;
    position
}

unsafe extern "C" fn size(cookie: *mut c_void) -> i64 {
    let stream = &*cookie.cast::<Stream>();
    let Ok(mut reader) = stream.reader.lock() else {
        return -1;
    };
    if reader.length.is_none() && !reader.fill(stream) {
        return -1;
    }
    reader.length.map_or(-1, |length| length as i64)
}

unsafe extern "C" fn cancel(cookie: *mut c_void) {
    let stream = &*cookie.cast::<Stream>();
    stream.cancelled.send_replace(true);
}

unsafe extern "C" fn close(cookie: *mut c_void) {
    drop(Box::from_raw(cookie.cast::<Stream>()));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_partial_response_and_short_final_block() {
        assert_eq!(parse_range("bytes 128-255/256", 128, 511), Some((128, 256)));
        for bad in [
            "bytes 0-255/256",
            "bytes 128-256/256",
            "bytes 128-127/256",
            "bytes 128-512/800",
            "bytes */256",
        ] {
            assert_eq!(parse_range(bad, 128, 511), None);
        }
    }

    #[test]
    fn accepts_only_media_endpoints() {
        assert!(media_url("watchto://edge.googlevideo.com/videoplayback?itag=299").is_some());
        assert!(media_url("watchto://edge.googlevideo.com.example.com/videoplayback").is_none());
        assert!(media_url("watchto://edge.googlevideo.com/other").is_none());
        for invalid in [
            "http://edge.googlevideo.com/videoplayback",
            "https://example.com/videoplayback",
            "https://edge.googlevideo.com:8000/videoplayback",
            "https://name@edge.googlevideo.com/videoplayback",
        ] {
            assert!(!media_endpoint(&Url::parse(invalid).unwrap()));
        }
    }

    #[test]
    fn errors_are_consumed_once_by_the_right_player() {
        FAILURES.lock().unwrap().extend([(100, 403), (101, 503)]);
        assert_eq!(watchto_mpv_take_status(102), 0);
        assert_eq!(watchto_mpv_take_status(101), 503);
        assert_eq!(watchto_mpv_take_status(100), 403);
        assert_eq!(watchto_mpv_take_status(100), 0);
    }
}
