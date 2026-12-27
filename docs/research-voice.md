# Research — Voice Chat UX (SFU-based, planned)

Voice is planned on an SFU (Selective Forwarding Unit) in Rust. This is the
frontend UX contract for voice, independent of backend.

## 1. Principles
- **Voice never auto-enables.** Join muted by default; one tap to speak.
- **Voice is subordinate to video.** It must not dominate the layout or force a
  call-style grid. Voice lives in a compact panel / people list.
- **Echo is the enemy.** Offer headphone nudge; duck or pause video audio while
  speaking if configured; per-person mute always available.

## 2. Controls
- **Mic toggle** (push or tap in app), **Deafen** (mute all incoming + mic),
  **Output volume**, **Input/output device picker** (Windows), **PTT** option.
- Per-participant: volume slider, local mute (client-side), report.
- Host: mute-all, force-mute, remove from voice, lock voice.

## 3. Speaking & presence states (always icon + colour + text)
- Speaking (teal breathing ring + 3-bar activity), Muted (mic-off red),
  Deafened (headphones-off grey), Connecting (amber ring), Idle (grey),
  Buffering/Reconnecting (amber dot).
- Voice activity indicator throttled (~10Hz) to avoid flicker.

## 4. Layout
- Desktop: **People panel** shows each participant with mic/deafen + speaking
  ring; a slim **VoiceBar** at bottom of the panel with local mic/deafen/output.
- Mobile: **Voice tab** or bottom-sheet list; a persistent mic FAB on the
  player; deafen in the sheet.
- No full-screen video tiles for voice — we are watching a film, not calling.

## 5. Failure & edge cases
- Mic permission denied → clear inline explainer + "Open settings"; text chat
  still works.
- Device lost (unplugged headset) → toast + fallback device + "Voice reconnected".
- Network poor → amber "Voice reconnecting"; video sync unaffected.
- Too many speakers → auto "push to talk" suggestion (deferred/unresolved).
- Late voice join → "Connecting voice…" chip, video unaffected.

## 6. Accessibility
- All voice controls keyboard reachable; announce "You are muted/unmuted".
- Deafen is a distinct state from mute; screen reader distinguishes.
- Captions (video) independent of voice; never gate chat on mic.
