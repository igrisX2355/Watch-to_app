use super::*;
use bytes::Bytes;
use std::collections::HashMap;
use std::sync::{atomic::AtomicUsize, Mutex};
use tokio::sync::OnceCell;

const MAX_CACHE: usize = 32 << 20;
const MAX_RESOURCE: usize = 8 << 20;

struct Fragment {
    url: Url,
    opening: Option<OnceCell<Delivery<Option<Bytes>>>>,
}

pub(super) struct Hls {
    base: String,
    master: String,
    live: bool,
    start: f64,
    lists: Vec<OnceCell<Delivery<Bytes>>>,
    resources: Mutex<HashMap<String, Arc<Fragment>>>,
    used: AtomicUsize,
    max_resource: usize,
    max_cache: usize,
}

impl Hls {
    pub(super) fn new(
        base: &str,
        tracks: usize,
        live: bool,
        start: f64,
        high_rate_bps: Option<u64>,
    ) -> Self {
        let max_resource = match high_rate_bps {
            Some(bitrate) if !live => {
                (bitrate.min(64 << 20) as usize / 2).clamp(MAX_RESOURCE, 32 << 20)
            }
            _ => MAX_RESOURCE,
        };
        let mut master = String::from("#EXTM3U\n");
        if tracks == 2 {
            master.push_str(&format!("#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",NAME=\"Default\",DEFAULT=YES,AUTOSELECT=YES,URI=\"{base}1.m3u8\"\n"));
        }
        let audio = if tracks == 2 { ",AUDIO=\"a\"" } else { "" };
        let bandwidth = high_rate_bps.unwrap_or_default().max(1);
        master.push_str(&format!(
            "#EXT-X-STREAM-INF:BANDWIDTH={bandwidth}{audio}\n{base}0.m3u8\n"
        ));
        Self {
            base: base.to_owned(),
            master,
            live,
            start,
            lists: (0..tracks).map(|_| OnceCell::new()).collect(),
            resources: Mutex::default(),
            used: AtomicUsize::new(0),
            max_resource,
            max_cache: (max_resource * 3 + (8 << 20)).max(MAX_CACHE),
        }
    }

    pub(super) async fn response(
        &self,
        source: &Arc<Relay>,
        name: &str,
        request: Option<(u64, u64)>,
    ) -> Delivery<Response> {
        let playlist = |body: Bytes| {
            (
                [(header::CONTENT_TYPE, "application/vnd.apple.mpegurl")],
                body,
            )
                .into_response()
        };
        if name == "master.m3u8" {
            if !self.live {
                if self.lists.len() == 2 {
                    tokio::try_join!(load(source, 0), load(source, 1))?;
                } else {
                    load(source, 0).await?;
                }
            }
            return Ok(playlist(self.master.clone().into()));
        }
        if let Some(index) = name
            .strip_suffix(".m3u8")
            .and_then(|text| text.parse::<usize>().ok())
            .filter(|index| *index < self.lists.len())
        {
            return Ok(playlist(load(source, index).await?));
        }
        let resource = self
            .resources
            .lock()
            .map_err(|_| INVALID)?
            .get(name)
            .cloned();
        let Some(resource) = resource else {
            return Ok(StatusCode::NOT_FOUND.into_response());
        };
        if let Some(bytes) = self.cached(&resource).await? {
            let total = bytes.len() as u64;
            let builder = headers(request, total)?;
            let (first, last) = request.unwrap_or((0, total - 1));
            return builder
                .body(Body::from(
                    bytes.slice(first as usize..=last.min(total - 1) as usize),
                ))
                .map_err(|_| INVALID);
        }
        let range = request.map(|(first, last)| {
            if last == u64::MAX {
                format!("bytes={first}-")
            } else {
                format!("bytes={first}-{last}")
            }
        });
        let mut response = upstream(&resource.url, range).await?;
        if response.status() == StatusCode::PARTIAL_CONTENT {
            let (first, last) = request.ok_or(INVALID)?;
            let (end, _) = response
                .headers()
                .get(header::CONTENT_RANGE)
                .and_then(|value| value.to_str().ok())
                .and_then(|text| validate(text, first, last))
                .ok_or(INVALID)?;
            if response
                .content_length()
                .is_some_and(|size| size != end - first + 1)
            {
                return Err(INVALID);
            }
        } else if request.is_some_and(|(start, _)| start != 0) {
            return Err(INVALID);
        }
        let mut builder = Response::builder().status(response.status());
        for key in [
            header::CONTENT_LENGTH,
            header::CONTENT_TYPE,
            header::CONTENT_RANGE,
            header::ACCEPT_RANGES,
        ] {
            if let Some(value) = response.headers().get(&key) {
                builder = builder.header(key, value);
            }
        }
        let relay = source.clone();
        let body = async_stream::stream! {
            loop {
                tokio::select! {
                    _ = relay.stop.cancelled() => break,
                    result = response.chunk() => match result {
                        Ok(Some(bytes)) => yield Ok(bytes),
                        Ok(None) => break,
                        Err(error) => { relay.record(NETWORK); yield Err(error); break; }
                    }
                }
            }
        };
        builder.body(Body::from_stream(body)).map_err(|_| INVALID)
    }

