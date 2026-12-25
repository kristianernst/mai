# Light, dust and confetti for the dance

## What there is

Every big move leaves something behind, made of whatever the genre is made of: embers for rock, mirror tiles for pop, arcs for electronic, a stave and notes for classical, and so on.

| Move | On the stage for two | On the main stage |
| --- | --- | --- |
| Helicopter | A wheel of light turns behind Juju in step with the trunk, wind presses the coat down and pushes dust over the floor | A slimmer wheel |
| Take-off, landing, stomp | A ring runs over the floor, dust and material fly, bigger the harder | Only high landings and the pecker, softer |
| Spin | Two ribbons wind around and slip off over the head | Softer |
| Slide | A streak that fades from the back | Nothing |
| Clap | A spark that pops | Nothing |
| Wave | Some material trickles from the tip | Nothing |
| Cheer | Confetti from both sides, which lands and stays for a moment | Nothing |
| Freeze | Everything hangs in the air until the dance goes on | Nothing |
| Drop | One wave over the whole floor that lifts what it passes | Softer |
| Pose | A few glints | Nothing |

**It builds up.** From a faint glow under both dancers to cracks of fire, tiles of light or a web of charge once both go all out. It warms up in about a second and takes several to cool down.

**The person gets some too.** Trails on both hands, rings where they land, sparks when they clap, ribbons when they turn, and confetti over the whole picture once both have cheered within 1.4 seconds.

**Reduce Motion** gets a soft glow on the floor and the coat. No particles, trails, rings or confetti.

Films: `build/verify-artifacts/effects-20261223`, with every genre next to a rendered dancer (`duet.mp4`), the main stage (`main-stage.mp4`) and a clip the app itself made in the simulator (`clip-from-the-app.mp4`, without music, so in the neutral gold).

## How it works

See “Light of the dance” in `assets/companion/README.md`. In short: `DanceEffects` keeps the last nine moments, `Effects.metal` works everything out from their age, and `EffectsPicture` is one frame of it, shared by the screen and the clip. The film holds each picture for three more, about 100 ms, until its joints are known. So the light in a clip sits right on the hands, without guessing.

Of the person it keeps the joints of the last 0.7 seconds, in memory, for the trails. Nothing is stored or sent, and nothing new is inferred.

## Numbers

Measured on the Mac with `bench/party.swift`. Run them again after any change to a shader.

**Hands** (`hands`, joints as Vision found them in the rendered dancer, against where the hand really was). In heights of the picture, where a hand is about 0.06:

| | Light (median / nine of ten / 99 of 100) | Last joints as they are |
| --- | --- | --- |
| In the clip, which waits 100 ms | 0.010 / 0.019 / 0.024 | 0.026 / 0.044 / 0.101 |
| On screen, joints 0 ms older than the picture | 0.010 / 0.019 / 0.025 | 0.010 / 0.019 / 0.025 |
| On screen, joints 17 ms older than the picture | 0.010 / 0.019 / 0.036 | 0.019 / 0.035 / 0.055 |
| On screen, joints 33 ms older than the picture | 0.012 / 0.023 / 0.048 | 0.030 / 0.052 / 0.089 |
| On screen, joints 50 ms older than the picture | 0.015 / 0.033 / 0.074 | 0.040 / 0.068 / 0.121 |
| On screen, joints 67 ms older than the picture | 0.021 / 0.046 / 0.102 | 0.050 / 0.085 / 0.148 |

**Faces** (`safe`). No light on the person’s face in any frame of any genre. On Juju’s at most 0.04 of full cover, for single frames.

**Flashes** (`safe`). Twelve seconds of everything at once, with a stomp every quarter of a second, at full heat, in a bright and a dark room. The share of the picture that flashes more than three times a second has to stay below 25 %, counted the strict way: any pixel anywhere, whether or not they flash together.

| Share of the picture | Bright room | Dark room | Saturated red, at most |
| --- | --- | --- | --- |
| Jazz | 13 % | 15 % | 0 % |
| Hip hop | 2 % | 18 % | 0 % |
| Rap | 4 % | 11 % | 0 % |
| Classical | 16 % | 22 % | 0 % |
| Electronic | 18 % | 20 % | 0 % |
| Rock | 11 % | 23 % | 7 % |
| Pop | 13 % | 19 % | 0 % |
| Ambient | 10 % | 16 % | 0 % |
| Soul | 19 % | 21 % | 0 % |
| Folk | 3 % | 8 % | 0 % |
| Reggae and Latin | 5 % | 16 % | 2 % |

