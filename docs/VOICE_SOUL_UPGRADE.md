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
