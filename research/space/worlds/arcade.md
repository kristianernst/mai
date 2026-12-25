# Arcade

A place built out of cubes. A huge planet of blocks hangs over a floating island of blocks, with one small white star in the upper right corner. Video game music, chiptune, nightcore.

**The one idea:** old machines couldn't afford moving pictures, so they let the colours wander through a still one. Here waves of eight clear stepped shades step through the blocks and light them from inside.

## What's in the picture, from far to near

1. Dark sky, square stars that blink on the beat, clouds of tiny cubes, a white star shaped like a cube. Its light turns from gold to rose, violet and blue.
2. The planet: real cubes in a real grid, walked through ray by ray. Terraces, craters, glowing seams, a day side with shadows from block to block, and a night side with hundreds of small opposite-hue windows. One leading hue holds ~2/3 of the planet, eight stepped neighbour shades wash across ~1/3, and thin grazing cube sides fade smoothly into the front face so half-res never shows dotted zip lines.
3. A comet of cubes, every four bars.
4. A belt of loose, turning isometric cubes.
5. The island: tiles, columns, an equaliser along its rim, and a block-by-block mirror of the planet's colours, windows, and drop heart all the way down to the feet.
6. The dancer, with a stepped line two blocks wide and tapering pixelated hand trails (hot thin core at the hand, widening and crumbling into blocks with age).
7. In front: small cubes out of focus, and seven big ones flying smoothly past the lens at the drop. Never over any face or over Juju.

## What the music does

| Song | Picture |
| --- | --- |
| Every sixteenth | The planet turns one degree, the waves move on, the windows and the lights round the body step cleanly on the grid |
| Every beat | The rim of the island gets new heights, loose cubes turn, stars blink |
| Bass | Everything that's lit from inside gets brighter |
| Quiet song | Steps on the beat only, half the lights, darker waves |
| Held breath | The cubes shrink, and the light inside comes through the gaps |
| Drop | The planet flies apart smoothly past the lens, its heart lies open (kept calm behind faces), and it's rebuilt on sixteenth beats from below, twice as fine with eight clear stepped shades. A wave runs over the floor and mirrors the planet block by block |
| Loud part ends | From the top, row by row, the planet turns back into large blocks (`mood.x` 0.90 → 0.76) |
| Every eight bars | Another hue leads: indigo → azure → coral → emerald |
| Hands | Write in the air in tapering blocks; fast hands light up planet blocks behind them |
| Seed of the song | Every song has its own planet |

## Round 3 fixes

- **Zero off-beat jumps (`Flaws: ok none`, down from 49):** Tightened `click()` to land strictly on sixteenth boundaries, aligned voxel row/core/rain/star steps to integer sixteenth/beat clocks, and separated smooth continuous flight (`sinceSmooth`) for `burst()` and `front()` drop cubes.
- **Art Director polish:** Locked fine blocks (`7.4s+`) to 8 clear stepped shades (leading hue on ~2/3, neighbours on ~1/3, opposite hue in windows/seams); added `sideFade` (`smoothstep(0.65, 2.2, facePx)`) to melt thin cube side faces into the front face; upgraded the near floor (`0–100 / 75–100`) to mirror the planet block by block down to the feet.
- **Faces calm (`Faces: LOOK 101–138% light, colour 12`, down from STOP 258%):** Added multi-person `headCalm()` across planet, drop core, drop halo, burst, and comet, plus `headMask()` in `front()`.
- **Under GPU budget (`Speed: ok`):** Precomputed cover `colorCast`, split drop shell/core DDA walk, replaced 3D ray-box on loose cubes with isometric `corner()`, added tight 4-point AABB pre-reject in `hug()` (4-person aura `0.425 → 0.098 ms`), precomputed `DROP_CUBES` with bounding-circle early-out in `front()`, and scaled step counts/effects with `f.view.w`.

## Cost (`check.sh --again arcade`, 1398×2034)

| Layer | Usual | Drop | 4 people | q 0.4 | Limit |
| --- | --- | --- | --- | --- | --- |
| `back` | 0.322 ms | 0.336 ms | 0.364 ms | 0.254 ms (76%) | 0.350 ms |
| `aura` | 0.038 ms | 0.046 ms | 0.098 ms | 0.032 ms (71%) | 0.120 ms |
| `front` | 0.010 ms | 0.027 ms | 0.027 ms | 0.017 ms (64%) | 0.080 ms |
| Whole | 1.075 ms full | 0.637 ms thin | — | — | 0.800 ms thin |
