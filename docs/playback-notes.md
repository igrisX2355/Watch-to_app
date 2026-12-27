# Watchto playback notes (RustTube workflow)

Date: 2026-12-25. Working notes / findings, so nothing gets lost.

## Root cause of the "stops at ~1 minute" bug
- RustyPipe (crates.io 0.11.4, default order `[Ios, Tv]`) returns iOS adaptive
  video-only + audio URLs. YouTube now cuts **anonymous Innertube adaptive
  stream URLs off after ~1 MB unless they carry a PO token**. Past that byte
  offset the CDN answers **HTTP 403** for every rendition (verified directly,
  without libmpv). This is exactly why playback died around 55-63s.
- RustTube (github.com/amitskr/RustTube) hits the same wall and documents it in
  `src/api/streams.rs`: "YouTube now cuts anonymous Innertube stream URLs off
  after ~1 MB unless the request carries a PO token, so ... yt-dlp provides the
  formats". Its inner fix is the **HLS path**: Apple (visionOS/iOS) clients
  return a `hlsManifestUrl` whose media is served as short HLS segments, not as
  one ranged `videoplayback` file. Segments are not subject to the 1 MB cutoff.

## Verified facts (Termux + Android libmpv)
- **visionOS** Innertube client (`clientName VISIONOS`, version 1.02, id 101,
  visitorData required) returns `hlsManifestUrl` for the test videos, including
  `xgSpG8UmStk` and `rZ_e-s6VvR4`. iOS returns `hls=false` in this environment.
- Master manifest is fetched fine with UA + `Referer`/`Origin: youtube.com`.
- Master has **26 variants** for `xgSpG8UmStk` (up to 3840x2160) and audio is a
  **separate rendition**: `#EXT-X-MEDIA:TYPE=AUDIO` groups 233/234 (AAC 44.1k).
  Variant lines reference `AUDIO="233"` / `AUDIO="234"`.
- **Playing the raw master in libmpv stalls**: ffmpeg opens *every* playlist a
  master lists before starting (`select_master` comment in RustTube). 20s+
  startup, looked like a hang.
- **Playing a single selected variant directly works**: 1920x1080 HLS played
  100s continuously in libmpv, seeking + 1.25x speed OK. So libmpv + HLS is the
  right stack; no need for a byte-range proxy.
- **Audio master trick**: build a tiny local master with only
  `#EXTM3U`, `#EXT-X-VERSION:6`, the one matching `#EXT-X-MEDIA` audio line,
  the chosen `#EXT-X-STREAM-INF` line, then its URI.
- **Gotcha**: a *local* `.m3u8` makes ffmpeg restrict `protocol_whitelist` to
  `file,crypto,data`, so remote `https` audio/video URIs are refused with
  `Protocol 'https' not on whitelist`. Fix: set mpv
  `demuxer-lavf-o=protocol_whitelist=file,http,https,tcp,tls,crypto,data`.
  (Confirmed with ffprobe: with the whitelist the assembled master decodes
  `aac 44100 stereo` + `vp9 3840x2026`.)
