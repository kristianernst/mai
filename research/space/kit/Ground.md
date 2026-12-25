# Ground: what they stand on

`Ground.metal` draws a floor in true perspective, from the horizon (`f.veil.z`) to the lens. It ends softly somewhere in space. A world picks one with a line at the top:

| Line | What it is | At the drop | Goes well with |
| --- | --- | --- | --- |
| `// ground: glass` | Dark, polished. The world, the dancer and Juju mirrored in it, hairline scratches in the light, a thin film of colour at a flat angle | Cracks run out from the feet, glow, and mend themselves. Different in every song (`time.w`) | Supernova, Velvet, Mirrorball, Orrery |
| `// ground: water` | A skin of liquid. Long calm waves near us, light that dances around the feet | A round veil of water that sinks back into one soft wave | Aurora, Midnight Ring, Eclipse |
| `// ground: dust` | Moon dust with craters, single grains that glitter, footprints of light | A ring of coloured dust | Fireworks, Midnight Ring |
| `// ground: grid` | Thin lines whose hue changes with the distance, sparks that run along them | An equaliser stands up and runs outwards | Pulsar |
| `// ground: none` | Nothing. For worlds with their own floor | | Campfire, Retro Sun, Twin Suns, Snow Globe |

Every floor also mirrors the lights above it, has contact shadows that tighten as a foot lands, and sends out a ring like a soap film from every step of everybody. Where two rings cross, they pass through each other and light up. A few grains go on glowing where the ring has been. While the song holds its breath, the light draws in around the feet. In a jump the reflection moves away. If the feet aren't in the picture, there's just the floor.

## Three functions

- **`ground_crowd`** is the one to use from now on, for one to four people. A small kernel, `ground_ready`, runs before it with a single thread and works out everything that's the same for the whole picture: everybody's soles, every ring with its colour, the cracks. That's what makes the drop cheaper, and why more people hardly cost more.
- **`ground_live`** works exactly as before, with six steps in buffer 1, so nothing breaks today. It knows the real steps of the first dancer and guesses the others. It's slower and goes away when nobody uses it.
- **`ground`** from `APP.md` needs nothing else and guesses everything.

Without Juju's picture there's no reflection of Juju, instead of a grey blob.

| `ground_ready`, one thread, once for each world | What |
| --- | --- |
| buffer 0 | `Frame` of that world, with its `eye.w` and colours |
| buffer 1 | 14 `float4`, `steps.all` from below |
| buffer 2 | 4096 bytes, private, one for each of two worlds |
| texture 0 | the outline |

| `ground_crowd` | What |
| --- | --- |
| buffer 0, textures 0 to 4 | the same as `ground` |
| buffer 1 | the 4096 bytes |
| texture 5 | the aura of the same world, so draw the aura before the ground |
| texture 6 | Juju, the same picture as for `finish` |
| texture 7 | `wide` of the stage, one picture old |

People and their feet come from `f.people.x`, `f.steps` and `f.heads[i].w`.

## For the engine, the cut-out and the bench

`Steps` follows everybody's feet. It's a `struct` now, and `see` wants a list: the left and the right foot of everybody, nil for somebody whose feet aren't in the picture. The order has to be the one of `f.steps`, and the first is the dancer Juju dances with.

