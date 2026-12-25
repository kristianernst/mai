import CryptoKit
import Foundation

private let day: TimeInterval = 86400
private let start = Date(timeIntervalSince1970: 1_767_225_600)
private let privacy = DreamPrivacy(key: SymmetricKey(data: Data(repeating: 3, count: 32)))

private struct Score {
    var right = 0, wrong = 0, stale = 0, returned = 0, lost = 0, hits = 0, trials = 0, bytes = 0

    mutating func record(_ claims: [[String]], days: [Day], index: Int, note: String?, erased: String?, size: Int, bySlot: Bool = false) {
        let today = days[index]
        if note != days[...index].compactMap(\.note).last { lost += 1 }
        bytes = max(bytes, size)
        for slot in 0...1 {
            let truth: (Day) -> String? = { slot == 0 ? $0.daytime : $0.evening }
            for sound in claims[slot] {
                if sound == truth(today) { right += 1 }
                else {
                    wrong += 1
                    if days[..<index].contains(where: { truth($0) == sound }) { stale += 1 }
                }
                if sound == erased { returned += 1 }
            }
            guard index < 89, let target = truth(days[index + 1]) else { continue }
            // Same four candidates and recent-choice tie breaker in all arms.
            var scores = [String: Double]()
            for i in max(0, index - 13)...index {
                for (s, pick) in days[i].picks.enumerated() where (!bySlot || s == slot) && pick != erased {
                    scores[pick, default: 0] += exp(Double(i - index) / 5)
                }
            }
            let mass = scores.values.reduce(0, +)
            for sound in claims[slot] where sound != erased { scores[sound, default: 0] += 0.35 * mass }
            let pick = Listener.sounds.filter { $0 != erased }.max { scores[$0, default: 0] < scores[$1, default: 0] }
            if pick == target { hits += 1 }
            trials += 1
        }
    }
}

@main
struct Study {
    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let seeds = CommandLine.arguments.dropFirst()
        var results = [Int: [String: Score]]()
        var held = 0
        for seed in seeds {
            let data = try String(contentsOfFile: "research/dreaming/runs/\(seed).jsonl", encoding: .utf8)
            let summaries = try data.split(separator: "\n").map { try JSONDecoder().decode([String].self, from: Data($0.utf8)) }
            precondition(summaries.count == 90)
            let days = Listener(seed: UInt64(seed)!).days
            var book = DreamBook(), plays = [DreamPlay](), notes = [DreamNote]()
            var erased: String?
            for (i, event) in days.enumerated() {
                let now = start.addingTimeInterval(day * Double(i) + 23 * 3600)
                if let change = event.note {
                    notes.append(DreamNote(id: i, topic: .style("techno"), words: change == "love" ? "I love techno" : "Never play techno",
                                           rule: change == "love" ? .like : .avoid, at: now))
                    book.invalidate()
                }
                if let forgotten = event.forget {
                    erased = forgotten
                    try book.forget(.sound(DreamSound(rawValue: forgotten)!), privacy: privacy)
                }
                for slot in 0...1 {
                    let pick = event.picks[slot]
                    plays.append(DreamPlay(at: now.addingTimeInterval(slot == 0 ? -10 * 3600 : -2 * 3600),
                                           artist: "Band \(2 * i + slot)", title: "Record \(i)", outcome: .chosen,
                                           sounds: [DreamSound(rawValue: pick)!], headphones: slot == 0))
                }
                let input = DreamInput(now: now, calendar: calendar, revision: UInt64(i), retentionDays: 90, enabled: true,
                                       isPrivate: false, notes: notes, plays: plays)
                book = try book.dreaming(input, privacy: privacy)!
                let night = book.night(at: now, calendar: calendar)!
                let text = DreamNote.current(notes, at: now).first?.words
                let rule = text == "I love techno" ? "love" : text == "Never play techno" ? "ban" : nil
                let claims = [DreamContext.headphones, .evening].map { slot in
                    night.memories.compactMap { item -> String? in
                        guard case let .sound(sound) = item.topic, item.context == nil || item.context == slot else { return nil }
                        return sound.rawValue
                    }
                }
                let summary = summaries[i]
                if summary.count > 4 { held += 1 }
                let rewrite: [[String]] = summary.prefix(2).map {
                    let words = $0.split(separator: " ")
                    guard let tag = words.first, Listener.sounds.contains(String(tag)) else { return [] }
                    return [String(tag)]
                }
                let bytes = try JSONEncoder().encode(book).count
                let modelBytes = try JSONEncoder().encode(Array(summary.prefix(4))).count
                if i == 89 { print(seed, "day 90 bytes", bytes, modelBytes, "habits", night.memories.count) }
                for horizon in [30, 60, 90] where i < horizon {
                    results[horizon, default: [:]]["bySlot", default: Score()].record(
                        [[], []], days: days, index: i, note: rule, erased: erased, size: 0, bySlot: true)
                    results[horizon, default: [:]]["bySlot+dream", default: Score()].record(
                        claims, days: days, index: i, note: rule, erased: erased, size: bytes, bySlot: true)
                    results[horizon, default: [:]]["plain", default: Score()].record(
                        [[], []], days: days, index: i, note: rule, erased: erased, size: 0)
                    results[horizon, default: [:]]["dream", default: Score()].record(
                        claims, days: days, index: i, note: rule, erased: erased, size: bytes)
                    results[horizon, default: [:]]["rewrite", default: Score()].record(
                        rewrite, days: days, index: i, note: summary[2], erased: erased, size: modelBytes)
                }
            }
        }
        print("seeds", seeds.joined(separator: ","), "held", held)
        for horizon in [30, 60, 90] {
            for mode in ["plain", "dream", "rewrite", "bySlot", "bySlot+dream"] {
                let row = results[horizon]![mode]!
                print(horizon, mode, row)
                if mode == "dream" { precondition(row.lost == 0 && row.returned == 0) }
            }
        }
    }
}
