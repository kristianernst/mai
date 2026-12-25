# The dancer, cut out

What the engine, the clip and the ground can rely on.

**Since 23 December, 20:05 it's in the project**: `Mai/Services/Motion/{SpaceFeed, Cutter, PersonMask, HandWay}.swift`, `Cutout.metal`, `Mai/UI/Space/SpaceDancer.swift` and 24 tests. Throw your stand-ins away. New files need an XcodeGen run. While `source.space` is nil, no line of it runs and 0.9.0 is as it was.

## What you get

```swift
/// One camera picture with the outline of the people in it and where the dancer is. All three are from the same moment.
struct SpaceDancer: @unchecked Sendable {
    var picture: CVPixelBuffer     // the camera's own buffer, never copied
    var matte: CVPixelBuffer?      // everybody in it, 0 room … 1 person. Nil: no cut-out here, show the room as it is
    var bodies: [BodyPose]         // everybody's joints in this very picture, mirrored, in heights of the picture
    var time: Double               // when the light reached the camera, on the clock of CACurrentMediaTime
    var aspect: Float              // width over height of the picture
    var presence: Float            // 0 nobody … 1 somebody, rises and falls softly. Same as frame.dancer.w
    func fill(_ frame: inout SpaceFrame)   // dancer, head, hands, feet, trail, veil.w. Needs frame.view.x to be set first
}

/// The newest cut-out, on time. Made once, given to the source, asked in every frame. Any thread.
final class SpaceFeed: Sendable {
    func dancer(at time: Double) -> SpaceDancer?   // what belongs on the screen now. The same one until the next is due, nil once nobody holds its picture any more
    func isSilent(at time: Double) -> Bool         // no pictures for half a second, because the camera is gone. Ask after dancer(at:)
    var star: Int?                                 // DanceFloor.star, set by DanceSession once a frame
    var delay: Double { get }                      // seconds from the light on the camera to the stage, right now
}

/// The parallax. Lives with the stage, because it moves in every frame and not only with every picture.
struct SpaceEye: Sendable {
    mutating func look(at dancer: SpaceDancer?, view: Float, time: Double) -> SIMD4<Float>   // goes into frame.eye as it is
}

protocol MotionSource { …; var space: SpaceFeed? { get set } }   // nil, the default, costs nothing and changes nothing
```

In the stage:

```swift
let feed = SpaceFeed(); session.source.space = feed      // when space opens. Set it to nil when it's off
// every frame
guard let dancer = feed.dancer(at: now) else { … the preview layer, as today … }
frame.view.x = view
dancer.fill(&frame)
frame.eye = eye.look(at: dancer, view: view, time: now)
```

## The rules

- **Always one moment.** Draw `picture`, `matte` and the numbers of the *same* `SpaceDancer`. Don't put `AVCaptureVideoPreviewLayer` under it, that one is two pictures ahead.
- **Not mirrored.** `picture` and `matte` are upright and the way the camera sees it. Sample both with `1 - u`. All numbers in `fill` are mirrored already, in heights of the view, (0, 0) in the middle, y up.
- **Colour.** On a phone the picture is `420v`: two planes, `r8Unorm` and `rg8Unorm`, BT.709 in video range. In the simulator it's `32BGRA`. Ask `CVPixelBufferGetPixelFormatType`.
- **The matte** is `OneComponent8` (`r8Unorm`), smaller than the picture, with the same corners, so the same `uv` fits. The outline is at 0.5 and soft over about two of its pixels. `smoothstep(0.30, 0.78, …)` of `Stage.metal` fits it. Sample it linearly.
- Both have an IOSurface and work with `CVMetalTextureCache`. Keep a reference for as long as the GPU reads them and then let go, or the camera runs out of buffers. Keep `time`, `bodies` and the numbers if you need them longer.
- **Everybody in the picture is in the matte.** The numbers belong to one dancer, the same one Juju dances with.
- **When somebody leaves**, `presence` falls to 0 within 0.4 s and the matte lets go with it. After that, dancers keep coming with an empty matte, so the room or the world stays alive.
- **`trail`** is the way of the fingers, `hands` are the wrists. Place 0 is now, 1 to 15 lie on full tenths of a second and don't move any more once they're 0.2 s old. A trail ends when a hand is lost for more than 0.2 s or jumps, and the next one starts behind a place with `z < 0`. **For Light and kit:** `way()` stops at that place, so the old trail disappears at once instead of fading. `if (a.z < 0 || b.z < 0) continue;` in the first loop, and `i > 0 && at[i - 1].z >= 0` for the neighbour before, would let it fade.
- **In the simulator** the pictures come from `MAI_DANCE_FOOTAGE`, and the mask from a film next to it that's called the same with `-matte` before `.mp4`. Without footage it's a drawn dancer with a drawn mask. Everything after the mask is the real thing.
- Nothing is stored or sent. When `space` is nil or the source stops, every buffer is let go.

