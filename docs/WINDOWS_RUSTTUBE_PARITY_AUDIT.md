# Windows YouTube playback and feature parity

Baseline: Watchto `a731d57` (Windows run 12), RustTube MIT `d9841c4f97218d54dbd1440ff38376faf59a54f1`, framework `1b44d71`. Locations below refer to those revisions. Android is outside the change set.

## Direct RustTube source integration — December 28, 2026

RustTube v1.4.2 (`18163c93e80187c0eb9259b07671d8e47724db2b`) is an application with private `api` and `player` modules in `src/main.rs`, not a backend DLL exposing Watchto's FFI. Its controller imports GPUI, the store and its own UI. Watchto now compiles the original signed-out inventory parser and associated functions from `windows/playback/rusttube/inventory.rs` into the playback library. This is **not** the full RustTube Auto or signed-in backend.

- Source: `src/api/types.rs:207`, `src/api/json.rs:28` and `src/api/streams.rs:859`, `:1151`, `:1245`, `:1255`, `:1265`, `:1329`, `:1450`, `:1461`, `:1486`. Compared nine function bodies by SHA-256 against the pin, all identical. `ytdlp_inventory` hash: `357dc2bc1ebf89b7f3b1a32c1128b2592238c44cf425bcfc2eabd8c13af3aaf8`. See `windows/playback/RustTube-NOTICE.txt` for provenance.
- `extractor::lookup` supplies bounded process output. `streams::parse_listing` checks the requested ID and availability, then passes that same output to the original parser. No second helper request. Watchto keeps supplemental metadata for fractional FPS and HDR, validates origins, expiry and DRM, and handles master-only HLS listings that lack a variant URL. Original-language metadata now breaks equal audio preferences. The relay, controller, Flutter player and room protocol remain unchanged.
- Termux: 38 native tests and 128 Flutter tests passed, one optional visual capture skipped. Public `jNQXAC9IVRw` returned 24 entries / 12 video candidates. Direct playback: 5552 ms acquisition, 1178 ms A/V probe. HLS: 5352 ms acquisition, 2555 ms A/V probe. Both 240p15, not a Windows GPU or sustained 60 fps test.
- **Verification remains unresolved.** `empty_verification_response_is_rejected_by_both_paths` ran the original parser and Watchto on the same synthetic zero-format verification response. Both rejected it. Replay through the rebuilt library and Flutter reproduced run 16 at `windows_playback.dart:79`. An authorized playback session is distinct from the signed-out inventory parser. Browser playback does not authorize Watchto or synchronize a room. No new GitHub Action, upload or Android change.

## Windows run 16 and local preflight — December 28, 2026

Run `52282042668` at `ced11ae` built and packaged successfully. All 32 native tests passed including the separately run libmpv controller test; 66 Flutter checks passed and two skipped. The public check failed. The helper exited successfully but reported `public=false listed=0 video_candidates=0`, then `VERIFICATION_REQUIRED` at `PlaybackJobs.request` (`lib/services/windows_playback.dart:79`). There was no video for selection, relay, buffering or decoding. This result does not mean the clip itself is private. The diagnostic archive `Watchto-Windows-UNQUALIFIED-16` (ID `18044871962`) was downloaded and checked against the source SHA in `BUILD.txt` and the pinned libmpv hash. It is not a release.

### Termux first, no GitHub or release build required

Run from the integration app root with cached Cargo dependencies. Use the version-pinned Python helper at `build/yt-dlp` or set `WATCHTO_TEST_YTDLP`. For decoding, use the locally unpacked Termux libmpv or set `WATCHTO_TEST_MPV` to its absolute path. `play` also needs the existing Flutter dependencies and compatibility library. Choose one network check as needed; stop on a refusal.

- `sh tool/check_windows_playback.sh offline` — format check and 34 native tests including the empty-inventory regression and 2160p60 controller fixture. All passed, 1.07 s test execution excluding compilation.
- `sh tool/check_windows_playback.sh resolve jNQXAC9IVRw` — real acquisition and selection without compiling Flutter. About 5 s total on a warm cache; 24 formats, 12 video candidates, 240p15. This does not test decoding.
- `sh tool/check_windows_playback.sh play jNQXAC9IVRw` — actual Rust library, Flutter bridge, loopback relay and libmpv with null outputs. Passed with 4521 ms acquisition and 1232 ms A/V probe. Not a Windows GPU or high-rate network test.

An isolated synthetic helper returning an empty list and a verification warning reproduced the same failure through both the Rust preflight (0.09 s test execution) and the Flutter bridge at line 79. This replay approximates the redacted failure, not a captured response. A synthetic 2160p59.94 selection passed the strict 2160p60 check and correctly failed a mismatched 1440p60 request.

