use crate::{catalog, client, extractor, network, read, rusttube, Result};
use reqwest::Url;
use serde_json::{json, Value};
use std::{
    collections::{BTreeSet, HashMap, VecDeque},
    process::Output,
    sync::{Arc, Mutex},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use tokio::sync::OnceCell;

pub(crate) fn media(value: &str, playlist: bool) -> Option<&str> {
    if value
        .bytes()
        .any(|byte| byte <= 32 || matches!(byte, 127 | b'"' | b'\\'))
    {
        return None;
    }
    let url = Url::parse(value).ok()?;
    (url.scheme() == "https"
        && url.host_str()?.ends_with(".googlevideo.com")
        && url.username().is_empty()
        && url.password().is_none()
        && url.port().is_none()
        && url.fragment().is_none()
        && if playlist {
            url.path().ends_with(".m3u8")
        } else {
            url.path() == "/videoplayback"
        })
    .then_some(value)
}
fn class(width: u64, height: u64) -> u64 {
    let dimension = |value: u64| value.min(u64::from(u32::MAX / 9)) as u32;
    rusttube::quality_class(dimension(width), dimension(height)).into()
}
#[derive(Clone)]
struct Format {
    url: String,
    audio: Option<String>,
    hls: bool,
    edge: u64,
    fps: f64,
    codec_rank: u8,
    bitrate: u64,
    sdr: bool,
}

fn video_profile(codecs: &str) -> (u8, bool) {
    let vp9 = codecs
        .to_ascii_lowercase()
        .split(',')
        .map(str::trim)
        .any(|codec| codec.starts_with("vp9") || codec.starts_with("vp09"));
    let rank = if vp9 {
        2
    } else {
        u8::from(rusttube::is_avc(codecs))
    };
    (rank, rusttube::is_hdr_codecs(codecs))
}

fn select(formats: &[Format], height: u64, method: &str) -> Result<Value> {
    let heights: BTreeSet<_> = formats
        .iter()
        .map(|item| item.edge)
        .filter(|height| *height > 0)
        .collect();
    let preferred = match method {
        "resolveHls" => Some(true),
        "resolveTracks" => Some(false),
        _ => None,
    };
    let best = formats
        .iter()
        .filter(|item| height == 0 || (1..=height).contains(&item.edge))
        .max_by_key(|item| {
            (
                height != 0 && item.edge == height,
                preferred == Some(item.hls),
                item.edge,
                item.sdr,
                (item.fps * 1000.).round() as u64,
                !item.hls,
                item.codec_rank,
                item.bitrate,
            )
        })
        .or_else(|| {
            formats
                .iter()
                .filter(|item| item.edge > 0)
                .min_by_key(|item| item.edge)
        })
        .ok_or(if formats.is_empty() {
            "NO_FORMAT"
        } else {
            "QUALITY_UNAVAILABLE"
        })?;
    let qualities: Vec<_> = std::iter::once("Auto".to_string())
        .chain(heights.iter().rev().map(|edge| format!("{edge}p")))
        .collect();
    let quality = if best.edge == 0 {
        "Auto".to_owned()
    } else {
        format!("{}p", best.edge)
    };
    let mut data = json!({"streamUrl":best.url,"quality":quality,"qualities":qualities,"fps":best.fps,"bitrate":best.bitrate});
    if best.hls {
        let mut master = String::from("#EXTM3U\n");
        if let Some(audio) = &best.audio {
            master.push_str(&format!("#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"audio\",NAME=\"Default\",DEFAULT=YES,AUTOSELECT=YES,URI=\"{audio}\"\n"));
            data["hlsAudio"] = json!(audio);
        }
        master.push_str(&format!(
            "#EXT-X-STREAM-INF:BANDWIDTH={}",
            best.bitrate.max(1)
        ));
        if best.audio.is_some() {
            master.push_str(",AUDIO=\"audio\"")
        }
        master.push_str(&format!("\n{}\n", best.url));
        data["hlsMaster"] = json!(master);
        data["source"] = json!("rust-hls");
    } else {
        data["audioUrl"] = json!(best.audio);
        data["source"] = json!("rust-tracks");
    }
    Ok(data)
}
fn eligible(item: &Value) -> bool {
    item["has_drm"].is_null() || item["has_drm"] == false
}

fn bitrate(item: &Value) -> u64 {
    (item["tbr"].as_f64().unwrap_or_default() * 1000.) as u64
}

fn listed_video(item: &Value, url: &str, codec: &str, hls: bool) -> Option<Format> {
    let height = item["height"].as_u64().unwrap_or_default();
    if codec == "none" || codec.is_empty() || (!hls && height == 0) {
        return None;
    }
    let (codec_rank, hdr) = video_profile(codec);
    Some(Format {
        url: url.to_owned(),
        audio: None,
        hls,
        edge: if height == 0 {
            0
        } else {
            class(item["width"].as_u64().unwrap_or_default(), height)
        },
        fps: item["fps"]
            .as_f64()
            .or_else(|| {
                item["format_note"]
                    .as_str()?
                    .split_once('p')?
                    .1
                    .split_whitespace()
                    .next()?
                    .parse()
                    .ok()
            })
            .filter(|fps| fps.is_finite() && *fps > 0.)
            .unwrap_or_default(),
        codec_rank,
        bitrate: bitrate(item),
        sdr: !hdr && matches!(item["dynamic_range"].as_str(), None | Some("SDR")),
    })
}

fn direct_tracks(info: &rusttube::StreamInfo, formats: &[Value], now: u64) -> Vec<Format> {
    let details: HashMap<_, _> = formats
        .iter()
        .filter_map(|item| {
            if !eligible(item) || item["protocol"] != "https" {
                return None;
            }
            let url = media(item["url"].as_str()?, false)?;
            if lifetime(url, now) == Some(0) {
                return None;
            }
            let height = item["height"].as_u64().unwrap_or_default() as u32;
            let fps = item["fps"].as_f64().unwrap_or_default() as u32;
            Some(((url, height, fps), item))
        })
        .collect();
    let audio = info
        .audio
        .iter()
        .filter(|track| {
            !track.codecs.is_empty()
                && details.contains_key(&(track.url.as_str(), track.height, track.fps))
        })
        .max_by_key(|track| {
            (
                track.audio_default,
                info.original_language.is_some() && track.audio_language == info.original_language,
                track.codecs.contains("opus"),
                track.bitrate,
            )
        });
    info.video
        .iter()
        .chain(&info.muxed)
        .filter_map(|track| {
            let item = details.get(&(track.url.as_str(), track.height, track.fps))?;
            let mut video = listed_video(item, &track.url, &track.codecs, false)?;
            if !track.is_muxed || item["acodec"] == "" {
                let sound = audio?;
                video.audio = Some(sound.url.clone());
                video.bitrate = video.bitrate.saturating_add(sound.bitrate);
            }
            Some(video)
        })
        .take(256)
        .collect()
}

fn standalone_hls(formats: &[Value], now: u64) -> Vec<Format> {
    formats
        .iter()
        .filter_map(|item| {
            if !eligible(item)
                || !matches!(item["protocol"].as_str(), Some("m3u8" | "m3u8_native"))
                || !item["manifest_url"].is_null()
                || matches!(item["acodec"].as_str(), None | Some("" | "none"))
            {
                return None;
            }
            let url = media(item["url"].as_str()?, true)?;
            if lifetime(url, now) == Some(0) {
                return None;
            }
            listed_video(item, url, item["vcodec"].as_str()?, true)
        })
        .take(256)
        .collect()
}

fn master_url(formats: &[Value], now: u64) -> Option<&str> {
    formats
        .iter()
        .filter(|item| {
            eligible(item) && matches!(item["protocol"].as_str(), Some("m3u8" | "m3u8_native"))
        })
        .filter_map(|item| media(item["manifest_url"].as_str()?, true))
        .find(|url| lifetime(url, now) != Some(0))
}

fn direct_covers_hls(direct: &[Format], listed: &[Value]) -> bool {
    let mut found = false;
    for item in listed.iter().filter(|item| {
        eligible(item)
            && matches!(item["protocol"].as_str(), Some("m3u8" | "m3u8_native"))
            && item["vcodec"] != "none"
    }) {
        let Some(height) = item["height"].as_u64().filter(|height| *height > 0) else {
            return false;
        };
        let Some(fps) = item["fps"].as_f64().filter(|fps| *fps > 0.) else {
            return false;
        };
        let edge = class(item["width"].as_u64().unwrap_or_default(), height);
        if !direct
            .iter()
            .any(|track| track.edge == edge && track.sdr && track.fps >= fps)
        {
            return false;
        }
        found = true;
    }
    found
}

fn attr<'a>(line: &'a str, key: &str) -> Option<&'a str> {
    let mut rest = line.split_once(':')?.1;
    while let Some((name, raw)) = rest.split_once('=') {
        let (value, tail) = if let Some(quoted) = raw.strip_prefix('"') {
            let (value, tail) = quoted.split_once('"')?;
            (value, tail.strip_prefix(',').unwrap_or(""))
        } else {
            raw.split_once(',').unwrap_or((raw, ""))
        };
        if name.trim() == key {
            return Some(value);
        }
        rest = tail;
    }
    None
}
fn playlist(text: &str, origin: &Url) -> Result<Vec<Format>> {
    let resolve = |uri: &str| {
        if uri.is_empty() || uri.starts_with('#') || uri.contains(['\\', '"']) {
            return None;
        }
        let url = origin.join(uri).ok()?;
        media(url.as_str(), true).map(str::to_owned)
    };
    let lines: Vec<_> = text
        .lines()
        .map(str::trim)
        .filter(|line| !line.is_empty())
        .collect();
    if lines.first() != Some(&"#EXTM3U") {
        return Err("INVALID_RESPONSE");
    }
    if lines
        .iter()
        .any(|line| line.starts_with("#EXT-X-SESSION-KEY:") || line.starts_with("#EXT-X-KEY:"))
    {
        return Err("PROTECTED_MANIFEST");
    }
    let mut groups = std::collections::HashMap::new();
    for line in &lines {
        if !line.starts_with("#EXT-X-MEDIA:") || attr(line, "TYPE") != Some("AUDIO") {
            continue;
        }
        if let (Some(group), Some(url)) =
            (attr(line, "GROUP-ID"), attr(line, "URI").and_then(resolve))
        {
            let original = line.contains("acont=original")
                || line.contains("acont%3Doriginal")
                || attr(line, "NAME").is_some_and(|name| name.to_lowercase().contains("original"));
            let priority = (original, attr(line, "DEFAULT") == Some("YES"));
            let entry = groups
                .entry(group)
                .or_insert_with(|| (priority, url.clone()));
            if priority > entry.0 {
                *entry = (priority, url)
            }
        }
    }
    let formats: Vec<_> = lines
        .windows(2)
        .filter_map(|pair| {
            let line = pair[0];
            if !line.starts_with("#EXT-X-STREAM-INF:") {
                return None;
            }
            let edge = match attr(line, "RESOLUTION") {
                Some(value) => {
                    let (width, resolution) = value.split_once('x')?;
                    class(width.parse().ok()?, resolution.parse().ok()?)
                }
                None => 0,
            };
            let audio = match attr(line, "AUDIO") {
                Some(group) => Some(groups.get(group)?.1.clone()),
                None => None,
            };
            let (codec_rank, hdr) = video_profile(attr(line, "CODECS").unwrap_or_default());
            Some(Format {
                url: resolve(pair[1])?,
                audio,
                hls: true,
                edge,
                fps: attr(line, "FRAME-RATE")
                    .and_then(|fps| fps.parse::<f64>().ok())
                    .filter(|fps| fps.is_finite() && *fps > 0.)
                    .unwrap_or_default(),
                codec_rank,
                bitrate: attr(line, "BANDWIDTH")
                    .or_else(|| attr(line, "AVERAGE-BANDWIDTH"))
                    .and_then(|value| value.parse().ok())
                    .unwrap_or_default(),
                sdr: !hdr && !matches!(attr(line, "VIDEO-RANGE"), Some("PQ" | "HLG")),
            })
        })
        .take(256)
        .collect();
    if formats.is_empty() {
        return Err("NO_VARIANT");
    }
    Ok(formats)
}
struct Inventory {
    formats: Vec<Format>,
    deferred_master: Option<String>,
    metadata: Value,
    expires: Instant,
}

