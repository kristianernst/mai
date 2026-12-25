# Choosing a world

**24 December: the row is a wheel, and the room isn't on it.** After dancing on their phone, the user wrote that the backgrounds “disappeared after a while” and that it should be “a wheel when swiping so you can never swipe all the way to the right”. One swipe to the right used to end in *My room*, which has no background, and the app remembered that for the next dance. An arm swept across did the same. Now:

- **The worlds sit on a wheel without ends** (`SpaceFlight`, `SpaceWheel`). After the last comes the first, either way, for a finger on the picture, an arm, a finger on the wheel and VoiceOver.
- **The song's own world is in front**, the next best are right beside it on both sides, and what fits least is on the far side (`SpacePicker.wheel`).
- **A finger turns the wheel** and it runs on a little. A tap on a planet goes there. It stays open for 3.5 seconds after that, and for 2 after a swipe on the picture.
- **My room is a button with a house.** Any swipe leads back out of it, into the world they came from. Only this button is remembered (`mai.space.room`). What an earlier swipe left behind in `mai.space.home` is ignored.

Everything below that says “row” is from before that.

**23 December, 20:35: it's in the project.** `DanceView` passes the Director to the stage now, so *Dance with me* lifts off. `SpacePicker.swift` and `SpacePickerTests.swift` are new, so the project needs one run of XcodeGen (Lead).

Most people never choose anything. They tap *Dance with me*, step back, the countdown runs, and at zero they lift off into the world the song wants. The rest is for people who'd like another one.

## What people see

| When | What |
| --- | --- |
| The first time, until zero | “Your room turns into space, and the picture never leaves this iPhone.” Once, and never for somebody who prefers their room |
| At zero | They lift off |
| They arrive | The world's name flies in, stays for two seconds and passes overhead. One name for one world, so rock after rock doesn't repeat it |
| They swipe, anywhere | The world goes along with the finger and can turn around halfway. The row of planets comes up, with a tick for every planet that goes by |
| They tap | The row and the name, without going anywhere |
| They let go | Two seconds later it's all gone |

**The row** has everything at once, however many worlds there are. *My room* is first, then the song's own planet with a note under it, then the others, from the ones that fit the song best to the ones that fit least, smaller and smaller like a solar system. So the next swipe is always the best next idea. Nothing trades places while somebody can see it.

**Follow the song** is a button that only shows after somebody has chosen something else. Flying to the planet with the note does the same, so there's nothing to switch on or off. A chosen world stays for this dance, through every song. Only *My room* is remembered for the next time.

## From three metres away

**Hold one arm out to the side for a moment, then sweep it across, like turning a page.** The right arm brings the next world, the left arm the one before. The row and the name come up as soon as Juju has seen the arm, and the world follows the hand. An arm that comes down again changes nothing.

Everything in the dance either has both arms out, swings, or has a hand above the shoulder. One still arm at shoulder height with the other one down was free. The other arm may be bent, so they can keep dancing. Somebody with one arm gets everywhere too: after the last planet it starts again.

Whoever swipes on the glass reads “Or hold an arm out and sweep it across”, twice at most, and never again once they've done it.

| Measured with the scripted dancer | |
| --- | --- |
| Sweeps found, six people from 1.15 to 1.92 m, standing, seated, one arm | 704 of 704, none the wrong way |
| Seen after the arm starts to move | 0.28 s |
| Taken for a sweep in 594 minutes of everything else, all 14 leads and 7 moves | 0 |
| The row came up for nothing in the same time | 54 times, mostly a sprinkler with one arm, or a statue with an arm out |
| Leads recognised right after a sweep | 240 of 240 |

The app's own Vision found the rendered mannequin in all 1,290 pictures of this routine, and with those joints all five sweeps went where they should. No real person has tried it.

Voice isn't used. Juju doesn't listen during a dance, because the music plays right next to the microphone.

## How it works

Everything is in `Mai/UI/Dance/SpacePicker.swift`, and `DanceView.swift` puts it on the stage.

| Part | What it does |
| --- | --- |
| `SpaceFlight` | Where somebody is between two worlds. Finger, arm and spring can take over from each other at any moment. A long way flies straight there instead of flashing through every world in between |
| `SpaceReach` | Reads the arm from the joints Juju has anyway |
| `SpaceSigns`, `SpaceNames` | Names in perspective, letter by letter. They look for the largest free place: above the head, next to it on a wide screen, or below. Never over a face |
| `SpaceRow`, `Planet` | The row, and a small drawing for each of the 20 worlds. One without a drawing gets a ringed planet in its own colours |
| `SpacePicker` | Puts it together, once a frame |
| `SpaceKin` | How much alike the music of two worlds is. **Add a line here for a new world.** Without one it lands in the middle |
| `DirectedSpace` | Talks to the Director, and sorts the worlds: the song's own, then its styles' votes and `SpaceKin` |
| `SpaceGround` | The lower half of a half-folded Duo |

A world never changes faster than 2.8 times a second, so wild swiping stays under three flashes.

**For everybody:** VoiceOver and Switch Control get one dial, “World, Supernova, follows the song”, with *Follow the song* and *My room* as shortcuts, and the row waits for them. With Reduce Motion names and worlds only fade. The hint and the button grow with the text size, names are as large as fits anyway. All texts are looked up by their English original, names of worlds too, so a Danish table is all that's missing.

## Patches for files that aren't mine

**1. `LeadReader.swift` (Cut-out).** Two sweeps in a row look like one large circle in front of the body, and Juju took off like a helicopter. A real circle has its middle at the shoulder or above, a sweep far below. Every lead is still recognised, and all 48 native dance tests pass with it.

**2. `ScriptedDancer.swift` (Cut-out, debug only).** Teaches the made-up dancer the sweep, and adds the routine `choose` for the simulator (`MAI_DANCE choose`).

Both in one go, from the project's folder: `patch -p1 < research/space/choosing.patch`

**3. `dance-with-me.md` in the verify skill (Lead).** Sub-features to add:

```
- `space-lift-off` turns the room into the song's world at zero, says so once before the first time, and names the world for two seconds.
- `space-choose` swipes to other worlds, on the glass or with an arm held out and swept across. `Follow the song` and `My room` bring back what was.
```

To drive it: swipe left anywhere during the dance and expect the next world, its name, the row and `Follow the song`. The accessibility tree always has `World` with its name. For the arm, set `MAI_DANCE choose` and the film below as `MAI_DANCE_FOOTAGE`.

## Still open

- **The ground below the fold.** `SpaceGround` paints a simple ground in the colours of the world, with the rings of light on it. When the engine has `SpaceStage.floor` (see `APP.md`), put `SpaceLayer(surface: …floor)` behind the rings in `SpaceGround` and take the gradient out.
- **A real person** has to try the arm: loose sleeves, a dark room, a phone on the floor.
- **Names behind the dancer.** They'd look even better between world and dancer, cut out like the clock on the lock screen. That needs one more texture in `Stage.metal`. `SpaceSigns` already has everything else.

