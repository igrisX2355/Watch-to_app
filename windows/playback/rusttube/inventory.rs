#[derive(Clone, Debug, Default)]
pub struct StreamFormat {
    #[allow(dead_code)]
    pub itag: u32,
    pub url: String,
    pub mime: String,
    pub codecs: String,
    pub bitrate: u64,
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub quality_label: String,
    pub audio_language: Option<String>,
    pub audio_default: bool,
    pub content_length: Option<u64>,
    pub is_audio: bool,
    pub is_muxed: bool,
}

#[derive(Clone, Debug, Default)]
pub struct CaptionTrack {
    pub json3_url: Option<String>,
    pub srv3_url: Option<String>,
    pub lang: String,
    pub name: String,
    pub url: String,
    pub auto: bool,
}

#[derive(Clone, Debug, Default)]
pub struct Storyboard {
    pub url_template: String,
    pub width: u32,
    pub height: u32,
    pub count: u32,
    pub cols: u32,
    pub rows: u32,
    pub interval_ms: u32,
}


#[derive(Clone, Debug, PartialEq, Eq)]
pub enum EndScreenTarget {
    Video { id: String, playlist_id: Option<String> },
    Playlist { id: String, video_id: Option<String> },
    Channel { id: String },
}

#[derive(Clone, Debug)]
pub struct EndScreenElement {
    pub style: String,
    pub title: String,
    pub image: Option<String>,
    pub left: f32,
    pub top: f32,
    pub width: f32,
    pub aspect_ratio: f32,
    pub start_secs: f64,
    pub end_secs: f64,
    pub target: Option<EndScreenTarget>,
}