fn lifetime(url: &str, now: u64) -> Option<u64> {
    let url = Url::parse(url).ok()?;
    let expiry = url
        .query_pairs()
        .find(|(key, _)| key == "expire")
        .and_then(|(_, value)| value.parse::<u64>().ok())
        .or_else(|| {
            url.path()
                .split_once("/expire/")?
                .1
                .split('/')
                .next()?
                .parse()
                .ok()
        })?;
    Some(expiry.saturating_sub(now))
}

async fn manifest(url: &str) -> Result<Vec<Format>> {
    let origin =
        Url::parse(media(url, true).ok_or("INVALID_MANIFEST")?).map_err(|_| "INVALID_MANIFEST")?;
    let bytes = read(
        client()?
            .get(origin.clone())
            .send()
            .await
            .map_err(network)?,
        2_000_000,
    )
    .await
    .map_err(|reason| match reason {
        "UNAVAILABLE" => "MANIFEST_GONE",
        other => other,
    })?;
    playlist(
        std::str::from_utf8(&bytes).map_err(|_| "INVALID_MANIFEST")?,
        &origin,
    )
}

fn merge(mut direct: Vec<Format>, hls: Result<Vec<Format>>) -> Result<Vec<Format>> {
    match hls {
        Ok(variants) => direct.extend(variants),
        Err(
            reason @ ("LOGIN_REQUIRED"
            | "VERIFICATION_REQUIRED"
            | "PROTECTED_MANIFEST"
            | "RATE_LIMITED"),
        ) => return Err(reason),
        Err(reason) if direct.is_empty() => return Err(reason),
        Err(_) => (),
    }
    Ok(direct)
}

