# Midnight Ring: notes

For jazz, swing, blues and bossa nova. The shader is `midnight.metal`. State: round four, 23 December 2026.

## The picture

The night side of a giant planet, with its ring going around it: out from behind on the left, past us in front. The sun stands behind the planet on the left.

**Gold leads, then rose, then petrol.** Gold is the planet's edge, the ring and any smoke that comes near it. Rose is where things turn. Petrol is the shade. Violet lives only in the light at the pole and in a hairline of the ring's spectrum.

## What's in it

- **Ring.** Three bands with clear gaps and a thin lonely one outside. Clumps travel along it, so one sees it turn. Near the sun it spreads into copper, rose and petrol. Grains of ice flash in white, rose and petrol.
- **Warm rim.** The near side glows and lights the dust below it. This is what carries the picture before the drop, also in a thumbnail.
- **Night side.** Towns along the bands of cloud, lightning far away, an aurora at the pole.
- **Smoke.** One thread that begins at the ring, bends, opens and tears.
- **Moon.** Every four bars one comes out from behind the planet, with its shadow on the ring.
- **Breath** (`aura`). Gold at the body towards the sun, then rose and petrol.
- **Hands.** Up to eight. Each leaves smoke that is thin at the hand, widens, frays and is gone after a second. Every other person starts in petrol instead of gold. It reads `f.trail` itself and draws nothing across a gap.
- **Two people close together.** A thread rises from the inner hand of each, and the two wind around each other. With more than two, the closest pair has it.
- **In front of the lens.** A few grains of ice, never above chest height.

## How the music drives it

| Music | What happens |
| --- | --- |
| Bass | The rim breathes. The light leaves at the sun and runs along the ring |
| Beat | The ring rocks once every two beats, 0.16 beats late. Two lamps in the smoke take turns, gold and petrol |
| Ride cymbal | Ding, ding-a-ding on the ring, the aurora and the ice |
| Chord | One lightning a beat, one every two beats above 120 BPM |
| Held breath | The rocking stops, the planet's shadow covers most of the ring |
| Drop | The sun flares, smoke parts, two short arcs of colour stand beside the sun, and a glint with a wave of colour runs along the ring |
| Energy | In a lively song about a third of the drop's light stays |

All hues come from `f.colours`, so they follow the cover and the Director's key.

## Cost

Measured via `cost.sh` at 1398×2034 (reference-normalised, ±3%), in milliseconds:

| | back | aura | front |
| --- | --- | --- | --- |
| Usual (1 person) | 0.201 | 0.069 | 0.038 |
| Drop (1 person) | 0.203 | 0.087 | 0.038 |
| Drop (4 people) | 0.204 | 0.165 | 0.038 |
| Drop (quality 0.4) | 0.169 | 0.057 | 0.021 |
| Limit | 0.350 | 0.120 | 0.080 |

- Whole frame: `0.937 ms` full / `0.605 ms` thinned (`q 0.4`, `0.72×` scale).
- `aura` at quality 0.4 is `65.5%` of full drop cost (`0.057 / 0.087 ms`), using linear hue derivation, 1-segment hand smoke, and single-sample breath wisps.
- `smoke_of_hands` uses a 3-point coarse AABB + 2-chord capsule reject and scans segments with cheap dot/min ops before shading once per hitting hand; `duet` culls tightly on corridor bounds and strand distance before sampling noise or hues.

## Checks (`check.sh --again midnight`)

Zero STOPs across all five columns:
- **Flashes:** `ok` — 1 a second, 54% at once.
- **Faces:** `LOOK` — 118–138% light, colour 8, 45% detail (dark room drop) via `face_clear()` across all `heads` and softened drop flare behind `f.head`.
- **Speed:** `LOOK` — 73% slowest layer (`aura` 0.087 ms drop, 0.165 ms with 4 people), 0.94 ms full / 0.61 ms thinned.
- **Flaws:** `ok` — none (0 off-beat frame jumps: cloud lightning uses a smooth quadratic sheet-lightning bloom and clean tail fade before wrap; `tap()` uses a ~50 ms smooth onset; moon fades smoothly at pass ends).
- **Stillness:** `ok` — rest 5%, silent 73%.

## Checked

Full `check.sh --again midnight` sheet (`/tmp/space-check/midnight/sheet.jpg`), 2-person duet stills (`/tmp/space-midnight/two.png`), quality 0.4 stills (`/tmp/space-midnight/q04.png`), and 16 s drop film (`/Users/kristianernst/.t3/projects/mai/build/verify-artifacts/space/midnight-drop.mp4`). All Round 3 Art Director fixes verified intact (single smoke thread starting at the ring, cities along cloud bands, ice grain glints in white/rose/petrol, curlier hand smoke on fast drops).

## Still open

- Four-person `aura` (`0.165 ms`) is a non-STOP `LOOK` when four people overlap; real separated dancers stay closer to solo cost.
- In `midnight-two.mp4`, at about 10.6 s, a leg of the left dancer turns see-through. That comes from the cut-out, not from this world.
