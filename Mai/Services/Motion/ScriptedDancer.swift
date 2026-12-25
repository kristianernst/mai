#if DEBUG
import Foundation
import simd

/// A made-up person with a known routine. The simulator has no camera, and only a
/// dancer whose every move is known can tell how quickly and how often Mai is right.
struct ScriptedDancer: Sendable {
    enum Act: String, CaseIterable, Sendable {
        case stand, nod, groove, party, jump, hops, spin, claps, wave, squat, armsUp, freeze, walk, sitDown, standUp, leave, away, back
        /// Things to lead with. `lasso` circles above the head, flat, and `circle` towards the camera.
        case circle, lasso, slide, robot, scratch, armWave, hips, kicks, highKicks, bow, openTurn, headbang, point, sprinkler, chicken, dive
        case feet
        /// The limbo.
        case lean
        /// What quick feet are easily mistaken for: a step to the side and back, a star jump, a march and a shuffle in a crowd.
        case stepTouch, starJumps, march, shuffle
        /// With the back to the phone, and facing it.
        case twerk, twerkFacing

        /// What Mai should make of it.
        var lead: DanceLead.Kind? {
            switch self {
            case .lasso: .circle
            case .highKicks: .kicks
            case .twerkFacing: .twerk
            default: DanceLead.Kind(rawValue: rawValue)
            }
        }
    }
    struct Part: Sendable { var act: Act, seconds: Double }
    struct Truth: Equatable, Sendable { var move: DanceMove, time: Double }

    var parts: [Part]
    /// In metres.
    var height: Float = 1.72, distance: Float = 2.6
    /// On a chair, with the legs behind a table.
    var isSeated = false
    /// Without a left arm.
    var hasOneArm = false
    var beat = 2.0
    /// How often the hips go up in a twerk, a second.
    var twerk = 2.0
    /// Shaking of the joints as a camera sees them, in heights of the picture.
    var jitter: Float = 0.0025
    /// How often a joint goes missing for a frame.
    var dropouts: Double = 0.01
    var aspect: Float = 0.75
    /// The view from top to bottom, in radians.
    var view: Float = 1.25

    static let show = ScriptedDancer(parts: [
        Part(act: .stand, seconds: 5), Part(act: .wave, seconds: 2.4), Part(act: .nod, seconds: 5), Part(act: .groove, seconds: 7),
        Part(act: .jump, seconds: 1.4), Part(act: .groove, seconds: 2.6), Part(act: .armsUp, seconds: 2.4), Part(act: .party, seconds: 6),
        Part(act: .spin, seconds: 1.3), Part(act: .party, seconds: 3), Part(act: .freeze, seconds: 2.2), Part(act: .party, seconds: 3.4),
        Part(act: .squat, seconds: 2), Part(act: .jump, seconds: 1.4), Part(act: .claps, seconds: 3), Part(act: .party, seconds: 8),
        Part(act: .leave, seconds: 1.5), Part(act: .away, seconds: 4), Part(act: .back, seconds: 1.5), Part(act: .groove, seconds: 4),
        Part(act: .stand, seconds: 8)
    ])

    /// Leads with everything there is, with a bit of ordinary dancing in between.
    static let leading = ScriptedDancer(parts: [Part(act: .stand, seconds: 2)] + [Act.lasso, .slide, .robot, .scratch, .armWave, .hips, .kicks, .highKicks, .bow, .openTurn, .headbang, .point, .sprinkler, .chicken, .dive, .lean]
        .flatMap { [Part(act: .groove, seconds: 3), Part(act: $0, seconds: 4.5)] } + [Part(act: .groove, seconds: 4)])

