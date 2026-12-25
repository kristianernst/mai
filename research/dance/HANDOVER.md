# Dance with me

You put the phone down, the front camera sees you, and Juju dances with you. It mirrors how you move, shows a different move of its own every eight to ten seconds, and joins in with whatever you start.

## Wiring

The lead adds the button, the `fullScreenCover`, `isCovered` and the spoken start (`wantsToDance`) in `MainStageView`. `DanceView(orchestrator: orchestrator)` needs nothing else. It asks for the camera, starts the music if nothing plays, keeps the screen awake, watches the sound with `.dance`, and closes itself. The stage behind it has to stop drawing while it's open, and Juju shouldn't start listening.

Info.plist needs `NSCameraUsageDescription` and `NSPhotoLibraryAddUsageDescription`. Without the second one, “Save Video” in the share sheet crashes the app. Both are in `project.yml`.

The app is called Juju, the code still says Mai.

## How it works

| Step | File | What it does |
| --- | --- | --- |
| Look | `Services/Motion/CameraMotionSource`, `PoseEstimator` | Front camera at 30 pictures a second, Vision’s body pose on the device. A Duo has a camera on either side of the fold, and the one next to the screen in use is chosen, also when it’s folded in the middle of a dance |
| Track | `DanceGroup`, `DanceFocus` | Match up to four bodies by predicted position and size. Mirror one person at a time, take turns on a bar and keep following a clear lead. A jump or spin from anyone can get a reply |
| Recognise | `MotionWindow`, `MotionClassifier` | Run the [local temporal network](model/README.md) on 1.1 seconds of each dancer’s poses. The quick joint reader can respond while the network warms up |
| Read | `DancerReader`, `OneEuroFilter` | Turns joints into energy, weight, knees, arms and seven moves. All lengths are in torsos, so size and distance don’t matter. It learns how far each person goes, which is what lets someone on a chair reach full energy |
| Beat | `BeatClock`, `PulseFinder` | One beat for both. The song leads while its levels are available, otherwise your own rhythm does. It only ever runs forwards |
| Follow | `LeadReader` | Fourteen things somebody can lead with, such as an arm going around overhead. Also how fast and on which side |
| Decide | `UI/Dance/DanceFloor`, `DanceTurns`, `DanceSpot` | Which answer, whose turn it is, when to freeze, invite or look for you, and where Juju stands |
| Moves | `UI/Companion/Moves` | 37 moves in one type, `CompanionStep`. `StepPlayer` plays one on the beat, or around and around while you lead it. `Repertoire` picks the next one |
| Dance | `UI/Companion/CompanionPartner` | Mirrors you directly, grooves on the beat, and plays an answer on top. Feet are placed one at a time and don’t slide |
| Show | `DanceView`, `DanceStage`, `DanceScreens`, `DanceSession` | The screens, the countdown and every permission state |
| Video | `DanceFilm` | Only when asked for |

`MotionSource` is the seam between the camera and everything else. `ScriptedMotionSource` puts a made-up dancer behind it in the simulator and in tests. It isn’t in release builds.

### What Juju does

| You | Juju |
| --- | --- |
| Sway, bend, turn your shoulders, raise an arm | Does the same, in the same direction as your mirror image |
| Jump | Jumps, as high as you did |
| Spin | Spins. Three in a row make it dizzy |
| Clap | Puffs its headphones |
| Wave | Stereo waves back with its trunk, Chirp with a wing |
| Squat | Gets low and wiggles |
| Both arms up | Cheers with two star jumps |
| Stop dead | Freezes too, for up to 2.8 seconds |
| Stand around | Settles down, then beckons, less and less often |
| Leave | Looks left and right, and greets you when you’re back. The camera goes off after 40 seconds |

### You lead, it follows

Juju starts about a second after you do, goes on for as long as you do, at your speed, and stops when you stop. Whatever it had planned waits. Only a move that’s in the air lands first.

