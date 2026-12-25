import simd

/// The burning bar of the limbo. It hangs in the room, whatever Juju does.
struct LimboBar: Equatable, Sendable {
    /// Above the floor, and how far ahead of the middle of the stage, along the way Juju goes.
    var height: Float = 0, ahead: Float = 0
    /// Which way that is.
    var yaw: Float = 0
    /// How far Juju has hopped over to where there's room for it all.
    var makesRoom: Float = 0
    /// How much of it is there, how far it has lit up from the middle, and how high it burns.
    var light: Float = 0, spread: Float = 0, blaze: Float = 0
    /// 0 is an ordinary fire. At 1 it burns in every colour.
    var heat: Float = 0
    /// Sparks where somebody nearly touched it, and where along the bar that was, -1 to 1.
    var flare: Float = 0, spot: Float = 0

    static let half: Float = 0.70, radius: Float = 0.021

    /// It never goes where Juju is on its way to. Whatever ends the limbo early sends it up and out.
    func leaving(_ kept: Float) -> LimboBar {
        var bar = self
        bar.light *= DancePose.ramp(kept, 0.15, 0.55)
        bar.height += 1.5 * (1 - kept) * spread
        return bar
    }

    /// Once around in a loop it's nearly where it was. Any other one has to get out of the way first.
    mutating func blend(from other: LimboBar, amount k: Float) {
        guard light > 0, other.light > 0, abs(height - other.height) + abs(ahead - other.ahead) < 0.5, yaw == other.yaw else {
            self = light > 0 && (other.light == 0 || k < 0.5) ? leaving(1 - k) : other.leaving(k)
            return
        }
        for part in [\LimboBar.height, \.ahead, \.light, \.spread, \.blaze, \.heat, \.flare, \.spot] as [WritableKeyPath<LimboBar, Float>] {
            self[keyPath: part] += (other[keyPath: part] - self[keyPath: part]) * k
        }
    }

    /// Both ends in the space of `CompanionScene.transform`.
    var ends: (SIMD3<Float>, SIMD3<Float>) {
        let turn = simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0)), middle = SIMD3(0, height - 0.52, ahead)
        return (turn.act(middle - SIMD3(Self.half, 0, 0)), turn.act(middle + SIMD3(Self.half, 0, 0)))
    }
}

