import simd

extension DancePose {
    /// Low and wide, scuttling sideways on quick feet. A look around, and back.
    static func crab(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let on = ramp(t, 0, 0.09) * ramp(t, 1, 0.92), b = t * 8
        let out = ramp(b, 0.6, 2.6) - 2 * ramp(b, 3.8, 6) + ramp(b, 6.5, 7.7), running = ramp(b, 0.5, 0.8) * ramp(b, 2.8, 2.5) + ramp(b, 3.7, 4) * ramp(b, 6.2, 5.9) + ramp(b, 6.4, 6.7) * ramp(b, 7.9, 7.6)
        let step = sin(2 * .pi * b * 2), pinch = accent(b, 2.75, 3.15) + accent(b, 3.2, 3.6)
        p.x = m * 0.19 * out
        p.squash = (0.17 + 0.02 * step * running) * on
        p.bob = -0.02 * on + 0.012 * abs(step) * running
        p.roll = 0.07 * step * running * on + m * 0.07 * pinch
        p.yaw = m * 0.12 * (ramp(b, 0.4, 0.9) - 2 * ramp(b, 3.6, 4.1) + ramp(b, 6.2, 6.7)) * on
        p.pitch = 0.05 * on
        p.gaze = m * 0.045 * (ramp(b, 0.2, 0.6) - 2 * ramp(b, 3.3, 3.7) + ramp(b, 6.2, 6.6)) * on
        p.wing = (0.6 + 0.35 * pinch) * on
        p.pump = 0.42 * pinch + 0.05 * step * running
        p.look = 0.02 * on
        func shoe(_ side: Float) -> Shoe {
            let lift = max(0, step * side) * running
            return Shoe(x: side * 0.085 * on, y: (bird ? 0.06 : 0.042) * lift, z: 0.02 * lift, yaw: side * 0.55 * on, roll: side * 0.1 * lift)
        }
        (p.left, p.right) = (shoe(-1), shoe(1))
        for snap in [Float(2.88), 3.33] where b > snap && b < snap + 0.3 { p.doing = Doing(kind: .clap, progress: (b - snap) / 0.3, strength: 0.5, side: m, spot: .chest) }
        return p
    }

    /// Stiff as a board from one foot to the other, once around, with the flippers down.
    static func penguin(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let on = ramp(t, 0, 0.08) * ramp(t, 1, 0.92), step = 2 * .pi * t * 4, tip = sin(step) * on
        p.roll = -0.25 * tip
        p.lean = 0.055 * tip
        p.x = 0.02 * tip
        p.yaw = 0.12 * cos(step) * on
        p.turn = m * 2 * .pi * ramp(t, 0.16, 0.86)
        p.bob = 0.03 * abs(tip)
        p.pitch = -0.09 * on
        p.squash = -0.02 * on
        p.wing = 0.30 * on
        p.gaze = 0.02 * tip
        p.beak = bird ? 0.35 * accent(t, 0.44, 0.52) : 0
        func shoe(_ side: Float) -> Shoe {
            let lift = max(0, -tip * side)
            return Shoe(x: -p.x, y: (bird ? 0.085 : 0.06) * lift, z: 0.03 * lift, yaw: side * 0.28 * on, pitch: -(bird ? 0.3 : 0.14) * lift, roll: side * 0.10 * lift)
        }
        (p.left, p.right) = (shoe(-1), shoe(1))
        let foot = (t * 8 - 0.5).truncatingRemainder(dividingBy: 1)
        if t > 0.1, t < 0.9, foot > 0, foot < 0.3 { p.doing = Doing(kind: .stomp, progress: foot / 0.3, strength: 0.2, side: tip > 0 ? 1 : -1, spot: tip > 0 ? .right : .left) }
        return p
    }