    async fn cached(&self, resource: &Fragment) -> Delivery<Option<Bytes>> {
        let Some(cell) = &resource.opening else {
            return Ok(None);
        };
        cell.get_or_init(|| async {
            let response = upstream(&resource.url, None).await?;
            let Some(size) = response
                .content_length()
                .filter(|size| (1..=self.max_resource as u64).contains(size))
            else {
                return Ok(None);
            };
            let size = size as usize;
            if self.used.fetch_add(size, Ordering::Relaxed) + size > self.max_cache {
                self.used.fetch_sub(size, Ordering::Relaxed);
                return Ok(None);
            }
            let result = crate::read(response, size).await;
            match result {
                Ok(bytes) if bytes.len() == size => Ok(Some(Bytes::from(bytes))),
                _ => {
                    self.used.fetch_sub(size, Ordering::Relaxed);
                    Ok(None)
                }
            }
        })
        .await
        .clone()
    }

    fn rewrite(
        &self,
        origin: &Url,
        text: &str,
        index: usize,
    ) -> Delivery<(String, Vec<Arc<Fragment>>)> {
        if text.lines().next() != Some("#EXTM3U")
            || !self.live && !text.lines().any(|line| line.trim() == "#EXT-X-ENDLIST")
        {
            return Err(INVALID);
        }
        let mut output = String::new();
        let mut segments = Vec::new();
        let mut durations = Vec::new();
        let mut duration = None;
        let fragmented = text.contains("#EXT-X-MAP:");
        let generation = uuid::Uuid::new_v4().simple();
        for line in text.lines().map(str::trim).filter(|line| !line.is_empty()) {
            if line.starts_with("#EXT-X-KEY:")
                || line.starts_with("#EXT-X-SESSION-KEY:")
                || line.starts_with("#EXT-X-STREAM-INF:")
            {
                return Err(INVALID);
            }
            if let Some(value) = line.strip_prefix("#EXTINF:") {
                duration = value
                    .split(',')
                    .next()
                    .and_then(|field| field.parse::<f64>().ok())
                    .filter(|seconds| seconds.is_finite() && *seconds > 0.0);
            }
            let map = line.starts_with("#EXT-X-MAP:");
            if line.starts_with('#') && !map {
                if line.contains("URI=") {
                    return Err(INVALID);
                }
                output.push_str(line);
            } else {
                let value = if map {
                    if line.matches("URI=").count() != 1 {
                        return Err(INVALID);
                    }
                    line.split_once("URI=\"")
                        .and_then(|(_, tail)| tail.split_once('"'))
                        .map(|(value, _)| value)
                        .ok_or(INVALID)?
                } else {
                    line
                };
                let url = origin.join(value).map_err(|_| INVALID)?;
                if !trusted(&url) || segments.len() >= 60000 {
                    return Err(INVALID);
                }
                let extension = match url.path().rsplit('.').next() {
                    Some(ext @ ("m4s" | "mp4" | "aac" | "m4a" | "ts")) => ext,
                    _ if map => "mp4",
                    _ if fragmented => "m4s",
                    _ => "ts",
                };
                let name = format!("{index}-{generation}-{}.{extension}", segments.len());
                let local = format!("{}{name}", self.base);
                if map {
                    output.push_str(
                        &line.replace(&format!("URI=\"{value}\""), &format!("URI=\"{local}\"")),
                    );
                } else {
                    output.push_str(&local);
                }
                durations.push(if map {
                    0.0
                } else {
                    duration.take().ok_or(INVALID)?
                });
                segments.push((name, url));
            }
            output.push('\n');
        }
        if !self.live && !durations.iter().any(|seconds| *seconds > 0.0) {
            return Err(INVALID);
        }
        let opening = if self.live || text.contains("BYTERANGE") {
            vec![]
        } else {
            crate::opening::opening_media(&durations, self.start)
        };
        let mut warm = Vec::new();
        let mut resources = self.resources.lock().map_err(|_| INVALID)?;
        if self.live && resources.len() + segments.len() > 60000 {
            resources.retain(|name, _| !name.starts_with(&format!("{index}-")));
        }
        for (position, (name, url)) in segments.into_iter().enumerate() {
            let selected = opening.contains(&(position as u32));
            let fragment = Arc::new(Fragment {
                url,
                opening: selected.then(OnceCell::new),
            });
            if selected {
                warm.push(fragment.clone());
            }
            resources.insert(name, fragment);
        }
        Ok((output, warm))
    }
}

