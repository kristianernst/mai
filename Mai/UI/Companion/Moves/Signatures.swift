import simd

/// What nobody but these two can do.
extension DancePose {
    /// Stereo winds up its trunk, whirls it until it carries, hovers with dangling feet and
    /// comes down with all of its weight.
    static func helicopter(_ t: Float, mirror m: Float) -> DancePose {
        var p = DancePose()
        // Eight turns altogether. They pick up speed on the ground and lose it coming down.
        let turns: Float = 8, spinUp = (from: Float(0.10), to: Float(0.40)), spinDown = (from: Float(0.72), to: Float(0.90))
        func covered(_ t: Float) -> Float {
            let up = min(max(0, t - spinUp.from), spinUp.to - spinUp.from), down = min(max(0, t - spinDown.from), spinDown.to - spinDown.from)
            let full = min(max(0, t - spinUp.to), spinDown.from - spinUp.to)
            return up * up / (2 * (spinUp.to - spinUp.from)) + full + down - down * down / (2 * (spinDown.to - spinDown.from))
        }
        let angle = 2 * .pi * turns * covered(t) / covered(1)
        let whirl = ramp(t, spinUp.from, spinUp.to) * ramp(t, spinDown.to, spinDown.from)

        let wind = accent(t, -0.02, 0.17), off = Float(0.31), down = Float(0.875)
        let hover = ramp(t, off + 0.03, off + 0.15) * ramp(t, down - 0.02, down - 0.13)
        let fall = min(1, max(0, (t - 0.74) / (down - 0.74)))
        let height = ramp(t, off, off + 0.13) * (1 - fall * fall)
        let land = accent(t, down - 0.012, down + 0.085)
        let effort = ramp(t, 0.12, off) * ramp(t, off + 0.05, off)
        // A heavy body under a small rotor. It sways behind the turns, slower than they go.
        let sway = 2 * .pi * 2.5 * (t - off) / (down - off)

        p.lift = 0.235 * height + 0.018 * sin(sway * 2.1) * hover
        p.x = m * 0.06 * sin(sway * 0.4) * hover
        p.squash = 0.12 * wind + 0.18 * land - 0.05 * height * hover + 0.02 * effort
        p.bob = 0.045 * effort
        // Against the swing, and evenly around where you're looking from.
        p.yaw = m * (-0.30 * wind + 0.10 * effort - 0.22 * hover) + 0.13 * hover
        // The body answers every turn of the trunk. That sells the weight on its end.
        p.roll = m * (0.08 * sin(sway) * hover - 0.05 * sin(angle) * whirl)
        // Tipped back, it hangs from the trunk, which then circles higher than the eyes.
        p.pitch = 0.17 * wind - 0.12 * effort - 0.33 * hover + 0.05 * cos(angle) * whirl + 0.22 * land
        p.look = 0.045 * max(whirl, hover)
        p.grin = ramp(t, 0.47, 0.52) * ramp(t, 0.72, 0.67) + ramp(t, 0.945, 0.965)
        p.blink = 0.95 * land
        p.pump = 0.05 * whirl
        // Flatter at the top, where the eyes are.
        let high = max(0, -cos(angle))
        p.trunk = Trunk(axis: SIMD2(-m * sin(angle), -cos(angle) - 0.35 * high), reach: ramp(t, 0.015, 0.12) * ramp(t, 0.99, 0.925), whirl: m * whirl)
        if t > spinUp.from, t < down { p.doing = Doing(kind: .helicopter, progress: (t - spinUp.from) / (down - spinUp.from), side: m, spot: .hub) }

        func foot(_ side: Float) -> Shoe {
            // On tiptoe while the rotor pulls, then hanging and paddling.
            let tiptoe = effort * (0.5 + 0.5 * sin(angle * 0.5 + side * .pi / 2)), swing = sin(sway - 1.1), paddle = sin(sway * 1.9 + side * .pi / 2)
            var foot = Shoe()
            foot.x = side * 0.018 * hover - m * 0.035 * swing * hover
            foot.y = 0.045 * tiptoe - 0.04 * hover + 0.022 * paddle * hover
            foot.z = 0.07 * hover + 0.06 * paddle * hover
            foot.pitch = 0.10 * hover + 0.17 * paddle * hover - 0.1 * tiptoe
            foot.roll = -m * 0.22 * swing * hover + side * 0.10 * hover
            return foot
        }
        p.left = foot(-1)
        p.right = foot(1)
        p.middle.y = 0.02 * effort - 0.03 * hover
        p.middle.z = 0.05 * hover
        return p
    }

