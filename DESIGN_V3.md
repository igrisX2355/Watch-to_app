# Watchto V3 — Aurora Glass

Watchto is a screening room with a conversation, not a messenger with a video attachment. Keep the picture dominant, make it easy to see who is present, and let readers follow a conversation without scanning a stack of cards. The composer should be easy to find even when the conversation is empty.

**Scope:** presentation only. `DESIGN.md` and `design_1.md` remain historical references. V3 does not change destinations, permissions, messaging rules, playback controls, player widgets, transport, services, or persistence. Player descriptions below are review criteria for the existing experience, not instructions to change its implementation.

## Reference analysis

| Reference | What works | Watchto decision |
| --- | --- | --- |
| `visual-references/watchto_reference_1.webp` | The opening mark, feature artwork, compact lists, and profile share a dark perimeter. The broadest, brightest area is the story or artwork rather than the navigation. | Carry one violet action gradient across welcome, create, join and send. Let existing posters supply the contrast in discovery and queues. Do not add the concept's navigation, badges or metadata. |
| `visual-references/watchto_reference_2.webp` | A portrait room puts a short line of people between a bright sunset and a very dark conversation. Warm light touches the lower right; the central text area stays quiet. | Use this as the primary room reference. Sample the existing poster **seed**, not the video. Use a thin presence strip, one smoked panel, a separate send shape, and light only at the edges. Keep Chat, People and Voice rather than copying the depicted destinations. |
| `visual-references/watchto_reference_3-1.webp` | Wide playback, a bounded social column and a compact rail provide different densities without changing identity. Phone examples repeat the same alignment and selection cues. | Preserve flexible video width and existing one/two-panel modes. Use narrower gutters inside a narrow panel even on a wide display. Do not import the concept's feature list. |
| `images/Screenshot_20261225-194122.jpg` | With Rave's keyboard closed, the frame and chat share a hue. Small avatars and inline names leave space for the image; announcements are distinct from speech. | Remove incoming message cards. Keep Watchto's author, timestamp, right-aligned “You”, quotation, reactions and unread state. Darken the text area rather than using a bright frame color as the reading background. |
| `images/Screenshot_20261225-194119.jpg` | Keyboard entry preserves the picture, a slice of recent activity and the composer. Most secondary chrome retreats. | Respect the existing inset policy. Keep reply cancellation, reactions and send reachable. Never simulate an OS keyboard in production or adopt extra Rave actions. |
| BitChord direction in `design_1.md` | Frosted controls and artwork-related light make chrome feel connected to its content. | Use local tints and contact shadows, not stacked filters. Amber becomes a reflection and warning color rather than a competing primary action. |
| Material 3 Expressive direction | Position, shape, weight and motion can reinforce the same decision. | Distinguish send from submit, focus from selection and danger from inactivity. Prefer a short moving tab marker over multiple prominent borders. Keep the existing platform font, controls and accessibility settings. |

## Composition boards

The four boards are design targets using Watchto controls and sample content, not screenshots proving native behavior. The keyboard drawing in M02 is illustrative. The updated UI uses lighter header controls, a shorter selection line, quieter outgoing text and less framing around participants than the boards.

| Board | Compositions, in ID order |
| --- | --- |
| [Conversation](docs/aurora/conversation.webp) | M01 portrait, M02 keyboard, M03 reply, M04 actions, M05 mixed reactions |
| [Expressions](docs/aurora/expressions.webp) | M06 Stickers, M07 Cinema, M08 Desi, M09 Afterglow, M10 Chaos |
| [Presence](docs/aurora/presence.webp) | M11 People, M12 Voice, M13 sharing, M14 player settings, M15 room settings |
| [Viewing](docs/aurora/viewing.webp) | M16 split, M17 fullscreen, M18 desktop chat, M19 dual panels, M20 empty, reconnecting and scaled content |

## Foundation

Dimensions are logical pixels at normal text scale. Colors are RGB unless prefixed with an alpha byte in `AARRGGBB` order. `lib/theme/tokens.dart`, `lib/theme/text_styles.dart` and `lib/theme/app_theme.dart` are the implementation references.

