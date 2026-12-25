# Stardust

**The picture:** one great galaxy. Its heart stands high on one side, and one arm sweeps down behind the dancer. Coloured dust towers over the arms, and the dancer stands on a small floor of stars.

## Colours: this song's sky

| Colour of the cover | Its place |
| --- | --- |
| `body` | The dust that towers over the arms |
| `accent` | The arms |
| `glow` | The heart. Its light turns into the dust's colour and then the arms' on the way out |
| neighbours, 35 degrees to both sides | Edges of the arms, clouds where stars are born, thin edges of the dust |
| the opposite | Young stars, a dying star every four bars, a shimmer on the dark side of the body |

Stars go from blue to amber. Dim yellow leans to orange (`kin()`), because dim yellow is mud. Warm covers get a cool night. The world doesn't turn the key itself, the Director does. Only the wave carries a new one along.

## What answers what

| | |
| --- | --- |
| Beat | A swell of light leaves the heart and runs out along the arms for two beats. A ring runs over the floor: gold, far and from both feet on the one, then small, left and right in turn, each in its own hue. Stars under a foot are pushed aside. The galaxy leans a little |
| Bar | Each cloud of young stars glows on its own beat |
| Four bars | A star dies in the arms. The arms have visibly moved, the middle turns three times as fast |
| Held breath | Arms, dust and stars go dim, the heart stays |
| Eight bars | A small galaxy passes close by for three seconds |
| Drop | The core flares. A golden ring of stars is thrown out, slows down and pulls all the hues behind it. New light arrives with the wave, it isn't switched on. The arms stay in a new key |
| Hands | They wake grains of light that change their hue and go out after 1.2 s, everybody's in a hue of their own |
| Up to four people | One floor for all, rings from everybody's feet, dust from everybody's shoulders, no bright light close to any face |
| Seed | Five kinds: with a bar, plain, with a ring, with a small second galaxy, with three arms. Also the side, how tightly it's wound, and where it starts |

## For the Director: three colours of the cover instead of two

`SpaceTint.paint` turns my own palette today. A red cover then gets blue arms, and a black and white one gets a blue and orange sky, so nobody recognises them. This version gives the arms, the dust and the heart a colour of the cover each. `stardust-covers.png` shows today's version above and this one below. I tried it with ten covers of my own, outside the app.

Replace `paint` in `Mai/UI/Space/SpaceTint.swift` with:

```swift
    /// The cover itself, in the light of Stardust. Up to three of its colours, each with its own place: the arms, the dust and the heart.
    /// The world adds their neighbours and one opposite by itself.
    private func paint(_ own: [SIMD3<Float>], _ first: Dot) -> [SIMD3<Float>] {
        // Black and white stays black and white, with the breath of a pearl.
        guard Self.chroma(first.lab) > 0.03 else { return own.map { Self.turned($0, by: 0, chroma: 0.12) } }
        var hues = [first.lab]
        for dot in dots.dropFirst().sorted(by: { $0.share * Self.chroma($0.lab) > $1.share * Self.chroma($1.lab) }) where hues.count < 3 {
            if dot.share > 0.03, Self.chroma(dot.lab) > max(0.04, 0.4 * Self.chroma(first.lab)), hues.allSatisfy({ abs(Self.way($0, dot.lab)) > 0.45 }) { hues.append(dot.lab) }
        }
        // The lighter one of the first two is the light in the arms. Dark yellow dust would be mud.
        if hues.count > 1, hues[1].x > hues[0].x { hues.swapAt(0, 1) }
        let arms = hues[0], angle = atan2(arms.z, arms.y), isGreen = angle > 1.9
        let dust = hues.count > 1 ? hues[1] : Self.turned(arms, by: isGreen ? 0.55 : -0.55), heart = hues.count > 2 ? hues[2] : Self.turned(arms, by: angle > 1.1 ? -0.45 : 0.45)
        func part(_ lab: SIMD3<Float>, _ light: ClosedRange<Float>, _ most: Float) -> SIMD3<Float> {
            let size = max(0.001, Self.chroma(lab))
            return Self.turned(SIMD3(min(light.upperBound, max(light.lowerBound, lab.x)), lab.y, lab.z), by: 0, chroma: min(most, size * 1.1) / size)
        }
        return [part(dust, own[0].x ... own[0].x, 0.04), part(dust, 0.45 ... 0.58, 0.18), part(arms, 0.64 ... 0.84, 0.20), part(heart, 0.84 ... 0.90, 0.11), part(heart, own[4].x ... own[4].x, 0.03)]
    }
```

and the line that calls it with:

```swift
        if wholly { return paint(own, first) }
```

## Good to know

- `// ground: none`, because it has its own floor. `// echoes: 0`, because ghosts in front of the clouds only looked murky.
- `mood.z` has to fall evenly from 1 to 0 over eight beats, the wave reads its place from it.
- Quality below 0.7 scales every layer cleanly (~66–72%): single-plane translucent hydrogen gas, fewer palette Oklab conversions, single-layer floor stars, simplified aura/glints, and 3 lens-pass stars instead of 5.

## Polish & verification (23 December)

- **Translucent rose hydrogen clouds:** Replaced opaque high-contrast dust cliffs with airy volumetric rose hydrogen emission (`nebula()`), a soft ionized rim on the young-star side, and delicate dark foreground dust wisps at a third of the old contrast, staying cover-honest across green, warm, and monochrome covers.
- **Arm framing & quiet dark spaces:** Tightened outer spiral coherence so the blue web crowds along the sweeping galaxy arm, opening two large quiet dark starry spaces — one organic calm pocket directly behind every dancer's face and a wide quiet cosmic bay on the outer right and behind Juju — while preserving the gold dust running along the sweeping arm at 7.4 s.
- **Smooth galaxy heart:** Replaced the discontinuous inner-lane wrap with a smooth periodic lane and analytic mip level, removing pixel stepping at full 1080x1920.
- **Three-hue wave shimmer:** Arm stars now shimmer and walk through three cover-honest hues (liquid gold → radiant rose → electric aqua) as the golden drop wave passes.
- **Checks (`check.sh --again stardust`):** All 5 `ok`, 0 STOPs, 0 LOOKs — Flashes `ok (1/s, 54%)`, Faces `ok (83–130% light, colour 7)`, Speed `ok (80% · 0.96 thinner · half)`, Flaws `ok (none)`, Stillness `ok (rest 8%, silent 76%)`.

## Cost

At 1398x2034 on this Mac (`cost.json`):
- `back`: 0.265 ms usual, 0.282 ms drop (80% of 0.350 limit), 0.357 ms with 4 people (down from 0.582 ms via tight register-reused AABB early-out), 0.204 ms at q0.4 (72%).
- `aura`: 0.068 ms usual, 0.069 ms drop, 0.097 ms with 4 people, 0.047 ms at q0.4 (68%).
- `front`: 0.034 ms usual, 0.035 ms drop, 0.035 ms with 4 people, 0.023 ms at q0.4 (66%).
- Whole frame: 0.96 ms full, 0.67 ms thinned.

## Still to improve

- Verify on physical iPhone hardware and across world-to-world transitions.