    /// For the simulator and the benches: the show, somebody who leads, a whole party, or two minutes of one thing.
    static func named(_ name: String) -> ScriptedDancer {
        switch name {
        case "lead": return .leading
        // An hour of it, for finding out what lasts.
        case "party": return ScriptedDancer(parts: (0..<60).flatMap { _ in show.parts })
        case "seated", "child":
            var dancer = ScriptedDancer(parts: [Part(act: .stand, seconds: 2), Part(act: .groove, seconds: 118)])
            if name == "seated" { (dancer.distance, dancer.isSeated) = (1.5, true) } else { (dancer.distance, dancer.height) = (2.2, 1.15) }
            return dancer
        default: return Act(rawValue: name).map { ScriptedDancer(parts: [Part(act: .stand, seconds: 2), Part(act: $0, seconds: 118)]) } ?? .show
        }
    }

    var length: Double { parts.reduce(0) { $0 + $1.seconds } }

    // MARK: - The routine

    /// One pose in metres. Hands are measured from the shoulder in arm lengths: outwards, up and forwards.
    struct Figure: Sendable {
        var x: Float = 0, z: Float = 0, hop: Float = 0, crouch: Float = 0
        var lean: Float = 0, bow: Float = 0, yaw: Float = 0
        var left = SIMD3<Float>(0.16, -0.92, 0.10), right = SIMD3<Float>(0.16, -0.92, 0.10)
        var leftFoot = SIMD2<Float>.zero, rightFoot = SIMD2<Float>.zero
        /// Where the elbows point, hips on their own, a nod, and gliding along with both feet down.
        var leftElbow = SIMD3<Float>(0.8, -0.5, -0.5), rightElbow = SIMD3<Float>(0.8, -0.5, -0.5)
        var hips: Float = 0, nod: Float = 0, glide: Float = 0
    }

    private static func ease(_ t: Double, _ a: Double, _ b: Double) -> Float {
        let u = Float(min(1, max(0, (t - a) / (b - a))))
        return u * u * (3 - 2 * u)
    }

    static let hopTimes = [0.1, 0.7, 1.3, 1.9, 2.5]
    private static let push = 0.30, rise = 0.14

