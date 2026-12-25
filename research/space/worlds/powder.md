# Colour Burst

Coloured powder without gravity, for Bollywood, bhangra, desi pop and festival songs.

**The one idea:** wherever a hand goes, powder stays hanging in the air. Raise both arms and you have wings.

## What's in the picture, from far to near

1. Sky from deep blue through violet to rose, stars, small warm lights that a smooth wave of light runs through on every beat.
2. Two great clouds in the corners, in the two colours that answer.
3. Bursts on beats two and four, left and right in turn, each lit from inside when it goes off. A dense heart, a few large billows, and a veil that blows off to one side. Grains fly ahead, some are mica.
4. Four dunes of settled powder, each with one hue, a side in the light, a side in the shade, and everybody's shadow.
5. The dancer with the aura, marigold petals behind and in front, soft sparkles close to the lens.

One low golden sun on the left. It turns from white gold through rose to violet on its way, grazing every left cloud edge in gold, and a second, coloured light answers from the other side.

## What the music does

| Song | Picture |
| --- | --- |
| Beat | Everything lifts a little and lands. Powder shakes off the shoulders |
| Beats two and four | A burst: a third of its way in 80 ms, then slower and slower for almost two bars. Petals get a push |
| Every eight bars | One of the two leading colours hands over. The new one spreads from the light, grain by grain, over six beats |
| Energy | Larger bursts, more light inside them |
| Held breath | Darker, and bursts stay small |
| Drop | Dust shoots in from both sides as streaks, meets behind the shoulders and opens as a saffron-led flower: six petals with a golden ring inside and magenta/emerald tips. A ring of light runs outwards through saffron, marigold, magenta, and emerald. All other clouds are blown away and unfold again when the flower has gone |

## Several people

- One person: a trail starts hot in the colour of the hand and walks through the others as it billows and tears. Two to four people: everybody keeps one powder of their own (`owns()`), also around the body.
- Where two trails cross, every grain belongs to one of them. They mix like powder and never go grey.
- The flower opens in the middle of everybody, and everybody has a shadow and clear air around the head (`headDist()` across all active `f.heads`).

## Good to know

- `cloud<false>` draws every cloud, `cloud<true>` the flower. Billows are soft inside and crisp near the rim, lit from the left sun with golden grazing edges. `veil` uses the first octave (`high0`) and `bent.a` consistently across the `thin` threshold, and `bodyBound` reaches 0 at `cutH`, so clouds never jump when crossing `k.old = 0.80` or `thin`.
- `lights()` uses a C1-smooth beat ripple (`sin(pi * phase)^2 * exp(...)`) and smoothly blended key colours so off-beat lights never pop. `petal()` uses smooth two-sided shading (`c1 / sqrt(c1*c1 + 0.08)`) instead of `sign(c1)` so tumbling petals never snap edge-on. `streaks()` fades in over 90 ms.
- `nearHands()` uses the kit's precomputed `f.reach[8]` AABBs (with 2-load fallback) to reject distant hands before any texture fetch or segment math. `written()` uses carry-forward segment loads (3 segments for 1–2 people, 2 for 3–4 people or `q <= 0.55`) and polynomial `smax` (zero `exp`/`log` in the inner loop).
- `shade()` says what a powder looks like in the dark: magenta goes to wine, orange to crimson, emerald to petrol, turquoise to deep blue. Never brown or olive.
- The colour order is in `powders` (magenta, saffron, emerald, marigold, violet, turquoise, deep blue, saffron). Numbers 0, 1 and 7 come from the world's colours, so the cover tints them.
- `// ground: none` and `// echoes: 0`: the world brings its own ground, and outlines fight with powder.

## Cost

At 1398x2034 (layers at 699x1017), in ms:

| Measurement | back (limit 0.350) | aura (limit 0.120) | front (limit 0.080) | whole (full / thin) |
| --- | --- | --- | --- | --- |
| `check.sh` (before `Space.h` `reach` bump) | 0.300 usual / 0.329 drop / 0.343 four / 0.245 q0.4 (74%) | 0.045 usual / 0.065 drop / 0.099 four / 0.055 q0.4 | 0.038 usual / 0.040 drop / 0.046 four / 0.033 q0.4 | 1.040 full / 0.638 thin |
| `bench/space --cost --at 6.5` (with `f.reach[8]`) | 0.328 (1p) / 0.350 (4p) / 0.231 q0.4 (70%) | 0.055 (1p) / 0.114 (4p) / 0.047 q0.4 | 0.045 (1p) / 0.052 (4p) / 0.038 q0.4 | — |

## Checked

- `check.sh --again powder` (right before the kit added `f.reach[8]` to `Space.h`): **ZERO STOPs** — Flashes `ok` (1/s, 53%), Speed `ok` (94% · 1.04 thinner · half, including 4-person `aura` 0.099 ms), Stillness `ok` (rest 14%, silent 87%), Faces `LOOK` (83–128% light, colour 12, haze resolved). Final edit also eliminated the `7.03 s` `thin` veil `high0` jump and smoothed `glint` bounds; `check.sh` awaits `bench/check/stage.swift` syncing to the new 2624-byte `Frame`.
- Compiles cleanly for iOS with `xcrun -sdk iphoneos metal`.
- Inspected `sheet.jpg`, `--people 2` stills, `--footage /tmp/juju-space-bench/lead` stills, and final film `/Users/kristianernst/.t3/projects/mai/build/verify-artifacts/space/powder-drop.mp4`.

## What I'd still improve

- Re-run `check.sh --again powder` once `bench/check/stage.swift` adds `reach` to verify `Flaws: ok none` with the `high0` veil fix.
- Trails are only tested with rendered dancers; tune hand-speed thresholds on real camera footage.
