import CoreVideo
import Foundation
import simd

/// One camera picture with the outline of the people in it and where the dancer is. All of it is from the same moment.
/// It lives in memory for as long as it's on screen.
struct SpaceDancer: @unchecked Sendable {
    /// The camera's own buffer, upright and not mirrored.
    var picture: CVPixelBuffer
    /// Everybody in it, 0 room and 1 person, not mirrored either. Nil when there's no telling.
    var matte: CVPixelBuffer?
    /// Joints as they are on screen, mirrored, in heights of the picture.
    var bodies: [BodyPose] = []
    /// When the light reached the camera, on the clock of `CACurrentMediaTime`.
    var time = 0.0
    var place = Place()
    /// The focused dancer is always first in the shader. These are the others.
    var others = [Place]()

    /// Where the dancer is, calmed a little. The same one Juju dances with. In heights of the picture, mirrored, y up.
    struct Place: Equatable, Sendable {
        /// Rises and falls softly, 0 to 1.
        var presence: Float = 0
        var middle = SIMD2<Float>(0.375, 0.5), tall: Float = 0.7
        var head = SIMD2<Float>(0.375, 0.8), headSize: Float = 0.06
        /// xy and how fast, in heights a second.
        var left = SIMD3<Float>(0.3, 0.4, 0), right = SIMD3<Float>(0.45, 0.4, 0)
        var leftWay = HandWay(), rightWay = HandWay()
        var leftFoot = SIMD2<Float>(0.33, 0.15), rightFoot = SIMD2<Float>(0.42, 0.15)
        /// What they stand on. It stays where it is while they jump.
        var floor: Float = 0.14
    }

    var aspect: Float { Float(CVPixelBufferGetWidth(picture)) / Float(CVPixelBufferGetHeight(picture)) }
    var presence: Float { place.presence }

    var pose: Pose { Pose(place: place, aspect: aspect, time: time, bodies: bodies, others: others) }
    func fill(_ frame: inout SpaceFrame) { pose.fill(&frame) }

    static func scale(_ picture: Float, _ view: Float) -> Float { picture > view ? 1 : view / picture }

    /// All the stage keeps once the GPU has copied the camera buffers.
    struct Pose: Sendable {
        let place: Place, aspect: Float, time: Double, bodies: [BodyPose]
        var others = [Place]()
        var presence: Float { place.presence }
        /// The same moment with nobody in it. Only the floor stays where it was.
        var empty: Pose {
            var place = Place()
            place.floor = self.place.floor
            return Pose(place: place, aspect: aspect, time: time, bodies: [])
        }
    }
}

extension SpaceDancer.Pose {
    /// Needs `frame.view.x`, the shape of the view, which the picture fills and may lose its sides in.
    func fill(_ frame: inout SpaceFrame) {
        let k = SpaceDancer.scale(aspect, frame.view.x)
        func at(_ p: SIMD2<Float>) -> SIMD2<Float> { (p - SIMD2(aspect / 2, 0.5)) * k }
        let middle = at(place.middle), head = at(place.head)
        frame.dancer = SIMD4(middle.x, middle.y, place.tall * k, place.presence)
        frame.head = SIMD4(head.x, head.y, place.headSize * k, 0)
        for (i, hand) in [place.left, place.right].enumerated() { frame.hands[i] = SIMD4(lowHalf: at(SIMD2(hand.x, hand.y)), highHalf: SIMD2(hand.z * k, 0)) }
        let group = [place] + others.prefix(3)
        var raised: Float = 0, visible: Float = 0
        for (slot, person) in group.enumerated() {
            if !others.isEmpty, person.presence > 0 {
                frame.heads[slot] = SIMD4(lowHalf: at(person.head), highHalf: SIMD2(person.headSize * k, person.presence))
                frame.steps[slot] = SIMD4(lowHalf: at(person.leftFoot), highHalf: at(person.rightFoot))
                visible += person.presence
            }
            for (i, trail) in [person.leftWay, person.rightWay].enumerated() {
                let marks = trail.marks(at: time)
                if let hand = trail.now, time - hand.time < 0.15, hand.at.y > person.head.y { raised += person.presence }
                for n in 0..<HandWay.places {
                    var spot = SIMD4<Float>(0, 0, -1, 0)
                    if n < marks.count, let mark = marks[n] {
                        let p = at(mark.at), age = Float(max(0, time - mark.time))
                        spot = SIMD4(p.x, p.y, age, mark.speed * k)
                    }
                    frame.trail[(slot * 2 + i) * HandWay.places + n] = spot
                }
            }
        }
        if visible > 0 {
            frame.people.x = Float(group.count)
            frame.people.y = raised / (visible * 2)
        }
        for h in 0..<8 {
            var box = SIMD4<Float>(1, 1, -1, -1), first = true
            for n in 0..<HandWay.places {
                let q = frame.trail[h * HandWay.places + n]
                guard q.z >= 0 else { continue }
                box = first ? SIMD4(q.x, q.y, q.x, q.y) : SIMD4(min(box.x, q.x), min(box.y, q.y), max(box.z, q.x), max(box.w, q.y))
                first = false
            }
            frame.reach[h] = box
        }
        frame.feet = SIMD4(lowHalf: at(place.leftFoot), highHalf: at(place.rightFoot))
        frame.veil.w = at(SIMD2(0, place.floor)).y
    }
}

