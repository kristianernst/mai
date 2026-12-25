# Engine

What the app draws, and what others can rely on. Newest state first.

## Worlds that stay, 24 December

Until 0.11.0 the engine gave the room back “for the rest of the dance” after 2.5 seconds of critical heat, or when the least there is still took too long. That's what the user saw at home. Now nothing takes a world away any more.

- **Less heat to begin with.** The whole dance is drawn 60 times a second instead of 120 (`DanceSession.pace`), and 30 on a hot phone. The camera only has 30 pictures a second. The layer for names is only there while there's a name.
- **A ladder that saves something** (`SpaceBudget`). Fewer details and pixels only took 15 to 20 % off a picture. So a warm phone draws 30 pictures instead of 60, a hot one uses a drawing of the world for two pictures and a very hot one for three (`keeps`). The dancer still moves in every picture. What's on its way from one world to the next is drawn every time.
- **Wide screens** get 2.6 million pixels at most, which the closed Duo has anyway. The open one would have had twice as many, for a camera that sees one million.
- **A world that isn't loaded yet** can't be flown into (`SpaceDirector.isReady`), and the last one goes on until it's there. A failed one is tried three times.
- **When the camera stops**, the dancer leaves the picture after a second and the world stays with Juju in it. At critical pressure the camera takes 20 pictures a second, so the system has no reason to switch it off.
- One line in the log for every change, in release builds too: `log show --predicate 'category == "Space"'`.

| Measured on this Mac, batches of 24 | 883 x 1920 | 2620 x 1920 |
| --- | --- | --- |
| The dancer: camera, cut-out, outline | 0.12 ms | 0.14 ms |
| The world: layers, ground, light | 0.40 to 0.57 ms | 0.60 to 0.86 ms |
| The last step onto the page | 0.15 ms | 0.37 ms |

On the simulator, `MAI_HEAT` 1 to 3 plays a warm phone, `MAI_SLOW 60` one that can't keep up, and `MAI_DANCE party` dances for an hour. **Real heat on a real Duo is still unmeasured.**

## Review fixes, 23 December

The app now passes the director into the dance. The 20:10 notes below describe the earlier build.

**Verification at 21:08.** All 169 selected tests passed with zero skips on the Space Engine simulator, including the 30/60/120 Hz budget checks, held hands at five seconds, the lamp readback, lazy Juju pipelines and camera interruption in a window. The kit and 20 worlds compiled and linked for iPhone through `ship.sh`. Physical Duo heat, frame pacing and camera behaviour remain unmeasured.

**Project membership is pending.** The current Xcode project missed `Mai/UI/Dance/Clip/FilmLimit.swift` and the new `Mai/UI/Space/Shaders/Touch.metal`. The test build used a Swift compiler overlay combining the unchanged ClipStudio and FilmLimit sources, and linked Touch into the simulator library in DerivedData. The lead needs to regenerate the project and run without those build inputs. Result bundle in `/tmp/space-engine/ReviewDerivedData/Logs/Test/Test-Mai-2026.12.23_21-07-29-+0100.xcresult`.

- **Worlds and filming (A1–A3, C3).** One queue compiles worlds serially, with the current and upcoming ones first. A missing current world keeps the room visible. Closing the stage cancels the queue of requests after the current compile. A film starts on Space only after the stage submits a picture. Otherwise it keeps the camera tap for the entire take. Cover colours arriving while the room fully hides the world are ready at lift-off. Visible worlds still fade to their new colours.
- **Frame rate (A5).** The budget follows elapsed time. Sustained overload at minimum detail or critical heat ends Space after 2.5 seconds. Draws wait at least 1/61 second, or 1/31 under pressure, unless the camera has a new picture.
- **Camera (B2, B4, B5, B7, C1).** After two seconds of dancing, My room returns to the preview once the veil reaches zero, unless filming. Swiping out wakes it. Camera silence rests the stage with the feed attached. Both paths release the boards and texture cache and start one fade. Only the pose survives a camera copy. Keep the four fields of `SpaceDancer.Pose` and its `fill` and `SpaceEye` paths when merging group tracking.
- **Lighting (B3, C2).** The stage mends the matte, includes front in bloom and alternates two shared 8 × 1 lamps. The compute pipeline requests and verifies a 512-thread group. The last completed lamp lights both Juju rigs. The film gets the wider square at the same foot position through its shot. If the film renderer later applies the margin itself, remove the size multiplier from DanceStage.
- **Juju (B8).** The first reveal requests the optional pipelines in the background. Failure keeps the room renderer available. The stage also passes the company, colours, helmet and ground shadow.
- **Touch.** The app shader copy is new. The pass runs in front before bloom whenever `touch.z >= 0`, including held hands. Reduce Motion keeps the current hand positions and skips the burst. The current tracker still supplies one person's joints. Real high fives need Cut-out's group fields. If the kit adds `reach[8]`, mirror it in SpaceFrame and the layout test before shipping that header.

