# Watchto — Design Package (Phase 1)

> Cinematic watch parties. Same scene, same moment.

This folder is the Phase 1 design output for **Watchto**, a cross-platform
YouTube watch-party application (Flutter/Dart frontend, Rust backend later).
It is the source of truth for the Flutter implementation in `lib/`.

## Figma status — reported honestly

The mission asked for the design work to be produced in Figma via the Figma
MCP. **No Figma MCP server is configured in this environment.** The only MCP
resource available is `context7` (library documentation). There is no Figma
tool, no Figma file, and no Figma link to hand over. No Figma deliverable was
created and none is claimed here.

What exists instead is a complete, implementation-grade design package:

- A token-based design system defined once in `docs/design-system.md` and
  mirrored in code at `lib/theme/tokens.dart` (single source of truth).
- UX architecture, navigation model and user flows.
- Screen-by-screen specifications for desktop and mobile, including the
  watch-party room in detail.
- State, responsive, accessibility and handoff specifications.

If a Figma MCP server is later attached, these specs map 1:1 to Figma pages:

| Figma page | Backed by |
|---|---|
| 1. Cover & Product Direction | `docs/README.md` |
| 2. UX Architecture | `docs/ux-architecture.md` |
| 3. User Flows | `docs/user-flows.md` |
| 4. Foundations | `docs/design-system.md` (tokens section) |
| 5. Components | `docs/design-system.md` (components section) + `lib/widgets/` |
| 6. Desktop Screens | `docs/screens.md` + `lib/screens/` |
| 7. Mobile Screens | `docs/screens.md` + `lib/screens/` |
| 8. Prototypes | `docs/user-flows.md` + running Flutter app |
| 9. Handoff Specifications | `docs/handoff.md` |

## Product identity

Watchto is a **premium, dark-first home for watching YouTube together**. It is
not a game lobby, an admin dashboard, or a Discord clone with a video squeezed
in. It is a quiet cinema lounge: warm light, deep ink, the film in the middle,
friends in the wings.

- **Name:** Watchto
- **Tagline:** Same scene, same moment.
- **Personality:** cinematic, warm, confident, unobtrusive. It behaves like a
  considerate host — it dims the lights for the movie and only speaks when it
  helps.
- **Voice:** calm, direct, a little dry-witty. Short sentences. Never shouty.
- **Anti-personality:** not neon, not purple-gradient SaaS, not a wall of
  rounded cards, not chat-first.

## Design principles

1. **The screen is the star.** Video owns the center and the light. Chrome
   recedes, auto-hides, and returns on intent. Social features live in the
   wings, never on top of the picture.
2. **Presence without noise.** We show who is here, who is talking, and who is
   buffering through small, calm signals — rings, dots, hairlines — not badges
   shouting for attention.
3. **Sync you can trust.** Playback state is always legible: who is driving,
   whether you are in sync, and what happens if you drift. Trust is a visual
   property, not a tooltip.
4. **Everyone has a seat.** Guests join by link with zero friction; keyboard,
   contrast, and touch targets are first-class; motion respects reduced-motion.
5. **Quietly delightful.** Motion is physical and purposeful — a player that
   settles like a lens focusing, panels that glide, never bounce for its own
   sake.

## Confirmed constraints (do not change)

- Frontend: **Flutter / Dart**. Targets: **Android** and **Windows**.
- Backend: **Rust** (not in this phase).
- Playback: **unofficial extraction pipeline**, host-authoritative sync. **No
  YouTube IFrame player, no YouTube API.**
- Features: shareable rooms, synchronized playback, host controls, text chat,
  voice chat (SFU later), participant management, room discovery.

See also: `ux-architecture.md`, `user-flows.md`, `design-system.md`,
`screens.md`, `handoff.md`.
