# Candy Galaxy

**The idea:** a gum bubble hangs behind the dancer. It swells with every beat, shimmers like soap while the song holds its breath, and **tears open at the drop** into glossy gum drops, bubbles and sprinkles. Around it lies a candy land at night lit from inside, with deep berry foreground shadows and midnight sky so the bubble glows as the true lamp.

## What's in it, from far to near

1. A deep midnight-berry sky with a milky way of sugar grains and a dark dust lane
2. A lemon drop, a lollipop with a mint jelly ring and a blueberry jelly—all glowing lamps with a smooth colour pulse orbiting the ring
3. Cotton candy banks on the horizon in glowing mist
4. Raymarched waves of whipped cream rolling away to the horizon, lit from inside by glowing sweets and soft fairy lights in the folds (`// ground: none`, `// echoes: 0`)
5. Soap bubbles and sprinkles rising from the cream, with a swarm every four bars
6. The iridescent gum bubble: clearer film in the middle so colour concentrates at the soap rim, tearing cleanly at the drop
7. The aura: uneven jelly hugging the body (bright on the lamp's side, calm around every face), plus `hands(f)` + `ink(p, f, h)` iridescent sugar-soap hand trails
8. Two or three soft bubbles and drop sprinkles right at the lens, keeping clear of Juju

## How it moves & safety

- **Epilepsy-safe musical light (1 flash/s max, even at 180 BPM):** `passing()`, the travelling under-cream wave, fairy lights, ring orbit, and sugar grains run on smooth two-beat cycles (`f.beat.y * 0.5`, <= 1.5 Hz at 180 BPM) with gentle cosine/bell envelopes, phase-staggered across cells so no large region flashes or jumps off-beat.
- **No loops or jumps:** Prime, mutually incommensurate `ROUND` multiples in `gum()` (periods 60.2 s, 35.3 s, 19.3 s, 11.5 s, 7.4 s), `lollipop()`, `berry()`, `sugared()`, and slow lateral cream drift eliminate visible loops. `soap()` and `sprinkle()` guard tiny radii so spawning/fading particles never flash or pop.
- **Calm faces:** `head_clear()` softens bright aura highlights, drop glow, drop wave, and bubble film directly behind every detected `f.heads[i]`.

## Cost

Measured by `check.sh` (fair cost at 1398×2034 on this Mac, ±3%):

| Layer | Usual (1p) | Drop (1p) | Drop (4p) | Quality 0.4 (drop) | Limit |
| --- | --- | --- | --- | --- | --- |
| `back` | 0.228 ms | 0.288 ms | 0.301 ms | 0.199 ms (69%) | 0.350 ms |
| `aura` | 0.071 ms | 0.111 ms | 0.114 ms | 0.053 ms (48%) | 0.120 ms |
| `front` | 0.017 ms | 0.053 ms | 0.053 ms | 0.033 ms (61%) | 0.080 ms |

Whole picture at worst drop second: **1.174 ms** full · **0.655 ms** thinned (`thinner · half`, 60 fps on phone budget 0.800 ms).

## Checked

`check.sh --again bubblegum`:

| Flashes | Faces | Speed | Flaws | Stillness |
| --- | --- | --- | --- | --- |
| **ok** 1 a second, 54% at once | **LOOK** 121–162% light, colour 6 | **ok** 93% · 1.17 thinner · half | **ok** none | **ok** rest 6%, silent 56% |

Also verified visually across `sheet.jpg` (9:16, 3:4, 1:1, 4:3, groove, Reduce Motion, silent song, 3 skin tones bright & dark), `--footage lead` hand `ink()`, `--people 2`, and final film `build/verify-artifacts/space/bubblegum-drop.mp4`.
