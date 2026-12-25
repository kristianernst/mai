import Foundation

/// A proposal for an evaluator. No history, storage, network or effectful action.
struct RequestHints {
    enum Label: Int, CaseIterable {
        case music, queue, info, nextInfo, up, down, mute, pause, resume, skip, previous, other
    }

    struct Hint {
        var label: Label
        var margin: Float
        var score: Float
    }

    private let weights: Data
    private static let width = Label.allCases.count

    init?(_ data: Data) {
        guard data.count == 32768 * Self.width else { return nil }
        weights = data
    }

    private func key(_ text: String) -> Int {
        var hash: UInt32 = 2166136261
        for b in text.utf8 { hash = (hash ^ UInt32(b)) &* 16777619 }
        return Int((hash ^ (hash >> 16)) & 32767)
    }

    func hint(_ text: String) -> Hint? {
        guard text.utf8.prefix(513).count <= 512 else { return nil }
        let words = text.lowercased().filter { $0 != "'" && $0 != "’" }.split { !$0.isLetter && !$0.isNumber }
        guard !words.isEmpty, words.count <= 45 else { return nil }
        var values: [Int: Float] = [:]
        var last = "^"
        for word in words {
            values[key("=" + word), default: 0] += 2
            values[key(last + " " + word), default: 0] += 1.3
            last = String(word)
            let chars = Array("^" + word + "$")
            for i in 0..<(chars.count - 2) {
                values[key(String(chars[i...i+2])), default: 0] += 0.55
            }
        }
        let norm = values.values.reduce(Float.zero) { $0 + $1 * $1 }.squareRoot() * 10
        var scores = [Float](repeating: 0, count: Self.width)
        weights.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: Int8.self)
            for (bucket, value) in values {
                for j in scores.indices { scores[j] += Float(bytes[bucket * Self.width + j]) * value }
            }
        }
        let best = Label.allCases.sorted { scores[$0.rawValue] > scores[$1.rawValue] }
        let score = scores[best[0].rawValue]
        return Hint(label: best[0], margin: (score - scores[best[1].rawValue]) / norm, score: score / norm)
    }
}