| Role | Midnight | Light |
| --- | --- | --- |
| Canvas / base / ink | `#05050B` / `#080914` / `#0D0E1C` | `#F6F5FF` / `#FAF9FF` / `#F7F6FF` |
| Raised / frost / overlay | `#141425` / `#19192D` / `#22213A` | `#FFFFFF` / `#EFEDFF` / `#FFFFFF` |
| Primary / secondary / metadata | `#F8F7FF` / `#D3D1EA` / `#A6A4C2` | `#18172E` / `#43415E` / `#5E5977` |
| Disabled / on action | `#88869E` / `#FFFFFF` | `#817E99` / `#FFFFFF` |
| Aurora / strong / electric | `#A985FF` / `#CDAAFF` / `#8656F4` | `#6030D4` / `#512AAE` / `#6030D4` |
| Selection wash / focus | `#308A54FF` / `#AF92FF` | `#18683BE1` / `#6643DD` |
| Action, upper left → lower right | `#6940DA` → `#5241C9` | `#7822DF` → `#4946D7` |
| Identity / synchronized | `#83D9F9` / `#51E6C2` | `#135FB5` / `#00735D` |
| Warning / danger | `#FFB977` / `#FF849D` | `#935000` / `#BA2149` |
| Hairline / strong edge | `#20E8E4FF` / `#36E8E4FF` | `#21291770` / `#35291770` |
| Modal barrier / player base | `#A3070614` / black | `#82121129` / black |

### Material construction

Start with the environment. If the backdrop actually varies, clip any local diffusion to the surface. Add the foundation, a diagonal tint, a directional edge, then only the shadow or inset edge needed to separate it. State overlays go below content. A message needs none of the structural layers.

| Tier | Foundation | Typical role |
| --- | --- | --- |
| G0 Atmosphere | Static canvas with violet, indigo and amber washes | Application and room backdrop |
| G1 Crystal / `thin` | `#0FFFFFFF` dark, `#08291770` light | Passive highlight, count, quoted text |
| G2 Frost / `regular` | `#18F1EEFF` dark, `#10291770` light | Compact control, search, small group |
| G3 Liquid / `liquid` | `#27E5E1FF` dark, `#1E291770` light | Composer over a stable panel |
| G4 Smoked / `smoked` | Ink at 88%, or the directional social gradient | Navigation, conversation, social panels |
| G5 Obsidian / `thick` | Raised at 97% | Modal, picker, settings and critical text |
| G6 Cinema / `cinema` | `#E0090914` with white foreground, both themes | Sharing toolbar and waiting/paused status; no filter over video |

- **Light placement:** on the shorter viewport dimension `s`, place violet at (17%, −6%) with radius 0.94s and strength 23%, indigo at (78%, 37%) with radius 0.74s and strength 22%, amber at (92%, 100%) with radius 0.56s and strength 14%. Multiply by ambient intensity and by 0.42 in light mode. Presence reuses the poster seed at 0.26 intensity.
- **Reading surface:** dark social gradient `#D6322355`, `#E00D0E1C`, `#E0080914`, `#D938202B` at 0, 31, 74 and 100%. Light mode runs raised → base → canvas. Avoid placing glow directly behind metadata.
- **Reflection:** composite white at alpha 14/255 over the top left, pass through the base, and finish with 3.5% electric violet. Strong edge widths top/left/right/bottom are 1/0.8/0.6/0.4. A 2-pixel focus rim overlays the surface without moving content. Use a single hairline for a passive outline, not a second heavy frame.
- **Shadow recipes:** black at dark/light alpha, followed by `(x, y, blur, spread)`: E1 30/10% `(0,1,2,0)` for the composer, E2 35/12% `(0,8,24,-8)` for floating groups and send, E3 45/16% `(0,20,48,-12)` reserved for elevated overlays. No row shadows.
- **Blur budget:** default zero. Only if visible background detail warrants it, allow σ12–16 on navigation, 8–12 under a floating composer or sheet header, 10–14 for a small menu. The current room relies on tint instead. Never filter history, cells, video or transport. Reduced motion disables local filtering and uses a solid composite where applicable.

