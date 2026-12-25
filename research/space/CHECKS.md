# Checks: is every world safe, quick and free of flaws?

**Before you finish, check your world yourself:**

```sh
/Users/kristianernst/.t3/projects/mai/research/space/bench/check/check.sh supernova
```

It takes about 15 seconds, longer when the Mac is busy. You get a table, what to change and where, and a sheet with pictures in `/tmp/space-check/supernova/sheet.jpg`. Several names work too, no name checks all 20. A world that hasn't changed keeps its result, `--again` in front checks it anyway.

**STOP** is over a limit and must change. **LOOK** means: see for yourself, your eyes decide. **ok** is ok.

| Column | What it measures |
| --- | --- |
| Flashes | The most flashes in one second in any 10° of what one sees, and how much of the picture flashes at once. More than 3 is too many. Counted by WCAG 2.3.1 and ITU-R BT.1702-3: a tenth of full brightness up and down again, or to and from saturated red, over a quarter of the view. Changes between opposite colours count here too, although no standard asks for it. Tried with the start, the drop, 180 BPM, a drop at 180 BPM in the dark, and a passage in and out |
| Faces | How much of its light a face keeps in light, medium and dark skin, against the camera's own picture, and how far its colour moves (10 is easy to see) |
| Speed | Your slowest layer as a share of its limit · the whole picture in ms in its worst second, and what a phone does with it · the same while two worlds like yours run. *full*: everything, 60 pictures a second. *thinner*: the engine takes away details and pixels. *half*: 30 a second. *off*: it gives up on space |
| Flaws | Bands, shimmering lines and stars, broken numbers, black dots, straight edges, loops, jumps between two pictures, empty sides in 3:4, 1:1 and 4:3, and whether it's still there after a quarter of an hour |
| Stillness | How much still moves with Reduce Motion, and how much light is left in a silent song |

**How sure is the speed?** Not very. A phone needs about 10 times as long as this Mac at best, and up to 20 when it's warm, so expect one step worse than the table says. The Mac is shared, which can only make a world look slower, never faster. So the check measures until the quickest runs agree, tries again later when something is over, and keeps the smallest number. A layer a few percent over its limit may be fine. Only a phone can tell.

## All worlds, 23 December at 21:01