## READY-1, 23 December, 20:10: it's in the project

**Space runs in the app, on the simulator, with the real cut-out, the real director and the rendered dancer, at 60 pictures a second.** Everything is in: room, cut-out, back, ground with real steps, echoes, aura, bloom, light on the dancer, Juju with all effects, the front above, passages, and the clip with the very same picture in 1080 wide.

- **Off until somebody turns it on.** `DanceView` in the project doesn't pass a director yet, so today the dance is that of 0.9.0. One line changes that (Choosing): `DanceStage(…, space: director)`.
- 136 tests of the dance, space and the effects pass in the simulator. The project as of 20:07 typechecks as a whole.
- Seen live: Supernova, Pulsar, Mirrorball, Midnight Ring, Orrery, Aurora, Velvet, Eclipse, Vinyl Belt, Campfire Sky. All 20 worlds are drawn and tested with the same renderer.
- **Not checked yet:** lift-off and landing in the app, a hot phone, Reduce Motion, a phone at all. Costs are only measured on this Mac: 0.65 to 1.7 ms a picture at 883 x 1920, everything together, so about 7 to 17 on a phone. That's too much for the dearest ones at 60, and the engine will then draw them with fewer pixels.
- **Still to come from me:** Juju's helmet and light (`JUJU.md`), `DanceTake` for Clip, the floor below the fold, lights brighter than white.

To see it: `defaults write com.mai.agent MAI_DANCE_FOOTAGE …/show.mp4` in your simulator, with `show-matte.mp4` next to it (`/tmp/space-engine/lab/footage/` has both). `MAI_HEAT` 1, 2 or 3 plays a warm, hot or very hot phone.

Without the app: `research/space/bench/stage.sh` builds the app's renderer for the Mac, `stage … still` draws with it, `stage … cost` measures, `test.sh` runs my tests.

## Getting shaders into the app

They live there: `Mai/UI/Space/Shaders` is the only copy, and the bench and the checks read it too. After a change to the first lines of a world, `research/space/bench/ship.sh` writes `SpaceWorlds.swift`. It takes three seconds and compiles everything for the iPhone first. If a file doesn't compile, it says why and writes nothing.

## Who fills what in a SpaceFrame

| Field | By |
| --- | --- |
| `view`, `veil.y`, `veil.z`, `eye.w`, `juju` | Engine |
| `time`, `beat`, `sound`, `mood`, `colours`, `veil.x` as it should be | Director |
| `dancer`, `head`, `hands`, `feet`, `trail`, `veil.w`, `eye.xyz` | Cut-out |

`veil.x` is a wish. The engine holds it back while there's no cut-out and on a phone that's too hot. At exactly 0 everything is the plain camera picture, to the pixel, and nothing of a world is drawn. So `isHome` needs nothing else from me.

**Without a cut-out**, when only joints are known, the room stays around everybody like a pool of light, and the world opens above and beside them. Without joints it stays the room.

## What I count on

- **Choosing**: `DanceStage(session:orchestrator:safe:fold:space:)`. `space` is the `SpaceDirector`, `nil` is the dance of 0.9.0.
- **Director**: the stage calls `hear` once a frame, then reads `world`, `next` and `fill`.
- **Cut-out**: `CUTOUT.md` as it is, plus `bodies` in `SpaceDancer`.
- **Worlds**: `// echoes: 0.4` at the top goes into `SpaceWorld.echoes`.
- **Juju**: `inSpace(_:)` and `rig.step(_:look:in:)` as in `JUJU.md`. Both connected in the review pass.
- **Clip**: `DanceTake` as in `APP.md`. Not connected yet.
