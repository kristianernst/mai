import CryptoKit
import Darwin
import Foundation

private func peakBytes() -> Int {
    var sample = rusage()
    precondition(getrusage(RUSAGE_SELF, &sample) == 0)
    return Int(sample.ru_maxrss)
}

private func ms(_ elapsed: Duration) -> Double {
    Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
}

@main
struct Cost {
    static func main() async throws {
        let days = Int(CommandLine.arguments[1])!
        let withHearts = CommandLine.arguments.contains("--hearts")
        let now = Date(timeIntervalSince1970: 1_767_225_600 + 23 * 3600)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let privacy = DreamPrivacy(key: SymmetricKey(size: .bits256))
        let rows = (0..<(days * 50)).reversed().map { n in
            DreamPlay(at: now.addingTimeInterval(-Double(n) * 1728), artist: "Group \(n % 20)",
                      title: "Record \(n % 500)", outcome: n.isMultiple(of: 5) ? .heard : .chosen,
                      sounds: [DreamSound.allCases[n % 4]], headphones: n.isMultiple(of: 2), reviewed: true,
                      lovedAt: withHearts && n % 10 == 1 ? now.addingTimeInterval(-10 * 86400) : nil)
        }
        let asks = (0..<days).map { n in
            RecallAsk(id: UUID(), at: now.addingTimeInterval(-Double(n) * 86400 - 3600),
                      topic: .style(n.isMultiple(of: 3) ? "jazz" : "lo-fi"))
        }
        let input = DreamInput(now: now, calendar: calendar, revision: 1, retentionDays: days, enabled: true,
                               isPrivate: false, notes: [], plays: rows, asks: asks)
        var original = DreamBook()
        try original.forget(.artist("Old"), privacy: privacy)
        let book = original
        let baseline = peakBytes()
        var timings = [Double]()
        for _ in 0..<7 {
            let start = ContinuousClock.now
            let result = try book.dreaming(input, privacy: privacy)
            timings.append(ms(start.duration(to: .now)))
            precondition(result?.night(at: now, calendar: calendar)?.memories.count == 6)
        }
        print("rows", rows.count, "asks", asks.count, "hearts", withHearts, "ms", timings.sorted(), "peak bytes", peakBytes(), "peak growth", peakBytes() - baseline)
        let (starts, continuation) = AsyncStream<Void>.makeStream()
        let job = Task.detached {
            try book.dreaming(input, privacy: privacy, checkpoint: {
                if $0 == .gather { continuation.yield(()) }
            })
        }
        for await _ in starts { break }
        try await Task.sleep(for: .milliseconds(2))
        let start = ContinuousClock.now
        job.cancel()
        do {
            _ = try await job.value
            fatalError("Run finished before cancellation")
        } catch is CancellationError {
            let elapsed = ms(start.duration(to: .now))
            print("cancel ms", elapsed)
            precondition(elapsed < 1000)
        }
    }
}
