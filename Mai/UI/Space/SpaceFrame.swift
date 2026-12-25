import simd

/// Everything the shaders know about one picture. Field by field what `Frame` in Space.h is.
/// Places are heights of the view with (0, 0) in the middle and y up.
struct SpaceFrame: Sendable {
    /// Width over height, size of a pixel, how dark the room is, quality.
    var view = SIMD4<Float>(0.5625, 1 / 1920, 0.2, 1)
    /// Seconds, seconds since this world appeared, how far we've flown, seed of the song.
    var time = SIMD4<Float>.zero
    /// Phase of the beat, beats, phase of the bar, beats a second.
    var beat = SIMD4<Float>(0, 0, 0, 2)
    /// Bass, middle, treble, loudness.
    var sound = SIMD4<Float>.zero
    /// Energy of the song, how hard both dance, drop, hush.
    var mood = SIMD4<Float>.zero
    /// How much of the room is gone, how far into a change, horizon, floor.
    var veil = SIMD4<Float>(0, 0, -0.10, -0.30)
    /// Where the viewer's eye is, roll, ground.
    var eye = SIMD4<Float>.zero
    var colours = InlineArray<5, SIMD4<Float>>(repeating: .zero)
    /// Middle of the body, height, certainty.
    var dancer = SIMD4<Float>(0, 0, 0.7, 0)
    var head = SIMD4<Float>(0, 9, 0.05, 0)
    var hands = InlineArray<2, SIMD4<Float>>(repeating: SIMD4(0, -9, 0, 0))
    var feet = SIMD4<Float>(-0.05, -0.30, 0.05, -0.30)
    var juju = SIMD4<Float>(0.10, -0.25, 0.24, 0)
    /// Where up to eight hands have been, 16 places each, newest first: place, seconds ago (below 0 for none), speed.
    /// Two hands per person, in the order of heads.
    var trail = InlineArray<128, SIMD4<Float>>(repeating: SIMD4(0, 0, -1, 0))
    /// How many people, how many of their hands are up, how much they move together.
    var people = SIMD4<Float>.zero
    /// Place, radius, certainty.
    var heads = InlineArray<4, SIMD4<Float>>(repeating: SIMD4(0, 9, 0.05, 0))
    /// Their feet, left and right.
    var steps = InlineArray<4, SIMD4<Float>>(repeating: SIMD4(0, -9, 0, -9))
    /// Where hands of two people met, seconds ago (below 0 for never), how hard.
    var touch = SIMD4<Float>(0, 0, -1, 0)
    /// Box around each hand's trail: xy min corner, zw max corner. (1, 1, -1, -1) for none, all 0 for unknown.
    var reach = InlineArray<8, SIMD4<Float>>(repeating: SIMD4(1, 1, -1, -1))

    mutating func wear(_ list: [SIMD3<Float>]) {
        for (i, colour) in list.prefix(5).enumerated() { colours[i] = SIMD4(colour, 1) }
    }

    /// For Reduce Motion: nothing slides, and hands leave nothing behind. The director keeps the music calm.
    mutating func rest() {
        eye = SIMD4(0, 0, 0, eye.w)
        hands[0].z = 0
        hands[1].z = 0
        for i in trail.indices {
            if touch.z >= 0 && i.isMultiple(of: 16) { trail[i].w = 0 } else { trail[i].z = -1 }
        }
        for i in reach.indices { reach[i] = SIMD4(1, 1, -1, -1) }
        // Hands that are held glow, but nothing bursts.
        if touch.z >= 0 { touch.z += 1.5 }
    }
}

/// One picture of the stage: one world, or two while one turns into the other.
struct SpaceShot: Sendable {
    var scenes = [(world: SpaceWorld, frame: SpaceFrame)]()
    var flight = SpaceDirector.Flight.passage
    /// How far that flight has come, 0 to 1.
    var through: Float = 0
    /// Where feet have landed, from SpaceSteps.
    var steps = [SIMD4<Float>]()
    /// Nobody has been cut out, so only their joints say where a person is.
    var isRough = false
    /// Reduce Motion: worlds open slowly without a flight, and nobody leaves echoes.
    var isGentle = false

    /// What everything else is drawn with. The light on the dancer turns while the next world opens around them.
    var frame: SpaceFrame {
        guard var a = scenes.first?.frame else { return SpaceFrame() }
        guard let b = scenes.dropFirst().first?.frame else { return a }
        let x = min(1, max(0, (through - 0.38) / 0.37)), k = x * x * (3 - 2 * x)
        for i in 0..<5 { a.colours[i] = SIMD4(SpaceColour.blend(a.colours[i].rgb, b.colours[i].rgb, k), 1) }
        a.eye.w = through > 0.4 ? b.eye.w : a.eye.w
        return a
    }

    /// How bright the copies of the dancer are, 0 for none.
    var echoes: Float {
        guard !isRough, !isGentle, let first = scenes.first?.world.echoes else { return 0 }
        guard let next = scenes.dropFirst().first?.world.echoes else { return first }
        return first + (next - first) * through
    }

    /// On its way from one world to the next, or in or out of the room.
    var isChanging: Bool { scenes.count > 1 || flight != .passage || frame.veil.x < 1 }

    /// Below this the picture is the camera's own, to the pixel. It takes over so early that nobody sees it.
    var opening: Float { let k = min(1, max(0, frame.veil.x / 0.08)); return k * k * (3 - 2 * k) }
}

/// Colours that meet without turning grey on the way, in Oklab. The same as `blend` in Space.h.
enum SpaceColour {
    private static let toCones = simd_float3x3(rows: [SIMD3(0.4122214708, 0.5363325363, 0.0514459929), SIMD3(0.2119034982, 0.6806995451, 0.1073969566), SIMD3(0.0883024619, 0.2817188376, 0.6299787005)])
    private static let toLab = simd_float3x3(rows: [SIMD3(0.2104542553, 0.7936177850, -0.0040720468), SIMD3(1.9779984951, -2.4285922050, 0.4505937099), SIMD3(0.0259040371, 0.7827717662, -0.8086757660)])
    private static let fromCones = toCones.inverse, fromLab = toLab.inverse

    static func blend(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
        func lab(_ c: SIMD3<Float>) -> SIMD3<Float> {
            let cones = toCones * c
            return toLab * SIMD3(cbrt(cones.x), cbrt(cones.y), cbrt(cones.z))
        }
        guard t > 0 else { return a }
        guard t < 1 else { return b }
        let cones = fromLab * simd_mix(lab(a), lab(b), SIMD3(repeating: t))
        return simd_max(fromCones * (cones * cones * cones), .zero)
    }
}

private extension SIMD4<Float> { var rgb: SIMD3<Float> { SIMD3(x, y, z) } }
