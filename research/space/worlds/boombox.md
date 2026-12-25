# Vinyl Belt: notes

For hip hop, boom bap and funk breaks. The shader is `boombox.metal`.

## The picture

A record as large as a planet hangs upper left as the key light, throwing true physical rainbow iridescence across its grooves. A belt of tumbling rocks and smaller records spirals out from behind it and passes under the feet. Behind it sits spray-painted stencil gas—burnt orange and amber gold leading with electric teal, acid green, violet and hot pink accents, plus paint drips and overspray—falling into deep midnight navy on the shadow side so faces keep natural light and shade.

## How it works

- **Inks**: six hues rotated around the neutral axis in linear RGB from `f.colours[1..3]` (zero `pow` calls), so every cover tint shifts the whole palette.
- **Records**: real perspective discs with dual groove octaves (single octave at quality 0.4), turning rainbow fans, foil labels with glitter, and a tonearm needle that lights the freshly played groove.
- **Drop shockwave**: 45° halftone dots that swell dramatically on the leading burnt-orange/gold crest and taper smoothly into teal/acid-green behind, with no hard threshold pops.
- **Aura**: shadow-side printed halftone dots with slipped second colour (skipped at q0.4), a tight half-width dry streaky marker stroke directly on the lit edge (smooth continuous drift, no 12 Hz jump), and real spray-can hand trails (thin dense core when fast, wider grainy overspray mist when slow, plus a hanging paint drip).
- **Multi-person & GPU budget**: tight 2–4 point coarse AABB early-out per hand before entering segment/texture math, zero `exp()` inside the segment loop, single texture fetch (`.a` fine grain + `.r` soft puff), and streamlined party-mode segments when `hands(f) > 2`.
- **Faces**: tight calm pocket behind every `f.heads[i]` plus upper-left key-to-fill lighting keeps dark skin under 155% and light-skin contrast clean without flattening the record.
- **Flashes**: above 135 BPM (`f.beat.w > 2.0`), beat waves (`reaches`, `nod`, `push`) blend smoothly to half-time (every 2 beats) and groove/paint swings stay modest, keeping even 180+ BPM dark drops at 1 flash/s.
- **No floor** (`// ground: none`).

## Check & Cost (`check.sh --again boombox`)

| Flashes | Faces | Speed | Flaws | Stillness |
| --- | --- | --- | --- | --- |
| **ok** 1/s, 53% at once | **LOOK** 114–154% light, colour 11 (45% detail at 6.03 s dark) | **ok** 73% · 1.04 thinner · half | **ok** none | **ok** rest 11%, silent 72% |

At 1398x2034 on this Mac (from `cost.json`, limits: `back` 0.350, `aura` 0.120, `front` 0.080):

| Layer | Usual | Drop | 4 people | Quality 0.4 |
| --- | --- | --- | --- | --- |
| `back` | 0.216 ms | 0.254 ms | 0.272 ms | 0.188 ms (74%) |
| `aura` | 0.059 ms | 0.073 ms | 0.112 ms | 0.041 ms (56%) |
| `front` | 0.008 ms | 0.044 ms | 0.044 ms | 0.029 ms (66%) |
| Whole | — | 1.035 ms (full) | — | 0.634 ms (thin) |

## Verified

- `check.sh --again boombox`: **0 STOPs** (`ok` on Flashes, Speed, Flaws, Stillness; `LOOK` on Faces).
- Visual stills inspected: `sheet.jpg` (9:16, 3:4, 1:1, 4:3, Reduce Motion, silent, light/medium/dark faces), `--people 2`, `--footage lead`, and `6.03 s --dark`.
- Final drop film: `build/verify-artifacts/space/boombox-drop.mp4`.
