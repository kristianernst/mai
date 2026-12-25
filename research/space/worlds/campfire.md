# Campfire Sky

The most magical night of somebody's childhood: the Milky Way over pines, a campfire just outside the lower left corner, fireflies all over the meadow. Folk, country, singer-songwriters.

**The one idea:** sparks leave the fire, slow down, turn from gold through coral, rose and violet, go out, and come back on as stars.

## What's in the picture, from far to near

1. The night sky, which turns slowly around one point at the upper left. Stars from orange to blue, few bright ones, many faint ones. On every beat some of the bright ones flare up, each time others.
2. The Milky Way, to the right of the head so the face has calm sky behind it: gold in its heart, rose clouds of hydrogen, blue young stars, dust that swallows blue before red.
3. Airglow: green above the hills, red over it, violet where the red ends.
4. Two wooded hills with mist, and a small tent with the lamp on. It gives the night its size.
5. A meadow of single blades with dew, and pines at both edges, a little out of focus.
6. Fireflies at four depths.
7. The dancer: firelight on the left from below, cold shimmer on the other side.
8. In front: the tips of large flames, embers, fireflies out of focus, grass close to the lens.

## What the music and the dancer do

| When | Picture |
| --- | --- |
| Beat | The flames lean, late and softly. A wave of light runs through the fireflies |
| Bar | Between none and five sparks, by chance, in another wind each time. One gust through the grass |
| Every 4 bars | A fireball, in songs with some energy |
| Every 8 bars | A log falls and a fountain of sparks goes up |
| Held breath | The fire sinks to embers, the fireflies go dim, the stars come out |
| Drop | The fire flares first. A wave of colour leaves the point of the shooting stars, and the sky, the stars and at last the fireflies light up as it passes. Stars draw long arcs for a bar. Three great meteors, one after the other, with a trail that drifts |
| A quick hand | Writes with sparks that change their hue as they age |
| A hand that rests | Fireflies come to it |
| Friends | Up to four people. Everybody gets firelight, a shadow and fireflies, and writes in a hue of their own |

## Good to know

- All hues come from the song's five colours through `magic()`, so they turn with the key. Only fire and fireflies keep their own.
- No small shooting star crosses a face, nobody's.
- `woken()` is the light of the drop. Everything that gets brighter at the drop multiplies with it, except the fire, so the light travels.
- The drop reads its time from `mood.z`, a straight line over eight beats.
- Every spark star has a column to itself, so a pixel looks at one per bar and not at all of them. Keep it that way, it was the largest single cost.
- Low quality (under 0.55) skips the dense faint star field, extra Milky Way detail octaves, airglow ripple textures, two firefly depths, dew, half of the small meteors and rising sparks, and switches hand trails and body rim to register-only approximations. The Milky Way, bright stars, drop arcs, tent, fire, and fireflies all keep their shape, so nothing jumps.
- Hand writing uses `f.reach[h]` for 1-load rejection, full 16-point Hermite refinement with noise tearing and cell sparks for 1–2 dancers, and a 2-segment register-only ember ribbon for 3–4 dancers or low quality.
- In a silent song (`f.sound.w` and `f.mood.x` near 0), fire flicker, firefly beat waves, star beat flares, and spark intensity settle gently (`heard(f)`), keeping the night lit while calming motion.
- `// echoes: 0.2`. More than that, and the copies stand in front of the sky.

## Cost & Check

Verified with `check.sh --again campfire` (1398x2034, normalized to quiet Mac, ±3%): **5/5 `ok`** (zero STOPs, zero LOOKs).

- **Flashes:** `ok` (1 a second, 54% at once)
- **Faces:** `ok` (95–140% light, colour 9)
- **Speed:** `ok` (96% · 1.11 full / 0.716 thin — 60 fps `thinner` · `half` on change)
- **Flaws:** `ok` (none — black dot, off-beat jump, bands, shimmer, loops all clear)
- **Stillness:** `ok` (rest 10%, silent 88%)

| | back (<= 0.350) | aura (<= 0.120) | front (<= 0.080) |
| --- | --- | --- | --- |
| Usual | 0.287 | 0.074 | 0.039 |
| Drop | 0.337 | 0.092 | 0.045 |
| Four people | 0.332 | 0.119 | 0.075 |
| Quality 0.4 | 0.244 (72%) | 0.052 (57%) | 0.028 (62%) |

## Film

- `/Users/kristianernst/.t3/projects/mai/build/verify-artifacts/space/campfire-drop.mp4` (1080x1920, 16 s, `--from 14 --song drop`)

## For the cut-out

With `--people 2` and `4` a leg of the second dancer shows the old room (picture 6.6 s from 14).
