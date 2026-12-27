# Research Sources & Evidence Log

Confidence labels: **Verified** (primary doc/spec), **Observed** (hands-on
product use / public product pages), **Hypothesis** (to validate with users).

## Design system & platform guidance (Verified)
- Material Design 3 — foundations, color roles, elevation, motion, dynamic color.
  https://m3.material.io/
- Material 3 Expressive — expressive motion, shape, emphasis, typography.
  https://m3.material.io/blog (Material 3 Expressive posts) and
  https://blog.google/products/android/ (Android design announcements).
- Apple Human Interface Guidelines — Materials (translucency/depth), Layout,
  Motion, Accessibility. https://developer.apple.com/design/human-interface-guidelines/
- WCAG 2.2 — contrast, target size (2.5.8), focus appearance (2.4.11/2.4.13),
  dragging (2.5.7). https://www.w3.org/TR/WCAG22/
- Nielsen Norman Group — 10 usability heuristics; dark-mode & bottom-sheet
  guidance. https://www.nngroup.com/articles/ten-usability-heuristics/
- Glassmorphism practical guide (blur/fill/border recipes).
  https://hype4.academy/articles/design/glassmorphism-in-user-interfaces

## Competitive research (Observed)
- Teleparty (Netflix Party) — link-first join, sidebar chat, strong sync.
  https://www.teleparty.com/
- Amazon Prime Watch Party — native sync, up to 100, text chat.
  https://www.amazon.com/gp/video/watchparty
- Disney+ GroupWatch — up to 7, emoji reactions, no chat/voice (help center).
  https://help.disneyplus.com/
- Hulu Watch Party — up to 8, chat, no voice (help center). https://help.hulu.com/
- Scener — extension + web, in-room voice/video. https://scener.com/
- Kosmi — powerful multi-source rooms, voice/video; cluttered UI. https://kosmi.io/
- Metastream — extension sync across sites + chat/voice. https://getmetastream.com/
- Plex Watch Together — native sync + chat sidebar. https://www.plex.tv/
- Watch2Gether — YouTube sync + chat + voice; dated UI. https://w2g.tv/
- SyncTube — OSS YouTube sync + chat. https://github.com/synctube/synctube (OSS)
- Hyperbeam — embeddable virtual browser for co-presence. https://hyperbeam.com/
- Discord / Zoom screen-share — voice-first references (no true sync).

## Platform-specific (Verified)
- Android — Material back / predictive back, safe areas, bottom sheets, share
  sheet, deep links. https://developer.android.com/guide/navigation/back
  https://developer.android.com/training/app-links
- Windows — custom title bar / extended content into title bar, snap layouts,
  DPI scaling, keyboard accelerators.
  https://learn.microsoft.com/windows/apps/design/
- Flutter — BackdropFilter, performance & blur cost, accessibility semantics,
  responsive breakpoints. https://docs.flutter.dev/
  https://docs.flutter.dev/perf/best-practices

## Playback / sync model (Hypothesis + engineering practice)
- NTP-style clock offset / median RTT for drift estimation; 250ms tolerance;
  micro-seek vs hard-seek thresholds — standard media-sync practice, to be
  validated with Rust backend. (Hypothesis until backend prototype.)
- Unofficial extraction fragility — design must degrade gracefully (source
  unavailable). (Hypothesis / product risk, see research-market §5.)

## Things explicitly NOT used
- YouTube IFrame Player API and YouTube Data API (confirmed out of scope).
- iOS-first patterns (back chevron, hover-less assumptions) on Android.
- Any fabricated analytics/usage numbers — all group-size estimates are
  hypotheses to validate (research-users §6).
