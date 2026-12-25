import Foundation
import SwiftData
import XCTest
@testable import Mai

/// Time the same capped ledger with and without a recent change. Move the
/// clock beyond the ten-minute model cache for every independent cold fit.
@MainActor
final class TasteReplayBenchmarks: XCTestCase {
    func testReplayAndSnapshotCost() async throws {
        let start = Date(timeIntervalSince1970: 1_798_761_600)
        for reversal in [false, true] {
            let memory = TasteMemoryStore(inMemory: true)
            for i in 0..<200 {
                let acoustic = i.isMultiple(of: 2)
                let track = Track.fixture(id: "\(i)", title: "Song \(i) " + (acoustic ? "(Acoustic)" : "(Remix)"),
                                          artist: "Performer \(i)")
                let ago = i < 180 ? 172800 + 900 * (180 - i) : 180 * (200 - i)
                let loved = acoustic != (reversal && i >= 180)
                let kind: ListeningSignalKind = loved ? .loved : .earlySkip
                memory.container.mainContext.insert(PlayedTrackRecord(
                    track: track, playedAt: start.addingTimeInterval(-Double(ago)),
                    wasDiscovery: i % 4 < 2, outcomeRaw: kind.rawValue))
            }
            try memory.container.mainContext.save()
            let clock = ContinuousClock()
            var fit = [Double](), snapshot = [Double]()
            func milliseconds(_ duration: Duration) -> Double {
                Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
            }
            for i in 0...20 {
                let now = start.addingTimeInterval(Double(i * 601))
                let beforeRead = clock.now
                let taste = memory.snapshot(recentFromProvider: [], likedFromProvider: [], now: now)
                let beforeFit = clock.now
                let model = await memory.fittedModel(now: now)
                let afterFit = clock.now
                XCTAssertEqual(model.updateCount, 200)
                XCTAssertEqual(taste.recentPlayedTrackDates.count, 200)
                if i == 0 { continue }
                fit.append(milliseconds(beforeFit.duration(to: afterFit)))
                snapshot.append(milliseconds(beforeRead.duration(to: beforeFit)))
            }
            func summary(_ samples: [Double]) -> String {
                let t = samples.sorted()
                return String(format: "%.2f/%.2f", (t[9] + t[10]) / 2, t[18])
            }
            print("MAI_COST n=20 reversal=\(reversal) median/p95_ms snapshot=\(summary(snapshot)) fit=\(summary(fit))")
        }
    }

    /// The app always ranks with what it knows about songs. That has to stay unnoticeable.
    func testRankingWithSongKnowledgeStaysQuick() {
        let artists = ["Nina Simone", "Daft Punk", "Chet Baker", "The Beatles", "Sade", "Radiohead", "Bill Withers", "ABBA", "Kavinsky", "Nobody Yet"]
        let titles = ["Feeling Good", "One More Time", "Almost Blue", "Hey Jude", "Smooth Operator", "Creep", "Lovely Day", "Dancing Queen", "Nightcall", "Unknown"]
        let pool = (0..<60).map { i in
            CandidateTrack(track: .fixture(id: "\(i)", title: i < 10 ? titles[i] : "\(titles[i % 10]) \(i)", artist: artists[i % 10]),
                           source: i % 2 == 0 ? .core : .discoveryTwoHop, tasteProximity: 0.8)
        }
        let shop = RecordShop(), examples = (0..<120).map { i in
            LocalTasteModel.Example(track: pool[i % 60].track, kind: i % 3 == 0 ? .earlySkip : .loved, discovery: false, date: Date(timeIntervalSinceNow: Double(i - 120) * 600))
        }
        func median(_ work: () -> Void) -> Double {
            let clock = ContinuousClock()
            return (0..<30).map { _ in let t = clock.measure(work); return Double(t.components.attoseconds) / 1e15 }.sorted()[15]
        }
        var times: [String] = []
        for knowledge in [nil, shop] as [RecordShop?] {
            var taste = TasteSnapshot(recentTracks: [], likedTracks: [], preferenceNotes: [], bannedArtists: [],
                                      recentlySkipped: [], recentlyLoved: [], recentlyCompleted: [])
            taste.localModel = LocalTasteModel.fit(examples, now: Date(), knowledge: knowledge)
            var context = DJContext(currentTrack: pool[0].track, recentQueueHistory: [], taste: taste, currentVibe: .sereneSky, activeDirection: nil, timeOfDayLabel: "evening")
            context.knowledge = knowledge
            let rank = median { _ = DJCandidateRanker.rankAndMix(candidates: pool, context: context, reason: .refill) }
            let fit = median { _ = LocalTasteModel.fit(examples, now: Date(), knowledge: knowledge) }
            times.append(String(format: "%@ rank=%.2f fit=%.2f", knowledge == nil ? "without" : "with", rank, fit))
            if knowledge != nil { XCTAssertLessThan(rank, 12) }
        }
        print("MAI_KNOWLEDGE median_ms " + times.joined(separator: " | "))
    }
}
