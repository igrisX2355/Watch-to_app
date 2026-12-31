# Living themes · animation coverage

Android and Windows share this matrix. Select **Prism Glass** or **Soul Nightscape**
in Themes. Each has independent motion and readability preferences in `appearance.v1`.
Soul Night remains the default on Android and Windows desktop; Classic, its brightness
preference and legacy Soul options retain their own paths. No new rendering dependency.

Living themes share one frame callback, rolling load estimates and one visibility
pass per scrolling viewport. Mesh neighbours, crystal outlines and moonlit rock
shades are reused. Room routes keep the native surface stationary; the compact
chat dock leaves barrage controls to fullscreen party playback. Appearance uses a
clipped frosted panel with a solid fallback.

Profile builds only: `adb logcat -s flutter` shows `SoulFrames` aggregates for
240 frames at a single display budget (microseconds). Compare identical scroll,
solo and party runs after warm-up. Over-budget UI or raster work is not measured
display FPS. The Android profile package `app.watchto.watchto.profile` installs
separately from Soul Watch. No automatic install.

## Quality and rendering

| Effective tier | Prism XYZ mesh | Dust / crystals | Night stars¹ / waves / spirits | Fire / fragments | Ambient target interval | Pane blur σ |
|---|---:|---:|---:|---:|---:|---:|
| Ultra | 216×40 | 128 / 10 | 330 / 350 / 15 | 92 / 106 | every vsync | 14 |
| Rich | 144×32 | 72 / 7 | 220 / 216 / 11 | 58 / 64 | 8 ms | 12 |
| Balanced | 120×20 | 36 / 4 | 140 / 132 / 8 | 38 / 34 | 16 ms | 8 |
| Performance | 72×14 | 12 / 2 | 76 / 56 / 5 | 18 / 15 | 33 ms | 0 |
| Reduced motion | 144×24 static | — | 155 / 154 / 7 static | — | asleep | 0 |

¹ Portrait budget, increased for landscape. Counts are workload limits, not measured fps.
Automatic starts Balanced. `LivingGovernor` compares smoothed max(build, raster) with the display
budget: eight accumulated late frames above 92% step down, 150 consecutive samples below
58% restore toward the selected ceiling. Performance is the adaptive floor. Pointer
pressure prioritizes interaction. OS disable animations or accessible navigation forces
still; high contrast or Readability uses solid panels with no backdrop blur.

`LivingStage` shares a clock across scene painters. `LivingPaint` isolates repaints;
offscreen, inactive and covered scenes suspend, preserving opted-in poses. Hidden tabs
exclude focus. Owners release timers, paths to listeners, typed buffers, vertex handles
and clock callbacks. Nightscape shares a lazily created glow atlas and nebula until the
last scene leaves. Shader preflight does not gate launch. No video frame sampling.

## Surface audit

**C** = `LivingControl` or `PrismAction`: reversible spring, press/stretch, magnetic
touch/pointer tilt, traveling highlight, shadow, keyboard/focus or selection response.
**E** = staggered `LivingEntry`. **L → S** = all four moving tiers above → static
material, focus and immediate state with no decorative motion. Disabled callbacks stay
guarded. Platform-owned system prompts, IME, window controls and decoding are not themed.

