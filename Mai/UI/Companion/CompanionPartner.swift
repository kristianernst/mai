import Foundation
import simd

/// The person Mai is dancing with, as far as the choreography needs to know.
struct DancePartner: Equatable, Sendable {
    enum Reply: Equatable, Sendable {
        case jump, spin, clap, wave, low, cheer
        case dizzy, greet, invite
        /// Lands on another spot. The stage moves Mai while both feet are in the air.
        case hop
        /// A whole phrase out of the repertoire, or the same one for as long as they lead it.
        case step(CompanionStep), follow(CompanionStep)

        var step: CompanionStep? {
            switch self {
            case .step(let step), .follow(let step): step
            default: nil
            }
        }
        var isFollowing: Bool { if case .follow = self { true } else { false } }
    }
    struct Cue: Equatable, Sendable {
        var id: Int
        var reply: Reply
        var strength: Float = 1, side: Float = 1
    }

    /// Small variations between answers. The feet keep the same step throughout.
    enum Freestyle: CaseIterable, Sendable {
        case bodyRoll, figureEight, sideDip, shoulderRoll, sweep

        /// A four-beat loop in the same phase as the feet. Lean, rise, turn and nod.
        func motion(_ phase: Float) -> SIMD4<Float> {
            let angle = phase * .pi / 2
            let side = sin(angle), forward = cos(angle)
            switch self {
            case .bodyRoll: return SIMD4(0, -0.035 * cos(2 * angle), 0.10 * side, 0.30 * sin(2 * angle))
            case .figureEight: return SIMD4(0.068 * side, 0.032 * sin(2 * angle), 0.24 * forward, -0.11 * side)
            case .sideDip: return SIMD4(0.054 * side, -0.056 * side * side, -0.24 * side, 0.18 * side * side)
            case .shoulderRoll: return SIMD4(-0.032 * forward, 0.022 * side, 0.36 * sin(2 * angle), -0.16 * cos(2 * angle))
            case .sweep: return SIMD4(-0.048 * forward, 0.026 * side, -0.42 * forward, -0.18 * side)
            }
        }
    }

    /// A shared beat that only runs forwards, and how many of them fit in a second.
    var beats = 0.0, tempo: Float = 1.8
    var energy: Float = 0
    /// Weight to one side and turned shoulders, -1 to 1. Knees, 0 to 1.
    var sway: Float = 0, twist: Float = 0, crouch: Float = 0
    /// Each arm, 0 hanging and 1 straight up.
    var reach = SIMD2<Float>.zero
    /// Where their head is from Mai's eyes, -1 to 1 both ways.
    var gaze = SIMD2<Float>.zero
    var cue: Cue?
    var freestyle: Freestyle?
    /// Somebody leads the step Mai is in, this many times a second. 0 when it doesn't repeat, nil when nobody does.
    var lead: Float?
    /// How far Mai can go to either side before it leaves the picture, in its own units.
    var room = SIMD2<Float>(0.3, 0.3)
    var isFrozen = false, isGone = false
    /// Reduce Motion: no jumps, turns or travel. Mai sways, nods and smiles.
    var isGentle = false
}

/// Mai's half of a dance for two. Your weight, knees and arms move Mai directly, a groove on
/// the beat grows with your energy, and a clear move gets an answer on top of both.
struct PartnerDance {
    private var place = CompanionRig.Spring(), mood = CompanionRig.Spring(), arms = CompanionRig.Spring(), eyes = CompanionRig.Spring(), freestyle = CompanionRig.Spring()
    private var feet = Feet()
    private var phase: Float = 0, heard: Double?
    private var frozen: Float = 0, alone: Float = 0, search: Float = 0
    private var entered: Float = 0, clock: Float = 0
    private var answered: Int?, reply: DancePartner.Cue?, time: Float = 0
    private var player: StepPlayer?
    private var carried = DancePose(), carry: Float = 0, whip: Float = 0.17, last = DancePose()

