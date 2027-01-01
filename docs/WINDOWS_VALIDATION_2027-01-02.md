# Windows diagnostic candidate validation — January 2, 2027

Application commit: c8150dac10df76a70bc36aca16ca68fa48bf2b08.
Branch: test/realtime-sharing-windows. Local time zone: Asia/Kolkata.
Framework tested: 13cd47f, from the existing framework test worktree.

## Scope and verdict

Local automated validation and Windows/Android CI passed.
This is a diagnostic candidate. Physical microphone operation, the reported
YouTube failure, Windows rendering performance and screen-sharing latency are
not qualified by the automated results below. No server deployment was made.

Agent Conductor's debugging/recovery procedure was applied directly. Its full
multi-agent workflow was unavailable; no independent agent review is claimed.

## Local evidence

| Check | Result | Evidence under build/ |
| --- | --- | --- |
| Full Flutter regression suite, with a live local Rust server enabled | 393 passed, 8 skipped; 5m01s | rigorous-flutter-final.log |
| New diagnostics bounds, ZIP integrity, privacy filtering, active-session isolation and delayed-open teardown | 9 passed | rigorous-lifecycle-tests.log |
| Static analysis, informational notices nonfatal | No errors/warnings; 180 informational notices | rigorous-analysis-final.log |
| Rust native renderer | 15 passed; fixture test initially ignored | rigorous-native-tests.log |
| Explicit muxed/split fixture playback | 1 passed | rigorous-real-playback-tests.log |
| Explicit HTTP muxed/split, HLS and DASH playback, pause and rapid seeks | 1 passed across four delivery forms | rigorous-http-adaptive-final.log |
| Windows HLS relay with FFmpeg fixture decoding | 5 passed; all 120 numbered 3840x2160/60 frames decoded | rigorous-hls-fixture-tests.log |
| Rust media, resampling, concurrent voice/screen transport and renewal | 11 passed, 1 ignored | rigorous-media-tests.log |
| Live Rust rooms through Android/Windows Flutter client modes | 4 passed, also included in full suite | rigorous-live-framework-tests.log |
| Framework unit/API tests | 43 passed; two opt-in smoke tests initially ignored | rigorous-framework-tests.log |
| Explicit HTTP/WebSocket and restart/persistence smoke tests | 2 passed | rigorous-framework-smoke.log |

The 8 Flutter skips are opt-in visual capture cases, a legacy libmpv bundle
case, and the external HLS fixture case. The HLS fixture was then enabled and
passed separately. No test was disabled to obtain these results.

Diagnostics stress tests insert 50,000 frame samples and events, verifying
40,000/4,000 retention limits, exact eviction counts and percentile arithmetic.
These are synthetic telemetry samples, not measured application frame times.
ZIP integrity is independently checked with Python zipfile, including CRCs.

An additional HTTP playback experiment initially failed seeking because the
generic Python static server did not implement byte ranges. Repeating the
same test with a range-aware fixture server passed; production playback code
was not changed to accommodate the inadequate fixture.

The first full run exposed the delayed-open diagnostic test while its source
was being edited. The stable focused suite and complete rerun subsequently
passed. Static analysis also found a missing conditional-stub argument; the
stub interface was corrected before final validation.

Review fixed pending diagnostic video opens surviving Stop/Close and ensured
late microphone-probe completion stops after panel disposal. Normal room
voice and playback are guarded from local diagnostic takeover.

## Platform builds

Windows run: 53186153984, SUCCESS, completed January 2, 2027 at 00:58:56 IST
(January 1 at 19:28:56 UTC). Android compatibility run: 53186228744, SUCCESS,
completed January 2 at 00:52:06 IST (January 1 at 19:22:06 UTC).
Both runs target the application commit above.

Windows CI passed JVM extractor tests; 14 native renderer tests; the focused
Flutter regression suite; and 12 media tests, including the Windows-only
endpoint failure/backoff/disable regression. The fixture/managed tests marked
ignored in the native suites retain their explicit local/platform limitations.

Release and Profile packages passed bundled-plugin availability and synthetic
HTTP VP9/HLS playback checks with system GStreamer removed from PATH.
The standalone passed cold, warm and corrupted-cache repair launch checks.
These native callback/decoding checks do not qualify physical audio or GPU
presentation. The standalone EXE is 69,622,784 bytes.

Uploaded artifacts, all build 28:

- Soul-Watch-Windows-x64-Native-28, artifact 18419824605.
- Soul-Watch-Windows-x64-Profile-28, artifact 18421470277.
- Soul-Watch-Windows-x64-Standalone-28, artifact 18420926344.
- Watchto-Android-arm64-28, artifact 18421081456.

Full logs are saved in build/rigorous-windows-ci-full.log and
build/rigorous-android-ci-full.log. Artifacts have 14-day retention.

## Outstanding device qualification

The hosted managed-relay test could not start: WATCHTO_API_URL is absent from
the local shell. Its ignored test is not counted as passed. Local QUIC and
WebTransport transport tests are not a substitute for cross-network testing.

Local GStreamer emitted warnings for unrelated unavailable Termux plugins.
Required fixture paths passed. Windows emitted gstmediafoundation.dll load
warnings on its hosted runner; required bundled-plugin and software fixture
checks passed. Media Foundation availability/hardware decoding remains
unqualified and is a device-test limitation, not a proven resolved warning.

The i5-6300U laptop is required to establish built-in/TWS capture, two-way
audio, actual YouTube playback, minimize/restore and Bluetooth recovery.
Follow WINDOWS_DIAGNOSTICS.md and return the exported ZIPs from Release and
Profile. GPU utilization requires the separate optional Windows trace.
No physical audio recordings are exported.

No measured UI/raster p50/p95/p99, CPU/GPU improvement, 120 Hz smoothness or
300 ms capture-to-display latency is claimed. These require corresponding
device recordings and identical before/after scenarios.
