import simd

/// One snapshot per established dancer. Numbers live for one continuous appearance
/// in this dance. No images, face embeddings or persistent identities.
struct DanceMember: Sendable {
    let id: Int
    let dancer: Dancer
    let body: BodyPose
    let observed: BodyPose?
    let seen: Double
    let lead: DanceLead?
    let cues: [DanceCue]
    let action: MotionWindow.Action?

    var isPassing: Bool { action == .walk && lead == nil && cues.isEmpty }
    var isDancing: Bool { !isPassing && (lead != nil || action == .groove || dancer.energy > 0.14 && action != .still) }
}

/// Pairs Vision's unordered observations with up to four independent readers.
/// Predicting from the last velocity keeps people moving through a crossing.
struct DanceGroup: Sendable {
    private struct Observation {
        let pose: BodyPose, centre: SIMD2<Float>, size: Float

        init?(_ pose: BodyPose) {
            guard let size = pose.torso, size > 0.012, size.isFinite else { return nil }
            self.pose = pose
            self.size = size
            centre = (pose.point(.neck) + pose.point(.root)) / 2
        }
    }

    private struct Track {
        let id: Int
        var position: SIMD2<Float>, size: Float, seen: Double
        var speed = SIMD2<Float>.zero
        var reader = DancerReader(), activity = DanceActivity()

        func cost(_ observation: Observation, at time: Double) -> Float? {
            let dt = Float(time - seen)
            let predicted = position + speed * min(dt, 0.5)
            let distance = simd_distance(predicted, observation.centre) / size
            // A bow can shorten the apparent spine quickly. Compare consecutive
            // lengths, not the standing height used to measure effort.
            let change = abs(log(observation.size / size))
            guard distance < 0.56 + 3 * dt, change < 0.68 + dt else { return nil }
            return distance + 0.85 * change + 0.45 * dt
        }

        mutating func read(_ observation: Observation?, at time: Double, model: MotionClassifier?) -> DanceMember? {
            if let observation {
                let dt = Float(time - seen)
                if dt > 0 {
                    speed += ((observation.centre - position) / dt - speed) * (1 - exp(-10 * dt))
                    if dt > 0.23 {
                        // Do not infer a jump from the difference between two separated poses.
                        speed = .zero
                        activity = DanceActivity()
                    }
                }
                (position, size, seen) = (observation.centre, observation.size, time)
            }
            let sample = MotionSample(time: time, bodies: observation.map { [$0.pose] } ?? [])
            var cues = reader.read(sample, assigned: true)
            if let observation { activity.read(observation.pose, reader: reader, at: time, model: model, cues: &cues) }
            guard reader.dancer.isHere else { return nil }
            let recent = time - seen < 0.2
            return DanceMember(id: id, dancer: reader.dancer, body: reader.body, observed: observation?.pose, seen: seen,
                               lead: recent ? reader.leads.lead ?? activity.lead : nil, cues: cues, action: recent ? activity.action : nil)
        }
    }

    private var tracks = [Track](), serial = 0, aspect: Float?, last: Double?
    private let model: MotionClassifier?

    init(model: MotionClassifier? = .bundled) { self.model = model }

    mutating func read(_ sample: MotionSample) -> [DanceMember] {
        let time = sample.time
        guard time.isFinite, last.map({ time > $0 }) ?? true else { return [] }
        last = time
        if let aspect, abs(sample.aspect - aspect) > 0.05 { tracks.removeAll() }
        aspect = sample.aspect
        tracks.removeAll { time - $0.seen > 0.6 }
        let observations = Array(sample.bodies.compactMap(Observation.init).prefix(4))
        let matches = match(observations, at: time)
        var result = [DanceMember]()
        for i in tracks.indices {
            let observation = matches.firstIndex(of: i).map { observations[$0] }
            if let member = tracks[i].read(observation, at: time, model: model) { result.append(member) }
        }
        // Keep only enough missing tracks to fill the empty places in the room.
        let newcomers = observations.indices.filter { matches[$0] == nil && observations[$0].size > 0.04 }
        if tracks.count + newcomers.count > 4 {
            tracks.sort { $0.seen > $1.seen }
            tracks.removeLast(tracks.count + newcomers.count - 4)
        }
        for i in newcomers {
            serial += 1
            let person = observations[i]
            var track = Track(id: serial, position: person.centre, size: person.size, seen: time)
            _ = track.read(person, at: time, model: model)
            tracks.append(track)
        }
        return result
    }

    /// Minimum total cost, including a cost for starting a fresh track. There
    /// are at most 209 partial assignments. A greedy match can steal a neighbour.
    private func match(_ people: [Observation], at time: Double) -> [Int?] {
        let costs = people.map { person in tracks.map { $0.cost(person, at: time) } }
        var path = [Int?](repeating: nil, count: people.count), best = path, minimum = Float.infinity
        func search(_ i: Int, _ used: Int, _ total: Float) {
            guard total < minimum else { return }
            if i == people.count { (best, minimum) = (path, total); return }
            for j in costs[i].indices where used & (1 << j) == 0 {
                guard let cost = costs[i][j] else { continue }
                path[i] = j
                search(i + 1, used | (1 << j), total + cost)
            }
            path[i] = nil
            search(i + 1, used, total + 1.5)
        }
        search(0, 0, 0)
        return best
    }
}

/// Only one skeleton drives the mirror. Take turns on a bar, give a clear
/// gesture priority, and keep a sustained lead until that person lets go.
struct DanceFocus: Sendable {
    private(set) var id: Int?
    private var since = 0.0, lastBar = -1, lastTurn = [Int: Double]()

    mutating func choose(_ people: [DanceMember], at time: Double, beats: Double, free: Bool) -> DanceMember? {
        let bar = Int(beats / 4), onBar = bar != lastBar
        lastBar = bar
        let visible = people.filter { time - $0.seen < 0.2 && !$0.dancer.isClose }
        let available = visible.isEmpty ? people : visible
        let keep = available.first { $0.id == id }
        let leading = available.filter { $0.lead != nil }
        let active = available.filter(\.isDancing)
        let asking = available.filter { $0.cues.contains { $0.move != .freeze } }
        let next: DanceMember?
        if let keep, keep.lead != nil {
            next = keep
        } else if let leader = leading.first {
            next = leader
        } else if !asking.isEmpty {
            next = asking.first { $0.id == id } ?? asking.first
        } else if let keep, keep.isDancing {
            if free, onBar, beats - since >= 16 {
                next = active.filter { $0.id != id }.min { lastTurn[$0.id, default: -1] < lastTurn[$1.id, default: -1] } ?? keep
            } else { next = keep }
        } else if let moving = active.first(where: { $0.action == .groove || $0.dancer.energy > 0.24 && beats - since > 2.5 }) {
            next = moving
        } else {
            next = keep ?? available.max { $0.dancer.width < $1.dancer.width }
        }
        if next?.id != id {
            lastTurn = lastTurn.filter { key, _ in people.contains { $0.id == key } }
            if let id { lastTurn[id] = beats }
            (id, since) = (next?.id, beats)
        }
        return next
    }
}