fn parse_listing(
    output: &Output,
    id: &str,
    now: u64,
) -> Result<(Vec<Value>, rusttube::StreamInfo)> {
    let mut response = extractor::decode(output.status.success(), &output.stdout, &output.stderr)?;
    if response["id"] != id || response["entries"].is_array() {
        return Err("INVALID_RESPONSE");
    }
    match response["availability"].as_str() {
        Some("public" | "unlisted") => (),
        Some("private" | "premium_only" | "subscriber_only" | "needs_auth") => {
            return Err("LOGIN_REQUIRED")
        }
        None if response["availability"].is_null() => return Err("MISSING_AVAILABILITY"),
        _ => return Err("UNKNOWN_AVAILABILITY"),
    }
    let Value::Array(listed) = response["formats"].take() else {
        return Err("INVALID_RESPONSE");
    };
    let info = match rusttube::parse(id, output) {
        Ok(info) => info,
        Err(_) if master_url(&listed, now).is_some() => rusttube::StreamInfo {
            is_live: response["is_live"] == true,
            title: response["title"].as_str().unwrap_or_default().to_owned(),
            author: response["channel"]
                .as_str()
                .or_else(|| response["uploader"].as_str())
                .unwrap_or_default()
                .to_owned(),
            length_secs: response["duration"].as_f64().unwrap_or_default() as u64,
            ..Default::default()
        },
        Err(_) if response["is_live"] == true => return Err("NO_LIVE_MANIFEST"),
        Err(_) => return Err("NO_FORMAT"),
    };
    Ok((listed, info))
}