### Type and rhythm

| Role | Size / line height | Weight | Tracking or detail |
| --- | --- | --- | --- |
| Large / compact display | 48/54, 36/42 | 700 | −1.5, −1.0 |
| Page / section | 30/36, 22/28 | 700, 600 | −0.85, −0.4 |
| Room / panel | 18/24, 17/22 | 600 | −0.4, normal |
| Composer / message | 16/22, 15/21 | 400 | Normal, neutral |
| Control / author | 14/20, 13/18 | 600 | Neutral author tracking |
| Timestamp / reaction count | 12/16 | 400, 600 | Tabular numerals |
| Playback time / overline | 13/18, 12/16 | 600, 700 | Tabular time; overline +1.4 |

Use platform glyph fallback, not smaller text to fit translations. Preserve text scaling. Spacing steps: 2, 4, 8, 12, 16, 20, 24, 32, 40, 48, 64, 80, 96. Form column 480; standard sheet cap 560 where the existing layout uses it. Primary actions and reaction capsules are pills; context menus use radius 18, selected navigation and pack selectors 20, desktop panels 24, dialogs and major sheets 28, thumbnails 14–18. Related actions share stronger outside corners; independent actions do not share an outline.

## Room layout

| Available space | Composition and constraints |
| --- | --- |
| 390 × 844 portrait | Safe area → room header → conditional connection notice → black-backed picture → presence → top-rounded social panel → composer. Title takes remaining space and truncates before actions. Header insets 6/4/6/6, action targets 48. No fake grip. |
| 320 × 568 compact | Below 360 wide use two 28-pixel presence avatars instead of three 32-pixel avatars, then remaining count. Presence padding 12 × 6, gap 8. Keep search and microphone targets separate. Conversation gutter depends on local width, not device class. |
| Portrait sizing | Retain 16:9 capped at 36% of available height, 26% on a short reconnecting viewport, 43% while typing. The player owns fitting, gestures and transport. |
| Keyboard | With a bottom inset, existing mobile layout removes title, presence and tabs. Keep the picture and connection notice; resize the reverse history, not the text. Test 340 inset on 390 × 844 and 280 on 320 × 568. Restore chrome on close without resetting the draft, reply or player. |
| 844 × 390 split | In the compact landscape path from width 520, picture left, social panel right at 38% clamped to 254–364. Radius 24; room title and queue above tabs when not typing. Fullscreen returns all available space to the existing player. |
| Desktop, e.g. 1440 × 900 | From the existing 1024 breakpoint: header across the top, stage and presence on the left. A single social panel is 360. Together People uses 24% clamped to 248–288 and Chat 27% clamped to 272–324; gaps and vertical margins 8. Theatre hides panels. Keep the same content order as before. |

**Tabs:** 28 upper panel corners in portrait. Three equal targets at least 48 high, 18 icons, 6 gap, selected weight 700 vs 500. A 36-high tonal capsule and 28 × 3 marker move together. Keep “Chat •” when unread. When scaled 14 exceeds 18, prioritize the labels over icons. Preserve selected semantics and directional positioning.

### Conversation anatomy

- **Incoming:** 16 horizontal gutter, 12 below 360 panel width. A 34 avatar and 10 gap precede a flexible column. Cool author, 6 gap, local timestamp. Allow the name to ellipsize before the time. Leave 3 before the body and 4 before reactions. Rows get 6 above and below; system announcements get 8 on each side vertically with quiet horizontal rules.
- **Outgoing:** retain right alignment and “You”. Only ordinary text gets a small violet surface padded 12 × 8, corners 18 except the lower right at 7, with a single top highlight. Avoid enclosing a sticker in another bubble.
- **Quote:** 14 inset radius, 10 × 6 padding, directional 2-pixel violet rule and 8 inner gap. Show the original author and one ellipsized line or a 24 illustration. The active preview belongs immediately above the field, with the author, excerpt and independent 48 × 48 cancel target.
- **Content stress:** one character, one emoji and consecutive messages keep the same identity rhythm. Wrap multiple emoji, long unbroken words, literal URLs and paragraphs; do not create links or remove hard breaks. Use natural shaping for Hindi/English and RTL runs. Use seeded initials when images are absent. Preserve announcements and unconfirmed-message text instead of inventing a retry action.
- **Actions:** tap or long press opens the existing scrollable sheet with author, two-line excerpt, Reply and React. Double tap retains the purple-heart toggle. Reactions stay attached to the corresponding message and wrap, including four-digit counts.