    private func figure(_ act: Act, _ t: Double, of seconds: Double, clock: Double) -> Figure {
        let ease = Self.ease
        var f = Figure()
        let b = 2 * Double.pi * beat * clock
        let low = Float(0.5 + 0.5 * cos(b)), side = Float(sin(b / 2))
        func bob(_ sway: Float, _ dip: Float, arms: Float, up: Float) {
            f.x = sway * side
            f.lean = 0.55 * sway * side
            f.crouch = dip * low
            f.leftFoot = SIMD2(0.2 * sway, max(0, side) * sway * 0.45)
            f.rightFoot = SIMD2(0.2 * sway, max(0, -side) * sway * 0.45)
            let swing = Float(sin(b / 2 + 0.5)) * arms, pump = Float(cos(b)) * arms
            f.left = SIMD3(0.25 + 0.3 * abs(swing), up - 0.35 * arms * low + 0.2 * swing, 0.35 + 0.3 * pump)
            f.right = SIMD3(0.25 + 0.3 * abs(swing), up - 0.35 * arms * low - 0.2 * swing, 0.35 - 0.3 * pump)
        }
        func leap(from start: Double, height: Float) {
            let load = ease(t, start - Self.push, start - 0.09) - ease(t, start - 0.09, start)
            let hang = Double(2 * (2 * height / 9.81).squareRoot()), u = Float(min(1, max(0, (t - start) / hang)))
            let land = ease(t, start + hang, start + hang + 0.09) - ease(t, start + hang + 0.12, start + hang + 0.36)
            f.crouch = max(f.crouch, 0.42 * load + 0.34 * land)
            f.hop = max(f.hop, 4 * height * u * (1 - u))
            let swing = ease(t, start - 0.12, start + 0.12) - ease(t, start + hang * 0.6, start + hang + 0.25)
            f.left += (SIMD3(0.55, 0.62, 0.3) - f.left) * swing
            f.right += (SIMD3(0.55, 0.62, 0.3) - f.right) * swing
        }
        switch act {
        case .stand: f.x = 0.006 * Float(sin(clock * 1.1))
        case .away: f.x = 2.6
        case .freeze:
            f.left = SIMD3(0.75, 0.25, 0.25)
            f.right = SIMD3(0.4, -0.5, 0.45)
            f.lean = 0.07
            f.crouch = 0.12
        case .nod: bob(0.035, 0.06, arms: 0.12, up: -0.72)
        case .groove: bob(0.11, 0.14, arms: 0.5, up: -0.28)
        case .party: bob(0.19, 0.24, arms: 1, up: 0.42)
        case .jump: leap(from: Self.push + Self.rise, height: 0.24)
        case .hops:
            for time in Self.hopTimes { leap(from: time + Self.push, height: 0.10) }
        case .spin:
            f.yaw = 2 * .pi * ease(t, 0.15, 1.0)
            let tuck = ease(t, 0.05, 0.25) - ease(t, 0.85, 1.15)
            f.left += (SIMD3(0.1, -0.3, 0.45) - f.left) * tuck
            f.right += (SIMD3(0.1, -0.3, 0.45) - f.right) * tuck
        case .claps:
            bob(0.06, 0.10, arms: 0, up: 0)
            let open = Float(0.5 - 0.5 * cos(b))
            f.left = SIMD3(-0.28 + 0.62 * open, -0.12, 0.55)
            f.right = f.left
        case .wave:
            let up = ease(t, 0, 0.3) - ease(t, seconds - 0.35, seconds)
            f.right += (SIMD3(0.42 + 0.34 * Float(sin(2 * .pi * 2.1 * t)), 0.62, 0.2) - f.right) * up
        case .squat:
            f.crouch = 0.95 * (ease(t, 0, 0.4) - ease(t, seconds - 0.45, seconds))
            f.left = SIMD3(0.2, -0.25, 0.75)
            f.right = f.left
        case .armsUp:
            bob(0.07, 0.10, arms: 0, up: 0)
            let up = ease(t, 0, 0.32) - ease(t, seconds - 0.35, seconds)
            f.left = Figure().left + (SIMD3(0.28, 0.93, 0.05) - Figure().left) * up
            f.right = f.left
        case .walk:
            f.z = 0.7 * Float(sin(t * 0.9))
            f.x = 0.4 * Float(sin(t * 0.7))
            let step = Float(sin(t * 6))
            f.leftFoot.y = max(0, step) * 0.08
            f.rightFoot.y = max(0, -step) * 0.08
            f.crouch = 0.04 * abs(step)
            f.left.z += 0.25 * step
            f.right.z -= 0.25 * step
        case .sitDown: (f.crouch, f.bow) = (0.72 * ease(t, 0, 0.9), 0.5 * (ease(t, 0, 0.5) - ease(t, 0.5, 1.1)))
        case .standUp: (f.crouch, f.bow) = (0.72 * (1 - ease(t, 0, 0.8)), 0.5 * (ease(t, 0, 0.4) - ease(t, 0.4, 0.9)))
        case .leave: f.x = 2.6 * ease(t, 0, seconds)
        case .circle, .lasso:
            bob(0.03, 0.06, arms: 0, up: -0.8)
            let turn = 2 * Float.pi * 1.25 * Float(t), up = ease(t, 0, 0.3) - ease(t, seconds - 0.3, seconds)
            let hand = act == .circle ? SIMD3(0.18 + 0.26 * sin(turn), 0.66 + 0.24 * cos(turn), 0.12) : SIMD3(0.05 + 0.34 * sin(turn), 0.80 + 0.02 * cos(turn), 0.05 + 0.34 * cos(turn))
            f.right += (hand - f.right) * up
        case .slide:
            // To one side, a breath, and back again.
            let round = t.truncatingRemainder(dividingBy: 2.6)
            f.glide = 0.42 * (ease(round, 0.1, 1.15) - ease(round, 1.4, 2.45))
            f.lean = 0.10
            f.crouch = 0.06
            f.left = SIMD3(0.3, -0.7, 0.3 * Float(sin(t * 5)))
            f.right = SIMD3(0.3, -0.7, -0.3 * Float(sin(t * 5)))
        case .robot:
            // One hand up and one down, and every second beat the other way round.
            let swap = Float((t / 1.0).rounded(.down)).truncatingRemainder(dividingBy: 2) == 0, k = ease(t.truncatingRemainder(dividingBy: 1), 0, 0.14)
            let now: Float = swap ? 1 : -1, high = t < 1 ? now : -now + 2 * now * k
            f.left = SIMD3(0.5, 0.48 * high, 0.05)
            f.right = SIMD3(0.5, -0.48 * high, 0.05)
            f.leftElbow = SIMD3(0.9, -0.9 * high, 0)
            f.rightElbow = SIMD3(0.9, 0.9 * high, 0)
        case .scratch:
            bob(0.03, 0.06, arms: 0, up: -0.6)
            f.right = SIMD3(-0.02 + 0.20 * Float(sin(2 * .pi * 1.9 * t)), -0.42, 0.62)
            f.left = SIMD3(0.12, -0.42, 0.55)
            f.bow = 0.14
        case .armWave:
            let wave = 2 * Float.pi * 0.85 * Float(t)
            f.left = SIMD3(0.88, 0.02 + 0.28 * sin(wave), 0.05)
            f.right = SIMD3(0.88, 0.02 - 0.28 * sin(wave), 0.05)
            f.leftElbow = SIMD3(0.2, 0.9 * cos(wave), -0.2)
            f.rightElbow = SIMD3(0.2, -0.9 * cos(wave), -0.2)
        case .hips:
            f.hips = 0.10 * Float(sin(2 * .pi * 1.0 * t))
            f.crouch = 0.10
            f.left = SIMD3(0.42, -0.55, 0.2)
            f.right = SIMD3(0.42, -0.55, 0.2)
        case .kicks, .highKicks:
            let big: Float = act == .kicks ? 0.36 : 0.75, beat = t / 0.62, index = Int(beat), up = pow(max(0, Float(sin(.pi * (beat - Double(index))))), 1.5)
            let foot = SIMD2<Float>(0.75 * big * up, big * up)
            if index.isMultiple(of: 2) { f.leftFoot = foot } else { f.rightFoot = foot }
            f.lean = 0.10 * up * (index.isMultiple(of: 2) ? 1 : -1)
            f.left = SIMD3(0.5, -0.4, 0.3)
            f.right = SIMD3(0.5, -0.4, 0.3)
        case .bow: f.bow = 1.15 * (ease(t, 0, 0.55) - ease(t, seconds - 0.5, seconds))
        case .dive:
            // Arms up, down with the chest, and up again through the knees.
            let round = t.truncatingRemainder(dividingBy: 1.9), raise = ease(round, 0, 0.45) - ease(round, 0.62, 0.95), down = ease(round, 0.60, 1.0) - ease(round, 1.15, 1.75)
            f.bow = 1.2 * down - 0.10 * raise
            f.crouch = 0.35 * (ease(round, 0.75, 1.15) - ease(round, 1.25, 1.85))
            f.left += (SIMD3(0.20, 0.94, 0.12) - f.left) * raise + (SIMD3(0.16, -0.10, 0.90) - f.left) * down * (1 - raise)
            f.right = f.left
        case .openTurn:
            f.yaw = 2 * .pi * Float(t / 3.2)
            f.left = SIMD3(0.92, 0.03, 0.1)
            f.right = SIMD3(0.92, 0.03, 0.1)
        case .headbang:
            f.nod = 1.05 * pow(Float(0.5 + 0.5 * cos(2 * .pi * 1.8 * t)), 1.5)
            f.bow = 0.22 * f.nod
            f.crouch = 0.12
        case .point:
            let index = Int(t / 0.95), k = ease(t.truncatingRemainder(dividingBy: 0.95), 0, 0.22) - ease(t.truncatingRemainder(dividingBy: 0.95), 0.75, 0.95)
            let up = SIMD3<Float>(0.45, 0.84, 0.1), down = SIMD3<Float>(0.22, -0.8, 0.2)
            f.left = index.isMultiple(of: 2) ? down : down + (up - down) * k
            f.right = index.isMultiple(of: 2) ? down + (up - down) * k : down
            f.crouch = 0.08 * k
        case .sprinkler:
            let tick = Float((t * 3).rounded(.down)).truncatingRemainder(dividingBy: 6) / 6
            f.left = SIMD3(-0.10, 0.36, 0.10)
            f.leftElbow = SIMD3(1, 0.4, 0)
            f.right = SIMD3(0.86, 0.02, 0.45 * (1 - tick))
            f.yaw = -0.25 + 0.4 * tick
        case .chicken:
            let flap = Float(sin(2 * .pi * 1.7 * t))
            (f.left, f.right) = (SIMD3(0.12, -0.16, 0.25), SIMD3(0.12, -0.16, 0.25))
            f.leftElbow = SIMD3(1, -0.45 + 0.75 * flap, 0)
            f.rightElbow = f.leftElbow
            f.crouch = 0.10 + 0.08 * flap
        case .feet:
            // Heels out and in, one after the other, at the song's pace. The body only bobs.
            let turn = Float(2 * Double.pi * 0.85 * beat * t), wide = 0.055 * (0.5 - 0.5 * cos(turn))
            f.leftFoot = SIMD2(-0.02 + wide * (sin(turn / 2) > 0 ? 1.5 : 0.8), 0)
            f.rightFoot = SIMD2(-0.02 + wide * (sin(turn / 2) > 0 ? 0.8 : 1.5), 0)
            f.crouch = 0.10 + 0.03 * low
            f.x = 0.02 * side
            f.left = SIMD3(0.35, -0.55, 0.35)
            f.right = SIMD3(0.35, -0.55, 0.35)
        case .stepTouch:
            // Right foot out, the left one follows, and back again. The weight goes along.
            let go = Float(sin(b / 4))
            bob(0.05, 0.10, arms: 0.4, up: -0.3)
            f.glide = 0.16 * go
            f.leftFoot = SIMD2(0.10 * max(0, -Float(sin(b / 2))), 0.04 * max(0, side))
            f.rightFoot = SIMD2(0.10 * max(0, Float(sin(b / 2))), 0.04 * max(0, -side))
        case .starJumps:
            let open = 0.5 - 0.5 * Float(cos(b / 2)), up = abs(Float(sin(b / 2)))
            f.hop = 0.10 * up
            (f.leftFoot, f.rightFoot) = (SIMD2(0.22 * open, 0), SIMD2(0.22 * open, 0))
            f.left = SIMD3(0.4 + 0.3 * up, -0.8 + 1.6 * open, 0.05)
            f.right = f.left
        case .march:
            let step = Float(sin(b / 2))
            (f.leftFoot, f.rightFoot) = (SIMD2(0.02 * step, 0.16 * max(0, step)), SIMD2(-0.02 * step, 0.16 * max(0, -step)))
            f.x = 0.03 * step
            f.left.z += 0.35 * step
            f.right.z -= 0.35 * step
        case .shuffle:
            // Weight from one foot to the other, with small restless feet and hands in the air now and then.
            bob(0.07, 0.10, arms: 0.7, up: 0.1)
            f.leftFoot = SIMD2(0.05 * max(0, side), 0.03 * max(0, side))
            f.rightFoot = SIMD2(0.05 * max(0, -side), 0.03 * max(0, -side))
        case .lean:
            // Knees first, then the back. Small steps, and it shakes.
            let down = ease(t, 0, 0.7) - ease(t, seconds - 0.5, seconds), step = Float(sin(t * 7))
            (f.crouch, f.bow, f.z) = (0.52 * down, -0.98 * down, (0.12 + 0.05 * Float(sin(t))) * down)
            f.left += (SIMD3(0.90, 0.06 + 0.05 * step, 0.05) - f.left) * down
            f.right += (SIMD3(0.90, 0.06 - 0.05 * step, 0.05) - f.right) * down
            f.leftFoot = SIMD2(0.08, 0.02 * max(0, step)) * down
            f.rightFoot = SIMD2(0.08, 0.02 * max(0, -step)) * down
            f.lean = 0.04 * step * down
        case .twerk, .twerkFacing:
            // Hips up quickly, down on the beat. The shoulders hardly move.
            let down = ease(t, 0, 0.45) - ease(t, seconds - 0.4, seconds), up = Float(0.5 - 0.5 * cos(2 * .pi * twerk * t))
            f.yaw = act == .twerk ? .pi * down : 0
            f.crouch = (0.56 - 0.20 * up) * down
            f.bow = (0.50 + 0.20 * up) * down
            f.left += (SIMD3(0.10, -0.62, 0.62) - f.left) * down
            f.right = f.left
        case .back: f.x = 2.6 * (1 - ease(t, 0, seconds))
        }
        return f
    }

