import Foundation

/// A match is a preference among eligible recordings. Missing facts carry
/// no weight. Two styles are two clues, even if a playlist calls them one genre.
struct DirectionFit {
    private let styles: [String]
    private let clues: [String]

    init?(_ direction: Direction) {
        styles = direction.style?.lowercased().components(separatedBy: " & ") ?? []
        clues = direction.qualities.compactMap { quality in
            switch quality {
            case .old, .new, .male, .female: nil
            case .vocal: "vocals"
            case .sad: "wistful"
            default: quality.rawValue
            }
        }
        if styles.isEmpty && clues.isEmpty { return nil }
    }

    func bonus(for facts: SongFacts?) -> Double {
        guard let facts else { return 0 }

        func strength(_ labels: [SongFacts.Label], _ name: String, genre: Bool = false) -> Double {
            var best = 0.0
            for label in labels where label.weight.isFinite {
                let key = label.name.lowercased()
                guard key == name || (genre && key.hasSuffix(" " + name)) else { continue }
                let confidence = label.source == .artist ? 0.5 : 1.0
                best = max(best, min(1, label.weight) * confidence)
            }
            return best
        }

        func level(_ cue: SongFacts.Level?, low: Bool = false) -> Double {
            guard let value = cue?.value, (0...1).contains(value) else { return 0 }
            return min(1, max(0, ((low ? 1 - value : value) - 0.5) * 3))
        }

        var sum = 0.0
        for style in styles {
            sum += max(strength(facts.genres, style, genre: true), strength(facts.sounds, style))
        }
        for clue in clues {
            switch clue {
            case "slow": sum += level(facts.pace, low: true)
            case "fast": sum += level(facts.pace)
            case "lively": sum += level(facts.energy)
            case "calm":
                sum += max(0.55 * level(facts.energy, low: true), strength(facts.feels, "calm"))
            case "happy":
                sum += max(strength(facts.feels, "bright"), strength(facts.feels, "playful"))
            case "aggressive":
                if facts.energyWord == "intense" {
                    sum += level(facts.energy) * max(strength(facts.feels, "tense"), strength(facts.feels, "dark"))
                }
            case "instrumental", "vocals", "acoustic", "electronic":
                sum += strength(facts.sounds, clue)
            default: sum += strength(facts.feels, clue)
            }
        }
        return 0.22 * sum / Double(styles.count + clues.count)
    }
}
