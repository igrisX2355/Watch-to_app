# Screen Specifications

Legend: **[D]** desktop (Windows ≥1024), **[M]** mobile (Android <1024).
All screens define: purpose, layout, components, states, interactions, a11y.

---

## 1. Welcome / Onboarding
**Purpose:** convey the promise ("watch together, cinematic") and route to
auth or guest entry. First impression must feel premium.

**[D]** Full-bleed ambient hero. Left 55%: wordmark, `displayXl` headline
"Same scene, same moment.", one-line sub, two buttons (Primary "Start a room",
Secondary "Join with a code"). Right 45%: a floating **player vignette** — a
rounded glass frame over ambient ember/teal light with a still poster, a fake
control bar, and an avatar stack "6 watching". Below: a slim feature rail
(3 beats: Sync that's exact · Voice built in · Works on every screen).
Showreel motion: slow ambient drift + slight parallax on pointer.

**[M]** Vertical: wordmark top; headline `display`; hero player vignette as a
full-width 16:9 card; stacked full-width Primary + Secondary buttons; feature
beats as a horizontal scroll. Safe-area padded.

**States:** default; returning (skips to Home). **A11y:** hero text is real
text; vignette marked decorative; buttons labelled.

---

## 2. Authentication & Guest Entry
**Purpose:** minimal friction. Guest path is the star; account is optional.

**[D]** Split: left = brand panel (ambient), right = card (`GlassThick`, 420w)
with tabs "Sign in / Create account", email + password, "Continue with
Google/Apple" (deferred), a hairline "or", and a prominent **"Continue as
guest"** text button + name field. Inline validation; loading button.

**[M]** Single column card, big fields, guest CTA above the fold; legal footnote.

**States:** idle, validating, error (field-level + form-level), loading,
success → Home. **A11y:** labels, autofocus order, error announcements,
password reveal toggle labelled.

---

## 3. Home / Dashboard
**Purpose:** resume, rejoin, and start. Calm, content-first, not a metrics page.

**[D]** Left NavRail (72). TopBar: greeting "Good evening, Aarav" (`h2`),
global search, "+ Create" primary. Body (12-col):
- **Continue watching** — 1 wide card (16:9) with progress + "Rejoin".
- **Your rooms** — horizontal row of RoomCards (active/recent) with presence.
- **Live now** — grid of public RoomCards (3–4 cols) with live badges.
- **Start something** — inline "Paste a YouTube link" input as a card.

**[M]** Bottom nav. Greeting `h2`; horizontal Continue card; "Your rooms"
scroll; "Live now" 2-col grid; floating Create FAB.

**States:** empty (no rooms → "Start your first party" EmptyState), loading
skeleton rows, error inline. **A11y:** headings ordered; cards focusable;
live counts as text.

---

## 4. Create Room
**Purpose:** from link to lobby in seconds.

**[D]** Centered column (max 720). Stepper feel but single page:
1) **Video** — paste URL; on valid parse show detected card (thumbnail, title,
channel, duration) + "Change".
2) **Room** — name (prefilled from title), privacy segmented (Private/Public),
"Lock room" toggle, "Allow voice" toggle.
3) Footer: Cancel (ghost) + **Create room** (primary, disabled until valid).
Right side: live **preview card** of how the lobby will look.

**[M]** Single column, sections stacked, sticky bottom CTA with safe-area.

**States:** empty URL, parsing (spinner in field), resolved, unresolved (error
+ retry), creating (button loading), created → Lobby. **A11y:** field labels,
error text tied to input, toggles with clear on/off text.

---

## 5. Join Room (link or code)
**Purpose:** the lowest-friction entry.

**Shared:** If arriving via link, skip input and show **Room preview** card:
title, host avatar, "X watching", "Yours to watch together", name field, Join.

**[D]** Centered card `GlassThick`: title "Join a room", code input (6 chars,
auto-uppercase, grouped `9F2K · QM`), paste-from-clipboard, Join. Preview
appears after resolve; join button with connecting state.

**[M]** Full-width card, large code field, paste button, big Join.

