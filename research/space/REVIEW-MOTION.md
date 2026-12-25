# Movement, seen picture by picture

Judged from pictures 1/60 s apart, slices through one line of the picture over time, and measured light. All times are seconds in the bench with `--from 14 --bpm 120`, so a beat is 0.5 s, the held breath starts at 5.0 and the drop is at 6.0. Every world says which version I saw. If yours is newer, check first whether the note still fits.

**Second round, 23 December, from 20:05.** Worlds follow one by one, in the order the lead asked for.

## True for all of them

### Three rules that would lift everything

1. **Light may jump on the beat, things may not.** `pulse()` goes from 0 to 1 within one picture. That's right for a flash. On a place, a size or a speed it's a twitch. Anything with weight takes 60 to 120 ms to get going, arrives a little too far (5 to 12 %) and settles:

   | How big it looks | Starts after the beat | Fastest after | Too far by | At rest after |
   | --- | --- | --- | --- | --- |
   | Tiny: sparks, tiles, dust | 0 ms | 30 ms | 12 % | 250 ms |
   | As big as the dancer | 20 to 40 ms | 90 ms | 8 % | 450 ms |
   | Planets, stars, curtains | 60 to 120 ms | 250 ms | 3 % | 1 to 2 beats |

   The same beat then reaches the near things first and the far ones last. That overlap is what makes depth move.

2. **Heavy things never stop and start on every beat.** A planet that turns, a sea, a sky: keep their speed between 0.8 and 1.4 times the average. If it falls to nearly nothing before each beat, it looks like the hand of a station clock.

3. **Light travels.** It leaves from somewhere, passes the dancer and gets somewhere. If the whole picture gets brighter in the same picture, it's a switch. Give it a delay of 0.25 to 0.5 s per height of the view, measured from its source, and let its hue change on the way.

Juju lands exactly on the beat and is highest halfway between two of them. What bounces or bows in a world should do the same: low on the beat, high on the “and”. Then both dance to the same music.

### Breath and drop, in five steps

| When | What |
| --- | --- |
| Breath begins | Movement dies down within 250 ms, light within 400 ms. One thing keeps glowing |
| While it lasts | Real stillness, but not a frozen picture: one thing draws in slowly, 5 to 8 % towards the dancer |
| Drop, 0 to 60 ms | The light, from *one* place |
| 60 to 250 ms | The shapes, near ones first. They fly out fast, 8 to 12 % too far |
| Up to two bars | They settle at different times. A wave of hues follows the light, one height in about 0.8 s |

### Big things that hang on a hand

A hand can cross the picture in 150 ms, and its place trembles by a pixel or two all the time. A curtain or a sky that follows it directly jumps and shivers. The hand itself, sparks and trails may follow at once. Everything larger should follow the *last second and a half*, which `f.trail` holds. The weight is 0 at both ends, so nothing jumps when a place comes or goes:

```metal
/// How high a hand has been lately, 0…1, with the weight of something big. from and to are heights in the view.
inline float lately(constant Frame &f, int hand, float from, float to) {
    float sum = 0, all = 0.05;
    for (int i = 0; i < 16; i++) {
        float4 a = f.trail[hand * 16 + i]; if (a.z < 0) continue;
        float w = sin(M_PI_F * saturate(a.z / 1.6)); w *= w; all += w; sum += w * smoothstep(from, to, a.y);
    }
    return sum / all;
}
```

### For the owners in `APP.md`

