# Soul Watch · Windows native player

Current Windows work: `test/realtime-sharing-windows`. The original comparison
branch and build 17 are historical baselines. No server deployment is needed.

The January 1 regression follow-up routes YouTube VOD HLS through the existing
local relay and progressive tracks through the range proxy, keeping request
headers consistent with extraction. The packaged checks now read local HTTP
video and HLS, rather than qualifying only a file URL. Screen receive uses
session-scoped native pull into a one-frame appsrc with bounded decoder queues;
the former Dart/HTTP screen feed was removed. Presentation uses three reusable
slots so GPU copies never hold Flutter's raster/platform lock. A player closed
while queued releases without waiting for the active decoder. Device latency,
Windows frame times, physical audio and sustained frame rate remain open.

## 2027-01-01 · Playback and UI qualification

- Manual HLS keeps the requested dimensions, frame rate and audio track. If the
  preferred profile lacks decoder support on Flutter's adapter, the native
  player can choose an equivalent supported profile. Compatibility retains the
  original selection. If neither profile is supported, no resolution is lost.
- Both Windows package checks now open the bundled library in isolation and
  require real 3840×2160 RGBA callbacks, clock advance, end of stream and
  cleanup from the offline VP9 fixture. These are functional checks, not FPS gates.
- For an opt-in network check, run `python tool/check_packaged_playback.py
  "<extracted Windows folder>" --youtube` from the source checkout. Append
  `--adapter-luid <signed DXGI LUID>` on Windows to exercise the D3D11 sink.
  Check the named decoder separately. Neither probe measures the Flutter
  texture bridge, display FPS, audio or party sync.
- ARM64 Termux, release library, `LXb3EKWsInQ` video only: VP9 profiles 2 and 0
  available, 3840×2160 at 59.94 source FPS. First RGBA sample 2,427 ms after
  native open, 42 callbacks and 211 drops by 4,171 ms, 14,564 ms buffered ahead.
  Sink delivery 8.1 callbacks/s, longest gap 304 ms. Seek to 60 s took 4,804 ms;
  eight further callbacks after readiness by 61,011 ms. **Not smooth 4K60.**
  The same release delivered 119 callbacks on the two-second blank fixture.
- Five reaction category changes: 3,686 → 979 widget builds in the Flutter
  harness. No rebuilds of the picker root, chat panel or Prism cinema. This
  measures rebuild scope, not frame times. Windows hardware testing remains open.

## Baseline and qualification

Solo on a sixth-generation Core i5: long startup, sometimes no audio or clock
until fullscreen, stuck 60 fps playback/seeks, block corruption on `zSRU1y1pn38`.
GPU model, driver and source codec are unknown. Party behavior is unconfirmed.
Build 17 selected a single maximum-rate HLS variant in Auto, flushed for every
rate correction, treated only NoPreroll as synchronous readiness and rewrote
one shared texture. These findings are not a hardware diagnosis.

Record cold/warm extraction, preroll, first frame acquisition, clock advance,
buffer depth, seek latency, presentation and drops. Never log signed URLs or
room identifiers. Compare Auto vs Compatibility on the reference video.
Run 20 windowed opens, 20 mixed seeks, ten minutes per supported 720/1080p,
1080/1440/2160p60 and live, including resize, solo → host, guest sync, voice,
sharing and reactions. Cover older and newer Intel, AMD, NVIDIA and hybrid GPUs.
Warm startup target <3 s on fast connections. Hardware sign-off is separate
from CI. Compare CPU, RAM, GPU, dropped frames and A/V drift against build 17.

## Implemented on the Windows experiment branch

- One Windows route for solo and parties: `RoomVideoSurface` → `DesktopSurface`
  → `GstPlayer` → `playback_bridge.cpp` → `watchto_comparison.dll`. The JVM
  NewPipe extractor supplies streams; GStreamer decodes them. This is not a
  RustTube port. WebView2 and the old Windows playback backend are retired.
