import Foundation
import XCTest
@testable import Mai

final class TastePersonalizationTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_761_600)

    private struct Songs: SongKnowledge {
        var facts: [String: SongFacts]
        func facts(for track: Track) -> SongFacts? {
            precondition(track.provider.allowsLearning)
            return facts[track.id]
        }
    }

    private func facts(_ genre: String, _ feel: String, slow: Bool = true) -> SongFacts {
        SongFacts(genres: [.init(name: genre, weight: 1, source: .catalogue)],
                  feels: [.init(name: feel, weight: 1, source: .listener)],
                  pace: .init(value: slow ? 0.2 : 0.8, source: .measured))
    }

    private func track(_ id: String) -> Track { .fixture(id: id, title: id, artist: "Group " + id) }

    private func context(_ model: LocalTasteModel, _ songs: Songs) -> DJContext {
        var taste = TasteSnapshot.newcomer
        taste.localModel = model
        var context = DJContext.listening(taste: taste)
        context.knowledge = songs
        return context
    }

    private func play(_ id: String, _ kind: ListeningSignalKind,
                      _ moment: TasteMoment = .init(), discovery: Bool = false) -> LocalTasteModel.Example {
        .init(track: track(id), kind: kind, discovery: discovery, date: now.addingTimeInterval(-240), moment: moment)
    }

    func testTwoSituationsCorrectionsUndoAndErasure() throws {
        var songs = Songs(facts: [:])
        var plays = [LocalTasteModel.Example]()
        let calm = facts("soul", "calm")
        let bright = facts("pop", "upbeat", slow: false)
        for i in 0..<24 {
            let slow = i.isMultiple(of: 2), evening = i % 4 < 2
            let id = String(i)
            songs.facts[id] = slow ? calm : bright
            plays.append(play(id, slow == evening ? .loved : .earlySkip,
                              TasteMoment(evening ? .evening : .running)))
        }
        songs.facts["end"] = calm
        plays.append(play("end", .completed, TasteMoment(.evening)))
        var model = LocalTasteModel.fit(plays, now: now, knowledge: songs)
        let candidate = CandidateTrack(track: track("probe"), source: .core)
        XCTAssertLessThanOrEqual(model.insights.count, 3)
        let row = try XCTUnwrap(model.insights.first { $0.condition == .evening })
        XCTAssertEqual(row.plays, 7)
        XCTAssertEqual(row.hearts, 6)
        XCTAssertEqual(row.skips, 0)
        XCTAssertGreaterThan(model.adjustment(for: candidate, facts: calm, moment: .init(.evening)), 0)
        XCTAssertLessThan(model.adjustment(for: candidate, facts: calm, moment: .init(.running)), 0)
        XCTAssertEqual(model.adjustment(for: candidate, facts: calm), 0, accuracy: 1e-8)
        model.corrections[row.id] = .wrong
        XCTAssertEqual(model.adjustment(for: candidate, facts: calm, moment: .init(.evening)), 0)
        XCTAssertFalse(model.insights.contains { $0.id == row.id })
        model.corrections[row.id] = .only(.running)
        let saved = try JSONEncoder().encode(model.corrections)
        let decoded = try JSONDecoder().decode([TastePattern: TasteCorrection].self, from: saved)
        model = LocalTasteModel.fit(plays, now: now, knowledge: songs, corrections: decoded)
        XCTAssertGreaterThan(model.adjustment(for: candidate, facts: calm, moment: .init(.running)), 0)
        XCTAssertLessThanOrEqual(model.adjustment(for: candidate, facts: calm, moment: .init(.evening)), 0)
        model.corrections[row.id] = nil
        XCTAssertLessThan(model.adjustment(for: candidate, facts: calm, moment: .init(.running)), 0)
        let empty = LocalTasteModel.fit([], now: now, knowledge: songs)
        XCTAssertTrue(empty.insights.isEmpty && empty.corrections.isEmpty && empty.isNeutral)
    }

    func testCorrectionsMoveRealPicksWithoutOverridingRequestsOrBlocks() {
        let a = track("alpha"), b = track("beta")
        let songs = Songs(facts: [a.id: facts("soul", "warm"), b.id: facts("pop", "fun", slow: false)])
        var model = LocalTasteModel()
        model.corrections[.genre("soul")] = .only(.running)
        var ctx = context(model, songs)
        let pool = [CandidateTrack(track: b, source: .core), CandidateTrack(track: a, source: .core)]
        func first(_ candidates: [CandidateTrack]) -> Track? {
            DJCandidateRanker.rankAndMix(candidates: candidates, context: ctx, reason: .autonomous,
                                          targetCount: 1, pinDirectRequestFirst: true, now: now).tracks.first
        }
        XCTAssertEqual(first(pool), b)
        ctx.multimodal.activity = .running
        XCTAssertEqual(first(pool), a)
        let request = CandidateTrack(track: b, source: .core, tasteProximity: 0.1, isDirectRequest: true)
        XCTAssertEqual(first(pool + [request]), b)
        ctx.taste.bannedArtists = ["beta"]
        XCTAssertEqual(first(pool + [request]), a)
    }

    /// It's shown to them as “You often like soul”, so it has to be so.
    func testOnlySaysTheyLikeWhatTheyDo() {
        let songs = Songs(facts: Dictionary(uniqueKeysWithValues: (0..<40).map { (String($0), SongFacts(genres: [.init(name: "soul", weight: 1, source: .catalogue)])) }))
        func says(_ choices: [(ListeningSignalKind, TasteMoment.Condition, Int)]) -> [String] {
            let kinds = choices.flatMap { choice in (0..<choice.2).map { _ in (choice.0, choice.1) } }
            return LocalTasteModel.fit(kinds.enumerated().map { play(String($0.offset), $0.element.0, TasteMoment($0.element.1)) }, now: now, knowledge: songs).insights.map(\.title)
        }
        XCTAssertEqual(says([(.loved, .evening, 4), (.earlySkip, .evening, 4)]), [], "Skipped as often as liked")
        XCTAssertEqual(says([(.loved, .evening, 12), (.loved, .running, 6), (.earlySkip, .running, 4)]), ["You often like soul."], "On a run as well, so it isn't about evenings")
        XCTAssertEqual(says([(.loved, .evening, 12), (.earlySkip, .running, 6)]), ["You often like soul in the evening."])
    }

    func testFinishCannotCreatePreferenceEvenBesideAHeart() {
        let end = facts("pop", "dark")
        let song = CandidateTrack(track: track("probe"), source: .core)
        let choice = play("heart", .loved)
        let passive = (0..<80).map { play(String($0), .completed, discovery: true) }
        let songs = Songs(facts: Dictionary(uniqueKeysWithValues: passive.map { ($0.track.id, end) }))
        let first = LocalTasteModel.fit([choice], now: now, knowledge: songs)
        let after = LocalTasteModel.fit(passive + [choice], now: now, knowledge: songs)
        XCTAssertEqual(first.adjustment(for: song, facts: end), after.adjustment(for: song, facts: end))
        XCTAssertTrue(after.insights.isEmpty)
        XCTAssertFalse(after.tiredOfDiscovery)
        let repeats = LocalTasteModel.fit(Array(repeating: play("1", .loved), count: 15), now: now, knowledge: songs)
        XCTAssertTrue(repeats.insights.isEmpty)
    }

    func testSpotifyDoesNotReachKnowledgeTrainingOrPrediction() {
        let track = Track.fixture(id: "blocked", provider: .spotify)
        let item = CandidateTrack(track: track, source: .core)
        let songs = Songs(facts: [:])
        let example = LocalTasteModel.Example(track: track, kind: .loved, discovery: true, date: now)
        var model = LocalTasteModel.fit([example], now: now, knowledge: songs)
        model.learn(track: track, kind: .loved, wasDiscovery: true, ageDays: 0)
        model.corrections[.feel("warm")] = .only(.evening)
        XCTAssertEqual(model.updateCount, 0)
        XCTAssertEqual(model.adjustment(for: item, facts: facts("soul", "warm"), moment: .init(.evening)), 0)
        var ctx = context(model, songs)
        _ = DJCandidateRanker.rankAndMix(candidates: [item], context: ctx, reason: .autonomous, now: now)
        ctx.currentTrack = track
        _ = DJCandidateRanker.rankAndMix(candidates: [.init(track: self.track("ok"), source: .core)],
                                        context: ctx, reason: .refill, now: now)
    }

    func testOpeningAndRadioUseTheRecordingAndRespectCooldown() {
        let known = track("known"), neighbour = track("next"), change = track("turn"), odd = track("odd")
        let recent = track("recent")
        let anchor = facts("rock", "warm")
        let songs = Songs(facts: [known.id: anchor, neighbour.id: anchor, recent.id: anchor,
                                  change.id: facts("rock", "fun", slow: false),
                                  odd.id: facts("novelty", "dark", slow: false)])
        var ctx = context(.init(), songs)
        ctx.taste.likedTracks = [known]
        ctx.taste.recentPlayedTrackDates[recent.id] = now
        let pool = [CandidateTrack(track: odd, source: .core, tasteProximity: 1),
                    CandidateTrack(track: recent, source: .core, tasteProximity: 1),
                    CandidateTrack(track: neighbour, source: .discoveryTwoHop, tasteProximity: 0.62),
                    CandidateTrack(track: change, source: .discoveryBridge, tasteProximity: 0.7),
                    CandidateTrack(track: known, source: .core, tasteProximity: 0.8)]
        ctx.isFirstMix = true
        let start = DJCandidateRanker.rankAndMix(candidates: pool, context: ctx, reason: .autonomous, targetCount: 3, now: now)
        XCTAssertEqual(start.tracks, [known, neighbour, change])
        ctx.isFirstMix = false
        let request = CandidateTrack(track: known, source: .core, isDirectRequest: true)
        let direct = DJCandidateRanker.rankAndMix(candidates: pool + [request], context: ctx, reason: .autonomous,
                                                  targetCount: 2, pinDirectRequestFirst: true, now: now)
        XCTAssertEqual(direct.tracks, [known, neighbour])
        ctx.currentTrack = known
        let radio = DJCandidateRanker.rankAndMix(candidates: pool, context: ctx, reason: .refill,
                                                 targetCount: 1, now: now)
        XCTAssertEqual(radio.tracks, [neighbour])
    }

    func testSkipStreakEasesExplorationUntilAHeartOrExplicitDiscovery() {
        let songs = Songs(facts: [:])
        var plays = (0..<4).map { play("skip\($0)", .earlySkip, discovery: true) }
        let pool = (0..<16).map { CandidateTrack(track: track("pool\($0)"), source: $0 < 8 ? .core : .discoveryBridge) }
        func count(_ reason: SetPlanReason) -> Int {
            let ctx = context(LocalTasteModel.fit(plays, now: now, knowledge: songs), songs)
            return DJCandidateRanker.rankAndMix(candidates: pool, context: ctx, reason: reason, now: now).discoveryTrackIDs.count
        }
        XCTAssertEqual(count(.autonomous), 2)
        XCTAssertEqual(count(.discoverFresh), 6)
        plays.append(play("new", .loved, discovery: true))
        XCTAssertEqual(count(.autonomous), 4)
    }

    func testBlendAndFastEnergyAreIndependentOfTagOrder() throws {
        let genre = { (name: String) in SongFacts.Label(name: name, weight: 1, source: .catalogue) }
        let both = SongFacts(genres: [genre("soul"), genre("pop")], pace: .init(value: 0.2, source: .measured),
                             energy: .init(value: 0.9, source: .measured))
        var single = both
        single.genres = [genre("soul")]
        var table = Songs(facts: [:])
        var plays = [LocalTasteModel.Example]()
        for index in 0..<12 {
            let id = String(index)
            let blend = index.isMultiple(of: 2)
            table.facts[id] = blend ? both : single
            plays.append(play(id, blend ? .loved : .earlySkip))
        }
        let model = LocalTasteModel.fit(plays, now: now, knowledge: table)
        let item = CandidateTrack(track: track("unseen"), source: .core)
        var reordered = both
        reordered.genres.reverse()
        XCTAssertGreaterThan(model.adjustment(for: item, facts: both), model.adjustment(for: item, facts: single))
        XCTAssertEqual(model.adjustment(for: item, facts: both), model.adjustment(for: item, facts: reordered))
        XCTAssertTrue(model.insights.contains { $0.id == .blend("pop", "soul") })
        let keys = TasteCues(both).values.map(\.pattern)
        XCTAssertTrue(keys.contains(.pace("slow")))
        XCTAssertTrue(keys.contains(.energy("high-energy")))
    }

    func testStaleAndFutureExamplesAndMalformedFactsAreIgnored() {
        let examples = [-14 * 86400.0, 60.0].map {
            LocalTasteModel.Example(track: track("old"), kind: .loved, discovery: false, date: now.addingTimeInterval($0))
        }
        let songs = Songs(facts: ["old": facts("rock", "dark")])
        let model = LocalTasteModel.fit(examples, now: now, knowledge: songs)
        XCTAssertEqual(model.updateCount, 0)
        XCTAssertTrue(model.isNeutral)
        let invalid = SongFacts(genres: [.init(name: "pop", weight: .nan, source: .measured)],
                                pace: .init(value: .infinity, source: .measured),
                                energy: .init(value: 2, source: .catalogue))
        XCTAssertTrue(TasteCues(invalid).values.isEmpty)
    }
}
