import simd

/// Steps people know from parties and stages.
extension DancePose {
    /// Up at the start, down at the end, for everything that repeats in between.
    private static func shell(_ t: Float, _ edge: Float = 0.07) -> Float { ramp(t, 0, edge) * ramp(t, 1, 1 - edge) }

    /// Hips one way, toes the other, all the way down and up again.
    static func twist(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let b = t * 8, on = shell(t), low = 0.5 - 0.5 * cos(2 * .pi * t), swing = sin(2 * .pi * b) * on * m
        p.yaw = 0.66 * swing
        p.roll = 0.09 * sin(.pi * b / 2) * on * m
        p.lean = 0.028 * sin(2 * .pi * b - 0.5) * on * m
        p.squash = 0.03 * on + 0.16 * low * on
        p.bob = -0.03 * low * on + 0.02 * abs(swing)
        p.pitch = -0.07 * on + 0.05 * low
        p.wing = (0.35 + 0.3 * abs(swing)) * on
        p.grin = ramp(t, 0.42, 0.5) * ramp(t, 0.8, 0.72)
        for side: Float in [-1, 1] {
            // On the balls of the feet. The heels draw the arcs.
            let shoe = Shoe(x: side * 0.03 * on, y: 0.012 * abs(swing), z: 0.02 * swing * side, yaw: -0.62 * swing, pitch: 0.08 * on)
            if side < 0 { p.left = shoe } else { p.right = shoe }
        }
        if t > 0.44, t < 0.56 { p.doing = Doing(kind: .pose, progress: (t - 0.44) / 0.12, strength: 0.3, side: m, spot: .chest) }
        return p
    }

    /// Hop, knee, hop, kick. The other leg, and again.
    static func cancan(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let b = t * 8, on = shell(t, 0.05), beat = b - b.rounded(.down), index = Int(b.rounded(.down))
        let side: Float = (index / 2).isMultiple(of: 2) ? m : -m, isKick = !index.isMultiple(of: 2)
        let up = accent(beat, 0.02, 0.98), hop = arc(beat, 0.12, 0.88)
        p.lift = (isKick ? 0.085 : 0.045) * hop * on
        p.squash = 0.075 * (1 - ramp(beat, 0, 0.2) + ramp(beat, 0.82, 1)) * on
        p.pitch = (isKick ? -0.21 : 0.06) * up * on
        p.roll = -side * (isKick ? 0.17 : 0.09) * up * on
        p.yaw = m * 0.16 * sin(.pi * b / 2 - 0.3) * on
        p.lean = -side * 0.045 * on * up
        p.wing = (0.4 + 0.45 * up) * on
        p.grin = isKick ? ramp(up, 0.3, 0.8) * on : 0
        let high: Float = bird ? 1 : 0.60
        func shoe(_ s: Float) -> Shoe {
            guard s == side else { return Shoe(pitch: 0.12 * up * on) }
            return isKick
                ? Shoe(x: s * 0.03 * up, y: 0.235 * high * up * on, z: 0.24 * high * up * on, pitch: -1.25 * high * up * on)
                : Shoe(x: -s * 0.02 * up, y: 0.13 * high * up * on, z: 0.09 * high * up * on, pitch: 0.25 * up * on)
        }
        (p.left, p.right) = (shoe(-1), shoe(1))
        p.middle.y = 0.03 * up * on
        if isKick, beat > 0.35, beat < 0.7 { p.doing = Doing(kind: .pose, progress: (beat - 0.35) / 0.35, strength: 0.3, side: side, spot: .chest) }
        return p
    }

