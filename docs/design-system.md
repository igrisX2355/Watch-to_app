# Watchto Design System — "Ember Night"

Single source of truth for visual decisions. Mirrors `lib/theme/tokens.dart`.
Names below are the exact token keys used in code.

---

## 1. Colour tokens

Dark is primary. Light is a complete, tuned alternative (not an inversion).

### 1.1 Dark (primary)

| Token | Hex / value | Use |
|---|---|---|
| `bgCanvas` | `#08090B` | App backdrop behind ambient light |
| `bgBase` | `#0B0D10` | Default page background |
| `bgRaised` | `#121519` | Cards, sheets base |
| `bgOverlay` | `#16191F` | Menus, popovers base |
| `bgPlayer` | `#000000` | Letterbox around video |
| `glassThin` | `#FFFFFF @ 5%` | Chips, toolbars over video |
| `glassRegular` | `#FFFFFF @ 7%` | Panels, docked sidebars |
| `glassThick` | `#FFFFFF @ 10%` | Dialogs, sheets that must read |
| `borderHairline` | `#FFFFFF @ 10%` | Default 1px edges |
| `borderStrong` | `#FFFFFF @ 16%` | Emphasised edges, pressed |
| `borderFocus` | `#FFB25B` | Focus ring |
| `textPrimary` | `#F5F1E8` | Warm white body/titles |
| `textSecondary` | `#A6ACB6` | Supporting copy |
| `textTertiary` | `#85909C` | Meta, timestamps, hints (AA) |
| `textDisabled` | `#4A505A` | Disabled labels |
| `textOnAccent` | `#1A1206` | Text on ember fill |
| `accentBase` | `#FF8A3D` | Ember primary |
| `accentStrong` | `#FFB25B` | Hover/emphasis ember |
| `accentSoft` | `#FF8A3D @ 16%` | Tints, selected rows |
| `accentGradient` | `#FFB25B → #FF6A3D` | Primary button, brand |
| `signalSync` | `#58E0B0` | In sync, speaking, live |
| `signalWarning` | `#FFC24B` | Buffering, drift, lock |
| `signalDanger` | `#FF6B6B` | Errors, disconnect, leave |
| `signalInfo` | `#7FB4FF` | Rare informational |

Ambient room light (behind video / hero): two radial glows over `bgCanvas` —
ember `#FF8A3D @ 12%` top-left (r≈900), signal teal `#58E0B0 @ 9%`
bottom-right (r≈700), plus a faint ember `@6%` center-bottom. Never animated
faster than 12s; static on reduced-motion.

### 1.2 Light

| Token | Hex / value | Use |
|---|---|---|
| `bgCanvas` | `#F4F1EC` | Warm paper backdrop |
| `bgBase` | `#FAF8F4` | Page |
| `bgRaised` | `#FFFFFF` | Cards |
| `bgOverlay` | `#FFFFFF` | Menus (with shadow) |
| `bgPlayer` | `#0B0D10` | Player stays dark (cinema) |
| `glassThin` | `#1A1206 @ 3%` | Chips |
| `glassRegular` | `#1A1206 @ 5%` | Panels |
| `glassThick` | `#1A1206 @ 7%` | Dialogs |
| `borderHairline` | `#1A1206 @ 10%` | Edges |
| `borderStrong` | `#1A1206 @ 16%` | Emphasised |
| `textPrimary` | `#171410` | Ink |
| `textSecondary` | `#56514A` | |
| `textTertiary` | `#8A8378` | |
| `accentBase` | `#A8480F` | Deeper ember for AA on light |
| `accentStrong` | `#B5461A` | |
| `accentGradient` | `#C9521A → #9A430D` | white label ≥5:1 |
| `signalSync` | `#1F9E76` | |
| `signalWarning` | `#B4801A` | |
| `signalDanger` | `#B43535` | |

Note: the **video player surface stays dark in both themes**. Cinema mode is a
property of the room, not the app theme.

### 1.3 Usage rules
- Text always on a scrim guaranteeing AA. Never label on raw video without scrim.
- One accent. Teal only for live/sync/voice-active. Red only for destructive/disconnect.
- Status is never colour-only: always pair with icon + label.

---

## 2. Typography scale

