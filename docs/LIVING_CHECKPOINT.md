# Prism Glass and Soul Nightscape · 2026-12-31

Optional themes, separate platform histories. Integrated Prism first, then Nightscape.
Android theme work preserves the previously tested voice checkpoint and leaves native
playback, extraction, buffering and room protocols unchanged. Windows uses its own
player and extends its existing meter-only notification path to both living themes.
See `LIVING_GLASS.md` for interactions, tiers and fallbacks.

- Local Flutter suites: Android 277 passed / 11 skipped, Windows source 319 passed /
  10 skipped. Conditional tests include raster exports, local server and external
  media fixtures. Analyzer: informational findings, no warnings or errors.
- Independent motion, room, profile, persistence and cinema tests plus source reviews
  covered route suspension, cancellation, keyboard and resize, focus, real control
  callbacks and player identity. Fixed the review findings on tab mapping, consent,
  timing, focus, texture ownership, avatar levels and reaction effects.
- Follow-ups: live loopback Rust room and invitation tests passed (one Android,
  two platform variants on the Windows source). New volume drag and screen-share
  reaction/cleanup checks passed on both. After reviewing the changed Android image
  and missing Windows capture, generated deterministic test-only captures and compared
  them in fresh runs: Nightscape UI/world and independent profile 23 Android / 24
  Windows passed. Runtime meteor paths remain randomized.
- Delivery: Android GitHub Actions builds the ARM64 native library from locked source,
  splits Flutter symbols and checks packaged exports and stripping. Verify the APK
  signature and compute SHA-256 after download. Existing release configuration
  uses a debug signing key; this is not a store-signed package. No Windows build.
- **Unverified on hardware:** native Windows rendering, physical IME and screen capture,
  actual decoder/subtitle output, Bluetooth and two-device voice audibility, live sync
  under load, heap/thermal/battery behavior, 60/120 Hz and Intel i5-6300U performance.
  Widget and raster checks are not hardware measurements. No device install.