    /// Squat, puff the cheeks, and leap. One way, the other way, and one big one in the middle.
    static func frog(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let b = t * 8, on = ramp(t, 0, 0.08) * ramp(t, 1, 0.95)
        let leaps: [(from: Float, to: Float, height: Float, x: Float)] = [(1.0, 2.0, 0.19, m * 0.17), (3.0, 4.0, 0.19, -m * 0.17), (5.4, 6.7, 0.28, 0)]
        var fly: Float = 0, land: Float = 0, x: Float = 0, before: Float = 0, big: Float = 0
        for leap in leaps {
            let u = min(1, max(0, (b - leap.from) / (leap.to - leap.from))), air = 4 * u * (1 - u)
            p.lift += leap.height * air
            fly += air
            big = max(big, leap.height > 0.2 ? air : 0)
            land += accent(b, leap.to - 0.05, leap.to + 0.5)
            x = before + (leap.x - before) * u
            if u > 0 { p.x = x }
            before = leap.x
        }
        let puff = accent(b, 0.35, 0.95) + accent(b, 2.3, 2.95) + accent(b, 4.35, 4.85) + accent(b, 4.85, 5.35), sit = (1 - min(1, fly * 1.6)) * on
        p.squash = 0.19 * sit + 0.09 * land - 0.07 * min(1, fly) - 0.05 * puff
        p.bob = -0.02 * sit
        p.pitch = 0.10 * sit - 0.18 * min(1, fly) + 0.1 * land
        p.look = 0.045 * on
        p.pump = 0.5 * puff
        p.wing = 0.25 * on + 0.65 * min(1, fly)
        p.beak = bird ? 0.8 * puff : 0
        p.blink = 0.8 * land
        p.grin = big
        p.yaw = -m * 0.16 * (ramp(b, 0.7, 1.1) - 2 * ramp(b, 2.7, 3.1) + ramp(b, 4.4, 5)) * on
        func shoe(_ side: Float) -> Shoe {
            // Knees out, and long legs behind it in the air.
            let air = min(1, fly)
            return Shoe(x: side * (0.075 * on + 0.03 * air), y: -0.035 * air, z: -0.09 * air * (bird ? 1 : 0.7), yaw: side * (0.6 - 0.35 * air) * on, pitch: (bird ? 0.7 : 0.32) * air, roll: side * 0.15 * air)
        }
        (p.left, p.right) = (shoe(-1), shoe(1))
        return p
    }

    /// Chirp with its chest out: high steps, a neck of its own, and wings on the hips.
    static func strut(_ t: Float, mirror m: Float) -> DancePose {
        var p = DancePose()
        let on = ramp(t, 0, 0.07) * ramp(t, 1, 0.93), b = t * 8, index = Int(b.rounded(.down)), beat = b - Float(index)
        let side: Float = index.isMultiple(of: 2) ? m : -m, step = accent(beat, 0.08, 0.95)
        // The head shoots forward with the step and waits for the body.
        let neck = ramp(beat, 0.0, 0.22) * ramp(beat, 0.95, 0.4), facing = sin(2 * .pi * t) * m
        p.z = 0.10 * neck * on
        p.pitch = (-0.21 + 0.17 * neck) * on
        p.yaw = 0.52 * facing * on
        p.roll = -side * 0.10 * step * on
        p.x = 0.09 * facing * on
        p.lean = -side * 0.03 * step * on
        p.bob = (0.03 + 0.02 * step) * on
        p.squash = -0.03 * on
        p.wing = (0.42 + 0.14 * step) * on
        p.beak = 0.6 * accent(b, 3.2, 3.8) + 0.6 * accent(b, 7, 7.5)
        p.gaze = 0.03 * facing * on
        p.wink = m > 0 ? accent(b, 5, 5.7) : 0
        func shoe(_ s: Float) -> Shoe {
            let up = s == side ? step * on : 0
            return Shoe(x: -p.x, y: 0.17 * up, z: 0.13 * up, pitch: 0.55 * up - 0.7 * up * ramp(beat, 0.4, 0.8))
        }
        (p.left, p.right) = (shoe(-1), shoe(1))
        if beat > 0.9 || beat < 0.2, t > 0.1, t < 0.95 { p.doing = Doing(kind: .stomp, progress: beat > 0.9 ? (beat - 0.9) / 0.3 : (beat + 0.1) / 0.3, strength: 0.2, side: side, spot: side > 0 ? .right : .left) }
        return p
    }

