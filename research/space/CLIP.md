# Clip: from the end of the dance to the post

> These notes are history. The clip, the loop and the card were never connected to the app, and their code went on 25 December 2026. The whole dance is saved as one film instead.

The film of a dance is only a rough cut. Clip looks at what happened in it and makes three things: a **clip** of up to 15 seconds, a **loop** of about 7, and a **card**. The clip plays at once, everything else is made while they watch it. Nothing is kept unless they save it, and closing deletes all of it.

## For the others

**Engine, in `DanceFilm.swift`.** The film becomes a rough cut without words.

```swift
// Shot
var note = DanceTake.Note()
// Reel: instead of energies
var notes = [DanceTake.Note]()
// both places that append to energies
var note = shot.note
note.time = reel.last
reel.notes.append(note)

/// Ends the film. What becomes of it is up to Clip.
func finish() async -> DanceTake? {
    let (url, notes, last) = reel.withLock { reel in
        reel.isDone = true
        while let last = reel.waiting.last { develop(&reel, person: last.shot.light.person) }
        reel.input.markAsFinished()
        return (reel.writer.outputURL, reel.notes, reel.last)
    }
    await withCheckedContinuation { done in reel.withLock { $0.writer.finishWriting { done.resume() } } }
    guard last > 2, reel.withLock({ $0.writer.status }) == .completed else {
        try? FileManager.default.removeItem(at: url)
        return nil
    }
    return DanceTake(film: url, size: size, frame: frame, notes: notes)
}
```

- `frame` is the `DanceFrame` the film was drawn with. `bestMoment`, the export, `print`, `mark` and `caption` go. Their tests are replaced by `ClipTests`.
- Encode the rough cut generously: HEVC Main10, BT.709, 30 Mbit/s or more. It's encoded once more, so what's lost here is lost in the post.
- **Write with `CGColorSpace.coreMedia709`, not `itur_709`.** The two have different curves. Reading with one and writing with the other lifted everything dark by 8 to 15 steps.
- The first picture is the lift-off, with the light of the world already on the dancer.

**Engine, in `DanceStage.mai`**, where the shot is made:

```swift
var note = DanceTake.Note(bars: partner.beats / 4, at: orchestrator.elapsedSeconds, energy: session.floor.dancer.energy, juju: spot)
note.bodies = …                      // everybody, the one Juju dances with first
let shown = space?.next?.world ?? space?.world, track = orchestrator.currentTrack
note.through = space?.next?.through ?? 0
note.scene = .init(aura: shown?.name, glow: shown?.colours[3] ?? SIMD3(1, 1, 1), song: track?.title ?? "", artist: track?.artist ?? "")
// from the SpaceFrame of the same picture
(note.drop, note.hush, note.together) = (frame.mood.z, frame.mood.w, frame.people.z)
note.touch = (0..<0.1).contains(frame.touch.z) ? frame.touch.w : 0
```

`bars` should follow `SpaceFrame.beat`, so that a whole number is the first beat of a bar. `aura` stays `nil` while there's only the room.

**Lead, in `DanceSession.swift`:** `case finished(URL)` becomes `case finished(DanceTake)`. Nothing else changes, and nothing in `DanceView`. Then `init(clip: URL…)` in `ClipScreen.swift` can go.

**Choosing, in `DanceView.swift`:** a new song stops the film today. Let it run on, because the flight into the next world is the best a clip can have.

Until then a film without notes plays and can be shared exactly as before.

## How it works

| File in `Mai/UI/Dance/Clip/` | What it does |
| --- | --- |
| `DanceTake` | The film and one note for each picture |
| `DanceReview` | Finds the moment, the loop and the pose. No pictures needed, 2 ms for a minute of dancing |
| `ClipPainter`, `ClipCamera` | Turns a picture of the film into a picture of the clip. The player and the file use the same one |
| `ClipWords`, `SongHint` | Everything that's written |
| `ClipPress` | Plays straight from the film, and writes the file |
| `ClipSeam` | The loop |
| `AuraCard` | The poster |
| `ClipStudio`, `ClipScreen` | The screen after the dance |

### The best 15 seconds

1. **“Drop the room”** opens every clip that has a room to drop. It starts on the first beat after 0.2 s, when the change can already be seen.
2. If the best moment is close, it goes on in one take. If it comes later, there's one cut, on the first beat of a bar, to one or two bars before it.
3. The best moment is, in this order: a change of worlds, a high five, a drop, a move done together, a sudden rise in movement.
4. It ends on the first beat of a bar. Somebody walking up to the phone or half out of the picture costs a lot.

### The frame

- The camera goes as close as hands and Juju allow, with the head right below the name. In a group everybody is in it. A film from an open phone is framed upright, and what's missing is added as sky, out of focus.
- The name comes in on a beat, as light that runs through its letters, and leaves after about two bars. Then the picture is clean.
- “Space and Juju are computer-generated” stays for the whole clip, at a place nobody dances through, never on a face. Without space it says “Juju is computer-generated”.
- All words are inside the strictest free area of `VIRAL.md`. If somebody is so tall that the name would touch a face, it moves down to the hips.

### The loop

Two moments, whole bars apart, in which everybody stands the same way. Pose, speed, place of Juju and the picture itself are compared. People change over within 7 pictures, following their own movement (optical flow). Space takes 24. The seam sits in the middle of the file, so the end and the start of the file are neighbouring pictures of the film.

### The card

Arms up, calm for a moment, everybody in the picture, facing the camera, then the sharpest of the eight best. The name stands in space behind the dancer. Hands and head may cover at most 42 % of any letter.

**Whether eyes are open isn't checked.** The joints don't say, and looking for it would mean analysing faces, which we promise not to do.

## The file

H.264 High, 1080x1920, a steady 30 pictures a second, BT.709 with tags, 21 Mbit/s and never above 24.5, a full picture every second, index in front, no edit list, no sound track. A fine grain, new in every picture, keeps dark skies from breaking into steps.

What's in it about itself: “Danced with Juju. Space and Juju are computer-generated.” The card also has the IPTC source type `composite`. Nothing about the person, the place or the phone.
