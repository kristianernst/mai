# Pulsar

Techno, house, trance, drum and bass, EDM. A neutron star hangs over the dancer, so raised arms hold it. Two beams sweep once a bar, and the lower one rakes over a small dark planet like a spotlight over a stage.

## What the song does

| Song | Picture |
| --- | --- |
| Bar | One full turn of the star, from `beat.z`. It repeats exactly, so there's no seam |
| Beat | The field steps outwards by one shell with soft weight (`ticks()`) and rests until the next beat. A faint ring runs over the planet |
| Treble | Gold, rose, and white charge beads sparkle along the lead field lines; shoulder current pulses down |
| Energy | Reach of the field, width and strength of the beams |
| Held breath | Beams shrink to a hairline, the field pulls in and dims smoothly |
| Pause / silent | Outer shells fade inward until only the innermost shell and star remain; beams narrow to a hairline |
| Drop | Star rises smoothly over ~65 ms and radiates a gold-to-ice wave outwards along the field lines (decay >= 250 ms, single bright burst). Beams snap upright after ~100 ms with a slight overshoot and settle within ~300 ms, opening into a subdued prism cone below the dancer |

## Round 3 Safety + Polish Pass

- **Flash safety (`check.sh` Flashes: `ok` — 1/s max, 0 STOPs):** Removed the 1-frame hush cutoff at the drop (`o.hush` now lifts smoothly over ~220 ms), added a ~65 ms rise (`drop_rise`) and >= 250 ms smooth decay on the drop star burst, beam power, and field wave, and replaced step-based bead twinkle with smooth oscillation.
- **Leading hue & harmonious body lighting:** Updated palette to `#02040D #7B42FF #36D4FF #CBEBFF #F7FAFF` (ice blue `#36D4FF` leading, royal violet `#7B42FF` opposite lamp, warm gold surprise at the drop wave and charge beads). Eliminated the salmon + lime chest split by keeping ice blue and royal violet cleanly separated for `Stage.metal`'s two-lamp solver.
- **Clean aura, shoulder field lines, and halved prism glow:** Replaced broken body/knee outlines with soft star-facing shoulder/arm glow (keeping faces and legs clear) plus 2–3 crisp magnetic field lines sweeping from shoulders/hands into the star. Halved the prism beam and planet pool brightness between the legs at 6.35 s so the star stays brightest. Fixed `hold()` so raised-arm wings decay smoothly over ~600 ms instead of vanishing in one frame (also eliminating the 0.5 s loop flaw).
- **Multi-person hand light:** Adopted `for (int h = 0; h < hands(f); h++)` with `ink(p, f, h)` in `front()`, tapering rapidly from white-hot core to ice/violet with gold sparks, verified with `--people 2` and `lead`.
- **GPU budget & quality 0.4 scaling (`cost.sh` at 1398×2034):**
  - `back`: 0.271 ms usual / 0.342 ms drop / 0.266 ms at q 0.4 (limit 0.350 ms)
  - `aura`: 0.056 ms usual / 0.059 ms drop / 0.060 ms at q 0.4 (limit 0.120 ms)
  - `front`: 0.059 ms usual / 0.074 ms drop / 0.048 ms at q 0.4 (65% of drop; limit 0.080 ms)
  - Whole picture thinned (q 0.4): **0.728 ms** (under 0.800 ms engine budget -> 60 fps on phone)

## How it's made

Nothing is marched; everything is solved analytically.

- **Field:** Three 3D dipole meridian planes (6 loops; 2 planes / 4 loops at q 0.4) with `L = r³ / (ρ² · mixed)` and analytic screen-space line distance.
- **Beams:** Exact angular integral with fast cone rejection, two-depth volumetric smoke, fine sparkling dust motes, and a subdued prism split at the drop.
- **Planet:** Cratered sphere with polar aurora curtain and beat-driven ground ring.
- **Aura & Front:** Smooth outline-based upper-body current (face and legs clear), fast analytic foreground field curves, and speed-culled multi-person `ink()` hand trails.

`// ground: none`, because the world brings its own planet.

## Artifacts

- Final 1080×1920 drop film: `/Users/kristianernst/.t3/projects/mai/build/verify-artifacts/space/pulsar-drop.mp4`
- Verification sheet: `/tmp/space-check/pulsar/sheet.jpg`
