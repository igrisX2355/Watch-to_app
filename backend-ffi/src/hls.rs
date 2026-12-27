//! RustTube-style anonymous Innertube HLS resolution.
//!
//! YouTube cuts anonymous adaptive (`videoplayback`) URLs off after ~1 MB
//! without a PO token, which broke long playback. The Apple (visionOS / iOS)
//! clients return an `hlsManifestUrl` instead; its segments are not subject to
//! that cutoff. We take the master manifest, pick the requested variant plus its
//! matching audio rendition, and hand libmpv a minimal local master playlist.

use std::collections::VecDeque;
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

use reqwest::{header, Client, StatusCode};
use serde_json::{json, Value};

const WEB_VERSION: &str = "2.20251120.01.00";
const LOGIN_REQUIRED: &str = "LOGIN_REQUIRED";
const VISION_VERSION: &str = "1.02";
const VISION_UA: &str = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15";
const IOS_VERSION: &str = "20.10.4";
const IOS_UA: &str =
    "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)";
const VR_VERSION: &str = "1.65.10";
const VR_UA: &str = "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip";

fn client() -> &'static Client {
    static C: OnceLock<Client> = OnceLock::new();
    C.get_or_init(|| {
        Client::builder()
            .timeout(Duration::from_secs(15))
            .referer(false)
            .build()
            .expect("reqwest client")
    })
}

async fn post_player(
    endpoint: &str,
    body: &Value,
    headers: &[(&str, String)],
) -> Result<Value, String> {
    let mut request = client()
        .post(format!(
            "https://www.youtube.com/youtubei/v1/{endpoint}?prettyPrint=false"
        ))
        .json(body);
    for (name, value) in headers {
        request = request.header(*name, value);
    }
    let reply = request
        .send()
        .await
        .map_err(|error| error.without_url().to_string())?;
    let status = reply.status();
    let text = reply
        .text()
        .await
        .map_err(|error| error.without_url().to_string())?;
    if status != StatusCode::OK {
        return Err(format!("player HTTP {status}"));
    }
    serde_json::from_str(&text).map_err(|_| "invalid player response".to_string())
}

async fn visitor_data() -> Option<String> {
    static VD: OnceLock<Mutex<Option<(String, Instant)>>> = OnceLock::new();
    let cache = VD.get_or_init(|| Mutex::new(None));
    if let Some((value, at)) = cache.lock().ok().and_then(|guard| guard.clone()) {
        if at.elapsed() < Duration::from_secs(6 * 3600) {
            return Some(value);
        }
    }
    let body = json!({ "context": { "client": { "clientName": "WEB", "clientVersion": WEB_VERSION, "hl": "en", "gl": "US" } } });
    let reply = post_player("visitor_id", &body, &[]).await.ok()?;
    let value = reply
        .pointer("/responseContext/visitorData")?
        .as_str()?
        .to_string();
    if let Ok(mut guard) = cache.lock() {
        *guard = Some((value.clone(), Instant::now()));
    }
    Some(value)
}

fn playability_error(value: &Value) -> Option<String> {
    let status = value.pointer("/playabilityStatus/status")?.as_str()?;
    match status {
        "OK" => return None,
        LOGIN_REQUIRED => return Some(LOGIN_REQUIRED.to_string()),
        _ => {}
    }
    let reason = value
        .pointer("/playabilityStatus/reason")
        .and_then(Value::as_str)
        .unwrap_or("");
    Some(format!("{status} {reason}").trim().to_string())
}

async fn visionos(id: &str) -> Result<Value, String> {
    let vd = visitor_data().await.unwrap_or_default();
    let mut ctx = json!({
        "clientName": "VISIONOS", "clientVersion": VISION_VERSION,
        "deviceMake": "Apple", "deviceModel": "RealityDevice17,1",
        "osName": "visionOS", "osVersion": "26.5.23O471",
        "userAgent": VISION_UA, "hl": "en", "gl": "US",
    });
    if !vd.is_empty() {
        ctx["visitorData"] = json!(vd);
    }
    let body = json!({ "videoId": id, "contentCheckOk": true, "racyCheckOk": true, "context": { "client": ctx } });
    let mut headers = vec![
        ("User-Agent", VISION_UA.to_string()),
        ("X-YouTube-Client-Name", "101".to_string()),
        ("X-YouTube-Client-Version", VISION_VERSION.to_string()),
        ("Origin", "https://www.youtube.com".to_string()),
    ];
    if !vd.is_empty() {
        headers.push(("X-Goog-Visitor-Id", vd));
    }
    post_player("player", &body, &headers).await
}

