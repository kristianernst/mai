import simd

/// The C-walk: heels and toes under a body that hardly moves.
extension DancePose {
    /// Sixteen steps, two to a count. Shoes on, four steps of the V, two to the side and two back,
    /// one foot hooks behind and slides out in front, a hop swaps them, once around, and stop.
    static func cWalk(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        let s = t * 16, walk = bird ? Footwork.chirp : .stereo
        var p = DancePose()
        /// Follows the feet, a moment later and rounder.
        func body(_ marks: [Float], late: Float, over width: Float = 0.9) -> Float {
            var value = marks[0]
            for i in 1..<marks.count where s > Float(i) - width + late { value += (marks[i] - marks[i - 1]) * ramp(s, Float(i) - width + late, Float(i) + late) }
            return value
        }
        let on = ramp(s, 0.3, 1) * ramp(s, 16, 14.9), hop = arc(s, 0.44, 1), swap = arc(s, 11.3, 12), out = arc(s, 15.0, 15.8)
        // The shoes pop on in the air and off again with the last little hop.
        p.sneakers = ramp(s, 0.44, 0.84) * ramp(s, 15.75, 15.2)

        p.lean = body(walk.lean, late: 0.12)
        // The hop takes it to the spot it turns on, which is under one foot.
        p.x = 0.12 * ramp(s, 11.35, 11.95) * ramp(s, 15.75, 15.1)
        p.roll = body(Self.shoulders, late: 0.22)
        p.yaw = body(Self.chest, late: 0.34)
        // A small bounce on every step, a deeper one where the feet change.
        let part = s - s.rounded(.down), tap = accent(part, -0.30, 0.36) + accent(part, 0.70, 1.36)
        let load = accent(s, 0.10, 0.66), land = accent(s, 0.92, 1.62) + accent(s, 8.92, 9.62), gather = accent(s, 10.95, 11.55), drop = accent(s, 11.92, 12.6), stop = accent(s, 13.85, 14.75)
        let isWalking = ramp(s, 1.2, 1.8) * ramp(s, 11, 10.6)
        p.squash = 0.026 * tap * isWalking + 0.30 * load + 0.085 * land + 0.05 * gather + 0.045 * drop + 0.045 * stop - 0.03 * hop - 0.03 * swap
        p.bob = walk.rise * on - 0.010 * tap * isWalking
        p.lift = 0.085 * hop + 0.055 * swap + 0.045 * out
        p.pitch = 0.25 * load + 0.05 * land + 0.04 * isWalking - 0.12 * ramp(s, 13.5, 14.1) * ramp(s, 16, 15)
        p.turn = 2 * .pi * ramp(s, 12.1, 13.95)

        // Look at that. Then up again, as if it was nothing.
        let shoes = ramp(s, 0.7, 1.3) * ramp(s, 4.1, 3.5) + ramp(s, 10.5, 10.9) * ramp(s, 11.9, 11.5) + ramp(s, 13.9, 14.2) * ramp(s, 15.3, 14.9)
        // Chirp's beak is where its eyes would go, so it nods instead.
        p.look = (bird ? -0.008 : -0.045) * shoes
        p.pitch += (bird ? 0.10 : 0.06) * shoes
        p.gaze = body(Self.eyes, late: -0.2) * (bird ? 0.5 : 1)
        p.blink = 0.56 * ramp(s, 0.6, 1) * ramp(s, 16, 15.2)
        p.wing = (0.16 + 0.10 * tap) * isWalking + 0.6 * hop + 0.5 * swap + 0.55 * ramp(s, 12, 12.6) * ramp(s, 14, 13.4) + 0.85 * ramp(s, 13.4, 14) * ramp(s, 15.9, 15)
        p.pump = 0.05 * tap * isWalking + 0.12 * stop
        // Stereo's arms only come out for the last pose.
        p.arms = 0.46 * ramp(s, 13.3, 14.0) * ramp(s, 15.5, 14.9) + 0.10 * accent(s, 13.6, 14.5)
        p.wink = ramp(s, 14.0, 14.25) * ramp(s, 15.3, 15.0)
        // The middle lobe is only a tummy now.
        p.middle = Shoe(x: p.lean, y: walk.rise * 1.05 * on, yaw: 0.5 * p.yaw, roll: 0.5 * p.roll)
        (p.left, p.right) = (walk.left.shoe(s), walk.right.shoe(s))

        // A tap on every beat, by the shoe that shows its sole. The foot that slides leaves a trace, and the last word is the shoe's.
        let beat = (s / 2).rounded(), since = s - 2 * beat + 0.1
        if beat > 0, beat < 5, since > 0, since < 0.6 { p.doing = Doing(kind: .stomp, progress: since / 0.6, strength: 0.2, side: m, spot: beat.truncatingRemainder(dividingBy: 2) == 1 ? .right : .left) }
        if s > 10.35, s < 11 { p.doing = Doing(kind: .slide, progress: (s - 10.35) / 0.65, strength: 0.6, side: m, spot: .right) }
        if s > 12.1, s < 13.9 { p.doing = Doing(kind: .spin, progress: (s - 12.1) / 1.8, strength: 0.7, side: m) }
        if s > 14, s < 14.9 { p.doing = Doing(kind: .pose, progress: (s - 14) / 0.9, strength: 0.6, side: -m, spot: .left) }
        return m < 0 ? p.mirrored : p
    }

