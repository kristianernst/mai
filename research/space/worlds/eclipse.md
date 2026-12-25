# Eclipse

Notes from the artist of `eclipse.metal`, round three. Rap, trap, drill: a black hole behind the dancers. **Black and white lead, with a hair of every colour.** The hole is perfectly black, and that's what makes the light around it glow.

## How the hole works

- Around a black hole a ray of light stays in one plane, so it can only meet the disc at angles known beforehand. `back` follows `u'' = 3u² - u` with 11 + 15 steps (7 + 9 on a hot phone) and reads the disc at those angles. No marching through space.
- `disc()` is the line, the arch above and the floor. `arc()` is the second image, the arc below, with less in it because nobody looks there for long.
- **Two lights.** `pale()` is for everything broad: blue-white where the gas comes towards us, gold-white where it leaves. `tone()` has every hue from ember to ice and is only for hairs: single threads of the disc, both edges of the ring, the star's thread, the oil, sparks. `hair_of()` mixes them. Both come from the world's five colours, so a cover's tint still works.
- **At the drop the ring is white hot,** with colour only at its two edges. In four uneven places the colours tear off outwards like flames.
- The floor is the outer part of the same disc, in true perspective, hence `// ground: none`. Close to the lens shards of rock tumble in it and catch the light.

## What the song does

| Song | Picture |
| --- | --- |
| Beat | One of three glowing spots on the disc lights up, in turn. The light starts at the hole and takes a third of a second to the far edge |
| Kick | A ring of light runs outwards through the disc |
| Hats | Ticks step around the thin ring, and its colours open for a moment |
| Beat 3 of some bars | Thin lightning along one of the bodies, not in calm songs |
| Held breath | The disc nearly goes out, the hole swells by 9 % |
| Drop | The disc flares, the ring burns white, space leans towards the hips, a wave of light runs out under the feet |
| Every 8 bars | A star comes too close, is torn into a thread, winds in, and the disc flares |

Light may jump on a beat, sizes may not: everything with weight goes through `heavy()`, which gets going late and lies still before the next beat.

The star's clock is `meal()`: it arrives on `beat.y` = 32, 64, 96 … So with `--bpm 140` it's swallowed at 13.7 s.

## What the dancers do, up to four

- **Raised hands bend the light** of arch and ring around them, everybody's.
- **Fast hands write with light:** a hot hair at the hand, wider and dimmer with age, torn before it ends, pulled towards the hole.
- **Oil lies on the side that faces the disc,** a thin skin with slow swells. On the other side there's only a last gold glow. It stays away from every face. Now and then a drop gathers at a fingertip or an elbow, lets go and falls into the hole. The elbow is guessed from hand and shoulder.

`// echoes: 0`, because copies of the body stood in front of the hole.

## Cost & checks (round four — 5/5 `ok`)

`check.sh --again eclipse`: **5/5 `ok`** (Flashes `ok`, Faces `ok` 84–133% light / colour 9 / detail 74%, Speed `ok` 87% · 1.06 thinner · half, Flaws `ok` none with 0.03% back shimmer, Stillness `ok` rest 6%, silent 54%).

Fair cost at 1398x2034 (`check cost eclipse`):

| Layer | Usual | Drop | 4 people | Quality 0.4 |
| --- | --- | --- | --- | --- |
| back (≤ 0.350) | 0.289 ms | 0.306 ms | 0.337 ms | 0.217 ms (71 %) |
| aura (≤ 0.120) | 0.061 ms | 0.086 ms | 0.116 ms | 0.060 ms (69 %) |
| front (≤ 0.080) | 0.062 ms | 0.062 ms | 0.063 ms | 0.039 ms (62 %) |
| whole (full / thin) | — | 1.057 ms | — | 0.707 ms |

### Round four fixes
- **`aura` speed & 4-person scaling:** replaced `way()` + triple trail loops with `f.reach[h]` AABB early-out + `ribbon_hit()` (stride-4 coarse chords + local 3-segment refinement; crisp 2-chord 0.4 s party ribbons for 3–4 people) and single-pass shading for the winning hand. Falling oil drops evaluate only for the nearest dancer per pixel.
- **Quality 0.4 (`f.view.w`) scaling across all 3 layers:** `back` scales ray steps (9+12 → 5+6), skips secondary arc/grains/sparks and drop flame noise; `aura` trims reach, skips drops/lightning/film reflection and trail noise; `front` scales embers (7 → 4) and skips lens drop.
- **Zero `back` shimmer (16 % → 0.03 %):** clamped pixel footprint to `max(abs(dfdy(p.y)), f.view.y * 2.0)` with scaled `fwidth` so half-res and supersampled renders agree; enforced half-res-safe footprints on disc sparks/grains, `lane()` Nyquist fade, photon ring, lensed stars, and tidal thread.
- **Clean faces (43 % → 74 % detail):** added a gentle dark pocket behind `f.heads` in `back` and attenuated `aura` lightning/late rim/ribbons near faces.

## For the owner of the kit

- Small white dots run along the legs at 6.3 s (`--song drop --bpm 140 --from 14`). They're there with my aura switched off as well, so they come from the light on the edge of the body.

## Still open

- Verified with 1 and 2 people visually (`--people 2`) and 4 people for GPU cost; never seen on a real iPhone yet.