- Warm the JVM and GStreamer after the first app frame. Deduplicate simultaneous
  resolution requests. Do not queue speculative hover requests on the single
  playback worker. Keep player state across fullscreen/layout changes.
- Auto targets 720p or below when available, preferring AVC. Never put a higher
  resolution at or below that startup bitrate in the generated HLS master.
  Raise the bitrate ceiling in steps based on available decoders, download
  bandwidth, buffer level and dropped frames. Stop before an unsupported rung
  rather than permitting it via a higher cap. This is conservative, not a GPU
  benchmark. Manual quality stays pinned to one resolution, preferring high FPS.
- Accept synchronous and asynchronous preroll. Adaptive VOD targets 2 s to
  start, 3 s to resume, 5 s low, 30 s reserve and 45 s ceiling at 1×; scale by
  speed, memory and bitrate. Live uses a shorter 8 s ceiling. These are goals,
  not guaranteed downloaded durations. Coalesce seeks and ignore stale revisions.
  HLS/DASH request a single accurate seek with a plain seek fallback on rejection.
  Large non-adaptive jumps try a keyframe first and refine if more than 450 ms off target.
- Match the Flutter graphics adapter by LUID. Lock the GStreamer D3D11 device
  during frame copy, check texture format/size/adapter and retain frame slots
  through Flutter release callbacks. Automatic can recover once using software
  decoding and CPU RGBA presentation after a decoder or renderer failure. A
  server denial, transport error or timeout does not trigger a decoder retry.
  Compatibility can be selected explicitly for visible corruption without an
  error. Stats show the decoder, adapter, frame acquisition and startup timing.
- Limit decorative Soul Night animation to 20 Hz in Windows rooms, isolate video
  repaints and avoid rebuilding the whole app for buffer percentage changes.
  This does not cap the video frame rate. Windows uses the Soul Watch title and
  the local redesign's icon. No Android platform files changed.

## Online framework

Room state sends the scheduled play flag, base rate, corrected rate and seek
revision to the same controller as solo. Small corrections try non-flushing
instant-rate changes; larger drift uses the room's seek policy. Do not infer
that every demuxer accepts instant changes. The media library remains separate
from playback. Windows voice can select input and output independently in the
voice panel. Switching reopens only that endpoint, clears its queue, and keeps
the connection and mute controls. System default is available for both.

## Local verification · 2026-12-28

- `flutter test --no-pub --reporter expanded --concurrency=2`: 121 passed,
  one opt-in visual golden skipped. Includes live loopback Rust host/guest,
  code/link/friend invites, synchronized start, speed, pause, seek, video change,
  chat, 83 reaction symbols, remote speaking/muted state, sharing pause/return,
  moderation, and mock endpoint switching. Renderer attach regression failed
  before the fix and passed after. `dart analyze lib test`: no errors or
  warnings; 98 informational findings.
- `sh tool/check_windows_comparison.sh`: six standard Rust tests including
  short 3840×2160 VP9 60 fps + AAC, plus the explicitly run generated fixture.
  The latter covers 14 s 59.94 fps muxed/split, HLS and DASH, repeated seeks,
  1.25× and EOS. Local segment server injected 60 ms delays and a 503 followed
  by a successful retry. Non-Windows sink; not D3D11 validation. The controller
  also type-checked with Windows conditional paths, without Windows linking.
- JVM `test installDist`: six passed. Media `cargo test`: four passed, including
  QUIC and WebTransport screen with three Opus publishers. Managed delivery
  skipped because it requires short-lived grants. Windows workflow lint passed.
- 86 runtime files selected from build 17's GStreamer binaries. Estimated
  staging set including controller and GIO: 58.34 MiB. Verify the built ZIP,
  portable plugins, both native DLLs and build SHA before distribution.

## Windows build 18 · verified 2026-12-28