    private func part(at time: Double) -> (index: Int, local: Double) {
        var start = 0.0
        for (i, part) in parts.enumerated() {
            if time < start + part.seconds || i == parts.count - 1 { return (i, time - start) }
            start += part.seconds
        }
        return (0, 0)
    }

    func figure(at time: Double) -> Figure {
        let (i, t) = part(at: time)
        var f = figure(parts[i].act, t, of: parts[i].seconds, clock: time)
        guard i > 0, t < 0.22 else { return f }
        // Carry the last pose over. A sudden change would look like a move of its own.
        let before = parts[i - 1], old = figure(before.act, before.seconds + t, of: before.seconds, clock: time)
        let k = 1 - Self.ease(t, 0, 0.22)
        func mix(_ a: inout Float, _ b: Float) { a += (b - a) * k }
        mix(&f.hips, old.hips); mix(&f.nod, old.nod); mix(&f.glide, old.glide)
        mix(&f.x, old.x); mix(&f.z, old.z); mix(&f.crouch, old.crouch); mix(&f.lean, old.lean); mix(&f.bow, old.bow)
        f.left += (old.left - f.left) * k
        f.right += (old.right - f.right) * k
        f.leftElbow += (old.leftElbow - f.leftElbow) * k
        f.rightElbow += (old.rightElbow - f.rightElbow) * k
        f.leftFoot += (old.leftFoot - f.leftFoot) * k
        f.rightFoot += (old.rightFoot - f.rightFoot) * k
        return f
    }