| You | Stereo | Chirp | Seen after |
| --- | --- | --- | --- |
| Circle an arm overhead | Helicopter, up there until you stop | Hummingbird, small quick circles in the air | 1.0 s |
| Glide sideways with both feet down | Moonwalk | Moonwalk | 0.7 s |
| Right-angled arms | Robot | Robot | 0.6 s |
| One flat hand back and forth in front of you | Scratches a record | Scratches a record | 1.0 to 1.8 s |
| A wave through arms held out | Body wave | Body wave | 1.1 s |
| Only your hips, shoulders still | Samba | Samba | 1.6 s |
| Kicks to the side, low or high | Charleston or can-can | Charleston or can-can | 0.8 s |
| Take a bow | Bows for as long as you stay down | Bows | 0.6 s |
| Turn slowly with open arms | Waltz | Waltz | 0.7 s |
| Headbang | Headbangs | Pecks, one for every nod | 1.0 s |
| Point to the ceiling, left and right in turn | Disco | Disco | 1.2 s |
| One hand at your ear, the other arm out | Sprinkler with its trunk | Sprinkler | 0.5 s |
| Hands in your armpits, flap your elbows | Penguin | Struts like a chicken | 0.8 s |

After every third one it goes one better, for example a somersault after the helicopter. Now and then it shows one of these itself, beckons, and waits. Do the same and it cheers.

One arm is enough for most of them, and so is a chair. Gliding, hips and kicks need legs in the picture, and the sprinkler needs two arms. With Reduce Motion it only follows a bow, an arm wave, hips, a robot and nodding, with both feet on the floor.

### Its own moves

During ordinary dancing, Juju shuffles body rolls, figure eights, side dips, shoulder rolls and sweeps. Each lasts four beats. Juju uses all five before repeating one and eases between them while keeping the footwork. A cue or lead takes priority. Reduce Motion turns these variations off.

The first big move comes five to eight seconds after you start dancing, the next every eight to ten, and every six when you go all out. The helicopter, or Chirp’s pecker, is always the second. Combinations of two or three get bigger each time. Nothing comes twice in a row, and a move only returns after two thirds of the others in its list. They start on a beat, and if a busy phone leaves that frame out, on the next one.

**New since 0.8.1**: twist, can-can, skater, sprinkler, headbang, disco, bow, crab, penguin, frog, pancake, spinning top, cartwheel, wet dog, banana slip, jelly, sneeze. Only Stereo has the trumpet. Only Chirp has the strut, the tail feather and the hummingbird.

### The main stage

Every style now has three or four steps that take turns and three or four highlights. In twelve simulated hours nothing came twice in a row (it was every second time before), 31 different moves came up instead of 12, the helicopter with live levels about 16 times an hour, and the share of plain groove is still 84 %.

### For the effects

`CompanionRig.moment` is filled for every move and every answer on both stages, and `heat` for both. A helicopter that keeps circling stays one moment. `.stomp` is used for headbangs, pecks, samba and robot hits, and for the small steps of the strut and the penguin with a strength of 0.2. Chirp’s flight is a `.helicopter` with strength 0.7 at its chest.

## For the lead

**Moves by voice.** `voice.patch` connects every move to what people say, in English and Danish: “do the robot”, “show me your moonwalk”, “lav en vejrmølle”. “Play some samba” still means music.

```sh
patch -p1 < research/dance/voice.patch
```

It touches `SmallTalk`, `MaiOrchestrator`, `MaiCompanionView`, `MainStageView`, one line in `CompanionRig`, and `CompanionFrame`, which belongs to the Effects agent:

```swift
/// Which trick that is. A somersault if nobody said.
var trickStep: CompanionStep?
```

```swift
(trick, trickStep) = (Float(m.trick), m.trickStep)
```

Tried in the app with “do a cartwheel” and “show me the hummingbird”. Everything works without the patch too. “Do a backflip” then stays the only one. “Show me your moves” picks any bigger move with the patch. The names are in `CompanionStep.spoken`.

New files need an XcodeGen run: `DanceTurns`, `LeadReader`, `StepPlayer`, `Repertoire`, `CompanionStep`, `Social`, `Animals`, `Slapstick`, and three in `MaiTests`.

## Numbers

Measured on the Mac and in the simulator. What a phone does is in [the checklist](CHECKLIST.md).

**From your move to Juju’s**

