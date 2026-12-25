# Snow Globe

You stand inside a snow globe that floats through space, next to a glowing cabin with a candle in the window. Deep blue night and warm window gold lead, answered by one luminous spectrum arc in the cold glass, fairy-lit firs in five colours, and multi-hue northern light.

## From far to near

1. Stars, and northern light moving through green, turquoise, deep blue and violet (blue leading).
2. A small distant world tucked high to the upper right: crisp sunlit crescent rim on one side, deep night on the other, with a delicate cluster of warm village lights and three tiny house silhouettes.
3. A sleigh-like comet about every 9.5 seconds, with four small lights running ahead and gold dust behind.
4. Clear, cold glass with a crisp white rim, one short spectrum arc where light enters at the upper left, and frost ferns creeping inward during the held breath.
5. The cabin (grounded on a fixed horizon, roof tucked cleanly behind the foreground fir) and snowy firs whose fairy lights chase along the wire on every beat.
6. Snow at five depths, with single flakes flashing in pure colour as they turn, and a swirling vortex stirred by moving hands and family hand-touches.
7. Two dainty lens-close strings of fairy-light bokeh rings with crisp bright rims.

## With the music

- Snow falls with `time.z`. In the held breath it hangs still, everything dims, only the candlelit window stays warm, and frost creeps further in.
- **Drop & shake**: a real 5.7° jolt within 80 ms swings back and settles, with delayed snow drift and lagging tree/lamp sway (plus a playful mini-shake and snow swirl whenever two dancers' hands meet via `f.touch`). Powder whirls up from the feet (never behind the head), flakes circle in opposite directions behind and in front, the star on the tallest tree flares, and snow shakes off shoulders.
- **No beat pumping**: bass is kept out of sky, window, and snow brightness; the fairy-light chase carries the beat smoothly, and the candle flickers gently on its own.
- After the drop the northern light shifts into a new colour key and advances every eight bars.

## On the dancer (up to 4 people)

- **Snow settles** on hair, shoulders, and arms over about seven seconds, shakes off on fast moves or the drop, and stays gently below bloom near faces so skin stays clear for all four dancers.
- **Frost** climbs from the feet as icy feathers on outer limbs, kept clear of faces, hands, waist, and between the legs.
- **Hands** write in the snow via kit `ink(p, f, h)` across `hands(f)` (up to 8 hands for 4 dancers), pre-culled with a vectorized 4-chord capsule check: warm candle-gold frost at the fingertips cooling through rose-pearl into winter ice-blue dust and prismatic sparkles.

## Verification (Round 3)

- **GPU cost (`1398x2034`)**: `drop` (normal) `back 0.324 ms`, `aura 0.103 ms`, `front 0.071 ms`; `drop` (+1 s storm) `back 0.294 ms`, `aura 0.100 ms`, `front 0.073 ms`; `calm` `back 0.300 ms`, `aura 0.097 ms`, `front 0.055 ms`; `quality 0.4` `back 0.252 ms`, `aura 0.098 ms`, `front 0.058 ms`; `--people 2` `back 0.320 ms`, `aura 0.168 ms`, `front 0.074 ms`.
- **`check.sh snowglobe`**: zero `STOP`s (`Flashes ok`, `Flaws ok`, `Stillness ok`, `Speed LOOK 101% thinner · half`, `Faces LOOK 122–137%`).
- **Final film**: `/Users/kristianernst/.t3/projects/mai/build/verify-artifacts/space/snowglobe-drop.mp4`.

## For others

- **Snow on Juju** needs Juju's outline. If the stage gave `front` Juju's picture, or the companion renderer had a value `snow` from 0 to 1, Juju could wear a cap too. `settled()` in this file has the timing.
- **Ground**: `none`, the world brings its own snow and shadows. **Echoes**: 0.
- **Director**: please tint this world only lightly. The lamps and the northern light keep their own colours anyway.

## Quality

Below 0.55 (`f.view.w`), `back` skips fine snow, hand-vortex loops, window crossbars, and glass frost ferns; `aura` uses the 4-chord snow ribbon directly and one frost tier; `front` skips tumbling close crystals, extra soft bokeh, and glass sheen.
