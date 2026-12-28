use crate::{streams::media, Result};
use axum::{
    body::Body,
    extract::{Path, State},
    http::{header, HeaderMap, Method, StatusCode},
    response::{IntoResponse, Response},
    routing::get,
    Router,
};
use reqwest::Url;
use serde_json::{json, Value};
use std::{
    sync::{
        atomic::{AtomicU16, Ordering},
        mpsc::Sender,
        Arc, OnceLock,
    },
    time::Duration,
};
use tokio::net::TcpListener;
use tokio_util::sync::CancellationToken;

#[path = "playlist.rs"]
mod playlist;

type Delivery<T> = std::result::Result<T, u16>;
const INVALID: u16 = 598;
const NETWORK: u16 = 599;
const FIRST_CHUNK: u64 = 1 << 20;
const CHUNK: u64 = 8 << 20;

struct Relay {
    tracks: Vec<Url>,
    high_rate: bool,
    hls: Option<playlist::Hls>,
    status: Arc<AtomicU16>,
    stop: CancellationToken,
}

impl Relay {
    fn record(&self, code: u16) {
        if matches!(code, 401 | 403 | 429) {
            self.status.store(code, Ordering::Relaxed);
            self.stop.cancel();
            return;
        }
        if code != 416 && !self.stop.is_cancelled() {
            let _ = self
                .status
                .compare_exchange(0, code, Ordering::Relaxed, Ordering::Relaxed);
        }
    }
}

pub async fn serve(
    args: Value,
    sender: &Sender<String>,
    status: Arc<AtomicU16>,
    stop: CancellationToken,
) -> Result<()> {
    let playlist = args["hls"] == true;
    let high_rate = args["highRate"] == true && args["live"] != true;
    let parse = |value: &Value| {
        value
            .as_str()
            .and_then(|text| media(text, playlist))
            .and_then(|text| Url::parse(text).ok())
            .ok_or("INVALID_REQUEST")
    };
    let mut tracks = vec![parse(&args["video"])?];
    if !args["audio"].is_null() {
        tracks.push(parse(&args["audio"])?);
    }
    let listener = TcpListener::bind((std::net::Ipv4Addr::LOCALHOST, 0))
        .await
        .map_err(|_| "RUNTIME")?;
    let addr = listener.local_addr().map_err(|_| "RUNTIME")?;
    let path = format!("/{}", uuid::Uuid::new_v4().simple());
    let base = format!("http://{addr}{path}/");
    let hls = playlist.then(|| {
        playlist::Hls::new(
            &base,
            tracks.len(),
            args["live"] == true,
            args["startMs"].as_u64().unwrap_or(0) as f64 / 1000.0,
            high_rate.then(|| args["bitrate"].as_u64().unwrap_or(0)),
        )
    });
    let urls = if playlist {
        vec![format!("{base}master.m3u8")]
    } else {
        (0..tracks.len())
            .map(|index| format!("{base}{index}"))
            .collect()
    };
    let relay = Arc::new(Relay {
        tracks,
        high_rate,
        hls,
        status,
        stop: stop.clone(),
    });
    let router = Router::new()
        .route(&format!("{path}/{{name}}"), get(handle))
        .with_state(relay.clone());
    sender
        .send(json!({"data":{"urls":urls}}).to_string())
        .map_err(|_| "CANCELLED")?;
    if playlist && args["live"] != true {
        for index in 0..relay.tracks.len() {
            let source = relay.clone();
            tokio::spawn(async move {
                tokio::select! {
                    _ = source.stop.cancelled() => (),
                    result = playlist::load(&source, index) => {
                        if let Err(code) = result {
                            source.record(code);
                        }
                    },
                }
            });
        }
    }
    axum::serve(listener, router)
        .with_graceful_shutdown(stop.cancelled_owned())
        .await
        .map_err(|_| "RUNTIME")
}

fn trusted(url: &Url) -> bool {
    url.scheme() == "https"
        && url
            .host_str()
            .is_some_and(|host| host.ends_with(".googlevideo.com"))
        && url.port().is_none()
        && url.username().is_empty()
        && url.password().is_none()
        && url.fragment().is_none()
}