| Owner | What I saw | What should happen |
| --- | --- | --- |
| **Director** | On a pause `beat` stops within one picture (`count` in `SpaceScore.swift`). Everything that turns, rocks or steps with it freezes in the middle of a move | Let it run down like a record player that's switched off: the speed of the beat falls to 0 within 0.6 s, `went * exp(-t / 0.2)`. On play, speed up again over 0.3 s |
| **Director** | `mood.w` is 1 after about 200 ms and then flat, so a world can't know how long the breath already lasts, and nothing can draw in | `hush` goes to 0.85 as fast as today and creeps on to 1 over the next second. Worlds can use `smoothstep(0.85, 1.0, f.mood.w)` for what gathers |
| **Director** | On a pause `time.z` flies on at a third of its speed, for as long as the pause lasts. Rain slides, stars stream past, and nothing comes to rest | Let the flight slow down to a tenth of that within a second, `travel += step * … * (isPlaying ? 1 : 0.1)`, softened over a second. `time.x` can go on, so lights still breathe |
| **Director** | Reduce Motion: every world is a good still picture, I looked at 19. But `time.y` goes on, so everything that hangs on “just arrived” still flies. Stardust glides towards its galaxy for three seconds, the clockwork of Orrery sets itself up | With `isCalm`, send `time.y` as 60 plus the seconds from the start. Then every world has already arrived |
| **Light and kit** | The bench drops `sound.w` from 0.70 to 0.12 at 5.0 and back to 1 at 6.0 within one picture. In the app it falls over about 350 ms and rises over 16 | Smooth it the same way in `frame()`, or artists repair a jump that doesn't exist |
| **Light and kit** | With `--fps 60` the speed of the hands (`hands[i].z`) flips between 0 and double in every picture, because the joints only change 30 times a second. Everything that hangs on it flickers | In `frame()`, work the speed out only when the joints are new, with 1/30 s. The same goes for `SpaceDancer.fill` (Cut-out) on a 120 Hz screen |
| **Light and kit** | In the bench `veil.w` jumps with the feet, so grounds and horizons hop along with every jump. In the app it's calm (`SpaceDancer`: down 9 a second, up 0.8 a second) | Do the same in `frame()`. And for every world: a ground, a hill or a house never hangs on `veil.w`, only shadows and footprints do |
| **Light and kit** | What passes from behind the dancer to in front of them loses its glow in one picture, because `front` isn't in the bloom | Put `front` into the bloom at half its strength |
| **Light and kit** | The reveal: the dome slows down as it closes (it needs from 1.3 to 1.6 s for the last third), then the ring on the floor shoots off at 1.7. Slow arrival and fast departure don't belong together | Let the dome speed up until it hits the floor: radius `1.04 * (1 - pow(x, 1.8))`. Shut at 1.5 s, on a beat, and the ring starts in that very picture |
| **Light and kit** | From 0.0 to 0.6 s almost nothing moves | Let the lights of the room go out in the first 300 ms, from the ceiling down |
| **Passages** | The best movement of all. It breathes in, hangs for 100 ms and lets go on the beat. Keep it exactly like this | |

## Mirrorball

*Version of 17:42:35.*

**Must stay:** the hues that sweep across the whole hall from 6.5 to 8.0, tiles and spots together. That's light that travels. And the idea that everything hangs still for one beat after the drop.

1. **The moon ticks like a clock**, on every beat, best seen from 1 to 5 s and in the fast song. At the beat it turns about 8 times as fast as just before the next one, from 0.12 to 1.0 radians a second, and gets there within one picture. Every spot in the hall jerks along with it. It's `spin()`, line 34: `0.075 * … * ((1 - exp(-5 * b)) * 1.00678 - b)`.
   *Instead:* a planet with a hum in its step. Speed between 0.8 and 1.4 times the average, fastest 90 ms after the beat: use `0.012 * … * sin(2 * M_PI_F * (b - 0.18))` in place of the whole bracket and its 0.075. Give the beat to the *light* on the tiles, not to the turning.
2. **At 6.5 s the frozen hall starts at full speed within one picture.** The slices have a sharp corner there. In `spin()` the `min(s, 1.0)` lets go at once.
   *Instead:* let go over 250 ms. Replace `min(s, 1.0)` with a soft one that reaches its end at s = 1.4, and let the rings start one after the other, 60 ms apart, from the inside out.
3. **The drop switches on.** From 6.0 to 6.12 s the picture gets brighter by about 7 of 255 in every picture, at all places at the same time (0.78, where 1 means all at once). Before that, from 5.25 to 6.0, nothing moves at all.
   *Instead:* the lamp hits the moon first (0 ms), the spots light up outwards from it at 0.25 s per height, the floor comes last at about 200 ms. During the breath, let the spots creep back towards the moon by 6 %, so there's something to let go.

*Also:* on a pause it comes to rest beautifully. Small lights twinkle each in its own time.

## Supernova

*Version of 20:03:34.*

**Must stay:** the breath and the drop, the best of all worlds. The star falls into itself within 170 ms, one point glows in the dark, then the burst, and the ring that leaves it slows down as it gets bigger. The hot point that grows back into the star from 8.5 to 10 s is lovely too. Don't touch any of it.

1. **The shells climb a staircase.** From 6.5 s on, and in the fast song: on every beat all threads jump outwards in one picture, slide back during the beat, and jump again. Between two pictures the whole world moves 8 to 10 times as much as a moment before. It's `0.07 * bass` in line 190, because the bass itself jumps.
   *Instead:* the push arrives late and softly, first at the inner shell and then further out. Not `bass` but
   `float late = f.beat.x - 0.10 - 0.25 * life; float shove = f.sound.w * smoothstep(0.0, 0.18, late) * exp(-3.0 * max(0.0, late));`, and 0.045 in place of 0.07. That runs outwards like a pressure wave. The same for the size of the star in line 162, with a delay of 0.04.
2. **On the beat everything gets brighter in the same picture,** also in the calm song (measured 0.93, where 1 means all at once). The wave of light in lines 138 to 139 is the right idea, but `0.32 * bass` in line 164 drowns it.
   *Instead:* `0.10 * bass` there, and the wave twice as bright. Let it start white gold at the star and arrive violet at the edge, after 0.6 of a beat.
