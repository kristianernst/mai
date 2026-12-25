import simd

extension DancePose {
    /// Sixteen counts. A hop round, and behind it turns into a peach. The head comes round over the shoulder, has a look and
    /// likes it. A little shiver to try it out, then it sways from side to side, with a grin for you all along, and gives
    /// it one last bump. By the time it's back home the peach has gone, or nearly. It looks away, and winks.
    static func twerk(_ t: Float, bird: Bool, mirror m: Float) -> DancePose {
        var p = DancePose()
        let b = t * 16
        let away = ramp(b, 0.85, 1.85) * ramp(b, 13.35, 12.6), low = ramp(b, 1.6, 2.6) * ramp(b, 13.2, 12.4)
        // Side to side in two counts, and down on each of them. All of it is round, nothing snaps.
        let on = ramp(b, 5.2, 6) * ramp(b, 11.2, 10.2), sway = sin(.pi * b) * on, up = (0.5 - 0.5 * cos(2 * .pi * b)) * on
        let quick = sin(2 * .pi * 3 * b) * accent(b, 4.6, 5.7), ready = accent(b, 10.6, 11.5), bump = accent(b, 11.1, 12.3)
        let wind = accent(b, 0.05, 1.1), hop = arc(b, 0.85, 1.85), land = accent(b, 1.7, 2.5), home = arc(b, 12.6, 13.35), done = accent(b, 13.25, 13.9)

        // The same angle on either side, although the stage isn't quite straight.
        p.turn = (m * 2.82 + 0.166) * away
        p.lift = 0.09 * hop + 0.08 * home
        p.squash = 0.07 * wind + 0.06 * land + low * (0.020 - 0.022 * up) + 0.030 * ready - 0.03 * bump + 0.06 * done
        p.bob = low * (0.040 + 0.024 * up) + 0.034 * bump
        p.pitch = 0.08 * wind + 0.06 * land + low * ((bird ? 0.10 : 0.02) + 0.07 * up) + (bird ? 0.14 : 0.10) * bump
        p.yaw = -m * 0.24 * wind + 0.10 * cos(.pi * b) * on
        // The hips swing out under a head that stays where it is.
        p.roll = 0.165 * sway + 0.022 * quick
        p.lean = 0.055 * sway
        func shoe(_ s: Float) -> Shoe {
            let wide = ramp(b, 1.1, 1.8) * ramp(b, 13.3, 12.7), free = max(0, s * sway)
            return Shoe(x: s * (bird ? 0.045 : 0) * wide, y: 0.03 * (hop + home), yaw: s * 0.20 * wide, pitch: -0.10 * free)
        }
        (p.left, p.right) = (shoe(-1), shoe(1))
        // Seen from the front Stereo's would be a snout. So it looks ahead first, then the peach sinks back, and then it turns.
        p.rump = ramp(b, 1.5, 3.5) * (bird ? ramp(b, 14.3, 13.1) : ramp(b, 12.7, 11.9))
        p.fan = ramp(b, 2.6, 4.1) * ramp(b, 12.7, 11.6) * (0.90 + 0.08 * up + 0.12 * bump)
        p.wag = 0.16 * sway + 0.05 * quick

        p.neck = SIMD3(-m * 1.98 * ramp(b, 2.3, 3.9) * (bird ? ramp(b, 13.35, 12.6) : ramp(b, 12.55, 11.7)), -0.8 * p.pitch * low, -0.88 * p.roll * low + m * 0.07 * low)
        // At its own behind, and back at you.
        let peek = ramp(b, 2.9, 3.1) * ramp(b, 3.9, 3.7), innocent = accent(b, 13.4, 14.1)
        p.gaze = m * (0.03 * wind - 0.045 * peek + 0.050 * innocent)
        // The eyes sit a little higher then, where nothing bends.
        p.look = (bird ? 0.030 : 0.092) * p.rump - 0.015 * peek + 0.040 * innocent
        p.blink = 0.4 * land + accent(b, 3.4, 3.6) + 0.5 * ready
        p.grin = ramp(b, 3.8, 4.05) * ramp(b, 12.7, 12.5)
        p.wink = ramp(b, 14.1, 14.22) * ramp(b, 14.75, 14.55)
        p.wing = 0.35 * wind + 0.8 * max(hop, home) + 0.10 * low

        func tell(_ kind: DanceMoment.Kind, _ from: Float, _ long: Float, _ strength: Float, at spot: Doing.Spot = .floor) {
            if b >= from, b < from + long { p.doing = Doing(kind: kind, progress: (b - from) / long, strength: strength, side: sway < 0 ? -m : m, spot: spot) }
        }
        tell(.pose, 3.8, 0.5, 0.3, at: .behind)
        tell(.wave, 4.7, 0.8, 0.2, at: .behind)
        for beat: Float in [7, 8, 9, 10] { tell(.stomp, beat, 0.3, 0.2) }
        tell(.stomp, 12, 0.4, 0.4)
        tell(.pose, 14.15, 0.45, 0.3, at: .chest)
        return p
    }
}