The updated workflow stages the pinned helper once. For public probes it runs the Rust acquisition test before Flutter setup, voice, release compilation and packaging. If blocked here, no package is produced. If successful, the final packaged A/V test is still required. The workflow passed local `actionlint`; it has not run on Windows since this change. Local results cannot predict which network will require viewer verification. Do not re-dispatch an unchanged refused probe. For an affected PC, collect the build SHA, video ID and exact player message, not cookies or signed URLs.

## RustTube v1.4.2 comparison after run 15 — December 28, 2026

Compared `18163c93e80187c0eb9259b07671d8e47724db2b` with the original pin. `src/api/streams.rs:1329` (`ytdlp_inventory`) is unchanged from `d9841c4:1296`. This is the signed-out helper path, not RustTube's full Auto dispatcher or account handling. The upstream default is still Auto (`src/store.rs:290`).

Ran the isolated upstream parser and Watchto against the same five inputs. Both accepted public direct tracks and rejected verification-only metadata and removed videos. Two mismatches reproduced as failing Watchto tests before the fixes:

- A subtitle-only 429 warning rejected a successful public video inventory. Ignore that specific warning only when public or unlisted video candidates exist. Verification, login and media rate limits remain terminal.
- A muxed HLS playlist without `manifest_url` was lost. Accept a fresh, allowed HTTPS media playlist with audio and video when no master is given. Preserve FPS and quality; reject DRM, missing audio, expired URLs and invalid explicit masters.

All five outcomes now agree on acceptance or rejection. Both parsers accepted the same real public inventory. The opt-in probe now logs helper status, public flag and format counts without signed URLs or response bodies. Run 15 did not log counts; neither mismatch proves the cause of its `VERIFICATION_REQUIRED` result.

Termux: 32 native tests including libmpv, 38 framework tests and 128 Flutter tests passed; one optional visual capture skipped. Analyzer: 94 infos, no warnings or errors. Public `jNQXAC9IVRw` returned 24 entries and 12 video candidates. Direct Auto acquisition / A/V probe: 4578 / 1436 ms; forced HLS: 5357 / 1873 ms. Both were 240p15, not Windows GPU, live, standalone-playlist network or 60 fps qualification.

## Windows run 15 — December 28, 2026

`52275221620`, executable source `8f98e4a`: **failed public playback qualification**. Windows compiled and bundled successfully. Native: 29 passed plus the separately executed controller/EDL test. Flutter package checks: 66 passed, two skipped. The separate public probe for `jNQXAC9IVRw` then failed at `lib/services/windows_playback.dart:79` with `VERIFICATION_REQUIRED` before relay preparation. The same clip played in Termux. This does not identify the reason for any particular PC's failure.

The diagnostic artifact `Watchto-Windows-UNQUALIFIED-15` (ID `18041083716`, 103572245 bytes, expires January 4, 2027) is not a release. Extract the whole archive, confirm `BUILD.txt` starts with `8f98e4a`, test the same ID in Auto on the affected Windows network, and record the exact player message and whether the explicit browser action opens the video. Do not submit cookies, signed links or response bodies. No main, Android or server deployment.

Additional Termux controller check: looped synthetic VP9 video and silent AAC into separate 70 s local tracks, opened EDL through the Rust ABI and sampled the first 15 s at 1×. 1440p60 and 2160p60 each reached at least 45.32 s forward reserve in every sample after 2 s; no buffering samples or reported drops. Null outputs, software decode and trivial content do not measure network throughput or Windows rendering performance.

## Follow-up: December 28, 2026 — runs 13 and 14

**Not full RustTube parity.** Run 13 (`52260939392`, `15696d1`) reported `UNAVAILABLE`. Run 14 (`52266968388`, `8225cab`) preserved a warning from the helper and reported `VERIFICATION_REQUIRED` for `jNQXAC9IVRw` at `PlaybackJobs.request`. Both built Windows and passed local controller and adapter playback. Run 14 had 64 Flutter passes, one failure and one skip. Neither uploaded a release. The failing request returned no playable source to the relay; no decoder, GPU or buffering change can satisfy a viewer verification request. The affected PC has not been observed directly.

### Verified reference differences

