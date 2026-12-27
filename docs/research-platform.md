# Research — Platform Conventions (Android & Windows)

Watchto ships native on **Android** and **Windows**. Each platform has strong
expectations; ignoring them reads as "ported" and cheap. One shared design
language, two tuned shells.

## 1. Android

- **Navigation:** bottom navigation for top-level; back gesture/button must be
  honoured (panel first, then room, then exit). Predictive back supported.
- **Touch targets:** ≥48dp; spacing 8dp minimum between adjacent targets.
- **Safe areas:** respect status bar, display cutout, gesture nav inset; video
  does not tuck under the camera cutout in portrait.
- **Orientation:** portrait default; **landscape auto-presents cinematic
  theatre** with immersive (hide bars). Lock to landscape only while fullscreen.
- **Sheets:** Material 3 bottom sheets (drag handle, snap points) for chat,
  people, voice, filters.
- **Typography:** Roboto/Material scale; we override with Inter but keep
  legibility; support system font scaling 0.85–1.3 without clipping.
- **Motion:** platform spring feel; respect "Remove animations" accessibility.
- **Lifecycle:** pause/background must not desync; on resume re-sync to host.
  Audio focus: duck/pause video when a call interrupts; voice keeps own focus.
- **Sharing:** Android share sheet for invite link; deep link intent filter for
  `watchto.app/r/*` and `watchto://room/*`.
- **Notifications:** "Party started" / "Friend joined" optional; not while in app.
- **Do not:** use iOS-style back chevrons, hover affordances, or 32dp tap targets.

## 2. Windows

- **Window states:** min 960×600; resizable; maximise/restore; **snap layouts**
  (half/quarter) must not break layout; persistent window size/position.
- **Input:** mouse hover states everywhere; right-click context menus; keyboard
  shortcuts; focus-visible outlines; scrollable panels.
- **Title bar:** use a custom title bar (extend content into title bar) with
  traffic-light-equivalent window controls on the right, draggable region,
  double-click maximise — feels native, not embedded web.
- **Menus:** command palette (`Ctrl/Cmd+K`) + right-click menus; tooltips on
  icon buttons.
- **Shortcuts:** Space play/pause (host), ←/→ seek, ↑/↓ volume, M mute, C chat,
  P people, F fullscreen/theatre, Esc exit immersive, Ctrl+V paste link in Join.
- **DPI:** must look correct at 100–200% scaling; all sizes in logical pixels.
- **No touch-only assumptions;** no mobile nav bar — use iconic left rail.
- **Performance:** target smooth 60fps with blur; cap concurrent BackdropFilters;
  provide solid-surface fallback if GPU weak.

## 3. Shared responsive contract

| Width | Device | Shell |
|---|---|---|
| <600 | phone portrait | bottom nav, sheets, stacked room tabs |
| 600–1023 | tablet / small window | compact rail or bottom nav, overlay panels |
| 1024–1439 | typical Windows window | left rail + docked optional side panel |
| ≥1440 | large monitor | wide rail + video + two panels (chat + people) |

The **same widgets** adapt; no separate mobile codebase. Breakpoints live in
`lib/theme/tokens.dart` (`Breakpoints`).

## 4. Accessibility & platform settings
- Honour OS reduced-motion, font scale, high-contrast where feasible.
- Windows Narrator / TalkBack semantics on all controls.
- Keyboard-first on Windows; touch-first on Android; both must pass.

## 5. Deep links & sharing
- Universal/App Link `https://watchto.app/r/{code}` and scheme
  `watchto://room/{code}`.
- Share sheet (Android) / copy link + "Copy invite" (Windows).
- Room codes are short, unambiguous (Crockford base-32, no 0/O/1/I), e.g. `9F2KQM`.