| Stage | Time | How it was measured |
| --- | --- | --- |
| Light to picture in the app | about 35 ms, assumed | Only a phone can tell. `MAI_METER=1` prints it |
| Vision finds the joints | 11 ms median, 15 ms at worst for 95 % | This Mac, 2,253 frames. A phone differs |
| Swaying, bending, turning | 66 to 83 ms in total | From the true movement to Juju’s body, with 45 ms for the two rows above |
| A jump shows in a picture | 42 ms after take-off on average, 95 % within 67 ms, 100 ms at most | 560 jumps by people from 1.15 to 1.92 m, 30 pictures a second |
| Juju starts to move | 8 ms after that, both feet in the air after 66 ms | Rig at 120 Hz |

Added up, with 10 ms for the display, Juju visibly answers a jump about 105 ms after your feet leave the floor and is in the air itself after about 165 ms. The 45 ms for camera and Vision are the part only a phone can confirm.

**Moves**, with a scripted dancer whose joints shake at least eight times as much as Vision’s did on the rendered footage: 1,360 made under twenty patterns of noise, none missed, and no false alarm in 86 minutes of nodding, stepping, partying, walking and sitting down (`read sure`). Sitting down counts as getting low. A clap, a spin and a jump are answered as they happen, a squat after 60 ms, raised arms after 67 ms, a wave after 400 ms, because one swing isn’t a wave yet, and a freeze after 380 ms.

**Leading**, measured on the same scripted people plus one with one arm and one on a chair: everything they can do was found in every one of six runs, except a small child circling flat above the head, which the camera sees edge-on (found, but only held for a third of the time). In 208 minutes of ordinary dancing Juju joined in 182 times when nobody had led. That’s less than once a minute, and it looks like any other move.

**Vision on rendered footage** (a mannequin made for this, no real people): found in every frame except while it was walking out of or into the picture, joints off by 0.3 to 1.1 % of the picture’s height. All 13 moves of the old routine and all 14 leads of the new one were recognised, and nothing was taken for a lead in the 75 seconds without one.

**Movement**: every move runs into every other one at the most awkward moment without a jump, 2,300 pairs in all. Going around in a loop has no seam. The trunk never covers an eye. Nothing goes through the floor or out of the picture.

**Cost**: 0.07 ms for each camera picture and 0.003 ms for each frame on this Mac, next to about 11 ms that Vision takes. The drawing itself hasn’t changed.

**In the app**, filmed in the simulator with *Nightcall* playing. Seconds since the dance began, Juju’s own moves in bold. Films are in `build/verify-artifacts/moves-20261223`.

| Routine | What Juju did |
| --- | --- |
| Somebody who only grooves, Stereo | 5.6 **float**, 15.5 **helicopter**, 25.4 **bow**, 27.4 invite, 33.3 **disco**, 39.3 **scratch**, 44.5 **cartwheel**, 54.4 **twist**, 60.3 **headbang**, 66.9 **wave**, 70.9 invite, 73.6 **sneeze** |
| The old show, Chirp | 1.7 wave, 8.8 **twist**, 15.9 jump, 19.7 cheer, 23.9 **peck**, 28.3 spin, 30.5 **splat**, 38.0 low, 39.7 **charleston**, 40.2 jump, 42.4 **headbang**, 47.6 **backspin**, 58.6 greet, 67.6 invite |
| Only grooving, on a chair, Chirp | 6.0 **scratch**, 15.9 **peck**, 25.8 **strut**, 31.1 invite, 37.0 **wave**, 41.0 **sneeze**, 48.9 **backspin**, 58.8 **twist** |
| Somebody who leads, Stereo | 2.1 follows: helicopter, 9.3 follows: moonwalk, 16.7 follows: robot, 21.3 **jelly**, 25.4 follows: scratch, 32.2 follows: wave, 39.7 follows: samba, 45.1 **top**, 47.8 follows: charleston, 54.3 follows: cancan, 61.7 follows: bow, 66.8 **somersault**, 69.2 follows: waltz, 77.1 follows: headbang, 84.7 follows: disco, 89.2 **splat**, 91.6 follows: sprinkler, 99.6 follows: penguin |

In the show, the person stands still for the first five seconds, walks out of the picture at 53 and stands still from 63. In 0.8.1 it had no big move at all.

**Tests**: 54 dance tests natively and 65 in the app, plus the 51 about talking with the voice patch in, and the checks of the main stage. All pass.

