# Flights between worlds

`Change.metal` turns two finished pictures of a layer into one. Nothing is faded: every pixel belongs to one world, and the border between them moves.

## The passage, `how.z = 0`

**The dancer is the door.** The opening is their own outline, grown larger and rounder with the distance. Arms up make another door than arms down.

| how.x | At 2.6 s | What happens |
| --- | --- | --- |
| 0 – 0.15 | -1.0 s | Stars stretch, then the gas. Space bends around the dancer |
| 0.12 – 0.36 | -0.7 s | The new world shines through along the outline and the door grows. The old world holds its breath: it loses light at its edges and gets deeper in colour |
| 0.36 – 0.40 | -0.1 s | The hang. Hundreds of tiny lights stand still. Behind the door the new world is small, far away and has its own parallax |
| **0.40** | **the beat** | We fly through. Lights and near things rush past first, the sky last |
| 0.56 | +0.4 s | The rim has left the picture. Streaks shrink back into stars |
| 0.50 – 0.80 | +0.3 s | The aura turns: light runs from the feet to the fingertips |
| 1 | +1.6 s | Exactly the new world, nothing left over |

- **The rim is a prism,** not a line. The old world is squeezed and folded along it, the light of both breaks into bands, thick in some places and gone in others. Light from the new world falls over it onto the old one.
- **The streaks change hue.** They start in the light they fly through and turn through its neighbours towards the other world.
- It hangs only on `how.x`, so a swipe can hold it anywhere and turn round.
- Nobody in the picture: a plain round door.

## The others

| how.z | Name | Shows | how.x runs |
| --- | --- | --- | --- |
| 1 | Lift-off | `b` | with the room giving way. The world streams down past us, light climbs the body |
| 3 | Landing | `a` | with the room coming back. The world streams up, the light runs out through the feet |

- Bind the same texture as `a` and `b`. Hold `how.x = 0` before a lift-off and `1` after a landing, or the aura shows in the room.
- `how.w = 1` is for Reduce Motion: the door opens slowly, nothing flies.
- There's no hyperspace any more. A 2 is drawn as a passage.

## Every world into every other one

`passages/pairs.sh` measures all pairs in about 45 seconds on a normal day: too dark, too bright, grey, white, jumps, flashes, red and the light on the face, always compared with the two worlds on their own. It lists the ten worst and draws them in `/tmp/juju-space-pairs/worst.png`. New worlds are found by themselves, ones that don't compile are left out and named.

```sh
research/space/passages/pairs.sh                      # the worlds and the kit in the project
KIT=/tmp/my-kit research/space/passages/pairs.sh DIR  # another Change.metal, other worlds
```

**Last run, 23 December, 20:31, 20 worlds, final file:** 331 of 380 pairs within every limit. 49 go slightly over one:

- 35 change the light on the face by more than 30 % for a moment. Nearly always it gets brighter, because light from the door falls on it. In three pairs it gets darker, most of all Pulsar into Still Rain. These numbers also move with the light in `Stage.metal`.
- 12 are paler for a moment than both worlds, mostly into Fireworks.
- 2 show more strong red, 1 is darker, 1 flashes in slightly more of the picture.

I looked at the ten worst of the run before, and none of them looked broken.

It uses `bench/space.swift`. If the bench changes its functions, `pairs.swift` needs the same change.

## Cost

This Mac, half of 1398x2034, with a very busy GPU: back 0.23 to 0.27 ms at its most expensive moment, so it sits right at the limit of 0.25. The old version read 0.20 to 0.21 with the same tool. Aura 0.05, front up to 0.22. At quality 0.4 back is about 0.23. Not measured on a phone.
