import simd

/// What Mai knows about the person dancing. It's about movement only and lasts
/// for as long as the next frame does.
struct Dancer: Equatable, Sendable {
    var time = 0.0
    var isHere = false
    /// Right now, before energy has had time to fade.
    var isMoving = false
    /// 0 when standing still, 1 when going all out.
    var energy: Float = 0
    /// Weight to either side of the picture, -1 to 1.
    var sway: Float = 0
    /// How fast it's shifting, a second.
    var swaying: Float = 0
    /// Knees, 0 to 1.
    var crouch: Float = 0
    /// Left and right arm, 0 hanging and 1 straight up.
    var reach = SIMD2<Float>.zero
    /// -1 to 1, away from the camera and back while turning.
    var twist: Float = 0
    var bounce: Float = 0
    /// For finding a place next to them. In heights of the picture, y points up.
    var head = SIMD2<Float>(0.5, 0.8), headSize: Float = 0.1
    var centre: Float = 0.5, floor: Float = 0, width: Float = 0.2
    /// How far they've lately been to either side of that.
    var span: Float = 0
    var seesFeet = false, isClose = false
}

/// Turns joints into movement. Every length is measured in torsos, so a child
/// and a tall adult reach the same energy, near the phone or across the room.
struct DancerReader: Sendable {
    private(set) var dancer = Dancer()
    private var filters = [OneEuroFilter](repeating: OneEuroFilter(), count: BodyPose.Joint.allCases.count)
    private var seen = [Double](repeating: -10, count: BodyPose.Joint.allCases.count)
    /// The joints in the last picture, smoothed. Light can follow the hands with them.
    private(set) var body = BodyPose()
    private var torso: Float = 0, breadth: Float = 0
    private var last: Double?, arrived = 0.0, present = -10.0
    private(set) var effort: Float = 0, range: Float = 0
    private var stance = Stance(), arms = Arms(), turn = Turn(), still = Still()
    /// What they keep doing, for Mai to join in with.
    private(set) var leads = LeadReader()

    /// Reads one frame and returns the moves that became clear in it.
    mutating func read(_ sample: MotionSample, assigned: Bool = false) -> [DanceCue] {
        let dt = Float(min(0.2, sample.time - (last ?? sample.time - 1.0 / 30)))
        guard dt > 0 else { return [] }
        last = sample.time
        dancer.time = sample.time
        guard let person = assigned ? sample.bodies.first : choose(from: sample.bodies), let length = person.torso, length > 0.012 else {
            return miss(at: sample.time, dt: dt)
        }
        if assigned, sample.time - present > 0.23, torso > 0 {
            // Restart derivatives on the first frame back without repeating the arrival delay.
            forget(at: dancer.isHere ? arrived : sample.time)
        } else if !dancer.isHere, sample.time - present > 0.6 { forget(at: sample.time) }
        present = sample.time
        // Bending forwards shortens the torso in the picture, so shrink slowly.
        torso = torso == 0 ? length : torso + (length - torso) * (length > torso ? 5 : 0.6) * dt
        dancer.isHere = sample.time - arrived > 0.25
        smooth(person, at: sample.time, dt: dt)
        return measure(person, at: sample.time, dt: dt)
    }

    /// The same person as before, or whoever stands closest to the phone.
    private func choose(from bodies: [BodyPose]) -> BodyPose? {
        let isKnown = (dancer.isHere || last.map { $0 - present < 0.6 } == true) && torso > 0
        // Somebody who takes a bow is hardly longer than wide.
        let known = bodies.filter { $0.torso ?? 0 > (isKnown ? 0.012 : 0.04) }
        guard isKnown else {
            return known.max { $0.torso! < $1.torso! }
        }
        // Nobody gets far between two frames. If they're missing from this one, it
        // isn't the person behind them.
        let place = body.point(.root), reach = torso * (0.55 + 3 * Float(last! - present))
        return known.filter { simd_distance($0.point(.root), place) < reach }
            .min { simd_distance($0.point(.root), place) < simd_distance($1.point(.root), place) }
            ?? (last! - present > 0.3 ? known.max { $0.torso! < $1.torso! } : nil)
    }

