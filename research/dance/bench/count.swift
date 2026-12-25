// How often each figure comes up on the main stage. count
import Foundation
import simd

enum AgentState: Equatable, Sendable { case idle, playing, paused, listening, thinking, speaking }

for metered in [false, true] {
    var all = [String: Int](), repeats = 0, quiet = 0, total = 0
    for genre in CompanionGenre.allCases {
        for song in 0..<6 {
            var score = CompanionChoreography(), f = CompanionFrame(), last: String?, before: CompanionChoreography.Figure?
            (f.isPlaying, f.genre) = (true, genre)
            for i in 0..<(600 * 60) {
                let t = Double(i) / 60
                f.track = song * 100 + Int(t / 200)
                f.beat = (t * 4.72).truncatingRemainder(dividingBy: 2 * .pi)
                // A verse, a break and a chorus that comes in hard, again and again.
                let part = t.truncatingRemainder(dividingBy: 48), level: Float = part < 30 ? 0.42 : part < 34 ? 0.14 : 0.9
                f.bands = metered ? SIMD3(repeating: level) : nil
                score.advance(f, bird: false, active: true, free: true, dt: 1 / 60, snap: i == 0)
                total += 1
                if score.figure == nil { quiet += 1 }
                if let figure = score.figure, before == nil {
                    let name = "\(figure)".replacingOccurrences(of: "step(Mai.CompanionStep.", with: "").replacingOccurrences(of: ")", with: "")
                    let short = String(name.split(separator: ".").last ?? "?")
                    all[short, default: 0] += 1
                    if short == last { repeats += 1 }
                    last = short
                }
                before = score.figure
            }
        }
    }
    let sum = all.values.reduce(0, +)
    print(metered ? "WITH LEVELS" : "WITHOUT LEVELS", "12 hours:", sum, "moves,", repeats, "the same as the one before, groove \(Int(Double(quiet) / Double(total) * 100)) %")
    print("  ", all.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
}
