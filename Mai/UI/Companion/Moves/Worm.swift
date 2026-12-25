import simd

/// The wave that runs through somebody who lies on their belly, from the chest to the shoes.
struct Wave {
    private let build: Spine.Build
    /// How it lies there without a wave, and how far along its new length each place is.
    private let lying: Spine, along: Spine.Row
    /// How far it has come at every moment of one wave.
    private var way = [Float]()
    var stride: Float { way.last! }
    /// The middle of everything it covers in three waves.
    private(set) var middle: Float = 0
    /// The moment in a wave when the weight falls from the shoes onto the chest. That's what you hear.
    private(set) var slap: Float = 0

    static let stereo = Wave(bird: false), chirp = Wave(bird: true)
    /// Where the chest is, and how much of a wave fits into the body.
    private static let chest: Float = 0.70, waves: Float = 0.78

    private init(bird: Bool) {
        build = Spine.Build(bird: bird)
        let build = build
        func row(_ value: (Float) -> Float) -> Spine.Row { Spine.Row((0..<16).map { value(Float($0) / 15) }) }
        func to(_ a: Float, _ b: Float, _ u: Float, _ from: Float, _ until: Float) -> Float { a + (b - a) * DancePose.ramp(u, from, until) }
        var s = Spine()
        let size: Float = bird ? 0.72 : 0.69
        // Chirp keeps the end with the tail feather as it is and gets longer in front of it.
        s.long = bird ? row { log(to(to(0.72, 4.7, $0, 0.28, 0.55), size, $0, 0.66, 1.0)) } : row { log(to(to(0.80, 7.0, $0, 0.06, 0.30), size, $0, 0.42, 0.72)) }
        var length = [Float](repeating: 0, count: 16)
        for i in 1..<16 { length[i] = length[i - 1] + (exp(s.long[i - 1]) + exp(s.long[i])) / 2 }
        along = Spine.Row(length.map { $0 / length[15] })
        let along = along
        // As thick as we want it there, whatever it was.
        for i in 0..<16 {
            let v = along[i], own = build.girth(max(bird ? 0.20 : 0.07, build.bends * Float(i) / 15)), end = build.girth(build.bends) * size
            s.deep[i] = log((0.165 + 0.03 * v + (end.y - 0.195) * DancePose.ramp(v, 0.50, 1)) / own.y)
            s.wide[i] = log((0.23 + 0.02 * v + (end.x - 0.25) * DancePose.ramp(v, 0.50, 1)) / own.x)
        }
        (s.head, s.down, s.weight) = (log(size), 1, 0.03)
        lying = s
        // It never slides. Whatever carries the weight stands still, and the rest of it moves on.
        var at: Float = 0, before = contacts(0), reach = SIMD2<Float>(9, -9)
        way = [0]
        for k in 1...96 {
            let now = contacts(Float(k) / 96)
            at -= zip(before, now).reduce(0) { $0 + ($1.0.share + $1.1.share) / 2 * ($1.1.at.z - $1.0.at.z) }
            way.append(at)
            func heaviest(_ all: [(at: SIMD3<Float>, share: Float)]) -> Int { all.indices.max { all[$0].share < all[$1].share }! }
            if heaviest(now) > heaviest(before) + 15 { slap = Float(k) / 96 }
            before = now
            // The shoes stick out behind the middle line of it, and the head and the headphones in front.
            reach = SIMD2(min(reach.x, at + now.map(\.at.z).min()! - (bird ? 0.155 : 0.10)), max(reach.y, at + now.map(\.at.z).max()! + (bird ? 0.25 : 0.33)))
        }
        middle = (reach.x + reach.y) / 2 + stride
    }

    /// Every part of the body with the share of the weight it carries.
    private func contacts(_ phase: Float) -> [(at: SIMD3<Float>, share: Float)] {
        let slices = spine(phase, side: 1).slices(build), low = slices.map(\.low.y).min()!, shares = slices.map { exp((low - $0.low.y) / 0.02) }, all = shares.reduce(0, +)
        return zip(slices, shares).map { ($0.slice.at, $1 / all) }
    }

    /// How far it has come after so many waves.
    func place(_ phase: Float) -> Float {
        let whole = phase.rounded(.down), f = (phase - whole) * 96, i = min(95, Int(f))
        return whole * stride + way[i] + (way[i + 1] - way[i]) * (f - Float(i))
    }

    /// At 0 the chest hits the floor with the shoes up in the air. From there the weight rolls back to the shoes.
    /// `tail` kicks them higher, and with `look` the face comes all the way round to you.
    func spine(_ phase: Float, side m: Float, tail: Float = 0, look: Float = 0) -> Spine {
        var s = lying
        let turn = 2 * Float.pi, nod = sin(turn * (phase + 0.03))
        for i in 0..<16 {
            let v = along[i], here = turn * ((v - Self.chest) * Self.waves + phase), neck = DancePose.ramp(v, build.bird ? 0.64 : 0.60, 1)
            // What carries it is short and thick, what's in the air is long and thin. That's how a worm gets ahead.
            let load = (0.5 + 0.5 * cos(here) - 0.4) * (1 - neck)
            s.long[i] -= 0.50 * load
            s.deep[i] += 0.20 * load
            s.wide[i] += 0.20 * load
            let up: Float = build.bird ? 0.12 + 0.42 * nod : 1.42 + 0.30 * nod
            let raised = (0.95 + 0.20 * DancePose.ramp(v, 0.5, 0)) * sin(here) * (1 - neck) + up * neck - tail * DancePose.ramp(v, 0.45, 0)
            s.pitch[i] = build.bird ? -raised : .pi / 2 - raised
            // The face turns to whoever is watching.
            if build.bird { s.heading[i] = -m * (0.92 + 0.22 * look) * neck } else { s.twist[i] = m * (0.80 + 0.36 * look) * neck }
        }
        return s
    }
}

