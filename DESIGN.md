# Watchto — Complete Design Specification

**Same scene, same moment.**
A premium, dark-first, cross-platform (Android + Windows) YouTube watch-party
app. Frontend Flutter/Dart · Backend Rust (later) · unofficial extraction (no
YouTube IFrame/API).

This is the single entry point. It summarises the decisions and links every
detail document in `docs/`.

> **Figma:** not produced. No Figma MCP/credentials exist in this environment,
> so no Figma file or link is claimed. This spec + token source + wireframes are
> the design source of truth and map 1:1 to Figma pages if one is attached later.

---

## 1. Design index
| # | Document | Contents |
|---|---|---|
| 1 | `docs/README.md` | Product identity, principles, Figma status |
| 2 | `docs/ux-architecture.md` | Roles, IA, navigation (D/M), states, breakpoints, a11y baseline |
| 3 | `docs/user-flows.md` | 7 journeys + sequence/state diagrams (Mermaid) |
| 4 | `docs/design-system.md` | Colour, type, spacing, radius, elevation, glass, motion, icons, components, **contrast audit** |
| 5 | `docs/components.md`* | (components detailed in design-system §8) |
| 6 | `docs/screens.md` | All 15 screens, desktop + mobile, watch-room deep dive |
| 7 | `docs/wireframes.md` | ASCII layout contracts for every screen |
| 8 | `docs/interaction-states.md` | Component state matrix + feedback rules |
| 9 | `docs/accessibility.md` | WCAG 2.2 AA plan, keyboard/touch/SR/motion |
| 10 | `docs/research-market.md` | Competitive teardown & positioning |
| 11 | `docs/research-users.md` | Personas, JTBD, pain→decision map |
| 12 | `docs/research-platform.md` | Android & Windows conventions |
| 13 | `docs/research-playback-sync.md` | Host-authoritative sync UX |
| 14 | `docs/research-voice.md` | SFU voice UX contract |
| 15 | `docs/research-sources.md` | Evidence log (verified/observed/hypothesis) |
| 16 | `docs/brand-identity.md` | Logo, colour story, motion identity, tone |
| 17 | `docs/handoff.md` | Tokens→code map, architecture, mock boundary, DOD, unresolved |

## 2. Product direction (summary)
- **Personality:** cinematic, warm, confident, unobtrusive — a considerate host.
- **Five principles:** The screen is the star · Presence without noise · Sync you
  can trust · Everyone has a seat · Quietly delightful.
- **Positioning:** premium native cross-platform room for watching YouTube
  together; calm, cinematic, trustworthy on sync, voice built in.

## 3. Design language "Ember Night"
- Premium dark-first; complete light theme; player stays dark in both.
- Sophisticated glass in **three tiers** (thin/regular/thick), blurred 12/20/26,
  top-lit hairline borders, soft layered shadows, never neon.
- **Ember** accent (#FF8A3D dark / #A8480F light for AA) with **signal teal**
  reserved for sync/live/voice. Anti-purple, anti-template.
- Rounded geometry without uniformity: pills for buttons, asymmetric panels,
  hairline dividers over card-stacking.
- Motion "settle, don't spring": 90–420ms, emphasized easing, full reduced-motion.

## 4. Key decisions (locked for implementation)
1. **Guest-first** entry (name only); account optional, never blocking.
2. **Host-authoritative playback**; non-host transport visibly locked; drift
   tolerance 250ms, micro-seek then hard-seek; SyncBadge always legible.
3. **Video-first layout:** chat/people dock (desktop) or bottom-sheet tabs
   (mobile); video never obscured by default; chrome auto-hides in-room.
4. **Voice muted by default**; never call-grid; per-person mute; echo mitigations.
5. **Three glass tiers**, one accent, teal=signals only; AA-verified tokens.
6. **Two shells, one component set:** responsive breakpoints 600/1024/1440; no
   separate mobile codebase.
7. **Zero external runtime deps** intended; built-in Flutter only; mock service
   isolates the Rust boundary.

## 5. Token snapshot (final, AA-verified — mirrors `lib/theme/tokens.dart`)
- **Dark bg** `#08090B/#0B0D10/#121519`; **Light bg** `#F4F1EC/#FAF8F4/#FFFFFF`.
- **Text dark** primary `#F5F1E8` (17.3:1), secondary `#A6ACB6` (8.5:1),
  tertiary `#85909C` (6.0:1).
- **Ember** dark `#FF8A3D`; light `#A8480F` (5.5:1) gradient `#C9521A→#9A430D`.
- **Signals** sync `#58E0B0`, warning `#FFC24B`, danger `#FF6B6B` (dark) /
  `#B43535` (light, 5.65:1).
- Spacing 4pt (2–96). Radius 8–32 + pill. Type Inter/system, 12–56px scale,
  tabular numerals for timers.

## 6. Screens (all specified desktop + mobile)
Welcome · Auth/Guest · Home · Create Room · Join Room · **Watch Room (+Player)** ·
Participants · Chat · Voice · Room Settings · Profile/Preferences · Search/
Discovery · Connection/Reconnect · Empty/Error. Watch room detailed in
`screens.md` §6–7 and `wireframes.md` §6–7.

## 7. Completeness checklist
- [x] Product identity, principles, voice, brand
- [x] IA, navigation model (desktop rail + mobile bottom nav/FAB)
- [x] Host / participant / guest experiences
- [x] Main user journeys + flow diagrams
- [x] Full design system (colour/type/spacing/radius/elevation/glass/motion/icons)
- [x] Component library with states (buttons, inputs, dialogs, sheets, nav,
      player, chat, avatars, voice, cards, feedback)
- [x] All 15 required screens, desktop + mobile
- [x] Watch-room cinematic UX + sync/buffer/offline states
- [x] Responsive behaviour (4 breakpoints, orientation, safe areas)
- [x] Accessibility (WCAG 2.2 AA plan + computed contrast + fixes)
- [x] Empty/loading/connecting/disconnected/error/success states
- [x] Interaction & motion feedback matrix
- [x] Competitive + user + platform + sync + voice research with sources
- [x] Handoff spec: tokens→code, architecture, mock/Rust boundary, unresolved
- [ ] Figma file/link — **not produced (no Figma access); reported honestly**
- [ ] Backend (Rust) — out of scope for this design phase

## 8. Unresolved design decisions
See `docs/handoff.md` §12 (participant request-control, everyone-can-pause,
voice at scale, public-room moderation, account value, multi-source, failure
messaging, reactions/spam, captions, wordmark casing).

## 9. Next phase (authorized): Flutter implementation
Implement against these docs as source of truth: tokenised theme, widget
library, responsive shell, 15 screens, real local interactions, mock data,
isolated mock services for later Rust integration. No fake backend connectivity.

*Note: `docs/components.md` is intentionally folded into `design-system.md §8`
to avoid a divergent duplicate; adjust index if a standalone file is preferred.*
