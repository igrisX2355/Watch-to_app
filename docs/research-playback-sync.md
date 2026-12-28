# Research — Playback & Host-Authoritative Sync (no official API/iframe)

Watchto uses an **unofficial extraction pipeline** (Rust backend later) to get
a playable media stream. The frontend never uses the YouTube IFrame player or
the YouTube Data API. This document captures the UX consequences.

## Android release checkpoint — December 29, 2026

- The normal `app.watchto.watchto` entry point replaces the temporary playback
  check launcher. The Android extractor and Media3 Kotlin code match check #15.
- The v2 service owns the timeline. The client uses its initial roster, chat
  and playback snapshot, and requests a fresh snapshot on sequence gaps. It
  sends health separately from two-second WebSocket clock probes. A missed
  probe falls back to HTTP; legacy rooms use HTTP and unversioned health.
- Media3 starts at the projected room position after stream resolution.
  A peer hold does not seek or erase host intent. During buffering, same-revision
  timing samples do not repeatedly seek. A failed local source can be retried
  without issuing a room playback command.
- With voice connected, local speech or audible remote speech temporarily
  scales only Media3 volume to 35% of the user's setting. Three quiet 200 ms
  samples restore it. Speech does not change play, pause, seek or speed.
- Local verification: 101 Flutter tests passed against the v2 framework, with
  two Windows fixtures and an opt-in visual test skipped. The two-client room
  test also passed on the legacy server. Device checks still needed: two phones
  with a real voice relay, Bluetooth and speaker routing, 60 fps late joins,
  and recovery after a network interruption. CI release mode uses the existing
  debug signing configuration, not a stable distribution key.

## 1. Model

- **Host controls playback.** The server applies revision-checked commands and
  schedules starts using `execute_at_ms`.
- **Clients estimate server time** using the shortest round trip among the
  last eight valid samples, ignoring round trips over two seconds.
- **Drift tolerance:** `|clientPos - hostPos| <= 250ms` → "In sync". 250–1200ms
  → soft correct (±5% playback rate). >1200ms → seek when ready.
- **Local playback is a follower**: clients may buffer ahead but never run
  their own timeline authority.

## 2. States the UI must represent

| Condition | Player | Badge |
|---|---|---|
| Healthy | playing at host pos | teal "In sync" |
| Small drift correcting | temporary rate adjustment | amber "Syncing…" briefly |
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
