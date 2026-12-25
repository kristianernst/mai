import simd

/// The way of one hand over the last second and a half, for writing in the air with light. The newest place is where
/// the hand is, without lagging behind. Older ones are smoothed with what came after them, and then never move again.
/// When the hand is lost or jumps, this trail ends and another one begins. Nobody's hand flies across the picture.
struct HandWay: Equatable, Sendable {
    struct Mark: Equatable, Sendable { var at: SIMD2<Float>, time: Double, speed: Float }
    private struct Sample: Equatable, Sendable { var at: SIMD2<Float>, time: Double }

    /// Where the hand is, nil while nobody knows.
    private(set) var now: Mark?
    /// What's left of every trail, the newest first, and in each the newest first.
    private var ways = [[Mark]](), samples = [Sample](), stray: Sample?

    static let lasts = 1.6, places = 16
    /// This long a hand can hide behind a back and still be on the same way.
    private static let patience = 0.2

    /// `scale` is the length of a torso. Everything is in heights of the picture.
    mutating func see(_ place: SIMD2<Float>?, scale: Float, at time: Double) {
        for i in ways.indices { ways[i].removeAll { time - $0.time >= Self.lasts } }
        // The first one is still being written.
        ways = ways.enumerated().filter { !$1.isEmpty || $0 == 0 && now != nil }.map(\.element)
        guard let place else {
            if let last = samples.last, time - last.time > Self.patience { end() }
            return
        }
        if let last = samples.last {
            guard time > last.time else { return }
            let gap = time - last.time, ahead = last.at + (fit(at: last.time)?.pace ?? .zero) * Float(min(gap, 0.1))
            // No hand changes its mind by a third of a torso within a picture. It was taken for the other one, or for something else.
            let limit = scale * (0.32 + Float(gap) * 1.2)
            if gap > Self.patience { end() }
            else if simd_distance(place, ahead) > limit {
                guard let first = stray, time - first.time < 0.12, simd_distance(place, first.at) < limit else {
                    stray = Sample(at: place, time: time)
                    return
                }
                end()
                samples = [first]
            }
        }
        stray = nil
        samples.append(Sample(at: place, time: time))
        samples.removeAll { time - $0.time > 0.45 }
        guard let here = fit(at: time) else { return }
        now = Mark(at: here.at, time: time, speed: simd_length(here.pace))
        if ways.isEmpty || isNew { ways.insert([], at: 0); isNew = false }
        // Places lie on full tenths of a second, so both hands and every picture agree on them.
        let tick = (time * 10 - 0.15).rounded(.down), old = ways[0].first.map { ($0.time * 10).rounded() } ?? max((samples[0].time * 10).rounded(.up) - 1, tick - 3)
        for n in stride(from: old + 1, through: tick, by: 1) { if let place = fit(at: n / 10) { ways[0].insert(Mark(at: place.at, time: n / 10, speed: simd_length(place.pace)), at: 0) } }
        // Everything that still has news on both sides of it.
        for i in ways[0].indices where time - ways[0][i].time < 0.18 {
            if let better = fit(at: ways[0][i].time) { (ways[0][i].at, ways[0][i].speed) = (better.at, simd_length(better.pace)) }
        }
    }
    private var isNew = true

    private mutating func end() {
        (now, samples, stray, isNew) = (nil, [], nil, true)
    }

    /// Place and speed at a moment, from the pictures around it. A quick hand asks fewer of them.
    private func fit(at time: Double) -> (at: SIMD2<Float>, pace: SIMD2<Float>)? {
        guard let last = samples.last else { return nil }
        guard samples.count > 2 else { return (samples.min { abs($0.time - time) < abs($1.time - time) }!.at, .zero) }
        let recent = samples.suffix(4), rush = simd_distance(recent.last!.at, recent.first!.at) / Float(max(0.03, recent.last!.time - recent.first!.time))
        let wide = 0.045 + 0.055 * exp(-rush * 9), isBent = last.time - time > 0.05
        // Weighted least squares: a line up to now, a curve where both sides are known.
        var m = simd_float3x3(0), x = SIMD3<Float>.zero, y = SIMD3<Float>.zero
        for s in samples {
            let t = Float(s.time - time) / wide, w = exp(-t * t / 2), row = SIMD3(1, t, isBent ? t * t : 0)
            m += simd_float3x3(row * (w * row.x), row * (w * row.y), row * (w * row.z))
            x += row * (w * s.at.x)
            y += row * (w * s.at.y)
        }
        m[1][1] += 1e-4
        m[2][2] += isBent ? 1e-4 : 1
        let inverse = m.inverse, a = inverse * x, b = inverse * y
        return (SIMD2(a.x, b.x), SIMD2(a.y, b.y) / wide)
    }

    /// Newest first: the hand itself, then a place for every tenth of a second. Nil is a gap between two trails.
    func marks(at time: Double) -> [Mark?] {
        var all = [Mark?]()
        for (i, way) in ways.enumerated() {
            if i > 0, !all.isEmpty { all.append(nil) }
            if i == 0, let now, way.first.map({ now.time - $0.time > 0.001 }) ?? true { all.append(now) }
            all += way.filter { time - $0.time < Self.lasts }.map(Optional.some)
        }
        while all.last == .some(nil) { all.removeLast() }
        return Array(all.prefix(Self.places))
    }
}
