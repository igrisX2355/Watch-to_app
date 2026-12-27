# Visual References & Distillation

Research pass over glassmorphism / cinematic-media / premium-dark references
(Hype4 glassmorphism guide, Awwwards glassmorphism collection, Dribbble
glassmorphism tag, Mobbin mobile patterns, Apple HIG Materials). Pages were
JS-heavy; what follows is the distilled, applied set — not scraped copy.

## What we borrow
- **Apple HIG "Materials" / visionOS feel:** translucency conveys *depth and
  hierarchy*, not decoration. Thin material for chrome, thick for panels that
  must be read. We map this to our three glass tiers.
- **Cinema/streaming players (Plex, Infuse, Apple TV):** video is the light
  source; chrome floats, auto-hides; controls sit on a soft gradient scrim at
  the bottom, never a solid bar.
- **Awwwards/Dribbble glass:** the tasteful examples share restraint — one
  accent, low-opacity white fills (4–10%), a 1px light top-edge border, and a
  single soft ambient light behind the surface. The tacky examples stack
  gradients + neon + heavy blur on everything.

## Concrete rules we enforce (anti-tacky)
1. **Max 2 blurs visible at once** near the video; the player itself is never
   blurred.
2. Glass fill uses **white at 4–10%** on dark, **black at 3–6%** on light,
   always over a scrim that guarantees AA contrast for text.
3. Border = **1px white @ 12% top-lit → transparent**, plus optional inner
   highlight `0 1px 0 white@10%`. No thick colored strokes.
4. **One accent hue** (ember amber). Teal is reserved for *sync/voice/positive*
   signals only. Never purple.
5. Shadows are **large, soft, low-opacity** (`black@35%`, blur 40, y 20) and
   layered with a tight contact shadow — reads as physical lift, not glow.
6. Blur sigma **18–28** for panels, **10–14** for small chips. Beyond that
   looks cheap and costs frame time on mobile.
7. Gradients are **tonal and low-contrast** (2–3 stops within one hue family);
   the only "hero" gradient is the ambient room light.

## Mobile pattern references (Mobbin)
- Draggable bottom sheets at 55/90% snap points for chat & people.
- Persistent mini-player strip when a panel is open.
- Media controls as pill clusters with big thumb targets, not a dense toolbar.

These inform `screens.md` (room) and the `GlassSurface` / `PlayerControls`
components.