    private mutating func miss(at time: Double, dt: Float) -> [DanceCue] {
        // Vision loses people for a frame or two. Keep dancing through that.
        guard time - present > 0.45 else { return [] }
        dancer.isHere = false
        dancer.energy *= exp(-dt * 2)
        (dancer.sway, dancer.swaying, dancer.crouch, dancer.twist, dancer.bounce, dancer.reach) = (0, 0, 0, 0, 0, .zero)
        dancer.isMoving = false
        leads = LeadReader()
        return []
    }

    private mutating func forget(at time: Double) {
        for i in filters.indices { filters[i].reset(); seen[i] = -10 }
        torso = 0
        breadth = 0
        effort = 0
        arrived = time
        (stance, arms, turn, still, leads) = (Stance(), Arms(), Turn(), Still(), LeadReader())
    }

    private mutating func smooth(_ next: BodyPose, at time: Double, dt: Float) {
        for joint in BodyPose.Joint.allCases {
            let i = joint.rawValue
            if next.sees(joint) {
                if time - seen[i] > 0.3 { filters[i].reset() }
                seen[i] = time
                body[joint] = SIMD3(filters[i].smooth(next.point(joint), scale: torso, dt: dt), next[joint].z)
            } else if time - seen[i] > 0.2 {
                body[joint].z = 0
            }
        }
    }

    private func speed(_ joints: BodyPose.Joint...) -> Float? {
        let known = joints.filter(body.sees)
        guard !known.isEmpty else { return nil }
        // Even a statue trembles once a camera has looked at it, more so from afar.
        let tremble: Float = 0.026
        return known.reduce(0) { $0 + max(0, simd_length(filters[$1.rawValue].pace) - tremble) / torso } / Float(known.count)
    }

    private mutating func measure(_ now: BodyPose, at time: Double, dt: Float) -> [DanceCue] {
        let neck = body.point(.neck), root = body.point(.root)
        let feet = [BodyPose.Joint.leftAnkle, .rightAnkle].filter(body.sees)
        var cues = [DanceCue]()
        func cue(_ move: DanceMove, _ strength: Float = 1, side: Float = 1) {
            cues.append(DanceCue(move: move, time: time, strength: min(1, max(0, strength)), side: side))
        }

        let core = speed(.neck, .root) ?? 0, hands = speed(.leftWrist, .rightWrist, .leftElbow, .rightElbow) ?? 0
        let legs = speed(.leftKnee, .rightKnee, .leftAnkle, .rightAnkle)
        let pace = core + 0.30 * hands + 0.24 * (legs ?? 0)
        effort += (pace - effort) * (1 - exp(-dt * (pace > effort ? 9 : 2.6)))
        // Someone on a chair goes all out with their arms. Learn how far each
        // person goes, within reason, so everyone can bring Mai to full speed.
        let least: Float = legs == nil ? 1.1 : 2.1
        if range == 0 { range = least * 1.25 }
        range += (max(least, effort * 1.05) - range) * (1 - exp(-dt * (effort > range ? 0.8 : 0.05)))
        let goal = min(1, pow(effort / range, 0.85))
        dancer.energy += (goal - dancer.energy) * (1 - exp(-dt * (goal > dancer.energy ? 8 : 1.5)))

        let hips = filters[BodyPose.Joint.root.rawValue].velocity / torso
        let chest = filters[BodyPose.Joint.neck.rawValue].velocity / torso
        // Take-off is over in a frame or two, too soon for anything smoothed.
        let lift = now.sees(.leftAnkle, .rightAnkle, .neck, .root) && feet.count == 2 ? min(now.point(.leftAnkle).y, now.point(.rightAnkle).y) : nil
        if let jump = stance.advance(neck: neck, root: root, foot: feet.map { body.point($0).y }.min(), sole: lift, torso: torso,
                                     rising: min(hips.y, chest.y), time: time, dt: dt) { cue(.jump, jump) }
        if stance.wentLow { cue(.squat, stance.crouch) }
        dancer.crouch = stance.crouch
        dancer.sway = stance.sway
        dancer.swaying = hips.x * 0.5 / 0.34 + chest.x * 0.5 / 0.34
        dancer.isMoving = pace > 0.5
        dancer.bounce = stance.drop

        if body.sees(.leftShoulder, .rightShoulder) {
            let facing = (body.point(.rightShoulder).x - body.point(.leftShoulder).x) / torso
            breadth = max(abs(facing), breadth * (1 - 0.12 * dt), 0.3)
            if turn.advance(facing / breadth, time: time) { cue(.spin) }
            dancer.twist = turn.twist
        }
        leads.advance(body, torso: torso, twist: dancer.twist, isAway: turn.isAway, crouch: dancer.crouch, speed: pace, core: core, time: time, dt: dt)
        arms.advance(body, torso: torso, time: time)
        dancer.reach = arms.reach
        if arms.wentUp { cue(.armsUp) }
        // Hands also meet when someone pulls their arms in to turn.
        if arms.clapped, dancer.twist < 0.4, !turn.isAway { cue(.clap, dancer.energy) }
        if let side = arms.waved, !leads.isCircling { cue(.wave, 1, side: side) }
        if still.advance(pace, energy: dancer.energy, time: time, dt: dt), time - stance.bent > 1.5 { cue(.freeze) }

        let head = body.sees(.head) ? body.point(.head) : neck + SIMD2(0, torso * 0.45)
        dancer.head += (head - dancer.head) * (1 - exp(-dt * 12))
        dancer.headSize = torso * 0.42
        dancer.centre = (neck.x + root.x) / 2
        dancer.seesFeet = feet.count == 2
        dancer.floor = feet.isEmpty ? root.y - torso * 1.75 : feet.map { body.point($0).y }.min()! - torso * 0.14
        dancer.width = torso * 1.1
        dancer.isClose = torso > 0.42
        return cues
    }
}

