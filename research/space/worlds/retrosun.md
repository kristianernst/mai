# Retro Sun

A night ride. A striped sun behind a city of tiny coloured windows, chrome peaks that play the equaliser, a wet neon grid that rushes at us, neon posts left and right on the beat. At the drop the road curls up into a tunnel, leans left for a bar and right for a bar, and unrolls again.

## How it works

It's one real place, not layers of pictures. A pixel is a ray `(x, y, 1)`, the dancer stands at z = 1 and the floor lies 0.17 below the eye.

- **One clock.** `road()` counts squares: four a beat, two in a quiet song. Grid, posts, light pools, mist and gate all use it, so nothing slips and posts leave the picture on the beat. The gear changes at an energy of 0.30, between an intro and a verse, and the cross lines fade for a moment there.
- **Floor and tunnel are one formula**, a cylinder that bends (`lift()`). `curve()` pushes the distance aside, so the ray looks for the wall in up to four steps (two at low quality).
- **Lines** know how many squares a pixel covers. Near ones are wide and soft, far ones fine, and every second line fades softly (`0.24` / `0.28`) so neither the wet floor nor the drop tunnel reads as an even net.
- **Hues.** `hue()` is a circle of seven, made only of `f.colours`, so covers and the Director's turning key change everything. The grid runs from cyan through violet to orange with distance, and a wave of colour runs along it once a bar. Each ring of the tunnel has the next hue, every fourth one its own.
- **`far(direction)`** is sky, city and chrome mountains. The eye and the wet asphalt both call it, so the evening sky and chrome peaks reflect truly in the road.
- **Equaliser:** three chrome peaks a side with broad alpine shoulders, capped below a quarter of screen height (`<= 0.225`). Bass outside and tallest, then middle, then treble. Up in 60 ms from the old height to the new one, the inner ones first.
- **Every four bars** a ring stands on the road and we ride through it on the first beat. Its glow moves from `back` to `front` before it passes the dancer.
- **Aura:** one single directional rim directly on the body edge (`d ~ 0.0006`), bright gold-rose where the sun hits and fading to zero on the shadow side (no offset outline, no armpit corners, no helmet); everything else is soft atmospheric neon haze. Moving hands write torn neon-plasma ribbons with synth sparks, accelerated via `f.reach[i]` 4-compare early-out and single-pass shading of the nearest active hand so 4-person scenes stay under budget.
- **Faces:** `back` carves a calm twilight-indigo pocket behind every `f.heads` (`face(p, f)`), `aura` dims smoothly near faces, and `front` has no shirt scanline overlay and stays clear of all faces and Juju.

## Measured

Checked with `bench/check/check.sh --again retrosun` and `cost.sh retrosun` (**all 5 columns `ok` — 0 STOPs, 0 LOOKs**):

| Column | Result |
| --- | --- |
| Flashes | `ok` — 1 a second, 53% at once |
| Faces | `ok` — 92–143% light, colour 9 (`face detail` 0.69, `face high` 1.43) |
| Speed | `ok` — 93% · 1.18 ms full / 0.64 ms thin (`thinner · half`) |
| Flaws | `ok` — none |
| Stillness | `ok` — rest 4%, silent 47% |

Fair layer costs (ms at 1398×2034, ±3%):
- `back` (limit 0.350): `0.323` usual · `0.325` drop · `0.323` 4-people · `0.239` q0.4 (73.5%)
- `aura` (limit 0.120): `0.051` usual · `0.064` drop · `0.113` 4-people (down from `0.428`) · `0.049` q0.4 (76.6%)
- `front` (limit 0.080): `0.041` usual · `0.053` drop · `0.060` 4-people · `0.035` q0.4 (66.0%)

## Film

- `/Users/kristianernst/.t3/projects/mai/build/verify-artifacts/space/retrosun-drop.mp4`
