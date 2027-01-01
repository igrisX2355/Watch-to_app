# Realtime test build — January 1, 2027

This test branch includes native media credential renewal and automatic relay
recovery independent of Flutter's foreground timers. Explicit stop, leaving,
room destruction and permission revocation must release enabled services.

Android uses MediaProjection into a hardware AVC input surface targeting 60 fps,
with independent access units and native texture decoding. It keeps microphone
routing and enabled capture/call services beyond activity destruction. Bluetooth
communication input is preferred over the handset when permission is granted.

Windows uses the bundled GStreamer desktop duplication source, D3D11 conversion,
and a hardware Media Foundation AVC encoder targeting 60 fps. Each access unit
is independent. Devices without compatible hardware fail capture explicitly.
AVC receive uses the bundled renderer and retries decoder failures automatically.
The preexisting Windows UI/playback optimizations are preserved.

The January 1 regression update addresses the reported Android-to-Windows
3–8 second delay, reconnect stalls, Windows UI stalls and YouTube transport
errors. Windows now reads the session-scoped native latest-frame slot into a
one-frame appsrc, with bounded decodebin queues. Screen bytes no longer pass
through a Dart polling timer or an HTTP/TCP stream. Superseded incomplete MoQ
groups are abandoned immediately, and an ended active subscription restarts
even when the compatibility subscription is still pending. Connection attempts
have a five-second deadline. A finished native worker triggers viewer recovery.

The native screen snapshot exposes `screen_decode_ms`: native input to decoder
sink time only, excluding capture, relay transit and compositor/display time.
It is not the capture-to-display acceptance measurement. Flutter presentation
uses three reusable slots; GPU and RGBA copies run outside the raster/platform
lock. Canceled queued players release their textures without starting later.

YouTube VOD HLS playlists and segments use the existing local relay, preserving
the extractor's request context on every upstream request. Signed progressive
tracks use the bounded range proxy. Packaged tests exercise local HTTP video,
HLS playlists/fragments, actual decode and cleanup; no external video is needed.
The physical report remains unverified until the matching APK and Windows
package are tested on the original devices and different networks.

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
- [ ] Android host → Windows viewer: confirm delay does not grow during a ten-minute share.
- [ ] Windows UI stays responsive during sharing, fullscreen, room changes and reconnect.
- [ ] Windows YouTube VOD opens with audible audio; seek, quality changes and release work.
- [ ] Measure actual delivered 60 fps, frame drops, CPU/GPU, memory and temperature.
- [ ] Reactions add/remove correctly before bootstrap, after reconnect and after HTTP retry.
- [ ] Late joins see all preserved messages, replies and reactions after server restart.
- [ ] Host-only history toggle; disabled chat is live-only; reenabling starts fresh.
- [ ] Destroying a room deletes its saved history.
- [ ] Explicit stop, leave, host transfer and authorization loss release media.

Automated tests and compilation do not certify those hardware/network results.
120 fps is not enabled or validated. Test artifacts are not a live-host deployment.