/// Hips and feet: where the weight is, how low, and when both feet leave the floor.
private struct Stance {
    private(set) var crouch: Float = 0, sway: Float = 0, drop: Float = 0, wentLow = false
    /// When the knees were last well bent. Getting up again isn't a dance.
    private(set) var bent = -10.0
    private var lowFor: Float = 0, legs: Float = 0, level: Float?, middle: Float = 0, ground: Float = 0
    private var isLow = false, jumped = -10.0

    mutating func advance(neck: SIMD2<Float>, root: SIMD2<Float>, foot: Float?, sole: Float?, torso: Float,
                          rising: Float, time: Double, dt: Float) -> Float? {
        let core = (neck + root) / 2, back = max(0.7 * torso, simd_distance(neck, root))
        guard let level else {
            self.level = core.y
            middle = core.x
            ground = foot ?? 0
            legs = foot.map { (root.y - $0) / back } ?? 0
            return nil
        }
        let height = (core.y - level) / torso
        // Down on a chair for good, or only in a squat?
        lowFor = crouch > (lowFor > 3.5 ? 0.05 : 0.3) ? lowFor + dt : 0
        let isSquat = lowFor > 0 && lowFor < 3.5
        // Follow someone who walks closer or sits down, but not a jump or a squat.
        let pace: Float = isSquat ? 0.05 : (abs(rising) > 0.7 ? 0.2 : (abs(height) > 0.25 ? 0.9 : 1.6))
        self.level = level + (core.y - level) * (1 - exp(-dt * pace))
        middle += (core.x - middle) * (1 - exp(-dt * 0.7))
        sway += (min(1, max(-1, (core.x - middle) / (0.34 * torso))) - sway) * (1 - exp(-dt * 26))
        drop = -height

        var low = max(0, -height - 0.12) / 0.75
        if let foot {
            // Both shrink alike when someone walks away, so only bent knees count.
            let length = (root.y - foot) / back
            legs = legs == 0 ? length : legs + (length - legs) * (1 - exp(-dt * (length > legs ? 3 : (lowFor > 3.5 ? 0.8 : 0.04))))
            low = max(0, 1 - length / legs - 0.05) / 0.42
        }
        crouch += (min(1, low) - crouch) * (1 - exp(-dt * 24))
        if crouch > 0.4 { bent = time }
        wentLow = !isLow && crouch > 0.55
        if crouch > 0.55 { isLow = true } else if crouch < 0.3 { isLow = false }

        var lift: Float?
        if let foot {
            let up = ((sole ?? foot) - ground) / torso
            ground += (foot - ground) * (1 - exp(-dt * (foot < ground ? 14 : (rising > 0.7 ? 0.1 : 2.2))))
            lift = up
        }
        // Both feet have to leave the floor. Without feet in the picture, only a
        // push that nobody makes by standing up counts.
        // Far away, a trembling picture alone can lift a foot by a few percent.
        let push = lift.map { rising > 1.32 && $0 > 0.072 + 0.0035 / torso && height > -0.10 } ?? (rising > 1.9 && height > 0.10)
        guard push, time - jumped > 0.38 else { return nil }
        jumped = time
        return (rising - 0.8) / 2.4
    }
}