    /// Step out, close, step back, close. Only a lifted foot travels.
    private struct Feet {
        var at = SIMD2<Float>.zero, height = SIMD2<Float>.zero
        private var from = SIMD2<Float>.zero, to = SIMD2<Float>.zero, step: Int?

        mutating func advance(_ phase: Float, width: Float, lift: Float) {
            let s = phase + 0.5, n = Int(s.rounded(.down)), u = min(1, (s - Float(n)) * 2)
            let isRight = n % 4 == 0 || n % 4 == 3, up = DancePose.accent(u, 0, 1) * lift
            if step != n {
                step = n
                (from, to) = (at, at)
                to[isRight ? 1 : 0] = n % 4 < 2 ? width : -width
            }
            at = from + (to - from) * DancePose.ramp(u, 0.04, 0.96)
            height = isRight ? SIMD2(0, up) : SIMD2(up, 0)
        }
    }

    mutating func sample(_ partner: DancePartner, genre: CompanionGenre, blink: Float, bird: Bool, dt: Float, snap: Bool) -> DancePose {
        if snap { self = PartnerDance() }
        clock += dt
        let delta = Float(partner.beats - (heard ?? partner.beats))
        heard = partner.beats
        listen(to: partner, bird: bird)

        // Stand still when they do, then slip back onto the beat without a jump.
        frozen += ((partner.isFrozen ? 1 : 0) - frozen) * (1 - exp(-dt * (partner.isFrozen ? 26 : 9)))
        alone += ((partner.isGone ? 1 : 0) - alone) * (1 - exp(-dt * 5))
        // Finish the glance when they're back.
        search = partner.isGone || alone > 0.01 ? search + dt : 0
        var behind = Float(partner.beats - partner.beats.rounded(.down)) - (phase - phase.rounded(.down))
        behind -= behind.rounded()
        phase += max(0, delta) * (1 - frozen) * (1 + min(0.5, max(-0.5, behind * 1.6)))
        if phase > 4096 { phase -= 4096 }

        let calm: Float = partner.isGentle ? 0.4 : 1
        let still = 1 - frozen
        mood.follow(SIMD4(min(calm, partner.energy) * (1 - alone), partner.crouch, partner.twist, abs(partner.sway)),
                    frequency: 17, damping: 0.95, dt: dt * still)
        place.follow(SIMD4(partner.sway, partner.room.x, partner.room.y, 0), frequency: 21, damping: 0.82, dt: dt * still)
        let both = partner.reach.min(), one = partner.reach.y - partner.reach.x
        arms.follow(SIMD4(DancePose.ramp(both, 0.45, 0.8), abs(one) > 0.45 ? one : 0, 0, 0), frequency: 20, damping: 0.68, dt: dt * still)
        eyes.follow(SIMD4(partner.gaze.x, partner.gaze.y, 0, 0), frequency: 13, damping: 0.95, dt: dt)

        var p = groove(partner, bird: bird)
        // Ease the whole trajectory through each change of move. A cue gets the
        // floor immediately and the last of this motion settles underneath it.
        let move = reply == nil && !partner.isGone && !partner.isGentle ? partner.freestyle : nil
        let strength = DancePose.ramp(mood.value.x, 0.10, 0.45)
        freestyle.follow((move?.motion(phase) ?? .zero) * strength, frequency: 15, damping: 1, dt: dt * still)
        let flow = freestyle.value
        p.lean += flow.x
        p.roll -= 2.8 * flow.x
        p.bob += flow.y
        p.squash -= 1.5 * flow.y
        p.yaw += flow.z
        p.pitch += flow.w
        p.blink = 1 - blink
        answer(&p, partner, genre: genre, bird: bird, dt: dt)
        if frozen > 0.5 { p.doing = DancePose.Doing(kind: .freeze, progress: min(1, frozen)) }
        // A statue needs the floor. Nobody freezes in mid-air.
        p.lift *= 1 - frozen
        if alone > 0.01 { look(&p) }
        if partner.isGentle { soften(&p) }
        entered = min(1, entered + dt / 0.3)
        p.mix = DancePose.ramp(entered, 0, 1)
        if carry > 0 {
            carry = max(0, carry - dt / whip)
            // Unwind what was left of a turn on top of the new one. Between two moving
            // turns the short way round can change sides.
            let k = DancePose.ramp(carry, 0, 1), turned = p.root
            let doing = p.doing
            p.blend(from: carried, amount: k)
            p.doing = doing
            p.facing = simd_slerp(simd_quatf(real: 1, imag: .zero), carried.root, k) * turned
        }
        last = p
        return p
    }

