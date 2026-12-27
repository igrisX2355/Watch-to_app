use rustypipe::client::RustyPipe;
use rustypipe::model::{traits::YtStream, VideoItem};
use serde::Serialize;
use serde_json::json;
use tiny_http::{Header, Method, Request, Response, Server, StatusCode};

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct VideoDto {
    id: String,
    title: String,
    channel: String,
    duration_sec: u32,
    thumbnail: String,
    viewers: u64,
    is_live: bool,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct StreamDto {
    id: String,
    title: String,
    channel: String,
    duration_sec: u32,
    thumbnail: String,
    is_live: bool,
    stream_url: String,
    quality: String,
    mime: String,
    expires_in_seconds: u32,
}

fn best_thumb(v: &VideoItem) -> String {
    v.thumbnail
        .iter()
        .max_by_key(|t| t.width)
        .map(|t| t.url.clone())
        .unwrap_or_default()
}

fn to_dto(v: &VideoItem) -> VideoDto {
    VideoDto {
        id: v.id.clone(),
        title: v.name.clone(),
        channel: v
            .channel
            .as_ref()
            .map(|c| c.name.clone())
            .unwrap_or_else(|| "YouTube".into()),
        duration_sec: v.duration.unwrap_or(0),
        thumbnail: best_thumb(v),
        viewers: v.view_count.unwrap_or(0),
        is_live: v.duration.is_none(),
    }
}

fn query_param(url: &str, key: &str) -> Option<String> {
    let q = url.split_once('?').map(|(_, q)| q)?;
    for pair in q.split('&') {
        let (k, v) = pair.split_once('=').unwrap_or((pair, ""));
        if k == key {
            return Some(urldecode(v));
        }
    }
    None
}

fn urldecode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'+' => {
                out.push(b' ');
                i += 1;
            }
            b'%' if i + 2 < bytes.len() => {
                let hex = std::str::from_utf8(&bytes[i + 1..i + 3]).unwrap_or("");
                if let Ok(b) = u8::from_str_radix(hex, 16) {
                    out.push(b);
                    i += 3;
                } else {
                    out.push(bytes[i]);
                    i += 1;
                }
            }
            b => {
                out.push(b);
                i += 1;
            }
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn valid_video_id(id: &str) -> bool {
    id.len() == 11
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-'))
}

fn respond(request: Request, code: u16, body: String) {
    let mut resp = Response::from_string(body).with_status_code(StatusCode(code));
    for (k, v) in [
        ("Content-Type", "application/json"),
        ("Access-Control-Allow-Origin", "*"),
        ("Access-Control-Allow-Methods", "GET, OPTIONS"),
        ("Access-Control-Allow-Headers", "*"),
    ] {
        if let Ok(h) = Header::from_bytes(k.as_bytes(), v.as_bytes()) {
            resp.add_header(h);
        }
    }
    let _ = request.respond(resp);
}

fn main() {
    let addr = std::env::var("WATCHTO_BACKEND_ADDR").unwrap_or_else(|_| "0.0.0.0:8787".to_string());
    let server = Server::http(&addr).expect("failed to bind backend port");
    println!("watchto-backend listening on http://{addr}");
    let rt = tokio::runtime::Runtime::new().expect("tokio runtime");
    let rp = RustyPipe::new();

    for request in server.incoming_requests() {
        let method = request.method().clone();
        let url = request.url().to_string();
        if method == Method::Options {
            respond(request, 204, String::new());
            continue;
        }
        if method != Method::Get {
            respond(
                request,
                405,
                json!({ "error": "method not allowed" }).to_string(),
            );
            continue;
        }
        let path = url.split('?').next().unwrap_or(&url).to_string();

        if path == "/health" {
            respond(
                request,
                200,
                json!({ "ok": true, "engine": "rustypipe" }).to_string(),
            );
        } else if path == "/api/trending" {
            // YouTube's trending tab is region-gated and frequently returns
            // "invalid argument"; fall back to a popular search so the shelf is
            // never empty.
            let items: Vec<VideoItem> = match rt.block_on(async { rp.query().trending().await }) {
                Ok(v) if !v.is_empty() => v,
                _ => match rt.block_on(async {
                    rp.query()
                        .search::<VideoItem, _>("popular official trailers 4k")
                        .await
                }) {
                    Ok(res) => res.items.items,
                    Err(e) => {
                        respond(request, 502, json!({ "error": e.to_string() }).to_string());
                        continue;
                    }
                },
            };
            let dtos: Vec<VideoDto> = items.iter().map(to_dto).collect();
            respond(request, 200, serde_json::to_string(&dtos).unwrap());
        } else if path == "/api/search" {
            let q = query_param(&url, "q").unwrap_or_default();
            match rt.block_on(async { rp.query().search::<VideoItem, _>(&q).await }) {
                Ok(res) => {
                    let dtos: Vec<VideoDto> = res.items.items.iter().map(to_dto).collect();
                    respond(request, 200, serde_json::to_string(&dtos).unwrap());
                }
                Err(e) => respond(request, 502, json!({ "error": e.to_string() }).to_string()),
            }
        } else if let Some(id) = path.strip_prefix("/api/video/") {
            if !valid_video_id(id) {
                respond(
                    request,
                    400,
                    json!({ "error": "invalid video ID" }).to_string(),
                );
                continue;
            }
            match rt.block_on(async { rp.query().video_details(id).await }) {
                Ok(video) => {
                    let dto = VideoDto {
                        id: video.id,
                        title: video.name,
                        channel: video.channel.name,
                        duration_sec: 0,
                        thumbnail: format!("https://i.ytimg.com/vi/{id}/hqdefault.jpg"),
                        viewers: video.view_count,
                        is_live: video.is_live,
                    };
                    respond(request, 200, serde_json::to_string(&dto).unwrap());
                }
                Err(e) => respond(request, 502, json!({ "error": e.to_string() }).to_string()),
            }
        } else if let Some(id) = path.strip_prefix("/api/stream/") {
            if !valid_video_id(id) {
                respond(request, 400, json!({ "error": "invalid video ID" }).to_string());
                continue;
            }
            match rt.block_on(async { rp.query().player(id).await }) {
                Ok(p) => {
                    let best = p.video_streams.iter().max_by_key(|s| (s.height, s.bitrate));
                    let (url, quality, mime) = match (best, &p.hls_manifest_url) {
                        (Some(s), _) => (s.url.clone(), s.quality.clone(), s.mime.clone()),
                        (None, Some(hls)) => (hls.clone(), "auto".into(), "application/x-mpegURL".into()),
                        (None, None) => {
                            respond(request, 502, json!({ "error": "no playable stream" }).to_string());
                            continue;
                        }
                    };
                    let thumb = p.details.thumbnail.iter().max_by_key(|t| t.width)
                        .map(|t| t.url.clone())
                        .unwrap_or_else(|| format!("https://i.ytimg.com/vi/{id}/hqdefault.jpg"));
                    let dto = StreamDto {
                        id: p.details.id.clone(),
                        title: p.details.name.clone().unwrap_or_else(|| "YouTube video".into()),
                        channel: p.details.channel_name.clone().unwrap_or_else(|| "YouTube".into()),
                        duration_sec: p.details.duration,
                        thumbnail: thumb,
                        is_live: p.details.is_live,
                        stream_url: url,
                        quality,
                        mime,
                        expires_in_seconds: p.expires_in_seconds,
                    };
                    respond(request, 200, serde_json::to_string(&dto).unwrap());
                }
                Err(e) => respond(request, 502, json!({ "error": e.to_string() }).to_string()),
            }
        } else {
            respond(request, 404, json!({ "error": "not found" }).to_string());
        }
    }
}
