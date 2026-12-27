# Research — Playback & Host-Authoritative Sync (no official API/iframe)

Watchto uses an **unofficial extraction pipeline** (Rust backend later) to get
a playable media stream. The frontend never uses the YouTube IFrame player or
the YouTube Data API. This document captures the UX consequences.

## 1. Model

- **Host is the clock.** Host's timeline (position + play state + rate) is the
  source of truth. Every N seconds the host broadcasts a heartbeat
  `{positionSec, playing, rate, serverTime}`.
- **Clients estimate server time** via a clock-offset handshake (NTP-like:
  ping/pong median offset) so we can compare positions fairly.
- **Drift tolerance:** `|clientPos - hostPos| <= 250ms` → "In sync". 250–1200ms
  → soft correct (seek seam). >1200ms → hard seek + "Syncing…".
- **Local playback is a follower**: clients may buffer ahead but never run
  their own timeline authority.

## 2. States the UI must represent

| Condition | Player | Badge |
|---|---|---|
| Healthy | playing at host pos | teal "In sync" |
| Small drift correcting | seamless micro-seek | amber "Syncing…" briefly |
| Buffering | poster/spinner | amber "Buffering 64%" |
| Host paused | frozen frame + overlay | "Host paused" |
| Host away/idle | continues last state | grey "Host away" |
| Reconnecting | last frame, paused | amber banner |
| Source failed | error surface | red "Source unavailable" + Retry |
| Rate mismatch | 1.0 unless host changes | note "Host set 1.25×" |

## 3. Latency & long-session realities
- Cross-continent RTT can be 200–400ms; keep tolerance forgiving (250ms) and
  bias correction toward small seeks rather than jarring jumps.
- Drift accumulates over hours → periodic re-anchor every 30s, not only on play.
- Pausing to talk is common → "Host paused" must feel intentional and cozy, not
  like a failure.

## 4. Control affordances (roles)
- **Host:** full transport (play/pause/seek/rate), "Sync everyone now".
- **Non-host:** transport visible but locked; pressing shows "Only the host can
  control playback." A **"Request control"** is deferred (unresolved decision).
- **Late joiner:** auto-seek to host position during "Joining → Syncing → Ready".

## 5. Failure & recovery UX
- Source extraction fails → do not dead-end: offer "Try again", "Change video"
  (host), "Leave". Explain briefly.
- Video removed/region-locked → "This video can't be played here." + host
  "Change video".
- Audio/video desync within one client → "Fix audio sync" in settings popover.
- Offline → offline overlay + auto-reconnect with exponential backoff
  (1s,2s,4s,8s, cap 15s), showing attempt count.

## 6. Things we deliberately avoid in UI
- No exposing raw extraction mechanics; users see "video", not "stream URL".
- No reliance on YouTube branding/chrome; we present our own player.
- No silent auto-play of a different video; always host-driven.