async fn ios(id: &str) -> Result<Value, String> {
    let vd = visitor_data().await.unwrap_or_default();
    let mut ctx = json!({
        "clientName": "IOS", "clientVersion": IOS_VERSION,
        "deviceMake": "Apple", "deviceModel": "iPhone16,2",
        "osName": "iPhone", "osVersion": "18.3.2.22D82",
        "userAgent": IOS_UA, "hl": "en", "gl": "US",
    });
    if !vd.is_empty() {
        ctx["visitorData"] = json!(vd);
    }
    let body = json!({ "videoId": id, "contentCheckOk": true, "racyCheckOk": true, "context": { "client": ctx } });
    let mut headers = vec![
        ("User-Agent", IOS_UA.to_string()),
        ("X-YouTube-Client-Name", "5".to_string()),
        ("X-YouTube-Client-Version", IOS_VERSION.to_string()),
        ("Origin", "https://www.youtube.com".to_string()),
    ];
    if !vd.is_empty() {
        headers.push(("X-Goog-Visitor-Id", vd));
    }
    post_player("player", &body, &headers).await
}

async fn android_vr(id: &str) -> Result<Value, String> {
    let vd = visitor_data().await.unwrap_or_default();
    let mut ctx = json!({
        "clientName": "ANDROID_VR", "clientVersion": VR_VERSION,
        "deviceMake": "Oculus", "deviceModel": "Quest 3",
        "androidSdkVersion": 32, "osName": "Android", "osVersion": "12L",
        "hl": "en", "gl": "US",
    });
    if !vd.is_empty() {
        ctx["visitorData"] = json!(vd);
    }
    let body = json!({ "videoId": id, "contentCheckOk": true, "racyCheckOk": true, "context": { "client": ctx } });
    let mut headers = vec![
        ("User-Agent", VR_UA.to_string()),
        ("X-YouTube-Client-Name", "28".to_string()),
        ("X-YouTube-Client-Version", VR_VERSION.to_string()),
        ("Origin", "https://www.youtube.com".to_string()),
    ];
    if !vd.is_empty() {
        headers.push(("X-Goog-Visitor-Id", vd));
    }
    post_player("player", &body, &headers).await
}

fn attr(line: &str, key: &str) -> Option<String> {
    let mut search = line;
    loop {
        let at = search.find(&format!("{key}="))?;
        let before = search[..at].chars().last();
        let rest = &search[at + key.len() + 1..];
        if matches!(before, Some(':') | Some(',')) {
            return Some(match rest.strip_prefix('"') {
                Some(quoted) => quoted.split('"').next()?.to_string(),
                None => rest.split(',').next()?.to_string(),
            });
        }
        search = rest;
    }
}

struct Variant {
    line: String,
    uri: String,
    height: u32,
    width: u32,
    fps: f64,
    bitrate: u64,
    audio_group: Option<String>,
    avc: bool,
    sdr: bool,
}

struct Audio {
    line: String,
    group: String,
    name: String,
    uri: String,
    original: bool,
    default: bool,
}

fn parse_master(text: &str) -> (Vec<Variant>, Vec<Audio>) {
    let lines: Vec<&str> = text
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty())
        .collect();
    let mut variants = Vec::new();
    let mut audios = Vec::new();
    let mut i = 0;
    while i < lines.len() {
        let line = lines[i];
        if line.starts_with("#EXT-X-STREAM-INF") {
            if let Some(uri) = lines.get(i + 1).filter(|u| !u.starts_with('#')) {
                let resolution = attr(line, "RESOLUTION").unwrap_or_default();
                let (width, height) = resolution
                    .split_once('x')
                    .map(|(w, h)| (w.parse().unwrap_or(0), h.parse().unwrap_or(0)))
                    .unwrap_or((0, 0));
                let codecs = attr(line, "CODECS").unwrap_or_default().to_lowercase();
                variants.push(Variant {
                    line: line.to_string(),
                    uri: uri.to_string(),
                    width,
                    height,
                    fps: attr(line, "FRAME-RATE")
                        .and_then(|f| f.parse().ok())
                        .unwrap_or(0.0),
                    bitrate: attr(line, "BANDWIDTH")
                        .and_then(|b| b.parse().ok())
                        .unwrap_or(0),
                    audio_group: attr(line, "AUDIO"),
                    avc: codecs.starts_with("avc1") || codecs.contains(",avc1"),
                    sdr: !line.contains("VIDEO-RANGE=PQ") && !line.contains("VIDEO-RANGE=HLG"),
                });
                i += 2;
                continue;
            }
        } else if line.starts_with("#EXT-X-MEDIA") && attr(line, "TYPE").as_deref() == Some("AUDIO")
        {
            let name = attr(line, "NAME").unwrap_or_default();
            let original = line.contains("acont=original")
                || line.contains("acont%3Doriginal")
                || name.to_lowercase().contains("original");
            audios.push(Audio {
                line: line.to_string(),
                group: attr(line, "GROUP-ID").unwrap_or_default(),
                name,
                uri: attr(line, "URI").unwrap_or_default(),
                original,
                default: attr(line, "DEFAULT").as_deref() == Some("YES"),
            });
        }
        i += 1;
    }
    audios.retain(|audio| !audio.group.is_empty() && audio.uri.starts_with("https://"));
    variants.retain(|variant| {
        variant.width > 0
            && variant.height > 0
            && variant.uri.starts_with("https://")
            && variant
                .audio_group
                .as_deref()
                .is_none_or(|group| pick_audio(&audios, group).is_some())
    });
    (variants, audios)
}