**States:** empty, invalid code (inline), resolving, preview, locked (waiting
to be admitted), full, joining, joined → room. **A11y:** code field
`mono`, input purpose labelled, errors announced.

---

## 6 & 7. Main Watch-Party Room + Player  ← most important
**Purpose:** cinematic shared viewing. Video is the hero; people are the wings.
See detailed wireframes below.

### Desktop `[D]` (≥1024)
```
┌───────────────────────────────────────────────────────────────────────────┐
│ ◐ Watchto   Friday Noir   ● Live              [Invite] [People] [Chat] [⚙] │  top context (auto-hide)
├───────────────────────────────────────────────────────┬───────────────────┤
│                                                        │  LIVE CHAT        │
│                                                        │  ─────────────    │
│                 ██████ VIDEO (16:9) ██████             │  Aarav  hey!      │
│                 ████ ambient light ████                │  Meera  start!!   │
│                 ████████████████████████               │  ● typing…        │
│                                                        │                   │
│         ▶  ─────●────────────  12:04 / 2:14:10         │  ┌─────────────┐  │
│         [⏮][⏭]  🔊  CC  PiP  ⤢  ● In sync  [host]      │  │ Message…  ➤ │  │
│                     (floating glass controls)          │  └─────────────┘  │
├───────────────────────────────────────────────────────┴───────────────────┤
│  Aarav(host) · Meera · Sam · Chris   🎙2 talking   [🎙 mic] [🎧] [People▸]   │  presence strip (auto-hide)
└───────────────────────────────────────────────────────────────────────────┘
```
- Video centered, letterboxed on `bgPlayer`; ambient light behind the frame.
- Right **Chat panel** docks at 360 when open; video re-centers and shrinks
  (keeps ≥16:9 and ≥55% width). People panel can replace or stack on ≥1440.
- **Floating control bar** over a bottom scrim: play/pause, skip, seek,
  time, volume, CC, PiP, sync badge, host-locked state, settings, theatre.
- **Presence strip** bottom: avatars w/ speaking rings, "2 talking", local mic,
  deafen, People toggle.
- **Chrome auto-hides** after 3s idle; pointer/key reveals (`cinematic` 420).
- **Host controls**: full transport; **non-host**: transport locked with tooltip.

### Mobile `[M]`
Portrait:
```
┌───────────────────────────┐
│ ‹  Friday Noir    ● Live  │  slim top bar
│ ┌───────────────────────┐ │
│ │      VIDEO 16:9       │ │
│ │  ▶ ──●────  12:04     │ │  compact controls
│ └───────────────────────┘ │
│ Aarav host · 4 watching   │  context strip + Invite
│  ┌──────┬──────┬──────┐   │
│  │ Chat │People│Voice │   │  tabs
│  └──────┴──────┴──────┘   │
│  chat list / sheet content│
│  [ Message…          ➤ ]  │  composer above gesture bar
└───────────────────────────┘
```
- Video pinned top; controls compress to a pill row; full transport via tap.
- **Chat/People/Voice** are tabs; tapping opens a **draggable bottom sheet**
  (snap 55/90) so video stays partly visible; sheet has drag handle.
- Landscape → **cinematic theatre**: fullscreen video, chrome overlay, swipe
  from right edge for chat sheet.
- Persistent mic FAB bottom-right; deafen in Voice tab.

### Room states (both)
- **Lobby** (pre-play): poster + "Waiting for host to start", guest list,
  copy link, host "Start".
- **Connecting overlay**: dim poster + ring + "Joining → Syncing → Ready".
- **Buffering**: SyncBadge "Buffering 64%".
- **Host paused**: frozen frame + "Host paused" chip; play resumes together.
- **Out of sync**: amber badge, auto-fix, toast on recovery.
- **Source error**: "This video can't be played here." + host [Change video].
- **Reconnecting**: slim top banner, auto-resume; **Offline** overlay.

### Interactions
- Copy link → icon→check + toast "Invite copied".
- Emoji reaction burst overlays video (light, auto-clear).
- Chat message → optimistic send, delivered tick.
- Speaking → avatar ring animates; volume per person in People.
- Attempt control as non-host → toast "Only the host can control playback".
- Esc: close panel → leave immersive → exit confirm (host with active party).

