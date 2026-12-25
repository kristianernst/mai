# Stereo and Chirp

[Six Blender studies in daylight and at night](sound/concepts.png), from left to right, show Stereo, Skip, Quaver, Chirp, Nova and Hush. The app resources contain only Stereo and Chirp. The earlier instrument studies in `friends/` are separate.

Stereo’s crown forms a lowercase **m** in one continuous curve. Both characters shift their weight onto a planted foot before the other toe leaves the floor. Stereo’s pads and Chirp’s crest follow the head with a short delay.

During playback the characters usually stay in a relaxed groove. A rare solo turns Stereo sky blue. A small trunk forms, lengthens and makes four full revolutions before tucking back into the cheek. Chirp unfolds its wings and does a two-step. A change of state lets the trunk coast and retract.

Listening raises a pair of soft ears that tilt with voice level. Short thoughts show facial dots. A longer thought rounds the body into a puff and the pads or feet into two bouncing beads. These become a five-part waveform as Juju speaks. Its centre responds first, followed by two delayed pairs of bars. A love reaction starts with heart eyes, then curls the entire character into a heart with smiling eyes and a double pulse. Worry ruffles the coat. Pause settles the body into a sleeping pose. Reduce Motion keeps the still pose and face changes.

## App integration

The Juju target already includes the Companion Swift and Metal sources, `stereo.pack`, `chirp.pack` and `emblems.pack`. The original [integration patch](connect.patch) is for reference only.

- `MaiApp` calls `CompanionBody.prepare()` once to load the models and pipelines off the main thread.
- `MaiCompanionView` owns the timeline, gestures and accessibility. It passes the current motion and pose to `CompanionBody`, which renders the character and contact shadow onto a transparent surface.
- `MainStageView` applies `.companionMusic(style:request:selected:trackID:meter:)` to `MaiCompanionView`. Pass `selected: orchestrator.direction?.style != nil` so an inferred artist style can guide the dance without announcing a new theme. Only an explicit hip hop choice uses the listener’s request to distinguish rap. The track ID is hashed in memory to vary the timing across tracks. Pass the existing audio director for optional playback levels. No request or track ID is saved in the look.
- `CompanionPortrait` and `CompanionChoices` in Profile show and change the look. They and `MaiCompanionView` use `@AppStorage("mai.companion")`. Missing or unknown fields fall back individually. The default is Stereo with pink pads.

## Playback

A newly chosen musical family gets one 2.6-second introduction. Juju looks up as a miniature rises and turns, and for a second and a half its aura wraps around the whole character. A change within the same family, pausing, a solo or the next track leaves the stage clear. If a change arrives during speech or a turn, the latest choice waits until Juju can land. Interrupting a reveal retires the emblem and its aura together over 220 ms, still in motion. A character mounted during playback skips the introduction.

| Style | Emblem | Aura | Familiar step | Highlight |
| --- | --- | --- | --- | --- |
| Hip hop | Boombox | Bass drawn in speaker mesh, with rings rolling over the floor | Scratch and crossfader cuts | Backspin |
| Rap, trap, drill | Microphone | A voice print around the body, two follow spots | Body wave | Backspin |
| Pop, disco | Mirror ball | Beams, and dots of light that cross the wall, floor and coat | Four backward slides | Spin jump |
| Jazz, blues, bossa nova | Saxophone | Coiling blue smoke and gold dust | Charleston | Pirouette |
| Classical, opera, piano | Lyre | A golden stave with notes that draws itself | Box waltz and bow | Pirouette |
| Electronic, house, techno | Lightning bolt | Lightning that leaps, forks and crawls | Robot | Spin jump |
| Rock, punk, metal | Flaming skull in headphones | Fire on the skull and around Juju, embers | Body wave | Stage dive |
| Ambient, lo-fi, trip hop | Crescent moon and planet | Aurora and star dust | Body wave | Floating turn |
| Soul, R&B, funk | Winged heart | Wings of light, loose feathers | Body wave | Four backward slides |
| Folk, acoustic, country | Acoustic guitar | A meadow at dusk with fireflies | Jig | Spin jump |
| Reggae, salsa, Afrobeats | Maracas | A carved sun rising in the heat, seeds and paper | Samba | Spin jump |
| Unrecognized or missing style | None | None | Body wave | Spin jump |

`CompanionFrame.swift` matches whole words in style names. `CompanionChoreography` in `CompanionRig.swift` advances the weight shift at 73.5% of the energy-driven animation clock, easing down to 61% for classical and ambient. That clock is independent of the recording’s actual BPM. The first familiar step waits 12–21 seconds of active groove. Later steps leave 15–27 seconds for the groove in between. Phrasing starts on a change of support. The style, direction and cycle count stay fixed through a move.