**Beat**: synthetic songs from 82 to 168 BPM are found within 2.2 s and followed to within 30 ms. Real songs through the app’s own meter, about the first 50 seconds, share of the time at the right tempo (or half or double) after 10 s: 92 % for the ten songs it was tuned on, 83 % for nine others. It gets *Despacito* wrong and wavers in *Lovely Day* and *Smells Like Teen Spirit*. *Take Five*, in five, was wrong before the last changes, and the bridge gave no sound for it since.

**Where Juju stands**: over a 75-second routine on five screen shapes, no face was covered in any frame, with two hops at most. In 30 harder combinations of screen, height and distance, with someone wandering across the room, a face was covered for less than 2 % of the time.


## Privacy

- Motion analysis runs on the phone. The classifier receives a rolling window of joint coordinates. It saves and sends no images or poses.
- Of a face Juju only knows where the head is, from the body’s joints. No face detection, no recognition. Nothing about mood, age or health is inferred. “Energy” is speed, forgotten when the mode closes.
- Up to four dancers have temporary numbers for matching consecutive poses and keeping their hand trails separate. Their motion histories expire after 0.6 seconds out of sight or when the stream ends.
- The camera stops when the mode closes, when the app goes to the background, and when nobody has been there for 40 seconds.
- A video has to be asked for before each dance and shows a red sign while it’s being made. It’s the whole dance, up to half an hour, with the sound in the room: the phone’s own microphone hears the music, the steps and the voices, like the Camera app does. The song itself is never copied into it, because the music services don’t allow that. The microphone is only on for a video, after iOS has asked. The file waits in a temporary folder, one tap saves it to Photos, and closing the screen deletes it. It says “danced with Juju” and “Juju is computer-generated”, in the picture and in the file’s description.

## Open risks

1. **Heat.** Camera, Vision and Metal for a whole song hasn’t run on a phone. Juju looks 30 times a second, then 24, 15 and 10 as the phone warms up, in Low Power Mode, or when Vision takes more than half of the time it has. The fur thins out as it does on the main screen.
2. **The Duo’s two front cameras.** Apple’s documentation doesn’t say how they behave while the phone is folded. The code follows the hinge and skips a suspended camera, but nobody has seen it work.
3. **Real people.** The model trained on scripted poses. Loose clothes, dark rooms, mirrors, crowds and long overlaps still need real camera tests.
4. **Bluetooth.** The beat follows what the player plays now. Headphones that lag make Juju early.
5. **Spotify** gives no levels, so Juju follows your rhythm instead.
6. **Quick hops.** When someone lunges sideways and squats right in front of the phone, Juju can change places three times within a second or so.
7. **Folding while filming.** A video keeps the shape it started with. If someone opens the phone in the middle of it, Juju can end up at the edge of it or outside. Starting in the posture you’ll dance in avoids that.

## Tools

In `bench/`, all on the Mac, nothing needs a phone:

- `test.sh` runs the pure dance tests natively in seconds. `typecheck.sh` checks the whole app without a build.
- `turns` lists what Juju does and when for a whole routine, with frames left out at random. `count` does the same for twelve hours of the main stage.
- `moves` draws sheets and films of single moves. `moves floor` measures every point of the model against the floor and the picture.
- `read leads` counts what’s found and what’s only imagined. `read cost` measures the time it takes.
- `mannequin.py` renders the scripted dancer in Blender, `vision.swift` runs Vision over it, `clip.sh` films Juju answering.
- `beat.sh "artist title|bpm"` and `songs.sh` try real songs through the guest bridge. Only loudness levels are kept.

In the simulator the dancer is scripted. To see the rendered one instead of a stick figure:

```sh
xcrun simctl spawn "$SIM_UDID" defaults write com.mai.agent MAI_DANCE_FOOTAGE /absolute/path/to/show.mp4
```

`MAI_DANCE` picks the routine in the same way: `show`, `lead`, `seated`, `child`, `two`, `three`, or one act such as `groove`. Every answer is in the log with its time:

```sh
xcrun simctl spawn "$SIM_UDID" log stream --predicate 'category == "Dance"'
```

`assets/companion/checks/check.sh` checks the main stage. Scripts that list the Companion files need `DanceMoment.swift` and `Moves/*.swift` too.