    /// Starts an answer in the very frame it's asked for.
    private mutating func listen(to partner: DancePartner, bird: Bool) {
        guard let cue = partner.cue, cue.id != answered else { return }
        answered = cue.id
        if reply != nil {
            carried = last
            carry = 1
            whip = 0.17 + 0.16 * (1 - abs(last.root.real))
        }
        reply = cue
        time = 0
        player = cue.reply.step.map { StepPlayer($0.suited(bird: bird), beats: partner.beats, tempo: partner.tempo, side: cue.side, isLed: cue.reply.isFollowing) }
    }

    private func groove(_ partner: DancePartner, bird: Bool) -> DancePose {
        var p = DancePose()
        let e = max(0, min(1, mood.value.x)), low = max(0, min(1.1, mood.value.y))
        let beat = 2 * Float.pi * phase
        let down = pow(0.5 + 0.5 * cos(beat), 1.4), up = 1 - down
        let wide = DancePose.ramp(e, 0.22, 0.6), wild = DancePose.ramp(e, 0.66, 0.96)
        // Their weight and the step share the floor. Follow them more the more they sway.
        let own = 1 - 0.55 * min(1, mood.value.w * 1.3)
        let quick = sin(beat / 2), slow = sin(beat / 4)
        let weight = (quick * (1 - wide) + slow * wide) * own * (0.25 + 0.75 * DancePose.ramp(e, 0.02, 0.3))
        let sway = place.value.x
        let breath = sin(clock * 1.7) * (1 - DancePose.ramp(e, 0.05, 0.3))
        let frac = phase - phase.rounded(.down)

        p.lean = (0.034 + 0.030 * e) * weight + 0.092 * sway
        p.bob = 0.008 * breath + (0.010 + 0.034 * e) * up * DancePose.ramp(e, 0.01, 0.1) - 0.052 * low
        p.squash = (0.004 + 0.074 * e) * down + 0.185 * low
        p.roll = -(0.050 + 0.125 * e) * weight - 0.20 * sway
        p.yaw = (0.05 + 0.20 * e) * sin(beat / 2 - 0.5) * own + 0.55 * mood.value.z
        p.pitch = (0.018 + 0.115 * e) * cos(beat - 0.42) - 0.06 * wild + 0.10 * low + 0.012 * breath
        p.lift = 0.105 * wild * DancePose.arc(frac, 0.14, 0.88)
        p.squash += 0.05 * wild * DancePose.accent(frac > 0.5 ? frac - 1 : frac, -0.12, 0.2)
        p.gaze = 0.046 * eyes.value.x + 0.012 * weight
        p.look = 0.030 * eyes.value.y
        p.yaw += 0.16 * eyes.value.x * (1 - 0.6 * e)
        p.pitch -= 0.07 * eyes.value.y * (1 - 0.6 * e)
        p.wing = 0.10 * e + 0.62 * wide * up * e + 0.3 * wild
        p.pump = 0.05 * e * (down - up)
        p.grin = wild * DancePose.accent((phase / 8) - (phase / 8).rounded(.down), 0.5, 0.94)
        // Shimmy on the way down.
        p.roll += 0.075 * min(1, low) * sin(beat * 2)
        p.lean += 0.018 * min(1, low) * sin(beat * 2 - 0.6)

        let cheer = arms.value.x, one = arms.value.y
        p.squash -= 0.085 * cheer
        p.bob += 0.050 * cheer
        p.pitch -= 0.20 * cheer
        p.look += 0.022 * cheer
        p.roll += -0.17 * one + 0.08 * cheer * quick
        p.lean += 0.035 * one
        p.wing = max(p.wing, 0.95 * cheer + 0.55 * abs(one) + 0.25 * cheer * up)
        p.pump += 0.10 * cheer * down
        p.grin = max(p.grin, min(1, max(0, cheer * 1.3 - 0.3)))

        p.x = (feet.at.x + feet.at.y) / 2
        let gap = (feet.at.y - feet.at.x) / 2
        let splay = 0.030 * min(1, low)
        func shoe(_ side: Float, _ height: Float) -> Shoe {
            let kick = height * (0.7 + 0.5 * wild)
            return Shoe(x: side * (gap + splay) + side * 0.18 * height, y: height, z: kick, yaw: side * 1.1 * height,
                        pitch: -(bird ? 3.4 : 2.7) * kick, roll: side * (0.9 * height + 1.2 * splay))
        }
        p.left = shoe(-1, feet.height.x)
        p.right = shoe(1, feet.height.y)
        p.middle.y = 0.3 * max(feet.height.x, feet.height.y)
        return p
    }