#[derive(Clone, Debug, Default)]
pub struct StreamInfo {
    #[allow(dead_code)]
    pub id: String,
    pub title: String,
    pub author: String,
    pub channel_id: String,
    pub length_secs: u64,
    #[allow(dead_code)]
    pub view_count: Option<u64>,
    pub description: String,
    pub is_live: bool,
    pub hls_url: Option<String>,
    pub video: Vec<StreamFormat>,
    pub audio: Vec<StreamFormat>,
    pub muxed: Vec<StreamFormat>,
    pub captions: Vec<CaptionTrack>,
    pub original_language: Option<String>,
    pub default_caption_index: Option<usize>,
    pub storyboard: Option<Storyboard>,
    pub loudness_db: Option<f64>,
    pub source: &'static str,
    pub hls_only: bool,
    pub endscreen: Vec<EndScreenElement>,
}
pub fn s(v: &Value, ptr: &str) -> Option<String> {
    v.pointer(ptr).and_then(Value::as_str).map(str::to_string)
}
fn clean_lang(code: &str) -> Option<String> {
    let c = code.trim().trim_end_matches("-orig").trim();
    if c.is_empty() {
        return None;
    }
    let low = c.to_ascii_lowercase();
    if matches!(low.as_str(), "und" | "zxx" | "mul" | "qaa" | "none" | "unknown") {
        return None;
    }
    Some(c.to_string())
}
fn sort_formats(info: &mut StreamInfo) {
    info.video.sort_by(|a, b| (b.height, b.fps, b.bitrate).cmp(&(a.height, a.fps, a.bitrate)));
    info.audio.sort_by(|a, b| b.bitrate.cmp(&a.bitrate));
}
pub(crate) fn verification_requested(error: &str) -> bool {
    let e = error.to_ascii_lowercase();
    e.contains("not a bot")
        || e.contains("confirm your age")
        || e.contains("login_required")
        || e.contains("age_check_required")
}
pub(crate) fn is_unavailable(error: &str) -> bool {
    let e = error.to_ascii_lowercase();
    let private = e.contains("private video") || e.contains("video is private");
    private
        || !verification_requested(&e)
            && ["(unplayable)", "(error)", "video unavailable", "video is unavailable", "video is not available", "has been removed", "members-only", "available to this channel's members"]
                .iter()
                .any(|m| e.contains(m))
}
pub(crate) fn needs_sign_in(error: &str) -> bool {
    let e = error.to_ascii_lowercase();
    verification_requested(&e) || e.contains("sign in to") || e.contains("age-restricted") || e.contains("--cookies")
}
fn ytdlp_inventory(video_id: &str, out: &std::process::Output) -> Result<StreamInfo> {
    let stderr = String::from_utf8_lossy(&out.stderr);
    if !out.status.success() {
        return Err(anyhow!("{}", stderr.lines().last().unwrap_or("yt-dlp failed")));
    }
    let v: Value = serde_json::from_slice(&out.stdout)?;
    let mut info = StreamInfo {
        id: video_id.to_string(),
        title: s(&v, "/title").unwrap_or_default(),
        author: s(&v, "/channel").or_else(|| s(&v, "/uploader")).unwrap_or_default(),
        channel_id: s(&v, "/channel_id").unwrap_or_default(),
        length_secs: v.get("duration").and_then(Value::as_f64).unwrap_or(0.0) as u64,
        view_count: v.get("view_count").and_then(Value::as_u64),
        description: s(&v, "/description").unwrap_or_default(),
        is_live: v.get("is_live").and_then(Value::as_bool).unwrap_or(false),
        source: "yt-dlp",
        ..Default::default()
    };
    for f in v.get("formats").and_then(Value::as_array).into_iter().flatten() {
        let Some(url) = s(f, "/url") else { continue };
        let proto = s(f, "/protocol").unwrap_or_default();
        let vcodec = s(f, "/vcodec").unwrap_or_else(|| "none".into());
        let acodec = s(f, "/acodec").unwrap_or_else(|| "none".into());
        if (vcodec == "none" && acodec == "none") || f.get("has_drm").and_then(Value::as_bool) == Some(true) {
            continue;
        }
        if proto.contains("m3u8") {
            if info.hls_url.is_none() {
                info.hls_url = s(f, "/manifest_url").or(Some(url.clone()));
            }
            continue;
        }
        if proto != "https" && proto != "http" {
            continue;
        }
        let height = f.get("height").and_then(Value::as_u64).unwrap_or(0) as u32;
        let sf = StreamFormat {
            itag: s(f, "/format_id").and_then(|x| x.split('-').next().and_then(|n| n.parse().ok())).unwrap_or(0),
            url,
            mime: format!("{}/{}", if vcodec == "none" { "audio" } else { "video" }, s(f, "/ext").unwrap_or_default()),
            codecs: if vcodec == "none" { acodec.clone() } else { vcodec.clone() },
            bitrate: (f.get("tbr").and_then(Value::as_f64).unwrap_or(0.0) * 1000.0) as u64,
            width: f.get("width").and_then(Value::as_u64).unwrap_or(0) as u32,
            height,
            fps: f.get("fps").and_then(Value::as_f64).unwrap_or(0.0) as u32,
            quality_label: if height > 0 { format!("{height}p") } else { String::new() },
            audio_language: s(f, "/language"),
            audio_default: f.get("language_preference").and_then(Value::as_i64).unwrap_or(0) >= 0,
            content_length: f.get("filesize").and_then(Value::as_u64),
            is_audio: vcodec == "none",
            is_muxed: vcodec != "none" && acodec != "none",
        };
        if sf.is_muxed {
            info.muxed.push(sf);
        } else if sf.is_audio {
            info.audio.push(sf);
        } else {
            info.video.push(sf);
        }
    }
    if info.video.is_empty() && info.muxed.is_empty() && info.audio.is_empty() && info.hls_url.is_none() {
        if let Some(reason) = stderr.lines().rev().find(|line| needs_sign_in(line)) {
            return Err(anyhow!("{reason}"));
        }
        return Err(anyhow!("No playable stream found"));
    }
    for (tracks, auto) in [(&v["subtitles"], false), (&v["automatic_captions"], true)] {
        if let Some(m) = tracks.as_object() {
            for (code, list) in m {
                let by_ext = |ext: &str| list.as_array()?.iter().find(|item| item["ext"] == ext);
                if let Some(vtt) = by_ext("vtt") {
                    // Keep actual tracks, including multiple ASR languages. A timedtext
                    // URL with tlang requests an on-demand translation of another track.
                    let url = s(vtt, "/url").unwrap_or_default();
                    if auto && url.split(['?', '&']).any(|p| p.starts_with("tlang=")) {
                        continue;
                    }
                    if auto && !code.ends_with("-orig") && m.contains_key(&format!("{code}-orig")) {
                        continue;
                    }
                    info.captions.push(CaptionTrack {
                        lang: code.clone(),
                        name: s(vtt, "/name").unwrap_or(code.clone()),
                        url,
                        json3_url: by_ext("json3").and_then(|item| s(item, "/url")),
                        srv3_url: by_ext("srv3").and_then(|item| s(item, "/url")),
                        auto,
                    });
                }
            }
        }
    }
    info.original_language = s(&v, "/language")
        .and_then(|l| clean_lang(&l))
        .or_else(|| {
            v.get("formats")
                .and_then(Value::as_array)
                .and_then(|fmts| {
                    fmts.iter()
                        .filter(|f| {
                            s(f, "/vcodec").as_deref() == Some("none")
                                && s(f, "/language").and_then(|l| clean_lang(&l)).is_some()
                        })
                        .max_by_key(|f| f.get("language_preference").and_then(Value::as_i64).unwrap_or(i64::MIN))
                        .and_then(|f| s(f, "/language"))
                        .and_then(|l| clean_lang(&l))
                })
        })
        .or_else(|| {
            info.captions
                .iter()
                .find(|c| c.auto && c.lang.ends_with("-orig"))
                .and_then(|c| clean_lang(&c.lang))
        });
    sort_formats(&mut info);
    Ok(info)
}
pub fn quality_class(width: u32, height: u32) -> u32 {
    const LADDER: [u32; 9] = [144, 240, 360, 480, 720, 1080, 1440, 2160, 4320];
    let (short, long) = (width.min(height), width.max(height));
    let eq = if width == 0 { height } else { short.max(long * 9 / 16) };
    LADDER.iter().copied().min_by_key(|l| (*l as i64 - eq as i64).abs()).unwrap_or(eq)
}
pub fn is_avc(codecs: &str) -> bool {
    codecs.to_ascii_lowercase().split(',').map(str::trim).any(|c| c.starts_with("avc1") || c.starts_with("avc3") || c == "h264")
}
pub fn is_hdr_codecs(codecs: &str) -> bool {
    codecs.to_lowercase().split(',').map(str::trim).any(|c| {
        c.starts_with("vp9.2") || c.starts_with("vp09.02") || (c.starts_with("av01") && c.split('.').nth(3) == Some("10"))
    })
}
