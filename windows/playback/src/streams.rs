use crate::{catalog, client, network, read, Result};
use reqwest::Url;
use serde_json::{json, Value};
use std::collections::BTreeSet;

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
    let edge = if width == 0 {
        height
    } else {
        width
            .min(height)
            .max(width.max(height).saturating_mul(9) / 16)
    };
    [144, 240, 360, 480, 720, 1080, 1440, 2160, 4320]
        .into_iter()
        .min_by_key(|step| edge.abs_diff(*step))
        .unwrap_or(edge)
}
struct Format<'a> {
    url: &'a str,
    audio: Option<&'a str>,
    edge: u64,
    fps: f64,
    codec: &'a str,
    bitrate: u64,
    sdr: bool,
}
fn select(formats: Vec<Format>, height: u64, hls: bool) -> Result<Value> {
    let heights: BTreeSet<_> = formats.iter().map(|item| item.edge).collect();
    let best = formats
        .iter()
        .filter(|item| height == 0 || item.edge <= height)
        .max_by_key(|item| {
            let codec = item.codec;
            let rank = if codec.contains("vp9") || codec.contains("vp09") {
                2
            } else if codec.contains("avc") {
                1
            } else {
                0
            };
            let sdr = item.sdr
                && !codec.contains("vp9.2")
                && !codec.contains("vp09.02")
                && !(codec.contains("av01") && codec.contains(".10"));
            (
                item.edge,
                sdr,
                (item.fps * 1000.).round() as u64,
                rank,
                item.bitrate,
            )
        })
        .or_else(|| formats.iter().min_by_key(|item| item.edge))
        .ok_or("NO_FORMAT")?;
    let qualities: Vec<_> = std::iter::once("Auto".to_string())
        .chain(heights.iter().rev().map(|edge| format!("{edge}p")))
        .collect();
    let mut data = json!({"streamUrl":best.url,"quality":format!("{}p",best.edge),"qualities":qualities,"fps":best.fps});
    if hls {
        let mut master = String::from("#EXTM3U\n");
        if let Some(audio) = best.audio {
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
fn tracks(streams: &Value, height: u64) -> Result<Value> {
    let adaptive = streams["adaptiveFormats"].as_array().into_iter().flatten();
    let audio = adaptive
        .clone()
        .filter(|item| {
            item["mimeType"]
                .as_str()
                .is_some_and(|mime| mime.starts_with("audio/"))
        })
        .filter_map(|item| Some((item, media(item["url"].as_str()?, false)?)))
        .max_by_key(|(item, _)| {
            (
                item["audioTrack"]["audioIsDefault"] == true,
                item["mimeType"]
                    .as_str()
                    .unwrap_or_default()
                    .contains("opus"),
                item["bitrate"].as_u64(),
            )
        })
        .map(|(_, url)| url);
    let formats = adaptive
        .map(|item| (item, true))
        .chain(
            streams["formats"]
                .as_array()
                .into_iter()
                .flatten()
                .map(|item| (item, false)),
        )
        .filter_map(|(item, split)| {
            let codec = item["mimeType"].as_str()?;
            let resolution = item["height"].as_u64()?;
            if !codec.starts_with("video/") || resolution == 0 || split && audio.is_none() {
                return None;
            }
            Some(Format {
                url: media(item["url"].as_str()?, false)?,
                audio: if split { audio } else { None },
                edge: class(item["width"].as_u64().unwrap_or_default(), resolution),
                fps: item["fps"].as_f64().unwrap_or_default(),
                codec,
                bitrate: item["bitrate"].as_u64().unwrap_or_default(),
                sdr: !item["qualityLabel"]
                    .as_str()
                    .unwrap_or_default()
                    .contains("HDR"),
            })
        })
        .collect();
    select(formats, height, false)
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
        if name == key {
            return Some(value);
        }
        rest = tail;
    }
    None
}
fn playlist(text: &str, height: u64) -> Result<Value> {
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
        return Err("UNAVAILABLE");
    }
    let mut groups = std::collections::HashMap::new();
    for line in &lines {
        if !line.starts_with("#EXT-X-MEDIA:") || attr(line, "TYPE") != Some("AUDIO") {
            continue;
        }
        if let (Some(group), Some(url)) = (
            attr(line, "GROUP-ID"),
            attr(line, "URI").and_then(|uri| media(uri, true)),
        ) {
            let priority = (
                attr(line, "DEFAULT") == Some("YES"),
                line.contains("original"),
            );
            let entry = groups.entry(group).or_insert((priority, url));
            if priority > entry.0 {
                *entry = (priority, url)
            }
        }
    }
    let formats = lines
        .windows(2)
        .filter_map(|pair| {
            let line = pair[0];
            if !line.starts_with("#EXT-X-STREAM-INF:") {
                return None;
            }
            let (width, resolution) = attr(line, "RESOLUTION")?.split_once('x')?;
            let audio = match attr(line, "AUDIO") {
                Some(group) => Some(groups.get(group)?.1),
                None => None,
            };
            Some(Format {
                url: media(pair[1], true)?,
                audio,
                edge: class(width.parse().ok()?, resolution.parse().ok()?),
                fps: attr(line, "FRAME-RATE")
                    .and_then(|fps| fps.parse().ok())
                    .unwrap_or_default(),
                codec: attr(line, "CODECS").unwrap_or_default(),
                bitrate: attr(line, "BANDWIDTH")?.parse().ok()?,
                sdr: !matches!(attr(line, "VIDEO-RANGE"), Some("PQ" | "HLG")),
            })
        })
        .collect();
    select(formats, height, true)
}
async fn inventory(response: &Value, id: &str, height: u64, method: &str) -> Result<Value> {
    match response["playabilityStatus"]["status"].as_str() {
        Some("OK") => (),
        Some("LOGIN_REQUIRED" | "AGE_CHECK_REQUIRED") => return Err("LOGIN_REQUIRED"),
        Some(_) => return Err("UNAVAILABLE"),
        None => return Err("INVALID_RESPONSE"),
    }
    let details = &response["videoDetails"];
    if details["videoId"] != id {
        return Err("INVALID_RESPONSE");
    }
    let live = details["isLive"] == true;
    let streams = &response["streamingData"];
    let mut data = if method == "resolveHls" || live {
        Err("NO_FORMAT")
    } else {
        tracks(streams, height)
    };
    if method != "resolveTracks"
        && (data.is_err()
            || height != 0
                && data
                    .as_ref()
                    .is_ok_and(|item| item["quality"] != format!("{height}p")))
    {
        if let Some(url) = streams["hlsManifestUrl"]
            .as_str()
            .and_then(|uri| media(uri, true))
        {
            let bytes = read(client()?.get(url).send().await.map_err(network)?, 2_000_000).await?;
            data = playlist(
                std::str::from_utf8(&bytes).map_err(|_| "INVALID_RESPONSE")?,
                height,
            );
        }
    }
    let mut data = data?;
    data["id"] = json!(id);
    data["title"] = json!(details["title"].as_str().unwrap_or(id));
    data["channel"] = json!(details["author"].as_str().unwrap_or("YouTube"));
    data["durationSec"] = json!(details["lengthSeconds"]
        .as_str()
        .and_then(|seconds| seconds.parse::<u64>().ok())
        .unwrap_or_default());
    data["thumbnail"] = json!(format!("https://i.ytimg.com/vi/{id}/hqdefault.jpg"));
    data["isLive"] = json!(live);
    data["fromYoutube"] = json!(true);
    Ok(data)
}
pub async fn resolve(args: &Value) -> Result<Value> {
    let id = args["id"]
        .as_str()
        .filter(|id| catalog::valid_id(id))
        .ok_or("INVALID_REQUEST")?;
    let response = catalog::call("player", json!({"videoId":id})).await?;
    inventory(
        &response,
        id,
        args["maxHeight"].as_u64().unwrap_or_default(),
        args["method"].as_str().unwrap_or_default(),
    )
    .await
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn high_rate_and_default_audio() {
        let mut list = vec![
            json!({"url":"https://a.googlevideo.com/videoplayback?original","mimeType":"audio/mp4","audioTrack":{"audioIsDefault":true}}),
            json!({"url":"https://a.googlevideo.com/videoplayback?dub","mimeType":"audio/opus"}),
        ];
        for (width, height, fps) in [(3840, 2160, 30), (3840, 2160, 60), (1440, 2560, 60)] {
            list.push(json!({"url":"https://a.googlevideo.com/videoplayback","mimeType":"video/webm","width":width,"height":height,"fps":fps}));
        }
        for height in [1440, 2160] {
            let data = tracks(&json!({"adaptiveFormats":list}), height).unwrap();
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
        assert!(playlist(text, 0).is_err());
        let paired=format!("{text}\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",URI=\"https://v.googlevideo.com/a.m3u8\"");
        assert_eq!(playlist(&paired, 0).unwrap()["fps"], 59.94);
        assert_eq!(
            playlist(&format!("{paired}\n#EXT-X-SESSION-KEY:METHOD=AES-128"), 0),
            Err("UNAVAILABLE")
        );
        assert!(playlist(&paired.replace("v.googlevideo.com", "localhost"), 0).is_err());
    }
    #[tokio::test]
    async fn denial_precedes_selection() {
        assert_eq!(
            inventory(
                &json!({"playabilityStatus":{"status":"LOGIN_REQUIRED"}}),
                "abcdefghijk",
                0,
                "resolve"
            )
            .await,
            Err("LOGIN_REQUIRED")
        );
    }
}
