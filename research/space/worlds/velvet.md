# Velvet

Soul, R&B, gospel, neo soul. File: `velvet.metal`. Round four (5/5 `ok` pass), 23 December.

**The picture:** shot silk that hangs in space. One heavy velvet drape on the left with grand folds and a softly backlit swinging lower hem around 80 % height, a finer cloth behind the dancer flowing out over the floor, mist behind that, and high on the right a gap with sharp stars and one soft far galaxy. Where the cloth ends it falls to gold dust.

## How it works

- **Three sizes of folds:** heavy (`i == 2`, with broad envelope modulation and a swinging backlit lower hem), fine (`i == 1`) and distant mist (`i == 0`, replaced by a soft plum mist wash at quality `<= 0.6`). They are drawn from near to far and stop where nothing shows through.
- **Light:** the crisp white-gold star stands behind the upper back and rises quickly over the shoulder on the first beat of the drop. Once a bar a broad light walks through the folds from right to left, and every two bars a breeze goes through the cloth.
- **Sway (`make_sway`, `hips`):** frame-invariant hip weights precomputed once per fragment, 0.08 beats late, resting at the sides and falling through the middle.
- **Shot silk:** `dye()` runs from midnight over violet, ruby, rose and coral to amber; the steep side of a fold shines violet and peacock blue.
- **Drop:** `procession()` leads teal, midnight, violet, magenta, ruby, coral and gold through the cloth from the floor to the top, starting 0.58 s after the drop.
- **Fast hands & 4-person scaling:**
  - `stirred()` uses `f.reach[h]` early-out and quartic falloff (zero `exp()`), checking a single peak-age sample per hand for 3–4 people so 4-person `back` stays flat (`0.300 ms`).
  - `aura` rejects pixels outside `d < 0.22` and all `f.reach[h]` boxes immediately, uses lean `star_light()`, finds the winning silk stroke in one pass (with `f.reach[h]` early-out and adaptive stride for groups), and evaluates torn velvet-silk ribbons + cream/peacock sparks once per pixel.
  - `face_calm()` gently quiets `aura` and `front` around all active `f.heads` while the crisp white-gold star keeps `light_lamp` warm-neutral, holding face tint at 11 steps across light, medium, and dark skin.
- `// ground: none` (the cloth is the floor). `// echoes: 0.18` (removes grey-glass ghosting near raised arms while keeping subtle motion echoes).

## Checks & Cost (`check.sh --again velvet`)

| Flashes | Faces | Speed | Flaws | Stillness |
| --- | --- | --- | --- | --- |
| **ok** 1/s, 54% at once | **ok** 94–144% light, colour 11 | **ok** 84% · 0.98 thinner · half | **ok** none | **ok** rest 2%, silent 84% |

Fair GPU costs at 1398×2034 (`cost.json`, layers at half res):

| Layer | Limit | Usual | Drop | 4 people | Quality 0.4 |
| --- | --- | --- | --- | --- | --- |
| `back` | 0.350 ms | 0.289 ms | 0.295 ms | 0.300 ms | 0.186 ms (63%) |
| `aura` | 0.120 ms | 0.059 ms | 0.087 ms | 0.105 ms | 0.051 ms (59%) |
| `front` | 0.080 ms | 0.057 ms | 0.057 ms | 0.057 ms | 0.008 ms (14%) |
| Whole picture | 0.800 ms | — | 0.984 ms full | — | 0.636 ms thin |

## Verified

- `check.sh --again velvet`: **5/5 `ok`**, zero STOPs, zero LOOKs.
- Inspected stills at 540×960: `--people 2`, `--people 4`, `--footage /tmp/juju-space-bench/lead`, `--quality 0.4`, and full `sheet.jpg` across 9:16, 3:4, 1:1, 4:3, Reduce Motion, silent song, and 3 skin tones in bright & dark rooms.
- Film rendered: `/Users/kristianernst/.t3/projects/mai/build/verify-artifacts/space/velvet-drop.mp4` (16 s drop clip).
