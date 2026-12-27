use std::time::Duration;

use reqwest::{header, Client, StatusCode};
use serde_json::{json, Value};

const WEB_VERSION: &str = "2.20251120.01.00";
const VISION_VERSION: &str = "1.02";
const VISION_UA: &str = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15";
const IOS_VERSION: &str = "20.10.4";
const IOS_UA: &str =
    "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)";

fn endpoint(url: &str) -> String {
    let parsed = reqwest::Url::parse(url).unwrap();
    format!("{}{}", parsed.host_str().unwrap_or("?"), parsed.path())
}

async fn post(client: &Client, endpoint: &str, body: &Value, headers: &[(&str, &str)]) -> Value {
    let mut req = client
        .post(format!(
            "https://www.youtube.com/youtubei/v1/{endpoint}?prettyPrint=false"
        ))
        .json(body);
    for (name, value) in headers {
        req = req.header(*name, *value);
    }
    let reply = req.send().await.unwrap();
    let status = reply.status();
    let text = reply.text().await.unwrap();
    if status != StatusCode::OK {
        println!("  {endpoint}: HTTP {status}");
    }
    serde_json::from_str(&text).unwrap_or_else(|_| json!({ "raw": text }))
}

async fn visitor(client: &Client) -> String {
    let body = json!({ "context": { "client": { "clientName": "WEB", "clientVersion": WEB_VERSION, "hl": "en", "gl": "US" } } });
    let reply = post(client, "visitor_id", &body, &[]).await;
    reply
        .pointer("/responseContext/visitorData")
        .and_then(Value::as_str)
        .unwrap_or_default()
        .to_string()
}

async fn player(client: &Client, id: &str, visitor: &str, vision: bool) -> Value {
    let (name, version, ua, cname) = if vision {
        ("VISIONOS", VISION_VERSION, VISION_UA, "101")
    } else {
        ("IOS", IOS_VERSION, IOS_UA, "5")
    };
    let mut client_ctx = json!({
        "clientName": name, "clientVersion": version,
        "deviceMake": "Apple", "deviceModel": "RealityDevice17,1",
        "osName": "visionOS", "osVersion": "26.5.23O471",
        "userAgent": ua, "hl": "en", "gl": "US",
    });
    if !visitor.is_empty() {
        client_ctx["visitorData"] = json!(visitor);
    }
    let body = json!({ "videoId": id, "contentCheckOk": true, "racyCheckOk": true, "context": { "client": client_ctx } });
    let mut headers = vec![
        ("User-Agent", ua),
        ("X-YouTube-Client-Name", cname),
        ("X-YouTube-Client-Version", version),
        ("Origin", "https://www.youtube.com"),
    ];
    if !visitor.is_empty() {
        headers.push(("X-Goog-Visitor-Id", visitor));
    }
    post(client, "player", &body, &headers).await
}

async fn fetch(client: &Client, url: &str, range: Option<(u64, u64)>) -> (StatusCode, usize) {
    let mut req = client.get(url).header(header::ACCEPT_ENCODING, "identity");
    if let Some((start, end)) = range {
        req = req.header(header::RANGE, format!("bytes={start}-{end}"));
    }
    match req.send().await {
        Ok(reply) => {
            let status = reply.status();
            let bytes = reply.bytes().await.map(|b| b.len()).unwrap_or(0);
            (status, bytes)
        }
        Err(error) => {
            println!("    request error: {}", error.without_url());
            (StatusCode::BAD_REQUEST, 0)
        }
    }
}

#[tokio::main]
async fn main() {
    let ids: Vec<String> = std::env::args().skip(1).collect();
    let client = Client::builder().timeout(Duration::from_secs(15)).build().unwrap();
    let vd = visitor(&client).await;
    println!(
        "visitorData: {}",
        if vd.is_empty() { "missing" } else { "ok" }
    );
    for id in ids {
        for vision in [true, false] {
            let label = if vision { "visionOS" } else { "iOS" };
            let data = player(&client, &id, &vd, vision).await;
            let status = data
                .pointer("/playabilityStatus/status")
                .and_then(Value::as_str)
                .unwrap_or("?");
            let reason = data
                .pointer("/playabilityStatus/reason")
                .and_then(Value::as_str)
                .unwrap_or("");
            let hls = data
                .pointer("/streamingData/hlsManifestUrl")
                .and_then(Value::as_str);
            let title = data
                .pointer("/videoDetails/title")
                .and_then(Value::as_str)
                .unwrap_or("");
            println!(
                "{id} {label}: {status} {reason} title={title:?} hls={}",
                hls.is_some()
            );
            let Some(hls) = hls else { continue };
            if let Ok(path) = std::env::var("WATCHTO_HLS_OUT") {
                let _ = std::fs::write(path, hls);
            }
            let (master_status, master_len) = fetch(&client, hls, None).await;
            println!("  master: {master_status} {master_len}B {}", endpoint(hls));
            let reply = client.get(hls).send().await.unwrap();
            let text = reply.text().await.unwrap_or_default();
            let variants: Vec<&str> = text
                .lines()
                .filter(|l| l.starts_with("#EXT-X-STREAM-INF"))
                .take(2)
                .collect();
            let uris: Vec<&str> = text
                .lines()
                .filter(|l| !l.is_empty() && !l.starts_with('#'))
                .take(3)
                .collect();
            println!(
                "  variants={} first-variant={}",
                variants.len(),
                variants
                    .first()
                    .map(|v| &v[..v.len().min(90)])
                    .unwrap_or("")
            );
            for uri in uris.iter().take(1) {
                let (status, len) = fetch(&client, uri, Some((0, 131071))).await;
                println!("  child playlist: {status} {len}B {}", endpoint(uri));
                if status == StatusCode::OK {
                    let child = client
                        .get(*uri)
                        .send()
                        .await
                        .unwrap()
                        .text()
                        .await
                        .unwrap_or_default();
                    if let Some(segment) =
                        child.lines().find(|l| !l.is_empty() && !l.starts_with('#'))
                    {
                        let (seg_status, seg_len) =
                            fetch(&client, segment, Some((0, 262143))).await;
                        println!("  first segment: {seg_status} {seg_len}B");
                    }
                }
            }
        }
    }
}