async fn upstream(url: &Url, range: Option<String>) -> Delivery<reqwest::Response> {
    static CLIENT: OnceLock<Option<reqwest::Client>> = OnceLock::new();
    let client = CLIENT
        .get_or_init(|| {
            reqwest::Client::builder()
                .connect_timeout(Duration::from_secs(6))
                .read_timeout(Duration::from_secs(10))
                .referer(false)
                .redirect(reqwest::redirect::Policy::custom(|attempt| {
                    if attempt.previous().len() <= 3 && trusted(attempt.url()) {
                        attempt.follow()
                    } else {
                        attempt.stop()
                    }
                }))
                .build()
                .ok()
        })
        .as_ref()
        .ok_or(NETWORK)?;
    let mut request = client
        .get(url.clone())
        .header(header::ACCEPT_ENCODING, "identity")
        .header(header::REFERER, "https://www.youtube.com/")
        .header(header::ORIGIN, "https://www.youtube.com");
    if let Some(range) = range {
        request = request.header(header::RANGE, range);
    }
    let response = request.send().await.map_err(|_| NETWORK)?;
    match response.status().as_u16() {
        200 | 206 => Ok(response),
        code @ 400..=599 => Err(code),
        _ => Err(INVALID),
    }
}

fn range(value: &str) -> Option<(u64, u64)> {
    let (first, last) = value.strip_prefix("bytes=")?.split_once('-')?;
    let first = first.parse::<u64>().ok()?;
    let last = if last.is_empty() {
        u64::MAX
    } else {
        last.parse().ok()?
    };
    (first <= last && first <= i64::MAX as u64).then_some((first, last))
}

async fn handle(
    State(relay): State<Arc<Relay>>,
    Path(name): Path<String>,
    method: Method,
    headers: HeaderMap,
) -> Response {
    let request = match headers.get(header::RANGE) {
        None => None,
        Some(value) => match value.to_str().ok().and_then(range) {
            Some(parsed) => Some(parsed),
            None => return StatusCode::RANGE_NOT_SATISFIABLE.into_response(),
        },
    };
    let result = tokio::select! {
        biased;
        _ = relay.stop.cancelled() => return StatusCode::GONE.into_response(),
        result = async {
            if let Some(hls) = &relay.hls {
                hls.response(&relay, &name, request).await
            } else if let Some(url) = name.parse::<usize>().ok().and_then(|index| relay.tracks.get(index)) {
                track(&relay, url.clone(), request, method == Method::HEAD).await
            } else { return Ok(StatusCode::NOT_FOUND.into_response()); }
        } => result,
    };
    let mut response = result.unwrap_or_else(|code| {
        relay.record(code);
        if code >= INVALID {
            StatusCode::BAD_GATEWAY
        } else {
            StatusCode::from_u16(code).unwrap_or(StatusCode::BAD_GATEWAY)
        }
        .into_response()
    });
    response
        .headers_mut()
        .insert(header::CACHE_CONTROL, "no-store".parse().unwrap());
    response
}

fn validate(value: &str, offset: u64, limit: u64) -> Option<(u64, u64)> {
    let (span, total) = value.strip_prefix("bytes ")?.split_once('/')?;
    let (start, end) = span.split_once('-')?;
    let end = end.parse::<u64>().ok()?;
    let total = total.parse::<u64>().ok()?;
    (start.parse::<u64>().ok()? == offset
        && offset <= end
        && end <= limit
        && end < total
        && total <= i64::MAX as u64)
        .then_some((end, total))
}

async fn block(url: &Url, start: u64, end: u64) -> Delivery<(reqwest::Response, u64, u64)> {
    let response = upstream(url, Some(format!("bytes={start}-{end}"))).await?;
    let (last, total) = response
        .headers()
        .get(header::CONTENT_RANGE)
        .and_then(|header| header.to_str().ok())
        .and_then(|text| validate(text, start, end))
        .ok_or(INVALID)?;
    if response.status() != StatusCode::PARTIAL_CONTENT
        || response
            .content_length()
            .is_some_and(|size| size != last - start + 1)
    {
        return Err(INVALID);
    }
    Ok((response, last, total))
}