3. **The rays of the burst stand still.** From 6.4 to 7.9 s the same spokes shine at the same places and only get darker, like a sticker.
   *Instead:* they turn by about 6 degrees in two bars, and each one gets longer and shorter by 25 % in its own time, between 0.6 and 1.4 s. Long ones die first, and what's left goes from white through rose to violet.

*Also:* in the calm song the same jump on the beat is there at half the strength. There it should be gone completely. The breathing of the cracks is enough.

## Retro Sun

*Version of 20:04:53.*

**Must stay:** the road. Lines, posts and gates run on one clock and don't slip once. The floor that curls into a tunnel from 6.1 to 6.5 s and unrolls from 9 to 10 is the best change of shape anywhere, and the hues run through the tunnel ring by ring.

1. **The sun hops.** At the drop it jumps up by about 0.17 heights in 200 ms and stops dead. It even leaves *before* the drop, at 5.92 s. Something that big and far away can't be that quick. `at_sun()` in line 87 hangs it on `mood.x`, which rises suddenly.
   *Instead:* let the drop lift it, `since(f)` in beats: nothing for the first 0.1 beat, then up over 2.5 beats with a soft end, 4 % too high at beat 2, and down to its place by beat 4. Without a drop, let it follow the energy only half as far.
2. **The gate loses its glow in one picture.** In the fast song at 3.767 s the ring passes from behind the dancer to in front of them. The ring goes on well, but its halo is gone from one picture to the next, and the whole back gets darker by 22 of 255. The front gets no bloom, and line 396 switches with `step(1.0, …)`.
   *Instead:* fade the halo out before that, from distance 1.6 to 1.0, and draw a wide soft glow of your own in the front, `exp(-d * 9) * 0.2`, that fades in at the same time.
3. **All peaks jump at the same moment, from 0 to full in one picture,** and `hash21(beat, …)` in line 207 gives each a new height at once. So they twitch more than they play.
   *Instead:* up in 60 ms, `smoothstep(0.0, 0.12, f.beat.x)` times the band, 8 % too high, and the outer ones 25 ms after the inner ones. Blend the old height into the new one over the same 60 ms. In the calm song a third of the height is enough.

*Also:* the light on the tips of the hands appears nicely and takes 0.7 s to go. That's how a hand should be answered. The pause is graceful, the road rolls out.

## Campfire

*Version of 20:05:42.*

**Must stay:** the sparks. They shoot up, slow down, hang, turn from gold through rose to violet and become stars. That's the most beautiful movement of a small thing anywhere, and it's real physics. Also the breath: the fire sinks, the stars come out.

1. **At the drop the whole sky switches on.** At 6.0 the picture gets 19 of 255 brighter in one picture, everywhere at once. The lovely wave of colour (line 47) follows 0.3 to 0.9 s later and finds the light already on. It's `0.60 * f.mood.z * f.mood.z` in line 133 and `0.9 * …` in line 22.
   *Instead:* the fire flares first, up in 60 ms. The sky gets its light only *behind* the wave: multiply those terms by `smoothstep(-0.02, 0.12, behind)`. The wave starts at 0.7 heights a second and slows to 0.35, so it reaches the hills a beat and a half later. The fireflies light up last, in the order in which it passes them.
2. **The fire beats like a drum.** `0.34 * f.sound.x` lifts it within one picture on every beat, together with the stars that flare in line 72, also in the calm song. Wood doesn't do that.
   *Instead:* 0.12, and late: `smoothstep(0.0, 0.35, f.beat.x) * exp(-2.5 * f.beat.x)` times the loudness. The flames lean a little instead of getting brighter. The stars that flare take 80 ms to get there, and each has its own delay of 0 to 0.3 beats, `h.y * 0.3`.
3. **You can count along with the sparks.** Every bar a small bundle leaves at the same moment and takes the same way (4.2, 6.6, 8.5 and 10.3 s at the left edge). After three times you know it.
   *Instead:* by chance per bar, between none and five, spread over the whole bar, with speeds that differ by 40 % and a wind that carries them left in one bar and right in the next. Once in eight bars twelve at once.

*Also:* on a pause the gust (line 319) stays parked in the grass as a strip of light. Multiply it by `smoothstep(0.0, 0.2, f.sound.w)`.

## Velvet

*Version of 17:38:41.*

**Must stay:** the sway. It's the softest movement of all: the light side of one fold passes to the next, high and low cloths lag behind each other, and in the calm song it takes twice as long. The star that rises over the shoulder from 6.5 to 7.0 s is perfect too.