## Which cut-out, and why

Measured on this Mac (M2 Ultra) with the rendered dancer, 1080x1440. "Off" is how far the edge is from the exact outline that Blender gives, in pixels of a picture 720 high.

| Vision offers | Time | Off | |
| --- | --- | --- | --- |
| Person segmentation, `fast` | 4.6 ms | 2.11 | too coarse for hands |
| **`balanced`, older interface** | **14.5 ms** | **0.51** | what we use |
| `balanced`, newer interface | 42 ms | 0.51 | the same mask, three times the time |
| `accurate` | 84 ms | 0.54 | no better on somebody who dances |
| Person instances | 155 ms | – | one mask for each person, far too slow |
| Foreground objects | 18 ms | 0.72 | takes furniture along |
| Iterative segmentation (iOS 27) | – | – | needs a download and a tap, made for photos |

- **Two masks at the same moment crash inside of Vision.** `PersonMask.queue` is the only place in the app where one may be made.
- The joints keep the newer interface. The older one is 5 ms faster there but twice as far off at the wrists, and claps came up to 67 ms later.
- The mask starts 3 ms after the joints. Then the joints take as long as they do alone (14.3 against 14.0 ms, taking turns on a busy Mac). Started together they lose 1.4 ms.

## What we make of it

`Cutout.metal`, 0.33 ms on the graphics chip: the rough mask is asked only where the picture has the same colour, so it ends at the real edge. Small trembling is averaged with the last outline, moved along by the joints. An arm or a leg that Vision loses stays for up to eight pictures while the joints still see it. Whatever hangs on a hand and looks exactly like the empty room did before (a lamp, a door) is left out, and a thing they hold is kept, because it doesn't look like the room.

| | Vision alone | Ours |
| --- | --- | --- |
| Going all out | 0.51 | 0.45 |
| Standing still | 0.38 | 0.38 |
| Dark room with grain, going all out | 2.13, 738 px of holes | 1.09, 66 px |
| Dark room, standing | 1.80, 247 px of holes | 1.29, 2 px |
| Hand in front of the lamp | 1,179 px of lamp | 0 once the room is known, 383 px before |
| Two people, one walks out | – | 0.62 |
| Vision only at every 2nd picture | 2.14 | 0.75 |
| … every 3rd | – | 0.99 |

**When the phone gets warm** Vision looks at every second picture (every third when it's hot, in Low Power Mode every second), and the joints carry the outline in between. The camera's pictures stay at 30 a second.

**Memory.** Besides the pictures on their way there's one outline, the joints of two pictures, and the empty room at 270 by 360 pixels, blurred, only on the graphics chip. All of it is gone when `space` is nil.

## Only a phone can tell

1. **The delay.** Camera to app takes about 35 ms, assumed. On this Mac the joints and the mask together take 21 to 25 ms on top. The feed waits for the slowest of twenty, so the stage is about 70 ms behind the light, against about 50 for the preview layer. `SpaceFeed.delay` says what it is.
2. **Real people**: hair, wide clothes, a white shirt in front of a white wall, mirrors, pets.
3. **Heat** over a whole song, next to the worlds.
4. Whether the older interface is as much faster there. It's Apple's code on another chip.
