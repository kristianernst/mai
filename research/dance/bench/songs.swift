// Replays recorded loudness levels through BeatClock. songs <folder>
import Foundation
import simd

let folder = CommandLine.arguments[1]
let files = try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0.hasSuffix(".txt") }.sorted()
var sums = [Double](repeating: 0, count: 2), counts = [0, 0]
for (n, file) in files.enumerated() {
    let lines = try String(contentsOfFile: folder + "/" + file, encoding: .utf8).split(separator: "\n"), known = Double(lines[0])!
    var clock = BeatClock(), right = 0, total = 0, found: Double?, tempos = [Double]()
    for line in lines.dropFirst() {
        let v = line.split(separator: " ").map { Double($0)! }
        clock.hear(SIMD3(Float(v[1]), Float(v[2]), Float(v[3])), at: v[0])
        clock.advance(to: v[0])
        if clock.leader == .song, found == nil { found = v[0] }
        guard v[0] > 10 else { continue }
        total += 1
        tempos.append(clock.tempo * 60)
        if clock.leader == .song, [0.5, 1, 2].contains(where: { abs(clock.tempo * 60 / known - $0) < 0.025 * $0 }) { right += 1 }
    }
    let share = Double(right) / Double(max(1, total)) * 100
    // Every other song is for tuning. The rest only check.
    sums[n % 2] += share; counts[n % 2] += 1
    print(String(format: "%@ %@ known %3.0f heard %5.1f  right %3.0f %%  sure after %4.1f s", n % 2 == 0 ? "tune " : "check", file.dropLast(4).padding(toLength: 44, withPad: " ", startingAt: 0), known, tempos.sorted()[tempos.count / 2], share, found ?? -1))
}
print(String(format: "tuning %.0f %%, checking %.0f %%", sums[0] / Double(max(1, counts[0])), sums[1] / Double(max(1, counts[1]))))