- RustTube `src/store.rs:238` defaults to `auto`, not the standalone helper. `src/api/streams.rs:19`, `:103`, `:119`, `:1247` coordinate cache, multiple acquisition strategies, live manifests and account-aware handling. Watchto uses only the signed-out helper strategy (`:1296`) for acquisition. It does not share account sessions, emulate additional clients or work around denials. Browser playback is a separate experience, not an authorization mechanism for the native resolver.
- RustTube `src/api/streams.rs:1417`, `:1453`, `:1459`, `:1516` classify quality, prefer SDR, pair audio and choose delivery. Watchto now parses codec lists and AV1 bit depth before deciding whether direct tracks cover HLS. Missing unused codec fields no longer discard an otherwise valid video/audio pair. It still requires sound for split video, keeps manual resolution checks in Dart and rejects protected or expired sources. RustTube's language and codec settings are not a Watchto feature.
- RustTube `src/player/view.rs:31` distinguishes verification from a transport error. Watchto now recognizes structured verification/login and age warnings, preserves that outcome over a previous delivery timeout and offers an explicit Windows browser action for the current 11-character ID. No automatic browser launch, quality downgrade or retry on that tap. The room stays failed locally, not ready; the browser does not follow the room clock.
- Framework `src/playback.rs:18`, `:162`, `:207` handle video identity, generation, timestamps and member health, not URLs or player acquisition. A failed participant reports `away`. No framework protocol change. All 38 framework library tests passed, including 12 timeline tests.

### Termux preflight and release boundary

- Final local run: `build/parity-final-flutter.log` 128 passed, one optional visual capture skipped. Local framework, HLS, native compatibility and controller tests enabled. Public Auto acquisition / playback: 4924 / 1106 ms. `build/parity-final-analysis.log` 94 informational diagnostics, no warnings or errors. Rust formatting, workflow YAML parsing and `git diff --check` passed.
- Reproduced three regressions before fixing: incomplete metadata hid verification, missing codec fields dropped a usable pair, and an HDR direct track suppressed SDR HLS discovery. All now pass. Native suite with `--include-ignored`: 30/30. The controller test also passed twice more. It decodes the two-second 3840×2160 VP9 60 fps / 48 kHz AAC fixtures and now also exercises synthetic helper JSON → inventory → selection → test-only loopback origin → production range handler → EDL → libmpv. The test substitutes only the origin after selection; production URL checks are unchanged. This is not a sustained throughput test.
- Termux mpv 0.42.0 was unpacked locally under `build/`, not bundled. The standalone `auto-safe` probe aborted with `gralloc-mapper is missing`; software decoding of the same clip passed. Non-Windows tests use `hwdec=no`, null outputs and a mocked texture channel. Windows still uses its pinned libmpv and normal decoder configuration. A test that sent play before the replacement file loaded stayed paused; it now waits for both tracks before resuming, like the app.
- The public probe passed in Auto, forced direct and forced HLS through both FFmpeg and the Dart Windows adapter with Termux libmpv. Forced direct acquisition / playback probe: 4770 / 1218 ms; HLS: 5294 / 1908 ms. This video is **240p15**, not evidence of 4K60 public playback. Host libmpv tests require `WATCHTO_TEST_MPV`, its dependencies and `libwatchto_core.so` on the loader path, the debug `WATCHTO_TEST_PLANNER` and `WATCHTO_TEST_YTDLP`.
- CI keeps public playback as a separate failing qualification step when requested. If only that step fails, the Windows diagnostic package is labeled `UNQUALIFIED`, never uploaded as a passing release. Still required: public playback on the target Windows network, browser launch, actual GPU and audio output, live and sustained 1440p60/2160p60 performance. The earlier checkpoints below are historical.

## Reported failure

`lib/widgets/room_video_surface.dart:347` calls the resolver before opening media. `lib/services/native_core.dart:117` defaults to `resolve`, **not** `resolveHls`. `_refreshDelivery` (surface line 293) requests an alternate only after a source exists. `lib/services/stream_resolver.dart:74` conflates NO_FORMAT, UNAVAILABLE and several older errors. The retry overlay cannot identify which occurred. No live response from the affected PC is available. The bundled 2160p60 fixture test starts downstream of acquisition and cannot rule this failure out.

## Reference versus shipped path

