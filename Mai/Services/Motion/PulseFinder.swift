import Foundation

/// Finds a steady pulse in anything that comes and goes: a kick drum, or bobbing knees.
/// It scores every tempo by how well the last few seconds line up with it.
struct PulseFinder: Sendable {
    /// Beats per second.
    private(set) var tempo: Double?
    /// How well the signal keeps to that tempo, 0 to 1.
    private(set) var confidence: Float = 0
    /// A moment that was on the beat.
    private var anchor = 0.0

    private static let step = 0.025, length = 320
    private static let tempos = (0...88).map { 1.05 * pow(2, Double($0) / 64) }
    private var history = [Double](repeating: 0, count: length)
    private var count = 0, start = 0.0

    /// Position in the beat, 0 to 1. The beat itself is at 0.
    func phase(at time: Double) -> Double? {
        guard let tempo else { return nil }
        let phase = (time - anchor) * tempo
        return phase - phase.rounded(.down)
    }

    mutating func hear(_ strength: Float, at time: Double) {
        let index = Int((time - start) / Self.step)
        guard count > 0, index >= count - 1, index < count + 20 else {
            self = PulseFinder()
            start = time
            count = 1
            history[0] = Double(strength)
            return
        }
        if index == count - 1 {
            history[index % Self.length] = max(history[index % Self.length], Double(strength))
        }
        while count <= index {
            history[count % Self.length] = Double(strength)
            count += 1
            if count >= 80, count.isMultiple(of: 10) { search(until: start + Double(count - 1) * Self.step) }
        }
    }

    private mutating func search(until now: Double) {
        let n = min(count, Self.length)
        // Newest first. The last bars count more than the first ones.
        var signal = (0..<n).map { history[(count - 1 - $0) % Self.length] }
        let weights = (0..<n).map { exp(-Double($0) * Self.step / 4) }
        let weight = weights.reduce(0, +)
        let mean = zip(signal, weights).reduce(0) { $0 + $1.0 * $1.1 } / weight
        let power = zip(signal, weights).reduce(0) { $0 + ($1.0 - mean) * ($1.0 - mean) * $1.1 }
        guard power / weight > 1e-6 else { confidence *= 0.8; return }
        for i in 0..<n { signal[i] = (signal[i] - mean) * weights[i] }

        func match(_ tempo: Double) -> SIMD2<Double> {
            let turn = 2 * .pi * tempo * Self.step, c = cos(turn), s = sin(turn)
            var hand = SIMD2(1.0, 0.0), sum = SIMD2<Double>.zero
            for value in signal {
                sum += value * hand
                hand = SIMD2(hand.x * c - hand.y * s, hand.x * s + hand.y * c)
            }
            return sum
        }
        func size(_ v: SIMD2<Double>) -> Double { (v * v).sum().squareRoot() }
        func score(_ tempo: Double) -> Double {
            // Most people like to move at around 110 beats a minute.
            let taste = exp(-0.5 * pow(log2(tempo / 1.85) / 0.55, 2))
            // A real beat also shows in its halves and quarters. A syncopated figure that
            // happens to repeat doesn't.
            let grid = size(match(tempo)) + 0.8 * size(match(tempo * 2)) + 0.6 * size(match(tempo * 4)) + 0.4 * size(match(tempo / 2))
            return grid * (0.35 + 0.65 * taste)
        }

        // A new tempo has to be better by a bit, or Mai would keep changing its mind.
        var best = tempo ?? 1.85, bar = tempo.map(score).map { $0 * (count > 480 ? 1.1 : 1.03) } ?? 0
        for candidate in Self.tempos {
            let value = score(candidate)
            if value > bar { (best, bar) = (candidate, value) }
        }
        for step in [0.006, 0.0025, 0.001] {
            best = [best, best * (1 - step), best * (1 + step)].max { size(match($0)) < size(match($1)) }!
        }

        // The beat is where the tempo, its halves and its quarters all peak together.
        let one = match(best), two = match(best * 2), four = match(best * 4)
        let expected = tempo.flatMap { abs($0 / best - 1) < 0.03 ? phase(at: now) : nil }
        func fit(_ share: Double) -> Double {
            func peak(_ v: SIMD2<Double>, _ n: Double) -> Double { v.x * cos(2 * .pi * n * share) + v.y * sin(2 * .pi * n * share) }
            var value = peak(one, 1) + 0.6 * peak(two, 2) + 0.3 * peak(four, 4)
            // Offbeats can look just as good. Stay with the side Mai is already on.
            if let expected, abs((share - expected) - (share - expected).rounded()) < 0.2 { value += 0.25 * (size(one) + size(two)) }
            return value
        }
        let since = (0..<96).map { Double($0) / 96 }.max { fit($0) < fit($1) }!
        tempo = best
        anchor = now - since / best
        let share = ((one * one).sum() + (two * two).sum()) * 2 / (weight * power)
        confidence += (Float(min(1, max(0, (share - 0.08) / 0.22))) - confidence) * 0.35
    }
}
