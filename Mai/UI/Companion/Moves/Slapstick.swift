import simd

/// Things only somebody round and furry gets away with.
extension DancePose {
    /// A leap with big plans that ends as a pancake. It blinks, thinks about it, and pops back.
    static func splat(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let b = t * 8, up = min(1, max(0, (b - 1) / 1.3)), fly = 4 * up * (1 - up)
        let load = accent(b, 0.45, 1.1), hit = ramp(b, 2.24, 2.36), rise = ramp(b, 5.5, 5.72), flat = hit * (1 - rise)
        // Pudding, for a moment.
        let since = max(0, b - 2.3), wobble = exp(-since * 2.3) * cos(since * 15) * hit
        let pop = min(1, max(0, (b - 5.6) / 0.8)), hop = 4 * pop * (1 - pop), doubt = accent(b, 4.6, 5.45)
        p.lift = (bird ? 0.24 : 0.27) * fly + 0.13 * hop
        p.squash = 0.13 * load - 0.08 * fly + flat * (0.44 + 0.10 * wobble - 0.05 * doubt) - 0.10 * hop + 0.09 * accent(b, 6.35, 6.9)
        p.pitch = -0.12 * load - 0.30 * fly * (1 - up) + 0.34 * fly * up + 0.05 * flat
        p.bob = -0.05 * flat
        p.wing = 0.95 * max(fly, flat) + 0.6 * hop
        p.gaze = m * 0.05 * (ramp(b, 3.3, 3.5) - 2 * ramp(b, 4.0, 4.2) + ramp(b, 4.7, 4.9))
        p.look = 0.05 * flat
        p.blink = accent(b, 2.25, 2.7) + accent(b, 3.0, 3.25) + accent(b, 3.7, 3.95)
        p.grin = ramp(b, 0.9, 1.2) * ramp(b, 2.2, 2) + ramp(b, 6.1, 6.4) * ramp(b, 7.9, 7.6)
        p.pump = -0.25 * flat + 0.2 * hop
        p.roll = m * 0.09 * hop
        if hit > 0, b < 3.2 { p.doing = Doing(kind: .drop, progress: min(1, (b - 2.24) / 0.96), strength: 1, side: m) }
        func shoe(_ side: Float) -> Shoe {
            Shoe(x: side * (0.05 * fly + 0.115 * flat + 0.04 * hop), y: 0.03 * fly, z: 0.05 * fly + 0.05 * flat, yaw: side * (0.2 * fly + 0.75 * flat),
                 pitch: -0.4 * fly - 0.18 * flat, roll: side * 0.35 * fly)
        }
        (p.left, p.right) = (shoe(-1), shoe(1))
        return p
    }

    /// Winds itself up and lets go. As it slows down it tips over more and more, like a coin on a table.
    static func top(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let wind = accent(t, 0, 0.17), go = min(1, max(0, (t - 0.12) / 0.68)), turns: Float = 5
        // Fast at once, slower and slower.
        let spun = (1 - pow(1 - go, 2.1)), turn = m * 2 * .pi * turns * spun, speed = pow(1 - go, 1.1) * ramp(go, 0, 0.09)
        let tilt = 0.30 * ramp(go, 0.28, 0.85) * ramp(t, 0.93, 0.80), around = turn * 0.62 + 9 * go * go
        p.turn = turn
        // The tilt goes around in the room, whichever way it's facing.
        p.pitch = tilt * cos(around - turn) - 0.10 * wind
        p.roll = tilt * sin(around - turn) + m * 0.10 * wind
        p.yaw = -m * 0.55 * wind
        p.squash = 0.12 * wind - 0.07 * speed + 0.05 * accent(t, 0.78, 0.92)
        p.bob = 0.05 * speed
        p.x = m * 0.05 * sin(around) * tilt * 3
        p.wing = 0.9 * speed + 0.2 * tilt
        let daze = ramp(t, 0.78, 0.84) * ramp(t, 1, 0.94)
        p.blink = 0.55 * daze
        p.gaze = 0.05 * sin(t * 60) * daze
        p.grin = ramp(go, 0.02, 0.1) * ramp(go, 0.5, 0.4)
        if go > 0, go < 0.9 { p.doing = Doing(kind: .spin, progress: go, strength: 1, side: m) }
        func shoe(_ side: Float) -> Shoe { Shoe(x: -side * (bird ? 0.10 : 0.05) * ramp(go, 0, 0.1) * ramp(t, 0.9, 0.78), y: 0.02 * speed, yaw: -m * 0.3 * speed, pitch: 0.15 * speed) }
        (p.left, p.right) = (shoe(-1), shoe(1))
        return p
    }

