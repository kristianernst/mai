# Orrery

For classical music, piano, opera and film scores. People dance on the enamel dial of a huge clockwork, under a lamp of lit alabaster, among brass rings and jewels.

## What happens

| Moment | Picture |
| --- | --- |
| It appears | A pen of light draws the orbits, one after the other |
| Soft music | The lamp, two orbits, the dial |
| Louder (`mood.x`, a little `sound.w`) | A small gear, a third orbit and the heavy engraved ring join in at about 0.29. From about 0.6 a big wheel comes in right at the lens, out of focus |
| Every beat | The dial moves by one minute, with weight. A small ring of light runs out from the feet |
| Every bar | The hand has gone round once. All jewels stand in one line, and a beam runs outwards through them |
| Every four bars | The corona of the lamp reaches further |
| Every eight bars | One large jewel drifts past behind the dancer, another stone each time: ruby, jade, opal, lapis, amber, moonstone, amethyst |
| Held breath | The rings fold into one string of jewels, the lamp goes dark like a sun in eclipse |
| Drop | The lamp pulls the string in and six enamel petals open within a beat, the nearest first. The middle rises up and to the left. Two bars later the pen draws the orbits again |
| Round the bodies | Loose threads, partly behind and partly in front, with light that runs along them on the melody. Hands write in gold |

Without a beat (`beat.w` up to 0.2) a beat is one second of `time.x`.

## For up to four people

Threads, ink, shadows on the dial and spots of light on the clothes are there for everybody, each with their own hue. With more than one person everybody gets two threads. The large wheel makes room for whoever stands furthest right.

## How it's made

- An orbit is a circle in space, drawn as the exact ellipse it makes on the picture. Slope and bend of that ellipse give the distance in one step.
- All poses are known beforehand (`rests`, `opens`). One look at the plane they share says which orbits can touch a pixel, only those are calculated.
- Petals use the same circles with an outline of their own (`leaf`). Their colour is light that goes through glass: the thicker, the deeper.
- Things with weight use `ticks()`. Light uses `arrives()` and `meets()`, with smooth bar-beam and glint transitions so nothing jumps off the beat.
- Active faces (`f.heads`) get soft peak glare compression in `back` and gentle rim softening in `aura`, so drop bloom never washes out light or dark skin.
- Hand ink culls immediately against `f.reach[h]` and uses hot white-gold nibs dissolving into rose, violet, and sapphire dust (with a fast polyline path for crowded/thrifty frames).
- Gold follows the cover (`f.colours`). Jewels keep their own colour and take 14 % from the cover.

## Check & cost at 1398 x 2034 on the M2 Ultra, in ms

`check.sh --again orrery`: **5/5 `ok`** (Flashes `ok 1/s, 54%`, Faces `ok 89–139%, colour 8`, Speed `ok 87% · 1.18 thinner · half`, Flaws `ok none`, Stillness `ok rest 4%, silent 71%`).

| Layer (limit) | usual | drop | 4 people | q 0.4 |
| --- | --- | --- | --- | --- |
| `back` (0.350) | 0.279 | 0.303 | 0.308 | 0.193 (64%) |
| `aura` (0.120) | 0.086 | 0.104 | 0.121 | 0.052 (50%) |
| `front` (0.080) | 0.066 | 0.063 | 0.064 | 0.034 (54%) |
| Whole (full / thin) | — | 1.185 / 0.659 | — | — |

## Still to improve

- Not tried on a phone or with a real camera picture yet.
- `beat.y` starts again after 1024 beats. Orbits with three jewels jump once at that moment.
