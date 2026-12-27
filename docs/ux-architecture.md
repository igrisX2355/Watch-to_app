# UX Architecture

## 1. Roles

| Role | Can do | Cannot do |
|---|---|---|
| Guest | Join by link/code, watch, text + voice chat, pick display name | Create rooms, keep history, manage participants |
| Member | Everything a guest + create/join rooms, history, profile/preferences | Host-only room controls |
| Host | Full room authority: play/pause/seek, lock room, admit/remove, mute-all, transfer host, end room, settings | — (may transfer to another) |

Role is a property of the room, not the account: the same user can be host in
room A and participant in room B.

## 2. Information architecture

```
Watchto
├─ Pre-auth
│  ├─ Welcome / onboarding
│  ├─ Sign in  ── Sign up
│  └─ Continue as guest (name only)
└─ Authenticated shell
   ├─ Home  (continue watching · your rooms · live now)
   ├─ Discover (search movies/videos, trending rooms)
   ├─ Create room
   ├─ Join room (link / code)
   ├─ Room  ──▶ Watch (player)  · Participants · Chat · Voice
   │           └─ Room settings (host) / Room info (everyone)
   └─ Profile & Preferences
        ├─ Profile (name, avatar, presence)
        ├─ Playback (quality, autoplay, sync tolerance)
        ├─ Audio & video (mic, camera, output device)
        ├─ Appearance (theme: dark/light/system, reduced motion)
        └─ Notifications
```

## 3. Navigation model

### Desktop (Windows, ≥ 1024 dp)
- **Persistent left rail** (72 dp) with icon + label destinations: Home,
  Discover, Create, Profile. A brand mark sits at the top; room presence
  indicator at the bottom.
- **Top context bar** (64 dp) inside content: page title on the left, global
  search + primary action on the right.
- **Room is immersive**: the rail collapses and chrome auto-hides after 3 s of
  inactivity; moving the pointer or pressing a key reveals it. Panels (chat /
  participants / voice) dock on the right and can be toggled; the video
  re-centers gracefully when they close.
- Keyboard: `Space` play/pause (host), `←/→` seek 5s, `M` mute, `C` chat,
  `P` participants, `Esc` leave immersive / close panel.

### Mobile (Android, < 1024 dp)
- **Bottom navigation** with 4 destinations + a raised center **Create**
  action: Home, Discover, (Create), Rooms, Profile.
- **Room is full-bleed landscape or portrait**: video pinned to the top (16:9),
  a thin context strip beneath it, then tabs for Chat / People / Voice.
  Chat and People open as **draggable bottom sheets** at ~70% height so the
  video stays visible. Portrait uses the area below the player; landscape uses
  a right-edge overlay sheet.
- Safe areas respected (notch, status bar, gesture bar). Touch targets ≥ 48 dp.

### Navigation state rules
- Deep links (`watchto.app/r/CODE`) always resolve to Join → Room.
- Leaving a room always confirms if you are the host with an active party.
- Back within the room first dismisses the open panel/sheet, then exits.

## 4. Key journeys (summary; diagrams in `user-flows.md`)

1. **First-run guest via invite** — open link → preview room ("Aarav invited
   you to *Blade Runner 2049*") → pick a name → join → watch.
2. **Member creates a party** — Home → Create → paste YouTube URL → set room
   name/privacy → Create → share link → lobby → play.
3. **Solo discovery** — Discover → search → open a live public room or start
   your own from a video.
4. **Host moderates** — in-call → participants panel → mute/remove/admit,
   lock room, transfer host, end party.
5. **Reconnect** — connection drops → non-blocking banner → auto-retry with
   backoff → resume at host timestamp → toast "Back in sync".

## 5. Global states (every screen must define these)

| State | Treatment |
|---|---|
| **Empty** | Calm illustration/mark + one clear primary action + short helper line. Never a sad-face error icon. |
| **Loading** | Shape-matched skeletons with a soft shimmer, not spinners, for content. Spinners only for <1 s inline actions. |
| **Connecting** | Player surface shows a dimmed poster + centered ring with "Joining the room…" and step label (Authenticating → Syncing → Ready). |
| **Reconnecting** | Slim top banner "Reconnecting… attempt 2" + keeps last frame; playback pauses locally, resumes together on reconnect. |
| **Disconnected** | Full overlay on the player: "You're offline" + Reconnect + "Watch alone" fallback. |
| **Error** | Inline, specific, recoverable: what failed, why (short), Retry. Destructive errors name the consequence. |
| **Success** | Lightweight toast/snackbar with an undo affordance where relevant. Never a modal for success. |

## 6. Responsive behaviour (breakpoints)

| Token | Range | Layout |
|---|---|---|
| `compact` | < 600 dp | 1 column, bottom nav, sheets |
| `medium` | 600–1023 dp | 1–2 column, bottom nav or compact rail, sheets/overlay panels |
| `expanded` | 1024–1439 dp | left rail + content, docked right panel, video + chat |
| `large` | ≥ 1440 dp | wide rail + content, video + two panels (chat + people), theatre gutters |

Video-first rule: at every size the primary video keeps ≥ 16:9 and ≥ 55% of the
content area when a panel is open; panels shrink before the video does.

## 7. Accessibility (WCAG 2.1 AA baseline)

- Contrast: body ≥ 4.5:1, large text ≥ 3:1, UI borders ≥ 3:1 against adjacent
  fill. Glass surfaces always sit on a scrim that guarantees legibility.
- **Not color-only**: sync/voice/host states pair color with icon + text.
- Full keyboard navigation; visible focus ring (2 dp ember, 2 dp offset).
- Screen-reader labels on all icon buttons; live regions for chat and
  connection changes; semantic roles for player controls.
- Motion: all transitions honor `MediaQuery.disableAnimations` /
  reduced-motion; durations collapse to ~1 frame.
- Touch targets ≥ 48 dp; desktop hit areas ≥ 32 dp with padding.
- Captions affordance always reachable from the player control bar.