extension DancePose {
    /// A bar of fire comes out of nothing. Under it once, belly up. It swings over Juju's head, drops, and drops again.
    /// Under it once more, as low as somebody that round can get, and up again, with a waterfall of sparks behind it. Sixteen counts.
    static func limbo(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let b = t * 16
        /// Between where a person sees the face best and where the back does its best.
        let way: Float = 0.60, back: Float = -0.20, front: Float = 0.30

        // MARK: Steps
        // Little ones on the balls of the feet, from behind the bar to in front of it. Then a hop back, and again.
        let there = shuffle(b, from: 3.3, every: 0.4, steps: 5), again = shuffle(b, from: 9.2, every: 0.2, steps: 10)
        let home = ramp(b, 0.55, 1.3), hop = ramp(b, 6.3, 7.0), rest = ramp(b, 11.45, 12.3), middle = there.body - hop + again.body
        func at(_ way: Float) -> Float { (back * home + (front - back) * way) * (1 - rest) }
        p.stride = at(middle)
        p.turn = (m * way + 0.166) * home * (1 - rest)

        // MARK: The body
        let one = ramp(b, 2.55, 3.35) * ramp(b, 5.95, 5.35), two = ramp(b, 8.55, 9.45) * ramp(b, 12.0, 11.3), lies = one + two
        // The hips lead, the back follows and swings a little further, and the head comes up last.
        let arched = ramp(b, 2.7, 3.55) * ramp(b, 6.2, 5.5) + 0.05 * accent(b, 3.3, 4.1), after = ramp(b, 8.7, 9.65) * ramp(b, 12.15, 11.4)
        // Every little step goes through all of it, and it's hard work.
        let steps = there.up.x + there.up.y + again.up.x + again.up.y, swing = (there.up.y - there.up.x) * one + 0.35 * (again.up.y - again.up.x) * two
        let startle = arc(b, 0.55, 1.3), hopBack = arc(b, 6.3, 7.0), spring = arc(b, 11.45, 12.3)
        let ready = accent(b, 2.25, 2.95), nod = accent(b, 1.95, 2.35), duck = accent(b, 5.95, 6.75), peek = ramp(b, 7.1, 7.7) * ramp(b, 9.3, 8.6), breath = ramp(b, 8.2, 8.5) * ramp(b, 8.95, 8.7)
        let land = accent(b, 1.25, 1.7) + accent(b, 6.95, 7.4) + 1.2 * accent(b, 12.25, 12.85), dust = ramp(b, 12.4, 12.7) * ramp(b, 13.15, 12.85), proud = ramp(b, 12.85, 13.1) * ramp(b, 14.5, 14.3)
        let oh = ramp(b, 14.32, 14.45) * ramp(b, 15.3, 15.0), out = ramp(b, 14.62, 14.88) * ramp(b, 15.45, 15.1), bounce = accent(b, 13.0, 13.5) + accent(b, 13.5, 14.0)
        p.lift = 0.05 * startle + 0.07 * hopBack + 0.11 * spring

        // The hips stay where they are, and everything above them goes over backwards. Soft all the way: a little flatter, never a pancake.
        let pitch = -(bird ? 0.62 : 0.50) * one - (bird ? 1.05 : 1.0) * two, hips: Float = 0.20
        p.arch = 0.90 * arched + 0.60 * after
        p.flat = (bird ? 0.26 : 0.20) * one + (bird ? 0.46 : 0.42) * two + 0.02 * steps * one
        p.pitch = pitch + 0.10 * ready + 0.17 * nod + 0.08 * land - 0.07 * startle - 0.08 * spring - (bird ? 0 : 0.06) * peek - 0.10 * proud - 0.08 * oh + 0.05 * out
        p.bob = (0.52 - hips) * (cos(pitch) - 1) - (bird ? -0.045 : 0.02) * one - (bird ? 0 : 0.055) * two - 0.012 * steps * one
        p.hips = 0.07 * one + 0.09 * two + (0.52 - hips) * sin(pitch)
        p.squash = 0.05 * ready + 0.02 * nod + 0.07 * land + 0.10 * duck + (bird ? 0.17 : 0.09) * peek - 0.03 * breath - 0.05 * spring - 0.03 * proud + 0.035 * bounce + 0.035 * out
        p.crane = 0.06 * one + 0.12 * two

        // MARK: The bar
        p.bar.spread = ramp(b, 0.40, 1.0) * ramp(b, 14.28, 13.98)
        p.bar.light = ramp(b, 0.36, 0.44) * ramp(b, 14.36, 14.26)
        p.bar.blaze = ramp(b, 0.95, 1.25) * ramp(b, 14.0, 13.75)
        p.bar.heat = ramp(b, 6.9, 7.6)
        p.bar.yaw = m * way
        p.bar.makesRoom = home * (1 - rest)
        let high: Float = 0.90, low: Float = bird ? 0.638 : 0.583, near: Float = 0.64, far: Float = -0.90
        if b < 6 {
            p.bar.height = high
            p.bar.ahead = p.stride + near + (far - near) * ramp(b, 3.2, 5.6)
        } else if b < 9 {
            // Up behind Juju, over its head, and down in front of it. There it falls twice.
            let u = min(1, b - 6), angle = Float.pi * u * u * (3 - 2 * u), from = front + far, to = back + near
            p.bar.ahead = (from + to) / 2 + (from - to) / 2 * cos(angle)
            p.bar.height = high + 0.38 * sin(angle)
            func clack(_ at: Float) -> Float { let u = max(0, b - at) / 0.15; return u < 1 ? u * u : 1 - 0.18 * abs(sin(.pi * (u - 1) / 1.1)) * exp(1 - u) }
            p.bar.height -= (high - low) / 2 * (clack(6.85) + clack(7.35))
        } else {
            // It waits over the nose, where it's worst.
            let over = 0.56 * ramp(b, 9.0, 10.3) + 0.09 * ramp(b, 10.1, 11.0) + 0.35 * ramp(b, 10.8, 11.42), stage = ramp(b, 11.5, 12.8)
            p.bar.height = low + (1.09 - low) * stage
            p.bar.ahead = (back + (front - back) * again.body) + near + (far - near) * over
            p.bar.ahead += (-0.74 - p.bar.ahead) * ramp(b, 11.45, 12.2)
            p.bar.yaw *= 1 - stage
        }
        let gap = p.bar.ahead - p.stride + (bird ? 0.20 : 0.24)
        p.bar.flare = two * exp(-gap * gap / 0.008)
        p.bar.spot = bird ? 0 : -m * 0.86
        // It flares up with every fall and turns into a waterfall of sparks behind the winner.
        p.bar.blaze += 0.5 * accent(b, 0.98, 1.7) + 0.5 * accent(b, 6.98, 7.4) + 0.25 * accent(b, 7.48, 7.9)
        p.bar.blaze += 0.35 * ramp(b, 12.6, 13.0) * ramp(b, 13.85, 13.55)
        // One flame stayed on its head. It takes a while to notice.
        p.candle = ramp(b, 11.9, 12.2) * ramp(b, 14.9, 14.76)

        // A heel that goes up pushes the toe down, so the whole foot comes up a little. Chirp's as in the moonwalk.
        let heel = (bird ? 0.36 : 0.24) * lies, sole = 0.091 * cos(heel)
        let tiptoe = bird ? pow(pow(sole, 1.82) + pow(0.179 * sin(heel), 1.82), 0.549) - sole : 0.245 * (1 - cos(heel))
        func shoe(_ side: Float) -> Shoe {
            let way = side < 0 ? there.left - hop + again.left : there.right - hop + again.right, up = side < 0 ? there.up.x + again.up.x : there.up.y + again.up.y
            return Shoe(x: side * 0.03 * two, y: tiptoe + 0.035 * up, z: at(way) - at(middle), yaw: side * 0.16 * lies, pitch: heel)
        }
        (p.left, p.right) = (shoe(-1), shoe(1))
        p.middle.y = 0.02 * lies
        p.middle.pitch = heel

        // Out to the sides for balance, and all the way up at the end.
        p.arms = 0.50 * one + 0.46 * two + 0.03 * steps * one + 0.36 * proud + 0.10 * accent(b, 12.95, 13.7)
        p.tucks = 1
        p.wing = (0.75 + 0.10 * steps) * one + 0.72 * two + 0.95 * proud + 0.6 * max(startle, hopBack, spring)
        let shake = sin(b * 2 * .pi * 1.3)
        // From one end of the bar to the other. The eyes go first, the head comes after them.
        let eyes = m * (ramp(b, 1.2, 1.5) - 2 * ramp(b, 1.6, 1.95) + ramp(b, 2.1, 2.4)), head = m * (ramp(b, 1.2, 1.7) - 2 * ramp(b, 1.6, 2.2) + ramp(b, 2.1, 2.7))
        p.roll = 0.050 * swing * (1 - p.bar.flare) + 0.020 * two * sin(b * 5) * (1 - p.bar.flare) - m * (bird ? 0 : 0.12) * p.bar.flare + 0.05 * shake * (dust + out) - 0.05 * head
        p.yaw = 0.13 * shake * (dust + out) + 0.16 * head
        p.ruffle = max(dust, out)

        // Eyes on the bar, whatever happens.
        p.look = -0.02 * one - 0.10 * two - (bird ? 0.05 : 0.02) * peek + 0.03 * ramp(b, 1.2, 1.4) * ramp(b, 2.6, 2.3) + 0.10 * oh * (1 - out)
        p.gaze = 0.045 * eyes + m * 0.03 * peek * ramp(b, 8.15, 7.9)
        p.blink = 0.9 * accent(b, 1.2, 1.5) + 0.9 * out + accent(b, 8.05, 8.2) + accent(b, 8.22, 8.38) + 0.7 * accent(b, 12.25, 12.6)
        p.grin = ramp(b, 2.05, 2.2) * ramp(b, 2.7, 2.55) + ramp(b, 5.75, 5.9) * ramp(b, 6.3, 6.15) + proud
        p.pump = 0.30 * breath

        if b > 0.95, b < 1.5 { p.doing = Doing(kind: .pose, progress: (b - 0.95) / 0.55, strength: 0.4, side: m, spot: .chest) }
        if b > 13, b < 14.3 { p.doing = Doing(kind: .cheer, progress: (b - 13) / 1.3, strength: 0.7, side: m, spot: .chest) }
        return p
    }

    /// One foot after the other, and the body in between. Everything runs from 0 to 1.
    private static func shuffle(_ b: Float, from: Float, every: Float, steps: Int) -> (left: Float, right: Float, up: SIMD2<Float>, body: Float) {
        var feet = SIMD2<Float>.zero, up = SIMD2<Float>.zero
        for i in 0...steps {
            let start = from + Float(i) * every, foot = i.isMultiple(of: 2) ? 1 : 0
            let before = Float(max(0, i - 1)) / Float(steps), after = min(1, Float(i + 1) / Float(steps))
            feet[foot] += (after - before) * ramp(b, start, start + every * 0.92)
            up[foot] += accent(b, start, start + every * 0.92)
        }
        return (feet.x, feet.y, up, min(1, max(0, (b - from) / (every * Float(steps + 1)))))
    }
}