pub(super) async fn load(source: &Arc<Relay>, index: usize) -> Delivery<Bytes> {
    let hls = source.hls.as_ref().ok_or(INVALID)?;
    let fetch = || async {
        let response = upstream(&source.tracks[index], None).await?;
        let origin = response.url().clone();
        let bytes = crate::read(response, 4 << 20).await.map_err(|_| INVALID)?;
        let (text, warm) = hls.rewrite(
            &origin,
            std::str::from_utf8(&bytes).map_err(|_| INVALID)?,
            index,
        )?;
        for resource in warm {
            let source = source.clone();
            tokio::spawn(async move {
                let Some(hls) = &source.hls else { return };
                tokio::select! {
                    _ = source.stop.cancelled() => (),
                    result = hls.cached(&resource) => {
                        if let Err(code @ (401 | 403 | 429)) = result {
                            source.record(code);
                        }
                    },
                }
            });
        }
        Ok(Bytes::from(text))
    };
    if hls.live {
        fetch().await
    } else {
        hls.lists[index]
            .get_or_init(|| async {
                tokio::time::timeout(Duration::from_secs(7), fetch())
                    .await
                    .unwrap_or(Err(NETWORK))
            })
            .await
            .clone()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn rewind_opening_and_origin_rules() {
        let root = Url::parse("https://example.googlevideo.com/v.m3u8").unwrap();
        let hls = Hls::new("http://127.0.0.1:9/token/", 1, false, 5.0, None);
        let mut list = String::from("#EXTM3U\n#EXT-X-MAP:URI=\"init.mp4\"\n");
        for index in 0..6 {
            list.push_str(&format!("#EXTINF:2,\n{index}.m4s\n"));
        }
        assert!(hls.rewrite(&root, &list, 0).is_err());
        list.push_str("#EXT-X-ENDLIST\n");
        for bad in [
            "http://example.googlevideo.com/path",
            "https://localhost/path",
            "https://a.googlevideo.com:81/path",
            "#EXT-X-KEY:METHOD=AES-128",
        ] {
            assert!(hls.rewrite(&root, &list.replace("0.m4s", bad), 0).is_err());
        }
        let (text, warm) = hls.rewrite(&root, &list, 0).unwrap();
        assert!(!text.contains("googlevideo"));
        assert_eq!(
            warm.iter().map(|item| item.url.path()).collect::<Vec<_>>(),
            ["/init.mp4", "/0.m4s", "/2.m4s", "/3.m4s", "/4.m4s"]
        );
        assert!(hls
            .rewrite(
                &root,
                &list.replace("#EXTINF:2,", "#EXT-X-BYTERANGE:5@0\n#EXTINF:2,"),
                0
            )
            .unwrap()
            .1
            .is_empty());
    }

    #[test]
    fn high_rate_opening_fits_large_segments_but_stays_bounded() {
        let high = Hls::new("", 2, false, 0.0, Some(64_000_000));
        assert!(high.master.contains("BANDWIDTH=64000000,AUDIO="));
        assert!(high.max_resource >= 24_000_000);
        assert!(high.max_cache >= 3 * high.max_resource);
        assert!(Hls::new("", 2, false, 0.0, Some(u64::MAX)).max_cache <= 104 << 20);
        assert_eq!(
            Hls::new("", 2, true, 0.0, Some(64_000_000)).max_cache,
            MAX_CACHE
        );
        assert_eq!(Hls::new("", 2, false, 0.0, None).max_cache, MAX_CACHE);
    }

    #[tokio::test]
    async fn vod_master_requires_both_playlists_and_preserves_audio_errors() {
        let origin = Url::parse("https://v.googlevideo.com/a.m3u8").unwrap();
        let empty = "#EXTM3U\n#EXT-X-MAP:URI=\"init.mp4\"\n#EXT-X-ENDLIST";
        assert!(Hls::new("", 2, false, 0.0, None)
            .rewrite(&origin, empty, 1)
            .is_err());
        for code in [403, 404, 429, INVALID] {
            let hls = Hls::new("", 2, false, 0.0, None);
            hls.lists[0].set(Ok(Bytes::from_static(b"video"))).unwrap();
            hls.lists[1].set(Err(code)).unwrap();
            let source = Arc::new(Relay {
                hls: Some(hls),
                high_rate: false,
                tracks: vec![],
                stop: CancellationToken::new(),
                status: Arc::new(AtomicU16::new(0)),
            });
            let result = handle(
                State(source.clone()),
                Path("master.m3u8".to_owned()),
                Method::GET,
                HeaderMap::new(),
            )
            .await;
            assert!(!result.status().is_success());
            assert_eq!(source.status.load(Ordering::Relaxed), code);
            assert_eq!(source.stop.is_cancelled(), matches!(code, 403 | 429));
        }
    }

    #[tokio::test]
    async fn high_rate_prefetch_and_playback_share_large_fragment() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let url = format!("http://{}/part", listener.local_addr().unwrap())
            .parse()
            .unwrap();
        let hits = Arc::new(AtomicUsize::new(0));
        let requests = hits.clone();
        let size = MAX_RESOURCE + 1;
        let routes = Router::new().route(
            "/part",
            get(move || {
                requests.fetch_add(1, Ordering::Relaxed);
                async move { vec![42u8; size] }
            }),
        );
        let fixture = tokio::spawn(async move {
            axum::serve(listener, routes).await.unwrap();
        });
        let hls = Hls::new("", 2, false, 0.0, Some(48_000_000));
        let fragment = Fragment {
            url,
            opening: Some(OnceCell::new()),
        };
        let (warm, player) = tokio::join!(hls.cached(&fragment), hls.cached(&fragment));
        let warm = warm.unwrap().unwrap();
        let player = player.unwrap().unwrap();
        assert_eq!(player.len(), size);
        assert_eq!(warm.as_ptr(), player.as_ptr());
        assert_eq!(hits.load(Ordering::Relaxed), 1);
        assert_eq!(hls.used.load(Ordering::Relaxed), size);
        fixture.abort();
    }
}
