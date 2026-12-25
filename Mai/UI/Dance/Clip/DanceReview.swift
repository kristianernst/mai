import Foundation
import simd

/// Watches a dance again and finds the parts worth showing. Everything it knows is in the notes.
struct DanceReview: Sendable {
    struct Part: Equatable, Sendable {
        var start: Double, length: Double
        var end: Double { start + length }
    }

    /// Something worth waiting for, and how much.
    struct Event: Equatable, Sendable {
        enum Kind: Sendable { case liftOff, drop, change, surge }
        var kind: Kind, time: Double, weight: Float
    }

    /// The same dance with a steady 30 notes a second. Numbers of pictures count in this one.
    let take: DanceTake
    /// How fast the joints are, next to the liveliest tenth of this dance. 0 to 1.
    let move: [Float]
    /// Whether all of them is in the picture, at the distance they danced at.
    let fits: [Float]
    /// When every beat was, and the first one of each bar.
    private(set) var beats = [Double](), bars = [Double]()
    private(set) var events = [Event]()
    private let moves: Sums, fitting: Sums, hushes: Sums

    /// Averages of any stretch at no cost.
    private struct Sums {
        private let sums: [Float]
        init(_ values: [Float]) { sums = values.reduce(into: [0]) { $0.append($0[$0.count - 1] + $1) } }
        func mean(_ a: Int, _ b: Int) -> Float { a < b && b < sums.count ? (sums[b] - sums[a]) / Float(b - a) : 0 }
    }

    init(_ film: DanceTake) {
        let take = film.steady
        self.take = take
        let notes = take.notes, bodies = notes.compactMap(\.body)
        let sizes = bodies.compactMap(\.torso).sorted(), usual = sizes.isEmpty ? 0 : sizes[sizes.count / 2]
        fits = notes.map { bodies.isEmpty ? 1 : Self.fit($0.body, usual, in: take) }
        move = bodies.isEmpty ? notes.map(\.energy) : Self.speeds(notes, usual)
        (moves, fitting, hushes) = (Sums(move), Sums(fits), Sums(notes.map(\.hush)))
        for (a, b) in zip(notes, notes.dropFirst()) where (b.bars * 4).rounded(.down) > (a.bars * 4).rounded(.down) {
            let beat = (b.bars * 4).rounded(.down), time = a.time + (b.time - a.time) * (beat / 4 - a.bars) / (b.bars - a.bars)
            beats.append(time)
            if beat.truncatingRemainder(dividingBy: 4) == 0 { bars.append(time) }
        }
        events = findEvents()
    }

    // MARK: - What happened

    private static let limbs: [BodyPose.Joint] = [.head, .root, .leftElbow, .rightElbow, .leftWrist, .rightWrist, .leftKnee, .rightKnee, .leftAnkle, .rightAnkle]

    private static func speeds(_ notes: [DanceTake.Note], _ torso: Float) -> [Float] {
        var speeds = [Float](repeating: 0, count: notes.count)
        for i in notes.indices.dropFirst() {
            guard let a = notes[i - 1].body, let b = notes[i].body, notes[i].time - notes[i - 1].time > 0.001 else { continue }
            let seen = limbs.filter { a.sees($0) && b.sees($0) }
            let way = seen.reduce(Float(0)) { $0 + simd_distance(a.point($1), b.point($1)) }
            speeds[i] = min(8, way / Float(max(1, seen.count)) / max(0.02, torso) / Float(notes[i].time - notes[i - 1].time))
        }
        // Forwards and backwards, so a move stays where it was.
        for order in [Array(speeds.indices), speeds.indices.reversed()] {
            var level: Float = 0
            for i in order { level += (speeds[i] - level) * 0.3; speeds[i] = level }
        }
        let top = max(0.6, speeds.sorted()[speeds.count * 9 / 10])
        return speeds.map { min(1, $0 / top) }
    }

