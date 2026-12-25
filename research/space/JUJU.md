# Juju in space

**State on 23 December, 20:20: done and in the project.** Everything below works as soon as the engine passes in one value. Until then nothing changes: outside space every number and every pixel is what it was in 0.9.0.

What there is: a glass helmet that grows out of a coloured collar like a bubble and bursts like one at the landing, light in the hues of the world from two sides, higher jumps with soft landings, a coat that drifts, headphones that glow on the beat, tiny lights that settle in the fur, fog when they go all out, and dust where Juju pushes off.

## What the engine passes in

`CompanionSpace` in `CompanionLook.swift`, once a frame. Its default is a room.

| Field | From |
| --- | --- |
| `amount`, `hasHelmet` | `fly(veil.x)` sets both. The helmet goes on while the world closes in and comes off as soon as it lets go |
| `deep`, `body`, `accent`, `glow`, `spark` | the five colours of the picture |
| `lamp` | the pixels of the kit's `lamp`, read one picture later. Optional, but this is what makes Juju stand in the same light as the dancer. Juju follows it slowly, so it may flicker |
| `light` | only counts without a `lamp`, or where the lamp isn't sure |
| `shadow` | Juju's own shadow on the floor, 1 as today, 0 where the ground draws one |
| `margin` | `CompanionSpace.wide` for the whole dance if there's a space, 1 without. Jumps need the room. Juju stays as large as it was, the picture grows around its feet |

### For the engine, line by line

`SpaceView.swift`, in `SpaceStage`:

```swift
/// What this picture does to Juju.
private(set) var around = CompanionSpace.room
private let measured = Mutex<[SIMD4<Float>]>([])

// in shot(…), before `return shot`
let seen = shot.frame
func rgb(_ i: Int) -> SIMD3<Float> { SIMD3(seen.colours[i].x, seen.colours[i].y, seen.colours[i].z) }
around.fly(seen.veil.x)
(around.deep, around.body, around.accent, around.glow, around.spark) = (rgb(0), rgb(1), rgb(2), rgb(3), rgb(4))
(around.margin, around.shadow) = (CompanionSpace.wide, 0.5)
around.lamp = CompanionSpace.Lamp(pixels: measured.withLock { $0 })

// in rest(): the helmet comes off as well
around.fly(0)

// once the picture is through the GPU, with `lamp` as a shared 8 x 1 texture
let row = lamp.width; var raw = [Float16](repeating: 0, count: 4 * row)
lamp.getBytes(&raw, bytesPerRow: 8 * row, from: MTLRegionMake2D(0, 0, row, 1), mipmapLevel: 0)
let pixels = (0..<row).map { i in SIMD4(Float(raw[4 * i]), Float(raw[4 * i + 1]), Float(raw[4 * i + 2]), Float(raw[4 * i + 3])) }
measured.withLock { $0 = pixels }
```

`DanceStage.swift`. Both rigs need it, the one for the light and the one on screen:

```swift
let scene = rig.step(frame, look: look, in: around)              // in Studio.light, around = studio.space.around
CompanionBody(…).dancing(with: partner, glow: light.glow).inSpace(studio.space.around)
```

`DanceFilm.swift`. Light and helmet travel in `scene.space`, only the size has to grow, in both `draw` functions:

```swift
let edge = … shot.spot.size / DanceSpot.share * max(1, shot.scene.space.margin)
private static let side = 960    // 640 was for the old size of the clip. In 1080 wide Juju is about 900 pixels
```

### For Light and kit

Juju's picture is premultiplied in display space, as the screen wants it. If `finish` takes it as `_srgb`, thin glass turns dark. Take the plain texture and unpack it first:

```metal
float4 j = juju.sample(edge, uv); j.rgb = to_linear(j.rgb / max(j.a, 1e-3)) * j.a;
```

The recorded Juju in `/tmp/juju-space-bench/*/juju` is the old one, 384 pixels small. That's where the steps in the fur and the cream in every world came from. `/tmp/space-juju/lab/live` is your bench of today with the real one in it, same options, `CAST=c` for Chirp. `/tmp/space-juju/lab/live.sh` builds it again.

