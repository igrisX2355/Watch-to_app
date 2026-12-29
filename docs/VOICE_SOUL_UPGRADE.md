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
- App joins currently return immediately when another join is pending. A microphone
  request can therefore race a listener-only grant and be muted by its completion.
  Add a deterministic delayed-grant regression before changing this lifecycle.
- Exact installed moq-net 0.22.6 source confirms `track.write_frame` creates one
  finished group per frame. Reading one frame per group is not, by itself, evidence
  of a current delivery bug. Do not claim that speculative diagnosis as a fix.
- Android capture assumes every read returns a complete 960-sample packet and
  output discards partial writes. Check framing, cancellation and native lifecycle
  independently from grant handling. No player audio-focus changes are approved.

### Voice lifecycle implementation

- Delayed-grant regression reproduced the premature unmute; cancellation regression
  reproduced the microphone being enabled after mute. Both now pass with shared
  join completion, request cancellation and ordered server voice-state updates.
- A publisher grant is still required before enabling Rust microphone controls.
  Native command rejection now fails immediately instead of waiting for polling.
- Eleven app-level voice tests pass, including listener-to-publisher upgrade,
  permission denial/late approval, simultaneous joins, cancellation during unmute,
  speaker-only mode, independent Windows controls, transient telemetry failure and
  actual authorization failure. These use injected commands, not microphone hardware.
- Android's exact 960-sample contract now accumulates partial reads and completes
  partial writes; lifecycle cleanup no longer retains a failed output track.
  Four standalone Kotlin/JUnit framing tests pass using cached compiler/SDK files;
  `sh tools/test_voice_frames.sh` compiles no APK and changes no dependency locks.
- Playback decoding, focus, buffering and source/native video libraries are unchanged.
