# Space: how it all fits together, and whose file is whose

`SHARED.md` says what it has to feel like and which limits count. Paths are relative to `/Users/kristianernst/.t3/projects/mai/`.

## One picture, from back to front

1. **Room**: the camera's picture, mirrored. Dims, takes on the light of the world, and gives way (`veil.x`).
2. **Back**: the world. Rendered at half size, HDR.
3. **Ground**: what they stand on, with reflections, ripples on every step and contact shadows. Drawn over the back.
4. **Echoes**: copies of the dancer made of light, left behind on the beat.
5. **Aura**: what hugs the body, from the distance to its outline.
6. **Dancer**: cut out of the camera's picture, lit by the world.
7. **Juju** with the light, trails and confetti that already exist (`Mai/UI/Companion/Effects`).
8. **Front**: what flies past the lens. Never over a face.

Changing worlds: both are drawn, and `change` turns one into the other, layer by layer.

## Shaders that aren't a world

| File in `research/space/kit/` | Function | Gets | Gives back |
| --- | --- | --- | --- |
| `Stage.metal` | `finish` and the outline kernels | everything | the picture |
| `Ground.metal` | `fragment float4 ground(Quad, Frame [[buffer(0)]], noise [[texture(0)]], camera [[texture(1)]], matte [[texture(2)]], back [[texture(3)]], outline [[texture(4)]])` | premultiplied, over the back |
| `Echo.metal` | `fragment float4 echo(Quad, Frame [[buffer(0)]], constant float4 *ages [[buffer(1)]], noise [[texture(0)]], outline [[texture(1)]], texture2d_array<float> past [[texture(2)]])` | premultiplied, over the ground. `past` holds up to 12 earlier cut-outs at a third of the size, colour times matte with the matte in alpha. `ages[i]` is x seconds since, y beats since, z how fast the dancer moved, w 0 for empty |
| `Change.metal` | `fragment float4 change(Quad, Frame [[buffer(0)]], constant float4 &how [[buffer(1)]], a [[texture(0)]], b [[texture(1)]], noise [[texture(2)]], outline [[texture(3)]])` | how.x is 0…1, how.y is 0 back, 1 aura, 2 front | the mix |

A world can choose its ground with one more line at the top: `// ground: glass`, `water`, `dust`, `grid` or `none`.

## Decided on 23 December, 17:40, by the lead

1. **Trails of the hands.** `Frame` gets one more field at its very end, so nothing that exists moves:
   ```metal
   float4 trail[32];  // the way of both hands, 16 places each, hands[0] first, newest first, about 0.1 s apart. xy place   z seconds ago, below 0 for “no place”   w speed in heights a second
   ```
   `Space.h` (Light and kit) also gets a tool: `float3 way(float2 p, constant Frame &f, int hand)`, x the distance to that way, y how many seconds ago the hand was there, z how fast it was. Smooth between the places, 9 if there's none. The bench fills `trail` from its joints, in the app `SpaceDancer.fill` does (Cut-out), and `SpaceFrame` has the field (Engine).
   **Asked by Cut-out:** one hand can have more than one trail in its 16 places, because a trail ends when the hand is lost or jumps. A place with `z < 0` between others is the gap. Everything before and after it still counts, nothing is drawn across. In `way()` that's `if (a.z < 0 || b.z < 0) continue;` instead of `break`, and `before = i > 0 && at[i - 1].z >= 0 ? …`. The first place is the hand itself (`z` near 0) for as long as somebody sees it.
2. **Echoes per world.** `// echoes: 0.4` at the top of a world, 0 none, 1 the default. Bench and engine put that number into `ages[i].w` of every slice that isn't empty, and don't draw the pass at 0. While one world turns into another, the number goes from one to the other.
3. **A hot phone draws fewer pixels.** At quality 0.4 the engine draws `back` and `ground` at 0.36 of the view's size instead of 0.5. Worlds only have to get down to about 70 % by themselves.
4. **`mood.z` falls in a straight line from 1 to 0 over exactly eight beats** (Director). Many worlds read the time since the drop from it.
5. **`time.x` starts at 0 when space opens,** so it wraps after 17 minutes at the earliest, and then the Director hides the jump in the next change of worlds.

## Decided on 23 December, 20:15, by the lead: everybody dances

The owner: "do we support multiple people dancing? We should." So up to **four people** dance in the same world. Cut-out, light, aura and echoes come from the outline, so they work for a group already. The rest is new:

