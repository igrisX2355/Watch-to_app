# Soul Watch · Windows native player

Work on `test/windows-player-comparison` only. Rollback: `a90ec10`, build 17
(161 MiB ZIP, 377.7 MiB installed). Do not deploy Android or the server.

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
  Large jumps try a keyframe first and refine if more than 450 ms off target.
- Match the Flutter graphics adapter by LUID. Lock the GStreamer D3D11 device
  during frame copy, check texture format/size/adapter and retain frame slots
  through Flutter release callbacks. Automatic can recover once using software
  decoding and CPU RGBA presentation. A server denial does not trigger fallback.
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