    // On each of the sixteen steps, and at home before and after.
    private static let shoulders: [Float] = [0, 0.02, -0.10, 0.00, 0.10, 0.02, -0.11, -0.05, 0.11, 0.05, 0.10, 0.13, -0.04, 0.04, -0.13, -0.13, 0]
    private static let chest: [Float] = [0, 0.00, 0.13, 0.00, -0.13, 0.00, 0.12, 0.04, -0.14, -0.06, -0.20, 0.10, -0.18, 0.05, -0.20, -0.20, 0]
    private static let eyes: [Float] = [0, 0.02, 0.03, 0.02, -0.03, 0, 0.03, 0.02, -0.03, -0.02, 0, 0.03, 0, 0, -0.035, -0.035, 0]

    private var mirrored: DancePose {
        var p = self
        for part in [\DancePose.x, \.lean, \.roll, \.yaw, \.turn, \.gaze] as [WritableKeyPath<DancePose, Float>] { p[keyPath: part] = -p[keyPath: part] }
        func flip(_ s: Shoe) -> Shoe { Shoe(x: -s.x, y: s.y, z: s.z, yaw: -s.yaw, pitch: s.pitch, roll: -s.roll) }
        (p.left, p.middle, p.right) = (flip(right), flip(middle), flip(left))
        if let spot = doing?.spot, spot == .left || spot == .right { p.doing?.spot = spot == .left ? .right : .left }
        return p
    }
}

/// Where both shoes are on every step. A shoe on the floor only ever turns around its heel or the ball of
/// the foot, and that point stays where it is. Where it changes from one to the other it lies flat.
private struct Footwork {
    let left, right: Foot
    let lean: [Float], rise: Float

    struct Foot {
        enum Point { case heel, ball }
        struct Step {
            var on: Point
            /// Toes out, and tipped: below zero they point up, above zero the heel does.
            var out: Float, tilt: Float = 0
            /// Where that point comes down after a step through the air, and how high it goes on the way.
            var at: SIMD2<Float>?, up: Float = 0
            /// Backwards first and then across, or below zero the other way round, to get past the other shoe.
            var around: Float = 0
        }
        private let side: Float, sole: Sole, steps: [Step], prints: [SIMD2<Float>]

        /// The first step comes from home, the last one goes back there. A shoe only changes from heel to ball in
        /// the same V, or it would creep away a little more with every bar somebody leads it.
        init(_ side: Float, _ sole: Sole, _ steps: [Step]) {
            var prints = [sole.spot(.ball, from: SIMD2(side * sole.ankle.x, sole.ankle.y), yaw: 0, tilt: 0)]
            for i in 1..<steps.count {
                let before = steps[i - 1], now = steps[i]
                if let at = now.at { prints.append(at) } else if before.on == now.on { prints.append(prints[i - 1]) } else {
                    prints.append(sole.spot(now.on, from: sole.centre(before.on, at: prints[i - 1], yaw: side * before.out, tilt: 0), yaw: side * before.out, tilt: 0))
                }
            }
            (self.side, self.sole, self.steps, self.prints) = (side, sole, steps, prints)
        }