    // MARK: - Answers

    private mutating func answer(_ p: inout DancePose, _ partner: DancePartner, genre: CompanionGenre, bird: Bool, dt: Float) {
        // Feet belong to the step only while they're on it.
        let isShowing = reply?.reply.step != nil
        let e = max(0, mood.value.x)
        feet.advance(phase, width: isShowing ? 0 : (bird ? 0.10 : 0.115) * DancePose.ramp(e, 0.2, 0.85) * (partner.isGentle ? 0 : 1),
                     lift: (bird ? 0.105 : 0.075) * DancePose.ramp(e, 0.03, 0.55))
        guard let cue = reply else { return }
        time += dt * (1 - 0.92 * frozen)
        let t = time, s = cue.side
        let ramp = DancePose.ramp, accent = DancePose.accent, arc = DancePose.arc
        var end: Float = 0

        func tell(_ kind: DanceMoment.Kind, _ from: Float, _ to: Float, strength: Float = 1, spot: DancePose.Doing.Spot = .floor) {
            if t >= from, t < to { p.doing = DancePose.Doing(kind: kind, progress: (t - from) / (to - from), strength: strength, side: s, spot: spot) }
        }
        /// Fades the step out underneath an answer that has the floor to itself.
        func quiet(_ amount: Float) {
            for part in [\DancePose.lean, \.bob, \.squash, \.roll, \.yaw, \.pitch, \.lift] as [WritableKeyPath<DancePose, Float>] {
                p[keyPath: part] *= 1 - amount
            }
        }
        /// Take off almost at once. A long wind-up would arrive after their jump is over.
        func hop(at start: Float, air: Float, height: Float) -> Float {
            let u = min(1, max(0, (t - start) / air)), fly = 4 * u * (1 - u)
            let load = accent(t, max(0, start - 0.075), start + 0.04), land = accent(t, start + air - 0.02, start + air + 0.2)
            p.lift += height * fly
            p.squash += 0.115 * load + (0.06 + 0.42 * height) * land - 0.05 * fly
            p.pitch += 0.15 * load - 0.8 * height * fly + 0.17 * land
            return fly
        }

        switch cue.reply {
        case .jump:
            let air = 0.33 + 0.15 * cue.strength
            quiet(0.8 * ramp(t, 0, 0.05) * ramp(t, air + 0.34, air + 0.1))
            let fly = hop(at: 0.055, air: air, height: 0.13 + 0.15 * cue.strength)
            p.wing = max(p.wing, 0.95 * fly)
            p.grin = max(p.grin, ramp(t, 0.06, 0.16) * ramp(t, air + 0.42, air + 0.26))
            p.roll += 0.10 * s * fly
            let open = fly * cue.strength
            p.left = Shoe(x: p.left.x - 0.055 * open, y: 0.045 * open, z: 0.03 * open, yaw: -0.2 * open, pitch: -0.30 * open, roll: -0.42 * open)
            p.right = Shoe(x: p.right.x + 0.055 * open, y: 0.045 * open, z: 0.03 * open, yaw: 0.2 * open, pitch: -0.30 * open, roll: 0.42 * open)
            end = air + 0.42
        case .spin:
            quiet(ramp(t, 0, 0.06) * ramp(t, 0.9, 0.66))
            let fly = hop(at: 0.07, air: 0.46, height: 0.10)
            p.turn = s * 2 * .pi * ramp(t, 0.01, 0.60)
            p.roll -= s * 0.16 * accent(t, 0.05, 0.5) - s * 0.13 * accent(t, 0.52, 0.86)
            p.lean += s * 0.05 * accent(t, 0.5, 0.86)
            p.wing = max(p.wing, 0.9 * fly)
            p.grin = max(p.grin, ramp(t, 0.5, 0.6) * ramp(t, 1.0, 0.88))
            tell(.spin, 0.05, 0.60)
            end = 1.0
        case .dizzy:
            let k = ramp(t, 0, 0.15) * ramp(t, 2.4, 1.5)
            quiet(0.9 * k)
            p.roll += 0.21 * k * sin(t * 6.1)
            p.pitch += 0.13 * k * cos(t * 6.1)
            p.lean += 0.055 * k * sin(t * 6.1 - 0.5)
            p.gaze = 0.055 * k * sin(t * 10.5) + p.gaze * (1 - k)
            p.look += 0.028 * k * cos(t * 10.5)
            p.blink = max(p.blink, 0.62 * k)
            p.squash += 0.05 * k
            end = 2.4
        case .clap:
            let hit = accent(t, 0, 0.15)
            p.squash += (0.045 + 0.05 * cue.strength) * hit
            p.pump += 0.55 * hit
            p.pitch += 0.10 * hit
            p.lift += (0.030 + 0.03 * cue.strength) * arc(t, 0.09, 0.28)
            p.wing = max(p.wing, accent(t, 0.0, 0.3))
            tell(.clap, 0, 0.28, strength: 0.4 + 0.6 * cue.strength, spot: .chest)
            end = 0.32
        case .wave:
            let k = ramp(t, 0, 0.16) * ramp(t, 1.75, 1.5)
            quiet(0.55 * k)
            if !bird {
                let angle = s * 0.92 + 0.44 * sin(t * 13.2)
                p.trunk = Trunk(axis: SIMD2(sin(angle), cos(angle)), reach: k)
            }
            p.wing = max(p.wing, k * (0.66 + 0.34 * sin(t * 13.2)))
            p.roll += -s * 0.13 * k + 0.035 * sin(t * 13.2 - 0.7) * k
            p.lean += s * 0.03 * k
            p.pitch -= 0.06 * k
            p.grin = max(p.grin, ramp(t, 0.3, 0.42) * ramp(t, 1.5, 1.36))
            tell(.wave, 0.14, 1.6, spot: bird ? .chest : .tip)
            end = 1.75
        case .low:
            // Down with them, a wiggle, and up again with a pop.
            p.pump += 0.26 * accent(t, 0, 0.3)
            p.squash += 0.055 * accent(t, 0, 0.26)
            p.grin = max(p.grin, ramp(t, 0.2, 0.3) * ramp(t, 0.95, 0.8))
            tell(.drop, 0, 0.5, strength: 0.4)
            end = 0.95
        case .cheer:
            // Two star jumps. The trunk stays in, or it would look like a helicopter that won't start.
            quiet(0.5 * ramp(t, 0, 0.06) * ramp(t, 1.15, 0.9))
            let first = hop(at: 0.06, air: 0.32, height: 0.125), second = hop(at: 0.52, air: 0.28, height: 0.095), open = max(first, second)
            p.left = Shoe(x: p.left.x - 0.075 * open, y: 0.03 * open, z: 0.02 * open, yaw: -0.25 * open, pitch: -0.25 * open, roll: -0.5 * open)
            p.right = Shoe(x: p.right.x + 0.075 * open, y: 0.03 * open, z: 0.02 * open, yaw: 0.25 * open, pitch: -0.25 * open, roll: 0.5 * open)
            p.roll += s * (0.11 * first - 0.11 * second)
            p.pump += 0.32 * open
            p.look += 0.02 * ramp(t, 0, 0.1) * ramp(t, 1.1, 0.9)
            p.wing = max(p.wing, open)
            p.grin = max(p.grin, ramp(t, 0.05, 0.15) * ramp(t, 1.15, 1.02))
            tell(.cheer, 0.06, 0.9, spot: .chest)
            end = 1.15
        case .greet:
            quiet(0.5 * ramp(t, 0, 0.08) * ramp(t, 1.0, 0.7))
            _ = hop(at: 0.08, air: 0.27, height: 0.10)
            _ = hop(at: 0.47, air: 0.24, height: 0.065)
            p.grin = max(p.grin, ramp(t, 0.05, 0.15) * ramp(t, 1.15, 0.98))
            p.wing = max(p.wing, 0.9 * accent(t, 0, 0.9))
            end = 1.15
        case .invite:
            let k = ramp(t, 0, 0.32) * ramp(t, 2.3, 1.95)
            quiet(0.7 * k)
            p.lean += s * 0.062 * k
            p.roll += -s * 0.17 * k
            p.yaw += s * 0.20 * k
            p.pitch += 0.09 * accent(t, 0.40, 0.68) + 0.09 * accent(t, 0.78, 1.06)
            p.lift += 0.045 * arc(t, 0.56, 0.75) + 0.045 * arc(t, 0.94, 1.13)
            // Come on, then. A trunk beckons as well as a finger does.
            if !bird {
                let angle = s * (1.35 + 0.55 * sin((t - 0.4) * 9.2))
                p.trunk = Trunk(axis: SIMD2(-sin(angle), -cos(angle)), reach: ramp(t, 0.12, 0.42) * ramp(t, 2.2, 1.9))
            }
            p.wing = max(p.wing, k * (0.4 + 0.4 * max(0, sin((t - 0.3) * 9.2))))
            p.wink = accent(t, 1.36, 1.72)
            tell(.pose, 1.36, 1.7, strength: 0.3, spot: .chest)
            end = 2.3
        case .hop:
            quiet(0.7 * ramp(t, 0, 0.06) * ramp(t, 0.6, 0.45))
            let fly = hop(at: 0.07, air: 0.34, height: 0.095)
            p.roll += -s * 0.17 * fly + s * 0.09 * accent(t, 0.38, 0.62)
            p.yaw += s * 0.24 * fly
            p.wing = max(p.wing, 0.8 * fly)
            end = 0.62
        case .step, .follow:
            guard var player else { break }
            player.advance(to: partner.beats, tempo: partner.tempo, pace: cue.reply.isFollowing ? partner.lead : nil, slowed: 1 - 0.92 * frozen)
            self.player = player
            if player.hasLeft {
                reply = nil
                (carried, carry, whip) = (last, 1, 0.45)
                return
            }
            var trick = player.pose(bird: bird, style: genre)
            trick.blink = max(trick.blink, p.blink)
            // Close to the edge a step takes less ground, and never all of a sudden.
            let half = max(0.02, trick.x < 0 ? place.value.y : place.value.z) / 2, far = abs(trick.x) - half, down = trick.spine?.down ?? 0
            if trick.spine != nil {
                // Lying down it can't take less without sliding, but it can turn more towards you, away from the edge.
                let near = min(place.value.y, place.value.z), tight = down * DancePose.ramp(near, 0.24, 0.06)
                let turn = simd_quatf(angle: (trick.turn > 0 ? -0.30 : 0.30) * tight, axis: SIMD3(0, 1, 0)), at = turn.act(SIMD3(trick.x, 0, trick.z))
                (trick.x, trick.z) = (at.x + 0.07 * tight * (place.value.y < place.value.z ? 1 : -1), at.z)
                trick.facing = turn * trick.root
            } else if far > 0 { trick.x = (half + half * tanh(far / half)) * (trick.x < 0 ? -1 : 1) }
            // Whatever it's doing, it still leans and bends with them. Not lying down, and not under a burning bar.
            let free = 1 - trick.bar.spread, near = (0.5 + 0.5 * player.footing) * (1 - down) * free
            trick.lean += 0.050 * place.value.x * near
            trick.roll -= 0.11 * place.value.x * near
            trick.squash += 0.09 * max(0, min(1, mood.value.y)) * player.footing * free
            p.blend(from: trick, amount: player.amount)
            end = player.isOver ? 0 : .infinity
        }
        if t >= end { reply = nil }
    }