    /// When each move really happens: feet leave the floor, palms touch, arms pass the head.
    var truth: [Truth] {
        var all = [Truth](), start = 0.0
        for part in parts {
            switch part.act {
            case .jump: all.append(Truth(move: .jump, time: start + Self.push + Self.rise))
            case .hops: all += Self.hopTimes.map { Truth(move: .jump, time: start + $0 + Self.push) }
            case .spin: all.append(Truth(move: .spin, time: start + 0.575))
            case .wave: all.append(Truth(move: .wave, time: start + 0.3))
            case .squat: all.append(Truth(move: .squat, time: start + 0.23))
            case .armsUp: all.append(Truth(move: .armsUp, time: start + 0.2))
            case .freeze: all.append(Truth(move: .freeze, time: start + 0.22))
            case .claps:
                var touch = (start * beat).rounded(.up) / beat
                while touch < start + part.seconds {
                    if touch > start + 0.24 { all.append(Truth(move: .clap, time: touch)) }
                    touch += 1 / beat
                }
            default: break
            }
            start += part.seconds
        }
        return all
    }

    // MARK: - From the routine to joints

    /// Joints in metres. x is to the side as in a mirror, y up from the floor, z towards the camera.
    func skeleton(at time: Double) -> [BodyPose.Joint: SIMD3<Float>] {
        let f = figure(at: time), h = height
        let thigh = 0.245 * h, shin = 0.235 * h, ankle = 0.045 * h, torso = 0.29 * h, arm = 0.165 * h
        let stand = thigh + shin + ankle - 0.012 * h
        let hips = isSeated ? 0.33 * h - 0.06 * f.crouch * h : stand - f.crouch * 0.27 * h
        let turn = simd_quatf(angle: f.yaw, axis: SIMD3(0, 1, 0))
        let spine = turn * simd_quatf(angle: -f.lean, axis: SIMD3(0, 0, 1)) * simd_quatf(angle: f.bow + 0.35 * f.crouch, axis: SIMD3(1, 0, 0))
        let sway = isSeated ? f.x * 0.25 : f.x
        let base = SIMD3(sway + f.glide, hips + f.hop, f.z - 0.10 * f.crouch * h)
        let neck = base + spine.act(SIMD3(0, torso, 0)), root = base + SIMD3(f.hips * (isSeated ? 0.4 : 1), 0, 0)
        var joints: [BodyPose.Joint: SIMD3<Float>] = [.root: root, .neck: neck]
        joints[.head] = neck + spine.act(simd_quatf(angle: f.nod, axis: SIMD3(1, 0, 0)).act(SIMD3(0, 0.105 * h, 0.05 * h)))

        /// Two bones of equal reach that bend away from a straight line.
        func bend(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ upper: Float, _ lower: Float, towards pole: SIMD3<Float>) -> (SIMD3<Float>, SIMD3<Float>) {
            var line = b - a
            let reach = min(simd_length(line), (upper + lower) * 0.998)
            line = simd_normalize(line)
            let along = (reach * reach + upper * upper - lower * lower) / (2 * reach)
            let out = simd_normalize(pole - line * simd_dot(pole, line))
            return (a + line * along + out * max(0, upper * upper - along * along).squareRoot(), a + line * reach)
        }
        func side(_ s: Float, hand: SIMD3<Float>, elbow pole: SIMD3<Float>, foot: SIMD2<Float>, _ names: [BodyPose.Joint]) {
            let shoulder = neck + spine.act(SIMD3(s * 0.105 * h, -0.02 * h, 0))
            let reach = 2 * arm
            let target = shoulder + spine.act(SIMD3(s * hand.x, hand.y, hand.z) * reach)
            let (elbow, wrist) = bend(shoulder, target, arm, arm, towards: spine.act(SIMD3(s * pole.x, pole.y, pole.z)))
            let hip = root + spine.act(SIMD3(s * 0.055 * h, 0, 0))
            let planted = turn.act(SIMD3(s * (0.075 * h + foot.x), 0, 0))
            let drift = f.act(sway) + f.glide
            let sole = SIMD3(planted.x + drift, ankle + foot.y + f.hop, planted.z + f.z)
            let (knee, heel) = bend(hip, sole, thigh, shin, towards: turn.act(SIMD3(s * 0.25, 0.1, 1)))
            for (name, point) in zip(names, [shoulder, elbow, wrist, hip, knee, heel]) { joints[name] = point }
        }
        side(-1, hand: f.left, elbow: f.leftElbow, foot: f.leftFoot, [.leftShoulder, .leftElbow, .leftWrist, .leftHip, .leftKnee, .leftAnkle])
        side(1, hand: f.right, elbow: f.rightElbow, foot: f.rightFoot, [.rightShoulder, .rightElbow, .rightWrist, .rightHip, .rightKnee, .rightAnkle])
        return joints
    }

