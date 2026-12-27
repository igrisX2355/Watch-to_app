# High-Resolution Playback Framework and Integration Plan

## Goal

Make 1440p and 2160p stable primary playback choices in Watchto, using the
same platform-appropriate playback architecture as RustTube. This is a plan and
code-path analysis; it does not claim the runtime failure has already been
reproduced or fixed.

The key decision is **not** to force one player stack onto every platform:

- Android should use RustTube Android's Media3/ExoPlayer + DASH design.
- Windows should use RustTube Desktop's libmpv + local range proxy + EDL design.

RustTube Android and RustTube Desktop themselves use different integrations.

## Current Watchto Flow

### Stream resolution

`android/app/src/main/kotlin/app/watchto/watchto/YtStreams.kt` resolves
YouTube formats with NewPipeExtractor. For VOD it gathers video-only, muxed,
and audio formats, checks indexed ranges, chooses formats for the requested
quality, and builds a custom static MPD for high-resolution adaptive playback.
The generated MPD is only attached when the chosen adaptive quality is above
1080p. Its `BaseURL` entries contain the original signed Googlevideo URLs.

### Android room playback

`lib/widgets/room_video_surface.dart` selects `AndroidMedia3Surface` on Android.
`lib/widgets/android_media3_surface.dart` resolves the selected room quality
and sends the MPD or URL to the platform view. The native
`android/app/src/main/kotlin/app/watchto/watchto/Media3View.kt` creates an
ExoPlayer, sets a max-video-size constraint, calls `prepare()`, and reports
player events back over an EventChannel.

This is already Media3 playback, but it is a smaller/custom integration than
RustTube Android's shared `DashManifest` + `MediaSources` + `PlayerManager`
path. Also, the `load` method returns success immediately after `prepare()`;
that does not mean asynchronous manifest parsing, track selection, or decoder
initialization succeeded. Those failures arrive later via player events.

### Windows room playback

On Windows, `lib/widgets/room_video_surface.dart` uses media_kit/libmpv.
`lib/services/playback_source.dart` transforms `streamUrl` and `audioUrl` for
Googlevideo into Watchto's `watchto://` scheme, but it retains `dashUrl` as an
unchanged MPD string. When DASH is present, `_openTracks` writes that MPD to a
temporary file and opens the file in libmpv.

Consequently, the URLs inside a high-resolution MPD are **not** rewritten to
`watchto://`. Their media requests do not reach
`backend-ffi/src/mpv_stream.rs`'s custom reader. They instead use libmpv's
ordinary HTTPS path. This is a concrete architecture difference in the
1440p/2160p path and a strong candidate for Windows source-open instability,
especially when YouTube requires particular range behavior or request headers.
It is not, by itself, proof of the specific user's runtime failure.

## RustTube Comparison

### RustTube Android

Relevant files in `/data/user/0/com.termux/files/home/rusttube`:

- `Android/StreamTube-Android/app/src/main/java/com/streamtube/app/data/YouTubeRepository.kt`
  maps NewPipe video/audio streams and their index/init byte ranges into
  `MediaStream` values.
- `Android/StreamTube-Android/app/src/main/java/com/streamtube/app/data/model/Models.kt`
  defines `MediaStream` and its `hasIndex` validity check.
- `Android/StreamTube-Android/app/src/main/java/com/streamtube/app/player/DashManifest.kt`
  builds representations grouped by MIME/codec family. Its adaptation sets
  include alignment/SAP metadata; audio sets carry language, role, and audio
  channel configuration.
- `Android/StreamTube-Android/app/src/main/java/com/streamtube/app/player/MediaSources.kt`
  parses the generated MPD and creates a Media3 `DashMediaSource` using the
  app's configured data-source factory.
- `Android/StreamTube-Android/app/src/main/java/com/streamtube/app/player/PlayerManager.kt`
  owns ExoPlayer and enables decoder fallback in `DefaultRenderersFactory`.

Watchto already has analogous extraction and a Media3 Android room player. The
Android work is therefore to align the actual manifest, data source, renderer,
quality selection, and readiness/error reporting—not to replace Android with
libmpv.

### RustTube Desktop / Windows

Relevant files in RustTube:

- `src/api/streams.rs` selects adaptive video/audio formats and builds an mpv
  EDL source. Each source URL is passed through `player::proxy::local_url`.
- `src/player/controller.rs` loads the selected source into libmpv and applies
  playback/cache options.
- `src/player/proxy.rs` exposes Googlevideo media through a local HTTP proxy,
  translates libmpv byte-range requests, applies request headers and network
  settings, and retries failed requests.
- `src/player/mpv.rs` configures the desktop decoder path; the Windows-specific
  decoder choice is tied to the render backend.

This is not a DASH MPD pipeline. It is separate-track EDL playback with a local
proxy in front of the video and audio URLs. For Watchto Windows, that is the
closest exact framework to adopt for 1440p/2160p as the **main path**.

## Implementation Path

### Phase 1 — Capture reliable diagnostics

Before changing playback, make the failure distinguishable from a room-control
or decode failure:

1. Record selected format metadata: itag, resolution, fps, codec, MIME type,
   bitrate, audio itag/codec, and init/index byte ranges. Never log signed URL
   query strings, tokens, or credentials.
