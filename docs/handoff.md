# Handoff Specification

Bridges design → Flutter. This is what the implementation must satisfy.

## 1. Design → code token mapping
Tokens live in `lib/theme/tokens.dart` as `WatchtoColors`, `Spacing`,
`Radii`, `Elevations`, `Durations`, `Breakpoints`, `GlassSpec`. Names match
`design-system.md` 1:1. Theme assembled in `lib/theme/app_theme.dart` into
Material 3 `ThemeData` (dark + light). No raw hex or magic numbers in widgets.

## 2. Planned file architecture
```
lib/
  main.dart                 // entry, runApp
  app.dart                  // WatchtoApp, router, theme sync, providers
  theme/tokens.dart         // colors, spacing, radii, elevation, motion, breakpoints
  theme/app_theme.dart      // ThemeData light/dark from tokens
  theme/text_styles.dart    // type scale helpers
  models/models.dart        // User, Participant, Room, ChatMessage, VideoItem, VoiceState
  state/app_state.dart      // ChangeNotifier: session, rooms, active room, chat, voice, connection
  services/mock_service.dart// isolated mock data/services (Rust boundary)
  routing/routes.dart       // named routes + onGenerateRoute + transitions
  widgets/                  // design-system components (see inventory)
  screens/                  // one file per screen
  utils/                    // formatters, responsive helpers, youtube url parser
```

## 3. Component inventory (must exist, with states)
Buttons (primary/secondary/ghost/destructive/icon) · TextField/SearchField ·
SegmentedControl · Chip/Tag · Dialog · BottomSheet · Menu/Popover · Tooltip ·
NavRail · TopBar · BottomNav · Tabs · GlassSurface (thin/regular/thick) ·
AmbientBackground · RoomCard · VideoCard · Avatar(+ring/crown) · AvatarStack ·
StatusDot · SyncBadge · SeekBar · PlayerControls · VolumeControl ·
ParticipantRow · VoiceTile · VoiceBar · ChatBubble · ChatComposer ·
TypingIndicator · EmptyState · Skeleton · Toast/Snackbar · ConnectionBanner ·
ConnectingOverlay · CountBadge · SectionHeader · Wordmark.

Each interactive web/widget component: default/hover(or press)/focus/disabled/
loading as applicable. All icon buttons have tooltips + semantic labels.

## 4. Responsive behaviour matrix
| Component | compact | medium | expanded | large |
|---|---|---|---|---|
| Shell | bottom nav | bottom nav / compact rail | left rail | wide rail |
| Room panels | bottom sheets/tabs | overlay sheet | one dock panel | two dock panels |
| Video min share | 100% width | ≥70% | ≥60% | ≥55% (2 panels) |
| Chat composer | pinned above keyboard | inline | inline | inline |
| Create form | stacked, sticky CTA | stacked | 2-col w/ preview | 2-col w/ preview |
| Type display | -1 step | base | base | base |

## 5. State model (client)
- `Session { user?, isGuest }`
- `Room { id, code, name, hostId, privacy, locked, allowVoice, video, playback{position,playing,rate,t}, participants[], messages[] }`
- `Participant { id, name, avatarSeed, role: host|member|guest, voice: muted|live|deafened|connecting, speaking, sync: insync|buffering|drift, isYou }`
- `Connection { status: connected|connecting|reconnecting|offline, attempt }`
- `Playback { position, playing, rate, buffering, driftMs }`
ChangeNotifier + InheritedNotifier (`AppScope`) — zero external state deps.

## 6. Mock / backend boundary (Rust integration points)
`services/mock_service.dart` exposes async methods that mirror future Rust
calls, so swapping is contained:
- `Future<List<Room>> fetchRooms()`
- `Future<Room> createRoom(videoUrl, name, privacy)`
- `Future<Room?> resolveRoomCode(code)`
- `Future<List<ChatMessage>> fetchMessages(roomId)`
- `Future<void> sendMessage(roomId, text)`
- `Future<void> setPlayback(roomId, state)` — host only
- `Future<VideoMeta?> parseVideo(url)` — calls extraction later
- voice: `joinVoice/muteSelf/deafen/toggleParticipant`
All UI calls these; all return realistic mock data now. Clearly marked
`// MOCK` with the Rust endpoint intent in comments. **No fake network I/O** —
mocks are in-memory; a single `MockService` can be replaced by `RustService`.

## 7. Playback sync (frontend representation only)
Frontend renders a `playback` model with a local ticker to advance time when
`playing` (cosmetic), computes displayed drift, and shows badge states. No real
sync logic (backend). Host vs non-host toggles which controls are enabled.

## 8. Accessibility checklist (definition of done)
- [ ] Every interactive element has a Semantics label; icon-only buttons have tooltip.
- [ ] Contrast ≥4.5:1 body, ≥3:1 large/UI (verified on glass over scrim).
- [ ] Full keyboard path on Windows (Tab order, Space/arrows, Esc).
- [ ] Focus ring visible on all focusables.
- [ ] Touch targets ≥48dp on mobile.
- [ ] Status never colour-only (icon + text).
- [ ] Reduced-motion honoured (durations collapse, ambient off).
- [ ] Text scales to 1.3× without clipping.
- [ ] Live regions for chat/connection.

## 9. Content & voice guidelines
- Sentence case; short; warm but not cute.
- Buttons are verbs ("Start a room", "Copy invite", "Rejoin").
- Errors: cause + fix ("This video can't be played here. Try another link.").
- Avoid jargon (no "stream URL", "SFU", "drift ms" in user copy).
- Numbers: "4 watching", "2 talking", "1.25×".

## 10. Quality gates (per screen)
Hierarchy · spacing on the 4pt scale · type scale respected · alignment to grid
· contrast · responsive at 360/600/1024/1440 · component consistency · hover/
focus/press feedback · empty/loading/error/edge states · reduced motion.

## 11. Build & verification plan
- `flutter analyze` clean (no errors; warnings triaged).
- `flutter test` for pure logic (youtube url parser, time format, token sanity).
- Compile for Linux desktop to prove widget tree compiles; target folders
  generated for `android` and `windows`.
- Note: Windows binary cannot be produced on this Linux/Android host; Android
  build attempt if SDK licenses permit; otherwise document as environment limit.

## 12. Unresolved design decisions
1. **"Request control" for participants** — allow temporary transport, or host
   approval? (currently: host-only + toast).
2. **Everyone-can-pause** convenience toggle vs strict host authority.
3. **Voice layout at >20 participants** — auto push-to-talk? grid vs list?
4. **Public room discovery moderation** — approval, reporting, age-gating.
5. **Account value** — what history/social features justify sign-in beyond
   guest?
6. **Multi-source rooms** (non-YouTube) — out of scope now; affects IA later.
7. **Legal/source availability messaging** for unofficial extraction failures.
8. **Emoji reaction set** and spam controls.
9. **Captions** — extract from source vs none; toggle placement final.
10. **Brand wordmark** — lowercase "watchto" vs "Watchto" casing lock.
