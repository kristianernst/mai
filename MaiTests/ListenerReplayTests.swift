import Foundation
import SwiftData
import XCTest
@testable import Mai

/// Prospective replay. Hold the candidate list and all hand-written ranking
/// rules fixed. The only difference between arms is the fitted adjustment.
@MainActor
final class ListenerReplayTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_761_600)

    private enum History: String, CaseIterable {
        case stable, reversal, briefDetour, sparse, passive, unrelated, startsOnly
    }

    private struct Generator {
        var state: UInt64

        mutating func draw() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / 9_007_199_254_740_992
        }

        mutating func song(number: Int, taste: Int) -> (track: Track, relevant: Bool) {
            let piano = draw() < 0.5, older = draw() < 0.5, short = draw() < 0.5
            // All eight combinations occur equally often across listeners.
            let matches = [piano, older, short].enumerated().filter {
                $0.element == (taste & (1 << $0.offset) != 0)
            }.count
            let names = ["Glass", "Burn", "Towers", "Summer", "Orbit", "Fern", "North", "Glow"]
            let name = names[Int(draw() * Double(names.count))]
            let year = (older ? 1986 : 2011) + Int(10 * draw())
            let length = (short ? 125.0 : 295.0) + draw() * 65
            let title = "\(name) \(number) " + (piano ? "(Piano)" : "(Live)")
            let track = Track(id: "\(number)", uri: "ytm:track:\(number)", title: title,
                              artist: "Ensemble\(number)", album: nil, durationSeconds: length,
                              provider: .youtubeMusic, releaseYear: year)
            return (track, matches >= 2)
        }
    }

    private struct Result {
        var scores = [Double]()
        var discovery = 0
        var wins = 0
        var losses = 0
        var changed = 0

        mutating func record(_ ranked: RankedSetResult, relevant: Set<String>) {
            let tracks = ranked.tracks
            let discount = (0..<8).map { 1 / log2(Double($0 + 2)) }
            let dcg = zip(tracks, discount).reduce(0.0) {
                $0 + (relevant.contains($1.0.id) ? $1.1 : 0)
            }
            scores.append(dcg / discount.prefix(min(8, relevant.count)).reduce(0, +))
            discovery += ranked.discoveryTrackIDs.count
        }

        var mean: Double { scores.reduce(0, +) / Double(scores.count) }
    }

    /// The two cohorts have disjoint random streams. Keep the second sealed
    /// until the implementation and evaluation criteria have been chosen.
    func testDevelopmentReplay() async throws { try await replay(2_000..<2_016) }
    func testHeldOutReplay() async throws { try await replay(40_000..<40_064) }

    private func replay(_ seeds: Range<Int>) async throws {
        for history in History.allCases {
            var neutral = Result(), learned = Result()
            for seed in seeds {
                let memory = TasteMemoryStore(inMemory: true)
                var training = Generator(state: UInt64(seed))
                let count = history == .sparse ? 3 : 90
                for i in 0..<count {
                    let song = training.song(number: i, taste: seed)
                    // 72 older plays across six days, then an 18-play session.
                    let ago = count - i > 18 ? Double(count - i - 18) * 7200 + 86400 : Double(count - i) * 240
                    let reverse = (history == .reversal && i < 72) || (history == .briefDetour && i >= 86)
                    let label = history == .unrelated ? training.draw() < 0.5 : song.relevant != reverse
                    let positive = label != (training.draw() < 0.15)
                    let heart = training.draw() < 0.4
                    let kind: ListeningSignalKind = positive ? (heart ? .loved : .completed) : .earlySkip
                    let outcome = switch history {
                    case .startsOnly: "started"
                    case .sparse, .passive: ListeningSignalKind.completed.rawValue
                    default: kind.rawValue
                    }
                    memory.container.mainContext.insert(PlayedTrackRecord(
                        track: song.track, playedAt: now.addingTimeInterval(-ago),
                        wasDiscovery: training.draw() < 0.5, outcomeRaw: outcome
                    ))
                }
                try memory.container.mainContext.save()
                let model = await memory.fittedModel(now: now)
                XCTAssertEqual(model.updateCount, history == .startsOnly ? 0 : count)
                let taste = memory.snapshot(recentFromProvider: [], likedFromProvider: [], now: now)
                var context = DJContext(currentTrack: nil, recentQueueHistory: [], taste: taste,
                                        currentVibe: .sereneSky, activeDirection: nil, timeOfDayLabel: "evening")
                // Same held-out recordings across conditions, distinct from every
                // training title, artist and identifier. Retrieval never sees relevance.
                var test = Generator(state: UInt64(seed) ^ 0xDCE8_4105_B378_C36B)
                var relevant = Set<String>(), pool = [CandidateTrack]()
                for j in 100..<140 {
                    let song = test.song(number: j, taste: seed)
                    if song.relevant { relevant.insert(song.track.id) }
                    let source: CandidateSource = [.core, .discoveryTwoHop, .core, .freshRelease][j % 4]
                    pool.append(CandidateTrack(track: song.track, source: source,
                                               tasteProximity: 0.55 + 0.35 * test.draw()))
                }
                XCTAssertFalse(relevant.isEmpty)
                let baseline = DJCandidateRanker.rankAndMix(candidates: pool, context: context, reason: .autonomous, now: now)
                context.taste.localModel = model
                let fitted = DJCandidateRanker.rankAndMix(candidates: pool, context: context, reason: .autonomous, now: now)
                for result in [baseline, fitted] {
                    XCTAssertEqual(result.tracks.count, 8)
                    XCTAssertEqual(result.discoveryTrackIDs.count, 4)
                }
                neutral.record(baseline, relevant: relevant)
                learned.record(fitted, relevant: relevant)
                let delta = try XCTUnwrap(learned.scores.last) - XCTUnwrap(neutral.scores.last)
                if delta > 1e-8 { learned.wins += 1 }
                if delta < -1e-8 { learned.losses += 1 }
                if fitted.tracks != baseline.tracks { learned.changed += 1 }
                if history == .startsOnly { XCTAssertEqual(baseline.tracks, fitted.tracks) }
            }
            let deltas = zip(learned.scores, neutral.scores).map(-).sorted()
            let mean = learned.mean - neutral.mean
            let se = sqrt(deltas.reduce(0) { $0 + pow($1 - mean, 2) } / Double(seeds.count * (seeds.count - 1)))
            print("MAI_REPLAY start=\(seeds.lowerBound) n=\(seeds.count) history=\(history.rawValue) neutral=\(neutral.mean) learned=\(learned.mean) delta=\(mean) se=\(se) p10=\(deltas[seeds.count / 10]) wins=\(learned.wins) losses=\(learned.losses) changed=\(learned.changed) discoveries=\(learned.discovery)")
        }
    }
}