    private static func fit(_ body: BodyPose?, _ usual: Float, in take: DanceTake) -> Float {
        guard let body, body.sees(.head, .neck, .root), let torso = body.torso else { return 0 }
        var fit: Float = 1
        // Coming up to the phone to stop it, or already half out of the picture.
        if torso > usual * 1.45 || torso < usual * 0.5 { fit -= 0.7 }
        if take.place(body.point(.head)).y + 0.3 * torso / take.frame.height > 1 { fit -= 0.8 }
        for joint in [BodyPose.Joint.leftWrist, .rightWrist, .leftAnkle, .rightAnkle] where body.sees(joint) {
            let p = take.place(body.point(joint))
            if p.x < 0.01 || p.x > take.aspect - 0.01 || p.y < 0 || p.y > 0.995 { fit -= 0.3 }
        }
        return max(0, fit)
    }

    private func findEvents() -> [Event] {
        let notes = take.notes
        guard let first = notes.first else { return [] }
        var found = [Event]()
        if first.scene.aura != nil || notes.prefix(60).contains(where: { $0.scene.aura != nil }) { found.append(Event(kind: .liftOff, time: first.time + 0.6, weight: 1)) }
        for (a, b) in zip(notes, notes.dropFirst()) {
            if a.drop < 0.5, b.drop >= 0.5 { found.append(Event(kind: .drop, time: b.time, weight: 1.1)) }
            if let from = a.scene.aura, let to = b.scene.aura, from != to { found.append(Event(kind: .change, time: b.time, weight: 1.3)) }
        }
        for bar in bars where bar > 2 && bar < take.length - 2 {
            let rise = mean(moves, bar, bar + 1.6) - mean(moves, bar - 1.6, bar)
            if rise > 0.3 { found.append(Event(kind: .surge, time: bar, weight: min(0.6, rise))) }
        }
        return found
    }

    private func mean(_ sums: Sums, _ from: Double, _ to: Double) -> Float {
        let a = take.index(at: from)
        return sums.mean(a, max(a + 1, take.index(at: to)))
    }

    private func ramp(_ x: Double, _ a: Double, _ b: Double) -> Float {
        let k = Float(min(1, max(0, (x - a) / (b - a))))
        return k * k * (3 - 2 * k)
    }

    // MARK: - The clip

    /// One stretch of the dance, or the lift-off and the best of the rest, joined on a bar.
    struct Cut: Equatable, Sendable {
        var parts: [Part]
        var highlight: Event?
        var length: Double { parts.reduce(0) { $0 + $1.length } }

        /// Where in the film the clip is at this time.
        func film(_ time: Double) -> Double {
            var rest = time
            for part in parts.dropLast() {
                if rest < part.length { return part.start + rest }
                rest -= part.length
            }
            return (parts.last?.start ?? 0) + rest
        }

        /// When something in the film comes up in the clip.
        func time(of film: Double) -> Double? {
            var before = 0.0
            for part in parts {
                if film >= part.start, film < part.end { return before + film - part.start }
                before += part.length
            }
            return nil
        }
    }

    /// “Drop the room”: the room falls away, and the best of the dance follows. Without a room to drop it's
    /// the best stretch alone. Ends on the first beat of a bar.
    func clip(_ longest: Double = 15) -> Cut {
        let end = take.length
        guard end > 5 else { return Cut(parts: [Part(start: 0, length: end)], highlight: events.first) }
        var best = (part: Part(start: 0, length: min(end, longest)), score: -Float.infinity)
        for part in stretches(longest) {
            let score = worth(part, longest)
            if score > best.score + 0.001 { best = (part, score) }
        }
        let event = highlight(of: best.part)?.event
        guard let opening else { return Cut(parts: [best.part], highlight: event) }
        // In one go, if the best is close enough. Otherwise straight to it, on a bar.
        let stop = cuts.last { $0 <= min(end, opening.start + longest + 0.05) } ?? end
        let whole = Part(start: opening.start, length: stop - opening.start)
        guard let event, event.kind != .liftOff, event.time > whole.end - 3 else { return Cut(parts: [whole], highlight: event ?? events.first) }
        let ahead = cuts.last { $0 < event.time - 1.2 } ?? best.part.start
        let last = cuts.last { $0 <= min(end, ahead + longest - opening.length + 0.05) } ?? best.part.end
        let rest = Part(start: ahead, length: last - ahead)
        guard ahead > opening.end + 2, rest.length > 4, seen(rest) > 0.9 else { return Cut(parts: [whole], highlight: events.first) }
        return Cut(parts: [opening, rest], highlight: event)
    }

