# User Flows

## 0. Navigation map
```mermaid
flowchart TD
  A[Launch] --> B{Session?}
  B -- none --> W[Welcome / Onboarding]
  W --> AU[Auth & Guest entry]
  AU --> H[Home]
  B -- active --> H
  H --> D[Discover / Search]
  H --> C[Create Room]
  H --> J[Join by link/code]
  H --> P[Profile & Preferences]
  C --> L[Room Lobby]
  J --> R[Room]
  L --> R
  D --> R
  R --> RS[Room settings / info]
  R --> PP[People panel]
  R --> CH[Chat panel]
  R --> VO[Voice panel]
```

## 1. Guest join via invite link (primary funnel)
```mermaid
flowchart LR
  L[Open watchto.app/r/CODE] --> P[Room preview: title, host, X watching]
  P --> N[Enter display name]
  N --> J[Join]
  J --> CONN[Connecting: Auth → Syncing → Ready]
  CONN --> R[In room, muted, at host position]
  R --> V{Voice?}
  V -- yes --> MIC[Unmute mic]
  V -- no --> WATCH[Watch + chat]
```
Failure branches: invalid code → "This room doesn't exist or has ended" +
[Go home]. Room full → "Room is full (50/50)" + [Notify me] (deferred). Locked →
"Waiting to be admitted" with host-admit state.

## 2. Host creates a party
```mermaid
flowchart LR
  H[Home] --> C[Create Room]
  C --> U[Paste YouTube URL]
  U --> DET{Video resolved?}
  DET -- yes --> CARD[Show detected video card]
  DET -- no --> ERR[Inline: can't read this link + retry]
  CARD --> META[Name, privacy: public/private, lock]
  META --> CREATE[Create]
  CREATE --> LOBBY[Lobby: copy link, guest list]
  LOBBY --> PLAY[Press Play → everyone syncs]
```

## 3. Host-authoritative sync (runtime sequence)
```mermaid
sequenceDiagram
  participant Host
  participant Server as Rust relay
  participant Client as Participant
  Host->>Server: heartbeat {pos, playing, rate, t}
  Server->>Client: fanout state
  Client->>Client: compare to local; drift?
  alt drift > 250ms
    Client->>Client: micro-seek / hard seek
    Client->>Client: badge "Syncing…" → "In sync"
  else in sync
    Client->>Client: keep playing
  end
  Note over Client: On reconnect, auto-seek to host pos during "Syncing"
```

## 4. Reconnection state machine
```mermaid
stateDiagram-v2
  [*] --> Connected
  Connected --> Reconnecting: network drop
  Reconnecting --> Connected: success (resume at host pos) → toast "Back in sync"
  Reconnecting --> Reconnecting: retry (1s,2s,4s,8s,15s cap)
  Reconnecting --> Offline: max attempts / no network
  Offline --> Reconnecting: user taps Reconnect / network returns
  Connected --> SourceError: extraction fails
  SourceError --> Connected: host retries / changes video
```

## 5. Host moderation flow
```mermaid
flowchart TD
  P[People panel] --> S[Select participant]
  S --> A{Actions}
  A --> M[Mute voice]
  A --> R[Remove from room]
  A --> T[Transfer host]
  A --> V[View profile]
  L[Room settings] --> LK[Lock room / admit]
  L --> MA[Mute all]
  L --> END[End party → confirm]
```

## 6. Join by code (no link)
```mermaid
flowchart LR
  H[Home] --> J[Join]
  J --> IN[Enter code  e.g. 9F2KQM]
  IN --> OK{Valid?}
  OK -- yes --> PREV[Preview → join]
  OK -- no --> E[Inline invalid code]
```

## 7. First-run onboarding
```mermaid
flowchart LR
  W[Welcome hero] --> V[3 quick value beats]
  V --> AU{Continue}
  AU -- guest --> G[Name only]
  AU -- account --> A[Email / OAuth]
  G --> H[Home]
  A --> H
```