/// Everything soft about a twerk. The hips go first, and the two halves follow a moment later, one just after the other,
/// like jelly that's nearly firm.
struct Rump {
    private var left = CompanionRig.Spring(), right = CompanionRig.Spring(), size = CompanionRig.Spring()
    private var round: Float = 0

    mutating func shape(_ s: inout CompanionScene, _ d: DancePose, dt: Float, snap: Bool) {
        let mix = d.mix
        guard !snap else { self = Rump(); return }
        // Critically damped, so it never grows too far and swings back.
        size.follow(SIMD4(d.rump, d.fan, d.wag, 0) * mix, frequency: 13, damping: 1, dt: dt)
        let body = simd_quatf(s.transform), at = SIMD3(s.transform.columns.3.x, s.transform.columns.3.y, s.transform.columns.3.z)
        // Whatever interrupts it, nobody sees Stereo's from the front. A quick turn still leaves it a moment to sink.
        let hidden = max(0, size.value.x) * (s.move.x > 0 ? 1 : DancePose.ramp(body.act(SIMD3(0, 0, 1)).z, 0.05, -0.85))
        round += min(8 * dt, max(-8 * dt, hidden - round))
        let there = DancePose.ramp(round, 0.15, 0.85)
        let tilt = simd_quatf(angle: d.neck.y * mix, axis: SIMD3(1, 0, 0)) * simd_quatf(angle: d.neck.z * mix, axis: SIMD3(0, 0, 1))
        let isOn = simd_reduce_max(simd_abs(size.value)) > 0.002 || round > 0.002 || simd_reduce_max(simd_abs(size.velocity)) > 0.02 || tilt.angle > 0.0005
        func swing(_ spring: inout CompanionRig.Spring, side: Float, frequency: Float) -> SIMD4<Float> {
            let rest = at + body.act(SIMD3(side * 0.26, -0.21, -0.30))
            // Nothing to see, so there's nothing to swing either.
            spring.follow(SIMD4(rest, 0), frequency: frequency, damping: 0.40, dt: dt, snap: !isOn)
            let off = body.inverse.act(SIMD3(spring.value.x, spring.value.y, spring.value.z) - rest)
            func give(_ x: Float, _ most: Float) -> Float { most * tanh(x / most) }
            // The swing comes and goes with what's there to swing.
            return SIMD4(SIMD3(give(off.x, 0.040), give(off.y, 0.045), give(off.z, 0.025)) * there, round)
        }
        let l = swing(&left, side: -1, frequency: 22), r = swing(&right, side: 1, frequency: 27)
        guard isOn else { (size, round) = (CompanionRig.Spring(), 0); return }
        (s.leftHalf, s.rightHalf) = (l, r)
        s.neck = tilt.angle > 0.0005 ? SIMD4(tilt.axis, tilt.angle) : .zero
        // Only a round one can turn its head that far.
        s.rump = SIMD4(1, d.neck.x * mix * there, s.move.x > 0 ? max(0, size.value.y) : 0, size.value.z)
    }

    /// A helmet rides up to the waist when something grows underneath it, and a tail inside it has to open less.
    func makeRoom(in s: inout CompanionScene) {
        let up = min(1, round)
        guard s.space.hasHelmet, up > 0 else { return }
        (s.space.neck.x, s.space.neck.y) = (s.space.neck.x + 0.11 * up, s.space.neck.y + 0.24 * up)
        (s.space.pinch.x, s.space.pinch.z) = (s.space.pinch.x * (1 - up), s.space.pinch.z * (1 - up))
        s.rump.z *= 0.72
    }
}