    /// Two bars or so in which the room falls away. It starts on a beat, when there's already something to see.
    private var opening: Part? {
        guard events.first?.kind == .liftOff, let stop = cuts.first(where: { $0 >= 3.2 }), stop < 5.2 else { return nil }
        let start = beats.first { $0 > 0.2 && $0 < 0.65 } ?? 0.4, opening = Part(start: start, length: stop - start)
        return seen(opening) > 0.9 ? opening : nil
    }

    private func seen(_ part: Part) -> Float { mean(fitting, part.start, part.end) }

    /// Where a cut may go: on the first beat of a bar, or anywhere at all when nobody found one.
    private var cuts: [Double] {
        bars.count > 2 ? [0] + bars : Array(stride(from: 0, through: take.length, by: 0.5))
    }

    private func stretches(_ longest: Double) -> [Part] {
        let shortest = min(9, take.length - 1)
        return cuts.flatMap { start in
            cuts.compactMap { $0 - start >= shortest && $0 - start <= longest + 0.05 ? Part(start: start, length: $0 - start) : nil }
        }
    }

    private func highlight(of part: Part) -> (event: Event, worth: Float)? {
        events.map { event -> (event: Event, worth: Float) in
            let after = event.time - part.start, left = part.end - event.time
            if event.kind == .liftOff { return (event, part.start < 0.1 ? event.weight : 0) }
            // A bar or two to look forward to it, and time to enjoy it.
            return (event, event.weight * ramp(after, 0.5, 1.6) * (1 - 0.6 * ramp(after, 4.5, 10)) * ramp(left, 1.5, 4))
        }.filter { $0.worth > 0.05 }.max { $0.worth < $1.worth }
    }

    func worth(_ part: Part, _ longest: Double) -> Float {
        let opening = mean(moves, part.start, part.start + 1) - 0.8 * mean(hushes, part.start, part.start + 1)
        let greeting = mean(fitting, part.start, part.start + 1), lively = mean(moves, part.start, part.end)
        return 1.6 * (highlight(of: part)?.worth ?? 0) + lively + 0.9 * opening + 0.7 * Float(min(1, part.length / longest)) - 3 * (1 - seen(part)) - 1.2 * (1 - greeting)
    }

    // MARK: - The loop

    struct Loop: Equatable, Sendable {
        /// The middle of the seam joins these two pictures of the film.
        var from: Int, to: Int
        /// The picture the file starts with. The seam is hidden somewhere in the middle.
        var opening: Int
        /// How unlike the two are.
        var cost: Float
    }
    /// By now the room is gone.
    private var lifted: Double { events.first?.kind == .liftOff ? 4 : 0 }

    /// Two moments with whole bars between them in which everybody stands the same way.
    func loops(_ count: Int = 12) -> [Loop] {
        let notes = take.notes
        guard take.length > 6 else { return [] }
        let pace = tempo, torso = notes.lazy.compactMap { $0.body?.torso }.first ?? 0.1
        var found = [Loop]()
        let half = ClipSeam.length / 2 + 2
        for i in notes.indices.dropFirst(half) {
            var ends = [Int]()
            if let pace {
                for n in 1...12 where (5.4...8.6).contains(Double(n) / pace) {
                    let goal = notes[i].bars + Double(n)
                    var j = take.index(at: notes[i].time + Double(n) / pace)
                    while j > 0, notes[j].bars > goal { j -= 1 }
                    while j < notes.count - 1, notes[j].bars < goal { j += 1 }
                    ends.append(j)
                }
            } else { ends = [take.index(at: notes[i].time + 7)] }
            for j in ends where j + half < notes.count && j - i > 90 {
                guard notes[i].scene == notes[j].scene, notes[i].through == 0, notes[j].through == 0, notes[i].time > lifted else { continue }
                found.append(Loop(from: i, to: j, opening: i, cost: difference(i, j, torso)))
            }
        }
        // The best ones that aren't next to each other.
        var chosen = [Loop]()
        for loop in found.sorted(by: { $0.cost < $1.cost }) where !chosen.contains(where: { abs($0.from - loop.from) < 5 && abs($0.to - loop.to) < 5 }) {
            var loop = loop
            loop.opening = opening(of: loop)
            chosen.append(loop)
            if chosen.count == count { break }
        }
        return chosen
    }