```swift
/// Where the floor is under everybody, and where feet came down. A floor only follows feet that stand still, so a jump leaves it alone.
/// People are told apart by their place in the list, nothing else. `all` is what `ground_ready` wants.
struct Steps {
    private struct Walker { var floor: Float?, was: [SIMD2<Float>] = [], fall: [Float] = [0, 0], still: [Float] = [0, 0], up: [Float] = [0, 0] }
    private var walkers = [Walker](repeating: Walker(), count: 4), falls = [SIMD4<Float>](), drop = SIMD4<Float>.zero, beat = 0.0

    /// The floor under the first dancer, for `f.veil.w`. Nil as long as nobody's feet were seen.
    var floor: Float? { walkers[0].floor }
    var all: [SIMD4<Float>] {
        let floors = walkers.map { $0.floor ?? 0 }
        return [SIMD4(floors[0], floors[1], floors[2], floors[3]), drop] + falls + [SIMD4<Float>](repeating: .zero, count: 12 - falls.count)
    }

    /// `people` holds the left and the right foot of everybody in the picture, nil for somebody whose feet aren't in it.
    mutating func see(_ people: [[SIMD2<Float>]?], dt: Float, beats: Double, dance: Float, drop dropping: Float) {
        let count = min(4, people.count), now = beats.rounded(.down), most = count < 2 ? 5 : min(12, count * 4)
        for i in falls.indices { falls[i].z += dt }
        falls.removeAll { $0.z > 5 }
        drop.z += dt
        for who in 0..<4 {
            guard who < count, let feet = people[who] else { walkers[who] = Walker(floor: who < count ? walkers[who].floor : nil); continue }
            var w = walkers[who]; let low = min(feet[0].y, feet[1].y) - 0.02
            defer { w.was = feet; walkers[who] = w }
            guard w.was.count == 2, var floor = w.floor else { w.floor = low; continue }
            let speed = (0..<2).map { (feet[$0] - w.was[$0]) / max(dt, 0.001) }
            for i in 0..<2 { w.still[i] = simd_length(speed[i]) < 0.06 ? w.still[i] + dt : 0; w.fall[i] = min(w.fall[i], speed[i].y) }
            if low < floor { floor += (low - floor) * (1 - exp(-dt * 24)) } else if min(w.still[0], w.still[1]) > 0.12 { floor += (low - floor) * (1 - exp(-dt * 7)) }
            var landed = false
            for i in 0..<2 {
                let lift = feet[i].y - 0.02 - floor
                w.up[i] = max(w.up[i], lift)
                guard w.up[i] > 0.010, lift < 0.007, speed[i].y > -0.25 else { continue }
                add(SIMD2(feet[i].x, floor), min(1, 0.35 + w.up[i] * 9 - w.fall[i] * 0.25), left: i == 0, most); (w.up[i], w.fall[i], landed) = (0, 0, true)
            }
            // Nobody steps on every beat, but everybody shifts their weight. The second person starts with the other foot.
            let i = (Int(now) + who) & 1
            if now != beat, !landed, dance > 0.05, feet[i].y - 0.02 - floor < 0.02, !falls.contains(where: { $0.z < 0.18 && abs($0.x - feet[i].x) < 0.08 }) {
                add(SIMD2(feet[i].x, floor), 0.12 + 0.38 * dance, left: i == 0, most)
            }
            w.floor = floor
        }
        if dropping > 0, drop.w == 0, count > 0, let feet = people[0], let floor { drop = SIMD4((feet[0].x + feet[1].x) / 2, floor, 0, 2) }
        if dropping <= 0 { drop = .zero }
        beat = now
    }
    private mutating func add(_ at: SIMD2<Float>, _ hard: Float, left: Bool, _ most: Int) {
        falls.insert(SIMD4(at.x, at.y, 0, left ? -hard : hard), at: 0)
        if falls.count > most { falls.removeLast(falls.count - most) }
    }
}
```

In `bench/space.swift`:

```swift
steps.see(bodies(shotNow, room).map { [SIMD2($0[8].x, $0[8].y), SIMD2($0[14].x, $0[14].y)] }, dt: eye.step, beats: beats, dance: s.dance * (1 - s.hush), drop: s.drop)
f.veil.w = steps.floor!
```

```swift
let readyKernel = kernel("ground_ready"), readies = (0..<2).map { _ in device.makeBuffer(length: 4096, options: .storageModePrivate)! }
func ready(_ c: any MTLCommandBuffer, _ f: SpaceFrame, _ feet: [SIMD4<Float>], _ i: Int) {
    let k = c.makeComputeCommandEncoder()!; var f = f
    k.setComputePipelineState(readyKernel); k.setTexture(outline, index: 0)
    k.setBytes(&f, length: MemoryLayout<SpaceFrame>.stride, index: 0); k.setBytes(feet, length: 16 * feet.count, index: 1); k.setBuffer(readies[i], offset: 0, index: 2)
    let one = MTLSize(width: 1, height: 1, depth: 1); k.dispatchThreads(one, threadsPerThreadgroup: one); k.endEncoding()
}
```

Then, for every world, `ready(c, dressed(i), steps.all, i)` before the ground, `extra("ground_crowd")` instead of `ground_live`, and `readies[i]` as buffer 1 instead of the steps.

## What it costs

At 1398 x 2034 on this Mac, scaled to a stage of 0.35 ms because others were rendering too. Expect it to be off by a tenth or two.

| | Playing | At the drop, about two seconds | Quality 0.4 |
| --- | --- | --- | --- |
| glass | 0.10 ms | 0.18 | 0.09 |
| water | 0.12 | 0.16 | 0.10 |
| dust | 0.12 | 0.15 | 0.10 |
| grid | 0.11 | 0.14 | 0.09 |

The limit is 0.12, so the drop is above it. On a hot phone the smaller picture that the engine draws helps more than quality does.

## Good to know when you change it

- `project()` goes from the view to the floor. The place under the dancer never moves, whatever the eye does. That's why feet don't slide.
- For two seconds after a drop everything small rests (`s.rests`): glitter, afterglow, scratches, footprints, older rings. The cracks and the splash get that time.
- `tone()` is a cheap cousin of `shades()`. `shades()` several times a pixel tripled the cost of the floor.
- The joints end at the ankle. The end of the sole comes from the outline, for each foot.
- A foot that's a little higher may just be further back, so its reflection only lets go above about 0.015 of the height.