    /// Chirp eyes the floor, pecks it twice as if it owed something, drums across it,
    /// strikes a pose and comes down with one last peck. Eight beats, a peck on each that counts.
    static func peck(_ t: Float, mirror m: Float) -> DancePose {
        var p = DancePose()
        func at(_ beat: Float) -> Float { beat / 8 }
        /// Down like a needle, back like a spring.
        func hit(_ beat: Float, _ reach: Float = 0.26) -> Float { ramp(t, at(beat - reach), at(beat)) * ramp(t, at(beat + 0.62), at(beat + 0.12)) }
        let first = hit(1), second = hit(2), last = hit(7, 0.3), deep = first + second + last
        // Sixteenths from one side to the other.
        let drum = ramp(t, at(2.72), at(2.95)) * ramp(t, at(4.85), at(4.65)), count = (t - at(3)) * 32
        let tap = drum * pow(0.5 + 0.5 * cos(2 * .pi * count), 2), across = min(1, max(-1, (t - at(3.8)) / at(0.85)))
        let size = ramp(t, 0, at(0.35)) * ramp(t, at(0.95), at(0.7)), pose = ramp(t, at(4.8), at(5)) * ramp(t, at(6.05), at(5.75))
        let neck = accent(t, at(5.1), at(5.45)) + accent(t, at(5.5), at(5.85)), proud = ramp(t, at(7.4), at(7.65)) * ramp(t, 1, at(7.9))
        let fly = arc(t, at(6), at(6.85)), load = accent(t, at(5.72), at(6.08))
        let back = accent(t, at(0.5), at(0.95)) + accent(t, at(1.4), at(1.92)) + accent(t, at(2.5), at(2.9))

        p.pitch = 1.04 * deep + drum * 0.62 + 0.42 * tap - 0.30 * back - 0.24 * pose - 0.24 * fly - 0.17 * proud + 0.16 * load
        p.yaw = m * (0.42 * size - 0.30 * first + 0.30 * second - drum * 0.52 * across + 0.24 * pose)
        p.roll = m * (0.20 * size - 0.17 * pose + 0.10 * drum * across + 0.10 * accent(t, at(1.45), at(1.9)) - 0.08 * proud)
        p.z = 0.075 * deep + 0.05 * drum + 0.02 * tap
        p.bob = 0.03 * deep - 0.01 * drum + 0.045 * pose + 0.03 * proud
        p.squash = 0.095 * deep + 0.055 * drum + 0.03 * tap + 0.10 * load - 0.05 * pose - 0.04 * fly
        p.lean = m * (0.03 * size - 0.05 * drum * across)
        // A pigeon's neck: the head goes first, the chest catches up.
        p.z += 0.085 * neck
        p.pitch += 0.12 * neck
        p.lift = 0.155 * fly
        p.beak = 0.9 * (back * 0.6 + accent(t, at(6.1), at(7))) + 0.55 * drum * (1 - tap)
        p.wing = 0.50 * deep + 0.34 * drum + 0.75 * pose + 0.95 * fly + 0.45 * proud
        p.flap = sin(2 * .pi * 9 * (t - at(6)) / at(1))
        p.flutter = fly
        p.gaze = m * (0.045 * size - 0.02 * pose)
        p.wink = m > 0 ? accent(t, at(5.15), at(5.8)) : 0
        p.blink = max(0.8 * deep, 0.35 * drum)
        p.grin = proud
        let blows: [(beat: Float, strength: Float)] = [(1, 0.7), (2, 0.7)] + (0..<7).map { (3 + Float($0) * 0.25, 0.3) } + [(7, 1)]
        if let blow = blows.last(where: { t >= at($0.beat - 0.04) }), t < at(blow.beat + 0.22) {
            p.doing = Doing(kind: .stomp, progress: (t - at(blow.beat - 0.04)) / at(0.26), strength: blow.strength, side: m, spot: .beak)
        }

        func foot(_ side: Float) -> Shoe {
            var foot = Shoe()
            // Scraping the ground behind it, twice, before the first peck.
            let scrape = side == m ? accent(t, at(0.08), at(0.42)) + accent(t, at(0.44), at(0.78)) : 0
            foot.y = 0.05 * scrape + 0.05 * fly + (side == m ? 0.055 * pose : 0)
            foot.z = -0.15 * scrape + 0.09 * fly * side + (side == m ? 0.09 * pose : 0)
            foot.pitch = 0.6 * scrape - 0.45 * fly - (side == m ? 0.5 * pose : 0)
            foot.x = side * (0.03 * drum + 0.03 * deep + 0.05 * fly)
            foot.yaw = side * 0.22 * (deep + drum)
            return foot
        }
        p.left = foot(-1)
        p.right = foot(1)
        return p
    }