    /// Over the shoulder, over the head, and back on its feet. Then the same way home.
    static func cartwheel(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let b = t * 8, first = ramp(b, 1.0, 3.0), second = ramp(b, 4.6, 6.6), load = accent(b, 0.3, 1.2) + accent(b, 3.9, 4.8)
        let turned = first - second, speed = accent(b, 1.0, 3.0) + accent(b, 4.6, 6.6), land = accent(b, 2.9, 3.6) + accent(b, 6.5, 7.2)
        p.flip = -m * 2 * .pi * turned
        // It rolls on its own outline, so it's never above the floor and never in it.
        p.lift = max(0, support(p.flip, bird: bird) - 0.52) + 0.02 * speed
        p.x = m * (-0.17 * ramp(b, 0, 0.9) + 0.34 * turned + 0.17 * ramp(b, 6.8, 7.8))
        p.squash = 0.10 * load + 0.09 * land
        p.roll = m * 0.17 * accent(b, 0.3, 1.2) - m * 0.17 * accent(b, 3.9, 4.8)
        p.yaw = m * 0.10 * load
        p.wing = 0.95 * speed + 0.3 * load
        p.blink = 0.9 * land
        p.grin = ramp(b, 3.2, 3.4) * ramp(b, 4.3, 4.1) + ramp(b, 6.9, 7.1) * ramp(b, 7.9, 7.7)
        if speed > 0.02 { p.doing = Doing(kind: .spin, progress: b < 4 ? min(1, max(0, (b - 1) / 2)) : min(1, max(0, (b - 4.6) / 2)), strength: 0.7, side: b < 4 ? m : -m) }
        func shoe(_ side: Float) -> Shoe {
            Shoe(x: side * 0.05 * speed, y: 0.02 * speed, z: side * 0.07 * speed, pitch: -side * 0.25 * speed, roll: side * 0.12 * speed)
        }
        (p.left, p.right) = (shoe(-1), shoe(1))
        return p
    }

    /// Distance from the middle to the floor when it lies on its side or stands on its head.
    /// Elliptical sections fitted to the mesh in the roll plane: feet, tuft, tail and body, or heel, pad and both lobes.
    static func support(_ flip: Float, bird: Bool) -> Float {
        let s = sin(flip), c = cos(flip), side = abs(s)
        func radius(_ x: Float, _ y: Float) -> Float { (x * x + y * y).squareRoot() }
        if bird {
            return max(0.219 * side + 0.429 * c + radius(0.137 * s, 0.091 * c), -0.128 * s - 0.570 * c + 0.036, -0.36 * s - 0.28 * c + 0.081, 0.490 - 0.028 * c)
        }
        return max(0.348 * side + 0.340 * c + radius(0.221 * s, 0.180 * c), 0.565 * side + 0.028 * c + radius(0.093 * s, 0.137 * c),
                   0.235 * s - 0.310 * c + radius(0.252 * s, 0.217 * c), -0.310 * s - 0.211 * c + radius(0.230 * s, 0.185 * c))
    }

