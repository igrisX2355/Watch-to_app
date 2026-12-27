# Watchto — Design V2 · "Ember Glass"

**Same scene, same moment — now in frosted amber.**
This is the second design pass for Watchto. It keeps the **Ember Night** identity
from `DESIGN.md` (warm, cinematic, dark-first, ember accent, teal reserved for
signals) and pushes it hard toward a *liquid-glass, artwork-driven* feel inspired
by **[TeamBitChord/BitChord](https://github.com/TeamBitChord/BitChord)** — an
"aesthetic" YouTube Music client built on frosted Haze surfaces, floating pill
navigation, tight SF-style type, and colour pulled straight out of the cover art.

`DESIGN.md` remains the canonical component/token reference. **This file is the
direction delta**: what we keep, what we sharpen, and the three new product
features now implemented in code:

1. **Player settings menu** — playback speed, quality, captions, loop, volume, stats.
2. **Persistent rooms** — a room you join stays on the server for 15 minutes after
   the last person leaves, then is destroyed.
3. **In-room browse & play** — search the catalog (or paste a link) and switch the
   video *without ever leaving the room*, with a search entry pinned at the top.

---

## 0. What changed since V1

| Area | V1 (Ember Night) | V2 (Ember Glass) |
|---|---|---|
| Glass | 3 tiers, plain blur | **Liquid glass**: warmer fill, top-lit rim, floating islands instead of full-bleed bars |
| Type | Inter, 12–56 | **Tighter, heavier optical scale** (SF-Pro-like), size-tuned tracking |
| Backdrop | static ember glow | **Artwork-driven mesh** — the room breathes the poster's own colours |
| Nav | edge rail / bottom bar | **Floating pills** that hover over content |
| Player | host transport only | **Player settings sheet** (speed/quality/captions/loop/volume/stats) + speed chip |
| Rooms | ephemeral | **15-minute persistent, self-reaping rooms** with live countdown |
| Browsing | leave room to discover | **In-room command-palette search & play** (⌘K) |
| Accent use | ember + teal | ember + teal, **monochrome restraint**; colour earned, not sprayed |

---

## 1. Principles (refined)

1. **The screen is the star.** Chrome floats, recedes, and hides. The video and its
   ambient colour own the frame.
2. **Warm, not neon.** Ember amber is the soul; teal only ever means *signal /
   live / sync*. Nothing glows "gamer".
3. **Motion settles, it never springs.** 90–420ms, emphasized easing, always
   honour OS reduce-motion (falls back to solid surfaces + no drift).
4. **Presence without noise.** You always know who's here and whether you're in
   sync — through a badge and a strip, never a call grid.
5. **The room remembers you.** Leaving a room is not erasing it. It waits, quietly,
   for fifteen minutes.
6. **One surface can do two jobs.** Browsing and watching are not separate worlds;
   search lives *on top of* the room.

---

## 2. BitChord reference — what we steal, what we skip

BitChord is the aesthetic north star. We borrow its *feel* and adapt it to a warm
watch-party context.

**Borrow (adapted to ember):**
- **Liquid glass surfaces** with a bright top rim and soft drop — floating nav,
  floating top bar, floating player controls, floating sheets.
- **Floating pill navigation** — a travelling selected pill rather than a boxed rail.
- **Artwork-driven mesh backdrop** — the poster's palette averaged into drifting
  blobs behind the stage (`MeshGlow`), a warm cousin of BitChord's `ArtworkMeshBackdrop`.
- **Tight, heavy, size-tuned typography** — display weights draw one step heavier;
  large sizes track negative, small sizes track positive.
- **Monochrome restraint** — black/white/near-black do the work; a single accent is
  placed like a highlight pen.
- **Expressive player sheet** — settings animate up as a soft island, not a hard modal.
- **"Liquid glass" is a feature, gated by performance** — degrade gracefully.

**Skip / do differently:**
- BitChord's pure-black `#000` canvas → Watchto keeps its warmer near-black
  (`#08090B`–`#121519`) so long-form video never feels like a void.
- BitChord's Apple-red accent → Watchto keeps **Ember** (`#FF8A3D`) + teal signals.
- BitChord's music-first single-column player → Watchto is **video-first** with a
  side dock (desktop) / bottom-sheet tabs (mobile).

---

## 3. Design language updates

### 3.1 Colour — "Ember Glass"
Tokens stay in `lib/theme/tokens.dart`. V2 adds *usage rules*, not new base hues.

| Role | Dark | Light | Use |
|---|---|---|---|
| Canvas | `#08090B` | `#F4F1EC` | page base |
| Base / Raised / Overlay | `#0B0D10` / `#121519` / `#16191F` | `#FAF8F4` / `#FFFFFF` / `#FFFFFF` | panels, sheets |
| Ember | `#FF8A3D` (strong `#FFB25B`) | `#A8480F` | primary accent, active, speed chip |
| Signal · sync | `#58E0B0` | — | in-sync, speaking, LIVE |
| Signal · warning | `#FFC24B` | — | buffering, **room-closing countdown** |
| Signal · danger | `#FF6B6B` | `#B43535` | destructive, mute |

**Mesh rule.** Every media surface carries its own glow. `posterPalette(seed)`
(in `lib/widgets/misc.dart`) returns three poster colours; `MeshGlow` turns them
into slow drifting radial blobs behind the player. No poster → falls back to a
neutral ember wash. Contrast of text over mesh is protected by a bottom scrim.

**Restraint rule.** At most **two** accent instances visible per screen region.
Ember for "act here". Teal for "state here". Never both competing on one control.

### 3.2 Type — tighter, heavier
`lib/theme/text_styles.dart`. Move to an SF-Pro-style optical scale:

- Display `56 / 700 / -1.5` · Display `44 / 700 / -1.0` · H1 `32 / 700 / -0.6`
- H2 `26 / 600 / -0.4` · H3 `21 / 600 / -0.2` · Title `18 / 600 / 0`
- BodyL `16 / 400` · Body `14 / 400` · Label `13 / 600 / +0.1`
- Caption `12 / 500 / +0.2` · Overline `11 / 700 / +1.4`
- **Mono** `13 / 600` with **tabular figures** — every timer/clock/position.

Rule: display weights *render one cut heavier* than named; small text opens its
tracking, large text closes it (measured against Apple Music / BitChord).

### 3.3 Glass — liquid, three tiers
`lib/widgets/glass_surface.dart` (existing tiers) + new **rim highlight** recipe:

```
fill        = glass tier colour (thin 5% / regular 7% / thick 10% white)
backdrop    = blur 12 / 20 / 26   (skipped under reduce-motion → 94% raised solid)
rim         = 1px top-left gradient (white 22% → transparent)  ← NEW
shadow      = e2 soft; hover → e3
radius      = 20–32; pills 999
```

**Floating rule (V2):** primary chrome (top bar controls, player controls, search
pill, bottom nav) is an *island* with margin + full radius, not a full-width bar
that touches edges. Content can scroll *under* it.

### 3.4 Radii · Spacing · Elevation · Motion
- Radii `8 / 12 / 16 / 20 / 26 / 32 / pill` (unchanged).
- Spacing 4pt scale `2–96` (unchanged).
- Elevation `e1 / e2 / e3` (unchanged) + **accent halo** for the focused player:
  `ember@18% blur 40 spread -8`.
- Motion: instant `90`, fast `140`, base `200`, gentle `280`, cinematic `420`.
  Curves: `standard = cubic(.2,0,0,1)`, `emphasized = cubic(.05,.7,.1,1)`.

---

## 4. Feature spec — Player settings menu

> *"add player features, playback speed, quality etc on settings menu."*

**Entry points:** the gear on the desktop player controls, the `tune` icon in the
mobile header/controls, or the "Player settings" item in the room overflow menu.
Implemented in `lib/widgets/player_settings_sheet.dart` → `showPlayerSettings()`
(a soft island bottom sheet, max width 520).

**Layout**

```
┌───────────────────────────────────────────────┐
│  ⚙  Player                         (host line) ✕ │
│                                                 │
│  PLAYBACK SPEED                                 │
│  (0.5×)(0.75×)(1×)(1.25×)(1.5×)(1.75×)(2×)       │  ← host only; others see 40% + lock hint
│                                                 │
│  QUALITY                                        │
│  (Auto)(1080p)(720p)(480p)(360p)(240p)          │  ← per-viewer
│                                                 │
│  EXPERIENCE                                     │
│  Captions                             [switch]  │  ← per-viewer
│  Loop video                           [switch]  │  ← host only
│  🔊 ────────────●────── 100%                     │  ← volume slider, per-viewer
│  › Stats for nerds                              │  ← collapsible
│     Resolution  Auto · 1080p                     │
│     Codec       VP9 · Opus                       │
│     Sync        Host-authoritative · ±250ms      │
│     Position    724s · 1.5×                      │
└───────────────────────────────────────────────┘
```

**Authority model** (host-authoritative playback, per `DESIGN.md`):
- **Shared** (affects everyone → host only): playback speed, loop. Non-hosts see
  the values **locked** with the hint *"Only the host can change the speed — everyone
  stays in sync."*
- **Personal** (per viewer): quality, captions, volume. Everyone can change these.
- Changing speed changes `Room.rate`; the speed chip on the transport updates live.

**Data (already in code):**
- `Room.rate` (double), `Room.quality` (String), `Room.captionsOn`, `Room.loopEnabled`,
  `Room.volume` (0–1).
- Presets: `kPlaybackSpeeds = [0.5,0.75,1,1.25,1.5,1.75,2]`, `kVideoQualities = [Auto,1080p,720p,480p,360p,240p]`.
- `AppState`: `setPlaybackRate`, `setQuality`, `toggleCaptions`, `toggleLoop`, `setPlayerVolume`.

**Transport speed chip.** A live pill on the player controls (`speed ×`) shows the
current rate; tapping opens this sheet. Dim by default, ember-tinted when ≠ 1×.

---

## 5. Feature spec — Persistent rooms (15-minute grace)

> *"once you joined, that room shall display in main server even if no guests
> present for 15 min max else destroy."*

Leaving a room no longer deletes it. It becomes **dormant**, remains listed on the
server (Home → "Your rooms", "Live now", Discovery → "Live rooms"), and shows a
live **"Closes in mm:ss"** countdown. After 15 minutes with nobody inside, it is
**reaped** (removed everywhere).

**State machine**

```
        join / open                     leave (explicit)
  ┌──────────────┐   openRoom()   ┌──────────────┐   leaveRoom()   ┌──────────────┐
  │   OFFLINE    │ ─────────────► │   OCCUPIED   │ ──────────────► │   DORMANT    │
  └──────────────┘                │ emptySince=∅ │                 │ emptySince=now│
                                  └──────────────┘                 └──────┬───────┘
                                         ▲                               │ now-since ≥ 15m
                                         │  re-join (openRoom clears)    ▼
                                         └────────────────────────  ┌──────────────┐
                                                                     │  DESTROYED   │
                                                                     │ (reaped)     │
                                                                     └──────────────┘
```

**Model (`lib/models/models.dart`):**
- `Room.gracePeriod = Duration(minutes: 15)`.
- `Room.joined` — this client has joined/hosted (server visibility).
- `Room.emptySince` (DateTime?) — set on leave, cleared on re-join.
- `Room.isDormant` → `emptySince != null`.
- `Room.timeToClose` — remaining, clamped ≥ 0; `Room.closingFraction` — 1→0 progress.

**Controller (`lib/state/app_state.dart`):**
- `openRoom()` → `joined = true`, `emptySince = null`, `_ensureListed()`, stop reaper.
- `leaveRoom()` → `emptySince = now`, `playing = false`, keep listed, start reaper,
  then `activeRoom = null` (so *leaving* is the only way out).
- `_reap()` (1s timer while any dormant) → remove rooms past grace, tick UI so the
  countdown stays live, self-stop when nothing is dormant.
- Reaper + playback ticker are cancelled on `signOut`/`dispose`.

**Surfaces:**
- **Room card** (`lib/widgets/cards.dart`): dormant rooms swap the `LIVE/PAUSED`
  badge for an amber **timer badge `mm:ss`**, add a thin **grace progress bar** at
  the poster's base, and change the meta line to *"Closes in mm:ss"*.
- **Home** (`lib/screens/home_screen.dart`): under "Your rooms", a one-line note —
  *"Rooms stay on the server for up to 15 min after everyone leaves."*

**Copy:** `Closes in 14:59` · `Still on the server` · `Rejoin before it closes`.

---

## 6. Feature spec — In-room browse & play

> *"when you join the room, at top, give option to search and play directly from
> there… you still can explore and search videos and play while inside room,
> until user explicitly leaves."*

Browsing and watching are unified. The room's top bar carries a **Search & play**
pill (`⌘K`). Opening it summons a command-palette island pinned near the top.

**Entry points**
- Desktop top bar **Search & play** pill (`⌘K`).
- Mobile: full-width **"Search & play in this room"** bar under the header.
- Keyboard: **Ctrl/⌘ + K** (`CallbackShortcuts` at the room root).
- Overflow menu → "Search & play".

**Overlay** (`lib/widgets/room_search_sheet.dart` → `showRoomSearch()`):
a top-anchored glass island, `maxWidth 620`, with:

```
┌───────────────────────────────────────────────┐
│  🔍  Search videos to play in this room  [esc] │
│  ⓘ You can browse freely — the host picks.      │  ← shown to non-hosts
│  🔗 Paste a YouTube link              [  Play ] │
│ ─────────────────────────────────────────────  │
│  ▸ poster  Title                channel · 1:12  ▶ │
│  ▸ poster  Title                channel · 2:04  ▶ │
│  …                                              │
└───────────────────────────────────────────────┘
```

**Behaviour**
- Search uses RustyPipe for discovery when available, with a bundled demo
  catalog fallback. The backend provides metadata, not media streams.
- **Play now** replaces the current video and starts its simulated timeline
  from zero without leaving the room.
- **Paste link** → `AppState.parseVideo()` → same `changeVideo`.
- **Non-host** tapping play → inline lock toast: *"Only the host can switch the
  video."* They can still browse.
- Escape / tap-outside closes; focus returns to the room.

### 6.1 Mock playback and queue

- The stage shows artwork and a **Mock playback** label. The host can play,
  pause, resume, seek, and change speed; no audio or video is streamed.
- Each search result has a three-dot menu for **Play now**, **Play next**, and
  **Add to queue**. Guests can browse but cannot change shared playback.
- The room header's **Queue** button opens **Up next**. The host can skip,
  select, or remove an item. At the end, the current video loops if enabled;
  otherwise the queue advances, or playback stops if the queue is empty.

---

## 7. Watch room — layout (desktop + mobile)

### 7.1 Desktop (≥1024)

```
┌──────────────────────────────────────────────────────────────────────┐
│ (←) Friday Noir  ● LIVE                       [🔍 Search & play ⌘K] [Invite] [ppl][chat][fs][⋯] │  ← floating glass top bar
│      Now playing · Blade Runner 2049                                  │
├───────────────────────────────────────────────┬──────────────────────┤
│                                               │  People / Chat dock  │
│            ╭───────────────────────────╮       │  ┌────────────────┐  │
│            │  poster + ember halo       │       │  │ host · people  │  │
│            │  [in-sync]       code chip │       │  │ chat bubbles   │  │
│            │        ▶ / ⏸              │       │  └────────────────┘  │
│            │  ──●────── 0:00 / 2:44     │       │                      │
│            │  ⏮10 ▶ 10  0:00/2:44  [1×][cc][⧉][⚙] │                     │
│            ╰───────────────────────────╯       │                      │
│  (mesh glow bleeds into the letterbox gutters) │                      │
│  ◍◍◍ +2   two talking…        [mic][deafen][people]                    │  ← presence strip
└───────────────────────────────────────────────┴──────────────────────┘
```

- Player is a rounded island with **ember halo** + **mesh glow** in the letterbox.
- Floating controls: **speed chip** `1×`, captions toggle, PiP, **⚙ player settings**.
- Host chip floats top-left for non-hosts; code chip top-right (tap to copy).

### 7.2 Mobile (<1024)

```
┌───────────────────────────┐
│ (←) Friday Noir  [link][tune] │
│ 🔍 Search & play in this room → │   ← the top search entry
│ ┌───────────────────────┐ │
│ │  poster + [sync]      │ │
│ │        ▶              │ │
│ │  ──●── 0:00 / 2:44     │ │
│ │  0:00 / 2:44  1× [cc][tune] │
│ └───────────────────────┘ │
│  ● hosting · 5 here   [mic] │
│ ┌─Chat─┬─People─┬─Voice─┐  │   ← segmented tabs (unchanged labels)
│ │      panel          │  │
│ └─────────────────────┘  │
└───────────────────────────┘
```

Mobile keeps the **Chat / People / Voice** tabs (labels are contractual — tests
assert them). Player settings reached via the `tune` icon.

---

## 8. Component specs & states

| Component | File | States |
|---|---|---|
| **Search pill** | `room_screen.dart` `_searchPill` | rest (glass) · hover (border-strong) · compact (icon only) |
| **Speed chip** | `room_screen.dart` `_speedChip` | 1× (subtle) · ≠1× (ember tint) · tap → sheet |
| **Player settings sheet** | `widgets/player_settings_sheet.dart` | host (editable) · viewer (speed/loop locked) · stats collapsed/expanded |
| **Room search overlay** | `widgets/room_search_sheet.dart` | loading · empty · results · pasting-link · non-host hint |
| **Closing badge + bar** | `widgets/cards.dart` `_closingBadge` | dormant only: amber `mm:ss` + progress |
| **Mesh glow** | `widgets/mesh_glow.dart` | animated drift · static (reduce-motion) |
| **Room card** | `widgets/cards.dart` | hover lift · LIVE/PAUSED · dormant (closing) |

**Feedback:** toasts via `showWtToast` (pill, bottom center, 2.4s, auto-dismiss).

---

## 9. Token delta (V2)

Append to `lib/theme/tokens.dart` only if a primitive is genuinely reusable —
otherwise keep values local. V2 adds **no new base hues**, but standardises:

```dart
// usage constants (already surfaced in models.dart)
const gracePeriod      = Duration(minutes: 15);
const kPlaybackSpeeds  = [0.5,0.75,1.0,1.25,1.5,1.75,2.0];
const kVideoQualities  = ['Auto','1080p','720p','480p','360p','240p'];

// new elevation recipe
ePlayerHalo(ember) => BoxShadow(color: ember.withAlpha(.18), blur: 40, spread: -8, dy: 12);
```

---

## 10. Implementation map (shipped in this pass)

| File | Change |
|---|---|
| `lib/models/models.dart` | `Room` gained `quality/captionsOn/loopEnabled/volume/joined/emptySince`, `gracePeriod`, `timeToClose`, `closingFraction`; mutable `video`; `kPlaybackSpeeds`, `kVideoQualities`. |
| `lib/state/app_state.dart` | Mock timeline, queue controls, search fallback, join/leave persistence, reaper timer. |
| `lib/services/mock_service.dart` | `catalog()`, `searchVideos(query)`. |
| `lib/widgets/player_settings_sheet.dart` | **new** — player settings island. |
| `lib/widgets/room_search_sheet.dart` | In-room search palette with per-result queue actions. |
| `lib/widgets/room_queue_sheet.dart` | Up-next list and host queue controls. |
| `lib/widgets/fluid_switcher.dart` | Reduced-motion-aware crossfade and rise for panel changes. |
| `backend/src/main.rs` | Optional RustyPipe discovery and video metadata endpoints. |
| `lib/widgets/mesh_glow.dart` | **new** — artwork-driven ambient. |
| `lib/widgets/misc.dart` | `posterPalette(seed)` shared by poster + mesh. |
| `lib/screens/app_shell.dart` | **Floating glass nav** — desktop rail island + mobile pill bar with travelling selection, ember create FAB, glass treatment. |
| `lib/screens/room_screen.dart` | Floating top bar + search pill + overflow; speed chip; mesh stage; ⌘K shortcut; mobile search bar; settings→player. |
| `lib/widgets/cards.dart` | Dormant "closes in" badge + grace progress; meta line. |
| `lib/screens/home_screen.dart` | Persistence note under "Your rooms". |
| `lib/screens/profile_screen.dart` | Default speed & quality in Playback settings. |
| `test/room_lifecycle_test.dart` | **new** — player controls, in-room switching, persistence grace. |

---

## 11. Accessibility & performance

- **Reduce motion** → mesh glow static, sheet/card transitions instant, glass
  falls back to 94% raised solid (never a blur).
- **Contrast** → all text over mesh sits on a bottom scrim; ember-on-dark and
  amber-on-light meet AA (mirrors `docs/accessibility.md`).
- **Keyboard** → `⌘K` / `Ctrl+K` opens search; `esc` closes overlays; transport
  controls are focusable buttons.
- **Screen reader** → search overlay and sheets are modal dialogs; sync badge
  announces state; closing badge announces *"Room closes in mm:ss"*.
- **Performance** → mesh uses 3 blurred radial blobs (no per-pixel sampling);
  reaper ticks 1s only while a dormant room exists and self-stops; glass blur is
  the most expensive op and is gated by reduce-motion.

---

## 12. Open questions / next

- **Grace period UX on mobile background:** should a dormant room you own ping/notify
  before it's reaped? (Candidate: 2-min-left toast.)
- **Quality is per-viewer in the model but the demo has one source.** When the Rust
  backend lands, map `Room.quality` to per-viewer rendition selection; speed stays
  host-authoritative.
- **Persist dormant rooms across app restarts** (currently in-memory) — needs the
  backend or local store.

---

*This document is the design source of truth for the V2 pass. `DESIGN.md` remains the
token/component reference; `docs/*` remain the research + IA archive. Where they
disagree with this file, **this file wins for the room, player, and persistence
surfaces.***
