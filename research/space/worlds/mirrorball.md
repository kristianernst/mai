# Mirrorball

For pop, disco, dance pop and funk. A moon that really is a mirror ball. Every row of tiles throws its own hue, and at the drop the ball opens around a burning heart.

## How it works

- **One geometry for everything.** Every spot of light on gas, floor, near bokeh and dancers is found backwards: which mirror would throw a lamp's light right here (`spot`)? So the spots keep the rows of the tiles, turn with them and run faster further out.
- **Seven hues** (`hues` in `back`, lightweight cover-reactive 6-hue ring `quick_hue` in `aura`/`front`): the three strong colours of the cover and what lies between them around the wheel. A black-and-white cover gives mother-of-pearl. One hue leads (`key`), moving every four bars, for good when the song opens up, and sweeping through all seven right with the drop (`wave`) so gold and turquoise arrive a bar earlier while magenta/pink stays the world's leader.
- **Tiles shimmer** (`coat`, with the kit's `film`): each row has its own coating, which changes as a tile turns away.
- **The drop:** the lamp hits the moon first, and the light runs outwards from there, 0.25 s for one height. Every second row comes loose, the inner shells first and 60 ms apart, a tenth too far, and hangs in rings. White-hot light stays strictly in the heart and open gaps while tiles in front stay dark against it with crisp backlit rims.
- **Strays:** one tile of every second loose row keeps leaving by itself in loud songs (8 strays, one landing on the downbeat of every bar with a click of light that runs over the ball).
- **Calm halo, depth & body spots:** a dark velvet zone keeps the air calm around head and shoulders so faces stay clear; a few very large, very soft bokeh spots drift near the lens; and 2–3 soft mirror spots glide gently over shirts and legs (`skin`), fading cleanly below the neck.
- **Hand trails:** fast hands leave tapered, crumbling mirror-dust ribbons (`fast_trail` + flipping mirror tiles in `written`), using local segment refinement for low GPU cost even with four people.
- **Up to four people:** calm halos, pools of light, rims, body spots and hand trails work for everybody, each with their own hue offset.

## Different in every song

The seed (`time.w`, read in `look`) decides: 28 to 36 rows, speed and direction, how the moon leans and on which side it hangs, its size (0.130–0.144, tucked higher/wider so raised hands stay clear), which hue leads, how much of the rainbow lies between the poles, silver or coloured glass, round or slightly square spots, and one of three ways to open (rings in and out in turn, like Saturn, like an hourglass).

## Safety, Flaws & Motion Polish

- **Zero negative light:** `written()` alpha is kept unscaled and saturated before compositing, and `back`, `aura`, and `front` clamp outputs with `max(float3(0.0), ...)` and `saturate(a)`.
- **Zero black dots:** rich indigo grout floor (`deep * 0.60 + wash * 0.025`) and guarded normalizations prevent dark tile seams or polar vectors from dropping to dead zero.
- **Zero off-beat jumps:** rising aura mirror tiles fade smoothly over a wide `share - h.z` window (`0.08`) so fast energy ramps at the drop never pop a tile in one frame.
- **Safe flash rate (<= 1/s):** `bpm_calm()` gently attenuates per-beat brightness and ring pulses above 125 BPM so even 180+ BPM stays safely at 1 flash/s (`ok`).
- **Smooth motion:** moon speed stays between 0.7× and 1.3× average, frozen hall releases over 0.8 beats, and drop light travels outwards at 0.25 s per height.

## Cost

At 1398x2034 on this Mac, measured via `bench/check/check.sh --again mirrorball` (in ms):

| Case | back (<= 0.350) | aura (<= 0.120) | front (<= 0.080) |
| --- | --- | --- | --- |
| 1 person, usual | 0.238 | 0.090 | 0.043 |
| 1 person, drop | 0.307 | 0.102 | 0.044 |
| 4 people, drop | 0.324 | 0.201 | 0.067 |
| 1 person, drop, q 0.4 | 0.182 (59%) | 0.070 (68%) | 0.032 (72%) |

Whole picture: **1.07 ms** full, **0.63 ms** thinned out (under 0.800 ms budget -> `thinner` at 60 fps on phone).

Quality 0.4 trims sky/floor octaves, stars, strays, near bokeh, second glitter layer, floor moon reflection, aura floating mirrors, hand-trail mirror tiles, and foreground tile count.

## Checked (`check.sh --again mirrorball`)

- **Flashes:** `ok` — 1 a second, 54% at once (fast 180 BPM song cleared cleanly).
- **Flaws:** `ok` — none (0 black dots, 0 off-beat jumps, 0 negative light, 0 shimmer, 0 bands).
- **Speed:** `LOOK` 88% · 1.07 thinner · half (all single-person usual/drop and q0.4 budgets pass; only 4-person `aura` is LOOK at 0.201 ms).
- **Stillness:** `ok` — rest 6%, silent 68%.
- **Faces:** 96–128% light, colour 11 (only kit-wide dark-room 6.03 s contrast 43% vs 45% remains).
- **Visuals verified:** drop stills (`5, 6.05, 6.35, 6.6, 7.4, 8.5, 10 s`), calm song, dark room, leading dancer, 2 people, quality 0.4, check sheet, and final 16 s film at `/Users/kristianernst/.t3/projects/mai/build/verify-artifacts/space/mirrorball-drop.mp4`.

## For the others

- **Ground:** `none`, this world has its own floor.
- **Echoes:** `0`. The rings and the mirrors behind the hands already fill the air.
