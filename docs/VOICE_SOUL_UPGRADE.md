# Voice and Soul upgrade — December 29, 2026

## Checkpoints and order

- Android `230ef6b`, Windows `0f6571c`: separate backed-up platform baselines.
- Design first: 30-minute implementation timebox after scope setup, limited to
  Soul chat and its room shell. No in-app timer. Validation is outside that timebox.
- Then reproduce Android-to-Android one-way voice, followed by Windows parity.
- Then address reaction delivery independently. No playback edits are approved.

## Acceptance

- Native video, source resolution, controls and timeline declarations unchanged.
- Preserve draft, focus, scroll, emoji, companion, barrage and reduced motion.
- Display-paced transient feedback; bounded lower-rate ambient effects, no new
  dependency. No claim of 120 Hz without profile-mode hardware measurements.
- Voice: permission, capture, authorization, publish, receive, decode and output
  need separate evidence. Connected is not equivalent to audible.
- Reactions: local-only/pending messages, rapid toggles, stale failures and
  duplicate echoes must not corrupt the latest desired state.

## Evidence and progress

- Scope setup complete. Design implementation timebox started at
  `2026-12-29T09:50:00Z`; feature additions stop by `10:20:00Z`.

- Previous Android checkpoint: 101 tests passed, plus legacy framework integration
  and 33 room screenshot comparisons. Android CI #16 succeeded.
- Hardware microphones, Bluetooth and Windows rendering cannot be certified in
  Termux without real endpoints. Never report these checks as passed by unit tests.

### Soul presentation checkpoint

- Added vector edge stars, restrained violet/cyan lighting and readable glass
  bubbles to Soul chat; shared the existing ambient clock instead of introducing
  another permanent animation controller. Decoration ignores input and semantics.
- Room social tabs now have selection, press, hover and focus feedback. Player,
  timeline, action callbacks and classic styling remain outside this change.
- Composer blur is bounded to its own surface and disabled for reduced motion;
  message arrival and reaction counts use short, reduced-motion-aware feedback.
- Design features completed inside the timebox; validation is recorded separately.
- Android: 13 focused design/Soul tests passed; complete suite 104 passed, 3 skipped.
  Full suite used the existing newer local framework executable. Analyzer reported
  only 4 material-import deprecation infos, no warnings/errors in changed files.
- Reviewed narrow chat and 1440px desktop screenshots under `build/soul-after.NmEW4h`.
  Screenshots are local evidence, not shipping assets or performance measurements.

### Voice investigation (not yet hardware-verified)

- Listener grants are intentionally not publisher grants. The server enables
  publishing only after the authenticated member unmutes; never bypass this rule.
- Before this change, joins returned immediately when another join was pending.
  A microphone request could race a listener-only grant and be muted by its
  completion. A delayed-grant regression reproduced this before the lifecycle fix.
- Exact installed moq-net 0.22.6 source confirms `track.write_frame` creates one
  finished group per frame. Reading one frame per group is not, by itself, evidence
  of a current delivery bug. Do not claim that speculative diagnosis as a fix.
- Before this change, Android capture assumed every read returned a complete
  960-sample packet and output discarded partial writes. Framing, cancellation and
  native lifecycle were checked independently. No player audio-focus changes.

### Voice lifecycle implementation

- Delayed-grant regression reproduced the premature unmute; cancellation regression
  reproduced the microphone being enabled after mute. Both now pass with shared
  join completion, request cancellation and ordered server voice-state updates.
- A publisher grant is still required before enabling Rust microphone controls.
  Native command rejection now fails immediately instead of waiting for polling.
- Thirteen app-level voice tests pass on each branch, including listener-to-publisher upgrade,
  permission denial/late approval, simultaneous joins, cancellation during unmute,
  speaker-only mode, independent Windows controls, transient telemetry failure and
  actual authorization failure, shared pending microphone permission and stale grants
  after rejoining. These use injected commands, not microphone hardware.
