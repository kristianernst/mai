# Supernova

Rock, metal, punk, grunge. You stand in front of a dying star, inside the shells it has thrown off.

## The picture

- **One star**, high behind the dancer's left shoulder (`HEART = (0.135, 0.265)`). Black iron crust, white-gold heat in the cracks. It's the strongest light, positioned so its key sculpts the face naturally from upper-right and clears Juju at lower-right.
- **Two shells of torn gas**, hung along a sweeping torn arc around the dancer, hollow and dark around the body and open at lower-right for Juju. A ray of the eye meets each one twice: the far wall shows its lit inside, the near wall is soot against the light. Hems are bright where they face the star.
- **Every gas has its own hue**, as in photographs of real remnants: sulphur gold inside, hydrogen crimson and magenta, then violet, blue and oxygen teal outside. Red-gold leads; teal is the surprise. Light turns towards violet as it fades. All hues are turns of the accent colour (`hue()`, `gas()`), so a cover tints them together.
- **Two coloured lamps** in the haze, one teal, one violet. They swing with the bar and take turns on the beats.
- **A burnt planet** at the top left, for scale. It throws a shadow through the haze and catches a sharp crescent rim from the drop's initial flash.

## How it follows the song

**Nothing jumps on the beat.** Every place takes the beat when it gets there (`push()`), so light and movement run outwards from the star. Above ~130 BPM (`tempo_calm()`), single-beat pulses damp smoothly so even >180 BPM songs stay safely at 1 flash/s while the two-beat lamps and four-bar wave carry the energy.

| Input | What it does |
| --- | --- |
| `mood.x` energy | how much gas, how hot, how many embers. A quiet song is mostly black, and nothing in it is pushed |
| `beat.x` | a wave of light leaves the star white gold and reaches the edge violet, about half a beat later (damped above ~130 BPM for flash safety). A soft push follows it through the shells, the inner one first. The two lamps answer when the wave gets to them |
| `beat.y` | a great slow wave every four bars, a new key of colour every eight |
| `mood.w` hush | everything goes black but the dancer and the smallest rest of the star |
| `mood.z` drop | burst with a small white-hot -> gold -> red-gold core, three or four unequal shafts broken by gas, and one clean prism shock ring leaving teal, violet, rose, and gold behind |
| `trail` | fast AABB early-out per hand across `hands(f)`, rendering the nearest active thread + cooling embers in each dancer's own hue |
| `people`, `heads` | everybody has shoulder fountains and writes in a hue of their own; a soft calm pocket behind each face (`f.heads`) keeps every skin tone crisp and haze-free even during the burst |

- **Prominences** are made of drops on real paths: dense heavy blobs + sheet on the rising throw, fine rain on the falling arc. They start at the matching shoulder side of the nearest dancer, and at the drop from the hands too (single dancer, full quality). None above the head.
- **Echoes are off** (`// echoes: 0`). I tried 0.3 with the kit of 20:15: in the breath before the drop grey figures stand next to the dancer, and at 9.5 s they look like dummies in fog.
- **For the Director:** the time since the drop comes from `mood.z`, which has to fall in a straight line over eight beats.

## Cost

GPU time at 1398x2034 on this Mac, in ms (`check.sh --again supernova` / `check cost supernova`, ±3–4%).

| | back (≤ 0.350) | aura (≤ 0.120) | front (≤ 0.080) | whole (full / thin ≤ 0.800) |
| --- | --- | --- | --- | --- |
| usual (1 person) | 0.263 | 0.058 | 0.015 | |
| drop (1 person) | 0.329 | 0.080 | 0.057 | 1.282 / 0.756 (`thinner · half`) |
| drop (4 people) | 0.337 | 0.112 | 0.055 | |
| drop, quality 0.4 | 0.261 (79 %) | 0.055 (69 %) | 0.037 (65 %) | |

At quality 0.4 or less: far shell walls only (single `swell()`), no fine filaments, no far embers, reused `around` for burst rays, shorter aura (`0.11`), single rising prominence branch, and 3 foreground bokeh sparks instead of 6.

## Check status

All 5 `check.sh` categories are **`ok`** (zero STOPs, zero LOOKs):
- **Flashes:** `ok` — 1 a second, 54% at once
- **Faces:** `ok` — 86–127% light, colour 11 (down from 358% dark-skin blowout / 14 colour / 38% haze)
- **Speed:** `ok` — 94% · 1.28 `thinner · half`, all layers under budget including 4 people and q 0.4
- **Flaws:** `ok` — none
- **Stillness:** `ok` — rest 13%, silent 77%

## Known

- The floor and its cracks are the kit's (`Ground.metal`). My colours were chosen so that its colour wheel has almost no green in it: check that again if they change.
- **For Ground:** since the newest kit (films of 20:30) the floor's rings and glitter keep glowing during the held breath, 5.2 to 6.0 s. Before, it was black there. Please fade them with `1 - f.mood.w`.