Typeface: **Inter** (bundled variable, fallback `system-ui`/Roboto). Numeric
UI uses **tabular figures**. Sentence case everywhere except `overline`.

| Token | Size / line | Weight | Tracking | Use |
|---|---|---|---|---|
| `displayXl` | 56 / 60 | 700 | -1.5 | Marketing/onboarding hero |
| `display` | 44 / 50 | 700 | -1.0 | Welcome, big empty-state |
| `h1` | 32 / 38 | 700 | -0.6 | Page titles |
| `h2` | 26 / 32 | 650 | -0.4 | Section titles |
| `h3` | 21 / 28 | 600 | -0.2 | Sub-sections, room title |
| `title` | 18 / 24 | 600 | 0 | Card titles, dialog titles |
| `bodyL` | 16 / 24 | 450 | 0 | Reading copy |
| `body` | 14 / 22 | 450 | 0 | Default UI text |
| `label` | 13 / 18 | 600 | 0.1 | Buttons, tabs, fields |
| `caption` | 12 / 16 | 500 | 0.2 | Meta, helper |
| `overline` | 11 / 14 | 700 | 1.4 UPPER | Section eyebrows |
| `mono` | 13 / 18 | 600 | 0.2 tabular | Timers, room code |

Responsive type: `displayXl/display` drop one step on `compact`
(e.g. 56→40, 44→34); everything else holds. Never below 12 for content.

---

## 3. Spacing, radius, grid

**Spacing** (4pt base): `s1=2, s2=4, s3=8, s4=12, s5=16, s6=20, s7=24,
s8=32, s9=40, s10=48, s11=64, s12=80, s13=96`. Only these values.

**Radius**: `rXs=8, rSm=12, rMd=16, rLg=20, rXl=26, r2xl=32, rPill=999`.
- Signature asymmetric panel: `topLeft=rXl, others=rMd` for docked side panels.
- Buttons are pills; chips `rSm`; inputs `rMd`; avatars circle.
- Avoid uniform `rLg` on every card — use grouping + hairline dividers instead.

**Grid**: 12-col content grid, gutter 24 (desktop) / 16 (mobile), page
margins 40 / 20. Max content width 1440; theatre max 1680.

---

## 4. Elevation & shadow

| Token | Value | Use |
|---|---|---|
| `e0` | none | Flat rows, dividers |
| `e1` | `0 1 2 rgba(0,0,0,.30)` | Chips, subtle lift |
| `e2` | `0 8 24 -8 rgba(0,0,0,.35)` | Cards, docked panels |
| `e3` | `0 20 48 -12 rgba(0,0,0,.45)` + inner top highlight | Dialogs, sheets, floating chrome |
| `focusRing` | `0 0 0 2 #FFB25B` (offset 2) | Keyboard focus |

Shadows are soft and layered (large blur + low alpha); never neon glow.

---

## 5. Glass surface tiers

All glass = fill + blur + top-lit border + contact highlight, always over a
scrim for legibility.

| Tier | Fill (dark) | Backdrop blur | Border | Shadow | Use |
|---|---|---|---|---|---|
| `GlassThin` | white 5% | 12 | 1px white 10% | `e1` | Chips, floating toolbar, sync badge |
| `GlassRegular` | white 7% | 20 | 1px white 12% (top-lit) | `e2` | Docked chat/people panels, top bars |
| `GlassThick` | white 10% | 26 | 1px white 14% + inner top highlight | `e3` | Dialogs, bottom sheets, room-settings |

Rules: max 2 glass surfaces near the player; the video is never blurred;
`BackdropFilter` sigma 18–28 (tier-scaled); on low-end (reduced/blur budget)
fall back to solid `bgRaised @ 92%`.

---

## 6. Motion

| Token | ms | Curve | Use |
|---|---|---|---|
| `instant` | 90 | linear | Press feedback |
| `fast` | 140 | `standard` | Hovers, toggles |
| `base` | 200 | `standard` | Most transitions |
| `gentle` | 280 | `emphasized` | Panels slide, sheets |
| `cinematic` | 420 | `emphasized` | Player enter, room open |
| `slow` | 600 | `emphasized` | Ambient light drift |

