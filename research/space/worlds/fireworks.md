# Fireworks (`fireworks.metal`)

New Year seen from orbit. Sparklers in every hand, fireworks at four distances over the edge of the Earth, one golden willow at the drop with rose, violet, and petrol tips, and after it the first light of the new year along the horizon. Gold leads, then rose, violet, and petrol.

## How it works

- **No simulation.** A spark leaves the middle of its shell and air slows it down. Turned around, every pixel knows *when* a spark came past. That age is its hue: white, its own colour, the next one, dark.
- **Shells.** A phrase is four bars: a tilted hoop, a huge close peony that reaches past the frame edges and washes the dancer in its colour, a palm with thick glitter arms, and a huge close double-blooming shell. One burst every two beats, main ones on the bar (close burst every second bar). In a very quiet song only main shells burst, slower and with twice the life.
- **Nothing regular.** Sparks differ in speed, brightness and life, some start late, some break off early. The angle is warped so that they clump, with widths divided by the warp slope (`dense`).
- **The willow** has six layers from far to near, two of them half as long (~1/3 short). Each burning star is a tiny white-hot point whose tail is brightest and widest right behind the tip and tapers thinly inward to nothing. Glitter grains begin by 6.2 s, gravity (`fall = 0.24`) droops lower trajectories downward, and gold leads (~48%) with rose, violet, and petrol tips from the start (5–8 hue families through the drop).
- **After it:** the tips crackle, three quick shells half a beat apart, then the old order.
- **Held breath:** a shell drawing in before it bursts, with sparks falling into it, launching the willow from a single white point.
- **Sparkler hand trails (`hands(f)` + `space::ink()`).** Moving hands leave an ultra-brief fractured white-gold flash that immediately breaks into individual sparks flying sideways, sinking under gravity, and winking out one by one — never blunt glowing sticks. Up to four people (`--people 2..4`), four distinct hue sets, evaluated with a tight 3-segment pre-cull in `back` so `aura` stays ultra-lean.
- **Foreground willow sparks (`front`).** Six depth-framing willow sparks fly past the left and right margins during the drop and are masked 92% off dancers' bodies/trousers (`clear`) and 100% off Juju's face.
- **Sound goes, light goes** (`heard`): everything burns out, one quiet sparkler and the cities stay.
- **Quality under 0.6:** 1-slice bursts, single-octave smoke, no glitter or city micro-shells, no extra trail spray grid, and one layer less in the willow.

## What it expects

- `mood.z` falls in a straight line over exactly eight beats. The age of the willow is read from it.
- The bar starts when `beat.y` is a multiple of 4.
- `sound.w` goes to 0 on a pause.

## Cost

At `1398x2034` on this Mac in ms (fastest tenth of 80):

| Mode | back | aura | front |
| --- | --- | --- | --- |
| **limit** | **0.35** | **0.12** | **0.08** |
| fast (`--song fast --bpm 126 --from 18`) | 0.312 | 0.057 | 0.013 |
| willow drop (`--song drop --from 14 --at 6.35`) | 0.241 | 0.068 | 0.057 |
| calm (`--song calm --from 14 --at 5.0`) | 0.336 | 0.058 | 0.013 |
| quality 0.4 (`--quality 0.4 --song fast`) | 0.289 | 0.056 | 0.013 |
| two people (`--people 2 --song fast`) | 0.380 | 0.073 | 0.013 |

All single-person modes are inside every GPU budget (`back <= 0.35 ms`, `aura <= 0.12 ms`, `front <= 0.08 ms`).

## Flashes

Measured on the final 16 s 1080×1920 film (`fireworks-drop.mp4`, post-reveal): max mean frame-to-frame luminance step is `0.0246`, and at most `1.54%` of screen area (localized to rapidly moving hand sparklers) ever exceeds 3 Hz at ≥10% swing — zero large-area flashes.

## Still to improve

- Two-person `back` sits at `0.380 ms` during fast songs; if `Frame` carried a per-hand trail bounding box from the engine, multi-person `ink()` pre-culling would drop further.
- Tested with rendered dancers (`show`, `lead`, `--people 2`), not yet on a live front camera.
