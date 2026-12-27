# Research — Market & Competitive Landscape

Scope: how people watch YouTube "together" today, what works, what breaks, and
where Watchto can win. Sources: product teardowns of Teleparty, Amazon Prime
Watch Party, Disney+ GroupWatch, Hulu Watch Party, Scener, Kosmi, Metastream,
Plex Watch Together, Watch2Gether, SyncTube, Hyperbeam, plus Discord/Zoom
screen-share workflows (public product knowledge + hands-on use).

## 1. Competitive teardown

| Product | Model | Strengths | Weaknesses | What we borrow / avoid |
|---|---|---|---|---|
| **Teleparty** | Browser extension | Frictionless "send link", strong sync, huge mindshare | Needs extension on each device; sidebar chat only; no voice; only big streamers | Borrow link-first join. Avoid extension dependency; add voice. |
| **Prime Watch Party** | Native (web) | Polished sync, up to 100, host controls | Amazon catalogue only; text chat only | Borrow host authority + scale. Add voice + YouTube. |
| **Disney+ GroupWatch** | Native | Dead-simple, emoji reactions | Max 7, no chat, no voice, awkward re-sync | Borrow simplicity/emoji reactions as lightweight presence. |
| **Hulu Watch Party** | Native | Clean sync | No voice, small rooms | Borrow clean chrome. |
| **Scener** | Extension + web | In-room video/voice, streaming services | Extension friction, web-only | Borrow voice-in-room concept. |
| **Kosmi** | Web rooms | Very powerful (many sources, voice/video, games) | Cluttered, overwhelming UI, dated chrome | Borrow capability; **avoid clutter** — our differentiator is calm. |
| **Metastream** | Extension | Sync on arbitrary sites + chat/voice | Extension, technical, inconsistent | Borrow multi-source idea (later). |
| **Plex Watch Together** | Native | Good sync, chat sidebar, media polish | Plex library only | Borrow cinematic polish + docked chat. |
| **Watch2Gether** | Web | YouTube sync, chat, voice, webcam; long-lived | Dated, busy UI, weak mobile | Borrow YouTube+voice combo; **beat it on design**. |
| **SyncTube** | OSS web | Simple effective YouTube sync + chat | Bare-bones UI, no voice/polish | Borrow sync model clarity. |
| **Hyperbeam** | Embeddable VM | True co-presence browser | Dev-focused, heavy, not consumer | Reference for later advanced rooms. |
| **Discord screen-share** | Voice-first | Great voice, familiar social graph | No real sync; compression; video-first fails | Borrow voice UX patterns; avoid social overpowering video. |
| **Zoom/Meet** | Video call | Reliable, universal | Clunky for watching; no sync | Negative reference. |

## 2. Patterns worth stealing

- **Link-first join** (Teleparty): a URL that previews the room and asks only
  for a display name. This is the single biggest drop-off reducer.
- **Host authority is visible** (Prime, Plex): everyone can see who is driving.
- **Lightweight reactions** (Disney+/Discord): emoji bursts give presence
  without a full chat read.
- **Docked, collapsible side panel** (Plex/Teleparty): chat beside the video,
  not on top of it.

## 3. Anti-patterns to avoid

- Toolbar soup (Kosmi): too many simultaneous controls destroy the cinema feel.
- Extension-gated entry (Teleparty/Metastream): device friction kills groups.
- Social-over-video (Discord): chat/voice dominates, the film becomes wallpaper.
- Dated chrome (Watch2Gether): small type, tight spacing, weak hierarchy.
- Hidden sync state: if users can't tell they're drifting, trust collapses.

## 4. Positioning

> **Watchto is the premium, native cross-platform room for watching YouTube
> together — calm, cinematic, and trustworthy on sync, with voice built in.**

Differentiators:
1. **Native app, not a browser extension** — Android + Windows, consistent.
2. **Video-first cinematic UI** — the film is the hero; social features whisper.
3. **Legible host-authoritative sync** — trust as a first-class visual.
4. **Voice built for watching** — ducked, latency-aware, non-dominant.
5. **Guest-first onboarding** — join in seconds from a link.

## 5. Market risks / hypotheses
- Unofficial YouTube extraction is legally/operationally fragile → design for
  graceful "source unavailable" and room fallbacks (no official API/iframe).
- Voice + video audio echo is the #1 UX risk → duck/mute guidance, headphone
  nudge, per-user mute.
- Groups skew to 2–8; design default for "cozy" success, scale to ~50 for
  community hosts without changing the calm layout (panels + lists scale).
- Cross-timezone latency → clock-sync model must be explicit (see
  `research-playback-sync.md`).