fn headers(request: Option<(u64, u64)>, total: u64) -> Delivery<axum::http::response::Builder> {
    let mut builder = Response::builder().header(header::ACCEPT_RANGES, "bytes");
    let mut length = total;
    if let Some((first, limit)) = request {
        if first >= total {
            return Err(416);
        }
        let last = limit.min(total - 1);
        length = last - first + 1;
        builder = builder.status(206).header(
            header::CONTENT_RANGE,
            format!("bytes {first}-{last}/{total}"),
        );
    }
    Ok(builder.header(header::CONTENT_LENGTH, length))
}

async fn track(
    relay: &Arc<Relay>,
    url: Url,
    request: Option<(u64, u64)>,
    head: bool,
) -> Delivery<Response> {
    let (mut offset, limit) = request.unwrap_or((0, u64::MAX));
    let probe = if head {
        offset
    } else {
        limit.min(offset + FIRST_CHUNK - 1)
    };
    let (mut response, mut end, total) = block(&url, offset, probe).await?;
    let last = limit.min(total - 1);
    let mut builder = headers(request, total)?;
    if let Some(mime) = response.headers().get(header::CONTENT_TYPE) {
        builder = builder.header(header::CONTENT_TYPE, mime);
    }
    if head {
        return builder.body(Body::empty()).map_err(|_| INVALID);
    }
    let source = relay.clone();
    let body = async_stream::stream! {
        let mut retries = 0;
        let mut ahead = tokio::task::JoinSet::new();
        while offset <= last {
            if source.high_rate && end < last && ahead.is_empty() {
                let next_url = url.clone();
                let start = end + 1;
                let limit = last.min(end + CHUNK);
                let owner = source.clone();
                ahead.spawn(async move {
                    tokio::select! {
                        _ = owner.stop.cancelled() => Err(NETWORK),
                        result = block(&next_url, start, limit) => {
                            if let Err(code @ (401 | 403 | 429)) = result {
                                owner.record(code);
                            }
                            result
                        }
                    }
                });
            }
            let chunk = tokio::select! {
                _ = source.stop.cancelled() => break,
                result = response.chunk() => result,
            };
            match chunk {
                Ok(Some(bytes)) if bytes.len() as u64 <= end + 1 - offset => {
                    offset += bytes.len() as u64;
                    yield Ok::<_,std::io::Error>(bytes);
                    if offset <= end { continue; }
                    retries = 0;
                }
                Ok(Some(_)) => { source.record(INVALID); break; }
                _ if retries < 2 => {
                    retries += 1;
                    ahead.shutdown().await;
                }
                _ => { source.record(NETWORK); break; }
            }
            if offset > last { break; }
            let next = tokio::select! {
                _ = source.stop.cancelled() => break,
                result = async {
                    if let Some(part) = ahead.join_next().await {
                        match part {
                            Ok(Err(NETWORK)) | Err(_) => (),
                            Ok(result) => return result,
                        }
                    }
                    block(&url, offset, last.min(offset + CHUNK - 1)).await
                } => result,
            };
            match next {
                Ok((part, boundary, size)) if size == total => { response = part; end = boundary; }
                Ok(_) => { source.record(INVALID); break; }
                Err(code) => { source.record(code); break; }
            }
        }
        if offset <= last { yield Err(std::io::ErrorKind::UnexpectedEof.into()); }
    };
    builder.body(Body::from_stream(body)).map_err(|_| INVALID)
}