extension DancePose {
    /// Up, down on the chest, and three waves along the floor. Then it winks at you, with everything behind it still up in
    /// the air. The last wave comes back from the shoes and throws it onto its feet.
    static func worm(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let b = t * 8, wave = bird ? Wave.chirp : .stereo
        let load = accent(b, 0, 0.60), up = min(1, max(0, (b - 0.32) / 0.68)), fly = 4 * up * (1 - up), pop = min(1, max(0, (b - 6.1) / 0.9)), hop = 4 * pop * (1 - pop)
        let lie = ramp(b, 0.38, 0.98) * ramp(b, 6.72, 6.06), side = ramp(b, 0.05, 0.85) * ramp(b, 6.95, 6.2)
        // One wave for each count, and the chest comes down right on it. That's when it's quickest, and slowest when it's all the way up.
        let run = b - 1 - (1 - wave.slap) * ramp(b, 1, 2) + 0.045 * sin(2 * .pi * min(b, 4)), rests = 0.30 * (1 - exp((4 - b) / 0.235))
        let phase = (b < 1 ? (b - 1) * 0.6 : b < 4 ? run : 2 + wave.slap + rests) - (0.40 + wave.slap - 0.5) * ramp(b, 5.0, 6.15)
        let tease = ramp(b, 4.1, 4.4) * ramp(b, 5.2, 4.9), slaps = (1...4).map { accent(b, Float($0) - 0.04, Float($0) + 0.36) }.reduce(0, +)
        if lie > 0 {
            var body = wave.spine(phase, side: m, tail: tease * (0.12 + 0.55 * sin((b - 4) * 4 * .pi)), look: tease)
            body.weight += 0.03 * slaps
            // While the end of the body rolls over Chirp's shoes they lie behind it, toes on the floor. The heels leave with it, and the toes last.
            let round = phase - phase.rounded(.down), under = b > 1 ? ramp(round, 0.32, 0.53) * ramp(round, 0.86, 0.66) : 0
            body.shoes = SIMD3(0.26 + 0.25 * under, -0.52 - 0.035 * under, 1.75 + 1.42 * under)
            p.spine = Spine().blended(with: body, lie)
        }
        // Along its own length, and back to the middle on its way up.
        let angle: Float = 1.25, gone = (wave.place(phase) - wave.middle) * ramp(b, 0.42, 1) * ramp(b, 6.95, 6.1)
        p.turn = (m * angle + 0.166) * side
        (p.x, p.z) = (m * gone * sin(angle), gone * cos(angle))
        p.lift = 0.24 * fly + 0.22 * hop
        p.view = ramp(b, 0, 0.45) * ramp(b, 8, 7.1)

        // Look what I can do.
        let land = accent(b, 6.94, 7.4), proud = ramp(b, 7.15, 7.38) * ramp(b, 7.97, 7.68)
        p.squash = 0.20 * load * ramp(b, 0.66, 0.40) - 0.07 * fly + 0.17 * land - 0.04 * hop - 0.06 * proud
        p.pitch = 0.12 * land - 0.15 * proud
        p.roll = -m * 0.13 * proud
        p.lean = m * 0.035 * proud
        p.yaw = m * 0.10 * proud
        p.pump = 0.28 * slaps + 0.20 * land - 0.05 * fly
        p.gaze = m * 0.045 * accent(b, 0, 0.7)
        p.blink = 0.9 * accent(b, 0.96, 1.22) + 0.8 * (accent(b, 1.97, 2.2) + accent(b, 2.97, 3.2)) + 0.8 * land
        p.wink = ramp(b, 4.35, 4.45) * ramp(b, 4.95, 4.82)
        p.grin = ramp(b, 7.12, 7.28) * ramp(b, 7.97, 7.8)
        if bird {
            (p.left.x, p.right.x) = (0.02 * lie, -0.02 * lie)
            p.wing = 0.8 * ramp(b, 0.3, 0.45) * ramp(b, 0.98, 0.75) + 0.95 * max(hop, proud)
            (p.flutter, p.flap) = (proud, 0.6 + 0.5 * sin(b * 6 * .pi))
            p.beak = 0.5 * fly + 0.7 * hop + 0.45 * proud
        } else {
            p.arms = 0.95 * ramp(b, 0.3, 0.6) * ramp(b, 1.45, 1.02)
        }

        // The chest on every count, the belly in between, and the shoes when they push off.
        if b >= 0.98, b < 1.5 { p.doing = Doing(kind: .drop, progress: (b - 0.98) / 0.52, strength: 0.9, side: m) }
        else if b > 1.5, b < 4.2 {
            let belly = (b - 0.5).rounded(.down) + 0.5, chest = b.rounded(.down), last = max(belly, chest)
            if b - last < 0.2 { p.doing = Doing(kind: .stomp, progress: (b - last) / 0.2, strength: last == chest ? 0.5 : 0.25, side: m) }
        } else if b > 5.6, b < 5.9 { p.doing = Doing(kind: .stomp, progress: (b - 5.6) / 0.3, strength: 0.4, side: m) }
        else if proud > 0.1 { p.doing = Doing(kind: .pose, progress: min(1, max(0, (b - 7.15) / 0.82)), strength: 0.6, side: m, spot: .chest) }
        return p
    }
}