    /// Bars in a second.
    private var tempo: Double? {
        guard bars.count > 2, let first = bars.first, let last = bars.last, last > first else { return nil }
        return Double(bars.count - 1) / (last - first)
    }

    private func difference(_ i: Int, _ j: Int, _ torso: Float) -> Float {
        let a = take.notes[i], b = take.notes[j]
        let part = Part(start: a.time, length: b.time - a.time)
        var cost = 0.8 * abs(a.drop - b.drop) + 0.8 * abs(a.hush - b.hush) + 2 * (1 - seen(part)) - 0.35 * mean(moves, part.start, part.end)
        cost += 0.05 * Float(abs(part.length - 7))
        cost += 3 * simd_distance(SIMD2(a.juju.x, a.juju.floor), SIMD2(b.juju.x, b.juju.floor)) + 3 * abs(a.juju.size - b.juju.size)
        guard let before = take.notes[max(0, i - 2)].body, let after = take.notes[max(0, j - 2)].body, let one = a.body, let two = b.body else { return cost }
        let seen = Self.limbs.filter { one.sees($0) && two.sees($0) && before.sees($0) && after.sees($0) }
        guard seen.count > 4 else { return cost + 1 }
        for joint in seen {
            let apart = simd_distance(one.point(joint), two.point(joint)) / torso
            let speed = simd_distance(one.point(joint) - before.point(joint), two.point(joint) - after.point(joint)) / torso
            cost += (2.2 * apart + 1.4 * speed) / Float(seen.count) + 0.05 * apart * apart
        }
        return cost
    }

    private func opening(of loop: Loop) -> Int {
        let notes = take.notes, from = notes[loop.from].time, to = notes[loop.to].time
        let starts = bars.filter { $0 > from + 1.2 && $0 < to - 1.2 }
        let best = starts.max { mean(moves, $0, $0 + 0.8) < mean(moves, $1, $1 + 0.8) }
        return take.index(at: best ?? (from + to) / 2)
    }

    // MARK: - The card

    /// Pictures that could be a poster, the best one first: arms up and calm for a moment, all of them in it.
    func poses(_ count: Int = 8) -> [Int] {
        let notes = take.notes
        let scores = notes.indices.map { i -> Float in
            let note = notes[i]
            var score = 1.6 * fits[i] - 1.1 * move[i] - 1.5 * note.hush - (note.through > 0 ? 1.5 : 0) - (note.scene.aura == nil ? 1 : 0) + 0.35 * note.drop
            guard let body = note.body, let torso = body.torso, body.sees(.leftShoulder, .rightShoulder) else { return score - 1 }
            for (wrist, shoulder) in [(BodyPose.Joint.leftWrist, BodyPose.Joint.leftShoulder), (.rightWrist, .rightShoulder)] where body.sees(wrist) {
                score += 0.7 * min(1.3, max(-0.4, (body.point(wrist).y - body.point(shoulder).y) / torso))
            }
            // Facing the camera, and sure of the face.
            score += 0.8 * min(0.6, max(-0.4, (body.point(.rightShoulder).x - body.point(.leftShoulder).x) / torso)) + 0.4 * body[.head].z
            if note.juju.covers(body.point(.head), near: 0.1 * torso) { score -= 1 }
            return score
        }
        var chosen = [Int]()
        for i in scores.indices.sorted(by: { scores[$0] > scores[$1] }) where !chosen.contains(where: { abs(notes[$0].time - notes[i].time) < 0.2 }) {
            chosen.append(i)
            if chosen.count == count { break }
        }
        return chosen
    }
}

private extension DanceSpot {
    func covers(_ p: SIMD2<Float>, near: Float) -> Bool { abs(p.x - x) < size * 0.6 + near && p.y < floor + size + near }
}
