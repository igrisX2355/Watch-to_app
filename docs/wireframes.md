# Responsive Wireframes

Low-fidelity layout contracts. `[D]` desktop, `[M]` mobile. Video is always the
hero; social features live in the wings.

## 1. Welcome [D]
```
┌───────────────────────────────────────────────────────────────┐
│  ◐ watchto                                    [Sign in]        │
│                                                                │
│   Same scene,                    ┌─────────────────────────┐  │
│   same moment.                   │   ▶  poster vignette    │  │
│   Watch YouTube together,        │   ──●────  1:24          │  │
│   in perfect sync.               │   (●)(●)(●) 6 watching   │  │
│                                  └─────────────────────────┘  │
│   [ Start a room ]  [ Join ]                                   │
│   ~ Sync exact · Voice built in · Every screen ~              │
└───────────────────────────────────────────────────────────────┘
```
## 1. Welcome [M]
```
┌───────────────┐
│  ◐ watchto    │
│ Same scene,   │
│ same moment.  │
│ ┌───────────┐ │
│ │ ▶ poster  │ │
│ └───────────┘ │
│ [ Start room ]│
│ [ Join       ]│
│ ~ beats ~     │
└───────────────┘
```

## 2. Auth / Guest [D]
```
┌─────────────────────────┬──────────────────────┐
│  ambient brand panel    │  ┌────────────────┐  │
│  "watch together"       │  │ Sign in|Create │  │
│                         │  │ email          │  │
│                         │  │ password       │  │
│                         │  │ [ Continue ]   │  │
│                         │  │ ─── or ───     │  │
│                         │  │ Continue guest │  │
│                         │  │ name ______    │  │
│                         │  └────────────────┘  │
└─────────────────────────┴──────────────────────┘
```

## 3. Home [D]
```
┌──┬──────────────────────────────────────────────────────────────┐
│◐ │ Good evening, Aarav                 [search]      [+ Create]  │
│▣ │ Continue watching                                             │
│⌕ │ ┌───────────────────────────────┐  ┌──────────┐             │
│＋│ │ ▶ Br2049  ──●──── 12:04        │  │ + New    │             │
│◔ │ └───────────────────────────────┘  └──────────┘             │
│  │ Your rooms                                                    │
│  │ [Room card][Room card][Room card]                             │
│  │ Live now                                                      │
│  │ ┌────┐ ┌────┐ ┌────┐ ┌────┐                                  │
│  │ └────┘ └────┘ └────┘ └────┘                                  │
└──┴──────────────────────────────────────────────────────────────┘
```
## 3. Home [M]
```
┌───────────────┐
│ Good evening  │
│ [search]      │
│ Continue      │
│ ┌───────────┐ │
│ │ ▶ 12:04   │ │
│ └───────────┘ │
│ Your rooms →  │
│ Live now      │
│ ┌────┐┌────┐  │
│ └────┘└────┘  │
│ ⌂   ⌕  (＋)  ▤  ◔ │  bottom nav + Create FAB
└───────────────┘
```

## 4. Create Room [D]
```
┌───────────────────────────────────────────────┐
│ Create a room                                  │
│ ┌───────────────────────────┐  ┌────────────┐ │
│ │ 1 Video                    │  │ PREVIEW    │ │
│ │ [paste YouTube URL ______]│  │ ┌────────┐ │ │
│ │ ▸ detected: Br2049 ▶       │  │ │ poster │ │ │
│ │ 2 Room                     │  │ └────────┘ │ │
│ │ name [__________]          │  │ Friday Noir│ │
│ │ privacy [Private|Public]   │  │ (●)(●)      │ │
│ │ lock [ o ] allow voice [●] │  └────────────┘ │
│ └───────────────────────────┘                 │
│                 [Cancel]   [Create room]       │
└───────────────────────────────────────────────┘
```

