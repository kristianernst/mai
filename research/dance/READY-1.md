# Part one: a real helicopter, a short trunk, and Chirp's pecker

It can ship as it is. It compiles with the rest, and all dance tests and companion checks pass.

## What changed

- **The trunk is short and stubby again.** It's 17 % shorter and a good deal thicker, bends in a tighter curve, and never covers an eye. That's a test now, for every move that uses the trunk.
- **The helicopter is one real move on both stages.** Juju winds up, whirls the trunk eight times, faster and faster, lifts off, hovers and paddles with its feet while the body leans against the swing, then sinks and lands with weight. The old solo is gone.
- **Chirp doesn't fly. It pecks.** The pecker is Chirp's own signature move: it sizes up the floor, pecks twice, drums from one side to the other, strikes a pose with a wink, hops, and gives it one last peck.
- **It comes up everywhere.** On the main stage with live levels it never did before, not once in twelve simulated hours. Now it comes about 16 times an hour in a song full of drops, less in others, and the pace of the main stage is the same as before. In Dance with me it's the first reward for going all out, then it takes turns with the highlight of the genre.
- **A cheer is two star jumps** with puffing headphones, without a trunk. Nobody can take it for a helicopter that won't start.
- **The trunk never snaps** when a move is interrupted. Its direction is handed over along with its reach.

## Files

| File | |
| --- | --- |
| `Mai/UI/Companion/Moves/Signatures.swift`, `Moves/Moments.swift` | new |
| `Mai/UI/Companion/CompanionRig.swift`, `CompanionPartner.swift` | mine |
| `Mai/UI/Companion/Companion.metal` | only `profile` and three numbers in `trunk()` |
| `Mai/UI/Dance/DanceFloor.swift`, `DanceSession.swift` | mine |
| `MaiTests/DanceFloorTests.swift`, `assets/companion/checks/*`, `research/dance/bench/*` | tests and tools |

XcodeGen has to run once for the new folder.

## For the Effects agent

These are the only lines that changed in `Companion.metal`:

```metal
constant float4 profile[] = {
    {0,      0.258, 0.066,  0},
    {0.053,  0.226, 0.018, -0.066},
    {0.064,  0.129, 0.012, -0.110},
    {0.081,  0.025, 0.041, -0.078},
    {0.138,  0,     0.0345, 0}
};
// in trunk()
float u = rz.y/0.258;
float radius = 0.170 + 0.25*(1-reach);
along += lead*(4*(1-2*u)*dr.y/0.258);
```

`CompanionRig.moment` and `heat` are filled in for this part:

- `.takeOff` and `.land` come from the feet themselves, for every move there is. The place is on the floor between the feet, and the strength of a landing tells how high it was. Hops lower than about 5 % of the body don't count.
- `.helicopter` runs from the first full swing to just before the landing. Its place is the hub of the rotor. The tip follows from `scene.trunk`.
- `.stomp` is a peck, ten of them in one pecker, each where the beak hits the floor.
- **A short moment can interrupt a long one.** Take-off and landing last 0.12 s. After that the long one comes back under the number it had, with its age still running.
- `heat` follows both dancers in Dance with me, and the music on the main stage, where it stays low between the rare big moves.

The other kinds follow with the next part.

## One line I need from you

So that every move can be asked for by voice later on, please add this to `CompanionFrame`, next to `trick`:

```swift
/// Which trick that is.
var trickStep = CompanionStep.somersault
```

`CompanionStep.somersault` comes with part two, so add it when that's in. Until then nothing depends on it.