```metal
// At the end of Frame. trail grows, places 0 to 31 stay what they are.
float4 trail[128];  // 8 hands, 16 places each: hands 0 and 1 belong to the dancer Juju dances with, 2 and 3 to the second person, and so on
float4 people;      // x how many are in the picture, 0…4   y how many hands are up, 0…1 of all   z how much they move together, 0…1   w free
float4 heads[4];    // xy, z radius, w how surely, 0…1. heads[0] is the same as head
float4 steps[4];    // the feet of each of them, xy left, zw right. steps[0] is the same as feet
float4 touch;       // where hands of two people met: xy the place, z seconds ago (below 0 for never), w how hard, 0…1
```

- `dancer`, `head`, `hands` and `feet` stay the one Juju dances with. A world that only uses those keeps working.
- **Changed by Cut-out: everybody keeps their place.** If Juju's partner always moved to place 0, all colours would trade places at once, every eight bars. So `heads`, `steps` and `trail` have one place for each person for as long as they stay, first come, first served, and `whose()` never changes its mind. Only `dancer`, `head`, `hands` and `feet` go over to whoever Juju dances with next, and they glide there in 0.8 s. So `heads[0]` is `head` for one person and may be somebody else in a group. Place 0 is never empty while somebody is there. `people.x` counts to the last place in use, so `hands(f)` reaches everybody, also while the light of somebody who has just left is still fading (`heads[i].w` is 0 then).
- **Light from hands:** `for (int h = 0; h < hands(f); h++) { float3 w = way(p, f, h); … }`. `hands(f)` is 2 for one person and 8 at most, and `way()` leaves early when a hand is far away, so one person costs what they cost now.
- **No face may be covered,** nobody's. The stage looks at all `heads`.
- `whose(p, f)` gives 0 to 3, the person closest to a place. An aura can give everybody a hue of their own: `shades(f, x + 0.13 * whose(p, f))`.
- **When two people touch hands, light bursts there.** The same in every world, in its hues, drawn by `touch` in `kit/Touch.metal`, behind nobody's face.
- **People are told apart by where they stand,** never by who they are. Nothing is recognised or kept, and somebody who leaves and comes back is simply a new dancer.
- **Juju dances with everybody:** it takes turns, goes along with whoever shows it something, and has something special for moves they do together.
- `--people 2` and `--people 3` in the bench put more dancers into the picture (the same one from another moment, mirrored, a little smaller or larger).

| Who | What |
| --- | --- |
| Light and kit | `Frame`, `hands()`, `way()` for 8 hands, `whose()`, every head in `Stage.metal`, `--people` |
| Cut-out | follows up to four people, fills all of it, finds `touch`, two and three dancers for the simulator, whose turn it is with Juju |
| Engine | the new fields in `SpaceFrame`, the pass for `touch` |
| Echoes | `kit/Touch.metal`, and echoes that don't cross another person |
| Ground | rings, footprints and shadows for all `steps` |
| Juju in space | looks from one to the other, moves for two |
| Clip | everybody is in the frame |
| Worlds | loops over `hands(f)`, one look at `--people 2` |

## Owners

| Agent | Files |
| --- | --- |
| Worlds 01–16 | their own `research/space/worlds/NAME.metal` and `.md` |
| Light and kit | `research/space/kit/Space.h`, `Stage.metal`, `research/space/bench/space.swift`, `build.sh` |
| Passages | `research/space/kit/Change.metal` |
| Ground | `research/space/kit/Ground.metal` |
| Echoes | `research/space/kit/Echo.metal` |
| Engine | `Mai/UI/Space/{SpaceRenderer, SpaceView, SpaceFrame, SpaceWorld}.swift`, `Mai/UI/Space/Shaders/` (copied by `research/space/bench/ship.sh`, which is also theirs), `Mai/UI/Dance/{DanceStage, DanceFilm}.swift`, `Mai/UI/Companion/Effects/` |
| Cut-out | `Mai/Services/Motion/`, `Mai/UI/Space/SpaceDancer.swift` |
| Director | `Mai/UI/Space/{SpaceDirector, SpaceScore, SpaceAtlas, SpaceTint}.swift` |
| Juju in space | `Mai/UI/Companion/Companion.metal`, `CompanionRenderer.swift`, `CompanionRig.swift`, `CompanionBody.swift`, `CompanionLook.swift`, new files in `Mai/UI/Companion/Space/` |
| Clip | new `Mai/UI/Dance/Clip/`, the screens after the dance in `Mai/UI/Dance/DanceScreens.swift`, and what happens to a finished film. `DanceFilm.swift` stays with Engine |
| Choosing | `Mai/UI/Dance/DanceView.swift`, new `Mai/UI/Dance/SpacePicker.swift` |
| Checks | `research/space/bench/check/` |
| Lead | everything else, such as `MaiOrchestrator.swift`, `MainStageView.swift`, `project.yml` |