### A11y
- Player controls are buttons with labels + states; seekbar is a slider with
  `value` semantics and keyboard arrows.
- Live regions for chat + connection status.
- Captions control always present; contrast guaranteed by scrim.
- Reduced motion: disable ambient drift, emoji bursts, breathing rings.

---

## 8. Participant List & Actions
**[D]** Docked panel (360–400) `GlassRegular`, grouped: Host / Watching / Voice.
Row = avatar(+ring,crown) + name(+You) + status icons + overflow menu.
Header: count, "Mute all" (host), search. Pending joiners (locked) at top with
Admit/Deny. **[M]** Bottom-sheet list; row tap → action sheet.

**Actions:** Mute, Make host (with confirm), Remove (confirm), View profile,
Message. Non-host sees read-only list (no moderation).

---

## 9. Live Text Chat
**[D]** Right dock panel: header (Live chat · N · slow-mode chip), scroll,
composer. Messages: avatar+name+time+text; own = right accentSoft pill; system
events centered caption with hairlines; date dividers; typing indicator; jump
pill. **[M]** Chat tab + sheet; composer pinned above keyboard; send button.

**States:** empty ("Say hi 👋"), loading skeleton, sending (optimistic),
failed (retry), slow-mode cooldown (countdown), muted-by-host (input disabled
with reason). **A11y:** new messages announced politely; bypass option exists.

---

## 10. Voice Controls & States
**[D]** In People panel: per-person mic/deafen icons + speaking rings; a slim
VoiceBar (local mic toggle, deafen, output volume, device picker on Windows).
**[M]** Voice tab/sheet: participant tiles with speaking rings, local mic FAB on
player, deafen in sheet. Mic permission prompt with inline explainer + settings.

**States:** connecting (amber), live (teal), muted (red mic-off), deafened
(grey), reconnecting (amber), device-lost (toast + fallback). No call-grid.

---

## 11. Room Settings & Host Permissions
**[D]** Modal dialog or right sheet `GlassThick` with sections: Room (name,
privacy, lock, allow voice), Playback (sync tolerance, everyone-can-pause
toggle — deferred), Participants (mute all, slow mode), Danger (End room).
Non-host sees read-only "Room info". **[M]** Full-height sheet.

**Interactions:** toggles apply live with toast; destructive actions confirm.
**A11y:** grouped fieldsets, toggle on/off text, focus trap in dialog.

---

## 12. User Profile & Preferences
**[D]** Two-pane: left profile summary (avatar, name, member since), right
settings list: Appearance (theme dark/light/system, reduced motion), Playback
(default quality, autoplay, sync tolerance), Audio/Video (devices, PTT),
Notifications. **[M]** List → detail pages.

**States:** saved (toast), unsaved changes (sticky save), validation.
**A11y:** system theme option; reduced-motion honoured app-wide.

---

## 13. Search / Video Discovery
**[D]** Search bar top; results: Videos (grid) + Public rooms (list) tabs; filters
(title chips: Live, Movies, Music, Gaming). Type-ahead suggestions. **[M]**
Search field expands; results list; filter chips horizontal scroll.

**States:** idle (trending), typing (suggestions), loading (skeletons),
results, empty ("No results for …"), error. **A11y:** search role, results
count announced, keyboard list nav on desktop.

---

## 14. Connection & Reconnection States
Global, overlay/banner components used across room + app:
- **Connecting** full overlay (first join).
- **Reconnecting** top banner + attempt count; video pauses; auto-resume.
- **Offline** overlay with Reconnect + "Watch alone" fallback.
- **Back in sync** teal toast, auto-dismiss.
Documented as reusable `ConnectionBanner` / `ConnectingOverlay` widgets.

---

## 15. Error & Empty States
- **Empty** variants: no rooms, empty chat, no results, nobody else yet
  ("You're first here — invite a friend"), no history.
- **Error** variants: room not found / ended, room full, video unavailable,
  mic denied, network error, generic recoverable.
Each: specific cause + recovery action(s); never a dead-end; never only an icon.
