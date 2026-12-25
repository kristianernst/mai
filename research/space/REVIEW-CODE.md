# Review of the code

By somebody who didn't write it. State of the project on 23 December, 20:16, plus what came in since. Line numbers are from then.
**Tested:** the state of 20:16 passes all 87 tests of space and the dance in the simulator. The proofs below ran against the app's own files in a lab.
Weights: **A** fix before it's on a phone, **B** fix before anybody else gets it, **C** when there's time.

*Certain* means proven by a test, a measurement or a path without an "if". *Likely* means the path is there, but only a phone shows how bad it is.

## Engine

### A1. A change of worlds starts a new compile in every frame until the world is there
`Mai/UI/Space/SpaceView.swift:126-129`, `SpaceRenderer.swift:115`. `prepare` runs once per frame and starts a `Task` as long as `has(next)` is false. `load` only checks `has` at its start, so none of them knows of the others. At 60 or 120 frames a second and a few hundred milliseconds for three pipelines, dozens of tasks compile the same world. Each of them blocks a thread of Swift's pool, which has one per core, and the joints (`PoseEstimator`) wait in the same pool. A world that never compiles does this for as long as it's `next`.
*Certain:* 12 tasks that ask for the same world compile it 12 times.
*When:* a song changes, or somebody swipes, before the list in `load(_:)` has got there. That's the first seconds of every first dance.
*Fix:* remember what's being loaded (`private var asked = Set<String>()`, `guard asked.insert(next.id).inserted`), and load one after the other.
- [x] A1 fixed on 23 December. SpaceLine prioritises by ID and asks once. A serial queue compiles one world at a time.

### A2. A world that isn't loaded yet shows whatever is in memory
`SpaceRenderer.swift:196-197`, `SpaceView.swift:110-129`. `draw` returns early when a world has no pipelines, but `finish` still runs with `boards.layers`, which are textures nobody has painted yet, or the picture of the last world. Only `director.next` is loaded early. `director.world` isn't, and that changes at once while nobody has lifted off (`SpaceDirector.turn`, `lift <= 0`).
*When:* a song changes during the countdown and its world comes late in the list. At zero the room falls away and there's nothing behind it.
*Certain:* with `veil.x` 1 and a world that isn't loaded, the picture is black (average 1 of 255, with the world 53, 15, 22).
*Fix:* `prepare` also for `director.world`, and `given` stays 0 in `shot(…)` until `renderer.has(director.world)`.
- [x] A2 fixed on 23 December. The current world goes first. SpaceTrust keeps the veil shut until it loads, and finish and lens ignore unpainted layers.

### A3. In space there's no clip at all if space doesn't come up
`DanceFilm.swift:99`, `DanceStage.swift:86`. A film made with `isInSpace: true` ignores the camera's pictures and waits for the stage. If the stage never draws (`SpaceStore` gives nil because one pipeline fails, `CutLine()` gives nil, or no picture gets through), the film stays empty and `finish` throws it away. They asked for a clip, danced, and get nothing, without a word. In 0.9.0 they'd have one.
*Fix:* `isInSpace: space != nil && studio.space.time != nil`, because `time` is only set once a picture has been on the stage.
*Certain:* the same three seconds of pictures give a clip in the room and nothing with `isInSpace: true` and no stage. How often a stage fails to come up on a phone is open.
- [x] A3 fixed on 23 December. A film uses Space only after a drawable has been submitted. A camera film stays on the camera tap if Space comes up later.

### A5. At 120 frames a second space costs twice as much, and ends for good at the first change of songs
`SpaceView.swift:42-57`, `SpaceBudget.swift:28-36`, `Info.plist` (`CADisableMinimumFrameDurationOnPhone`). Two things meet:
- Every frame of the timeline draws the whole world, so a phone with a 120 Hz screen draws 120. The camera only has 30 new pictures. The 8 ms a picture may take leave room for Juju at 60 and nothing at all at 120, and the costs in `ENGINE.md` are for 60.
- The budget counts frames and not seconds. `level` falls and `pressed` rises twice as fast at 120, and `isOver` never goes back.