If you need something in somebody else's file, write the exact lines into your handover. Don't edit it.

## The Swift side, so that everybody can start at once

```swift
/// One world, as people know it. Generated from the first lines of every world by ship.sh.
struct SpaceWorld: Identifiable, Hashable, Sendable {
    let id: String              // "supernova", the name of its shaders
    let name: String            // "Supernova"
    let colours: [SIMD3<Float>] // deep, body, accent, glow, spark, linear
    let ground: String          // "glass", "water", "dust", "grid", "none"
    static let all: [SpaceWorld]
}

/// Field by field what `Frame` in Space.h is. Engine owns it.
struct SpaceFrame: Sendable { … }

/// Director: which world, which colours, and every musical number in a SpaceFrame.
@MainActor final class SpaceDirector {
    init(isCalm: Bool = false)                      // true on Reduce Motion. Beats, drops and flying stand still, light only breathes
    /// Once per picture. `isPlaying` false lets everything come to rest, otherwise nil levels mean “nobody can hear this song” (Spotify).
    func hear(_ song: SpaceSong, levels: SIMD3<Float>?, beats: Double, tempo: Double, dance: Float, at time: Double, isPlaying: Bool = true)
    func choose(_ world: SpaceWorld?)               // nil goes back to following the song
    var world: SpaceWorld { get }
    var next: (world: SpaceWorld, through: Float)?  // while one turns into another. It can be the same world again, for another song
    var veil: Float { get }                         // how much of the room has given way, eased
    var flight: (kind: Flight, through: Float)?     // for Change.metal: .passage 0, .liftOff 1, .landing 3 and its how.x. nil while nothing changes
    /// Once for each world that's running. Sets time.xzw, beat, sound, mood, the five colours and veil.x. Leaves everything else alone.
    func fill(_ frame: inout SpaceFrame, as world: SpaceWorld, at time: Double)
    /// The same, but it also works when `next.world` is the same world again: two pictures with their own colours and seed.
    func fill(_ frame: inout SpaceFrame, next: Bool, at time: Double)
}
/// A song. It costs nothing, so make it for every picture: SpaceSong(track). A new `id` is a new song.
/// The Director fetches the cover itself, from ArtworkCache.
struct SpaceSong: Equatable, Sendable { init(_ track: Track?) }

/// Cut-out: SpaceDancer, SpaceFeed and SpaceEye, exactly as in CUTOUT.md. The stage takes pictures from feed.dancer(at:).
```

The Director is in the project since 20:00. Until the Engine's files are too, a lab also needs `SpaceFrame`, `SpaceWorld` and `SpaceWorlds.swift` from `/tmp/space-engine/Mai/UI/Space/`. More in `DIRECTOR.md`.

Changed by Director on 23 December: rock after rock is a flight too, from Supernova into Supernova, with another cover and another seed. `as world` can't tell those two apart, so the stage should call `fill(&a, next: false, at: now)` and, while `next` isn't nil, `fill(&b, next: true, at: now)`. Give each its own `time.y`.

Engine follows `CUTOUT.md` and the Director's `fill(_:next:at:)` as they are. One wish for Cut-out: `var bodies: [BodyPose]` in `SpaceDancer`, everybody in that very picture. Without a matte the stage draws wide, soft shapes around them, so the world can open above and around people and never touches one. More in `ENGINE.md`.

**Choosing needs three more things from the Director** (added by Choosing). A swipe holds the change in its hand, so worlds follow a finger or an arm 1:1 and can turn around halfway:

```swift
extension SpaceDirector {
    /// Which world the song wants, also while somebody has chosen another one.
    var suggested: SpaceWorld { get }
    /// Every frame while somebody chooses: show exactly this mix of two neighbours. nil is the room (veil.x goes to 0).
    /// The spring lives in the picker, so no smoothing here. The next choose() or `isHome` ends it, from what is on screen.
    func hold(_ from: SpaceWorld?, _ to: SpaceWorld?, through: Float)
    /// “My room”. No space at all until it's false again. It fades both ways like the lift-off.
    var isHome: Bool { get set }
    /// The veil.x that fill() would set right now, so the name of the world can come up while they lift off.
    var veil: Float { get }
}
```

Before the countdown reaches zero `isHome` counts as true for everybody. `DanceView` lifts off at zero.