fn pick_variant(variants: &[Variant], max_height: u32) -> Option<&Variant> {
    let fits: Vec<&Variant> = variants
        .iter()
        .filter(|v| max_height == 0 || v.height <= max_height)
        .collect();
    let pool = if fits.is_empty() {
        variants
            .iter()
            .filter(|v| v.height == variants.iter().map(|x| x.height).min().unwrap_or(0))
            .collect()
    } else {
        fits
    };
    pool.into_iter().max_by(|a, b| {
        (a.height, a.avc, a.sdr, a.fps as u32, a.bitrate).cmp(&(
            b.height,
            b.avc,
            b.sdr,
            b.fps as u32,
            b.bitrate,
        ))
    })
}

fn pick_audio<'a>(audios: &'a [Audio], group: &str) -> Option<&'a Audio> {
    let in_group: Vec<&Audio> = audios.iter().filter(|a| a.group == group).collect();
    in_group
        .iter()
        .copied()
        .find(|a| a.original)
        .or_else(|| in_group.iter().copied().find(|a| a.default))
        .or_else(|| in_group.first().copied())
}

fn assemble(header_variant: &Variant, audio: Option<&Audio>) -> String {
    let mut out = String::from("#EXTM3U\n#EXT-X-VERSION:6\n");
    if let Some(audio) = audio {
        out.push_str(&audio.line);
        out.push('\n');
    }
    out.push_str(&header_variant.line);
    out.push('\n');
    out.push_str(&header_variant.uri);
    out.push('\n');
    out
}

async fn fetch_master(url: &str) -> Result<String, String> {
    let reply = client()
        .get(url)
        .header(header::USER_AGENT, VISION_UA)
        .header(header::REFERER, "https://www.youtube.com/")
        .header(header::ORIGIN, "https://www.youtube.com")
        .send()
        .await
        .map_err(|error| error.without_url().to_string())?;
    if reply.status() != StatusCode::OK {
        return Err(format!("master HTTP {}", reply.status()));
    }
    reply
        .text()
        .await
        .map_err(|error| error.without_url().to_string())
}

fn quality_label(height: u32) -> String {
    match height {
        0..=240 => "240p",
        241..=360 => "360p",
        361..=480 => "480p",
        481..=720 => "720p",
        721..=1080 => "1080p",
        1081..=1440 => "1440p",
        _ => "2160p",
    }
    .to_string()
}

struct Manifest {
    variants: Vec<Variant>,
    audios: Vec<Audio>,
    details: Value,
    source: &'static str,
}

impl Manifest {
    fn live(&self) -> bool {
        self.details["isLive"].as_bool().unwrap_or(false)
    }

    fn select(&self, id: &str, max_height: u32) -> Result<Value, String> {
        let variant =
            pick_variant(&self.variants, max_height).ok_or_else(|| "no HLS variant".to_string())?;
        let audio = variant
            .audio_group
            .as_deref()
            .and_then(|group| pick_audio(&self.audios, group));
        Ok(json!({
            "id": id,
            "title": self.details["title"].as_str().unwrap_or("YouTube video"),
            "channel": self.details["author"].as_str().unwrap_or("YouTube"),
            "durationSec": self.details["lengthSeconds"].as_str().and_then(|text| text.parse::<u64>().ok()).unwrap_or(0),
            "thumbnail": format!("https://i.ytimg.com/vi/{id}/hqdefault.jpg"),
            "isLive": self.live(),
            "fromYoutube": true,
            "hlsUrl": variant.uri,
            "hlsMaster": assemble(variant, audio),
            "hlsAudioUrl": audio.map(|track| &track.uri),
            "hlsAudioName": audio.map(|track| &track.name),
            "quality": quality_label(variant.height),
            "resolution": format!("{}x{}", variant.width, variant.height),
            "mime": "application/vnd.apple.mpegurl",
            "source": self.source,
        }))
    }
}