Windows-only [run 52324431801](https://github.com/igrisX2355/Watch-to_app/actions/runs/52324431801)
succeeded in 14m52s at `7d59ad4e8ca2a1322ff4d4d175369ee2fddfba68`.
The JVM checks, five Windows controller tests, 63 Windows Flutter tests,
media library, native release and portable runtime checks passed. The generated
media test ran locally, not on the Windows runner. Separately the opt-in room
render test generated 33 temporary frames and matched all on a second run.
This checks reproducibility and layout, not Windows GPU rendering or frame time.

- [Soul-Watch-Windows-x64-Native-18](https://github.com/igrisX2355/Watch-to_app/actions/runs/52324431801/artifacts/18064170760)
  (artifact `18064170760`, 88,043,603 bytes, 14-day retention).
- Downloaded SHA-256 matched GitHub:
  `5632afcdb084acb99c435c9dd7ab7c004d2c63a8303826c3912cd3ccf8e4cdf7`.
- ZIP CRC passed; checked build SHA, x64 app and both native libraries, all 86
  manifest entries, GIO, Java, extractor, product name and seven embedded icon
  sizes. No WebView2, yt-dlp, libmpv, retired playback DLL or debug files found.
- Build 17 → 18: ZIP 160.98 → 83.96 MiB (−47.8%); unpacked files 377.66 →
  165.55 MiB (−56.2%). Extract the entire ZIP into a new directory, not over
  build 17. Launch `watchto.exe` and check `BUILD.txt` for the exact SHA.

## Hardware and network checks still required

Start with `zSRU1y1pn38` windowed on the sixth-generation i5, then resize and
toggle fullscreen. Compare Automatic and Compatibility at the same quality.
Record GPU, driver, decoder, clock progress before fullscreen, visible blocks,
first texture, seek time, and drops. Repeat the matrix above with two real
clients. Switch Bluetooth/headset and default endpoints while muted and live;
verify both directions, unplug/reconnect, and screen-share start/pause/return.
Physical audio, echo, production relay grants, sustained 4K60 and the actual
YouTube response cannot be qualified by the loopback tests.

## Standalone release candidate · 2026-12-28

- Shared fixes: Soul Night fullscreen barrage, pending-message removal and
  deduplication, full online invite codes/links versus local codes, cached feed
  refresh and coalesced searches. Live Android and Windows invite tests use a
  local framework binary, not a deployed server. Android keeps its existing
  codec order. Only Windows manual progressive selection opts into FPS priority.
- Windows checks the matching adapter's decoder caps, handles RGBA offsets and
  row padding, and requests D3D11 BGRA support. Test the i5-6300U/HD 520 at
  the actual display refresh rate. Intel's 60 Hz DP/eDP output specification
  does not establish 4K60 decode; native HDMI is limited to 24 Hz at 4096×2304.
  Record the chosen decoder, codec/profile, CPU load, drops and power on both
  AC and battery before claiming smooth playback. Linux media-driver tables
  cannot establish what the Windows driver exposes.
- Local gates: 123 Flutter tests passed including live invites; three optional
  tests skipped (visual capture and legacy libmpv/HLS fixtures). Dart analysis:
  99 info messages, no warnings/errors. Eight extractor tests and eight Rust
  controller tests passed, plus the generated 59.94 fps playback/seek fixture.
  All ten Android unit tests passed (buffering, voice routes, stream selection).
- Repacking **build 18**, not the new release, produced a 69,051,904-byte x64
  cross-compiled test EXE. Windows CI checks the final `Soul Watch.exe` against
  a strict 80,000,000-byte limit. The embedded 7z payload uses the public-domain
  ip7z/7zip 26.06 LZMA SDK. A locked, versioned directory under
  `%LOCALAPPDATA%\Soul Watch\Portable` stores the expanded app. The launcher
  validates archive paths and file CRCs and stages repairs before replacing a
  damaged cache. CRCs detect corruption, not publisher authenticity.
- CI uploads the folder fallback separately, then tests cold, warm and repaired
  standalone launches without system GStreamer on PATH. These checks do not
  qualify hardware decoding. If the standalone fails, extract the entire Native
  artifact to a fresh folder and run `watchto.exe`. With all instances closed,
  old Portable cache directories can be deleted. Pre-change source: `103f1f3`.