    /// What a camera on the table would see, with its mistakes. Nobody if they left the picture.
    func pose(at time: Double, noise: inout some RandomNumberGenerator) -> BodyPose? {
        var pose = BodyPose(), visible = 0
        let turned = cos(figure(at: time).yaw) < -0.2
        let lens = 0.5 / tan(view / 2)
        let joints = skeleton(at: time)
        // In a fixed order, or the same noise would land on other joints in every run.
        for joint in BodyPose.Joint.allCases {
            guard let point = joints[joint] else { continue }
            let depth = distance - point.z
            var spot = SIMD2(aspect / 2 + lens * point.x / depth, 0.5 + lens * (point.y - 0.92) / depth)
            let inside = spot.x > 0 && spot.x < aspect && spot.y > 0 && spot.y < 1
            let hidden = isSeated && [.leftKnee, .rightKnee, .leftAnkle, .rightAnkle].contains(joint) || hasOneArm && [.leftElbow, .leftWrist].contains(joint)
            let missed = Double.random(in: 0...1, using: &noise) < dropouts || (turned && joint == .head)
            if jitter > 0 {
                spot += SIMD2(Float.random(in: -1...1, using: &noise) + Float.random(in: -1...1, using: &noise),
                              Float.random(in: -1...1, using: &noise) + Float.random(in: -1...1, using: &noise)) * jitter * 1.22
            }
            if inside { visible += 1 }
            pose[joint] = SIMD3(spot, inside && !hidden && !missed ? 0.8 : 0.1)
        }
        return visible > 4 ? pose : nil
    }
}