    /// A wet dog, from the nose down. What's left is a ball of fluff.
    static func shake(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let head = ramp(t, 0.14, 0.24) * ramp(t, 0.66, 0.5), hips = ramp(t, 0.26, 0.38) * ramp(t, 0.80, 0.64), quick = 2 * .pi * t * 15
        let ready = accent(t, 0, 0.2), puff = ramp(t, 0.62, 0.72) * ramp(t, 1, 0.88)
        p.yaw = m * (0.40 * sin(quick) * head)
        p.roll = m * (0.16 * sin(quick - 0.9) * head + 0.10 * sin(quick - 2) * hips)
        p.lean = 0.03 * sin(quick - 2.2) * hips
        p.pitch = 0.13 * ready + 0.16 * head - 0.08 * puff
        p.squash = 0.08 * ready + 0.05 * head - 0.045 * puff
        p.bob = 0.02 * head + 0.03 * puff
        p.blink = 0.95 * max(head, 0.8 * hips)
        p.ruffle = max(0.9 * head, hips) + 0.75 * puff
        p.wing = 0.35 * head + 0.55 * puff
        p.pump = 0.14 * sin(quick - 1.4) * head
        p.grin = puff
        func shoe(_ side: Float) -> Shoe { Shoe(x: side * 0.025 * max(head, hips), y: 0.02 * max(0, sin(quick / 2 - 1) * side) * hips, yaw: side * 0.15 * hips) }
        (p.left, p.right) = (shoe(-1), shoe(1))
        if t > 0.24, t < 0.6 { p.doing = Doing(kind: .spin, progress: (t - 0.24) / 0.36, strength: 0.4, side: m, spot: .chest) }
        if t > 0.66, t < 0.8 { p.doing = Doing(kind: .pose, progress: (t - 0.66) / 0.14, strength: 0.4, side: m, spot: .chest) }
        return p
    }

    /// Two cocky steps, and there was something on the floor.
    static func slip(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let b = t * 8, cocky = ramp(b, 0, 0.3) * ramp(b, 2.0, 1.75), step = sin(.pi * b * 1.15)
        // Feet first, then everything else. Down on the tail, one bounce, and it sits there.
        let gone = ramp(b, 1.85, 2.3), u = min(1, max(0, (b - 1.95) / 1.05)), fly = 4 * u * (1 - u), hit = accent(b, 2.92, 3.5), bounce = arc(b, 3.15, 3.55)
        let sit = ramp(b, 2.2, 2.9) * ramp(b, 6.1, 5.65), up = arc(b, 5.75, 6.5), stars = ramp(b, 3.3, 3.6) * ramp(b, 5.1, 4.8)
        p.x = m * (0.05 * ramp(b, 0, 1.8) - 0.05 * ramp(b, 5.8, 6.4))
        p.lift = 0.15 * fly + 0.035 * bounce + 0.14 * up
        p.pitch = -0.13 * cocky - (bird ? 0.80 : 1.02) * gone * (1 - ramp(b, 2.75, 3.3)) - 0.50 * sit * ramp(b, 2.75, 3.3) + 0.10 * hit
        p.roll = 0.13 * step * cocky + m * 0.12 * fly + 0.10 * sin(b * 5) * stars
        p.yaw = m * 0.18 * cocky + 0.12 * sin(b * 5 + 1.4) * stars
        p.squash = 0.17 * hit + 0.06 * sit + 0.09 * accent(b, 6.4, 6.9)
        p.bob = (bird ? 0.02 : -0.05) * sit
        p.z = -0.06 * sit
        p.lean = 0.03 * step * cocky
        p.wing = 0.3 * cocky + 0.95 * fly + 0.35 * sit + 0.6 * up
        p.grin = cocky + ramp(b, 6.5, 6.7) * ramp(b, 7.9, 7.6)
        p.blink = 0.9 * hit + 0.5 * stars
        p.gaze = 0.05 * sin(b * 9) * stars + m * 0.04 * accent(b, 5, 5.7)
        p.look = 0.03 * gone * (1 - sit)
        if b > 1.9, b < 2.5 { p.doing = Doing(kind: .slide, progress: (b - 1.9) / 0.6, strength: 0.8, side: m, spot: m > 0 ? .right : .left) }
        if hit > 0.05, b < 3.4 { p.doing = Doing(kind: .drop, progress: (b - 2.9) / 0.6, strength: 0.8, side: m) }
        func shoe(_ side: Float) -> Shoe {
            let march = max(0, step * side) * cocky, kick = gone * (1 - ramp(b, 2.8, 3.3)), rest = sit * ramp(b, 2.8, 3.3)
            let reach: Float = bird ? 1 : 0.7
            return Shoe(x: side * (0.04 * kick + 0.05 * rest), y: 0.07 * march + 0.17 * kick * reach + (bird ? 0.075 : 0.03) * rest, z: 0.05 * march + 0.22 * kick * reach + 0.14 * rest * reach,
                        yaw: side * 0.25 * rest, pitch: -0.25 * march - 1.0 * kick * reach - 0.75 * rest * reach, roll: side * 0.2 * kick)
        }
        (p.left, p.right) = (shoe(-1), shoe(1))
        return p
    }