### Composer and interaction matrix

The field has a 52 minimum height, 26 radius and a 22 reaction glyph. A separate 52-square send control has a 22 glyph and radius 18. Gap 8, outer insets 12 × 10, field padding 12 × 14. Below 200 available panel height use 3 vertical outer and 6 vertical field padding, remove the extra gap above reply, and keep the minimum targets. This reserves room for a recent line without changing the video.

| State | Visible result and invariant |
| --- | --- |
| Empty, resting | Quiet hint, soft upper reflection and existing send affordance. Whitespace does not submit. |
| Empty, focused | Violet cursor and overlaid 2 rim; no width or height jump. |
| Typing / selecting | Normal text color, system editing and selection handles, 30% accent selection. No simulated activity. |
| Replying / cancelling | Fade and expand the attached preview. Cancel clears the reply, not the text. Preserve focus request when replying. |
| Picker open | Sheet over dimmed room. Dismissal is not submission. A sticker may be a reply; a targeted choice toggles a reaction. |
| Keyboard opening / closing | Follow actual insets; keep send and cancel visible. Return the existing header and tabs when the inset clears. |
| Press / release | Send compresses to 96% and radius 14, then restores 18. Keyboard focus remains distinguishable from press. |
| Post-send | Existing accepted text path clears field and reply, retains existing focus rules and returns to latest. No new success toast. |
| Reaction failure | Preserve rollback and temporary live-region notice “Could not sync reaction. Change undone.” Do not replace the draft. |
| Large text | Let labels wrap or take priority; truncate metadata and excerpts only. Test scrolling and reachability, not just absence of exceptions. |
| Reduced motion | Immediate state changes for V3 transitions, no local blur, no entrance effect. Do not change functional timers. |

## Expressions and inventory

Reaction capsules have a 30-high visual minimum within a padded target of at least 48 × 48. Use horizontal padding 9, vertical 3, illustration 20 or native glyph 19, gap 4, tabular count 12 and wrap gap 5. Rest: thin tint, neutral count and hairline. Selected: tonal violet, 1 outline, stronger count, symbol at 108% and selected semantics. Focus: 2 rim. Keep the existing callback and optimistic state as the source of truth.

The draggable studio uses an obsidian foundation, existing title and close control, horizontally scrolling selectors, 16 side insets and 20 bottom padding inside the safe area. Cells are at least 50 square. Selected targeted reactions get a stronger outline. Faces use three columns, two below 280 content width or when scaled 14 exceeds 19; gaps 8, art 48–76. Badge art is 50; native grid glyphs are 26 with 5 × 6 gaps. The sheet scrolls rather than truncating the inventory.

**Stickers — six illustrated faces:** 😂 LOL (gold), 😍 Love it (pink), 😮 Whoa (blue), 😎 Smooth (mint), 😭 Feels (periwinkle), 😡 Rage (coral). Standalone art uses 88. Simplify highlights at small sizes; avoid contact shadows below 40.

**Four collections — 18 entries each, 72 total.** Badge symbols are included in the 72, not duplicates. Match whole strings, including variation selectors and zero-width joiners.