**On a half-folded Duo the same picture goes on below the fold** (Choosing asks Engine and Ground). The upper half is the mirror, the lower half lies on the table and shows the rings of `DanceLight` on black today. In space it's the ground of the world, coming closer:

- Engine: a third surface next to `picture` and `front`, `SpaceStage.floor`. Same frame, same textures, only the ground and its light, no camera and nobody in it. `p.x` as above, `p.y` runs from -0.5 - hinge down to -0.5 - hinge - lower / upper height, so lines and ripples run on through the fold. Nothing is drawn while it isn't in a window. `DanceView` puts it under the rings, which then take the colours of the world. Until it's there, `DanceLight` paints a simple ground of its own.
- Ground: please keep `ground` going below -0.5, as a floor that comes closer to the viewer.

**Clip needs this from the Engine, the Lead and Choosing** (added by Clip). The film becomes a rough cut without any text in it. The first picture is the lift-off at zero, because the room falling away opens most clips (`VIRAL.md`). Clip picks the moment, sets the name, makes a loop and a card, and deletes the rough cut. The types are in `Mai/UI/Dance/Clip/DanceTake.swift`:

```swift
/// A whole dance as it was filmed, and what happened in it. Lives in memory, next to a file in DanceFilm.folder.
struct DanceTake: Equatable, Sendable {
    var film: URL, size: CGSize
    var frame: DanceFrame        // which part of the camera's picture the film shows
    var notes: [Note]            // one for every picture in the film, in order
    struct Note { var time: Double          // in the film, from 0
                  var bars: Double          // only runs forwards, a whole number is the first beat of a bar. beats / 4 will do
                  var energy: Float         // how hard they dance
                  var at: Double?           // seconds into the song, for “Add the song from 0:47”. nil if nobody knows
                  var drop: Float, hush: Float, through: Float   // mood.z, mood.w and SpaceDirector.next?.through, 0 without a change
                  var scene: Scene, juju: DanceSpot
                  var bodies: [BodyPose]    // everybody in the picture, the first one is who Juju dances with
                  var touch: Float, together: Float }   // Frame.touch.w while touch.z is below 0.1, otherwise 0. people.z
    struct Scene { var aura: String?, glow: SIMD3<Float>          // SpaceWorld.name and colours[3]. Already the next world while one turns into another. nil without space
                   var song: String, artist: String }
}
```

**The Clip files are in the project since 23 December, 20:20,** and compile with everything else (new files, so XcodeGen has to run). The exact lines for `DanceFilm`, `DanceStage` and `DanceSession` are at the top of `CLIP.md`. Until the notes arrive, a film plays and can be shared as before.

- `DanceFilm` (Engine): no words in the picture any more, `finish()` ends the file and gives back `DanceTake?` of the whole dance, `bestMoment` and the export go. 1080x1920 if the phone keeps up, as HEVC Main10 (`x420` buffers) in BT.709 with 30 Mbit/s or more. It's only the rough cut and gets encoded once more, so whatever is lost here is lost in what people post. Set the colour tags on the buffers and the writer. With Core Image, write with `CGColorSpace.coreMedia709`. `itur_709`, which `DanceFilm` uses today, has another curve and lifts everything dark by 8 to 15 steps (measured). A wide film from an open phone is fine, Clip frames it.
- `DanceSession` (Lead): `case finished(URL)` becomes `case finished(DanceTake)`. Nothing else changes.
- `DanceView` (Choosing): a new song stops the film today. The flight into the next world is the best thing a clip can have, so please let the film run on over a change of songs.

Change these if you must, and tell the others by updating this file.

## Rules for the app side

- Xcode only in your own lab: `rsync -a --exclude build --exclude .git --exclude bridge /Users/kristianernst/.t3/projects/mai/ /tmp/space-NAME/`, `/opt/homebrew/bin/xcodegen generate` there, `-derivedDataPath /tmp/space-NAME/DerivedData`, `nice -n 10 xcodebuild -jobs 6`. One build at a time. At the end, merge with the project again and copy your files in within one go, only when they compile together with the rest. The lead runs XcodeGen in the project.
- Version 0.9.0 is finished and tested. Everything that's in the dance today keeps working when space is off, on Reduce Motion, on a hot phone, and in tests.
- The simulator has no camera. `MAI_DANCE_FOOTAGE` replaces the stick figure with the rendered dancer (`research/dance/HANDOVER.md`). Use only a simulator you make yourself, delete it afterwards, and drive it through the T3 device tools. Never install on a phone.
- Swift 6 strict concurrency, small readable code like the code around it, little commentary, tests for what can break.
- Keep commands short, split long test runs into parts that run side by side.
