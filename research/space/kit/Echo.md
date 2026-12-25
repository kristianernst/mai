# Echo: copies of the dancer, made of light

Light that has gone through a prism. The youngest copy is almost white, each older one takes the next hue of the world (`shades` in `Space.h`). There's no line: the light is dense where a copy is heading, thins out through the body and ends in shreds and loose sparks. It only adds light, so it never makes the world darker.

- **Fan.** One copy a beat, left and right in turn, outwards and away. A soft dance leaves one faint copy, all out it's four, plus one that's fading. The fan opens and closes with the bar. In quiet songs the copies glide, in loud ones they click into place.
- **Trail and steps.** Copies from between the beats stay where they were. The faster the move, the longer: about half a second behind an arm, up to five beats after a big move.
- **Drop.** While `mood.z` is above about 0.3 there are at most two copies, close to the body and at a third of the strength, because the world has its finale there. After that the fan opens wider than usual.
- **Held breath** draws them in. **Standing still** leaves practically nothing.
- Nothing is drawn behind the dancer's body, and it's calmer around the face.

## Several people

With `f.people.x` of 2 or more, everybody has their own strip of the picture, up to halfway to the next person. Copies move outwards from the middle of the group and never leave their strip, so nobody's copy lies on anybody else. Whoever stands in the middle has hardly any. Each person has hues of their own, and there are fewer copies each. It needs `f.people.x` and `f.heads`. One person looks as before.

## For worlds

`// echoes: 0.4` at the top of a world turns them down, 0 is none.

## For Light and kit, and Engine

- **`ages[i].z`** is the fastest moment since the last slice. The bench does it already.
- **Slices** are drawn with `echo_cutout` from `Echo.metal`. The plain `cutout` doesn't work any more, its edge is too hard.
- **`f.mood.z`** is expected to fall evenly from 1 to 0 over two bars.
- **Reduce Motion:** send all `ages` with `w = 0`, then nothing is drawn.
- **Quality:** at `f.view.w` of 0.7 or less there's one copy fewer and no trail.
- **Cut-out:** if an arm is missing in one picture and a slice is taken right then, the stump stays visible for a few beats. If the cut-out suddenly gets much smaller, take the next picture instead.

## Cost

`echo` alone, `--cost --size 1398x2034` on this Mac, which was busy with other work:

| Song | ms |
| --- | --- |
| fast, every copy visible | 0.14 to 0.15, single runs up to 0.19 |
| calm | 0.11 |
| drop | 0.09 |
| fast at quality 0.4 | 0.11 |
| fast, two people | 0.16, when one person took 0.16 too |
| fast, four people | 0.20, a single run on a very busy Mac |

`echo_cutout` runs once every half beat on a third of the size, with 73 looks at the cut-out for each pixel. Its time isn't measured, and neither is anything on a phone.