Curves: `standard = cubic(.2,0,0,1)`, `emphasized = cubic(.05,.7,.1,1)`.
Physics: panels glide with slight settle (no bounce); only playful toggles
(e.g. mute) may use a tiny overshoot. **Reduced motion** collapses all to
`instant` and disables ambient drift and shimmer.

Micro-interactions to implement:
- Play/pause: icon cross-fades + 60ms scale press.
- Sync badge pulses subtly on re-sync.
- Copy-link: icon morphs to check, toast slides up.
- Speaking avatar ring: 1.4s breathing loop (reduced-motion → static ring).
- Hover on video: chrome fades in over 200ms; idle 3s fades out.

---

## 7. Iconography

- 24px grid, 1.5px stroke, rounded caps/joins, outline default.
- Filled variant only for *active* nav + playing state.
- One family (Material Symbols Rounded, subset) — never mix icon packs.
- Custom glyphs: play, pause, skip, captions, sync, host-crown, mic, headphones (deafen), picture-in-picture, theatre.
- Icons pair with text labels for ambiguous actions; icon-only buttons always have tooltip + semantic label.

---

## 8. Components

Every interactive component defines: default, hover, focus, pressed, disabled,
loading (where relevant), and dark+light.

### 8.1 Buttons
- **Primary** — ember gradient pill, `textOnAccent`, height 44 (md)/52 (lg)/36 (sm); hover raises gradient 4% + e2; pressed scales 0.98; disabled = 40% + `textDisabled`.
- **Secondary** — glass regular pill, `textPrimary`, hairline border; hover fill +2%.
- **Ghost** — transparent, text/accent on hover tint; used in dense chrome.
- **Destructive** — danger outline or danger fill (confirm dialogs only).
- **IconButton** — circular glass (40/32), ghost variant; states mirror buttons.
- All: focus ring `focusRing`; loading swaps label for spinner keeping width.

### 8.2 Inputs & search
- `TextField` glass-regular, `rMd`, 48 height, label above, helper/counter below.
- States: default, hover (border+strong), focus (borderFocus + 2px ring), error (danger border + helper), disabled.
- `SearchField`: leading search icon, trailing clear (when non-empty), `/` keyboard hint on desktop, glass-thin, pill on mobile.
- Paste-URL input for Create Room: monospace-ish hint, inline "detected video" chip with thumbnail once a valid YouTube URL is parsed.

### 8.3 Dialogs, sheets, menus
- **Dialog** `GlassThick`, max 420w, `rXl`, title `title`, body `body`, actions right-aligned. Entry: backdrop fade 140 + scale 0.96→1 + y8, `base`.
- **Bottom sheet** (mobile) `GlassThick` top radii `r2xl`, drag handle 36×4, snap 55/90%, scrim 40%.
- **Sheet/panel** docked (desktop) `GlassRegular`, asymmetric radius, slide-in `gentle`.
- **Menu/popover** `GlassThick`, `rMd`, e3, item 40h with leading icon + shortcut trailing; danger item red.
- **Tooltip** dark chip, `caption`, 120ms delay.

### 8.4 Navigation
- **NavRail** (desktop 72): icon+label stack, active = ember pill behind icon + filled glyph + accent text; hover = glassThin pill. Brand mark top, presence menu bottom.
- **TopBar**: title left, actions right, glassRegular, auto-hide in room.
- **BottomNav** (mobile): 5 slots with center raised Create FAB (ember gradient, 56), active tint accent, labels `caption`, safe-area padding.
- **Tabs**: underline indicator ember 2px animated; used in room on mobile.

### 8.5 Player & playback (behaviour in screens.md §7)
- **PlayerSurface**: 16:9 black, poster+ambient light, letterbox; rounded `rLg` when windowed, fullbleed in theatre.
- **ControlBar**: floating `GlassThin` cluster over a bottom scrim (transparent→black 65%). Contains: play/pause (56 primary), skip ±5/10, seekbar, time `mono`, volume, captions, PiP, sync badge, host-lock indicator, settings, fullscreen.
- **SeekBar**: 4px track (white 20%), 40% buffered (white 30%), progress ember, thumb 14 grows to 18 on hover; buffering pulses.
- **SyncBadge**: pill — `In sync` (teal dot), `Buffering (64%)` (amber ring), `Out of sync · syncing` (amber spinner), `Host away` (grey). Tap → popover + "Re-sync".
- **Host history controls**: play/pause/seek drive room; non-host see lock + "Host controls"; attempt → toast "Only the host can control playback".
- **VolumeControl**: icon + expandable slider; mute toggles icon.

