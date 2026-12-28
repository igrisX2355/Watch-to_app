# Windows playback comparison

Branch `test/windows-player-comparison` starts at `2661ff5`. No Android or
social server deployment. Run #16 stopped at `VERIFICATION_REQUIRED` before
decoding; changing a decoder cannot establish upstream availability.

## Implementation log

- Restored the JVM worker from `a731d57`. Gradle compiles the current Android
  `YtStreams.kt` and `WatchtoDownloader.kt` in place with NewPipe v0.27.1.
- The comparison must not retry explicit denials through a different engine.
  Test availability independently from deterministic build qualification.
- Windows uses the shared JVM worker for discovery and pagination. Native
  acquisition selects an HLS rendition with its paired audio or uses the
  shared progressive tracks when no suitable manifest is offered. A manual
  resolution that cannot be provided fails explicitly. Frame rate is selected
  within a resolution, not offered as a separate user setting.
- `DesktopSurface` owns the current engine, drops stale replies, carries the
  room position across switches and synchronizes play, pause, seek, volume,
  rate and completion. Failures and blocked autoplay report away, not a
  buffering participant. No server protocol changes.
- The Windows build no longer downloads libmpv or yt-dlp. The rollback code
  under `windows/playback` is not built or shipped. Do not merge this branch's
  manual-only workflow into main as the production release workflow.

## How to compare

Extract the entire Windows x64 experimental artifact. Check `BUILD.txt` for
the Git SHA. Open **Player settings → Windows player experiment** or the
Playback section of the profile. The selection persists on this device.

**A · Native** (default): Kotlin JVM + NewPipe, Rust GStreamer controller,
playbin3 for muxed media/HLS/DASH, paired uridecodebin3 branches on one clock
for split media, D3D11 conversion and shared Flutter texture. Hardware decoding
depends on the installed driver and codec. The local random-path listener
serves only the selected HLS master; it does not proxy arbitrary URLs.
Targets at 1×: 2 s startup, 3 s recovery, 5 s low-buffer warning threshold,
30 s reserve, 45 s forward ceiling, 8 s live ceiling. Speed, bitrate,
available memory, fragment size and upstream throughput limit these targets.

**B · YouTube**: Microsoft Edge WebView2 Runtime required. Uses the official
IFrame API, local HTTPS virtual host `app.watchto.watchto`, browser-supplied
referrer and player controls. YouTube owns adaptive quality, buffering,
captions, sign-in and embed restrictions. Error 153 means the client identity
was not accepted. An ID or YouTube link can open without native acquisition.
Use the Watchto fullscreen button below the video. Direct media URLs always
use A; there is no automatic engine switch on failure.

## Pinned sources and package checks

- `windows/extractor/build.gradle.kts`: Kotlin 2.4.20, NewPipeExtractor
  v0.27.1, Gson 2.11.0, Gradle 9.5.0, stripped Java 21 runtime.
- `windows/comparison/Cargo.lock`: gstreamer 0.25.4, gstreamer-app 0.25.2
  with upstream crate checksums. Windows MSVC x64 runtime and SDK 1.26.11
  from `gstreamer.freedesktop.org/pkg/windows/1.26.11/msvc`, SHA-256 values
  enforced in `.github/workflows/windows.yml`. `pubspec.lock` pins
  webview_flutter_windows 1.4.0 and its archive digest.
- `tool/package_comparison.ps1` stages the runtime DLLs, plugins, Java legal
  directory and available dependency notices. It checks native exports, JVM
  startup and portable plugin discovery, and rejects development symbols
  and legacy executables. This is a test package, not a distribution review.

## Termux evidence · 2026-12-28

- `gradle -p windows/extractor test installDist`: 4 passed. JVM `check`
  succeeded. `jNQXAC9IVRw` returned 240p at 15 fps in this network; this was
  acquisition only, not a successful YouTube playback test on Windows.
- `sh tool/check_windows_comparison.sh`: 4 standard Rust tests and 1 explicit
  fixture test passed with GStreamer 1.28.10. The local two-second 3840×2160
  VP9 fixture reached EOS with separate AAC; 121 sink callbacks including
  preroll in a 2.24 s isolated run. Generated 320×180 59.94 fps muxed WebM,
  separate A/V, loopback HLS and DASH each exercised pause, seek, 1.25× and
  completion. No Windows graphics device was involved. The initial HLS test
  found a stale plugin registry after adding libsoup; the preflight now keys
  the registry to the staged libsoup link. Requires FFmpeg, Python, Cargo,
  GStreamer development files and base/good/bad/libav plugins. On Termux stage
  the matching packages plus libsoup3 with `dpkg-deb -x` in `build/gst-deps`.
- `flutter test --no-pub --reporter expanded --concurrency=2` with the local
  framework and rollback fixtures: 130 passed, 2 skipped. `dart analyze lib test`:
  no errors or warnings, 94 informational findings. `node tool/check_iframe.cjs`
  exercised the JS contract with a fake player, not a real WebView2 instance.
  `actionlint` v1.7.7 and `git diff --check` passed.

## Windows CI evidence · 2026-12-28

[Run #17](https://github.com/igrisX2355/Watch-to_app/actions/runs/52305649789)
passed in 16m24s on `windows-2025` for `a90ec1066e79fd7b8d1fe875733636831780d90a`.
The JavaScript contract, JVM build and tests, GStreamer install, Rust release
build, 58 Flutter tests, media client build and Windows release build passed.
Rust reported 3 passed and 1 ignored: the generated-media fixture ran on
Termux, not on the Windows runner. The portable package check loaded exports,
started the JVM worker and found the required plugins with the installed
GStreamer bin directory removed from PATH.

- [Watchto-Windows-x64-EXPERIMENT-AB-17](https://github.com/igrisX2355/Watch-to_app/actions/runs/52305649789/artifacts/18054343250):
  168,802,712 bytes compressed, 377.7 MiB unpacked. Scheduled expiry: 2027-01-11.
- SHA-256: `47db1b31fd994e98766ff5934dcd65b9265bd28181e4c0193a54c68757b16dc8`.
  The downloaded ZIP matched this digest, passed `unzip -tq` and contained
  both engines and a `BUILD.txt` matching the workflow commit.
- CI did not play a YouTube video. The earlier verification failure remains
  unconfirmed on both engines; neither is selected for production.

## Windows hardware gate

Compare the same videos and network in A and B. Record startup to first
frame, time to reserve, stall count and duration, dropped frames, A/V drift,
room skew after seek, CPU/GPU, peak RAM and package size. Run at least ten
minutes each of real 1440p60 and 2160p60 on supported hardware. Confirm
live streams, sign-in/embedding restrictions, app and fullscreen transitions,
guest controls, host changes, queue advance, reactions, mic and screen sharing.
Neither a successful compile nor a short synthetic decode qualifies a winner.