async fn from_helper(output: &Output, id: &str) -> Result<Inventory> {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|_| "RUNTIME")?
        .as_secs();
    let (listed, info) = parse_listing(output, id, now)?;
    let listed = listed.as_slice();
    let live = info.is_live;
    let direct = if live {
        Vec::new()
    } else {
        direct_tracks(&info, listed, now)
    };
    let master = master_url(listed, now);
    let deferred = master.is_some() && !direct.is_empty() && direct_covers_hls(&direct, listed);
    let variants = if deferred {
        Ok(Vec::new())
    } else if let Some(url) = master {
        if direct.is_empty() {
            manifest(url).await
        } else {
            tokio::time::timeout(Duration::from_millis(1200), manifest(url))
                .await
                .unwrap_or(Err("TIMEOUT"))
        }
    } else {
        let playlists = standalone_hls(listed, now);
        if playlists.is_empty() {
            Err(if live {
                "NO_LIVE_MANIFEST"
            } else {
                "NO_FORMAT"
            })
        } else {
            Ok(playlists)
        }
    };
    let partial = matches!(variants, Err("TIMEOUT" | "NETWORK"));
    let mut formats = merge(direct, variants)?;
    let deferred_master = master.filter(|_| deferred || partial).map(str::to_owned);
    let mut remaining = deferred_master
        .as_deref()
        .and_then(|url| lifetime(url, now))
        .unwrap_or(120);
    formats.retain(|item| {
        let valid_for = std::iter::once(&item.url)
            .chain(item.audio.iter())
            .filter_map(|url| lifetime(url, now))
            .fold(120, u64::min);
        if valid_for == 0 {
            return false;
        }
        remaining = remaining.min(valid_for);
        true
    });
    if formats.is_empty() {
        return Err("EXPIRED");
    }
    let expires = Instant::now()
        + Duration::from_secs(remaining.saturating_sub(30).min(if live || partial {
            5
        } else {
            90
        }));
    let metadata = json!({
        "id": id, "title": if info.title.is_empty() { id } else { &info.title },
        "channel": if info.author.is_empty() { "YouTube" } else { &info.author },
        "durationSec": info.length_secs,
        "thumbnail": format!("https://i.ytimg.com/vi/{id}/hqdefault.jpg"),
        "isLive": live, "fromYoutube": true,
    });
    Ok(Inventory {
        formats,
        deferred_master,
        metadata,
        expires,
    })
}

async fn acquire(id: &str) -> Result<Inventory> {
    let output = extractor::lookup(id).await?;
    from_helper(&output, id).await
}

type Slot = Arc<OnceCell<Result<Inventory>>>;
static CACHE: Mutex<VecDeque<(String, Slot)>> = Mutex::new(VecDeque::new());

fn lookup(id: &str, invalidate: bool) -> Result<Slot> {
    let mut cache = CACHE.lock().map_err(|_| "RUNTIME")?;
    cache.retain(|(key, entry)| {
        !(invalidate && key == id)
            && entry.get().is_none_or(|result| {
                result
                    .as_ref()
                    .is_ok_and(|item| item.expires > Instant::now())
            })
    });
    let slot = cache
        .iter()
        .position(|(key, _)| key == id)
        .and_then(|index| cache.remove(index))
        .map(|(_, entry)| entry)
        .unwrap_or_default();
    if !invalidate {
        if cache.len() >= 12 {
            cache.pop_front();
        }
        cache.push_back((id.to_owned(), slot.clone()));
    }
    Ok(slot)
}

pub async fn resolve(args: &Value) -> Result<Value> {
    let id = args["id"]
        .as_str()
        .filter(|id| catalog::valid_id(id))
        .ok_or("INVALID_REQUEST")?;
    let method = args["method"].as_str().unwrap_or_default();
    let slot = lookup(id, method == "invalidate")?;
    if method == "invalidate" {
        return Ok(json!({}));
    }
    let entry = slot
        .get_or_init(|| acquire(id))
        .await
        .as_ref()
        .map_err(|reason| *reason)?;
    let height = args["maxHeight"].as_u64().unwrap_or_default();
    let mut data = if let ("resolveHls", Some(url)) = (method, &entry.deferred_master) {
        let mut variants = manifest(url).await?;
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|_| "RUNTIME")?
            .as_secs();
        variants.retain(|item| {
            std::iter::once(&item.url)
                .chain(item.audio.iter())
                .all(|url| lifetime(url, now) != Some(0))
        });
        if variants.is_empty() {
            return Err("EXPIRED");
        }
        variants.extend_from_slice(&entry.formats);
        select(&variants, height, method)?
    } else {
        select(&entry.formats, height, method)?
    };
    data.as_object_mut()
        .unwrap()
        .extend(entry.metadata.as_object().unwrap().clone());
    Ok(data)
}

#[cfg(test)]
fn helper_output(data: Vec<u8>) -> Output {
    Output {
        status: Default::default(),
        stdout: data,
        stderr: Vec::new(),
    }
}

#[cfg(test)]
pub(crate) async fn fixture_selection() -> Value {
    let output = helper_output(br#"{
        "id":"fixture2160", "availability":"public", "duration":2,
        "formats":[
            {"protocol":"https","url":"https://test.googlevideo.com/videoplayback?low","vcodec":"avc1","acodec":"mp4a","height":360,"fps":30},
            {"protocol":"https","url":"https://test.googlevideo.com/videoplayback?audio","vcodec":"none","acodec":"mp4a"},
            {"protocol":"https","url":"https://test.googlevideo.com/videoplayback?video","vcodec":"vp9","acodec":"none","height":2160,"width":3840,"fps":60}
        ]
    }"#.to_vec());
    let entry = from_helper(&output, "fixture2160").await.unwrap();
    let selected = select(&entry.formats, 2160, "resolve").unwrap();
    assert_eq!(selected["source"], "rust-tracks");
    assert_eq!(selected["quality"], "2160p");
    assert_eq!(selected["fps"], 60.0);
    selected
}