    /// One little hop, and then it takes a while until all of it has stopped.
    static func jelly(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let fly = arc(t, 0.06, 0.24), load = accent(t, 0, 0.12), since = max(0, t - 0.235), fade = exp(-since * 4.6) * ramp(t, 0.225, 0.245) * ramp(t, 1, 0.88)
        let wave = 2 * .pi * since * 7.5
        p.lift = 0.10 * fly
        p.squash = 0.10 * load + 0.19 * cos(wave) * fade - 0.03 * fly
        p.roll = m * 0.17 * sin(wave * 0.5) * fade
        p.lean = m * 0.05 * sin(wave * 0.5 - 0.7) * fade
        p.yaw = m * 0.10 * sin(wave * 0.5 - 1.4) * fade
        p.pump = 0.30 * cos(wave - 1.2) * fade
        p.blink = 0.8 * accent(t, 0.22, 0.32)
        p.gaze = m * 0.03 * sin(wave * 0.5) * fade
        p.wing = 0.6 * fly + 0.35 * abs(sin(wave * 0.5)) * fade
        p.grin = ramp(t, 0.55, 0.62) * ramp(t, 1, 0.93)
        func shoe(_ side: Float) -> Shoe { Shoe(x: side * 0.04 * max(0, cos(wave)) * fade, y: 0.02 * max(0, sin(wave * 0.5) * side) * fade) }
        (p.left, p.right) = (shoe(-1), shoe(1))
        return p
    }

    /// Ah. Ah. And then it's standing a bit further back.
    static func sneeze(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let b = t * 8, one = accent(b, 0.7, 1.9), two = ramp(b, 2.1, 3.5) * ramp(b, 4.03, 3.93), blast = ramp(b, 3.93, 4.07) * ramp(b, 5.2, 4.45), hold = ramp(b, 3.2, 3.7) * ramp(b, 4, 3.9)
        let back = ramp(b, 4.0, 4.55) * ramp(b, 7.6, 6.9), shy = ramp(b, 5.2, 5.5) * ramp(b, 6.7, 6.4)
        p.pitch = -0.14 * one - 0.30 * two + 0.72 * blast + 0.03 * sin(b * 40) * hold
        p.squash = -0.03 * one - 0.075 * two + 0.17 * blast
        p.bob = 0.02 * one + 0.045 * two
        p.z = -0.20 * back
        p.lift = 0.07 * arc(b, 4.0, 4.6) + 0.03 * arc(b, 6.9, 7.3)
        p.roll = m * (0.05 * one - 0.07 * two + 0.10 * shy)
        p.yaw = m * 0.22 * shy
        p.blink = 0.45 * one + 0.8 * two + blast
        p.gaze = m * 0.05 * shy
        p.ruffle = blast
        p.pump = 0.10 * two + 0.4 * blast
        p.wing = 0.25 * one + 0.5 * two + 0.95 * blast
        p.grin = ramp(b, 6.9, 7.1) * ramp(b, 7.95, 7.7)
        if bird { p.beak = 0.35 * one + 0.8 * two * (1 - hold) + blast }
        else {
            // The trunk rises with every breath, and shoots straight at you.
            p.trunk = Trunk(axis: SIMD2(m * 0.7 * (one + two), 0.35 * (one + two) - 0.25 * blast), reach: max(0.62 * ramp(b, 0.6, 1.2) * ramp(b, 5.4, 4.8), 0.95 * two, blast), whirl: 0)
        }
        if blast > 0.05 { p.doing = Doing(kind: .drop, progress: min(1, (b - 3.93) / 1.27), strength: 0.7, side: m, spot: .chest) }
        func shoe(_ side: Float) -> Shoe { Shoe(x: side * 0.03 * blast, y: 0.02 * two * (side == m ? 1 : 0), pitch: 0.1 * blast) }
        (p.left, p.right) = (shoe(-1), shoe(1))
        return p
    }
}