| Pack | Stored sequence | Custom badge mappings |
| --- | --- | --- |
| Cinema | 🍿 🎥 🎬 🎞️ 🎟️ 🏆 👏 🤌 🔥 👀 💯 😱 🤯 🫣 🥱 💀 🎭 📽️ | 🎬 Roll it · 🍿 Popcorn · 🏆 Peak cinema |
| Desi | 🪔 🪷 🦚 🪈 🥁 🛺 🏏 🥭 🫓 🍛 ☕ 🙏 🧿 💃 🕺 🧡 🤍 💚 | 🪔 Diya · 🪷 Lotus · ☕ Chai break |
| Afterglow | 💖 💜 🫶 🥹 💌 🦋 🌙 ⭐ 🌸 💫 🧸 💗 🥰 😘 💘 ❤️‍🔥 🌹 💞 | 💜 You got me · 🌙 Moon mood · 💫 Starstruck |
| Chaos | 🤡 🫠 🥴 🫡 👽 👾 🛸 ⚡ 🧨 🫨 🤪 😵‍💫 👻 🥶 🗿 😈 🤨 🤣 | Native fallback for all 18 |

## Presence and secondary surfaces

| Surface or state | Presentation |
| --- | --- |
| People | Preserve ordering. A 35 core plus 3.5 ring allocation on each side yields a 42 avatar. Host mark, role and status text, subtle speaking ring, 0.5 separator and the existing permission-gated menu. |
| Voice | Live microphone or speaking waveform, muted microphone, deafened headset, connecting hourglass and blocked lock. Pair icons with semantics. Differentiate host-disabled text, connection status and errors; keep volume, host controls and existing microphone behavior. Connected controls use 24 outer and 10 inner corners. |
| Sharing | Existing consent remains outside the stage. Waiting, error and paused messages use high-contrast cinema glass. Live frame remains unfiltered. Existing toolbar runs across the bottom or down the right, 10 inset, radius 26, scrollable 48 targets. Preserve resume, stop, moderation, reactions and visibility timing. |
| Welcome, discover and rooms | Reserve display type for brand and page entry. Keep poster hierarchy, seeded fallback, empty states and current recovery actions. Navigation floats as a smoked group with tonal selection. |
| Create and join | Emphasize the active field and the existing preview. Keep validation, room code, permissions, video detection and action order intact. |
| Profile and friends | Lead with identity, use connected preference groups and lightweight presence rows. Keep current theme and account options. |
| Search and queue | Keep search at the top and actions next to results. Queue uses 60 × 42 seeded poster art, radius 14, and a readable ordinal; no image fetch. |
| Settings and feedback | Use dense sheets, a separate danger area and short floating notices. Preserve confirmation, diagnostics, access restrictions and error copy. Player settings inherit common materials only. |

### Player review boundary

Review video first, then transport, time and progress, playback options, social chrome and transient notices. The following are acceptance checks on existing behavior, **not** claims of native playback verification.

| Existing state | What to inspect |
| --- | --- |
| Initial poster / resolving | Preserve artwork or black fallback and current source status; no false progress. |
| Buffering / synchronizing | Existing progress and sync indicators remain distinguishable, including on a white frame. |
| Playing, controls visible | Check top and bottom scrims, circular controls, elapsed time, buffered vs played track, settings and fullscreen contrast on bright, black and fast-changing frames. |
| Playing, controls hidden / paused | No new overlay intercepts wake gestures. Paused transport remains legible. Do not restart visibility timers. |
| Host / guest | Existing authority, disabled options and explanatory feedback remain evident. |
| Reconnecting / offline | Connection text and recovery action stay readable without covering transport or the composer. |
| Failure / retry | Preserve the actual failure and current retry affordance, without automatic UI retries. |
| Fullscreen / theatre | Retain fitting, system-bar behavior, gestures, surface identity and panel restoration. |
| Solo / promotion to shared | Keep current solo details and promotion action; no replacement controller or new route. |
| Room ended | Show existing termination feedback and exit path; do not leave interactive room chrome behind. |

## Motion and accessibility