private extension ScriptedDancer.Figure {
    /// Feet stay put while the hips sway, and come along on a walk.
    func act(_ sway: Float) -> Float { abs(sway) > 0.24 ? sway - (sway > 0 ? 0.24 : -0.24) : 0 }
}

/// The same routines, offsets and sizes as the two- and three-person mannequin films.
struct ScriptedTroupe: Sendable {
    struct Member: Sendable {
        var dancer: ScriptedDancer
        var from = 0.0, x: Float = 0, size: Float = 1, isMirrored = false
    }

    var members: [Member]
    var aspect: Float { members.first?.dancer.aspect ?? 0.75 }

    static func named(_ name: String) -> ScriptedTroupe {
        guard name == "two" || name == "three" else { return Self(members: [Member(dancer: .named(name))]) }
        let spread: Float = name == "two" ? 0.165 : 0.235
        var cast = [Member(dancer: .show, from: 25, x: -spread),
                    Member(dancer: .leading, from: 5, x: spread, size: 0.92, isMirrored: true)]
        if name == "three" { cast.append(Member(dancer: .show, from: 11, size: 0.8)) }
        return Self(members: cast)
    }

    func bodies(at time: Double, noise: inout some RandomNumberGenerator) -> [BodyPose] {
        // Shrink each figure about its feet so everybody stands on the same floor.
        let feet = SIMD2<Float>(aspect / 2, 0.235)
        return members.compactMap { member in
            guard let pose = member.dancer.pose(at: time + member.from, noise: &noise) else { return nil }
            guard member.x != 0 || member.size != 1 || member.isMirrored else { return pose }
            var moved = BodyPose(), visible = 0
            for joint in BodyPose.Joint.allCases {
                let source = member.isMirrored ? joint.mirrored : joint
                var offset = (pose.point(source) - feet) * member.size
                if member.isMirrored { offset.x = -offset.x }
                let p = feet + offset + SIMD2(member.x, 0)
                let inside = p.x > 0 && p.x < aspect && p.y > 0 && p.y < 1
                if inside { visible += 1 }
                moved[joint] = SIMD3(p, inside ? pose[source].z : 0.1)
            }
            return visible > 4 ? moved : nil
        }
    }
}

private extension BodyPose.Joint {
    var mirrored: Self {
        switch self {
        case .head, .neck, .root: self
        case .leftShoulder: .rightShoulder
        case .leftElbow: .rightElbow
        case .leftWrist: .rightWrist
        case .leftHip: .rightHip
        case .leftKnee: .rightKnee
        case .leftAnkle: .rightAnkle
        case .rightShoulder: .leftShoulder
        case .rightElbow: .leftElbow
        case .rightWrist: .leftWrist
        case .rightHip: .leftHip
        case .rightKnee: .leftKnee
        case .rightAnkle: .leftAnkle
        }
    }
}

/// The same noise every time, so a test that fails keeps failing.
struct SteadyNoise: RandomNumberGenerator, Sendable {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
#endif