    /// Long pushes to the side with a low body and a leg that trails behind.
    static func skater(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let on = shell(t, 0.09), stroke = 2 * .pi * t * 2, go = sin(stroke) * m * on, speed = cos(stroke) * m * on
        let glide = pow(abs(go), 0.6)
        p.x = 0.155 * go
        p.roll = -0.30 * go
        p.yaw = 0.34 * speed + 0.16 * go
        p.pitch = 0.16 * on
        p.lean = 0.055 * go
        p.squash = (0.06 + 0.07 * glide) * on
        p.bob = -0.02 * glide * on
        p.gaze = 0.03 * go
        p.wing = (0.35 + 0.4 * abs(speed)) * on
        func shoe(_ side: Float) -> Shoe {
            // The free leg sweeps behind the one that glides.
            let free = max(0, -go * side)
            return Shoe(x: -side * 0.10 * free * (bird ? 1 : 0.7), y: (bird ? 0.10 : 0.062) * free, z: -0.13 * free * (bird ? 1 : 0.7), yaw: side * 0.2 * free,
                        pitch: (bird ? 0.55 : 0.25) * free, roll: -side * 0.18 * free)
        }
        (p.left, p.right) = (shoe(-1), shoe(1))
        if abs(speed) < abs(go), abs(go) > 0.35 { p.doing = Doing(kind: .slide, progress: min(1, max(0, (abs(go) - 0.35) / 0.6)), strength: 0.5, side: go > 0 ? 1 : -1, spot: go > 0 ? .right : .left) }
        return p
    }

    /// One arm out. Tick, tick, tick, tick to the side, and all the way back in one go.
    static func sprinkler(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let on = shell(t), b = t * 8, round = b.truncatingRemainder(dividingBy: 4)
        let ticks: Float = 6, forward = min(1, round / 3), step = forward * ticks, whole = step.rounded(.down)
        // Each tick is a snap and a wait.
        let ticked = (whole + ramp(step - whole, 0, 0.34)) / ticks, across = round < 3 ? ticked : 1 - ramp(round, 3.02, 3.9)
        let snap = round < 3 ? accent(step - whole, 0, 0.55) : 0, back = accent(round, 3, 3.95)
        p.yaw = m * (-0.62 + 1.24 * across) * on
        p.roll = m * 0.13 * on - m * 0.05 * snap
        p.squash = (0.035 + 0.045 * snap + 0.03 * back) * on
        p.bob = 0.022 * (1 - snap) * on
        p.pitch = (-0.05 + 0.05 * snap) * on
        p.lean = -m * 0.03 * on
        p.gaze = m * 0.035 * on
        p.wing = (0.55 + 0.4 * snap) * on
        p.beak = bird ? 0.5 * snap * on : 0
        p.trunk = bird ? Trunk() : Trunk(axis: SIMD2(m, 0.18), reach: (0.86 + 0.14 * snap) * on, whirl: 0)
        p.pump = 0.12 * snap * on
        func shoe(_ side: Float) -> Shoe {
            let tap = side == m ? snap * on : 0
            return Shoe(x: side * 0.03 * on, y: 0.03 * tap, z: 0.02 * tap, yaw: side * 0.12 * on, pitch: -0.18 * tap)
        }
        (p.left, p.right) = (shoe(-1), shoe(1))
        if on > 0.5 { p.doing = Doing(kind: .wave, progress: t, strength: 0.5, side: m, spot: bird ? .chest : .tip) }
        return p
    }

    /// Feet wide, eyes shut, hair in the soup. Twice as fast at the end.
    static func headbang(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let on = shell(t), b = t * 8, fast = b >= 6, beat = fast ? (b * 2).truncatingRemainder(dividingBy: 1) : b.truncatingRemainder(dividingBy: 1)
        // Down hard on the beat, slowly up again.
        let down = ramp(beat, 0.72, 1) + ramp(beat, 0.5, 0.06) * (beat < 0.5 ? 1 : 0)
        let hit = b < 0.5 ? 0 : min(1, down)
        p.pitch = (-0.26 + (bird ? 0.94 : 0.80) * hit) * on * (1 - 0.14 * ramp(b, 5.6, 6.4))
        p.yaw = m * (0.12 + 0.30 * sin(.pi * b / 2)) * on
        p.roll = m * 0.13 * sin(.pi * b / 2 + 0.6) * on
        p.squash = (0.025 + 0.10 * hit) * on
        p.z = 0.05 * hit * on
        p.bob = 0.025 * (1 - hit) * on
        p.blink = 0.95 * ramp(t, 0.04, 0.1) * ramp(t, 0.97, 0.9)
        p.wing = (0.25 + 0.35 * hit) * on
        p.pump = 0.10 * hit * on
        p.left = Shoe(x: -0.05 * on, yaw: -0.2 * on)
        p.right = Shoe(x: 0.05 * on, yaw: 0.2 * on)
        if b > 0.9, beat < 0.3 { p.doing = Doing(kind: .stomp, progress: beat / 0.3, strength: 0.35, side: m) }
        return p
    }

