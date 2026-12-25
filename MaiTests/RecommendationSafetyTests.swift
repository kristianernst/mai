import Foundation
import SwiftData
import XCTest
@testable import Mai

@MainActor
final class RecommendationSafetyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_761_600)

    private func context(_ memory: TasteMemoryStore) -> DJContext {
        DJContext(currentTrack: nil, recentQueueHistory: [],
                  taste: memory.snapshot(recentFromProvider: [], likedFromProvider: [], now: now),
                  currentVibe: .sereneSky, activeDirection: nil, timeOfDayLabel: "evening")
    }

    private func pool(_ source: CandidateSource, strength: Double, count: Int = 8) -> [CandidateTrack] {
        (0..<count).map { i in
            let id = "\(source)-\(i)"
            return CandidateTrack(track: .fixture(id: id, title: "Song \(id)", artist: "Band \(id)"),
                                  source: source, tasteProximity: strength)
        }
    }

    func testAlternateUploadRespectsCooldownAndExplicitExceptions() async {
        let memory = TasteMemoryStore(inMemory: true)
        let song = Track.fixture(id: "audio", title: "Drift", artist: "Night Arcade")
        let upload = Track.fixture(id: "video", title: "Drift (Official Video)", artist: song.artist)
        memory.recordSignal(track: song, kind: .loved, at: now.addingTimeInterval(-3600))
        var ctx = context(memory)
        let other = pool(.core, strength: 0.6)
        let recent = CandidateTrack(track: upload, source: .freshRelease, tasteProximity: 1)
        let direct = CandidateTrack(track: upload, source: .core, isDirectRequest: true)
        let learned = await memory.fittedModel(now: now)
        for model in [LocalTasteModel(), learned] {
            ctx.taste.localModel = model
            func mix(_ candidates: [CandidateTrack]) -> [Track] {
                DJCandidateRanker.rankAndMix(candidates: candidates, context: ctx, reason: .autonomous,
                                             pinDirectRequestFirst: true, now: now).tracks
            }
            XCTAssertFalse(mix([recent] + other).contains(upload))
            XCTAssertEqual(mix([recent]), [upload], "Allow reserve when there is no alternative")
            XCTAssertEqual(mix([direct] + other).first, upload)
            ctx.taste.bannedArtists = [song.artist]
            XCTAssertFalse(mix([direct] + other).contains(upload))
            ctx.taste.bannedArtists = []
        }
    }

    func testNewestExposureWinsAcrossLegacyAndCurrentMetadata() throws {
        let memory = TasteMemoryStore(inMemory: true)
        let original = Track.fixture(id: "audio", title: "Drift", artist: "Night Arcade")
        let alternate = Track.fixture(id: "video", title: "Drift [Official Audio]", artist: original.artist)
        let other = Track.fixture(id: "other", title: original.title, artist: "Another Artist")
        memory.recordPlayStart(track: original, at: now.addingTimeInterval(-24000))
        let date = now.addingTimeInterval(-240)
        let legacy = PlayedTrackRecord(track: alternate, playedAt: date, wasDiscovery: false)
        legacy.title = nil
        legacy.artist = nil
        memory.container.mainContext.insert(legacy)
        try memory.container.mainContext.save()
        let taste = context(memory).taste
        XCTAssertEqual(taste.lastPlayed(original), date)
        XCTAssertEqual(taste.lastPlayed(alternate), date)
        XCTAssertNil(taste.lastPlayed(other))
        try memory.resetAll()
        XCTAssertNil(context(memory).taste.lastPlayed(original))
    }

    func testExplorationUsesAvailableSourceWithoutLoweringProximityFloor() async {
        let memory = TasteMemoryStore(inMemory: true)
        let core = pool(.core, strength: 1)
        for item in core {
            memory.recordSignal(track: item.track, kind: .loved, at: now.addingTimeInterval(-86400))
        }
        var ctx = context(memory)
        let learned = await memory.fittedModel(now: now)
        let trials: [(Double, SetPlanReason, Int)] = [
            (0.15, .autonomous, 3), (0.30, .autonomous, 4), (0.55, .autonomous, 6), (0.30, .discoverFresh, 6)
        ]
        var counts = [Int]()
        for model in [LocalTasteModel(), learned] {
            ctx.taste.localModel = model
            for source in [CandidateSource.discoveryTwoHop, .freshRelease] {
                let extras = pool(source, strength: 0.46)
                let weak = pool(source == .freshRelease ? .discoveryBridge : .freshRelease, strength: 0.44)
                for (temperature, reason, _) in trials {
                    ctx.taste.explorationTemperature = temperature
                    let result = DJCandidateRanker.rankAndMix(candidates: core + extras + weak,
                                                             context: ctx, reason: reason, now: now)
                    XCTAssertEqual(result.tracks.count, 8)
                    XCTAssertTrue(result.discoveryTrackIDs.isSubset(of: Set(extras.map(\.track.id))))
                    counts.append(result.discoveryTrackIDs.count)
                }
            }
        }
        XCTAssertEqual(counts, Array(repeating: trials.map { $0.2 }, count: 4).flatMap { $0 })
    }

    func testBansIgnoreAccentAndSpacingDifferencesAndRespectNameBoundaries() {
        let blocked = DJCandidateRanker.BanFilter(["Björk", "The  Moon", "AC/DC", "Air"])
        XCTAssertTrue(blocked.matches("Bjork feat. another artist"))
        XCTAssertTrue(blocked.matches("The Moon"))
        XCTAssertTrue(blocked.matches("AC/DC"))
        XCTAssertTrue(blocked.matches("AC DC"), "The same band, written by somebody else")
        XCTAssertFalse(blocked.matches("The Moonlight"))
        XCTAssertFalse(blocked.matches("Fair Chair"))
        XCTAssertFalse(blocked.matches("Björklund"))
    }

    func testLocalAgentResetClearsQueueHistoryBansAndIndexAndRejectsLatePlayback() async throws {
        let (app, provider) = localRequestSuite()
        let other = Track.fixture(id: "drift", title: "Drift", artist: "Night Arcade")
        await provider.returnHits([RequestCatalog.song, other])
        await app.finish(.submitSteering("play Night Drive by Paper Moons"))
        XCTAssertEqual(app.currentTrack, RequestCatalog.song)
        app.send(.loveCurrentTrack)
        await app.finish(.submitSteering("queue Drift by Night Arcade next"))
        XCTAssertEqual(app.upcomingQueue.first, other)
        await app.finish(.submitSteering("never play Night Arcade"))
        XCTAssertFalse(app.upcomingQueue.contains(other))
        await app.finish(.submitSteering("play Drift by Night Arcade"))
        XCTAssertTrue(app.lastError?.contains("blocked") == true)
        XCTAssertEqual(app.currentTrack, RequestCatalog.song)
        let track = Track.fixture(id: "moss", title: "Forest", artist: "Sunrise")
        await provider.returnHits([track])
        await app.finish(.submitSteering("queue Forest by Sunrise next"))
        XCTAssertEqual(app.upcomingQueue.first, track)
        let model = await app.memory.fittedModel()
        XCTAssertFalse(model.isNeutral)
        app.memory.addPreference("quiet mornings")
        app.memory.recordSignal(track: other, kind: .earlySkip, wasDiscovery: true)
        try await app.resetTasteMemory()
        XCTAssertNil(app.currentTrack)
        XCTAssertTrue(app.upcomingQueue.isEmpty)
        app.audioDirector.onStreamItemAutoAdvanced?(RequestCatalog.song.id, track.id)
        app.audioDirector.onStreamQueueExhausted?(RequestCatalog.song.id)
        await Task.yield()
        await app.waitForCurrentAction()
        let snapshot = app.memory.snapshot(recentFromProvider: [], likedFromProvider: [])
        let refit = await app.memory.fittedModel()
        let entries = await app.catalog.liveEntryCount
        XCTAssertEqual(app.state, .idle)
        XCTAssertNil(app.currentTrack)
        XCTAssertNil(app.currentLyrics)
        XCTAssertNil(app.lastError)
        XCTAssertTrue(app.upcomingQueue.isEmpty)
        XCTAssertTrue(app.lovedTrackIDs.isEmpty)
        XCTAssertEqual(entries, 0)
        XCTAssertTrue(refit.isNeutral)
        XCTAssertEqual(refit.updateCount, 0)
        XCTAssertEqual(snapshot.consecutiveEarlySkips, 0)
        XCTAssertEqual(snapshot.explorationTemperature, 0.3)
        XCTAssertTrue(snapshot.bannedArtists.isEmpty)
        XCTAssertTrue(snapshot.recentPlayedTrackDates.isEmpty)
        XCTAssertTrue(snapshot.recentlyLoved.isEmpty)
        XCTAssertTrue(snapshot.recentlySkipped.isEmpty)
        XCTAssertTrue(snapshot.recentlyCompleted.isEmpty)
        XCTAssertTrue(snapshot.preferenceNotes.isEmpty)
        await app.finish(.submitSteering("play Forest by Sunrise"))
        XCTAssertEqual(app.currentTrack, track)
    }

    func testFeedbackReversesOnlyAfterSustainedContradiction() async {
        func song(_ index: Int, acoustic: Bool) -> Track {
            .fixture(id: "song-\(index)", title: "Song \(index) " + (acoustic ? "(Acoustic)" : "(Remix)"),
                     artist: "Group \(index)")
        }
        let acoustic = CandidateTrack(track: song(1000, acoustic: true), source: .core)
        let remix = CandidateTrack(track: song(1001, acoustic: false), source: .core)
        let memory = TasteMemoryStore(inMemory: true)
        for i in 0..<48 {
            let likes = i.isMultiple(of: 2)
            memory.recordSignal(track: song(i, acoustic: likes), kind: likes ? .loved : .earlySkip,
                                at: now.addingTimeInterval(-172800 - 240 * Double(48 - i)))
        }
        for i in 0..<14 {
            let likes = i.isMultiple(of: 2)
            memory.recordSignal(track: song(48 + i, acoustic: !likes), kind: likes ? .loved : .earlySkip,
                                at: now.addingTimeInterval(-240 * Double(14 - i)))
            if i == 3 {
                let brief = await memory.fittedModel(now: now)
                XCTAssertGreaterThan(brief.adjustment(for: acoustic), brief.adjustment(for: remix))
            }
        }
        for date in [now, now.addingTimeInterval(30 * 3600)] {
            let adapted = await memory.fittedModel(now: date)
            XCTAssertGreaterThan(adapted.adjustment(for: remix), adapted.adjustment(for: acoustic))
        }
    }

    func testAutoplayAloneCannotTrainMetadataPreference() async {
        let memory = TasteMemoryStore(inMemory: true)
        for i in 0..<40 {
            memory.recordSignal(track: .fixture(id: "\(i)", title: "Piano \(i) (Acoustic)", artist: "Group \(i)"),
                                kind: .completed, at: now.addingTimeInterval(-240 * Double(i)))
        }
        let fitted = await memory.fittedModel(now: now)
        let query = Track.fixture(id: "new", title: "Piano (Acoustic)", artist: "New Artist")
        XCTAssertTrue(fitted.isNeutral)
        XCTAssertEqual(fitted.adjustment(for: CandidateTrack(track: query, source: .core)), 0)
    }

    func testPoliteBlockTargetsTheArtistWithoutTreatingSongTitlesAsBans() async {
        let (app, provider) = localRequestSuite()
        let song = Track.fixture(id: "title", title: "Don't Play", artist: "Other Band")
        await provider.returnHits([song])
        await app.finish(.submitSteering("Play Don't Play by Other Band"))
        XCTAssertEqual(app.currentTrack, song)
        XCTAssertTrue(app.memory.bannedArtists().isEmpty)
        await app.finish(.submitSteering("Hi Mai, could you please never play music by Björk again?"))
        XCTAssertEqual(app.memory.bannedArtists(), ["Björk"])
        await app.finish(.submitSteering("play Army of Me by Bjork"))
        XCTAssertTrue(app.lastError?.contains("blocked") == true)
        XCTAssertEqual(app.currentTrack, song)
    }
}