        func shoe(_ s: Float) -> Shoe {
            let i = min(steps.count - 1, Int(s) + 1), u = s - Float(i - 1), before = steps[i - 1], now = steps[i]
            var yaw = side * before.out, tilt = before.tilt, centre: SIMD2<Float>, height: Float = 0
            if now.at != nil {
                // Off the floor and down somewhere else.
                let k = DancePose.ramp(u, 0.30, 1)
                centre = sole.centre(before.on, at: prints[i - 1], yaw: yaw, tilt: tilt)
                let across = DancePose.ramp(u, 0.30 + max(0, now.around), 1 + min(0, now.around)), along = DancePose.ramp(u, 0.30 - min(0, now.around), 1 - max(0, now.around))
                centre += (sole.centre(now.on, at: prints[i], yaw: side * now.out, tilt: now.tilt) - centre) * SIMD2(across, along)
                (yaw, tilt) = (yaw + (side * now.out - yaw) * k, tilt + (now.tilt - tilt) * k)
                height = now.up * DancePose.arc(u, 0.30, 1)
            } else {
                // Slap flat right after the step before, then swing on the next one.
                let k = DancePose.ramp(pow(max(0, (u - 0.36) / 0.64), 1.25), 0, 1), isNew = before.on != now.on
                if isNew { tilt *= DancePose.ramp(u, 0.35, 0.02) }
                yaw += (side * now.out - yaw) * k
                tilt += (now.tilt - tilt) * k
                // The end that swings comes off the floor for it.
                if abs(now.out - before.out) > 0.3 { tilt += (now.on == .heel ? -0.20 : 0.20) * DancePose.accent(u, 0.36, 1) }
                centre = sole.centre(now.on, at: prints[i], yaw: yaw, tilt: tilt)
                if isNew, u < 0.36 { centre = sole.centre(before.on, at: prints[i - 1], yaw: yaw, tilt: tilt) }
            }
            // The stage is pitched before it's turned, so a shoe that tips along its own length needs all three.
            let sideways = sin(yaw), ahead = cos(yaw), over = sin(tilt), flat = cos(tilt)
            return Shoe(x: centre.x - side * sole.ankle.x, y: sole.height(tilt) + height, z: centre.y - sole.ankle.y,
                        yaw: atan2(sideways, ahead * flat), pitch: asin(ahead * over), roll: atan2(-sideways * over, flat))
        }
    }

    /// Where a shoe touches the floor. Lengths are measured from the point it turns around.
    struct Sole {
        /// To the side and to the front.
        var ankle: SIMD2<Float>
        var heel: SIMD2<Float>, ball: SIMD2<Float>
        /// How far it has to come up for that tilt.
        var height: @Sendable (Float) -> Float

        /// The middle of a shoe that stands on this point.
        func centre(_ point: Foot.Point, at spot: SIMD2<Float>, yaw: Float, tilt: Float) -> SIMD2<Float> { spot - reach(point, tilt) * SIMD2(sin(yaw), cos(yaw)) }
        func spot(_ point: Foot.Point, from centre: SIMD2<Float>, yaw: Float, tilt: Float) -> SIMD2<Float> { centre + reach(point, tilt) * SIMD2(sin(yaw), cos(yaw)) }
        private func reach(_ point: Foot.Point, _ tilt: Float) -> Float {
            let p = point == .heel ? heel : ball
            return p.x * sin(tilt) + p.y * cos(tilt)
        }
    }