/// The solo camera path keeps its original smoothing and follows raw wrists.
struct SpaceTracker: Sendable {
    private var reader = DancerReader(), track = SpaceTrack()

    mutating func see(_ sample: MotionSample) -> SpaceDancer.Place {
        _ = reader.read(sample)
        let body = reader.body, root = body.point(.root)
        let observed = sample.bodies.min { simd_distance($0.point(.root), root) < simd_distance($1.point(.root), root) }
        return track.see(body, observed: observed, at: sample.time)
    }
}

/// One pair of trails per identity, independent of Vision's ordering and whose turn it is.
private struct SpaceTrack: Sendable {
    private var place = SpaceDancer.Place(), last: Double?, seen = -10.0

    init(established: Bool = false) {
        // The group reader already waited for a stable torso. Joining a second
        // dancer mustn't fade out the person who was there all along.
        if established { place.presence = 1 }
    }

    mutating func see(_ body: BodyPose, observed: BodyPose?, at time: Double) -> SpaceDancer.Place {
        let dt = Float(min(0.1, max(0.001, time - (last ?? time - 1.0 / 30)))), isNew = last == nil || place.presence < 0.02
        last = time
        let isHere = observed != nil && body.sees(.neck, .root)
        if isHere { seen = time }
        // Vision loses people for a picture or two. That isn't leaving.
        if isHere { place.presence = min(1, place.presence + dt / 0.3) } else if time - seen > 0.12 { place.presence = max(0, place.presence - dt / 0.26) }
        guard isHere, let person = observed else {
            (place.left.z, place.right.z) = (place.left.z * exp(-dt * 6), place.right.z * exp(-dt * 6))
            place.leftWay.see(nil, scale: 0.2, at: time)
            place.rightWay.see(nil, scale: 0.2, at: time)
            return place
        }
        func ease(_ rate: Float) -> Float { isNew ? 1 : 1 - exp(-dt * rate) }
        let neck = body.point(.neck), root = body.point(.root), torso = max(0.03, body.torso ?? 0.2)
        place.middle = (neck + root) / 2
        let head = body.sees(.head) ? body.point(.head) + SIMD2(0, torso * 0.07) : neck + SIMD2(0, torso * 0.45)
        place.head += (head - place.head) * ease(22)
        place.headSize += (torso * 0.27 - place.headSize) * ease(3)
        /// Light comes from the fingers, a little further on than the wrist. The hand itself is the wrist.
        func hand(_ elbow: BodyPose.Joint, _ wrist: BodyPose.Joint, _ way: inout HandWay, _ old: SIMD3<Float>) -> SIMD3<Float> {
            let reach = person.sees(elbow) ? (person.point(wrist) - person.point(elbow)) * 0.28 : .zero
            way.see(person.sees(wrist) ? person.point(wrist) + reach : nil, scale: torso, at: time)
            guard let now = way.now, now.time == time else { return SIMD3(old.x, old.y, old.z * exp(-dt * 6)) }
            return SIMD3(now.at - reach, min(5, now.speed))
        }
        place.left = hand(.leftElbow, .leftWrist, &place.leftWay, place.left)
        place.right = hand(.rightElbow, .rightWrist, &place.rightWay, place.right)
        // Without feet in the picture, they're where legs would end.
        let guess = root - SIMD2(0, torso * 1.7)
        place.leftFoot = body.sees(.leftAnkle) ? body.point(.leftAnkle) : guess - SIMD2(torso * 0.25, 0)
        place.rightFoot = body.sees(.rightAnkle) ? body.point(.rightAnkle) : guess + SIMD2(torso * 0.25, 0)
        let low = min(place.leftFoot.y, place.rightFoot.y) - torso * 0.10
        // Down at once, for somebody who comes closer. Up only slowly, because a jump isn't a staircase.
        place.floor += (low - place.floor) * ease(low < place.floor ? 9 : 0.8)
        place.tall += (max(0.15, place.head.y + place.headSize - place.floor) - place.tall) * ease(6)
        return place
    }
}

