# Interaction States & Feedback

Every interactive element defines these states; every async action defines
loading/success/failure. This is the checklist engineers and reviewers use.

## 1. Component state matrix

| Component | Default | Hover (desktop) | Focus | Pressed | Disabled | Loading |
|---|---|---|---|---|---|---|
| Primary button | ember gradient | +4% light, e3 | ring | scale .97 | 40% opacity | spinner, width kept |
| Secondary button | glass | +fill 2% | ring | scale .97 | 40% | spinner |
| Ghost button | transparent | accentSoft 50% | ring | tint | 40% | spinner |
| Danger button | danger tint | 20% tint | ring | scale .97 | 40% | spinner |
| Icon button | glass circle | glassThick | ring | scale .94 | textDisabled | — |
| Text field | hairline | borderStrong | borderFocus+ring | — | 40% | — |
| Search field | glass-thin pill | borderStrong | ring | — | — | trailing spinner |
| Segmented control | track glass | item hover tint | ring | — | 40% | — |
| Toggle/switch | track grey | — | ring | thumb spring | 40% | — |
| Nav rail item | muted | glass-thin pill | ring | — | — | — |
| Tab | muted | tint | ring | — | — | — |
| List row | transparent | row tint | ring | tint | 40% | — |
| Room/Video card | raised | lift e2 + play overlay | ring | scale .99 | — | skeleton |
| Avatar (interactive) | static ring | ring brighten | ring | — | — | — |
| Seek bar | track+thumb | thumb 14→18 | ring on thumb | drag | — | buffering pulse |
| Chat send | ember icon | brighten | ring | scale | disabled when empty | — |
| Copy invite | copy icon | tint | ring | → check | — | — |

## 2. Feedback rules
- **Press feedback is immediate** (≤90ms): scale/opacity; never wait on network.
- **Optimistic UI** for chat send, mute toggle, copy link; reconcile or revert on
  failure with a specific toast.
- **Loading keeps layout stable**: replace label with spinner of equal width; use
  skeletons for content loads, spinners only for inline <1s actions.
- **Success**: lightweight toast (4s, undo where relevant). No success modals.
- **Errors**: inline, cause + fix + retry; destructive errors name consequence.
- **Destructive actions** (leave party as host, end room, remove member, transfer
  host): confirm dialog with clear primary/danger verbs.

## 3. Motion feedback (see design-system §6)
- Hover: 140ms fill/border. Focus: instant ring. Press: 90ms scale.
- Panel/sheet: 280ms glide. Player enter: 420ms. Toast: slide+fade 200ms.
- Play/pause icon cross-fade 140ms; copy icon morph 140ms.
- Speaking ring 1.4s breathing; sync badge pulse on re-sync.
- All collapse to instant under reduced motion.

## 4. Connection & sync feedback (room)
| Event | Visual | Live region announcement |
|---|---|---|
| Join in progress | Connecting overlay: Auth→Syncing→Ready | "Joining room" |
| Reconnecting | slim amber banner "Reconnecting… (n)" | "Reconnecting" |
| Back online | teal toast "Back in sync" | "You're back in sync" |
| Drift correcting | amber SyncBadge "Syncing…" | "Adjusting sync" |
| Buffering (peer) | tiny ring on avatar + "buffering" | (not announced) |
| Source error | player error surface + actions | "Video unavailable" |
| Host paused | chip "Host paused" | "Host paused playback" |

## 5. Empty / loading / error per surface
- Home, Discover, Chat, People, Search each ship skeleton + empty + error variants
  (see screens.md §15). Empty states always include one primary next action.

## 6. Haptics (Android)
- Light haptic on: mic toggle, copy link, send message, reaction; none on scroll.
- Never haptic on error (avoid startling); use visual + audible-neutral cues.
