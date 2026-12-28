# Windows YouTube playback and feature parity

Baseline: Watchto `a731d57` (Windows run 12), RustTube MIT `d9841c4f97218d54dbd1440ff38376faf59a54f1`, framework `1b44d71`. Locations below refer to those revisions. Android is outside the change set.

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