*Certain* for the path. Played through with the app's `SpaceBudget`, a world of 17 ms (the upper end in `ENGINE.md`, 55 % of that at the lowest level) and a normal flight of 2.6 s: at 60 it goes on with half the pictures, at 120 space ends for the rest of the dance 1.5 s into the first flight. Up to 13 ms both survive. What a phone really needs is still open.
*Fix:* `adjust(…, dt:)` with rates a second, `isOver` after 2.5 s, and in `show` no picture less than 1/61 s after the last one unless `new` isn't nil.
- [x] A5 fixed on 23 December. The budget uses elapsed seconds and a 2.5 s cutoff. Stage draws at most every 1/61 s (1/31 s under pressure) unless a camera picture is new.

### B2. “My room” costs as much as space, minus the world
`DanceStage.swift:136`. `cue.isOn` only looks at the step. With `isHome` the mask, the cut-out, the outline and a full picture still run for the whole dance, and what people see is about 20 ms older than the camera's preview they'd have without it. My room is remembered, so that's every dance of somebody who doesn't want space.
With Choosing's `DanceView`, `space` is never nil any more, so this is the only “space off” there is, and 0.9.0 isn't what they get. A3 then counts for them too.
*Certain.*
*Fix:* `rest()` when `director.isHome`, `director.veil == 0`, nobody films and the dance has been on for two seconds. The feed starts again with the first swipe.
- [x] B2 fixed on 23 December. After two seconds of dancing, a fully uncovered room uses the preview unless filming. The first swipe starts the feed again.

### B3. The shaders of the stage are newer than what the app gives them
`Shaders/Stage.metal` (`light_lamp`), `SpaceRenderer.swift:171-174` and `:352`. The kernel writes 8 pixels, the app's `lamp` has 4. It wants `own` and `relief` at 3 and 4, the app gives it neither (at 3 is still what `bloom_first` left there). So `finish` finds no second lamp, no light from the floor, and leaves the old room's lamp on the body. It doesn't crash, but it isn't the picture the bench shows, and nobody gets an error.
*Certain.* Maybe on its way already.
*Fix:* `lamp` 8 x 1, bind `[wide, room, lamp, edges[1], ups[0]]`, as `space.swift:470` does. A test that compares the size of `lamp` with what `finish` asks for keeps the two together.
- [x] B3 fixed on 23 December. Two 8 × 1 lamps alternate. The kernel gets own, bloom, the previous lamp, elapsed seconds and 5 KiB of scratch memory. Front feeds bloom. The GPU test checks both textures and the last pixel written by Stage.

### B4. After space, its textures stay
`SpaceView.swift:138-144`. `rest()` lets go of the dancer, but not of `boards` and `cache`. They hold the last picture of the room and twelve cut-outs of the dancer, 61 MB on a phone and 133 MB on an open Duo, until the dance closes. When a hot phone ends space, that's the moment it needs the memory.
*Certain,* measured with `currentAllocatedSize`.
*Fix:* `(boards, cache) = (nil, nil)` in `rest()`.
- [x] B4 fixed on 23 December. Rest releases the boards and texture cache and clears the pose, echoes and last lamp.

### B5. With the camera taken away, a frozen person dances on in a living world
`SpaceView.swift:56-60`. When another app takes the camera or a very hot phone switches it off, no pictures come, but `now` stays and the world goes on around it, for up to 40 s (`DanceSession.patience`). The preview of 0.9.0 freezes as well, only as a whole.
*Certain* for the path. *Fix:* without a new picture for half a second, let `trust` go to 0 and rest.
**Fixed on the side of Cut-out** on 23 December: `feed.isSilent(at: clock)`, to be asked after `feed.dancer(at: clock)`, is true half a second after the last picture and false with the next one. After Control Centre it doesn't cry wolf. `testTheFeedSaysWhenTheCameraIsGone`. In `SpaceView.show` it needs `if feed?.isSilent(at: clock) == true { return rest() }` in a form that leaves `source.space` in place, so that the feed can say when the camera is back. That half is Engine's.
- [x] B5 fixed on 23 December. The stage checks silence after asking for a picture. It rests with the feed attached until pictures return.

### C1. The way back into the room isn't a fade
`SpaceView.swift:138-144`. `rest()` runs in every frame until the picture is hidden, and each one starts the animation again. A second animation without any change ends at once, and its completion hides the picture.
*Certain:* in a window the picture is gone after 34 ms instead of 250.
*Fix:* only once, for example with `guard !isResting`.
- [x] C1 fixed on 23 December. Rest starts a single fade. A fresh picture can reverse it before completion.