2. On Android, report `PlaybackException.errorCodeName`, cause chain, selected
   video/audio tracks, playback state transitions, and dropped-frame count.
   Wait for `STATE_READY` before reporting media as ready; `prepare()` returning
   is not sufficient.
3. On Windows, capture libmpv errors and `hwdec-current`; report proxy status,
   requested range, response status, and range-validation failure without
   exposing signed URLs.
4. Keep source acquisition, manifest parsing, HTTP/range delivery, decoder
   initialization, and room sync errors as separate categories.

### Phase 2 — Android: align the primary Media3/DASH path

1. Make Watchto's stream metadata mapping and indexed-stream eligibility match
   RustTube Android's `MediaStream` semantics. Reject malformed or incomplete
   init/index ranges before including a representation.
2. Bring the MPD structure in `YtStreams.kt` in line with RustTube's
   `DashManifest.kt`: adaptation-set alignment/SAP metadata, explicit stable
   representation IDs, accurate bitrate/fps, and audio language/role/channel
   metadata. Preserve the exact signed URLs and inclusive byte ranges.
3. Keep Media3 `DashMediaSource` as the normal 1440p/2160p room source. Use a
   configured data source with the required YouTube headers, and configure
   decoder fallback as RustTube Android does.
4. Tie quality selection to actual supported tracks and the room's requested
   cap. Do not mark the room player ready until Media3 reaches ready and has a
   selected video track; surface detailed asynchronous errors to diagnostics.
5. Keep room seek/play/pause synchronization in the Flutter room layer. Do not
   port RustTube's standalone queue/player ownership into Watchto.

### Phase 3 — Windows: use RustTube Desktop's primary EDL/proxy path

1. For 1440p/2160p, stop making a raw-URL MPD the primary Windows source.
   Select the requested video-only format and its audio format, then build the
   equivalent of RustTube's combined EDL source.
2. Route **both** EDL entries through a local Watchto media proxy, following
   RustTube's `local_url` behavior. The proxy must preserve the exact signed
   upstream URL internally, use the expected media request headers, translate
   libmpv ranges to bounded upstream range requests, validate upstream status
   and `Content-Range`, and retry transient failures without corrupting byte
   offsets.
3. Reuse or extend Watchto's native `backend-ffi`/Rust networking layer where
   appropriate, but keep the stream transport contract explicit. Do not assume
   the existing `watchto://` FFI reader protects MPD requests: the current MPD
   bypass is the issue being removed.
4. Keep libmpv as the Windows decoder/rendering engine and configure hardware
   decoding based on supported Windows backend/device capability. Log the
   active decoder; do not treat HTTP source failures as a signal to switch
   hardware decoding.
5. Keep the EDL/proxy path as the regular high-resolution Windows path, not a
   fallback after direct DASH fails. Preserve the separate Android Media3 path.

### Phase 4 — Tests and acceptance

Add/update focused tests for stream mapping, MPD range/metadata correctness,
EDL construction, proxy range translation, retries, cancellation, and redacted
diagnostics. Then validate with the same videos/formats across platforms:

- Android: 1440p and 2160p, each available codec family, initial play, seek,
  quality change, room join/rejoin, and sustained playback.
- Windows: the same cases, checking that both EDL tracks use the proxy and
  return correct ranges; check actual decoder and libmpv errors.
- Include a lower-resolution control case to ensure the high-resolution work
  does not regress existing playback.

Acceptance requires the requested resolution/codec to be selected, successful
video and audio range delivery, no hidden `prepare()`-only success, stable
playback and seeking, and no recurring source/decoder errors during a sustained
run. A 1440p/2160p label alone is not proof that those tracks played.

## Watchto File Map

| File | Planned responsibility |
| --- | --- |
| `android/app/src/main/kotlin/app/watchto/watchto/YtStreams.kt` | Resolve/map formats and build validated Android DASH representations. |
| `android/app/src/main/kotlin/app/watchto/watchto/Media3View.kt` | Media3 renderer/data source, track selection, ready state, and native error details. |
| `lib/widgets/android_media3_surface.dart` | Bridge room controls and expose true load/error state. |
| `lib/widgets/room_video_surface.dart` | Keep platform split and room lifecycle/synchronization. |
| `lib/services/playback_source.dart` | Stop routing Windows high-resolution playback through direct MPD URLs; construct/own primary EDL source and clean up resources. |
| `lib/services/native_core.dart` | Configure libmpv and register/use the native transport contract. |
| `backend-ffi/src/mpv_stream.rs` | Existing custom libmpv stream reader; inspect before deciding whether to extend or replace with local HTTP proxy behavior. |
| `backend-ffi/src/lib.rs` | Native FFI module/export wiring if transport APIs change. |
| `test/native_playback_test.dart` | Dart source/quality/EDL behavior tests. |
| `android/app/src/test/...` | Add native stream/MPD and Media3 integration tests where the current test setup supports them. |

## Known Limits / Next Evidence Needed

The structural Windows bypass is confirmed by the current code paths. The
actual intermittent failure still needs a Windows libmpv/proxy log and an
Android Media3 error/track log from a failing 1440p or 2160p attempt. Until
those exist, decoder incompatibility, request authorization/range behavior,
manifest parsing, and room lifecycle timing must remain separate hypotheses.

