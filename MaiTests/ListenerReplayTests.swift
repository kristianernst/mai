import Foundation
import XCTest
@testable import Mai

/// Two weeks of made-up listening, and then a set from songs nobody has heard. Whoever's taste is
/// learned should get a better one than somebody new.
final class ListenerReplayTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_761_600)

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

    /// How many of the songs they'd like come first, from 0 to 1 (NDCG).
    private func quality(_ tracks: [Track], _ relevant: Set<String>) -> Double {
        let discount = (0..<8).map { 1 / log2(Double($0 + 2)) }
        let gain = zip(tracks, discount).reduce(0) { $0 + (relevant.contains($1.0.id) ? $1.1 : 0) }
        return gain / discount.prefix(relevant.count).reduce(0, +)
    }

    /// How a song sounds, or nothing, so it goes by the title although songs can be known.
    private struct Library: SongKnowledge {
        let knowsSongs: Bool

        func facts(for track: Track) -> SongFacts? {
            guard knowsSongs, let year = track.releaseYear, let seconds = track.durationSeconds else { return nil }
            func label(_ name: String) -> [SongFacts.Label] { [.init(name: name, weight: 1, source: .catalogue)] }
            return SongFacts(genres: label(year < 2000 ? "soul" : "house"), sounds: label(track.title.contains("Piano") ? "piano" : "guitar"),
                             pace: .init(value: seconds < 200 ? 0.8 : 0.2, source: .catalogue))
        }
    }

    private enum History { case steady, changed, random }

    /// Sixteen listeners. `lift` is how much better their sets get, `push` how far the average song
    /// moves, and `untouched` how many of them the model leaves alone.
    private func replay(_ history: History, plays count: Int = 90, _ library: Library?) -> (lift: Double, push: Double, untouched: Int) {
        var lift = 0.0, push = 0.0, untouched = 0
        for seed in 2_000..<2_016 {
            var training = Generator(state: UInt64(seed))
            let plays = (0..<count).map { i in
                let song = training.song(number: i, taste: seed), left = count - i
                // Older plays across six days, then 18 in a row.
                let ago = left > 18 ? Double(left - 18) * 7200 + 86400 : Double(left) * 240
                let likes = history == .random ? training.draw() < 0.5 : song.relevant != (history == .changed && left > 18)
                let positive = likes != (training.draw() < 0.15), heart = training.draw() < 0.4
                return LocalTasteModel.Example(track: song.track, kind: positive ? (heart ? .loved : .completed) : .earlySkip,
                                               discovery: training.draw() < 0.5, date: now.addingTimeInterval(-ago))
            }
            // The same new songs for every history. Finding them never sees who likes what.
            var test = Generator(state: UInt64(seed) ^ 0xDCE8_4105_B378_C36B)
            var relevant = Set<String>()
            let pool = (100..<140).map { j in
                let song = test.song(number: j, taste: seed)
                if song.relevant { relevant.insert(song.track.id) }
                return CandidateTrack(track: song.track, source: [.core, .discoveryTwoHop, .core, .freshRelease][j % 4], tasteProximity: 0.55 + 0.35 * test.draw())
            }
            func set(_ model: LocalTasteModel) -> [Track] {
                var taste = TasteSnapshot.newcomer
                taste.localModel = model
                var context = DJContext.listening(taste: taste)
                context.knowledge = library
                let ranked = DJCandidateRanker.rankAndMix(candidates: pool, context: context, reason: .autonomous, now: now)
                XCTAssertEqual(ranked.tracks.count, 8)
                XCTAssertEqual(ranked.discoveryTrackIDs.count, model.tiredOfDiscovery ? 2 : 4, "Only three skipped discoveries in a row push out what's new")
                return ranked.tracks
            }
            let model = LocalTasteModel.fit(plays, now: now, knowledge: library)
            lift += (quality(set(model), relevant) - quality(set(.init()), relevant)) / 16
            let pushes = pool.map { abs(model.adjustment(for: $0, facts: library?.facts(for: $0.track))) }
            push += pushes.reduce(0, +) / Double(pushes.count) / 16
            if pushes.allSatisfy({ $0 == 0 }) { untouched += 1 }
        }
        return (lift, push, untouched)
    }

    func testLearnedTasteMakesABetterSetThanNone() {
        for library in [nil, Library(knowsSongs: true)] {
            XCTAssertGreaterThan(replay(.steady, library).lift, 0.2, "by sound: \(library != nil)")
            XCTAssertGreaterThan(replay(.changed, library).lift, 0.03, "The last evening counts more than the week before. By sound: \(library != nil)")
        }
    }

    func testFiveSongsAlreadyHelpALittle() {
        for (library, most) in [(nil, 0.025), (Library(knowsSongs: true), 0.07)] {
            let start = replay(.steady, plays: 5, library)
            XCTAssertGreaterThan(start.lift, 0, "by sound: \(library != nil)")
            XCTAssertLessThan(start.push, most, "Too few to be sure. By sound: \(library != nil)")
        }
    }

    /// Somebody who skips and likes at random has no taste to learn. Guessing one makes their sets worse.
    func testWhoeverTapsAtRandomIsMostlyLeftAlone() {
        for knowsSongs in [false, true] {
            XCTAssertGreaterThanOrEqual(replay(.random, Library(knowsSongs: knowsSongs)).untouched, 8, "by sound: \(knowsSongs)")
            XCTAssertLessThanOrEqual(replay(.steady, Library(knowsSongs: knowsSongs)).untouched, 3, "by sound: \(knowsSongs)")
        }
    }
}
