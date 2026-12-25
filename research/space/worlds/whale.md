# Deep Blue

Deep water that is space at the same time. Indie, alternative, dream pop, shoegaze, post-rock. Turquoise leads, a coral belly is the surprise.

**The one idea:** a humpback, far larger than you, passes behind you with one stroke of the tail every two bars. At the drop it comes up from below and swims over you, with its chest full of light.

## What's in the picture, from far to near

1. Old stars and thin clouds of light, deep down.
2. Shafts of light from the upper left. The beat runs through them from left to right.
3. Whales: a mother and her calf, later a single one far away.
4. Jellyfish that pulse smoothly on the beat: one large hero jellyfish close on the left lit warmly from inside (coral-pearl core), with tiny distant jellyfish far away in a zero-uniform cellular field.
5. Plankton in clustered depths, never evenly, skipped behind the opaque drop whale.
6. Around the dancers: bioluminescent plankton trails where hands stir the water (CPU `f.reach` bitmask rejection, stride-2 segments with carry, coral-pearl-turquoise-blue). Quiet echoes (`// echoes: 0.10`) so unlit echoes never distract beside the dancer.
7. In front of the lens: soft discs, and at the drop the rising wake. It leaves out everybody who dances, and Juju.

## How the whale is made

- `ribs()` / `ribs_slope()` are degree-5 analytic polynomials in `sqrt(u)` matching the 13 humpback cross-sections within 0.005 with zero dynamic array indexing. `spine()` is the wave from chest to tail.
- `dist()` is the distance-only SDF used inside the `meet()` raymarch loop (keeping `Spot` completely out of loop registers); `map()` runs once on the final hit point. Left and right pectoral fins have separate pose-fitted boxes in `meet()` so belly rays start right at the belly.
- `normal()` is 100% analytic for body, pectoral fins, fluke, and dorsal fin (zero extra SDF samples).
- `skin()`: ~12 broad soft throat pleats from wide blunt chin to navel (bright along ridges), mouth line curling to the glinting eye at the corner, smooth dark belly below, coral glow concentrated in the chest, organic flank contours & starry milky band in calm song.

## When

| Time | What |
| --- | --- |
| 0 to 20 s | Mother and calf pass, turn outside the picture and come back far behind |
| 20 to 34 s | A single whale crosses in the distance. Then all of it again, the other way round |
| Held breath | They glide on as dark silhouettes. Something glows coral, far below |
| Drop | The head breaks through the lower edge, rises almost a whole view in 0.7 s, then slows down. The light climbs with it |
| Two bars later | The fluke is gone, the wake settles, mother and calf come back |

## Good to know

- `rise()` and `since()` read the time from `mood.z`, which has to fall evenly over eight beats.
- **Keep pure functions of `Frame f` unconditional at the top of `back()` and `aura()`** (`hues`, `tour`, `hero_lantern`, `member`, `key`), and keep `Whale` compact (`half`-packed). Apple Silicon's compiler hoists them into the per-draw uniform preamble; moving them inside a per-pixel branch breaks hoisting and adds +0.05 ms.
- Never put `Spot` inside the `meet()` raymarch loop: splitting distance-only `dist()` from single-hit `map()` cut ~0.06 ms off `back` by slashing loop register pressure.
- `blade()` must never compare with exactly 0, and must be used for the flat snout (`c < 0.16`) so the chin never dents; past the snout (`c >= 0.16`), 1-sqrt radial bound is exact on surface and conservative.
- `living()` is the ramp of everything that glows. It goes from coral to turquoise through white, so it never gets pink. `spark()` colours single lights.
- Keep `meet()` conservative approaching skin (`1.05` step) and accelerate only when receding past a grazed silhouette (`near > prev`), so the far pectoral fin stays cleanly attached behind the belly even at `q 0.4`.

## Cost & Checks

All layers are **under budget** (`cost.sh --again whale`, `1398x2034`, quiet-normalized):

| Layer (limit) | usual | drop (7.2 s) | four people | q 0.4 |
| --- | --- | --- | --- | --- |
| `back` (<= 0.350 ms) | **0.268 ms** | **0.319 ms** | **0.312 ms** | **0.240 ms** (75%) |
| `aura` (<= 0.120 ms) | **0.079 ms** | **0.101 ms** | **0.121 ms** | **0.077 ms** (76%) |
| `front` (<= 0.080 ms) | **0.014 ms** | **0.042 ms** | **0.041 ms** | **0.033 ms** (79%) |
| `whole` (full / thin <= 0.800 ms) | — | **1.143 ms** | — | **0.706 ms** |

`check.sh --again whale` passes all five checks with **zero STOPs and zero LOOKs**:
- **Flashes:** `ok` (1/s, 54% at once)
- **Faces:** `ok` (81–124% light, colour 9)
- **Speed:** `ok` (88% · 1.14 thinner · half)
- **Flaws:** `ok` (none, 0 jumps)
- **Stillness:** `ok` (rest 9%, silent 77%)