## Several people

With more than one person Juju is a good host:

- It dances with whoever comes first in `heads`, and one beat in eight belongs to each of the others, so nobody feels left out.
- Somebody else's turn: Juju waits for the next beat, turns, ducks a little and beams at them.
- **Two do the same move at once**: down, a high jump with both arms up, landing on the second beat, one more hop. Stereo grows two short arms of fur for it, Chirp throws up its wings, confetti flies.
- **Their hands touch**: the same with two turns in the air between them.
- Never in the middle of a somersault, never more often than every twelve beats, and not on Reduce Motion, where it only looks from one to the other.

With one person every number is the same as before.

**For Cut-out, the exact line.** I take everything from the `Frame` as it's planned in `APP.md`, and need one number more, in the place that's still free:

```metal
float4 people;   // x how many   y hands up   z how much they move together   w seconds since two of them last did the same clear move within half a second of each other, 0 or less for never
```

- `heads[0]` is whoever Juju dances with now. **Changing the turn is only that: another head comes first.** Juju waits for the next beat before it turns, so change whenever you like, but not more often than every four beats. The others keep their order.
- `people.w` and `touch.z` count up from 0 like a clock. When one of them starts again from 0, that's something new to celebrate. A clear move is what `DanceCue` calls one: a jump, a spin, a clap, both arms up, a squat, a wave.
- Juju holds back by itself, at most one celebration in twelve beats. Just tell it everything.

**For the engine**, one more line next to `around.lamp`:

```swift
around.company = CompanionSpace.Company(heads: [seen.heads[0], seen.heads[1], seen.heads[2], seen.heads[3]], people: seen.people, touch: seen.touch, juju: seen.juju)
```

Its big moment is a `.cheer` with full strength, so confetti flies by itself. If it should rain over the whole picture, as it does when one person and Juju cheer together, that's yours in `DanceEffects`.

## How it works

- **`Space/Starlight.h`**: the light. `CompanionRig` mixes room and world once a frame into `SpaceLight`, so no shader knows how far the flight has come. The first light of the lamp grazes the coat on its side, the second makes the rim on the other, the floor's shines up. Every hue gets the brightness it needs, in dark worlds Juju is up to a third darker.
- **`Space/Helmet.h`**: glass, collar, lights in the fur, drops and dust. One draw each, nothing is kept between frames.
- **Room and space are compiled apart.** Every shader of the coat is a template with one entry for each, so the room's code is untouched to the last bit.
- **`Weightless` in `CompanionRig.swift`**: jumps gain height the higher they go and lose speed on the last bit, at the same moments as before. Feet are never moved sideways. Upside down Juju stands on the glass. The collar gives way to a wide step.
- **Reduce Motion**: the helmet fades in without a bounce, gravity stays, no drifting lights.

## Numbers

Everything here is from the Mac. A phone hasn't seen it.

| | |
| --- | --- |
| Outside space, against the sources of 0.9.0 | every move of both, and 24 runs of the main stage with every style, heart, thought, voice and trick: the same numbers, the same pixels. Only the smoke of jazz differs, and it differs between two runs of the old version too |
| A frame, twelve moments in each of eight moves, 1236 pixels | see `build/verify-artifacts/space/juju/cost.txt` |
| Height of a jump | 0.29 instead of 0.17 for the frog's last leap. Landing at the same moment |
| Room needed | 1.28 times today's square, 1.30 is there |
| Tests | `MaiTests/JujuInSpaceTests.swift`, 10 |

## Open

1. **Faces.** Juju jumps up to 0.17 units higher, about a sixth of its own size. `DanceSpot` doesn't know that yet.
2. **Heat and frame rate** on a phone.
3. **Width.** With helmet and headphones Juju is 1.55 of its height wide instead of 1.4 (`DanceSpot.breadth`). At the edge of the picture an earpiece gets cut off now and then. For the lead: `breadth` 1.55 while there's a space.
4. `share` in the clip is 0.5, half of the coat. With the light through its tips more hairs would show.