    /// Chirp in the air. Wings too fast to see, small quick circles, feet that have no idea,
    /// and a landing it didn't plan.
    static func hummingbird(_ t: Float, mirror m: Float) -> DancePose {
        var p = DancePose()
        let load = accent(t, 0.0, 0.17), buzz = ramp(t, 0.05, 0.12) * ramp(t, 0.92, 0.86)
        let fall = min(1, max(0, (t - 0.75) / 0.12)), up = ramp(t, 0.145, 0.29) * (1 - fall * fall), land = accent(t, 0.862, 0.95)
        let hover = ramp(t, 0.18, 0.34) * ramp(t, 0.80, 0.68), around = 2 * .pi * (t - 0.40) / 0.24
        // It leans into the circle and looks where it's going.
        let x = sin(around), z = cos(around)
        p.lift = 0.255 * up + (0.022 * sin(around * 2) + 0.012 * sin(around * 5)) * hover
        p.x = m * 0.125 * x * hover
        p.z = 0.09 * z * hover
        p.yaw = m * 0.42 * z * hover
        p.roll = -m * 0.25 * z * hover + m * 0.05 * sin(around * 5) * hover
        p.pitch = 0.18 * load - 0.20 * up + 0.12 * x * hover + 0.20 * land
        p.squash = 0.12 * load - 0.05 * up + 0.17 * land
        p.bob = 0.02 * sin(2 * .pi * 25 * t) * buzz * (1 - up)
        p.wing = 0.55 * load + buzz * (0.88 + 0.07 * sin(2 * .pi * 25 * t))
        p.flap = sin(2 * .pi * 75 * t)
        p.flutter = buzz
        p.gaze = m * 0.05 * z * hover
        p.look = 0.03 * hover
        p.beak = 0.7 * accent(t, 0.15, 0.27) + 0.6 * accent(t, 0.74, 0.86)
        p.blink = 0.95 * land
        p.grin = ramp(t, 0.42, 0.47) * ramp(t, 0.72, 0.67) + ramp(t, 0.945, 0.965)
        if t > 0.10, t < 0.87 { p.doing = Doing(kind: .helicopter, progress: (t - 0.10) / 0.77, strength: 0.7, side: m, spot: .chest) }
        func foot(_ side: Float) -> Shoe {
            let paddle = sin(around * 3 + side * .pi / 2)
            return Shoe(x: side * 0.02 * hover - m * 0.04 * z * hover, y: -0.03 * hover + 0.03 * paddle * hover, z: -0.05 * hover + 0.07 * paddle * hover,
                        pitch: 0.35 * hover + 0.35 * paddle * hover, roll: side * 0.12 * hover - m * 0.2 * z * hover)
        }
        p.left = foot(-1)
        p.right = foot(1)
        return p
    }
}