| Stage | RustTube | Watchto Windows run 12 |
| --- | --- | --- |
| Acquisition | `src/api/streams.rs:19`, `:103`, `:119` join concurrent lookups and choose among multiple acquisition strategies. | `windows/playback/src/streams.rs:281` calls the single catalog WEB player path (`catalog.rs:12`) on every lookup. |
| Selection | `src/api/streams.rs:432`, `:1459`, `:1516` retain an inventory, select HLS, paired video/audio or muxed, and reuse the choice for opening. | `streams.rs:103`, `:171`, `:232` require direct URLs, paired audio for split tracks, absolute HLS URLs and a resolution. Auto may accept a low muxed track before considering a higher HLS variant. A forced method can discard usable alternatives. |
| Delivery | `src/player/proxy.rs:234`, `:362`, `:511` handle ranges, master selection and relative links. | Native relay and opening cache exist; they cannot repair empty acquisition. Java/NewPipe remains a missing-DLL fallback in `lib/services/windows_playback.dart:128`. |
| Recovery | `src/player/controller.rs:2237` checks expiration and stalled playback. | Flutter alternates delivery types after some failures. A cached preview can outlive its source. |
| Rendering | `src/player/mpv/d3d11.rs:240` uses synchronized slots. | Rust libmpv plus Flutter DXGI bridge; different texture synchronization. No evidence that rendering caused this particular error. |
| Appearance and invites | Watchto-specific behavior. | `lib/soul_night/appearance.dart:27` and `lib/app.dart:35` default to Classic. Shared API and server already expose invitations; prior Windows tests did not cover the complete user flow. |

## Boundaries and evidence

Only authorized playback data is eligible. Do not bypass service denials or protected URL controls. Do not log media URLs, credentials, room identifiers or response bodies. Keep direct media, party synchronization, voice and sharing independent. Verify signed-out public playback separately from local fixtures, including audible output, seek, quality changes, sustained high frame rates and mixed-platform rooms. Record unverified items explicitly.

## Implementation checkpoint — December 28, 2026

**Host playback demonstrated; Windows not release-qualified.** This is the isolated integration worktree based on `a731d57`, not the installed Windows release. Before the extractor change the WEB player returned `UNPLAYABLE` without streaming data. An independent watch-page check on the same public video returned OK but no usable direct URLs or HLS. That failure preceded decoding. It does not establish what the affected Windows PC received.

### Windows acquisition and delivery

- Removed the Windows Java/NewPipe extractor, compatibility dispatch, Gradle/JLink bundle and Java runtime check. Search, continuation and YouTube playback resolution now require the Rust DLL. Missing runtime and stale Java cursors fail explicitly. The native player, libmpv pin, Flutter texture bridge, direct-media support, media DLL and Vulkan fallback remain.
- `windows/playback/src/streams.rs`: one shared lookup per video, 12 recently used entries, 90 s maximum reuse for VOD and 5 s for live or incomplete network results. Subtract a 30 s expiry margin when possible, reject expired candidates, share errors among waiters without keeping them for subsequent requests. Retry waits for native invalidation. Desktop card hover starts one speculative lookup after 350 ms; Dart does not independently retain a Windows preview URL.
- Merge direct, paired adaptive and validated HLS candidates. Resolve relative rendition and audio links against the validated master, recheck the resulting origin and keep the full quality list. Manual exact height wins over the requested recovery transport. Auto compares renditions; recovery prefers the alternate transport. An optional slow manifest gets 1.2 s when direct media is already usable. Live requires HLS. Explicit denials remain terminal.
- Replaced the playback WEB request with RustTube's signed-out inventory approach (`src/api/streams.rs:1261`), not its entire provider chain. `windows/playback/src/extractor.rs` launches a bundled **yt-dlp helper**, not a pure Rust extractor. Rust owns cancellation, validation, selection, relay and libmpv control. Search still uses the catalog client. No account fallback or alternative identity on denial. The renderer remains Watchto's Flutter DXGI bridge.
- Windows packaging pins `yt-dlp_win.zip` version `2026.12.12` by SHA-256 and checks the executable, version and license bundle. Keep `yt-dlp/` including `_internal/` beside `watchto_playback.dll`. Both the helper and libmpv are located relative to that DLL, not the shell working directory. The archive hash and layout were checked locally; running the Windows binaries remains outstanding.
- Extraction limits: two concurrent child processes, 5 s socket timeout, no extractor retries, 18 s Rust acquisition deadline inside 19 s Dart and 20 s resolver deadlines. Request the inventory even when the helper cannot choose a default download. A cold lookup once timed out at 18 s before these last changes; it did not reproduce consistently. No claim that the intermittent timeout is eliminated.
- Auto prefers direct delivery at equal height, dynamic-range preference and FPS. Defer the extra HLS master request only when direct SDR tracks cover every advertised HLS video height and frame rate. Retain the master for HLS recovery. Do not defer an unknown or higher rate. Before serving a VOD master, validate the video and selected audio playlists concurrently, sharing the warmed results with the player. Empty lists and missing audio fail rather than returning a usable-looking master. Live playlists remain uncached.

### 59.94/60 fps VOD