    /// Point to the ceiling, point to the floor, with a hip in every pose.
    static func disco(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let on = shell(t, 0.05), b = t * 8, index = Int(b.rounded(.down)), beat = b - Float(index)
        func pose(_ i: Int) -> (up: Float, side: Float) { (i.isMultiple(of: 2) ? 1 : -1, (i / 4).isMultiple(of: 2) ? m : -m) }
        let now = pose(index), before = pose(max(0, index - 1)), k = ramp(beat, 0, 0.32), hit = accent(beat, 0.05, 0.5)
        let up = before.up + (now.up - before.up) * k, side = before.side + (now.side - before.side) * k
        let high = max(0, up), low = max(0, -up)
        p.roll = -side * (0.30 * high - 0.16 * low) * on
        p.yaw = side * (0.30 * high - 0.34 * low) * on
        p.pitch = (-0.19 * high + 0.20 * low) * on
        p.lean = side * (0.065 * high - 0.05 * low) * on
        p.bob = 0.055 * high * on
        p.squash = (0.09 * low - 0.045 * high + 0.03 * hit) * on
        p.look = 0.028 * high * on
        p.gaze = side * (0.035 * high - 0.03 * low) * on
        p.wing = (0.9 * high + 0.35 * low) * on
        p.pump = 0.18 * hit * on
        p.grin = high * ramp(beat, 0.2, 0.4) * on
        func shoe(_ s: Float) -> Shoe {
            // The free leg points away from the hand.
            let out = max(0, -s * side) * high
            return Shoe(x: s * 0.10 * out * on, y: 0.014 * out * on, z: 0.03 * out * on, yaw: s * 0.35 * out * on, pitch: -0.12 * out * on, roll: s * 0.16 * out * on)
        }
        (p.left, p.right) = (shoe(-1), shoe(1))
        if beat < 0.45 { p.doing = Doing(kind: .pose, progress: beat / 0.45, strength: 0.4, side: now.side, spot: .chest) }
        return p
    }

    /// A deep bow with one foot back, and up again with a look around.
    static func bow(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let down = ramp(t, 0.10, 0.36) * ramp(t, 0.86, 0.62), rise = accent(t, 0.0, 0.18)
        // To the side. Straight ahead you'd only see the top of the head.
        p.pitch = (bird ? 0.62 : 0.43) * down - 0.13 * rise
        p.bob = 0.03 * rise - 0.02 * down
        p.squash = 0.085 * down - 0.03 * rise
        p.z = 0.035 * down
        p.yaw = m * 0.42 * down
        p.roll = -m * 0.16 * down
        p.blink = 0.9 * ramp(t, 0.18, 0.32) * ramp(t, 0.78, 0.68)
        p.wing = 0.85 * down
        p.grin = ramp(t, 0.8, 0.86) * ramp(t, 1, 0.96)
        let back = Shoe(x: -m * 0.05 * down, y: 0.02 * accent(t, 0.08, 0.24) + 0.02 * accent(t, 0.7, 0.88), z: -0.13 * down * (bird ? 1 : 0.7), pitch: 0.3 * down * (bird ? 1 : 0.6))
        if m > 0 { p.left = back } else { p.right = back }
        if t > 0.36, t < 0.62 { p.doing = Doing(kind: .pose, progress: (t - 0.36) / 0.26, strength: 0.5, side: m, spot: .chest) }
        return p
    }
}