    /// Up from the floor and along the shoe. The heel of a sneaker is round, the ball bends.
    /// Both shoes have the same measurements in Companion.metal, `sneakerAt` and `shape`.
    private static let sneaker = Sole(ankle: SIMD2(0.348, 0), heel: SIMD2(0.02, -0.155), ball: SIMD2(0, 0.095)) { tilt in
        tilt > 0 ? 0.095 * sin(tilt) : 0.02 * (1 - cos(tilt)) - 0.155 * sin(tilt)
    }
    /// A pebble, as long and slim as the shader makes it for this. It rolls onto its heel and its toe.
    private static let pebble = Sole(ankle: SIMD2(0.219, 0.053), heel: SIMD2(0.023, -0.147), ball: SIMD2(0.023, 0.147)) { tilt in
        let y = 0.084 * cos(tilt), z = 0.200 * abs(sin(tilt)), q: Float = 2.22 / 1.22
        return pow(pow(y, q) + pow(z, q), 1 / q) - y
    }

    static let stereo = Footwork(sneaker, start: -0.14, heels: 0.17, turnout: 0.60, rise: 0.17)
    static let chirp = Footwork(pebble, start: -0.14, heels: 0.13, turnout: 0.52, rise: 0.17)

    private init(_ sole: Sole, start x: Float, heels: Float, turnout v: Float, rise: Float) {
        self.rise = rise
        let back = -0.02 - sole.ankle.y
        right = Foot(1, sole, [
            .init(on: .ball, out: 0),
            .init(on: .heel, out: v, at: SIMD2(x + heels, back), up: 0.03),
            .init(on: .heel, out: v + 0.12, tilt: -0.52),
            .init(on: .heel, out: v),
            .init(on: .ball, out: -v, tilt: 0.40),
            .init(on: .ball, out: v),
            .init(on: .ball, out: -v, tilt: 0.24),
            .init(on: .heel, out: v, tilt: -0.34),
            .init(on: .heel, out: -v, tilt: -0.20),
            .init(on: .ball, out: v),
            .init(on: .ball, out: -0.35, tilt: 0.85, at: SIMD2(x - 0.01, back - 0.20), up: 0.05, around: 0.25),
            .init(on: .heel, out: 0.30, tilt: -0.70, at: SIMD2(x + 0.24, 0.13), up: 0.015, around: -0.25),
            .init(on: .ball, out: 0.05, tilt: 0.25, at: SIMD2(0, 0), up: 0.01),
            .init(on: .ball, out: 0.05, tilt: 0.34),
            .init(on: .ball, out: 0.30),
            .init(on: .ball, out: 0.30),
            .init(on: .ball, out: 0, at: SIMD2(sole.ankle.x, sole.ankle.y + sole.ball.y))
        ])
        left = Foot(-1, sole, [
            .init(on: .ball, out: 0),
            .init(on: .heel, out: v, at: SIMD2(x - heels, back), up: 0.03),
            .init(on: .ball, out: -v, tilt: 0.40),
            .init(on: .ball, out: v),
            .init(on: .heel, out: v + 0.12, tilt: -0.52),
            .init(on: .heel, out: v),
            .init(on: .heel, out: -v, tilt: -0.30),
            .init(on: .ball, out: v, tilt: 0.24),
            .init(on: .ball, out: -v, tilt: 0.24),
            .init(on: .heel, out: v),
            .init(on: .heel, out: 0.15),
            .init(on: .ball, out: 0.55),
            .init(on: .heel, out: 0.30, tilt: -0.55, at: SIMD2(-0.33, 0.12), up: 0.02),
            .init(on: .ball, out: 0.10, tilt: 0.30, at: SIMD2(-0.27, 0.04), up: 0.08),
            .init(on: .heel, out: 0.45, tilt: -0.72, at: SIMD2(-0.32, 0.12), up: 0.06),
            .init(on: .heel, out: 0.45, tilt: -0.72),
            .init(on: .ball, out: 0, at: SIMD2(-sole.ankle.x, sole.ankle.y + sole.ball.y))
        ])
        lean = [0, x, x - 0.05, x, x + 0.05, x, x + 0.10, -x, -x - 0.10, x, x - 0.05, x - 0.02, -0.13, -0.09, -0.09, -0.09, 0]
    }
}