type Slot = Arc<Mutex<Option<(Instant, Manifest)>>>;
static MANIFESTS: Mutex<VecDeque<(String, Slot)>> = Mutex::new(VecDeque::new());
const CACHE_TTL: Duration = Duration::from_secs(4 * 3600);

pub fn invalidate(id: &str) {
    if let Ok(mut cache) = MANIFESTS.lock() {
        cache.retain(|(key, _)| key != id);
    }
}

fn cached_dto(
    id: &str,
    max_height: u32,
    load: impl FnOnce() -> Result<Manifest, String>,
) -> Result<Value, String> {
    let slot = {
        let mut cache = MANIFESTS.lock().map_err(|_| "cache unavailable")?;
        let slot = cache
            .iter()
            .position(|(key, _)| key == id)
            .and_then(|index| cache.remove(index))
            .map(|(_, entry)| entry)
            .unwrap_or_default();
        cache.push_front((id.to_string(), Arc::clone(&slot)));
        cache.truncate(12);
        slot
    };
    let mut entry = slot.lock().map_err(|_| "manifest unavailable")?;
    if let Some((at, manifest)) = entry.as_ref() {
        if at.elapsed() < CACHE_TTL {
            return manifest.select(id, max_height);
        }
    }
    *entry = None;
    let manifest = load()?;
    let dto = manifest.select(id, max_height)?;
    if !manifest.live() {
        *entry = Some((Instant::now(), manifest));
    }
    Ok(dto)
}

async fn resolve(id: &str) -> Result<Manifest, String> {
    resolve_with(|source| resolve_client(id, source)).await
}