When `AudioDirector.visualizerLevels` is available, a rise in bass and overall power after a quieter passage can trigger a highlight. A missing meter bin gets a 120 ms grace period. A silent meter holds the familiar step. Without levels, the groove draws its energy from the current vibe. An occasional highlight or solo can arrive after 68–107 seconds of unmetered groove, then 81–142 seconds apart. Classical and ambient skip these timed surprises. A love reaction during playback can earn a solo after the heart folds away. Highlights and solos share a 55–81 second cooldown that persists across track changes and pauses.

`DancePose` drives a common root, torso and three local toe transforms. On a pause or voice interruption the rig brakes along the current path for 58 ms and settles toward the next pose along the shortest rotational arc. Resuming brings back the basic step before a new phrase is eligible. Reduce Motion skips the routines, props and emblems.

### Emblems and auras

`emblems/workshop.py` models the eleven miniatures. The exporter bakes ambient occlusion per vertex. `emblems.pack` holds the meshes in one indexed buffer, followed by one 256-pixel tile with four kinds of tileable noise. If the file is absent the character can still perform. Surfaces under 96 pixels omit the reveal.

An aura has up to three parts, all in `Aura.metal`.

- **Field.** One fragment function per genre paints fire, smoke, aurora or haze at half the size of the surface, or in full on a small one, with a layer behind Juju and one in front. Colours are premultiplied, ready for display and dithered. Everything fades or cools before the edge of the surface.
- **Strands.** Lightning, the stave, the bass rings, grass and firefly trails are ribbons along a path in 3D. Each is drawn twice, the far half before the coat and the near half after it. Their glow goes into the field as a chain of capsules where the brightest wins, so no joint shows. Lightning consists of that chain alone.
- **Motes.** Embers, feathers, notes, the voice print and the rays of the sun are single quads placed by the vertex shader. Nothing is stored between frames, so a dropped frame or an interruption can't upset them.

The field is also the lamp. Its smaller mip levels are blurred light, and `glow` in `Companion.h` lets every fibre look a little way out along its normal. Fire on the left lights the left side. The miniature's metal mirrors the same picture. The coat uses a second pair of pipelines for this, so an aura costs nothing while none is out. `AuraField` holds the two pictures and exists only during a reveal.

`ThemeReveal` in `CompanionRig.swift` sets the timing: `amount` for the miniature and `wrap` for the aura, which starts after the emblem has landed and lets go first. The camera pulls back 17% while the aura needs the room. The counts of strands and motes are in `CompanionRenderer.auras`.

To look at one without the app, use `emblems/film.sh`. It renders the real rig, renderer and shaders on a Mac.

```sh
assets/companion/emblems/film.sh sheet out.png 1000 6 cd,sl 0.8,1.3
assets/companion/emblems/film.sh audit 128 sl,cd
assets/companion/emblems/film.sh cost 1236 sl
```

The arguments of `sheet` are the file, pixels, genres (`all` or numbers from `CompanionGenre`), casts (`s` or `c` for the character, `l` or `d` for light or dark) and seconds. `audit` plays whole and interrupted reveals and reports the largest change between two frames, anything brighter than its alpha and anything at the edge of the surface. `cost` measures frames with and without the aura in turns.

Extra GPU time with the aura fully out, in milliseconds on an M2 Ultra. The first column is the median of three rounds, the second a single round. A frame without one takes about 0.8 ms, before and after this change. The Mac was busy with other work and single readings varied by 0.2 ms or more, so compare the size, not the order. An iPhone's GPU is several times slower. Measure there before adding more.

| Aura | 1236 px | 1500 px |
| --- | --- | --- |
| Folk | 0.37 | 0.45 |
| Rap | 0.30 | 0.32 |
| Ambient | 0.28 | 0.29 |
| Rock | 0.26 | 0.45 |
| Jazz | 0.25 | 0.38 |
| Classical | 0.18 | 0.35 |
| Pop | 0.17 | 0.28 |
| Hip hop | 0.16 | 0.14 |
| Reggae and Latin | 0.15 | 0.42 |
| Soul | 0.13 | 0.14 |
| Electronic | 0.11 | 0.35 |

If a phone struggles, lower the size of `AuraField` first. The large flashes of the lightning stay below three a second because faster ones can trigger seizures. Keep it that way.

### Light of the dance

Every big move leaves something behind: rings and dust where feet land, ribbons around a spin, a streak under a slide, confetti for a cheer, one wave for a drop. The helicopter drives a wheel of light that turns behind the dancer in step with the tip of the trunk. All of it lives in `Mai/UI/Companion/Effects`.

- **`DanceEffects`** reads `CompanionRig.moment` and `heat` and remembers the last nine moments as traces. Nothing else is stored. `Effects.metal` works out every particle from the age of its trace, so a dropped frame or an interruption can't upset them, and a freeze only has to stop the clock. `.alone` is the main stage, where only rare big moves count. `.together` is Dance with me.
- **`DancerLight`** is the person's share. It follows the joints of the last half second and finds landings, claps and raised arms. `HandTrail` works out where a hand is in the very picture on screen, a little ahead of the last joints.
- **`EffectsPicture`** holds everything there is to draw in one frame. `EffectsRenderer` draws it in two layers, behind Juju and in front, for the screen (`EffectsCanvas`) and the clip (`DanceFilm`) alike. The clip waits a tenth of a second for the joints of each picture. On the main stage both go into Juju's own surface.
- **`TrunkShape`** asks the shader once, at loading, where the tip of the trunk ends up for every reach. Nothing here knows how long the trunk is.
- **Each genre has a material** for what flies (`material`), what a ring is made of (`stroke`), the floor as it heats up (`warm`) and ribbons (`cloth`).

