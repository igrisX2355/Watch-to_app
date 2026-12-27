# Accessibility Specification (WCAG 2.2 AA baseline)

Watchto must be usable by keyboard-only, screen-reader, low-vision and
reduced-motion users on both Android and Windows. This is a definition-of-done,
not an afterthought.

## 1. Contrast (verified)
See `design-system.md` §9 for the full table and token fixes. Summary:
- Body text ≥ 7:1 in both themes (AAA) after fixes.
- Non-text UI (borders, icons, focus) ≥ 3:1 against adjacent fill.
- **Glass surfaces never host text without a scrim** guaranteeing the above;
  a solid fallback (`bgRaised @ 94%`) is available when contrast can't be met.
- Status colours always paired with icon + text (never colour-only).

## 2. Keyboard (Windows-first)
- Every interactive element reachable by Tab/Shift+Tab in logical reading order.
- Shortcuts: `Space` play/pause (host), `←/→` seek 5s, `↑/↓` volume, `M` mute,
  `C` chat, `P` people, `F` theatre/fullscreen, `Esc` close panel → leave
  immersive → confirm exit. `Ctrl/Cmd+K` command palette. `Ctrl+V` paste link.
- Visible focus ring: 2dp `borderFocus` with 2dp offset, on all focusables.
- Focus trapping in dialogs/sheets; focus returns to opener on close.
- No keyboard traps; seek bar is an adjustable slider (arrows change value).

## 3. Touch (Android)
- Min target 48×48dp; 8dp min separation.
- Thumb-friendly: primary actions bottom; destructive actions require confirm.
- Bottom sheets draggable with handle; can be dismissed by swipe and back gesture.
- Respect system gesture insets and cutouts; nothing critical under camera/notch.

## 4. Screen readers
- Semantic roles: buttons announce "button", toggles announce state, sliders
  announce value + bounds.
- Live regions (polite): new chat messages, connection status changes, "You are
  muted/unmuted", "Back in sync".
- Images/posters: decorative posters marked excluded; meaningful thumbnails get
  a label ("Blade Runner 2049 poster").
- Icon-only buttons always have semantic labels + tooltips.
- Logical grouping: participant row reads "Aarav, host, speaking, microphone on"
  as one node with child actions.

## 5. Motion & vestibular safety
- Honor `MediaQuery.disableAnimations` / OS "remove animations":
  all durations → instant; ambient light drift, breathing rings, shimmer, emoji
  bursts disabled; no parallax.
- No flashes; no more than one large moving element at a time.
- Transitions use opacity/transform, avoid large-area blur animation.

## 6. Text scaling & zoom
- Support system font scale 0.85×–1.3× without clipping; layouts reflow, buttons
  grow, text never truncated mid-word (ellipsis only for single-line media titles).
- Windows 100–200% DPI: all sizing in logical pixels; no raster assets required.

## 7. Colour independence
- Sync states: icon (dot/ring/check) + label, not just teal/amber/red.
- Voice states: mic-off/deafen glyphs + text in lists.
- Host badge: crown glyph + "Host".

## 8. Forms & errors
- Labels always visible (no placeholder-only). Errors tied to field, announced,
  with specific cause + fix. Required fields marked. Autocomplete hints set.

## 9. Media-specific
- Captions control always reachable from the player bar.
- Player controls operable without audio (visual state mirrors sound).
- Autoplay muted; any loud surprise avoided; volume saved per user.

## 10. Test matrix (manual, per release)
| Check | Tool |
|---|---|
| Contrast | computed tokens (§9) + eyedropper spot checks |
| Keyboard only | Windows Narrator off, tab through all flows |
| Screen reader | TalkBack (Android), Narrator (Windows) |
| 200% text / DPI | Windows display scaling, Android font size max |
| Reduced motion | OS setting toggled |
| Touch targets | Android with dev overlay bounds |