async fn resolve_with<F>(mut attempt: impl FnMut(&'static str) -> F) -> Result<Manifest, String>
where
    F: std::future::Future<Output = Result<Manifest, String>>,
{
    let mut errors = Vec::new();
    let clients = [("visionos", 9), ("ios", 5), ("android_vr", 4)];
    let mut denied = 0;
    for (source, seconds) in clients {
        match tokio::time::timeout(Duration::from_secs(seconds), attempt(source)).await {
            Ok(Ok(value)) => return Ok(value),
            Ok(Err(error)) if error == LOGIN_REQUIRED => denied += 1,
            Ok(Err(error)) => errors.push(format!("{source}: {error}")),
            Err(_) => errors.push(format!("{source}: timed out")),
        }
    }
    if denied == clients.len() {
        return Err(LOGIN_REQUIRED.into());
    }
    Err(errors.join("; "))
}

async fn resolve_client(id: &str, source: &'static str) -> Result<Manifest, String> {
    let player = match source {
        "visionos" => visionos(id).await,
        "ios" => ios(id).await,
        "android_vr" => android_vr(id).await,
        _ => return Err("unknown client".into()),
    }?;
    if let Some(error) = playability_error(&player) {
        return Err(error);
    }
    let hls = player
        .pointer("/streamingData/hlsManifestUrl")
        .and_then(Value::as_str)
        .ok_or_else(|| "missing HLS manifest".to_string())?;
    let master = fetch_master(hls).await?;
    let (variants, audios) = parse_master(&master);
    if variants.is_empty() {
        return Err("no HLS variant".to_string());
    }
    Ok(Manifest {
        variants,
        audios,
        details: player["videoDetails"].clone(),
        source,
    })
}

pub fn resolve_dto(id: &str, max_height: u32) -> Value {
    match cached_dto(id, max_height, || crate::rt().block_on(resolve(id))) {
        Ok(value) => value,
        Err(error) => json!({ "error": error }),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn anonymous_fallback_continues_after_client_denial() {
        let mut attempts = Vec::new();
        let manifest = resolve_with(|source| {
            attempts.push(source);
            std::future::ready(if source == "ios" {
                Ok(sample(false))
            } else {
                Err(LOGIN_REQUIRED.into())
            })
        })
        .await
        .unwrap();
        assert_eq!(attempts, ["visionos", "ios"]);
        assert_eq!(manifest.select("fixture", 2160).unwrap()["quality"], "2160p");
    }

    #[tokio::test]
    async fn anonymous_denial_requires_all_clients_to_reject() {
        let mut attempts = 0;
        let result = resolve_with(|_| {
            attempts += 1;
            std::future::ready(Err(LOGIN_REQUIRED.into()))
        })
        .await;
        assert_eq!(attempts, 3);
        assert_eq!(result.err().as_deref(), Some(LOGIN_REQUIRED));
    }

    fn sample(live: bool) -> Manifest {
        let (variants, audios) = parse_master(
            "#EXTM3U
#EXT-X-STREAM-INF:RESOLUTION=1920x1080
https://example.org/hd
#EXT-X-STREAM-INF:RESOLUTION=2560x1440
https://example.org/qhd
#EXT-X-STREAM-INF:RESOLUTION=3840x2160
https://example.org/uhd",
        );
        Manifest {
            variants,
            audios,
            details: json!({"isLive":live}),
            source: "visionos",
        }
    }

    #[test]
    fn simultaneous_quality_changes_share_one_vod_lookup() {
        use std::sync::atomic::{AtomicUsize, Ordering};
        let lookups = AtomicUsize::new(0);
        std::thread::scope(|scope| {
            for height in [1080, 2160, 1440, 1080] {
                let count = &lookups;
                scope.spawn(move || {
                    let dto = cached_dto("switch-test", height, || {
                        count.fetch_add(1, Ordering::SeqCst);
                        std::thread::sleep(Duration::from_millis(10));
                        Ok(sample(false))
                    })
                    .unwrap();
                    assert_eq!(dto["quality"], format!("{height}p"));
                });
            }
        });
        assert_eq!(lookups.into_inner(), 1);
        invalidate("switch-test");
        assert!(cached_dto("switch-test", 1080, || Err("offline".into())).is_err());
    }

    #[test]
    fn errors_and_live_manifests_are_not_reused() {
        let id = "live-test";
        assert!(cached_dto(id, 1440, || Err(LOGIN_REQUIRED.into())).is_err());
        let live = cached_dto(id, 1440, || Ok(sample(true))).unwrap();
        assert_eq!(live["isLive"], true);
        let vod = cached_dto(id, 2160, || Ok(sample(false))).unwrap();
        assert_eq!(vod["isLive"], false);
    }

    #[test]
    fn sign_in_is_terminal_and_does_not_depend_on_localized_reason() {
        let player = json!({"playabilityStatus": {
            "status": "LOGIN_REQUIRED", "reason": "Anmelden"
        }});
        assert_eq!(
            playability_error(&player).as_deref(),
            Some("LOGIN_REQUIRED")
        );
        assert!(playability_error(&json!({"playabilityStatus": {"status": "OK"}})).is_none());
    }

    #[test]
    fn skips_missing_audio_and_invalid_dimensions() {
        let master = "#EXTM3U
#EXT-X-STREAM-INF:RESOLUTION=1920x1080,AUDIO=\"missing\"
https://example.org/broken
#EXT-X-STREAM-INF:RESOLUTION=1280x720
https://example.org/muxed
#EXT-X-STREAM-INF:BANDWIDTH=1
https://example.org/unknown";
        let (variants, _) = parse_master(master);
        for height in [360, 1080] {
            assert_eq!(pick_variant(&variants, height).unwrap().height, 720);
        }
    }

    #[test]
    fn selects_avc_with_original_audio_from_matching_group() {
        let master = "#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"234\",NAME=\"Dub\",DEFAULT=YES,URI=\"https://example.org/dub\"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"234\",NAME=\"Original\",URI=\"https://example.org/orig\"
#EXT-X-STREAM-INF:RESOLUTION=1280x720,CODECS=\"avc1.4d,mp4a\",AUDIO=\"234\"
https://example.org/avc
#EXT-X-STREAM-INF:RESOLUTION=1280x720,CODECS=\"vp09\",BANDWIDTH=9999
https://example.org/vp9";
        let (variants, audios) = parse_master(master);
        let variant = pick_variant(&variants, 720).unwrap();
        let audio = pick_audio(&audios, variant.audio_group.as_deref().unwrap());
        let playlist = assemble(variant, audio);
        assert!(playlist.contains("/orig") && playlist.contains("/avc"));
        assert!(!playlist.contains("/dub") && !playlist.contains("/vp9"));
    }
}