## 5. Join [D]
```
┌────────────────────────┐        ┌──────────────────────────┐
│ Join a room            │        │ (after code resolves)    │
│ code                   │        │ ┌──────────────────────┐ │
│ [ 9F2K · QM       ]    │  →     │ │ poster · Friday Noir │ │
│ [paste]                │        │ │ host Aarav · 4 here  │ │
│                        │        │ │ name [______]        │ │
│ [ Join ]               │        │ │ [ Join ]             │ │
└────────────────────────┘        └──────────────────────────┘
```

## 6/7. Watch Room [D]  (the core screen)
```
┌───────────────────────────────────────────────────────────┬───────────────┐
│ ◐ Friday Noir   ● Live            [Invite] [People] [Chat]│ LIVE CHAT     │
│                                                           │ ──────────    │
│              ┌───────────────────────────────┐            │ Aarav  hey    │
│              │        ▶  16:9 VIDEO          │            │ Meera  start! │
│              │      (ambient light)          │            │ Sam joined…   │
│              └───────────────────────────────┘            │               │
│      ▶  ─────────●────────────  12:04 / 2:44:00           │ ● typing…     │
│      ⏮ ⏭  🔊 CC PiP  ● In sync  [Host]  ⤢                 │ ┌───────────┐ │
│                                                           │ │ Message ➤ │ │
│  (●)Aarav (●)Meera ( )Sam  🎙2 talking  [mic][🎧][People] │ └───────────┘ │
└───────────────────────────────────────────────────────────┴───────────────┘
```
## 6/7. Watch Room [M] portrait
```
┌───────────────────────────┐
│ ‹  Friday Noir     ● Live │
│ ┌───────────────────────┐ │
│ │      VIDEO 16:9       │ │
│ │   ▶  ──●──  12:04     │ │
│ └───────────────────────┘ │
│ Aarav host · 4 here [Invite]│
│  ┌─────┬──────┬──────┐    │
│  │Chat │People│Voice │    │  tabs
│  └─────┴──────┴──────┘    │
│  chat list …              │
│  [ Message…        ➤ ]    │
└───────────────────────────┘
```
## 6/7. Watch Room [M] landscape (theatre)
```
┌───────────────────────────────────────────────┐
│  ▶  ──●────────  12:04/2:44   ● In sync  ...  │
│                                               │
│              FULLSCREEN VIDEO                 │
│                                               │
│  (●)Aarav (●)Meera  🎙2  [mic][🎧]  [Chat ▸]   │
└───────────────────────────────────────────────┘
```

## 8. Participant list [D]
```
┌──────────────────────────────┐
│ People · 5     [Mute all]  ⌕ │
│ HOST                         │
│ (👑)Aarav  speaking  🎙 ⚙     │
│ WATCHING                     │
│ (●)Meera  🎙 ⚙               │
│ ( )Sam    🔇 ⚙               │
│ ( )Chris  buffering ⚙        │
│ (You)Priya 🎙 ⚙              │
└──────────────────────────────┘
```

## 11. Room settings [D] (modal)
```
┌──────────────────────────────────┐
│ Room settings                 ✕  │
│ Room                             │
│  name [Friday Noir______]         │
│  privacy [Private|Public]        │
│  lock room        [ o ]          │
│  allow voice      [ ● ]          │
│ Participants                     │
│  mute all · slow mode            │
│ Danger                           │
│  [ End room for everyone ]       │
│                    [Done]        │
└──────────────────────────────────┘
```

## 14. Connection states
```
Connecting:   [ dimmed poster + ◌ ring + "Joining → Syncing → Ready" ]
Reconnecting: [ banner: ⟳ Reconnecting… (2)  · video paused ]
Offline:      [ overlay: You're offline  [Reconnect] [Watch alone] ]
Back in sync: [ toast: ✓ Back in sync ]
```

## 15. Empty / error (patterns)
```
EMPTY          ERROR
┌──────────┐   ┌──────────────────────────────┐
│   ◐      │   │ This video can't be played   │
│ No rooms │   │ here in your region.         │
│ yet.     │   │ [Try again]  [Change video]  │
│ [Create] │   └──────────────────────────────┘
└──────────┘
```