    /// Nobody there. Look one way, stretch, look the other way, wonder.
    private func look(_ p: inout DancePose) {
        let t = search.truncatingRemainder(dividingBy: 5.2), alone = alone * (1 - p.bar.spread)
        let first = DancePose.ramp(t, 0.15, 0.45) - DancePose.ramp(t, 1.45, 1.75)
        let second = DancePose.ramp(t, 1.75, 2.05) - DancePose.ramp(t, 3.1, 3.4)
        let side = first - second, stretch = first + second
        p.gaze = p.gaze * (1 - alone) + 0.050 * side * alone
        p.yaw += (0.46 * side - p.yaw * 0.5) * alone
        p.roll += -0.10 * side * alone
        p.lean += 0.050 * side * alone
        p.bob += (0.036 * stretch) * alone
        p.squash += (-0.045 * stretch + 0.075 * DancePose.accent(t, 3.5, 4.3)) * alone
        p.pitch += (-0.05 * stretch + 0.10 * DancePose.accent(t, 3.6, 4.6)) * alone
        p.look += 0.012 * stretch * alone
    }

    private func soften(_ p: inout DancePose) {
        (p.lift, p.turn, p.flip, p.x, p.z) = (0, 0, 0, 0, 0)
        // No fire either. What's left of the limbo is leaning back.
        (p.bar, p.candle, p.crane, p.stride) = (LimboBar(), 0, 0, 0)
        for part in [\DancePose.roll, \.yaw, \.pitch, \.lean, \.bob, \.squash, \.wing, \.pump, \.hips, \.arch, \.flat] as [WritableKeyPath<DancePose, Float>] {
            p[keyPath: part] *= 0.4
        }
        (p.left, p.right, p.middle) = (Shoe(), Shoe(), Shoe())
        p.trunk.reach = 0
        p.deck = .zero
        (p.rump, p.neck, p.fan, p.wag) = (0, .zero, 0, 0)
        // Arms only help whoever leans back.
        (p.sneakers, p.arms) = (0, p.arms * p.tucks)
        p.spine = nil
    }
}