#[cfg(test)]
pub(crate) async fn fixture_relay() -> ([String; 2], CancellationToken) {
    let selected = crate::streams::fixture_selection().await;
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let base = format!("http://{}", listener.local_addr().unwrap());
    let tracks = ["streamUrl", "audioUrl"].map(|key| {
        let url = Url::parse(selected[key].as_str().unwrap()).unwrap();
        Url::parse(&format!("{base}/origin/{}", url.query().unwrap())).unwrap()
    });
    let stop = CancellationToken::new();
    let relay = Arc::new(Relay {
        tracks: tracks.into(),
        high_rate: true,
        hls: None,
        status: Arc::default(),
        stop: stop.clone(),
    });
    let routes = Router::new()
        .route("/relay/{name}", get(handle))
        .route("/origin/{name}", get(fixture_range))
        .with_state(relay);
    let shutdown = stop.clone().cancelled_owned();
    tokio::spawn(async move {
        axum::serve(listener, routes)
            .with_graceful_shutdown(shutdown)
            .await
            .unwrap();
    });
    ([format!("{base}/relay/0"), format!("{base}/relay/1")], stop)
}

#[cfg(test)]
async fn fixture_range(Path(name): Path<String>, request: HeaderMap) -> Response {
    let (mime, bytes): (_, &[u8]) = match name.as_str() {
        "video" => (
            "video/webm",
            include_bytes!("../../../test/fixtures/blank-2160p.webm"),
        ),
        "audio" => (
            "audio/mp4",
            include_bytes!("../../../test/fixtures/silence.m4a"),
        ),
        _ => return StatusCode::NOT_FOUND.into_response(),
    };
    let (start, limit) = range(request[header::RANGE].to_str().unwrap()).unwrap();
    let total = bytes.len() as u64;
    if start >= total {
        return StatusCode::RANGE_NOT_SATISFIABLE.into_response();
    }
    let end = limit.min(total - 1);
    Response::builder()
        .status(206)
        .header(header::CONTENT_TYPE, mime)
        .header(
            header::CONTENT_RANGE,
            format!("bytes {start}-{end}/{total}"),
        )
        .body(Body::from(&bytes[start as usize..=end as usize]))
        .unwrap()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Mutex;

    #[test]
    fn ranges_require_matching_offsets_and_totals() {
        assert_eq!(validate("bytes 128-255/256", 128, 511), Some((255, 256)));
        for bad in [
            "bytes 0-255/256",
            "bytes 128-256/256",
            "bytes 128-127/256",
            "bytes 128-512/600",
            "bytes 128-255/*",
        ] {
            assert_eq!(validate(bad, 128, 511), None);
        }
        assert!(range("bytes=4-2").is_none());
        assert!(range("bytes=0-2,4-6").is_none());
    }

    #[tokio::test]
    async fn selected_pair_round_trips_through_production_range_handler() {
        let ([video, audio], stop) = fixture_relay().await;
        for (url, expected) in [
            (
                video,
                &include_bytes!("../../../test/fixtures/blank-2160p.webm")[..],
            ),
            (
                audio,
                &include_bytes!("../../../test/fixtures/silence.m4a")[..],
            ),
        ] {
            let response = upstream(&Url::parse(&url).unwrap(), None).await.unwrap();
            assert_eq!(response.bytes().await.unwrap().as_ref(), expected);
            let (response, end, total) = block(&Url::parse(&url).unwrap(), 32, 63).await.unwrap();
            assert_eq!((end, total), (63, expected.len() as u64));
            assert_eq!(response.bytes().await.unwrap().as_ref(), &expected[32..64]);
        }
        stop.cancel();
    }

    #[tokio::test]
    async fn high_rate_overlaps_one_range_before_the_first_body_finishes() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let url: Url = format!("http://{}/video", listener.local_addr().unwrap())
            .parse()
            .unwrap();
        let released = Arc::new(tokio::sync::Notify::new());
        let arrived = Arc::new(tokio::sync::Notify::new());
        let first_gate = released.clone();
        let next_gate = arrived.clone();
        let routes = Router::new().route(
            "/video",
            get(move |headers: HeaderMap| {
                let first_gate = first_gate.clone();
                let next_gate = next_gate.clone();
                async move {
                    let (start, _) = range(headers[header::RANGE].to_str().unwrap()).unwrap();
                    let body = if start == 0 {
                        Body::from_stream(async_stream::stream! {
                            yield Ok::<_, std::io::Error>(bytes::Bytes::from_static(b"a"));
                            first_gate.notified().await;
                            yield Ok(bytes::Bytes::from_static(b"b"));
                        })
                    } else {
                        next_gate.notify_one();
                        Body::from("cd")
                    };
                    Response::builder()
                        .status(206)
                        .header(
                            header::CONTENT_RANGE,
                            format!("bytes {start}-{}/4", start + 1),
                        )
                        .body(body)
                        .unwrap()
                }
            }),
        );
        let fixture = tokio::spawn(async move {
            axum::serve(listener, routes).await.unwrap();
        });
        let relay = Arc::new(Relay {
            high_rate: true,
            tracks: vec![url.clone()],
            hls: None,
            status: Arc::new(AtomicU16::new(0)),
            stop: CancellationToken::new(),
        });
        let response = track(&relay, url, None, false).await.unwrap();
        let body = tokio::spawn(axum::body::to_bytes(response.into_body(), 4));
        tokio::time::timeout(Duration::from_secs(2), arrived.notified())
            .await
            .unwrap();
        released.notify_one();
        assert_eq!(body.await.unwrap().unwrap().as_ref(), b"abcd");
        fixture.abort();
    }

    #[tokio::test]
    async fn bounded_reads_seek_denial_and_cancellation() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let base = format!("http://{}", listener.local_addr().unwrap());
        let requests = Arc::new(Mutex::new(Vec::new()));
        let observed = requests.clone();
        let total = FIRST_CHUNK + CHUNK + 5;
        let routes = Router::new()
            .route(
                "/file",
                get(move |headers: HeaderMap| async move {
                    let (first, last) = range(headers[header::RANGE].to_str().unwrap()).unwrap();
                    let last = last.min(total - 1);
                    observed.lock().unwrap().push((first, last));
                    Response::builder()
                        .status(206)
                        .header(
                            header::CONTENT_RANGE,
                            format!("bytes {first}-{last}/{total}"),
                        )
                        .body(Body::from(vec![1; (last - first + 1) as usize]))
                        .unwrap()
                }),
            )
            .route("/denied", get(|| async { StatusCode::FORBIDDEN }));
        let fixture = tokio::spawn(async move {
            axum::serve(listener, routes).await.unwrap();
        });
        let relay = Arc::new(Relay {
            high_rate: false,
            tracks: vec![
                format!("{base}/file").parse().unwrap(),
                format!("{base}/denied").parse().unwrap(),
            ],
            hls: None,
            status: Arc::new(AtomicU16::new(0)),
            stop: CancellationToken::new(),
        });
        let response = track(&relay, relay.tracks[0].clone(), None, false)
            .await
            .unwrap();
        let bytes = axum::body::to_bytes(response.into_body(), total as usize)
            .await
            .unwrap();
        assert_eq!(bytes.len(), total as usize);
        assert_eq!(
            *requests.lock().unwrap(),
            [
                (0, FIRST_CHUNK - 1),
                (FIRST_CHUNK, FIRST_CHUNK + CHUNK - 1),
                (FIRST_CHUNK + CHUNK, total - 1)
            ]
        );
        let seek = track(&relay, relay.tracks[0].clone(), Some((210, 440)), false)
            .await
            .unwrap();
        assert_eq!(seek.status(), 206);
        assert_eq!(
            axum::body::to_bytes(seek.into_body(), 231)
                .await
                .unwrap()
                .len(),
            231
        );
        let call = |name: &str| {
            handle(
                State(relay.clone()),
                Path(name.to_owned()),
                Method::GET,
                HeaderMap::new(),
            )
        };
        assert_eq!(call("1").await.status(), 403);
        assert_eq!(relay.status.load(Ordering::Relaxed), 403);
        assert!(relay.stop.is_cancelled());
        assert_eq!(call("0").await.status(), 410);
        fixture.abort();
    }
}