### 8.6 Chat
- **ChatPanel**: header (title, count, filter), scroll list, composer pinned.
- **ChatBubble**: avatar + name + time + message; own messages right-aligned with accentSoft pill; system events centered `caption` hairlines.
- **ChatComposer**: glass input + emoji + send (ember); enter-to-send desktop, send button mobile.
- **TypingIndicator**, **NewMessagesPill**.

### 8.7 People / voice
- **Avatar**: sizes 24/32/40/56, image or initials on generated gradient, optional **StatusRing** (teal speaking, amber buffering, red mic-off, grey idle), host **crown badge**.
- **AvatarStack**: overlapping up to 4 + "+N".
- **ParticipantRow**: avatar, name (+"You"/host tag), role, mic/deafen icons, overflow (Make host, Mute, Remove, View profile).
- **VoiceTile / VoicePanel**: active-speaker emphasis, per-person mute, local mic + headphone toggles, activity bars.
- **AdmitBanner** (locked room): pending joiners with Admit/Deny.

### 8.8 Cards & content
- **RoomCard**: thumbnail + live badge + participant stack, title, host, viewers, Join. Hover lift + play overlay.
- **VideoCard**: poster, duration chip, channel, "Start party".
- **ContinueWatching**: wide card with progress bar.
- **EmptyState**: mark + `h3` + one-line helper + primary action.
- **Skeleton**: shape-matched, shimmer 1.2s (off on reduced motion).

### 8.9 Feedback
- **Toast/Snackbar**: `GlassThick`, bottom-center (desktop) / above nav (mobile), icon + text + optional Undo; auto 4s; stacks max 2.
- **ConnectionBanner**: slim top bar; `Reconnecting… (2)` amber; `Offline` red; `Back in sync` teal, auto-dismiss.
- **ProgressRing / Spinner**: 2px ember arc.

### 8.10 Brand
- **Wordmark**: "watchto" lowercase, Inter 700, -2 tracking, ember gradient on the `o`; monogram "w" glyph for rail/favicon.
- **Play-mark**: rounded triangle inside soft ember squircle — app icon motif and empty-state art.

---

## 9. Contrast audit (verified, WCAG 2.2)

Computed contrast ratios for key pairs (relative-luminance method). Body text
target ≥ 4.5:1; large text (≥18.66px bold / 24px) and UI/graphics ≥ 3:1.

| Pair | Ratio | Verdict |
|---|---|---|
| Dark `textPrimary` on `bgBase` | 17.26:1 | AAA |
| Dark `textSecondary` on `bgBase` | 8.52:1 | AAA |
| Dark `textTertiary` `#85909C` on `bgBase` | 5.99:1 | AA (fixed) |
| Dark `accentBase` on `bgBase` | 8.30:1 | AAA |
| Dark `textOnAccent` on `accentBase` | 7.90:1 | AAA |
| Dark `signalSync` / `signalDanger` on `bgBase` | 11.77 / 7.01 | AAA |
| Light `textPrimary` on `bgBase` | 17.31:1 | AAA |
| Light `textSecondary` on `bgBase` | 7.41:1 | AAA |
| Light `accentBase` `#A8480F` on `bgBase` | 5.50:1 | AA (fixed) |
| Light `textOnAccent` white on `accentBase` `#A8480F` | 5.84:1 | AA (fixed) |
| Light `signalDanger` `#B43535` on `bgBase` | 5.65:1 | AA (fixed) |

### Token fixes applied for AA
- Dark `textTertiary`: `#6E7580` → **`#85909C`** (4.19 → 5.99).
- Light `accentBase`: `#D2601C` → **`#A8480F`** (3.65 → 5.50); `accentStrong`
  → `#B5461A`; primary gradient → `#C9521A → #9A430D` so white label ≥ 5:1.
- Light `signalDanger`: `#D64545` → **`#B43535`** (4.13 → 5.65).
- Rules: accent/danger text on light never uses the bright gradient; `textTertiary`
  on light is reserved for ≥16px meta only. All edits mirrored in `tokens.dart`.