    /// Chirp turns its back on you, shakes what it has there, looks over its shoulder, and shakes again.
    static func tailFeather(_ t: Float, mirror m: Float) -> DancePose {
        var p = DancePose()
        let b = t * 8, on = ramp(t, 0, 0.05) * ramp(t, 1, 0.95)
        let away = ramp(b, 0.35, 1.05) - ramp(b, 6.6, 7.3), look = ramp(b, 3, 3.35) * ramp(b, 4.5, 4.1)
        let shake = ramp(b, 1.1, 1.4) * ramp(b, 3, 2.75) + ramp(b, 4.4, 4.7) * ramp(b, 6.5, 6.2), wag = sin(2 * .pi * b * 2)
        p.turn = m * .pi * ramp(b, 0.35, 1.05) + m * .pi * ramp(b, 6.6, 7.3)
        p.lift = 0.09 * arc(b, 0.4, 1.02) + 0.10 * arc(b, 6.65, 7.3)
        p.yaw = 0.40 * wag * shake + m * 1.95 * look
        p.pitch = 0.36 * shake - 0.05 * look
        p.roll = 0.10 * wag * shake - m * 0.14 * look
        p.squash = (0.05 + 0.03 * abs(wag)) * shake + 0.09 * accent(b, 0.95, 1.4) + 0.10 * accent(b, 7.2, 7.75)
        p.lean = 0.035 * wag * shake
        p.wing = (0.85 + 0.1 * abs(wag)) * away * on
        p.wink = m > 0 ? accent(b, 3.5, 4.1) : 0
        p.grin = ramp(b, 7.2, 7.4) * ramp(b, 8, 7.8) + (m > 0 ? 0 : look)
        func shoe(_ side: Float) -> Shoe { Shoe(x: side * 0.03 * shake, y: 0.03 * max(0, wag * side) * shake, pitch: 0.25 * max(0, wag * side) * shake) }
        (p.left, p.right) = (shoe(-1), shoe(1))
        if shake > 0.5 { p.doing = Doing(kind: .wave, progress: t, strength: 0.4, side: m, spot: .chest) }
        return p
    }

    /// Stereo's fanfare: three notes on the march, the last one long, with everything it's got.
    static func trumpet(_ t: Float, mirror m: Float) -> DancePose {
        var p = DancePose()
        let b = t * 8, on = ramp(t, 0, 0.09) * ramp(t, 1, 0.92)
        let notes = [(1.0, 0.45), (2.0, 0.45), (3.0, 0.3), (3.5, 0.3), (4.0, 1.7), (6.2, 0.4)].map { (at: Float($0.0), long: Float($0.1)) }
        let blow = notes.reduce(Float(0)) { max($0, ramp(b, $1.at - 0.14, $1.at) * ramp(b, $1.at + $1.long + 0.2, $1.at + $1.long)) }
        let march = sin(.pi * b), long = ramp(b, 3.86, 4.1) * ramp(b, 5.9, 5.6)
        p.trunk = Trunk(axis: SIMD2(m, 0.20 + 0.08 * blow), reach: (0.72 + 0.28 * blow) * on, whirl: 0)
        p.pitch = (-0.09 - 0.17 * blow) * on
        p.yaw = m * 0.20 * on
        p.roll = -m * (0.05 + 0.07 * blow) * on + 0.04 * march * on
        p.squash = (0.05 - 0.10 * blow) * on
        p.bob = (0.015 + 0.04 * long) * on
        p.pump = 0.34 * blow * on
        p.look = 0.02 * blow
        p.blink = 0.85 * long
        p.grin = ramp(b, 6.8, 7.1) * ramp(b, 8, 7.7)
        p.lift = 0.05 * arc(b, 6.15, 6.75)
        if blow > 0.5 { p.doing = Doing(kind: .cheer, progress: min(1, b / 8), strength: 0.5 + 0.5 * long, side: m, spot: .tip) }
        func shoe(_ side: Float) -> Shoe {
            let up = max(0, march * side) * (1 - long) * on
            return Shoe(y: 0.075 * up, z: 0.05 * up, pitch: -0.2 * up)
        }
        (p.left, p.right) = (shoe(-1), shoe(1))
        return p
    }
}