- Android's exact 960-sample contract now accumulates partial reads and completes
  partial writes; lifecycle cleanup no longer retains a failed output track.
  Four standalone Kotlin/JUnit framing tests pass using cached compiler/SDK files;
  `sh tools/test_voice_frames.sh` compiles no APK and changes no dependency locks.
- Playback decoding, focus, buffering and source/native video libraries are unchanged.

### Reaction delivery implementation

- Reproduced failures before implementing serialized, per-message/per-emoji desired
  state. Rapid newer intent survives stale failures; only the latest failed intent
  rolls back. Other emojis remain independent.
- Local-only rooms never send backend reaction commands. Pending message IDs wait
  for acknowledgement for up to ten seconds; cancellation sends nothing, and a
  timeout restores confirmed state instead of sending a `pending-*` identifier.
- Delivery uses the current message after chat-history replacement. Room changes
  invalidate stale work. Command deduplication is bounded and scoped by room/actor.
- Explicit reaction state is idempotent; malformed state is ignored. Android's
  legacy events without `active` still toggle, preserving its existing protocol.
- Eleven regression tests pass per branch. Both platform reaction/room-lifecycle
  focused runs pass all 19 tests. Windows retains its two-part pending-map keys so
  existing history restoration and disconnect behavior are unchanged.
- Reaction commits: Android `dcbe884`, Windows `2cd1862`.

### Final automated verification

- Android full Flutter suite: **128 passed, 3 skipped**.
- Windows-branch full Flutter suite on the local Flutter test host:
  **150 passed, 3 skipped**. This is not a Windows executable or hardware test.
- Both used `WATCHTO_SERVER_BIN` pointing at the existing local framework executable
  with `flutter test --no-pub --reporter expanded`. Logs: `build/upgrade-final.log`.
- Analyzer on eight changed source/test files per branch: no errors or warnings;
  23 Android / 30 Windows informational style/deprecation notices. Default analysis
  exits 1 for these infos; no unrelated import/style migration was performed.
  Logs: `build/upgrade-analysis-final.log`.
- Scope-guard tests: **8 passed** per branch; immutable-policy scope checks and
  `git diff --check` pass. Changes stay inside approved declarations/file paths.
- Android native Kotlin framing: **4 passed**, `build/voice-native-final.log`.
  Windows native framing is deliberately unchanged; its own routing and screen
  implementation remain intact rather than copying Android platform code.
- Existing Rust media tests: **2 passed, 1 ignored**, `build/voice-rust.log` in
  AndroidSoul. Synthetic QUIC and WebTransport screen/three-Opus-publisher tests
  pass; the authenticated managed-relay test needs real short-lived grants and
  remains ignored. No Rust transport rewrite was justified by this evidence.
- No APK/EXE release build was run and no playback dependency/lockfile was changed.
  The pinned APK remains SHA256
  `f9373f7a5376b106af0a1d6d4c20eae4f749dde8980512a166adb2d70d0e2510`.

### Delivery and remaining device acceptance

- Isolated branches: `improve/android-soul-voice` and
  `improve/windows-soul-voice`; no merge into `main` or release workflow trigger.
- Backup branches: `checkpoint/android-230ef6b` and
  `checkpoint/windows-0f6571c`. Repository policy requires locked checkpoints and
  required `scope` checks on both upgrade branches. Record remote enforcement
  results separately; local guards cannot prevent an administrator bypass.
- CI executes the guard/policy from immutable revision
  `7f637d5613e73559a1bda3ca76c6c4c1d428d5ef`, not the proposed policy file.
- Still required: audible Android-to-Android and Android-to-Windows two-way voice
  against the deployed relay; speaker, wired headset and Bluetooth route changes;
  permission denial/retry, reconnect and mute/unmute under real network loss.
- Still required: profile-mode frame timings on 120 Hz hardware, accessibility
  checks and battery/thermal measurements. Automated animation tests do not certify
  120 Hz performance, latency-free voice or flawless operation on every device.
