# Research — Users, Jobs-to-be-Done & Scenarios

## 1. Who we design for

Primary segments (weighted by expected volume):

| Segment | Share | Devices | Key need |
|---|---|---|---|
| Friends watching casually | 45% | Android-heavy, some Windows | Frictionless join, voice, fun |
| Couples / long-distance | 25% | Mixed, often mobile | Private, reliable sync, voice |
| Host curators (movie night) | 20% | Windows-led | Control, reliability, easy invites |
| Family / cross-generation | 10% | Mixed, older users | Simplicity, safety, captions |

## 2. Personas

### P1 — Aarav, "The Host Curator" (27, product designer, Windows)
- Runs a Friday movie night for 6–8 friends across cities.
- Values: control, reliability, a beautiful setup, easy sharing.
- Frustrations: guests drifting out of sync, having to re-explain controls,
  ugly tools that break the vibe.
- Success: opens app → pastes link → shares → everyone lands together.
- Quote: *"I want to press play once and trust that everyone sees what I see."*

### P2 — Meera, "The Social Watcher" (22, student, Android, patchy Wi-Fi)
- Joins friends' rooms from a shared link, often on mobile data.
- Values: instant join, voice while watching, staying in the loop via chat.
- Frustrations: reconnecting, missing messages, battery/heat, tiny touch targets.
- Success: link → name → watching in <15s, survives a network blip unnoticed.
- Quote: *"Just let me jump in — I don't want to make an account to watch."*

### P3 — The Rao Family, "Cross-generation" (45 + teens, Windows TV + Android)
- Watch together on weekends; mixed tech comfort; captions matter.
- Values: clarity, big readable controls, captions, safety controls.
- Frustrations: complex menus, accidental unmutes, unclear who's host.
- Success: grandparent can join and use playback without help.
- Quote: *"Make it obvious. Big buttons, clear labels."*

### P4 — Sam & Chris, "Long-distance duo" (29/31, different continents)
- Watch 2–3x/week, rely on voice, private room, latency-tolerant.
- Values: privacy, low-latency voice, sync that tolerates distance.
- Frustrations: echo, drift over long sessions, voice cutting out.
- Success: private link, stable voice, auto re-sync after pauses.
- Quote: *"It should feel like we're on the same couch, not buffering."*

### P5 — "Community Host" (streamer/fan-club, up to 50, Windows)
- Public rooms, discovery, moderation load, trolls.
- Values: moderation tools, lock/admit, mute-all, removal, discovery reach.
- Frustrations: chaos in big rooms, spam, griefers.
- Success: one-click moderation, calm even at 50 people.
- Quote: *"Give me the controls to keep it fun and safe."*

## 3. Jobs-to-be-Done

- **Functional:** "Start or join a room fast and have everyone watch the same
  frame, even on flaky networks."
- **Emotional:** "Feel connected and in the moment with people I care about —
  not fighting technology."
- **Social:** "Share the experience with a group, react together, without it
  becoming chaos."
- **Trust:** "Know for certain we're in sync and who is in control."

## 4. Pain points → design decisions

| Pain point | Design response |
|---|---|
| Account required to join | Guest entry: display name only; upgrade later, never blocking |
| Drifting out of sync | Visible **SyncBadge**; auto re-sync; drift threshold + toast |
| Can't tell who's host | Persistent host badge on avatar + "Host controls" lock affordance |
| Chat covers the film | Docked panel (desktop) / bottom sheet (mobile); video never obscured by default |
| Echo when voice + video | Headphone nudge, per-person mute, ducking; never auto-enable mic |
| Reconnecting confusion | Non-blocking banner + auto-resume at host timestamp + "Back in sync" |
| Tiny controls on phone | 48dp targets, pill clusters, bottom sheets, landscape support |
| Big room chaos | Lock/admit, mute-all, remove, slow-mode chat, host transfer |
| Losing place after drop | Resume from host clock, not local |
| "Is this video going to play?" | Pre-flight source check + clear "source unavailable" recovery |

## 5. Scenarios / storyboards

1. **Link join (Meera):** receives `watchto.app/r/9F2K` → preview shows title +
   host + 4 watching → taps Join → types "Meera" → connecting ring → in room →
   voice auto-connects muted → says hi in chat.
2. **Hosting (Aarav):** Home → Create → paste YouTube URL → thumbnail confirms
   → name "Friday Noir" → Private → Create → copy link → lobby shows guests
   arriving → presses Play → all sync → pauses to talk → resumes.
3. **Network blip (Meera):** Wi-Fi drops → video pauses, amber banner
   "Reconnecting… 2" → 4s later resumes at host timestamp → teal toast "Back in
   sync".
4. **Moderation (Community host):** locked room → admit wave of guests → one
   spams → mute + remove → continues.
5. **Family setup:** grandparent joins via link, sees large controls, enables
   captions, lowers volume; host pauses for snacks; everyone waits together.

## 6. Assumptions to validate later (post-design)
- Groups are mostly 2–8; design optimises that, supports up to ~50.
- Voice is expected but optional; text chat is the baseline.
- Users prefer guest-first over account-first.
- Headphones are common; echo still must be handled.
- "Premium" visual quality increases perceived reliability (brand halo).