private struct Arms {
    private(set) var reach = SIMD2<Float>.zero, wentUp = false, clapped = false, waved: Float?
    private var areUp = false, apart = -10.0, clap = -10.0, since: Double?
    private var hands = (Hand(), Hand())

    private struct Hand {
        var edge: Float = 0, heading: Float = 0, turns = [Double]()

        /// Counts how often a raised hand changes direction.
        mutating func swing(_ x: Float, isRaised: Bool, time: Double) -> Bool {
            guard isRaised else { self = Hand(); edge = x; return false }
            if heading == 0 || (x - edge) * heading > 0 {
                if heading == 0, abs(x - edge) > 0.14 { heading = x > edge ? 1 : -1 }
                if heading != 0 { edge = x }
            } else if abs(x - edge) > 0.14 {
                heading = -heading
                edge = x
                turns.append(time)
            }
            turns.removeAll { time - $0 > 1.3 }
            guard turns.count >= 2 else { return false }
            turns = []
            return true
        }
    }

    mutating func advance(_ body: BodyPose, torso: Float, time: Double) {
        (wentUp, clapped, waved) = (false, false, nil)
        func raise(_ shoulder: BodyPose.Joint, _ wrist: BodyPose.Joint) -> Float {
            guard body.sees(shoulder, wrist) else { return 0 }
            return min(1, max(0, ((body.point(wrist).y - body.point(shoulder).y) / torso + 0.05) / 0.85))
        }
        reach = SIMD2(raise(.leftShoulder, .leftWrist), raise(.rightShoulder, .rightWrist))

        if reach.min() > 0.62 {
            since = since ?? time
            if !areUp, time - since! >= 0.03 { areUp = true; wentUp = true }
        } else {
            since = nil
            if reach.min() < 0.4 { areUp = false }
        }

        if body.sees(.leftWrist, .rightWrist, .neck, .root) {
            let left = body.point(.leftWrist), right = body.point(.rightWrist)
            let gap = simd_distance(left, right) / torso
            let low = body.point(.root).y + torso * 0.22
            if gap > 0.62 { apart = time }
            if gap < 0.34, time - apart < 0.3, time - clap > 0.22, min(left.y, right.y) > low { clapped = true; clap = time; apart = -10 }
        }

        // One hand up and going from side to side. Two are just dancing.
        func swing(_ hand: inout Hand, _ wrist: BodyPose.Joint, _ elbow: BodyPose.Joint, up: Float, other: Float) -> Bool {
            guard body.sees(wrist, elbow) else { return false }
            let offset = (body.point(wrist) - body.point(elbow)) / torso
            return hand.swing(offset.x, isRaised: up > 0.12 && other < 0.05 && offset.y > 0.2, time: time)
        }
        if swing(&hands.0, .leftWrist, .leftElbow, up: reach.x, other: reach.y) { waved = -1 }
        if swing(&hands.1, .rightWrist, .rightElbow, up: reach.y, other: reach.x) { waved = 1 }
    }
}

/// Shoulders narrow, swap sides and open again as someone turns around.
private struct Turn {
    private(set) var twist: Float = 0
    private(set) var isAway = false
    private var front = -10.0

    mutating func advance(_ facing: Float, time: Double) -> Bool {
        if facing > 0.6 {
            front = time
            isAway = false
        }
        twist = isAway ? 0 : 1 - min(1, max(0, facing))
        guard facing < -0.25, !isAway else { return false }
        isAway = true
        return time - front < 0.8
    }
}

/// Stopping dead in the middle of a dance, as in a game of statues.
private struct Still {
    private var lively = -10.0, danced: Float = 0, since: Double?, isFrozen = false

    mutating func advance(_ speed: Float, energy: Float, time: Double, dt: Float) -> Bool {
        if speed > 0.6 { lively = time; isFrozen = false }
        // Getting up from a chair and standing there isn't a game.
        danced = energy > 0.38 ? min(3, danced + dt) : max(0, danced - dt * 3)
        guard speed < 0.10 else { since = nil; return false }
        since = since ?? time
        guard !isFrozen, time - since! > 0.22, time - lively < 0.75, danced > 1.6 else { return false }
        isFrozen = true
        return true
    }
}