- Alternative to the whitelist: serve the assembled master over a local HTTP
  loopback proxy (RustTube's approach) so the base protocol is http. Not needed
  if we set the whitelist property.

## Implemented Android path
- RustyPipe handles catalog search and trending only. `backend-ffi` resolves
  playback via visionOS, then iOS, then Android VR. Each attempt includes
  fetching and parsing a master. Stop at first success; a single client's
  `LOGIN_REQUIRED` does not prevent the other anonymous attempts. Only unanimous
  denial produces that status, which Watchto displays as stream unavailable.
  Budgets are 9/5/4s within Dart's 20s timeout.
- As in RustTube's `src/api/streams.rs`, reuse successful VOD manifests for
  up to four hours. Watchto keeps at most 12 entries in memory. Concurrent
  lookups of the same video share a lock; quality changes select a new variant
  and its matching audio from the cached master. Live streams and failures are
  not cached. Playback errors invalidate the entry before a manual retry.
- On December 26, 2026 the updated Rust library also returned `LOGIN_REQUIRED`
  from all three clients on a cold `f-9IaGAlgEA` lookup at 2160p. This happens before the master is
  available. Reusing an existing manifest does not fix a denied cold start.
- Before indexing audio, Android libmpv with generated 168s VOD fixtures: picture
  advanced after 1s to 79s seek, but MPEG-TS audio at 1440p drifted by 2.9s
  in the post-seek sample; separate fMP4 audio lost its timestamp at both
  1440p and 2160p. These are failures, not evidence of full A/V recovery.
  Probe with `dart --disable-dart-dev tool/test_seek.dart <fixture-dir> 2160`
  where the fixture contains `video.m3u8` (fMP4) and `audio.m3u8`.
- Rust assembles one variant and matching audio, preferring AVC at equal
  height. Auto caps at 1080p; 1440p and 2160p are manual ceilings.
- Local file whitelist failed in libmpv. Dart serves the master or index over
  loopback HTTP with a unique path per load. Segments stay remote. Release
  old paths on replacement, failure or disposal. Select video and audio in mpv.
- Both room layouts show buffered position and cache stalls from media_kit.
- Buffering stays: `cache yes`, 25s read-ahead, `cache-pause`, startup wait 0.5s,
  64 MiB demuxer cache. Controlled-stall test passes.
- Saved room position is passed as the media start offset, so mpv seeks while
  loading instead of waiting for track dimensions before the app seeks.

## Native checks (Termux, Android libmpv, headless)
- `jNQXAC9IVRw` 240p short playback, `xgSpG8UmStk` 360p 65s and
  `rZ_e-s6VvR4` 1080p 65s passed with audio, pause, seek and 1.25x.
- `rZ_e-s6VvR4` 2160p reached 100s, but seek back to 79s timed out
  after 12s. Do not count that run as a full pass.
- Controlled stall test missed cache pause once; rerun passed with 25s ahead.
- Rechecked `3AYEIes83I8` after startup tuning: 720p tracks ready in 4.15s,
  1080p in 2.76s; both played and passed seek/resume with A/V drift under 22ms.
- Use `android/app/src/main/jniLibs/arm64-v8a` first in `LD_LIBRARY_PATH`;
  set `LIBMPV_LIBRARY_PATH` to the absolute Android arm64 libmpv.so path.
  Run `dart --disable-dart-dev tool/test_stream.dart 3AYEIes83I8:1080:100`.
  Headless tests do not verify the installed Android UI or hardware decoding.

## High-resolution VOD seek workaround (2026-12-26)
- On the original HLS path, seeking `f-9IaGAlgEA` from 1s to 79s at 1440p
  returned video EOF while audio advanced and `avsync` reported zero. At
  2160p the same seek stalled in buffering. Accurate seeking alone did not fix it.
- `PlaybackSource.fromResolved` uses the resolved quality, not the requested
  ceiling. For 1440p/2160p fragmented MP4 VOD, it builds an mpv EDL from
  `EXT-X-MAP` and `EXTINF`. Fetch video and audio playlists concurrently and
  index each fMP4 track with its own initialization and segment durations.
  Non-fMP4 audio still uses the audio playlist directly; TS drift remains
  unresolved. mpv opens fragments directly. Live, lower qualities and
  unsupported video layouts keep the original HLS master.
- Both generated 2560x1440 and 3840x2160 fMP4 pairs passed `tool/test_seek.dart`
  for targets 79, 157, 23 and 101 seconds. Screenshots changed and audio PTS
  advanced at all eight targets. One 4K sample during screenshot capture
  reported 253 ms offset (218 ms on re-read); other final offsets were below
  1 ms. These headless local tests do not establish playback of the denied title.
- With the native environment above, run `WATCHTO_SEEK_PROBE=1 dart
  --disable-dart-dev tool/test_stream.dart f-9IaGAlgEA:1440 f-9IaGAlgEA:2160
  3AYEIes83I8:1440 3AYEIes83I8:2160`. The probe compares screenshots and
  audio timestamps after forward and backward seeks, and checks decoded
  dimensions, buffering and A/V offset. Use clips with motion at sample times.
