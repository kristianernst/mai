
// Appended to the lab copy of MaiOrchestrator.swift to access private methods.
import Synchronization

// Playlist counts normally pass from the provider straight to the in-memory
// catalogue. Preserve that side effect even on a coalesced or replayed search.
final class JudgeVotes: Sendable {
    @TaskLocal static var recording: JudgeVotes?
    let counts = Mutex<[String: [String: Int]]>([:])
    #if JUDGE_EAR
    @TaskLocal static var session = CatalogueEar()
    static func apply(_ votes: [String: [String: Int]]) {
        for (name, counts) in votes {
            if let style = StyleBook.style(named: name) { session.observe(counts, for: style) }
        }
    }
    #else
    struct Session: Sendable {}
    @TaskLocal static var session = Session()
    static func apply(_ votes: [String: [String: Int]]) { precondition(votes.isEmpty) }
    #endif
}

// A local generator makes a tie break reproducible across listeners and runs.
struct JudgeRandom: RandomNumberGenerator {
    @TaskLocal static var seed: UInt64 = 1
    @TaskLocal static var allowModel = false
    var state = JudgeRandom.seed
    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var n = state
        n = (n ^ (n >> 30)) &* 0xbf58476d1ce4e5b9
        n = (n ^ (n >> 27)) &* 0x94d049bb133111eb
        return n ^ (n >> 31)
    }
}
extension Collection {
    func judgeShuffled() -> [Element] {
        var g = JudgeRandom()
        return shuffled(using: &g)
    }
    func judgeRandom() -> Element? {
        var g = JudgeRandom()
        return randomElement(using: &g)
    }
}

extension MaiOrchestrator {
    // Simulate the last ten seconds of a song and the native end callback.
    // Wait for the real refill to finish before crossing the boundary.
    func judgeAdvance() async -> (advanced: Bool, refill: Int?) {
        guard let song = currentTrack else { return (false, nil) }
        monitorTask?.cancel()
        let count = upcomingQueue.count
        diary.hear(max(0, (song.durationSeconds ?? 200) - 10))
        if count <= 1, song.durationSeconds ?? 200 > 15 {
            if refillTask == nil { startProactiveRefill() }
            await refillTask?.value
        }
        let refill = count <= 1 ? upcomingQueue.count - count : nil
        guard let next = upcomingQueue.first else { return (false, refill) }
        await handleStreamAutoAdvance(finishedID: song.id, nextID: next.id)
        return (currentTrack?.id == next.id, refill)
    }
    func judgeFreezeClock() { monitorTask?.cancel() }
}