| Screen / interaction | Effect and implementation | Tier → fallback |
|---|---|---|
| Welcome, name, avatar, start, Themes | E cards, C field, six selected avatar actions, submit | L → S, validation retained |
| Fields, selection, clipboard, long press, IME | C field glint and `livingTextMenu` anchored adaptive entries | L → S, native editing |
| Prism Explore and Style, drag and hover | `LiquidMesh` pressure-deformed rotating XYZ ring, perspective, normals, specular and depth buckets; `LiquidLight` three-plane parallax, dust, crystal facets and caustics | L → S, solid option |
| Prism panes, hover, press, surface reveal | `PrismPane`, swept split-spectrum rim, refractive offset and `PrismReveal`; simulated dispersion, not ray tracing | L → S, no blur |
| Nightscape Home and Settings, arrival, touch, hover | `NightscapeWorld`, camera dolly and light; true projected XYZ obsidian ribbon, crags and rotating cracked asteroid with fading fire, sparks, smoke and reflected glow | L → S, still sky; once per launch behind UI |
| Nightscape sky, lake and room windows | Layered 2.5D aurora, fog, nebula, multi-depth stars, randomized streaks and showers, 83 s lunar conjunction, water shimmer, atlas bloom; static thumbnail scenery with live spirit | L → S |
| Nightscape room constellation and avatars | `_StarLink` follows visible visitors to Open rooms; identity-seeded `NightscapeSoul` breathes, blinks, floats, glows and responds to speech and emotion | L → S, accessible labels |
| Lobby, feature, public rooms, Create, Join, Browse, Discover, See all | E tiles, C links and room windows, `LivingSkeleton`, animated loading and result substitution | L → S, empty actions retained |
| Dock, rail, desktop island, keyboard, resize | `PrismDock` C, morphing glyph, sliding `LivingIndicator`, `LivingPage` perspective; semantic 3/4-tab mapping, indexed page retention | L → S, inactive pages muted |
| Appearance, preview, quality menu, close, drag, back | `LivingOverlay`, `PrismSheet`, C previews, checked tier choices, switches; `LivingRouteMotion` follows opening and reversal | L → S, system overrides |
| Profile, edit, preferences, theme return | Avatar Hero, E cards, C segments, switches, dialogs and Save/Cancel; brightness, player preferences unchanged | L → S, Hero off |
| Create, detect, privacy, lock, voice, preview, submit | Route tilt, E pane, C input/actions/segments/switches | L → S, loading and invalid guards |
| Join, paste code or link, resolve, change, confirm | C fields, raised result `LivingCard`, E buttons | L → S, existing resolver |
| Discovery and room search, filter, clear, link, retry, more, queue | Expanding `LivingSearch`, `LivingSkeleton`, C filters/footer and E keyed results, responsive lazy grids | L → S, original pagination |
| Room, theatre, tabs, invite, queue, settings, barrage | `PrismCinema` stationary player, animated dock, C toolbar and `LivingChange` glyphs; focus exclusion in hidden panes | L → S, player retained |
| Solo, back, party conversion, details | `LivingChrome` actions and E information scene separate from `RoomVideoSurface` | L → S, video outside transforms |
| Player, transport, seek, fullscreen, mic, speed, quality, captions, stats | C chrome, fixed slider glint, morphing controls, separate Windows Auto prompt, animated settings and popups | L → S, hidden actions ignore focus and input |
| Chat, send, type, scroll, reply, long press, keyboard | E messages and quotes, `LivingChatAtmosphere` local typing pulses and scroll trail, C composer and message sheet | L → S, drafts and scroll retained; no invented remote events |
| Reaction picker, stickers, category changes and cancel | C pack tabs, local selection notifier, `_CellTransform` and cached face artwork; no parent picker/chat rebuild on pack change | L → S, direct selection |
| Reactions, counts and live expressions | `LivingChange`, three pooled edge bursts, catalog and extended emoji recognition, actor-seeded `SoulCompanion` | L → S, counts remain |
| People, presence, moderation, confirmation | E participant cards, C menus, `LivingMenuScope` route clock, focus and status changes | L → S, role guards |
| Voice, mute, deafen, join, volume, Windows audio devices | `PrismPresence` and `LivingVoiceSignal` use live permitted levels; C mic, device choices and fixed volume rail | L → S, static state labels |
| Friends, requests, invites, copy, accept, decline | `PrismSocialActivity`, E rows, C actions and fields, route-bound overlay | L → S, service gates |
| Room settings, switches, leave, end, cancel | E rows, C actions, animated confirmation | L → S, original callbacks; existing Mute all placeholder is not a new moderation function |
| Queue, play next, select, remove | `PrismRoomSheet`, E entries and C guarded host actions | L → S |
| Screen share consent, pause, stop, return, fullscreen, chat, reactions | `LivingOverlay` and C toolbar separate from frames, five bounded pointer-transparent emoji; pause clears stale frame | L → S, still emoji expire after 1.8 s |

See `LIVING_CHECKPOINT.md` for evidence and device limitations. This is an implementation
audit, not a claim that every backend outcome or physical display was exercised.