### C2. One group of 512 threads is close to the limit
`SpaceRenderer.swift:174`. This Mac allows 832 for `light_lamp`. A phone's compiler may give fewer, and then the dispatch isn't allowed. *Likely fine.* *Fix:* `[[max_total_threads_per_threadgroup(512)]]` on the kernel, so it's guaranteed.
- [x] C2 fixed on 23 December. The compute pipeline descriptor requests 512 threads and creation checks the supported group size before any dispatch.

### C3. Nobody stops the loading
`SpaceView.swift:110-119`. `load` asks for `Task.isCancelled`, but nothing ever cancels `loading`. Close the dance after two seconds and up to 60 pipelines still compile. *Fix:* `isolated deinit { loading?.cancel() }`.
- [x] C3 fixed on 23 December. Closing the stage and deinitialisation cancel loading. The loop checks cancellation before compiling the next world.

## Cut-out

### A4. While the app isn't active, every picture of the camera stays in memory
`SpaceFeed.swift:26-37`. `put` appends to `waiting` without a limit. Only `dancer(at:)` takes something out, and that's only asked by the stage, whose timeline is paused unless the scene is active (`DanceStage.swift:64`). The camera goes on in that state.
*When:* Control Centre, a banner for a call, the app switcher, Siri. After a handful of pictures the camera has no buffers left and stops delivering.
*Fix:* a limit in `put` itself: `if s.waiting.count > 3 { s.waiting.removeFirst() }`.
**Fixed** by Cut-out on 23 December: exactly that, with `testTheCameraGetsItsPicturesBackWhileNobodyLooks`. At most three pictures wait, and it goes on with the newest.
*Certain:* 90 of 90 pictures were still there after three seconds.

### B6. When space ends, the cutter keeps the last outline and the empty room
`Cutter.swift:84`. `forget()` only sets two flags. `memory`, `carried`, `spare`, `room`, `nextRoom` and the pool stay as they are, as long as the screen is open, also on the screen with the finished clip. `CUTOUT.md` says "all of it is gone when `space` is nil", and the camera's own text says pictures "are forgotten right away". It never leaves the memory, so this is about keeping a promise.
*Certain.* *Fix:* set all six to nil and `size` to zero in `forget()`, and `prepare` makes them again.
**Fixed** by Cut-out on 23 December: exactly that, and the texture cache is flushed too. `testNothingOfTheRoomStaysAfterSpace`.