Three rules hold for every change. Light never lies on a face: `clear` in the shader keeps both free. Big light comes back at most every 0.42 seconds, whoever causes it, and fast patterns blur instead of blinking. Reduce Motion gets a soft glow and nothing that moves. `research/effects/bench/party.swift` measures all three, see `research/effects/HANDOVER.md`.

`Turntable` builds the deck once when loading. `Companion.metal` draws the hands, platter and console in one indexed draw. The scratch hand and record label use the same angular displacement while in contact. The fader follows the other hand.

## Rebuild

All geometry, lights, materials and fibre samples are original. Blender 5.3 includes the Python dependencies. Run from the repository root with the window closed.

```sh
/opt/homebrew/bin/blender -t 6 --background --factory-startup --python-exit-code 1 --python assets/companion/sound/bake.py
/opt/homebrew/bin/blender -t 3 --background --factory-startup --python-exit-code 1 --python assets/companion/emblems/export.py -- "$PWD/Mai/Resources/Companion/emblems.pack"
```

This writes three editable Blender scenes next to their scripts and three binary assets in `Mai/Resources/Companion`. To verify without replacing them, use a temporary directory.

```sh
out=$(mktemp -d)
/opt/homebrew/bin/blender -t 6 --background --factory-startup --python-exit-code 1 --python assets/companion/sound/bake.py -- "$out" --mesh-only
/opt/homebrew/bin/blender -t 3 --background --factory-startup --python-exit-code 1 --python assets/companion/emblems/export.py -- "$out/emblems.pack" --mesh-only
diff -qr "$out" Mai/Resources/Companion
assets/companion/checks/check.sh
```

Run the following command twice, once with `light` and once with `dark`, for the six concept renders. To render just the finalists append `stereo chirp`.

```sh
/opt/homebrew/bin/blender -t 6 --background --factory-startup --python-exit-code 1 --python assets/companion/sound/studies.py -- "$out" 384 12 64000 light
```

## Model and renderer

- `sound/studies.py` defines the silhouettes. `sound/sculpt.py` turns their distance fields into quads and distributes short fibres. `kit.py` supplies the common lighting and modelling tools.
- `sound/bake.py` exports a little-endian MAI4 header followed by three UInt32 counts for vertices, indices and roots. Vertices then roots each use two half4 values, position with baked lighting and normal with a material ID for mesh vertices or a sideways tilt for fibres. UInt16 triangle indices follow. Mesh coordinates use Y up and +Z towards the viewer. In `stereo.blend`, move the `Body` object's `Trunk` shape key from 0 to 1 to inspect the profile. A Geometry Nodes modifier moves the coat with the shape key using a weight on each curve. This shape key represents the short pose. The Metal renderer applies the same falloff to the body and fibre roots, then sweeps the extended trunk around a curved centreline for the helicopter. The section profile and its derivatives in `Companion.metal` control that bend. The rig integrates a speed ramp over a fixed number of musical cycles so changes of tempo preserve the turn count.
- `CompanionRig.swift` maps the spring values onto the surface and five facial marks. `Companion.metal` shades the coat, rounded pads, bill and feet. The runtime projects the marks onto the 3D surface so they can slide continuously between eyes, dots, speech and hearts. The eye shader uses the distance to the edge of each mark to simulate a domed surface, a soft reflection and a shadow at the socket. The Blender stills use beads for eyes.
- Each model stores 260,000 short fibres in shuffled order. `groom` in `sound/studies.py` combs neighbouring fibres into little tufts. The Blender curves and Metal triangles share their roots and comb direction. At export, `pile_light` samples the density of neighbouring fibres along the light path and packs the result into the existing lighting channel. At runtime, tapered tips catch the light as the character turns. Metal also trims the coat around facial expressions, pads and feet. The renderer draws fewer fibres as the surface gets smaller or the GPU budget tightens. Previews at 120 pixels or below use only the solid mesh.
- `checks/check.sh` exercises saved choices, planted feet, turn counts at 30, 60 and 120 Hz under tempo changes and skipped frames, interrupted thoughts, theme changes and interruptions, artist inference, the voice response, two heartbeats, toe contact, grip on the record, fast playback interruptions and the still pose for both characters with the real Swift motion types on macOS. It also simulates an hour across all musical styles per frame rate, plus sustained rises, short peaks, silence and track changes. Simulator timing and host GPU samples do not predict a physical phone's thermal or frame budget.
