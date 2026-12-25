import simd

extension DancePose {
    /// What a pose is in the middle of, for the effects around it.
    struct Doing {
        enum Spot { case floor, left, right, chest, hub, tip, beak, behind }
        var kind: DanceMoment.Kind, progress: Float
        var strength: Float = 1, side: Float = 1, spot = Spot.floor
    }
}

/// Turns poses into moments. Take-off and landing come from the feet themselves, so they're
/// always where the dust is. They only last a blink and interrupt a longer moment, which
/// then goes on under the number it had.
struct MomentTeller {
    private(set) var current: DanceMoment?
    private var long: DanceMoment?, short: DanceMoment?
    private var count = 0, peak: Float = 0, isUp = false

    private static let blink: Float = 0.12

    mutating func advance(_ d: DancePose, _ s: CompanionScene, lying: SIMD3<Float>? = nil, dt: Float, snap: Bool) {
        if snap { (long, short, current, peak, isUp) = (nil, nil, nil, 0, false); return }
        long?.age += dt
        short?.age += dt
        if let age = short?.age, age > Self.blink { short = nil }

        let feet = [s.left * SIMD4(-0.3, 0, 0, 1), s.right * SIMD4(0.3, 0, 0, 1)].map { SIMD3($0.x, $0.y, $0.z) }
        let sole = min(feet[0].y, feet[1].y) + 0.52, lift = d.lift * d.mix, isOver = abs(d.flip) > 0.2 && lift < 0.14
        // Whoever lies down touches the floor somewhere else.
        let middle = lying ?? SIMD3((feet[0].x + feet[1].x) / 2, -0.52, (feet[0].z + feet[1].z) / 2)
        if !isUp, sole > 0.03, lift > 0.045, !isOver {
            (isUp, peak) = (true, lift)
            // The push tells how high it's going to be. Small bounces aren't worth any dust.
            short = moment(.takeOff, at: middle, strength: 0.6)
        } else if isUp {
            peak = max(peak, lift)
            if sole < 0.012 || lift < 0.012 {
                isUp = false
                short = moment(.land, at: middle, strength: min(1, max(0.1, (peak - 0.04) / 0.2)))
            }
        }

        if let doing = d.doing, d.mix > 0.4 {
            // Whatever somebody keeps going comes around again and is still the same moment.
            let isLasting = [.helicopter, .spin, .slide, .wave, .freeze].contains(doing.kind)
            let isNew = long?.kind != doing.kind || doing.progress < long!.progress - 0.02 && (!isLasting || doing.progress < 0.12)
            var now = isNew ? moment(doing.kind, at: .zero, strength: doing.strength, side: doing.side) : long!
            now.progress = doing.progress
            now.place = place(doing.spot, s, middle: middle, feet: feet)
            long = now
        } else {
            long = nil
        }
        current = short ?? long
    }

    private mutating func moment(_ kind: DanceMoment.Kind, at place: SIMD3<Float>, strength: Float, side: Float = 1) -> DanceMoment {
        count += 1
        return DanceMoment(id: count, kind: kind, strength: strength, side: side, place: place)
    }

    private func place(_ spot: DancePose.Doing.Spot, _ s: CompanionScene, middle: SIMD3<Float>, feet: [SIMD3<Float>]) -> SIMD3<Float> {
        func on(_ point: SIMD3<Float>) -> SIMD3<Float> {
            let p = s.transform * SIMD4(point, 1)
            return SIMD3(p.x, p.y, p.z)
        }
        switch spot {
        case .floor: return middle
        case .left: return SIMD3(feet[0].x, -0.52, feet[0].z)
        case .right: return SIMD3(feet[1].x, -0.52, feet[1].z)
        case .chest: return on(SIMD3(0, 0, 0.42))
        case .hub: return on(SIMD3(0, 0.30, 0.34))
        case .behind: return on(SIMD3(s.leftHalf.x, -0.22 + s.leftHalf.y, -0.50 + s.leftHalf.z))
        case .beak: let tip = on(SIMD3(0, 0.05, 0.47)); return SIMD3(tip.x, -0.52, tip.z)
        // The bend of the trunk as the shader draws it, without its thickness.
        case .tip:
            let reach = s.trunk.z, radius = 0.170 + 0.25 * max(0, 1 - reach), bend = 0.258 / radius
            return on(SIMD3(s.trunk.x * radius * (1 - cos(bend)) * reach, -0.179 + s.trunk.y * radius * (1 - cos(bend)) * reach, 0.36 + radius * sin(bend) * reach))
        }
    }
}
