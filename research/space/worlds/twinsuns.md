# Twin Suns

Two suns made of the same liquid, over a sea of gold on another planet. For reggae, Latin, afrobeats, amapiano and dub.

## The one picture

A gold sun sets on the left, half in the sea. A rose one stands higher on the right. With the dancer they make a triangle. Each sun throws its own path of light over the water, and the paths meet under the feet.

## How it moves

- **Off the beat.** `skank()` swells on the "and", half a beat late. It leaves the gold sun and takes about a third of a second for one height of the view, so the far corners answer last.
- **Held breath.** The sea goes calm and the rose sun drifts towards the dancer.
- **Drop.** The rose sun flies over and falls into the gold one. First a narrow bridge, then they are one. A green flash runs along the horizon, a wave of rose, violet and blue crosses the sky, a ring runs over the water, and one drop of gold falls past the lens. In the second bar the rose sun is born again.
- **Every four bars** the gold sun splashes. **Once a bar** a long swell carries light in from the horizon.
- **Plankton** lights up turquoise under steps, in breaking waves and around Juju.
- **Hands** write in liquid light that cools from gold to rose, violet and turquoise.

## Colours

Nine hues, all worked out from the five in `f.colours` (`hues()`), so they follow the cover and the Director's key. Nothing is written in as a fixed colour, except the kit's `film()` and `starlight()`.

## Several dancers

Everybody has their own rings, shadows, reflection, drops and light from the hands, which starts in another hue for each person. The paths of light meet in the middle of the group. Looked at with `--people 2` and `--people 4`, as stills only.

## Cost & Checks

Measured via `check.sh --again twinsuns` at `--size 1398x2034` on this Mac — **5/5 `ok`** (zero STOPs, zero LOOKs):

| Flashes | Faces | Speed | Flaws | Stillness |
| --- | --- | --- | --- | --- |
| ok 1 a second, 53% at once | ok 90–134% light, colour 11 | ok 83% · 0.92 thinner · half | ok none | ok rest 10%, silent 95% |

| | back | aura | front |
| --- | --- | --- | --- |
| Limit | 0.350 | 0.120 | 0.080 |
| Usual (1p) | 0.209 ms | 0.072 ms | 0.013 ms |
| Drop (1p) | 0.211 ms | 0.100 ms | 0.014 ms |
| Drop (4p) | 0.263 ms | 0.110 ms | 0.014 ms |
| Quality 0.4 | 0.166 ms (79%) | 0.054 ms (54%) | 0.014 ms |

Whole picture: `0.922 ms` full, `0.639 ms` thinned.

If a phone needs more: take out the grains of light in `front` first, then the light of the hands.

## Why `ground: none`

The shared water lays a flat mirror over these waves and hides the two paths. So this world does the feet itself.

## For others

- **Director:** if `mood.w` creeps from 0.85 to 1 as the motion critic suggests, the rose sun can drift for the whole breath. Now it covers its way in about 250 ms.
- **Test footage:** with `--people 4` the third dancer's leg shows a piece of the room in single pictures (6.6 s). It isn't part of the world.
- **Note on Art Director notes:** Twin Suns' own `REVIEW-ART.md` notes (palm blades removed, white-gold melting sun, multi-scale cratered moon) were already in place; the dune-shadow / green-cloud details belong to Colour Burst (`powder.metal`).

## Flashes

Between two pictures the average brightness never steps more than about 4 of 255 after the reveal, in both films.

## Still to do

- The reflection is only two legs, not the real dancer. `back` doesn't get the cut-out.
- It hasn't been on a phone yet.
