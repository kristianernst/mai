import Foundation
import Observation

/// The live sound of a conversation. The companion reads the level on every
/// frame, so it is deliberately not observed. Publishing it would lay out the
/// whole stage again for each change in volume.
@MainActor
@Observable
final class VoiceActivity {
    @ObservationIgnored var level: Float = 0
    /// Words of Mai's reply spoken so far.
    private(set) var spokenWords = 0
    @ObservationIgnored private var starts: [Double] = []

    /// The voices don't report word timings. Letters and pauses predict them
    /// well enough to follow along.
    func begin(_ line: String) {
        let weights = Self.words(line).map { word in
            Double(word.count) + (word.last.map(".!?".contains) == true ? 7 : word.last == "," ? 4 : 1.5)
        }
        let total = max(1, weights.reduce(0, +))
        var sum = 0.0
        starts = weights.map { weight in defer { sum += weight }; return sum / total }
        spokenWords = 0
        level = 0
    }

    func follow(_ progress: SpeechProgress) {
        level = progress.level
        let count = progress.fraction >= 1 ? starts.count : starts.prefix { $0 <= progress.fraction }.count
        if count > spokenWords { spokenWords = count }
    }

    static func words(_ line: String) -> [String] {
        line.split(whereSeparator: \.isWhitespace).map(String.init)
    }
}