| World | Flashes | Faces | Speed | Flaws | Stillness |
| --- | --- | --- | --- | --- | --- |
| [Arcade](#arcade) | ok 1 a second, 54% at once | **STOP** 95–258% light, colour 13 | **STOP** 141% · 1.46 half · off | **STOP** 1 found | ok rest 2%, silent 78% |
| [Aurora](#aurora) | ok 1 a second, 54% at once | LOOK 132–199% light, colour 13 | **STOP** 323% · 1.64 half · off | ok none | ok rest 8%, silent 77% |
| [Vinyl Belt](#boombox) | LOOK 3 a second, 23% at once | **STOP** 121–221% light, colour 8 | **STOP** 153% · 1.04 thinner · half | **STOP** 1 found | ok rest 9%, silent 59% |
| [Candy Galaxy](#bubblegum) | **STOP** 4 a second, 21% at once | **STOP** 126–262% light, colour 11 | **STOP** 126% · 1.28 half · off | **STOP** 2 found | ok rest 4%, silent 57% |
| [Campfire Sky](#campfire) | ok 1 a second, 54% at once | LOOK 126–186% light, colour 6 | **STOP** 141% · 1.39 half · half | LOOK 2 found | LOOK rest 11%, silent 94% |
| [Eclipse](#eclipse) | ok 1 a second, 54% at once | **STOP** 117–149% light, colour 8 | **STOP** 128% · 1.22 thinner · half | LOOK 1 found | ok rest 6%, silent 54% |
| [Fireworks](#fireworks) | ok 1 a second, 52% at once | **STOP** 119–204% light, colour 11 | **STOP** 183% · 1.44 half · off | ok none | ok rest 8%, silent 66% |
| [Midnight Ring](#midnight) | ok 1 a second, 54% at once | **STOP** 122–171% light, colour 7 | **STOP** 114% · 0.90 thinner · half | **STOP** 1 found | ok rest 4%, silent 74% |
| [Mirrorball](#mirrorball) | LOOK 3 a second, 11% at once | **STOP** 110–176% light, colour 11 | **STOP** 151% · 1.30 half · half | **STOP** 3 found | ok rest 6%, silent 65% |
| [Orrery](#orrery) | ok 1 a second, 54% at once | **STOP** 125–241% light, colour 8 | **STOP** 111% · 1.26 half · half | LOOK 1 found | ok rest 3%, silent 71% |
| [Colour Burst](#powder) | ok 1 a second, 53% at once | **STOP** 113–206% light, colour 13 | **STOP** 137% · 1.16 thinner · half | **STOP** 1 found | ok rest 13%, silent 86% |
| [Pulsar](#pulsar) | ok 1 a second, 54% at once | **STOP** 96–128% light, colour 14 | **STOP** 161% · 1.44 half · off | **STOP** 2 found | ok rest 0%, silent 42% |
| [Still Rain](#rain) | ok 1 a second, 53% at once | LOOK 119–165% light, colour 8 | **STOP** 150% · 1.24 thinner · half | ok none | ok rest 14%, silent 70% |
| [Retro Sun](#retrosun) | ok 1 a second, 53% at once | **STOP** 121–245% light, colour 12 | LOOK 88% · 1.24 thinner · half | ok none | ok rest 4%, silent 47% |
| [Snow Globe](#snowglobe) | ok 2 a second, 54% at once | LOOK 124–148% light, colour 12 | **STOP** 112% · 1.30 thinner · half | ok none | ok rest 13%, silent 92% |
| [Stardust](#stardust) | ok 1 a second, 54% at once | **STOP** 116–150% light, colour 9 | LOOK 98% · 1.15 thinner · half | ok none | ok rest 7%, silent 69% |
| [Supernova](#supernova) | LOOK 3 a second, 13% at once | **STOP** 108–358% light, colour 14 | **STOP** 138% · 1.54 half · off | ok none | ok rest 8%, silent 64% |
| [Twin Suns](#twinsuns) | ok 1 a second, 54% at once | **STOP** 116–197% light, colour 13 | LOOK 97% · 0.92 thinner · half | ok none | ok rest 10%, silent 95% |
| [Velvet](#velvet) | ok 1 a second, 54% at once | **STOP** 116–223% light, colour 11 | **STOP** 114% · 1.28 thinner · half | ok none | ok rest 2%, silent 84% |
| [Deep Blue](#whale) | ok 1 a second, 54% at once | LOOK 113–212% light, colour 8 | **STOP** 195% · 1.73 half · off | LOOK 1 found | LOOK rest 11%, silent 90% |

## Readiness & STOP failures

- **Clean & ready (0):** none
- **LOOK only — no STOPs (0):** none
- **STOP — must fix (20):** Arcade (Faces, Speed, Flaws); Aurora (Speed); Vinyl Belt (Faces, Speed, Flaws); Candy Galaxy (Flashes, Faces, Speed, Flaws); Campfire Sky (Speed); Eclipse (Faces, Speed); Fireworks (Faces, Speed); Midnight Ring (Faces, Speed, Flaws); Mirrorball (Faces, Speed, Flaws); Orrery (Faces, Speed); Colour Burst (Faces, Speed, Flaws); Pulsar (Faces, Speed, Flaws); Still Rain (Speed); Retro Sun (Faces); Snow Globe (Speed); Stardust (Faces); Supernova (Faces, Speed); Twin Suns (Faces); Velvet (Faces, Speed); Deep Blue (Speed)

### STOP: Flashes (1)

- **[Candy Galaxy](#bubblegum)**: 4 a second, 21% at once — 4 flashes in one second in the fastest song, three are allowed. The second ends at 3.93 s, bottom right, p (0.11, -0.30). At most 13% of the picture at once. `--song fast --bpm 180 --veil 1 --from 28` 4 flashes in one second in the drop at 180 in the dark, three are allowed. The second ends at 8.98 s, bottom, p (-0.08, -0.30). At most 21% of the picture at once. `--song drop --bpm 180 --dark --veil 1 --from 18`

### STOP: Faces (15)

- **[Arcade](#arcade)**: 95–258% light, colour 13 — The face gets 2.58 times as bright (dark skin, 6.20 s). Haze over the face: only 44% of its light and shade is left (light skin, 6.20 s). Bright light close to the head spills over it.
- **[Vinyl Belt](#boombox)**: 121–221% light, colour 8 — The face gets 2.21 times as bright (dark skin, 7.00 s). Haze over the face: only 43% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **[Candy Galaxy](#bubblegum)**: 126–262% light, colour 11 — The face gets 2.62 times as bright (dark skin, 6.03 s). Haze over the face: only 44% of its light and shade is left (light skin, 8.50 s in the dark). Bright light close to the head spills over it.
- **[Eclipse](#eclipse)**: 117–149% light, colour 8 — Haze over the face: only 43% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **[Fireworks](#fireworks)**: 119–204% light, colour 11 — Haze over the face: only 44% of its light and shade is left (light skin, 6.20 s). Bright light close to the head spills over it.
- **[Midnight Ring](#midnight)**: 122–171% light, colour 7 — Haze over the face: only 43% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **[Mirrorball](#mirrorball)**: 110–176% light, colour 11 — Haze over the face: only 41% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **[Orrery](#orrery)**: 125–241% light, colour 8 — The face gets 2.41 times as bright (dark skin, 6.03 s). Haze over the face: only 38% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **[Colour Burst](#powder)**: 113–206% light, colour 13 — Haze over the face: only 43% of its light and shade is left (light skin, 6.20 s). Bright light close to the head spills over it.
- **[Pulsar](#pulsar)**: 96–128% light, colour 14 — Haze over the face: only 42% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **[Retro Sun](#retrosun)**: 121–245% light, colour 12 — The face gets 2.45 times as bright (dark skin, 10.00 s). Haze over the face: only 38% of its light and shade is left (light skin, 8.50 s in the dark). Bright light close to the head spills over it.
- **[Stardust](#stardust)**: 116–150% light, colour 9 — Haze over the face: only 44% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **[Supernova](#supernova)**: 108–358% light, colour 14 — The face gets 3.58 times as bright (dark skin, 6.20 s). Haze over the face: only 38% of its light and shade is left (light skin, 8.50 s in the dark). Bright light close to the head spills over it.
- **[Twin Suns](#twinsuns)**: 116–197% light, colour 13 — Haze over the face: only 40% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **[Velvet](#velvet)**: 116–223% light, colour 11 — The face gets 2.23 times as bright (dark skin, 10.00 s). Haze over the face: only 43% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.

### STOP: Speed (17)

- **[Arcade](#arcade)**: 141% · 1.46 half · off — `back` takes 0.492 ± 0.015 ms after the drop, the limit is 0.350. Usually it’s 0.352. `front` takes 0.086 ± 0.003 ms after the drop, the limit is 0.080. Usually it’s 0.013.
- **[Aurora](#aurora)**: 323% · 1.64 half · off — `back` takes 0.377 ± 0.011 ms after the drop, the limit is 0.350. Usually it’s 0.361. `aura` takes 0.302 ± 0.009 ms all the time, the limit is 0.120.
- **[Vinyl Belt](#boombox)**: 153% · 1.04 thinner · half — `aura` takes 0.126 ± 0.005 ms all the time, the limit is 0.120.
- **[Candy Galaxy](#bubblegum)**: 126% · 1.28 half · off — `back` takes 0.440 ± 0.014 ms after the drop, the limit is 0.350. Usually it’s 0.331. `aura` takes 0.135 ± 0.006 ms after the drop, the limit is 0.120. Usually it’s 0.101.
- **[Campfire Sky](#campfire)**: 141% · 1.39 half · half — `back` takes 0.406 ± 0.012 ms after the drop, the limit is 0.350. Usually it’s 0.339. `aura` takes 0.130 ± 0.004 ms all the time, the limit is 0.120.
- **[Eclipse](#eclipse)**: 128% · 1.22 thinner · half — `aura` takes 0.154 ± 0.005 ms after the drop, the limit is 0.120. Usually it’s 0.118.
- **[Fireworks](#fireworks)**: 183% · 1.44 half · off — `back` takes 0.485 ± 0.015 ms after the drop, the limit is 0.350. Usually it’s 0.315. `aura` takes 0.166 ± 0.005 ms all the time, the limit is 0.120. `front` takes 0.120 ± 0.004 ms after the drop, the limit is 0.080. Usually it’s 0.063.
- **[Midnight Ring](#midnight)**: 114% · 0.90 thinner · half — `aura` takes 0.136 ± 0.004 ms after the drop, the limit is 0.120. Usually it’s 0.109.
- **[Mirrorball](#mirrorball)**: 151% · 1.30 half · half — `back` takes 0.418 ± 0.013 ms after the drop, the limit is 0.350. Usually it’s 0.317. `aura` takes 0.129 ± 0.004 ms all the time, the limit is 0.120.
- **[Orrery](#orrery)**: 111% · 1.26 half · half — `aura` takes 0.133 ± 0.004 ms after the drop, the limit is 0.120. Usually it’s 0.112.
- **[Colour Burst](#powder)**: 137% · 1.16 thinner · half — `aura` takes 0.164 ± 0.005 ms after the drop, the limit is 0.120. Usually it’s 0.101.
- **[Pulsar](#pulsar)**: 161% · 1.44 half · off — `back` takes 0.563 ± 0.017 ms after the drop, the limit is 0.350. Usually it’s 0.360. `front` takes 0.083 ± 0.002 ms all the time, the limit is 0.080.
- **[Still Rain](#rain)**: 150% · 1.24 thinner · half — `aura` takes 0.130 ± 0.004 ms all the time, the limit is 0.120.
- **[Snow Globe](#snowglobe)**: 112% · 1.30 thinner · half — `aura` takes 0.134 ± 0.004 ms after the drop, the limit is 0.120. Usually it’s 0.081.
- **[Supernova](#supernova)**: 138% · 1.54 half · off — `back` takes 0.460 ± 0.014 ms after the drop, the limit is 0.350. Usually it’s 0.341. `aura` takes 0.165 ± 0.005 ms after the drop, the limit is 0.120. Usually it’s 0.100. `front` takes 0.097 ± 0.003 ms after the drop, the limit is 0.080. Usually it’s 0.022.
- **[Velvet](#velvet)**: 114% · 1.28 thinner · half — `aura` takes 0.137 ± 0.004 ms after the drop, the limit is 0.120. Usually it’s 0.105.
- **[Deep Blue](#whale)**: 195% · 1.73 half · off — `back` takes 0.517 ± 0.016 ms all the time, the limit is 0.350. `aura` takes 0.181 ± 0.005 ms all the time, the limit is 0.120.

### STOP: Flaws (7)

- **[Arcade](#arcade)**: 1 found — The picture jumps between two frames 49 times, off the beat: 6.53 s (bottom, p (0.00, -0.41), 150%); 6.65 s (left, p (-0.19, -0.09), 149%); 6.63 s (top right, p (0.12, 0.47), 147%).
- **[Vinyl Belt](#boombox)**: 1 found — The picture jumps between two frames 7 times, off the beat: 6.62 s (bottom left, p (-0.25, -0.47), 31%); 5.58 s (middle, p (0.06, -0.09), 21%); 5.83 s (middle, p (0.06, -0.03), 20%).
- **[Candy Galaxy](#bubblegum)**: 2 found — 20% of the picture is back where it was after 15.8 s. People will see that loop. The picture jumps between two frames once, off the beat: 7.17 s (bottom left, p (-0.25, -0.47), 15%).
- **[Midnight Ring](#midnight)**: 1 found — The picture jumps between two frames 11 times, off the beat: 7.08 s (right, p (0.25, 0.09), 91%); 4.58 s (right, p (0.25, 0.09), 84%); 8.58 s (right, p (0.19, 0.16), 68%).
- **[Mirrorball](#mirrorball)**: 3 found — 68 black dots in `back` (top left, p (-0.24, 0.49), 3.60 s). The picture jumps between two frames once, off the beat: 6.07 s (bottom, p (0.00, -0.28), 77%).
- **[Colour Burst](#powder)**: 1 found — The picture jumps between two frames 5 times, off the beat: 7.17 s (top, p (0.00, 0.47), 43%); 7.67 s (top, p (0.00, 0.47), 34%); 4.88 s (top left, p (-0.19, 0.22), 28%).
- **[Pulsar](#pulsar)**: 2 found — 73% of the picture is back where it was after 0.5 s. People will see that loop. The picture jumps between two frames once, off the beat: 4.85 s (bottom, p (0.00, -0.22), 14%).

## The fair cost

| World | back, up to 0.350 | aura, up to 0.120 | front, up to 0.080 | whole (full / thin) | Really over? |
| --- | --- | --- | --- | --- | --- |
| arcade | 0.352 0.492 0.506 0.457 ±3% | 0.084 0.120 0.425 0.118 ±3% | 0.013 0.086 0.086 0.086 ±3% | 1.462 0.987 ±3% | back over by 41% at the drop, aura at the limit, aura over with four people, front over by 8% at the drop |
| aurora | 0.361 0.377 0.389 0.199 ±3% | 0.302 0.388 1.450 0.411 ±3% | 0.053 0.056 0.060 0.056 ±3% | 1.638 0.983 ±3% | back over by 8% at the drop, aura over by 223% |
| boombox | 0.196 0.226 0.228 0.189 ±3% | 0.126 0.184 0.486 0.068 ±4% | 0.009 0.047 0.047 0.047 ±3% | 1.036 0.666 ±7% | aura over by 53% |
| bubblegum | 0.331 0.440 0.462 0.389 ±3% | 0.101 0.135 0.330 0.135 ±4% | 0.012 0.046 0.046 0.046 ±3% | 1.278 0.956 ±5% | back over by 26% at the drop, aura over by 12% at the drop |
| campfire | 0.339 0.406 0.410 0.328 ±3% | 0.130 0.169 0.454 0.166 ±3% | 0.044 0.048 0.136 0.048 ±3% | 1.390 0.876 ±3% | back over by 16% at the drop, aura over by 41%, front over with four people |
| eclipse | 0.291 0.309 0.364 0.247 ±3% | 0.118 0.154 0.487 0.152 ±3% | 0.067 0.067 0.070 0.067 ±3% | 1.224 0.765 ±3% | back over with four people, aura over by 28% at the drop |
| fireworks | 0.315 0.485 0.494 0.376 ±3% | 0.166 0.219 0.734 0.172 ±3% | 0.063 0.120 0.352 0.120 ±3% | 1.441 0.973 ±3% | back over by 38% at the drop, aura over by 83%, front over by 50% at the drop |
| midnight | 0.200 0.200 0.198 0.162 ±3% | 0.109 0.136 0.447 0.111 ±3% | 0.038 0.038 0.038 0.021 ±3% | 0.898 0.643 ±9% | aura over by 14% at the drop |
| mirrorball | 0.317 0.418 0.433 0.266 ±3% | 0.129 0.181 0.462 0.171 ±3% | 0.054 0.054 0.082 0.042 ±3% | 1.305 0.806 ±3% | back over by 19% at the drop, aura over by 51% |
| orrery | 0.283 0.322 0.320 0.290 ±3% | 0.112 0.133 0.343 0.125 ±3% | 0.071 0.066 0.116 0.058 ±3% | 1.259 0.825 ±6% | aura over by 11% at the drop, front over with four people |
| powder | 0.310 0.338 0.340 0.266 ±3% | 0.101 0.164 0.454 0.123 ±6% | 0.034 0.036 0.036 0.036 ±3% | 1.157 0.799 ±3% | aura over by 37% at the drop |
| pulsar | 0.360 0.563 1.678 0.440 ±3% | 0.058 0.060 0.069 0.060 ±3% | 0.083 0.117 0.388 0.117 ±3% | 1.442 0.968 ±3% | back over by 61% at the drop, front over by 46% |
| rain | 0.284 0.315 0.353 0.218 ±3% | 0.130 0.180 0.328 0.127 ±3% | 0.053 0.061 0.095 0.049 ±3% | 1.241 0.705 ±8% | aura over by 50%, front over with four people |
| retrosun | 0.304 0.305 0.309 0.270 ±3% | 0.076 0.105 0.428 0.096 ±3% | 0.051 0.063 0.071 0.047 ±3% | 1.237 0.729 ±3% | aura over with four people |
| snowglobe | 0.268 0.318 0.344 0.248 ±3% | 0.081 0.134 0.283 0.136 ±3% | 0.054 0.068 0.077 0.068 ±3% | 1.299 0.778 ±3% | aura over by 12% at the drop |
| stardust | 0.270 0.343 0.582 0.286 ±3% | 0.082 0.081 0.108 0.083 ±3% | 0.057 0.057 0.057 0.057 ±3% | 1.147 0.776 ±5% | back at the limit, back over with four people |
| supernova | 0.341 0.460 0.457 0.327 ±3% | 0.100 0.165 0.437 0.139 ±3% | 0.022 0.097 0.097 0.097 ±3% | 1.542 0.970 ±3% | back over by 32% at the drop, aura over by 38% at the drop, front over by 21% at the drop |
| twinsuns | 0.205 0.218 0.276 0.163 ±3% | 0.075 0.117 0.219 0.103 ±3% | 0.013 0.014 0.014 0.014 ±3% | 0.923 0.668 ±5% | aura at the limit, aura over with four people |
| velvet | 0.297 0.299 0.360 0.264 ±3% | 0.105 0.137 0.229 0.100 ±3% | 0.056 0.057 0.057 0.008 ±3% | 1.276 0.734 ±4% | aura over by 14% at the drop |
| whale | 0.517 0.666 0.677 0.599 ±3% | 0.181 0.234 0.614 0.235 ±3% | 0.024 0.048 0.057 0.048 ±3% | 1.728 1.104 ±3% | back over by 90%, aura over by 95% |

The kit in ms, for every world: dust 0.095, dust at the drop 0.125, echoes 0.065, glass 0.305, glass at the drop 0.349, grid 0.082, grid at the drop 0.114, passage 0.387, stage 0.306, water 0.099, water at the drop 0.317.

<a id="arcade"></a>
### Arcade: over a limit

![](bench/check/pictures/arcade.jpg)

21.00 · worst second: 1.23 s in the start and the drop · told once

- **STOP** Faces: The face gets 2.58 times as bright (dark skin, 6.20 s).
- **STOP** Faces: The skin takes on the world’s colour: 12 steps (dark skin, 10.00 s); 10 is easy to see.
- **STOP** Faces: Haze over the face: only 44% of its light and shade is left (light skin, 6.20 s). Bright light close to the head spills over it.
- **STOP** Speed: `back` takes 0.492 ± 0.015 ms after the drop, the limit is 0.350. Usually it’s 0.352.
- **STOP** Speed: `back` takes 93% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: `aura` is right at its limit of 0.120: 0.120 ± 0.004 ms.
- **STOP** Speed: With four people `aura` takes 0.425 ± 0.013 ms instead of 0.120. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `aura` takes 98% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: `front` takes 0.086 ± 0.003 ms after the drop, the limit is 0.080. Usually it’s 0.013.
- **STOP** Speed: `front` takes 100% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: The whole picture takes 1.462 ms in its worst second and still 0.987 thinned out. The engine has 0.800, so a phone would show half the pictures.
- **STOP** Flaws: The picture jumps between two frames 49 times, off the beat: 6.53 s (bottom, p (0.00, -0.41), 150%); 6.65 s (left, p (-0.19, -0.09), 149%); 6.63 s (top right, p (0.12, 0.47), 147%).

<a id="aurora"></a>
### Aurora: over a limit

![](bench/check/pictures/aurora.jpg)

21.00 · worst second: 1.23 s in the start and the drop · told once

- LOOK Faces: The face gets 1.99 times as bright (dark skin, 7.00 s).
- LOOK Faces: The skin takes on the world’s colour: 12 steps (dark skin, 10.00 s); 10 is easy to see.
- LOOK Faces: Haze over the face: only 49% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **STOP** Speed: `back` takes 0.377 ± 0.011 ms after the drop, the limit is 0.350. Usually it’s 0.361.
- **STOP** Speed: `aura` takes 0.302 ± 0.009 ms all the time, the limit is 0.120.
- **STOP** Speed: With four people `aura` takes 1.450 ± 0.046 ms instead of 0.388. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `aura` takes 106% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: `front` takes 99% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: The whole picture takes 1.638 ms in its worst second and still 0.983 thinned out. The engine has 0.800, so a phone would show half the pictures.

<a id="boombox"></a>
### Vinyl Belt: over a limit

![](bench/check/pictures/boombox.jpg)

21.00 · worst second: 7.00 s in the drop at 180 in the dark · told once

- LOOK Flashes: Three flashes a second in the drop at 180 in the dark (7.00 s, 23% of the picture at once). That’s the limit, and a song above 180 BPM breaks it. Let the beat change less than a tenth of full brightness, or a smaller place.
- **STOP** Faces: The face gets 2.21 times as bright (dark skin, 7.00 s).
- **STOP** Faces: Haze over the face: only 43% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **STOP** Speed: `back` takes 84% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: `aura` takes 0.126 ± 0.005 ms all the time, the limit is 0.120.
- **STOP** Speed: With four people `aura` takes 0.486 ± 0.015 ms instead of 0.184. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Flaws: The picture jumps between two frames 7 times, off the beat: 6.62 s (bottom left, p (-0.25, -0.47), 31%); 5.58 s (middle, p (0.06, -0.09), 21%); 5.83 s (middle, p (0.06, -0.03), 20%).

<a id="bubblegum"></a>
### Candy Galaxy: over a limit

![](bench/check/pictures/bubblegum.jpg)

21.00 · worst second: 3.93 s in the fastest song · told once

- **STOP** Flashes: 4 flashes in one second in the fastest song, three are allowed. The second ends at 3.93 s, bottom right, p (0.11, -0.30). At most 13% of the picture at once. `--song fast --bpm 180 --veil 1 --from 28`
- **STOP** Flashes: 4 flashes in one second in the drop at 180 in the dark, three are allowed. The second ends at 8.98 s, bottom, p (-0.08, -0.30). At most 21% of the picture at once. `--song drop --bpm 180 --dark --veil 1 --from 18`
- **STOP** Faces: The face gets 2.62 times as bright (dark skin, 6.03 s).
- **STOP** Faces: Haze over the face: only 44% of its light and shade is left (light skin, 8.50 s in the dark). Bright light close to the head spills over it.
- **STOP** Speed: `back` takes 0.440 ± 0.014 ms after the drop, the limit is 0.350. Usually it’s 0.331.
- **STOP** Speed: `back` takes 88% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: `aura` takes 0.135 ± 0.006 ms after the drop, the limit is 0.120. Usually it’s 0.101.
- **STOP** Speed: With four people `aura` takes 0.330 ± 0.010 ms instead of 0.135. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `aura` takes 100% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: The whole picture takes 1.278 ms in its worst second and still 0.956 thinned out. The engine has 0.800, so a phone would show half the pictures.
- **STOP** Flaws: 20% of the picture is back where it was after 15.8 s. People will see that loop.
- **STOP** Flaws: The picture jumps between two frames once, off the beat: 7.17 s (bottom left, p (-0.25, -0.47), 15%).

<a id="campfire"></a>
### Campfire Sky: over a limit

![](bench/check/pictures/campfire.jpg)

21.00 · worst second: 1.23 s in the start and the drop · told once

- LOOK Faces: The face gets 1.86 times as bright (dark skin, 10.00 s).
- LOOK Faces: Haze over the face: only 45% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **STOP** Speed: `back` takes 0.406 ± 0.012 ms after the drop, the limit is 0.350. Usually it’s 0.339.
- **STOP** Speed: `back` takes 81% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: `aura` takes 0.130 ± 0.004 ms all the time, the limit is 0.120.
- **STOP** Speed: With four people `aura` takes 0.454 ± 0.014 ms instead of 0.169. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `aura` takes 98% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: With four people `front` takes 0.136 ± 0.004 ms instead of 0.048. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `front` takes 100% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: The whole picture takes 1.390 ms in its worst second and still 0.876 thinned out. The engine has 0.800, so a phone would show half the pictures.
- LOOK Flaws: 1 black dots in `back` (right, p (0.23, -0.09), 3.60 s).
- LOOK Flaws: The picture jumps between two frames once, off the beat: 4.60 s (top left, p (-0.19, 0.41), 31%).
- LOOK Stillness: A silent song moves 91% as much as a groove. It should calm down.

<a id="eclipse"></a>
### Eclipse: over a limit

![](bench/check/pictures/eclipse.jpg)

21.00 · worst second: 1.23 s in the start and the drop · told once

- **STOP** Faces: Haze over the face: only 43% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **STOP** Speed: `back` takes 80% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: `aura` takes 0.154 ± 0.005 ms after the drop, the limit is 0.120. Usually it’s 0.118.
- **STOP** Speed: With four people `aura` takes 0.487 ± 0.015 ms instead of 0.154. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `aura` takes 99% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: `front` takes 100% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- LOOK Flaws: `back` shimmers when the eye moves: 16% of the lit places flicker by more than 12%, the worst by 82% (middle, p (0.07, -0.15)). Lines and stars need a radius of at least 1.5 × `f.view.y`, because layers are drawn at half size.

<a id="fireworks"></a>
### Fireworks: over a limit

![](bench/check/pictures/fireworks.jpg)

21.00 · worst second: 1.27 s in the start and the drop · told once

- **STOP** Faces: The face gets 2.04 times as bright (dark skin, 6.20 s).
- **STOP** Faces: Haze over the face: only 44% of its light and shade is left (light skin, 6.20 s). Bright light close to the head spills over it.
- **STOP** Speed: `back` takes 0.485 ± 0.015 ms after the drop, the limit is 0.350. Usually it’s 0.315.
- **STOP** Speed: `aura` takes 0.166 ± 0.005 ms all the time, the limit is 0.120.
- **STOP** Speed: With four people `aura` takes 0.734 ± 0.022 ms instead of 0.219. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `front` takes 0.120 ± 0.004 ms after the drop, the limit is 0.080. Usually it’s 0.063.
- **STOP** Speed: With four people `front` takes 0.352 ± 0.011 ms instead of 0.120. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `front` takes 100% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: The whole picture takes 1.441 ms in its worst second and still 0.973 thinned out. The engine has 0.800, so a phone would show half the pictures.

<a id="midnight"></a>
### Midnight Ring: over a limit

![](bench/check/pictures/midnight.jpg)

21.00 · worst second: 1.23 s in the start and the drop · told once

- **STOP** Faces: The face gets 1.71 times as bright (dark skin, 7.00 s).
- **STOP** Faces: Haze over the face: only 43% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **STOP** Speed: `aura` takes 0.136 ± 0.004 ms after the drop, the limit is 0.120. Usually it’s 0.109.
- **STOP** Speed: With four people `aura` takes 0.447 ± 0.013 ms instead of 0.136. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `aura` takes 81% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Flaws: The picture jumps between two frames 11 times, off the beat: 7.08 s (right, p (0.25, 0.09), 91%); 4.58 s (right, p (0.25, 0.09), 84%); 8.58 s (right, p (0.19, 0.16), 68%).

<a id="mirrorball"></a>
### Mirrorball: over a limit

![](bench/check/pictures/mirrorball.jpg)

21.00 · worst second: 5.70 s in the fastest song · told once

- LOOK Flashes: Three flashes a second in the fastest song (5.70 s, 11% of the picture at once). That’s the limit, and a song above 180 BPM breaks it. Let the beat change less than a tenth of full brightness, or a smaller place.
- **STOP** Faces: The face gets 1.76 times as bright (dark skin, 7.00 s).
- **STOP** Faces: Haze over the face: only 41% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **STOP** Speed: `back` takes 0.418 ± 0.013 ms after the drop, the limit is 0.350. Usually it’s 0.317.
- **STOP** Speed: `aura` takes 0.129 ± 0.004 ms all the time, the limit is 0.120.
- **STOP** Speed: With four people `aura` takes 0.462 ± 0.014 ms instead of 0.181. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `aura` takes 94% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: The whole picture takes 1.305 ms in its worst second and still 0.806 thinned out. The engine has 0.800, so a phone would show half the pictures.
- **STOP** Flaws: 68 black dots in `back` (top left, p (-0.24, 0.49), 3.60 s).
- **STOP** Flaws: The picture jumps between two frames once, off the beat: 6.07 s (bottom, p (0.00, -0.28), 77%).
- **STOP** Flaws: Light below zero in 6214 places, first in `aura at 6.17 s, p (-0.14, 0.29)`. It punches dark holes. End with `max(0, c)`.

<a id="orrery"></a>
### Orrery: over a limit

![](bench/check/pictures/orrery.jpg)

21.00 · worst second: 1.23 s in the start and the drop · told once

- **STOP** Faces: The face gets 2.41 times as bright (dark skin, 6.03 s).
- **STOP** Faces: Haze over the face: only 38% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **STOP** Speed: `back` takes 90% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: `aura` takes 0.133 ± 0.004 ms after the drop, the limit is 0.120. Usually it’s 0.112.
- **STOP** Speed: With four people `aura` takes 0.343 ± 0.010 ms instead of 0.133. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `aura` takes 94% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: With four people `front` takes 0.116 ± 0.003 ms instead of 0.066. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `front` takes 87% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: The whole picture takes 1.259 ms in its worst second and still 0.825 thinned out. The engine has 0.800, so a phone would show half the pictures.
- LOOK Flaws: The picture jumps between two frames 2 times, off the beat: 4.17 s (left, p (-0.25, 0.03), 31%); 8.05 s (left, p (-0.12, 0.16), 14%).

<a id="powder"></a>
### Colour Burst: over a limit

![](bench/check/pictures/powder.jpg)

21.00 · worst second: 1.23 s in the start and the drop · told once

- **STOP** Faces: The face gets 2.06 times as bright (dark skin, 7.00 s).
- **STOP** Faces: The skin takes on the world’s colour: 12 steps (medium skin, 6.20 s); 10 is easy to see.
- **STOP** Faces: Haze over the face: only 43% of its light and shade is left (light skin, 6.20 s). Bright light close to the head spills over it.
- **STOP** Speed: `aura` takes 0.164 ± 0.005 ms after the drop, the limit is 0.120. Usually it’s 0.101.
- **STOP** Speed: With four people `aura` takes 0.454 ± 0.014 ms instead of 0.164. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Flaws: The picture jumps between two frames 5 times, off the beat: 7.17 s (top, p (0.00, 0.47), 43%); 7.67 s (top, p (0.00, 0.47), 34%); 4.88 s (top left, p (-0.19, 0.22), 28%).

<a id="pulsar"></a>
### Pulsar: over a limit

![](bench/check/pictures/pulsar.jpg)

21.00 · worst second: 1.23 s in the start and the drop · told once

- **STOP** Faces: The skin takes on the world’s colour: 13 steps (dark skin, 10.00 s); 10 is easy to see.
- **STOP** Faces: Haze over the face: only 42% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **STOP** Speed: `back` takes 0.563 ± 0.017 ms after the drop, the limit is 0.350. Usually it’s 0.360.
- **STOP** Speed: With four people `back` takes 1.678 ± 0.050 ms instead of 0.563. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `front` takes 0.083 ± 0.002 ms all the time, the limit is 0.080.
- **STOP** Speed: With four people `front` takes 0.388 ± 0.012 ms instead of 0.117. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `front` takes 100% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: The whole picture takes 1.442 ms in its worst second and still 0.968 thinned out. The engine has 0.800, so a phone would show half the pictures.
- **STOP** Flaws: 73% of the picture is back where it was after 0.5 s. People will see that loop.
- **STOP** Flaws: The picture jumps between two frames once, off the beat: 4.85 s (bottom, p (0.00, -0.22), 14%).

<a id="rain"></a>
### Still Rain: over a limit

![](bench/check/pictures/rain.jpg)

21.00 · worst second: 1.23 s in the start and the drop · told once

- LOOK Faces: The face gets 1.65 times as bright (dark skin, 6.20 s).
- LOOK Faces: Haze over the face: only 45% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **STOP** Speed: `aura` takes 0.130 ± 0.004 ms all the time, the limit is 0.120.
- **STOP** Speed: With four people `aura` takes 0.328 ± 0.010 ms instead of 0.180. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: With four people `front` takes 0.095 ± 0.004 ms instead of 0.061. Leave the loop over `hands(f)` early where no hand is near.

<a id="retrosun"></a>
### Retro Sun: over a limit

![](bench/check/pictures/retrosun.jpg)

21.00 · worst second: 1.00 s in the start and the drop · told once

- **STOP** Faces: The face gets 2.45 times as bright (dark skin, 10.00 s).
- **STOP** Faces: Haze over the face: only 38% of its light and shade is left (light skin, 8.50 s in the dark). Bright light close to the head spills over it.
- LOOK Speed: `back` takes 88% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- LOOK Speed: With four people `aura` takes 0.428 ± 0.013 ms instead of 0.105. Leave the loop over `hands(f)` early where no hand is near.
- LOOK Speed: `aura` takes 91% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.

<a id="snowglobe"></a>
### Snow Globe: over a limit

![](bench/check/pictures/snowglobe.jpg)

21.00 · worst second: 6.47 s in the start and the drop · told once

- LOOK Faces: Haze over the face: only 45% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **STOP** Speed: `aura` takes 0.134 ± 0.004 ms after the drop, the limit is 0.120. Usually it’s 0.081.
- **STOP** Speed: With four people `aura` takes 0.283 ± 0.008 ms instead of 0.134. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `aura` takes 101% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: `front` takes 99% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.

<a id="stardust"></a>
### Stardust: over a limit

![](bench/check/pictures/stardust.jpg)

21.00 · worst second: 1.23 s in the start and the drop · told once

- **STOP** Faces: Haze over the face: only 44% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- LOOK Speed: `back` is right at its limit of 0.350: 0.343 ± 0.010 ms.
- LOOK Speed: With four people `back` takes 0.582 ± 0.017 ms instead of 0.343. Leave the loop over `hands(f)` early where no hand is near.
- LOOK Speed: `back` takes 83% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- LOOK Speed: `aura` takes 102% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- LOOK Speed: `front` takes 100% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.

<a id="supernova"></a>
### Supernova: over a limit

![](bench/check/pictures/supernova.jpg)

21.00 · worst second: 4.87 s in the fastest song · told once

- LOOK Flashes: Three flashes a second in the fastest song (4.87 s, 13% of the picture at once). That’s the limit, and a song above 180 BPM breaks it. Let the beat change less than a tenth of full brightness, or a smaller place.
- **STOP** Faces: The face gets 3.58 times as bright (dark skin, 6.20 s).
- **STOP** Faces: The skin takes on the world’s colour: 14 steps (medium skin, 10.00 s); 10 is easy to see.
- **STOP** Faces: Haze over the face: only 38% of its light and shade is left (light skin, 8.50 s in the dark). Bright light close to the head spills over it.
- **STOP** Speed: `back` takes 0.460 ± 0.014 ms after the drop, the limit is 0.350. Usually it’s 0.341.
- **STOP** Speed: `aura` takes 0.165 ± 0.005 ms after the drop, the limit is 0.120. Usually it’s 0.100.
- **STOP** Speed: With four people `aura` takes 0.437 ± 0.013 ms instead of 0.165. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `aura` takes 84% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: `front` takes 0.097 ± 0.003 ms after the drop, the limit is 0.080. Usually it’s 0.022.
- **STOP** Speed: `front` takes 100% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: The whole picture takes 1.542 ms in its worst second and still 0.970 thinned out. The engine has 0.800, so a phone would show half the pictures.

<a id="twinsuns"></a>
### Twin Suns: over a limit

![](bench/check/pictures/twinsuns.jpg)

21.00 · worst second: 1.23 s in the start and the drop · told once

- **STOP** Faces: The face gets 1.97 times as bright (dark skin, 7.00 s).
- **STOP** Faces: The skin takes on the world’s colour: 12 steps (medium skin, 7.00 s); 10 is easy to see.
- **STOP** Faces: Haze over the face: only 40% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- LOOK Speed: `aura` is right at its limit of 0.120: 0.117 ± 0.004 ms.
- LOOK Speed: With four people `aura` takes 0.219 ± 0.015 ms instead of 0.117. Leave the loop over `hands(f)` early where no hand is near.
- LOOK Speed: `aura` takes 88% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.

<a id="velvet"></a>
### Velvet: over a limit

![](bench/check/pictures/velvet.jpg)

21.00 · worst second: 1.23 s in the start and the drop · told once

- **STOP** Faces: The face gets 2.23 times as bright (dark skin, 10.00 s).
- **STOP** Faces: Haze over the face: only 43% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **STOP** Speed: `back` takes 88% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: `aura` takes 0.137 ± 0.004 ms after the drop, the limit is 0.120. Usually it’s 0.105.
- **STOP** Speed: With four people `aura` takes 0.229 ± 0.007 ms instead of 0.137. Leave the loop over `hands(f)` early where no hand is near.

<a id="whale"></a>
### Deep Blue: over a limit

![](bench/check/pictures/whale.jpg)

21.00 · worst second: 1.23 s in the start and the drop · told once

- LOOK Faces: The face gets 2.12 times as bright (dark skin, 7.00 s).
- LOOK Faces: Haze over the face: only 45% of its light and shade is left (light skin, 6.03 s in the dark). Bright light close to the head spills over it.
- **STOP** Speed: `back` takes 0.517 ± 0.016 ms all the time, the limit is 0.350.
- **STOP** Speed: `back` takes 90% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: `aura` takes 0.181 ± 0.005 ms all the time, the limit is 0.120.
- **STOP** Speed: With four people `aura` takes 0.614 ± 0.018 ms instead of 0.234. Leave the loop over `hands(f)` early where no hand is near.
- **STOP** Speed: `aura` takes 101% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: `front` takes 99% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.
- **STOP** Speed: The whole picture takes 1.728 ms in its worst second and still 1.104 thinned out. The engine has 0.800, so a phone would show half the pictures.
- LOOK Flaws: The picture jumps between two frames 3 times, off the beat: 4.53 s (bottom left, p (-0.12, -0.34), 34%); 5.03 s (bottom left, p (-0.19, -0.22), 29%); 5.53 s (bottom left, p (-0.19, -0.22), 22%).
- LOOK Stillness: A silent song moves 93% as much as a groove. It should calm down.