| Interaction | Timing | Treatment |
| --- | --- | --- |
| Press / release / hover | 80 / 140 / 120 ms | Small compression, recovery, tonal feedback |
| Reaction / composer focus | 160 ms | Settle the illustration / illuminate rim |
| Tab / panel | 200 / 240 ms | Slide marker / transition existing content |
| Reply / new message | 180 ms | Height and fade / rise 4 from 70% opacity |
| Sheet entry / dismissal | 280 / 200 ms | Decelerate in, direct return |
| Route | 280 ms design target | Preserve platform and existing route transitions; no navigator override |

Standard curve `(0.2,0,0,1)`; emphasized `(0.05,0.7,0.1,1)` for larger visual changes. Only animate a newly appended latest message near the end; never replay history on scroll. No idle animation, delayed submission, or changes to the playback, network or reaction timers.

Check normal text at 4.5:1 and large text and meaningful non-text affordances at 3:1 against the **composited** background. Use at least 48-square targets, readable labels and selected state, keyboard-visible focus, logical traversal, meaningful illustration names and live failure feedback. Avoid color-only role or state changes. Verify font fallback, screen reader output, large text and safe areas on target devices. These thresholds are acceptance targets, not measured certification.

**Performance limits:** keep the reverse lazy list, isolate static paint with repaint boundaries, and reuse existing seeded artwork. No nested or per-row filters, full-screen animated opacity over playback, frame sampling, extra network requests, new dependencies or shader pipeline. Profile scrolling and live playback on hardware before claiming a frame-time improvement.

## Review and preservation checklist

Generate disposable review frames with `flutter test --no-pub --dart-define=WATCHTO_RENDER_ROOM=true --update-goldens test/room_visual_test.dart -r expanded`. Inspect `watchto-*.png` in the system temporary directory. Updating these files captures output; it is **not** a pixel comparison against an approved baseline. The mock room uses seeded artwork, simulated insets and available system fonts.

| Reviewed sample | Screenshot acceptance criteria |
| --- | --- |
| M01–M05, 390 × 844 dark | Picture above continuous conversation, distinct speaker sides, accessible reply and send, attached multi-reaction cluster. The inset area in M02 is not a rendered IME. |
| M06–M10, 390 × 844 dark | All five selectors reachable by scrolling; six faces, labeled badges, complete rows and intact combined emoji. |
| M11–M15, portrait | Compare selected tab, host vs member, voice controls, **paused** sharing, settings hierarchy and isolated destructive action. |
| M16–M19, 844 × 390 and 1440 × 900 | Inspect split → fullscreen → return, one and two side columns, no social panel over the fullscreen sample. Check actual surface continuity separately on hardware. |
| M20, 320 × 568 and 390 × 844 light | Empty/reconnecting, mixed Hindi and English, 1.55× scaling and reduced-motion samples. With 280 inset, a recent line, reply, cancel and send must remain visible. |
| Additional frames | Welcome, join, create, discover, rooms, queue, search and phone/desktop profile: check hierarchy, truncation, contrast and visible existing actions. |

`test/aurora_ui_test.dart` covers narrow mixed-script history, literal URLs, quotes, native and custom emoji, failure notice, selected reaction toggles, reaction count wrapping, short-panel reply space, whitespace rejection and clipped/disabled blur. Widget assertions do not substitute for reading every state on a device.

- [x] Review the changed files for UI-only scope; leave player widgets, Media3, media-kit, native surfaces, backend, services, models, app state and dependencies untouched.
- [x] Preserve message actions, focus and submission handlers, heart double-tap, sticker replies, toggles, failure handling and inventory. Keep unread, role checks, volume controls and sharing callbacks.
- [x] Run UI, Android surface, native playback and room lifecycle regression tests. Inspect mock compositions separately from the concept boards.
- [ ] Device review: real playback and synchronization, live sharing and consent, OS keyboard and rotation, platform font fallback, screen reader, final contrast and frame timing. No device was attached during this review.
- [ ] Review exceptional states not captured in the mock set, including actual offline/retry, guest restrictions and end-of-room transitions. Do not infer visual approval from a passing behavior test.
- [ ] Complete the separate two-hour analysis and 30-minute dedicated Markdown writing/review gates before formal sign-off.
