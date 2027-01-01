# Realtime test build — January 1, 2027

This test branch includes native media credential renewal and automatic relay
recovery independent of Flutter's foreground timers. Explicit stop, leaving,
room destruction and permission revocation must release enabled services.

The January 1 regression follow-up supersedes an incomplete MoQ screen group
as soon as a newer group arrives, bounds connection attempts to five seconds,
and restarts a session when its active video subscription ends while another
codec subscription is still pending. Pair this APK with the updated Windows
test branch, whose screen decoder consumes directly from its native latest
slot. The reported Android-host → Windows-viewer 3–8 second delay still needs
capture-to-display measurement on the original devices; passing the synthetic
QUIC/WebTransport tests does not establish the 300 ms target.

Android uses MediaProjection into a hardware AVC input surface targeting 60 fps,
with independent access units and native texture decoding. It keeps microphone
routing and enabled capture/call services beyond activity destruction. Bluetooth
communication input is preferred over the handset when permission is granted.

Windows uses the bundled GStreamer desktop duplication source, D3D11 conversion,
and a hardware Media Foundation AVC encoder targeting 60 fps. Each access unit
is independent. Devices without compatible hardware fail capture explicitly.
AVC receive uses the bundled renderer and retries decoder failures automatically.
The preexisting Windows UI/playback optimizations are preserved.

Message reactions carry explicit desired state and an idempotency command ID,
including before WebSocket bootstrap; transient HTTP failures retry that same ID.

Chat history is on by default and available to late joins beyond the old 100/130
message limits. Only the host can change it in room settings. Turning it off
clears saved server history and starts live-only messaging; turning it on starts
a new retention period. The framework retains saved chat until room destruction,
including across server restarts. Clients need the matching framework test build
for this setting. Existing connected devices cannot have previously read chat
retracted from screenshots or external copies.

## Acceptance checklist

- [ ] Host and viewer on different networks; test Android and Windows in both directions.
- [ ] Voice and screen continue while backgrounded and during activity recreation.
- [ ] Sharing/call survive multiple credential renewals and sharing-lease intervals.
- [ ] Wi-Fi/mobile handover and temporary network loss recover without a reconnect tap.
- [ ] TWS microphone records audible speech, survives reconnect and handset fallback.
- [ ] Muting/unmuting preserves incoming voice and correct publisher permissions.
- [ ] Measure capture-to-display delay against the 300 ms target.
- [ ] Measure actual delivered 60 fps, frame drops, CPU/GPU, memory and temperature.
- [ ] Reactions add/remove correctly before bootstrap, after reconnect and after HTTP retry.
- [ ] Late joins see all preserved messages, replies and reactions after server restart.
- [ ] Host-only history toggle; disabled chat is live-only; reenabling starts fresh.
- [ ] Destroying a room deletes its saved history.
- [ ] Explicit stop, leave, host transfer and authorization loss release media.

Automated tests and compilation do not certify those hardware/network results.
120 fps is not enabled or validated. Test artifacts are not a live-host deployment.