#[cfg(test)]
mod tests {
    use super::*;

    async fn inventory(response: &Value, id: &str) -> Result<Inventory> {
        from_helper(&helper_output(serde_json::to_vec(response).unwrap()), id).await
    }

    fn tracks(listed: &[Value], now: u64) -> Vec<Format> {
        let output = helper_output(serde_json::to_vec(&json!({"formats":listed})).unwrap());
        let info = rusttube::parse("fixture2160", &output).unwrap();
        direct_tracks(&info, listed, now)
    }

    #[tokio::test]
    async fn acquisition_preflight() {
        let Ok(id) = std::env::var("WATCHTO_TEST_PUBLIC_VIDEO") else {
            fixture_selection().await;
            return;
        };
        let height = match std::env::var("PUBLIC_QUALITY").as_deref() {
            Ok("1440p60") => 1440,
            Ok("2160p60") => 2160,
            Ok("auto" | "") | Err(_) => 0,
            _ => panic!("Invalid public quality"),
        };
        let args = json!({"id": id, "method": "resolve", "maxHeight": height});
        let selected = tokio::time::timeout(Duration::from_secs(18), resolve(&args))
            .await
            .unwrap_or(Err("TIMEOUT"))
            .unwrap_or_else(|reason| panic!("Public acquisition stopped: {reason}"));
        assert!(selected["id"] == id && selected["streamUrl"].is_string());
        if height != 0 {
            assert_eq!(selected["quality"], format!("{height}p"));
            assert!((selected["fps"].as_f64().unwrap_or_default() - 60.).abs() <= 0.1);
            assert_eq!(selected["isLive"], false);
            assert!(selected["durationSec"].as_u64().unwrap_or_default() > 60);
        }
        println!(
            "Public acquisition passed: {} {} {} fps; decode not tested",
            selected["source"], selected["quality"], selected["fps"]
        );
    }

