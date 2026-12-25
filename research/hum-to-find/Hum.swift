import Foundation

/// A short relative melody, not audio. Keep only by explicit choice.
struct Hum: Sendable {
    private let pitches: [Float]
    private static let width = 48

    /// Mono Float PCM at 16 kHz. Process off the main thread.
    init?(samples: [Float]) {
        guard (32000...240000).contains(samples.count), samples.allSatisfy({ $0.isFinite && abs($0) <= 1.1 })
        else { return nil }
        // Low-pass and decimate to 8 kHz. At a 20 ms hop compare a fixed
        // 32 ms window with lags up to 14 ms (~72 Hz).
        let s = stride(from: 1, to: samples.count-1, by: 2).map {
            (samples[$0-1] + 2*samples[$0] + samples[$0+1]) * 0.25
        }
        var track: [Float] = []
        var d = [Float](repeating: 1, count: 113)
        for start in stride(from: 0, through: s.count - 368, by: 160) {
            var power: Float = 0
            for i in start..<(start+256) { power += s[i]*s[i] }
            var value: Float = 0
            defer { track.append(value) }
            guard power > 0.001 else { continue }
            // YIN cumulative mean normalized difference. Prefer the shortest
            // convincing period, then refine by parabolic interpolation.
            var sum: Float = 0
            for lag in 1...112 {
                var delta: Float = 0
                for i in start..<(start+256) {
                    let a = s[i] - s[i+lag]
                    delta += a*a
                }
                sum += delta
                d[lag] = sum > 0 ? delta * Float(lag) / sum : 1
            }
            var best = 4
            for lag in 4...111 {
                if d[lag] < d[best] { best = lag }
                if d[lag] < (lag <= 6 ? 0.31 : 0.19) && d[lag] <= d[lag+1] && d[lag] < d[lag-1] {
                    best = lag
                    break
                }
            }
            guard d[best] < 0.32 else { continue }
            let curvature = d[best-1] - 2*d[best] + d[best+1]
            let shift = 0.5 * (d[best-1]-d[best+1]) / max(curvature, 1e-6)
            let period = Float(best) + max(-0.5, min(0.5, shift))
            value = 69 + 12 * log2(8000 / period / 440)
        }
        self.init(frames: track)
    }

    /// Semitones at 50 Hz. Zero marks an unvoiced frame.
    init?(frames: [Float]) {
        guard (80...750).contains(frames.count) else { return nil }
        let voiced = frames.filter { $0 >= 37 && $0 <= 96 }
        guard voiced.count >= max(75, frames.count/3) else { return nil }
        var contour: [Float] = []
        for i in 0..<Self.width {
            let start = i*voiced.count/Self.width
            let stop = (i+1)*voiced.count/Self.width
            let chunk = voiced[max(0,start-1)..<min(voiced.count,stop+1)].sorted()
            contour.append(chunk[chunk.count/2])
        }
        let sorted = contour.sorted()
        guard sorted[43]-sorted[4] >= 2.5 else { return nil }
        var anchor = contour[0]
        var changes = 0
        for p in contour where abs(p-anchor) > 1.3 {
            changes += 1
            anchor = p
        }
        guard changes >= 4 else { return nil }
        let mean = contour.reduce(0,+) / Float(Self.width)
        pitches = contour.map { $0 - mean }
    }

    /// Banded time warping against a whole hook and overlapping subphrases.
    private func distance(to reference: Hum) -> Float {
        let n = Self.width
        var prev = [Float](repeating: .infinity, count: n+1)
        var row = prev
        var best = Float.infinity
        for span in [48, 36, 28] {
            for start in stride(from: 0, through: n-span, by: 4) {
                let clip = reference.pitches[start..<(start+span)]
                let mean = clip.reduce(0,+)/Float(span)
                prev[0] = 0
                for j in 1...span { prev[j] = .infinity }
                for i in 1...n {
                    let mid = i*span/n
                    let lo = max(1, mid-6)
                    let hi = min(span, mid+6)
                    row[lo-1] = .infinity
                    if hi < span { row[hi+1] = .infinity }
                    let pitch = pitches[i-1]+mean
                    for j in lo...hi {
                        let penalty = min(abs(pitch - clip[start+j-1]), 5)
                        row[j] = penalty + min(prev[j-1], min(prev[j], row[j-1]) + 0.18)
                    }
                    swap(&prev, &row)
                }
                best = min(best, prev[span] / Float(n))
            }
        }
        return best
    }

    struct Hit: Sendable {
        let song: String
        let distance: Float
    }
    struct Result: Sendable {
        /// For diagnostics. A list can exist even when nothing should be offered.
        let ranked: [Hit]
        var suggestion: String? {
            guard let first = ranked.first, ranked.count > 1,
                  first.distance < 0.75, first.distance < 0.65 * ranked[1].distance
            else { return nil }
            return first.song
        }
    }

    /// Use one template per song. Never interpret a suggestion as permission to play.
    func search(_ library: [String: Hum]) -> Result {
        var hits: [Hit] = library.map { Hit(song: $0.key, distance: distance(to: $0.value)) }
        hits.sort { a, b in
            if a.distance == b.distance { return a.song < b.song }
            return a.distance < b.distance
        }
        return Result(ranked: hits)
    }
}