extension DancePose {
    private static var numbers: [WritableKeyPath<DancePose, Float>] {
        [\.x, \.z, \.lift, \.squash, \.yaw, \.pitch, \.roll, \.lean, \.bob, \.gaze, \.look, \.blink, \.wing, \.grin, \.wink, \.pump, \.flap, \.flutter, \.beak, \.ruffle,
         \.left.x, \.left.y, \.left.z, \.left.yaw, \.left.pitch, \.left.roll, \.middle.y, \.middle.x, \.middle.z,
         \.right.x, \.right.y, \.right.z, \.right.yaw, \.right.pitch, \.right.roll, \.sneakers, \.arms]
        + [\.stride, \.hips, \.arch, \.flat, \.crane, \.candle, \.tucks, \.view]
        + [\.rump, \.neck.x, \.neck.y, \.neck.z, \.fan, \.wag]
    }

    /// Leaves another pose behind without unwinding a turn that's half done.
    mutating func blend(from other: DancePose, amount: Float) {
        guard amount > 0 else { return }
        facing = simd_slerp(root, other.root, amount)
        for part in Self.numbers { self[keyPath: part] += (other[keyPath: part] - self[keyPath: part]) * amount }
        deck += (other.deck - deck) * amount
        trunk = trunk.blended(with: other.trunk, amount)
        if spine != nil || other.spine != nil { spine = (spine ?? Spine()).blended(with: other.spine ?? Spine(), amount) }
        bar.blend(from: other.bar, amount: amount)
        if amount > 0.5 { doing = other.doing }
    }
}