    #[tokio::test]
    async fn empty_verification_response_is_rejected_by_both_paths() {
        let mut output = helper_output(br#"{"formats":[]}"#.to_vec());
        output.stderr = b"WARNING: Sign in to confirm you're not a bot".to_vec();
        let reason = rusttube::parse("abcdefghijk", &output).unwrap_err();
        assert!(rusttube::verification_requested(&reason.to_string()));
        assert_eq!(
            from_helper(&output, "abcdefghijk").await.err(),
            Some("VERIFICATION_REQUIRED")
        );
    }

    #[test]
    fn master_without_variant_url_still_reaches_playlist_validation() {
        let mut response = json!({
            "id":"abcdefghijk", "availability":"public", "is_live":true,
            "formats":[{"protocol":"m3u8_native", "vcodec":"vp9", "manifest_url":"https://v.googlevideo.com/master.m3u8"}]
        });
        let output = helper_output(serde_json::to_vec(&response).unwrap());
        assert!(rusttube::parse("abcdefghijk", &output).is_err());
        assert!(parse_listing(&output, "abcdefghijk", 100).is_ok());
        response["formats"][0]["manifest_url"] = json!("https://localhost/master.m3u8");
        let output = helper_output(serde_json::to_vec(&response).unwrap());
        assert_eq!(
            parse_listing(&output, "abcdefghijk", 100).err(),
            Some("NO_LIVE_MANIFEST")
        );
    }

    #[tokio::test]
    async fn original_language_from_captions_breaks_equal_audio_preferences() {
        let response = json!({
            "id":"abcdefghijk", "availability":"public",
            "automatic_captions":{"hi-orig":[{"ext":"vtt","url":"https://example.org/hi"}]},
            "formats":[
                {"protocol":"https","vcodec":"vp9","height":2160,"fps":59.94,"url":"https://v.googlevideo.com/videoplayback?video"},
                {"protocol":"https","acodec":"opus","language":"hi","tbr":128,"url":"https://v.googlevideo.com/videoplayback?original"},
                {"protocol":"https","acodec":"opus","language":"en","tbr":160,"url":"https://v.googlevideo.com/videoplayback?dub"}
            ]
        });
        let entry = inventory(&response, "abcdefghijk").await.unwrap();
        let selected = select(&entry.formats, 2160, "resolve").unwrap();
        assert_eq!(selected["audioUrl"], response["formats"][1]["url"]);
        assert_eq!(selected["fps"], 59.94);
    }

    #[tokio::test]
    async fn signed_out_inventory_pairs_fresh_audio_and_ignores_protected_formats() {
        let response = json!({
            "id":"abcdefghijk", "availability":"public", "title":"Test", "duration":33.5,
            "formats":[
                {"protocol":"https","vcodec":"none","acodec":"opus","tbr":256,"url":"https://v.googlevideo.com/videoplayback?expire=1"},
                {"protocol":"https","vcodec":"none","acodec":"opus","tbr":128.5,"url":"https://v.googlevideo.com/videoplayback?audio"},
                {"protocol":"https","vcodec":"vp9","acodec":"none","tbr":32000,"height":1440,"fps":59.94,"url":"https://v.googlevideo.com/videoplayback?video"},
                {"protocol":"https","vcodec":"vp9","acodec":"opus","height":2160,"has_drm":true,"url":"https://v.googlevideo.com/videoplayback?protected"},
                {"protocol":"https","vcodec":"avc1","acodec":"mp4a","height":360,"url":"https://v.googlevideo.com/videoplayback?both"}
            ]
        });
        let entry = inventory(&response, "abcdefghijk").await.unwrap();
        let output = select(&entry.formats, 0, "resolve").unwrap();
        assert_eq!(output["qualities"], json!(["Auto", "1440p", "360p"]));
        assert_eq!(
            output["audioUrl"],
            "https://v.googlevideo.com/videoplayback?audio"
        );
        assert_eq!(output["fps"], 59.94);
        assert_eq!(output["bitrate"], 32128500);
        assert_eq!(entry.metadata["durationSec"], 33);
        assert!(select(&entry.formats, 360, "resolve").unwrap()["audioUrl"].is_null());
    }

    #[test]
    fn unlabelled_hls_is_auto_only_and_original_audio_beats_dub() {
        let origin = Url::parse("https://v.googlevideo.com/master.m3u8").unwrap();
        let text = "#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",NAME=\"English (Original)\",URI=\"original.m3u8\"\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",DEFAULT=YES,URI=\"dub.m3u8\"\n#EXT-X-STREAM-INF:AUDIO=\"a\",FRAME-RATE=59.94\nv.m3u8";
        let formats = playlist(text, &origin).unwrap();
        let output = select(&formats, 0, "resolve").unwrap();
        assert_eq!(output["quality"], "Auto");
        assert_eq!(output["qualities"], json!(["Auto"]));
        assert_eq!(
            output["hlsAudio"],
            "https://v.googlevideo.com/original.m3u8"
        );
        assert_eq!(
            select(&formats, 2160, "resolve").err(),
            Some("QUALITY_UNAVAILABLE")
        );
    }
    #[test]
    fn codec_lists_use_the_video_profile_and_bit_depth_for_ranking_and_deferral() {
        let origin = Url::parse("https://v.googlevideo.com/master.m3u8").unwrap();
        let text = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1,CODECS=\"mp4a.40.2, AV01.0.10M.08\",RESOLUTION=3840x2160,FRAME-RATE=60\nsdr.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=2,CODECS=\"vp09.02.51.10,opus\",RESOLUTION=3840x2160,FRAME-RATE=60\nhdr.m3u8";
        let formats = playlist(text, &origin).unwrap();
        assert!(formats[0].sdr);
        assert!(!formats[1].sdr);
        assert_eq!(
            select(&formats, 2160, "resolve").unwrap()["streamUrl"],
            "https://v.googlevideo.com/sdr.m3u8"
        );
        let direct = tracks(
            &[
                json!({"protocol":"https","url":"https://v.googlevideo.com/videoplayback","vcodec":"AV01.0.12M.10","acodec":"opus","height":2160,"fps":60}),
            ],
            0,
        );
        assert!(!direct_covers_hls(
            &direct,
            &[json!({"protocol":"m3u8_native","height":2160,"fps":60})]
        ));
    }

    #[test]
    fn missing_unused_codec_fields_still_pair_but_never_play_silent_video() {
        let listed = [
            json!({"protocol":"https","url":"https://v.googlevideo.com/videoplayback?video","vcodec":"VP09","height":2160,"fps":60}),
            json!({"protocol":"https","url":"https://v.googlevideo.com/videoplayback?audio","acodec":"opus"}),
        ];
        assert!(tracks(&listed[..1], 0).is_empty());
        let formats = tracks(&listed, 0);
        let output = select(&formats, 2160, "resolve").unwrap();
        assert_eq!(output["audioUrl"], listed[1]["url"]);
        assert_eq!(output["fps"], 60.0);
    }

    #[test]
    fn high_rate_and_default_audio() {
        let mut list = vec![
            json!({"url":"https://a.googlevideo.com/videoplayback?original","protocol":"https","vcodec":"none","acodec":"mp4a","language_preference":10}),
            json!({"url":"https://a.googlevideo.com/videoplayback?dub","protocol":"https","vcodec":"none","acodec":"opus","language_preference":-1}),
        ];
        for (width, height, fps) in [(3840, 2160, 30), (3840, 2160, 60), (1440, 2560, 60)] {
            list.push(json!({"url":"https://a.googlevideo.com/videoplayback","protocol":"https","vcodec":"vp9","acodec":"none","width":width,"height":height,"fps":fps}));
        }
        for height in [1440, 2160] {
            let formats = tracks(&list, 100);
            let data = select(&formats, height, "resolveHls").unwrap();
            assert_eq!(data["fps"], 60.0);
            assert_eq!(data["quality"], format!("{height}p"));
            assert_eq!(
                data["audioUrl"],
                "https://a.googlevideo.com/videoplayback?original"
            );
        }
    }
    #[test]
    fn rejects_missing_audio_and_unsafe_manifests() {
        let text="#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=999,CODECS=\"avc1,mp4a\",AUDIO=\"a\",RESOLUTION=3840x2160,FRAME-RATE=59.94\nhttps://v.googlevideo.com/v.m3u8";
        let origin = Url::parse("https://v.googlevideo.com/master.m3u8").unwrap();
        assert!(playlist(text, &origin).is_err());
        let paired=format!("{text}\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",URI=\"https://v.googlevideo.com/a.m3u8\"");
        assert_eq!(playlist(&paired, &origin).unwrap()[0].fps, 59.94);
        assert_eq!(
            playlist(
                &format!("{paired}\n#EXT-X-SESSION-KEY:METHOD=AES-128"),
                &origin
            )
            .err(),
            Some("PROTECTED_MANIFEST")
        );
        assert!(playlist(&paired.replace("v.googlevideo.com", "localhost"), &origin).is_err());
    }
    #[test]
    fn defer_only_when_every_advertised_hls_quality_has_a_matching_track() {
        let direct = tracks(
            &[
                json!({"url":"https://v.googlevideo.com/videoplayback","protocol":"https","vcodec":"vp9","acodec":"opus","height":1440,"fps":59.94}),
            ],
            100,
        );
        let mut listed = [
            json!({"protocol":"m3u8_native","vcodec":"none"}),
            json!({"protocol":"m3u8_native","vcodec":"vp09","height":1440,"fps":59.94}),
        ];
        assert!(direct_covers_hls(&direct, &listed));
        listed[1]["height"] = json!(2160);
        assert!(!direct_covers_hls(&direct, &listed));
        listed[1]["height"] = json!(1440);
        listed[1]["fps"] = json!(60);
        assert!(!direct_covers_hls(&direct, &listed));
        listed[1]["fps"] = Value::Null;
        assert!(!direct_covers_hls(&direct, &listed));
        assert!(!direct_covers_hls(&direct, &listed[..1]));
    }

    #[test]
    fn auto_prefers_direct_at_equal_quality_but_retains_higher_frame_rates() {
        let origin = Url::parse("https://v.googlevideo.com/master.m3u8").unwrap();
        let direct = tracks(
            &[
                json!({"url":"https://v.googlevideo.com/videoplayback","protocol":"https","vcodec":"vp9","acodec":"opus","height":2160,"fps":30,"tbr":12000}),
            ],
            100,
        );
        let text = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=64000000,CODECS=\"vp09,opus\",RESOLUTION=3840x2160,FRAME-RATE=30\nvideo.m3u8";
        let mut formats = merge(direct, playlist(text, &origin)).unwrap();
        assert_eq!(
            select(&formats, 0, "resolve").unwrap()["source"],
            "rust-tracks"
        );
        assert_eq!(
            select(&formats, 0, "resolveHls").unwrap()["source"],
            "rust-hls"
        );
        formats[1].fps = 59.94;
        assert_eq!(
            select(&formats, 2160, "resolve").unwrap()["source"],
            "rust-hls"
        );
    }

    #[test]
    fn combined_inventory_handles_relative_audio_and_preserves_quality() {
        let origin = Url::parse("https://v.googlevideo.com/lists/master.m3u8").unwrap();
        let text = "#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",URI=\"../audio.m3u8\"\n#EXT-X-STREAM-INF:BANDWIDTH=64000000,AUDIO=\"a\",RESOLUTION=3840x2160,FRAME-RATE=59.94\nvideo.m3u8";
        let direct = || {
            tracks(
                &[
                    json!({"url":"https://v.googlevideo.com/videoplayback","protocol":"https","vcodec":"avc1","acodec":"mp4a","height":360}),
                ],
                100,
            )
        };
        let formats = merge(direct(), playlist(text, &origin)).unwrap();
        let best = select(&formats, 0, "resolve").unwrap();
        assert_eq!(best["qualities"], json!(["Auto", "2160p", "360p"]));
        assert_eq!(best["bitrate"], 64000000);
        assert_eq!(best["fps"], 59.94);
        assert_eq!(
            best["streamUrl"],
            "https://v.googlevideo.com/lists/video.m3u8"
        );
        assert_eq!(best["hlsAudio"], "https://v.googlevideo.com/audio.m3u8");
        assert_eq!(
            select(&formats, 0, "resolveTracks").unwrap()["quality"],
            "360p"
        );
        assert_eq!(
            select(&formats, 2160, "resolveTracks").unwrap()["quality"],
            "2160p"
        );
        assert_eq!(
            select(&formats, 360, "resolveHls").unwrap()["quality"],
            "360p"
        );
        assert_eq!(merge(direct(), Err("TIMEOUT")).unwrap().len(), 1);
        assert_eq!(merge(direct(), Err("MANIFEST_GONE")).unwrap().len(), 1);
        assert_eq!(
            merge(vec![], Err("MANIFEST_GONE")).err(),
            Some("MANIFEST_GONE")
        );
        assert_eq!(
            merge(direct(), Err("PROTECTED_MANIFEST")).err(),
            Some("PROTECTED_MANIFEST")
        );
        assert_eq!(
            merge(direct(), Err("LOGIN_REQUIRED")).err(),
            Some("LOGIN_REQUIRED")
        );
        assert_eq!(
            merge(direct(), Err("RATE_LIMITED")).err(),
            Some("RATE_LIMITED")
        );
        assert!(playlist(&text.replace("video.m3u8", "//localhost/bad.m3u8"), &origin).is_err());
    }
    #[tokio::test]
    async fn cache_joins_requests_and_releases_expired_or_invalidated_entries() {
        let id = "abcdefghijk";
        let first = lookup(id, false).unwrap();
        let second = lookup(id, false).unwrap();
        assert!(Arc::ptr_eq(&first, &second));
        let calls = std::sync::atomic::AtomicUsize::new(0);
        let fetch = || async {
            calls.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
            tokio::task::yield_now().await;
            Ok::<_, &'static str>(Inventory {
                formats: vec![],
                deferred_master: None,
                metadata: json!({}),
                expires: Instant::now(),
            })
        };
        let (left, right) = tokio::join!(first.get_or_init(fetch), second.get_or_init(fetch));
        assert!(left.is_ok() && right.is_ok());
        assert_eq!(calls.into_inner(), 1);
        let fresh = lookup(id, false).unwrap();
        assert!(!Arc::ptr_eq(&first, &fresh));
        let waiting = lookup(id, false).unwrap();
        assert!(matches!(
            fresh.get_or_init(|| async { Err("UNPLAYABLE") }).await,
            Err("UNPLAYABLE")
        ));
        assert!(matches!(waiting.get(), Some(Err("UNPLAYABLE"))));
        let fresh = lookup(id, false).unwrap();
        assert!(fresh.get().is_none());
        lookup(id, true).unwrap();
        assert!(!Arc::ptr_eq(&fresh, &lookup(id, false).unwrap()));
        assert_eq!(
            lifetime("https://v.googlevideo.com/videoplayback?expire=150", 100),
            Some(50)
        );
        assert_eq!(
            lifetime("https://v.googlevideo.com/expire/120/v.m3u8", 150),
            Some(0)
        );
    }
    #[tokio::test]
    async fn expired_alternative_does_not_discard_valid_high_rate_tracks() {
        let response = json!({
            "id":"abcdefghijk", "availability":"public", "formats":[
                {"height":2160,"protocol":"https","vcodec":"vp9","acodec":"opus","url":"https://v.googlevideo.com/videoplayback?expire=1"},
                {"height":1440,"format_note":"1440p60","protocol":"https","vcodec":"vp9","acodec":"opus","url":"https://v.googlevideo.com/videoplayback","tbr":54000}
            ]
        });
        let entry = inventory(&response, "abcdefghijk").await.unwrap();
        let output = select(&entry.formats, 0, "resolve").unwrap();
        assert_eq!(output["quality"], "1440p");
        assert_eq!(output["fps"], 60.0);
        assert_eq!(output["bitrate"], 54000000);
        assert_eq!(output["qualities"], json!(["Auto", "1440p"]));
    }

    #[tokio::test]
    async fn standalone_hls_needs_fresh_muxed_media_and_preserves_quality() {
        let base = json!({"protocol":"m3u8_native","vcodec":"vp9","acodec":"opus","fps":59.94,"height":2160,"url":"https://v.googlevideo.com/v.m3u8"});
        let mut response = json!({"id":"abcdefghijk","availability":"public","formats":[base]});
        for live in [false, true] {
            response["is_live"] = json!(live);
            let entry = inventory(&response, "abcdefghijk").await.unwrap();
            let selected = select(&entry.formats, 2160, "resolve").unwrap();
            assert_eq!(selected["source"], "rust-hls");
            assert_eq!(selected["streamUrl"], base["url"]);
            assert_eq!(selected["quality"], "2160p");
            assert_eq!(selected["fps"], 59.94);
        }
        response["is_live"] = json!(false);
        for (key, value) in [
            ("acodec", json!("none")),
            ("vcodec", Value::Null),
            ("has_drm", json!(true)),
            ("url", json!("https://localhost/video.m3u8")),
            ("url", json!("https://v.googlevideo.com/v.m3u8?expire=1")),
            ("manifest_url", json!("https://localhost/master.m3u8")),
        ] {
            response["formats"][0] = base.clone();
            response["formats"][0][key] = value;
            assert_eq!(
                inventory(&response, "abcdefghijk").await.err(),
                Some("NO_FORMAT")
            );
        }
    }

    #[tokio::test]
    async fn denial_precedes_selection() {
        let denied = json!({"id":"abcdefghijk","availability":"needs_auth"});
        assert_eq!(
            inventory(&denied, "abcdefghijk").await.err(),
            Some("LOGIN_REQUIRED")
        );
        let rejected = json!({"id":"abcdefghijk","availability":"unknown"});
        assert_eq!(
            inventory(&rejected, "abcdefghijk").await.err(),
            Some("UNKNOWN_AVAILABILITY")
        );
        let missing = json!({"id":"abcdefghijk","availability":null,"formats":[]});
        assert_eq!(
            inventory(&missing, "abcdefghijk").await.err(),
            Some("MISSING_AVAILABILITY")
        );
        let mut response = json!({"id":"abcdefghijk","availability":"public","formats":[]});
        assert_eq!(
            inventory(&response, "zzzzzzzzzzz").await.err(),
            Some("INVALID_RESPONSE")
        );
        assert_eq!(
            inventory(&response, "abcdefghijk").await.err(),
            Some("NO_FORMAT")
        );
        response["is_live"] = json!(true);
        assert_eq!(
            inventory(&response, "abcdefghijk").await.err(),
            Some("NO_LIVE_MANIFEST")
        );
    }
}