### B7. The stage holds pictures it has copied already
`SpaceView.swift:36`, `SpaceFeed.swift:12`. `take` copies the picture into the stage's own textures so that the camera gets its buffer back, but `now` and `shown` keep the whole `SpaceDancer`. In a steady dance 4 to 5 pictures of the camera are out at once, 6 at most, and `CUTOUT.md` says no more than three. How many the camera has is up to the phone, and when they run out, it drops pictures.
*Certain* for the numbers (the app's `CutLine` and `SpaceFeed` at 30 a second), *likely* for the effect.
*Fix:* `now` keeps `place`, `aspect`, `time` and `bodies`, without `picture` and `matte`. Shared with Engine.
**Fixed on the side of Cut-out** on 23 December: the feed only keeps a weak hold on the one that's shown and gives nil once the stage has let go of it, which `SpaceView` takes as “nothing new”. With `now` as described above the camera gets every picture back right after it has been copied. That half is Engine's.
- [x] B7 fixed on 23 December. SpaceDancer.Pose keeps only place, aspect, time and bodies. The GPU completion handler holds the camera textures until the copy completes.

### C4. The first cut-out stops the camera's queue
`CameraMotionSource.swift:216-221`. `CutLine()` is made while the lock is held that `captureOutput` needs. The `Cutter` in it alone takes 33 to 79 ms on this Mac, and more on a phone, in the middle of the countdown, and Juju is blind for that long. *Certain.* *Fix:* make it first, and take the lock only to store it.
**Fixed** by Cut-out on 23 December: made first, stored under the lock.

### C5. Textures of the camera's pictures are let go of early
`Cutter.swift:149-156`. The `CVMetalTexture` goes at the end of `texture()`, before the chip has read it. Apple asks to keep it. The buffers are kept, so it's *likely fine.* *Fix:* keep them in the completion handler, like `SpaceBuffer` does.
**Fixed** by Cut-out on 23 December: kept until the chip is done.

### C6. Left over
`SpaceFeed.each` has no user besides a test, since the film takes its pictures from the stage.
**Fixed** by Cut-out on 23 December: `each` is only in debug builds, because two tests look at the order through it.

## Juju in space

### B8. If one shader for space fails, Juju is gone everywhere
`CompanionRenderer.swift:123-129`. Ten more pipelines are made with `try` in the `init` that draws Juju on every screen. If one can't be made, there's no Juju at all, not even on the main stage. And everybody waits for ten more pipelines before the first Juju appears, also people who never dance.
*Certain* for the path. *Fix:* `space` becomes optional and is made on the first `inSpace`, with `floats = s.space.isOn && space != nil`.
- [x] B8 fixed on 23 December. CompanionRenderer builds the optional space pipelines once on demand. A failure leaves the ordinary pipelines available.

## Clip

### B9. Whoever taps Share early waits for a whole round of the clip
`ClipStudio.swift:95-113`. The file is ready, then `handOver` waits for the player to finish its round, up to 15 s, and only after that `waiting` gets its answer. The button shows a spinner the whole time. The loop and the card start that much later too.
*Certain.* *Fix:* answer `waiting` right after `files[kind] = file`, and don't wait for `handOver` in `make`.
- [x] B9 fixed on 23 December: `answer(kind)` runs right after `files[kind] = file`; handover runs in a tracked background task cancelled on `close()`.

## Choosing

In the project since 20:34, so space is on from now on. Read `SpacePicker.swift` and the new `DanceView.swift`: no crash, race or leak found, joints are only read, and only “My room” and “knows the arm” are stored. It took away the stop at a new song, so B11 is open now. B2 needs it to say when somebody prefers their room.

## Lead

### B10. A film outlives an app that was closed
`DanceSession.swift:69,83,123` are the only places that call `DanceFilm.sweep()`. If the app is killed during or after a dance, the film of somebody in their home stays in the temporary folder until they open the dance again. The screen says "Nothing is kept unless you save it". 0.9.0 has this too, but films get four times as large.
*Certain.* *Fix:* `DanceFilm.sweep()` once at launch, in `MaiApp`.
- [x] B10 fixed/verified on 23 December: `DanceFilm.sweep()` runs in `MaiApp.init()`.

### B11. Before the film runs on over songs, it needs an end
`APP.md` and `CLIP.md`: 30 Mbit/s and no stop at a new song. That's 225 MB a minute, without a limit, and `adaptor.append` never looks at its result. On a full phone the writer fails and the whole clip is gone. *Certain:* the stop at a new song is gone since `DanceView` of 20:34, today at 16 Mbit/s, which is 120 MB a minute. *Fix:* stop at ten minutes or when little room is left, and keep what's there.
- [x] B11 fixed on 23 December: capped at 10 minutes or <500 MB free disk, checks `writer.status` and `adaptor.append(...)`, stops gracefully (`isCapped`) while preserving the clip.

### C7. A debug build writes down which moves Juju answered
`DanceSession.swift:193-197`. "Juju follows you: …" with the time, public, at a level that iOS keeps on the phone for days. It's in 0.9.0 too and never in a release, but the owner's phone gets debug builds. *Fix:* `log.debug`.
- [x] C7 fixed on 23 December: changed from `log.notice` to `log.debug`.

## Privacy, GDPR and the EU AI Act

Checked in `Mai/UI/Space`, `Mai/UI/Dance`, `Mai/Services/Motion` and the effects:

- **Holds:** pictures, cut-outs and joints are in memory only. The only file with a person in it is the film they asked for, with what Clip makes of it. No code here talks to a network. The Director asks for the cover of the song, never for anything about the dancer.
- **Holds:** nobody is recognised. No face is analysed, people are told apart by where they stand, and nothing about a mood, an age or a body is concluded or kept. So there's no biometric identification and no emotion recognition.
- **Holds:** what's made says so. “Space and Juju are computer-generated” is in the picture and in the file, and the card carries the IPTC mark for a composite. Keep it when the words leave `DanceFilm`: today's `DanceFilm.caption` is the only one a film without notes has.
- **At review time** B4, B6 and B10 kept things longer than the texts promise. See the updates above.

This is a reading of the code, not legal advice.