**Cost** (`cost`). A frame of Dance with me at the size of a phone, on an M2 Ultra, on top of Juju’s own:

| ms | Warm | Hot | Peak, with a helicopter | Peak on a warm phone, coarser |
| --- | --- | --- | --- | --- |
| Jazz | 0.05 | 0.07 | 0.16 | 0.11 |
| Hip hop | 0.05 | 0.08 | 0.10 | 0.10 |
| Rap | 0.08 | 0.06 | 0.16 | 0.15 |
| Classical | 0.04 | 0.06 | 0.16 | 0.11 |
| Electronic | 0.07 | 0.09 | 0.15 | 0.13 |
| Rock | 0.05 | 0.08 | 0.17 | 0.16 |
| Pop | 0.04 | 0.09 | 0.14 | 0.12 |
| Ambient | 0.05 | 0.11 | 0.19 | 0.16 |
| Soul | 0.04 | 0.06 | 0.14 | 0.13 |
| Folk | 0.05 | 0.06 | 0.15 | 0.13 |
| Reggae and Latin | 0.05 | 0.08 | 0.15 | 0.12 |

Juju alone takes 0.43 ms at that size, before and after. Medians of three rounds, taken in turns with frames without light. The Mac was busy, so differences of 0.05 ms mean nothing. Particles hardly count, the pixels of the two layers do.

**While nothing happens** the two layers are hidden, nothing is encoded, and Juju is drawn by the same pipelines as before.

**From the Mac to the phone.** I have no measurement from a phone. The Mac has about ten times the GPU cores of an iPhone at a similar clock, so I expect ten to twelve times these numbers: under 1 ms while grooving hot, around 2 ms at the peak of a helicopter. The code doesn’t rely on that. The light has a budget of 2 ms and Juju 4 ms while two are dancing. Above it the light gets fewer particles and then coarser layers, and the coat thins, as it always has. A warm phone starts lower: three quarters when fair, 45 % when serious, 20 % when critical, at most half in Low Power Mode.

**Tests**: `MaiTests/EffectsTests.swift`, 15 of them. `bench/test.sh` runs them natively in seconds.

## Wiring

It’s all wired up. For the lead:

1. Run XcodeGen, `Mai/UI/Companion/Effects` is new.
2. `DanceSession.shoot(_:)` has no caller any more. `DanceStage` hands the clip its picture directly, because the light belongs in it. Moves can delete the function.

For the Moves agent:

- Every kind of `DanceMoment` works already. For a slide, `place` should travel with the feet, the streak follows it. For a wave it’s the tip, for a clap where the hands or pads meet.
- `CompanionRenderer` needs `Effects/{DanceEffects,TrunkShape,DancerLight,EffectsPicture,EffectsRenderer}.swift`, `DanceSpot.swift`, `BodyPose.swift`, `DanceMove.swift`, `OneEuroFilter.swift` and `DancerReader.swift` now, and the library `Effects/Effects.metal`. That concerns `film` and `moves` in `research/dance/bench/build.sh`. Without that shader Juju still dances, only without light.
- The spin of the person comes from `partner.cue` with the reply `.spin`.

## Only a phone can show

1. **Whether the trails sit on the hands.** `EffectsPicture.Person.mirror` is how old the picture in the mirror is when it reaches the screen. I assumed 50 ms, iOS doesn’t tell. In the simulator the picture isn’t late at all, so the light trails behind there. Wave quickly: light ahead of the hand means the number is too small, light behind it means it’s too large. The clip doesn’t depend on it.
2. **Heat and frame rate** over a whole song, with camera and Vision. `MAI_METER` prints both, and the light counts as frames of its own there.
3. **Real rooms.** Light in a bright room has to cover to show. In a dark one it adds. The switch follows `DanceSession.isDark` over about a second.

## Open ends

- The lower half of a half-folded phone still has the old rings (`DanceLight`). The warm floor of the genre would suit it well. It needs one shared `DanceEffects`, best kept in `DanceSession`.
- Legs hide what’s behind them by a line between the joints, arms don’t. Wide trousers and skirts will show light where cloth is.
- Only the followed person gets light. Friends in the picture don’t.