/// The motion reader and the cut-out run on separate queues. Join them at presentation
/// by camera time, without waiting for either one or borrowing a future pose.
struct SpaceGroup: Sendable {
    private var tracks = [Int: SpaceTrack]()
    private var moments = [(time: Double, places: [SpaceDancer.Place])]()

    mutating func follow(_ members: [DanceMember], focus: Int?, at time: Double) {
        guard time > (moments.last?.time ?? -.infinity) else { return }
        // Solo keeps its camera-rate tracker, even on a phone sampling Vision at 10 Hz.
        moments.removeAll { time - $0.time > 0.25 }
        guard members.count > 1 || !tracks.isEmpty else { return }
        tracks = tracks.filter { id, _ in members.contains { $0.id == id } }
        let ordered = members.sorted { a, b in
            if (a.id == focus) != (b.id == focus) { return a.id == focus }
            return a.id < b.id
        }
        let places = ordered.prefix(4).map { member in
            tracks[member.id, default: SpaceTrack(established: member.observed != nil)].see(member.body, observed: member.observed, at: time)
        }
        if moments.count >= 8 { moments.removeFirst() }
        moments.append((time, places.filter { $0.presence > 0 }))
    }

    func apply(to dancer: inout SpaceDancer) {
        guard let moment = moments.last(where: { $0.time <= dancer.time + 0.001 }),
              dancer.time - moment.time < 0.15, let first = moment.places.first else { return }
        dancer.place = first
        dancer.others = Array(moment.places.dropFirst())
    }
}

/// The viewer's eye, which makes space deep. It follows the dancer's head and body gently, looks a little ahead,
/// and drifts back to the middle when they stay somewhere. Moves in every frame on screen, not only with every picture.
struct SpaceEye: Sendable {
    private var at = SIMD2<Double>.zero, speed = SIMD2<Double>.zero, home = SIMD2<Double>.zero, aim = SIMD2<Double>.zero
    private var goal = SIMD2<Double>.zero, pace = SIMD2<Double>.zero, seen = -1.0, last: Double?

    /// Goes into `frame.eye` as it is.
    mutating func look(at dancer: SpaceDancer.Pose?, view: Float, time: Double) -> SIMD4<Float> {
        let dt = min(0.1, max(0, time - (last ?? time)))
        last = time
        if let dancer, dancer.time != seen {
            // Mostly the body, a bit of the head. A nod alone hardly moves the stars.
            // The camera follows the group. Changing turns alone mustn't swing the room.
            let k = SpaceDancer.scale(dancer.aspect, view)
            let group = [dancer.place] + dancer.others
            let middle = group.reduce(SIMD2<Float>.zero) { $0 + $1.middle * 0.6 + $1.head * 0.4 } / Float(group.count)
            let p = (middle - SIMD2(dancer.aspect / 2, 0.5)) * k
            let next = SIMD2(Double(p.x), Double(p.y)), step = min(0.2, dancer.time - seen)
            pace = seen < 0 || step <= 0 ? .zero : pace + ((next - goal) / step - pace) * (1 - exp(-step * 9))
            (goal, seen) = (next, dancer.time)
            if dancer.presence < 0.05 { home = goal }
        }
        let presence = Double(dancer?.presence ?? 0)
        // Whoever stays on one side has that side as their middle after a while.
        home += (goal - home) * (1 - exp(-dt / 9))
        let ahead = (goal + pace * 0.09 - home) * SIMD2(0.36, 0.20) * presence
        // Never further than the layers have room for, and softly up to there.
        aim += (SIMD2(0.085 * tanh(ahead.x / 0.085), 0.045 * tanh(ahead.y / 0.045)) - aim) * (1 - exp(-dt * 14))
        // A weight on a soft spring that doesn't swing past.
        let stiff = 6.5, steps = max(1, Int((dt * 240).rounded(.up))), h = dt / Double(steps)
        for _ in 0..<steps {
            speed += ((aim - at) * (stiff * stiff) - speed * (2 * stiff)) * h
            at += speed * h
        }
        let t = time.truncatingRemainder(dividingBy: 2 * .pi * 100_000)
        return SIMD4(Float(at.x + 0.020 * sin(t * 0.31)), Float(at.y + 0.014 * sin(t * 0.23 + 1)), Float(0.016 * sin(t * 0.17)), 0)
    }
}