1. **The light kicks while the cloth sways.** On every beat all folds get 5 to 8 of 255 brighter within one picture, and 25 at the drop. The body of this world moves like soul, and its light like techno. It's `0.28 * f.sound.x * f.mood.x` and `0.50 * drop * drop` in `l.power`, line 24.
   *Instead:* take the bass out of `power`. Let the light *wander* with the sway: brightest in the folds that lean towards the star just now, `1 + 0.25 * hips(f, lag)` with each cloth's own lag. At the drop the ring (line 25) brings the light, from the star outwards at 0.9 heights a second, and the cloth behind it stays bright. Nothing gets brighter before the ring is there.
2. **It's a pendulum.** `rock()` is a pure cosine, always equally wide. The comment promises that it lingers on the beat, but it doesn't.
   *Instead:* `float a = M_PI_F * (f.beat.y - 0.08) - lag; return cos(a - 0.22 * sin(2 * a));`. It's a little late, rests at the sides and falls through the middle. Every fourth sway 35 % wider, the one after it 25 % smaller, blended over a beat.
3. **The light has one colour and never changes it** (measured: 3 hues of 12, and they don't move). It only gets brighter and darker.
   *Instead:* cream where it comes through, then amber, rose, plum, and blue violet in the depth of the folds. Let that order slide by a tenth of a fold per beat, so a hue wanders through the cloth in two bars. The dust gets the opposite, a little turquoise.

*Also:* the push from a fast hand (line 34 on) appears and disappears within 60 ms. Take the last half second from `f.trail`, so the cloth swells in 100 ms and sinks in 500.

## Stardust

*Version of 17:31:38.*

**Must stay:** the arrival. In the first three seconds we glide towards the galaxy and slow down, that's truly grand. Also the breath, with one small point of light left in the core, and the beat that comes up softly here (150 ms) while others twitch.

1. **After the drop there's a hole of a second.** At 6.0 a pale haze lies over everything for about 100 ms (`flare()`, 13 of 255 in one picture), then nothing happens until the golden wave gets out of the core at about 7.0. The wave even gets faster on its way, because `wave()` in line 56 runs with `k * (0.55 + 0.45 * k)`.
   *Instead:* the other way round, thrown out and slowed down: `0.02 + 2.5 * (1 - pow(1 - k, 2.2))`. Then it leaves the core in the first 100 ms, passes the dancer after about a beat and is at the edge after three. No haze: the flare lights only the core and the stars the wave has just reached. Behind it the hues follow, white gold, rose, violet, turquoise.
2. **The galaxy is a photograph.** Between 5 and 12 s its arms don't move at all, only the brightness does.
   *Instead:* it turns, 4 degrees a bar at the edge and three times that near the core, so the arms wind visibly. On every beat a small swell of light starts in the core and runs out along the *arms*, not in a circle, two beats long. That's how a heavy thing dances.
3. **Every beat is the same beat.** The ring under the feet always comes from the same place, equally wide, equally fast, in the same colour. There are 2 hues of 12, except in the drop, where there are 5.
   *Instead:* the first of a bar goes twice as far and is gold, the others are small and take their hues in turn. Left and right foot alternate. Every eighth bar something rare passes, for example a second small galaxy close by, for three seconds.

*Also:* most songs that nobody knows land here. So it can use one more thing that follows the hands: stars that light up along `way()` and go out over 1.2 s.

## Snow Globe

*Version of 20:10:21.*

**Must stay:** the snow. It hangs in the breath, whirls around the hands, circles in opposite directions behind and in front after the drop, and calms down like real snow. The comet that climbs from 6.5 to 7.4 s and leaves its trail is just right.

1. **The house hops along.** When the dancer jumps or raises their arms (5.8 to 6.4 s in the calm song), house, trees and snow rise by about 3 % of the picture and come down again. From 9 to 12 s the edge of the snow also trembles by a pixel or two. It's `f.veil.w` in lines 25 and 366.
   *Instead:* a fixed height, `-0.27 - MIDDLE.y`. Only shadows and footprints (lines 447 to 461) follow the feet. If the whole globe should follow somebody who walks closer, then through `f.eye`, which is slow already.
2. **Nobody shakes the globe.** At 6.0 the picture gets 26 of 255 brighter in one picture and the northern light turns from green to violet in the same moment. The tilt itself (`swing()`, line 23) starts as softly as a rocking chair, two seconds back and forth, and hardly anybody sees it.
   *Instead:* a jolt. The globe is 5 degrees tilted after 80 ms, then back over the middle and out, 0.9 s for each swing, `sin(8.2 * s) * exp(-1.6 * s) * 0.09` with s in seconds. The snow on the ground follows 100 ms later and *stays behind* at first: it leaves the ground against the tilt. The lights in the tree swing after it, 60 ms later still. The new colour of the sky runs over it from the side the jolt came from, in 1.2 s.
3. **All the light twitches on the beat,** in the calm song too: sky, moon, snow, windows and soap film in one picture (0.80 to 0.91, where 1 means all at once). `0.35 * f.sound.x` in line 375 and its brothers in 380, 431 and 469.
   *Instead:* take the bass out of all of them. The chain of lights already plays the beat (line 31). Let it *run*: each lamp 40 ms after its neighbour, up in 50 ms, out over 400. The window flickers softly on its own, like a fireplace.

## Fireworks (Midnight)

*Version of 20:10:30.*

**Must stay:** how the shells open. They shoot out, the air brakes them, they hang and sink, that's exactly how fireworks move. The willow at the drop goes from gold through rose to violet while it falls. The sparklers in the hands and the light they leave behind are the best answer to a hand anywhere.

1. **On a pause the explosion freezes.** From 6.1 s on (`--song stop` doesn't show it, a real pause does) every spark hangs in the air like a photo, with the lit smoke around it, for as long as the pause lasts. Their age is counted in beats, and the beat stands still.
   *Instead:* let everything burn out when the sound goes: the light of all shells and of the smoke times `smoothstep(0.0, 0.18, f.sound.w)`. That takes about 0.7 s in the app. The cities below and one quiet sparkler stay.
2. **The breath is a lamp that somebody left on.** From 5.2 to 6.0 s an orange ball stands behind the dancer, always the same size and equally bright.
   *Instead:* it's the shell before it bursts. It draws together from 100 to 45 % over the breath and gets lighter in its core, a few sparks fall *into* it. In the first picture of the drop it's a white point of 0.02 heights, and the willow comes out of that. Until 6.1 s there's hardly anything on the beat now, so start its age 40 ms earlier.
3. **After the willow there's a hole.** From about 8.2 to 9.0 s it's nearly black, and then the shells come every two beats as if nothing had happened, in the calm song just as often as in the fast one.
   *Instead:* the tips of the willow crackle, hundreds of tiny white flashes of 60 ms, each at its own time between 7.6 and 9.0 s. Then a bar with three shells quickly after each other, half a beat apart, and only then the old order. In a calm song one shell a bar, 30 % slower and with twice the life.

*Also:* small lights each have their own time here, and there are 5 to 8 hues in the picture. That's just what the owner asked for.

## Deep Blue

*Version of 20:15:43.*

**Must stay:** the whale over the dancer, with its belly full of light, and how the tail follows last and folds, from 7.4 to 9.2 s. That's real weight. Also the red glow from below during the breath: something is coming.

1. **The whale doesn't come, it's there.** Between 6.00 and 6.10 s it appears at full size and in the right place, faded in by `belly = smoothstep(0.0, 0.02, a)` in line 343. At the same time the whole sea gets 26 of 255 brighter in one picture. The best moment of this world, that it comes up *from below*, is missing.
   *Instead:* on the drop its head breaks through the lower edge, right where it glowed red. In the first 700 ms it shoots up over 0.9 heights, `1 - pow(1 - t, 2.5)`, and only then becomes as slow as now. The light of the sea comes with it, from below to above. Bubbles and plankton are pushed aside in front of the head.
2. **There's a cut in the body.** From 6.9 to 8.0 s, at the left edge where the belly becomes the tail, there's a step with a straight edge that travels up with it (7.0 s: x 0.42, y 0.75 of the picture from the top left). It comes from a hard switch between two parts, probably `body ? … : …` in line 293.
   *Instead:* blend both over 0.15 of the length of the body.
3. **The animals are switched off.** In the breath the two whales disappear within 150 ms (`o.hidden`, line 324), and on every beat the whole sea gets brighter at once, `0.10 * f.sound.x` in `day()`, line 180. “Nothing is ever fast” is what it says in your brief.
   *Instead:* in the breath they stop their stroke and glide on as dark silhouettes, 25 % of their light. The beat goes only into the shafts of light, one after the other from left to right, 120 ms apart, up in 250 ms. The jellyfish push already, that's enough.

*Also:* after the drop many of the small lights blink at the same time (0.26, everywhere else it's below 0.1). Outside the drop there are 2 to 3 hues of 12.

## Still Rain

*Version of 20:02:56.*

**Must stay:** nearly everything. The rain has the best idea of movement of all worlds: every beat pushes it down a little, quickly away and softly to a stop, and in between time stands still. At the drop it pours, slows down, turns round in a wide arc and rises for two bars, and the hues run through the reflections (6.5 to 7.5 s) before the rainbow draws itself. Don't change `falling()` any more.

1. **The light doesn't believe in stillness.** While the drops move so finely, the whole reflection twitches in one picture on every beat, also in the calm song (0.80, where 1 means all at once). `0.22 * f.sound.x` in `power()`, line 77.
   *Instead:* no bass in it. The beat shows in the drops: each one that has just been pushed flashes once at its lower edge as it comes to a stop, 180 to 300 ms after the beat, the near ones first. And one ring of light on the water per beat, somewhere else every time.
2. **At 6.0 everything is on at once,** 18 of 255 in one picture, although `wave()` in line 61 already knows how light should run here.
   *Instead:* multiply `0.6 * f.mood.z * f.mood.z` and the magenta in the reflections by that wave. It leaves from the lamp, is at the dancer after 150 ms and at the right edge after 500.
3. **On a pause the rain goes on sliding,** evenly and without an end, because `time.z` goes on. In this world of all worlds everything should stop.
   *Instead:* that's for the Director, see the table at the top. Until then, take `f.time.z` only as far as the last beat, plus what `push` gives.

*Also:* the rainbow stands still like a sign once it's there. Let a brighter place wander along it, one way in two bars.

## Colour Burst

*Version of 20:17:36.*

**Must stay:** how the clouds unfold. They shoot out within 100 ms and then nearly hang, unroll and are never quite still, like slow motion in a good film. The light hardly pumps, new colours seep over the dunes instead of switching (from 10.8 s), and the powder in the way of the hands goes from orange through turquoise to violet. This is one of the three best.

1. **The flower wobbles along with the hips.** From 6.5 to 8.7 s the largest shape in the picture follows every step of the dancer directly, by about 4 % left and right, once a second. That makes it a cardboard flower on a stick. `middle` in line 253 hangs on the dancer.
   *Instead:* on the slow eye: `float2 middle = float2(f.eye.x / 0.35 * 0.6, …)`. It gets there half a second late, and that lag is what makes it look like a cloud. Its petals drift outwards by another 6 % until it dissolves.
2. **The drop comes 130 ms late.** At 6.0 there's only dust, from 6.02 the clouds shoot in, and the light arrives at 6.13 to 6.18. In a clip with sound that's off the beat.
   *Instead:* let the clouds creep in from both sides during the breath, with `f.mood.w`, until they almost touch. On the drop, first picture: a small white gold light where they meet, 60 ms later the flower. So `late = since - 0.03` in place of 0.12.
3. **After the flower it's a routine.** Every two beats a puff of the same size, always at half height at the edge.
   *Instead:* small, small, large, none. Once in eight beats one that starts below behind the dunes and rises for a whole bar. And some of the claps leave two at once, in opposite colours.

## Arcade

*Version of 20:23:04.*

**Must stay:** the clicks. Everything moves in sixteenths, 60 ms quick and soft, then still, that's a character of its own and exactly right here. The waves of hues that run block by block over the planet (3.5 to 5 s, 8.5 to 10.5 s) are the best light that travels anywhere. And the planet that's built again row by row from 6.6 to 7.9.

1. **The explosion stutters.** Blocks that fly freely stop 16 times a bar as well (`since()`, line 35). In the air that doesn't look like a game, it looks like dropped pictures.
   *Instead:* in the first beat after the drop they never stop completely. Between the clicks they keep 35 % of their speed, `mix(click(x, s), x, 0.35)`, and that share falls to 0 by beat two, where the building begins.
2. **At the lens the blocks break open.** Around 6.60 to 6.65 s the nearest ones become hollow shells and loose triangles as they pass through the eye, and then they're gone from one picture to the next.
   *Instead:* let them get out of focus from three block lengths away and fade before they touch the eye. Better still, they fly past at the sides, and none towards the middle.
3. **The calm song has the hardest cuts.** There the hues jump over the planet in steps of whole beats, and the picture gets up to 8.5 of 255 darker or lighter at once, 30 times as much as in between.
   *Instead:* the same wave in eighths, half as wide a step, each block 150 ms from one hue to the next, and neighbours 30 ms apart. It should ripple like a row of lights that somebody walks along.

*Also:* the floor glides up and down with every jump of the dancer (5.8 to 6.3 s), and it's the only thing here that glides. That's `veil.w`, see the table.

## Orrery

*Version of 20:23:11.*

**Must stay:** the breath. All the orbits fold into one single line within 150 ms, that's the most elegant gathering of all worlds, better than any dimming. And `ticks()`: late, a little too far, settled. That's how a clockwork moves. Its light doesn't pump and has 6 to 8 hues.

1. **The clock face jumps with the dancer.** From 5.8 to 6.3 s the heavy golden floor hops up by 6 % of the picture and down again, and otherwise it trembles by a pixel or two all the time, best seen at 3.98 s. A ton of gold can't do that. Lines 368 and 443 hang on `f.veil.w`.
   *Instead:* the kit will calm `veil.w` down (see the table), but don't count on it: put the face at a fixed height and let only shadows and the light of the steps (line 432) follow the feet.
2. **The flower freezes.** It opens beautifully from 6.05 to 6.3, one petal after another, and then nothing at all moves in it from 6.5 to 9.1 s.
   *Instead:* it's alive. All of it turns by 3 degrees a beat with `ticks()`. The petals open another 8 % over the first bar and close one by one in the last two beats, in the order they opened. A light runs from the lamp through one petal per beat to its tip and lets go of a spark there.
3. **At 6.0 the sky lights up everywhere at once** (18 of 255 in one picture), 100 ms before the first petal is there. The ring that carries the light runs behind it, from 6.4 on.
   *Instead:* first picture: only the lamp. The background follows the ring, line 438, which starts at 0 instead of late and is at the edge after 900 ms.

*Also:* on Reduce Motion the orbits still draw themselves for three seconds. That's `time.y`, see the table.

## Eclipse

*Version of 20:09:18.*

**Must stay:** the drop. The ring bulges, a rainbow tears out of it and closes again within 400 ms, a little too far and back. That's `lean()`, and it's the best curve I saw: fast in, soft out, overshoot. The streaks on the floor stream past at different speeds, and the wave at 7.2 to 7.5 s passes under the feet.

1. **The hole snaps after the hands.** When the arms go up, the ring grows a dent within 60 to 80 ms, and it trembles as long as they're up (9.6 to 11.6 s, and the edge has steps there). At 6.0 the dent of the hands and the bulge of the drop collide, and the most beautiful moment gets a crooked frame (line 198).
   *Instead:* the mass of a sun answers late and heavily. Use `lately()` from the top of this file in place of the hand itself, so the bulge comes over about 500 ms and goes over 900. In the first beat after the drop the hands don't count, times `smoothstep(0.8, 2.0, since(f))`.
2. **Everything blinks on the kick,** in the calm song as well: disc, ring, glow and floor get up to 11 of 255 brighter in one picture, 7 times the movement of before (0.90, where 1 means all at once). It's `0.36 * f.sound.x` in `fire()`, line 37, and `pulse(f, 7)` in the size, line 203.
   *Instead:* 0.08 there. You already have the ring that runs out through the disc on the kick, line 123. Make *it* twice as strong, starting at the inner edge, slower at first and faster outside, and let its hue go from white through blue to amber on the way.
3. **From 8 s on nothing new happens** until the hole takes a star, every eight bars.
   *Instead:* something small in bars 3 and 5: a lump of light falls in on a spiral, two turns in one bar, faster and faster, stretched to a thread, and the thin ring lights up for one beat when it's gone.

## Aurora

*Version of 20:31:35.*

**Must stay:** the wave of colour after the drop. From 6.4 to 8.0 s it wanders over the curtain from left to right, through blue into magenta and back through blue into green, in the lake, in the aura and in the light on the water at the same time. That's exactly what the owner means by magical, the best light of all worlds. And the hands: earlier the curtain jumped after them, now it rises softly half a second later, like something huge.

1. **The curtain is torn open.** At 6.0 it starts to turn at full speed from one picture to the next, the slices have a sharp corner there. `opening()`, line 47 on, is `1 - exp(-u * 9)`, which is fastest in its first moment.
   *Instead:* something that hangs in the sky needs a run-up: times `smoothstep(0.0, 0.05, u)`, that's 200 ms, 3 % too far at 1.2 s, and back by 2 s. The light at the lower edge may flash at once.
2. **Every second beat it gets brighter at once,** by 4 to 5 of 255 in the fast song and after the drop. It's the running light in line 126: `* 1.7 * f.sound.x` lifts the whole trail along with the bass, although it already runs by itself.
   *Instead:* `* 1.0 * f.sound.w` there. Then the light is only at its tip and really runs. Its tip may be 40 % brighter than now.
3. **The wave on the water at the drop looks scribbled.** From 6.12 to 6.35 s a thin jagged line stands in the lake, like a chart, and it's quicker than everything else in this world.
   *Instead:* that's the wall of light in `Ground.metal` (from line 324). For `water` it should be a smooth, low swell without a line on top, which needs 1.5 s to the shore. *(Ground)*

## Midnight Ring

*Version of 20:33:38.*

**Must stay:** the ring that rocks once in two beats, always a little late, like somebody leaning back in a chair. The glint at the drop that runs along it from 7.0 to 7.4 s and turns it pink. And the smoke on the body, which goes on curling when the body has already stopped.

1. **Everything swings late here, only the light is punctual like a metronome.** On every beat the whole ring and its glow below get 4 to 8 of 255 brighter in one picture, in the calm song too. It's `s.breath`, line 27, which is the bare `f.sound.x`.
   *Instead:* it swings along: `(tap(fract(f.beat.y - 0.16)) + tap(fract(f.beat.y - 0.16) + 1)) * f.sound.w`, as you already do for the body (line 436). It comes 80 ms after the beat, softly. And half as much of it on one and three.
2. **The lamp at the back goes on and off.** On two and four a turquoise light stands at the top (`cool_lamp`, line 340), and at 4.6 s a red one at the right edge. They come within 60 ms and don't move. It looks like a sign outside a bar.
   *Instead:* they wander. The turquoise one goes along the edge of the planet from left to right in two beats, brightest in the middle, up over 250 ms, down over 700.
3. **6.0 switches on, 7.0 is the drop.** At the drop the picture gets 16 of 255 brighter at once, and then the most beautiful thing, the glint, comes a whole bar later when nobody expects it any more.
   *Instead:* the sun comes over the edge at 6.0 as *one* point, the light runs along the edge of the planet both ways within 400 ms, and right after that the glint goes over the ring, from 6.4 to 7.2. The smoke parts in front of it, not before it.

## Pulsar

*Version of 20:36:15.*

**Must stay:** the field that steps outwards on the beat, with a soft start (83 ms) and rest in between. That's exact without twitching, and other worlds can learn from it. The beam that draws the same curve every bar. And white gold that cools down to blue and violet after the drop, from 6.4 to 7.5 s.

1. **The wings vanish in one picture.** At 6.317 s, when the arms come down, all the lines from the hands are gone at once, and the picture gets 12 to 15 of 255 darker. `hold()`, line 79, only looks at every third place of the trail (`k += 3`), so a short raise of the arms falls through the gaps.
   *Instead:* all 16 places, and no weight right at the start:
   `for (int k = 0; k < 16; k++) { float w = was[k].z < 0 ? 0.0 : exp(-was[k].z * 2.5) * smoothstep(1.6, 1.1, was[k].z) * smoothstep(0.0, 0.12, was[k].z), …`
   Tried in a private copy: they now fade over about 200 ms. For 600 ms, take `-1.5` in place of `-2.5`. `hold()` runs per pixel, so check what it costs. *(If you use `was` elsewhere with steps, the same goes there.)*
2. **6.0 is a white flash.** 50 of 255 in one picture, the largest step of all worlds, everywhere at once.
   *Instead:* the star first, up in 50 ms. Then the light runs along the field lines outwards, 0.35 s to the edge of the picture. The beam snaps upright after 100 ms, as now, and swings 4 degrees too far and back within 300 ms.
3. **On a pause the field stands still like barbed wire.** From 6.5 s on all lines are frozen at full light while the sky goes on breathing.
   *Instead:* let the light on the lines go out from the outside to the inside within a second, with `f.sound.w`, until only the innermost shell and the star are left. The beam becomes a hairline.

*Also:* before the drop there are only 3 hues of 12. The five during the drop are what makes it magical, keep two of them afterwards.

## Vinyl Belt

*Version of 20:36:47.*

**Must stay:** all of the nodding. This is the best grooving world: nothing jumps on the beat, the record dips softly and arrives after 120 to 200 ms, the light answers a little later still, and it has 6 hues that wander over the grooves. `thrown()` for the drop is perfect too: from rest, fast, a little too far, still. If anybody asks what the rules at the top look like, this is it.

1. **Too much happens within two seconds.** 6.1 the record lands, 6.4 the needle comes down, 7.1 it lifts again, 7.4 to 7.9 the record flips over. The needle has hardly touched the groove and the best picture is over. The flip in `turning()`, line 60, falls into the second bar of the drop.
   *Instead:* no flip while `f.mood.z > 0`, so the needle plays the two bars to the end. The flip then comes as an event of its own, a whole phrase later. (Make sure that it doesn't switch on halfway: decide it once per 16 beats, by whether the drop was at the beginning of these 16.)
2. **The scratch is always the same scratch.** Every second beat, twice back, equally far, best seen in the fast song at 1.0, 1.9, 2.8 s. After four times it's a fault in the record.
   *Instead:* like a DJ: bars one to three one short pull each, 25 degrees, on the “and” of two. In the fourth bar a real fill, three pulls that get shorter, 40, 25, 12 degrees, and on the first beat of the next bar it's let go. For each pull: back in 70 ms, forwards in 130, and a colour stays behind in the groove for a beat.
3. **In the breath it's dark and small, but nobody waits.** From 5.2 to 6.0 the record hangs at the top like a picture on a wall.
   *Instead:* the hand holds it, and it trembles: 1.5 degrees back, slower and slower, as if it wanted to go. In the last 250 ms it pulls back 6 degrees further. Then the drop throws it.

*Also:* in the calm song the flip (7.4 to 8.0) is as fast as in the loud one. Take twice as long there. The pause is beautiful, the record glides away and gets smaller.