The prior Windows ceiling was 192 MiB regardless of selected bitrate. At 64 Mbit/s that is about 25 seconds before overhead, below the 30 s reserve even at 1×. The 8 MiB opening cache could also reject a single two-second segment at that bitrate. These are reproducible limits, not a measurement of the affected stream.

- Carry FPS and bitrate (including paired track audio) from selection to the native relay and libmpv policy. Keep 2 s initial / 3 s recovery, 30 s reserve / 45 s target adjusted for speed. High-rate forward ceiling: 45 s of selected bandwidth at playback speed plus 10%, clamped to 192–512 MiB. This is a ceiling, not a guaranteed allocation or reserve. Normal VOD and live retain their prior budgets. No automatic downgrade of manual quality.
- High-rate ranges start one bounded request ahead while the current response streams. Offsets and total lengths still must match. Dropping a response cancels its pending work. High-rate HLS opening fragments can use up to 32 MiB each within a 104 MiB opening limit, separate from the player cache. The opening cache does not implement the whole 30 s window; libmpv owns ongoing read-ahead.
- Player statistics show source FPS, dropped frames and seconds ahead. Source FPS does not measure displayed FPS. Test 30 and 60 fps at the same resolution on the same PC, compare 1440p and 2160p at 1× and 2×, then seek, resume, change quality and join a room. A falling reserve and a healthy reserve with rising drops are different failures. Record actual performance before closing item 5.

### Appearance and invitations

Windows starts in Soul Night with no saved appearance. Existing Classic dark/light/system choices take precedence. Both themes offer room code and link copy for remote rooms; local rooms copy the code. Windows room settings writes the clipboard and reports failure instead of claiming success. Remote lookup accepts the framework's 16 hexadecimal characters or a Watchto room link. Local offline codes keep their existing rules. The existing server APIs already handle invitations; no framework or Android change was required.

### Verification and next gate

- `build/windows-final-flutter.log`: 123 Flutter tests passed, 4 skipped (optional image capture, two packaged Windows checks and the separately enabled public probe). Rebuilt host Rust library, HLS fixture and local framework binary enabled. `build/windows-final-analysis.log`: 94 informational diagnostics, no warnings or errors.
- Host Rust tests: 24 passed, packaged libmpv test ignored locally. Includes direct versus HLS ranking, 59.94/60 coverage, VOD audio failures, overlapping ranges, shared large fragments, cancellation, stale links, cache lifetime and terminal denials. Rust formatting, diff checks and Windows workflow YAML parsing passed.
- Separate public test `jNQXAC9IVRw`: signed-out lookup through the host Rust ABI, local relay and one second of FFmpeg video **and** audio decoding passed in Auto, forced tracks and forced HLS. In one full run, acquisition / relay plus decode took 6146 / 681 ms, 4244 / 594 ms and 5274 / 1212 ms respectively. Auto also passed with explicit `maxHeight: 0` (4871 / 889 ms). This clip was **240p at 15 fps**. These are not Windows startup measurements or evidence of 4K throughput.
- Local framework: Windows-mode code/link preview, invalid input, send, badge, recipient restriction (403), acceptance, replay (404), roster updates and the existing synchronization/reactions flow passed. The separate server expiry/replay unit test passed. No deployed-server test.
- Windows workflow: the offline 2160p60 fixture now also goes through the production `WindowsPlayer` worker and packaged Rust controller. Only the Flutter texture channel is mocked, with null video and audio outputs. `public_video` enables the end-to-end public relay check using that controller. For an authorized 16:9 VOD over one minute, choose `public_quality` = `1440p60` or `2160p60` to require matching selected and decoded height, ~60 source FPS, audio, 15 s advancement and a peak reserve of at least 30 s. This measures a peak, not a sustained guarantee. Neither Windows test ran on this host.
- Do not ship based on fixtures. Validate signed-out acquisition on the affected Windows network. If an explicit denial persists, the next integration decision is a supported YouTube player surface with its own control and sync contract, not repeated transport retries. Qualify the packaged Windows runner, audible audio, D3D11, sustained reserve and dropped frames on hardware. No new release or deployment in this checkpoint.

### Integration warning

The isolated candidate has no unmerged index entries. A read-only three-way comparison of the original dirty checkout, common base `8afab07` and this candidate predicts overlapping hunks in `lib/app.dart`, `lib/screens/room_screen.dart`, `lib/state/app_state.dart`, `lib/widgets/player_settings_sheet.dart`, `lib/widgets/room_settings_sheet.dart` and `lib/widgets/room_video_surface.dart`. Some differences predate this pass. Reconcile the independent UI work deliberately; do not copy the candidate over that checkout. Neither the original edits nor the backup branch was changed.
