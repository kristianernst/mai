import Foundation
import XCTest
@testable import Mai

@MainActor
final class LocalDJIntegrationTests: XCTestCase {
    private let recording = Track.fixture(id: "original", title: "Instant Crush (feat. Julian Casablancas)",
                                          artist: "Daft Punk, Julian Casablancas")
    private let cover = Track.fixture(id: "cover", title: "Instant Crush", artist: "Glaceo")
    private let remix = Track.fixture(id: "remix", title: "Instant Crush (Dance Remix)", artist: "Daft Punk")

    func testNamedRequestSkipsCoverRemixAndUnrelatedTopHitsThenReplaysFromIndex() async {
        let (app, source) = localRequestSuite()
        await source.returnHits([cover, remix, RequestCatalog.song, recording])
        for command in ["Play Instant Crush by Daft Punk", "Hey Mai, please play Instant Crush by Daft Punk!"] {
            app.send(.submitSteering(command))
            await app.waitForCurrentAction()
            XCTAssertEqual(app.state, .playing)
            XCTAssertEqual(app.currentTrack?.id, recording.id)
        }
        let searches = await source.searchCount
        let library = await source.libraryCount
        let related = await source.relatedCount
        XCTAssertEqual(searches, 1)
        XCTAssertEqual(library + related, 0)
        let suggested = await app.suggestions(for: "insta")
        XCTAssertEqual(suggested.first?.id, recording.id)
        let specific = await app.suggestions(for: "play Instant Crush by Daft")
        XCTAssertFalse(specific.contains(cover))
        XCTAssertEqual(specific.first?.id, recording.id)
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
    }

    func testMissLeavesPlaybackAloneAndBanWinsEvenWhenARecordingIsIndexed() async {
        let (app, provider) = localRequestSuite()
        app.send(.submitSteering("play Night Drive by Paper Moons"))
        await app.waitForCurrentAction()
        await provider.returnHits([cover, remix])
        app.send(.submitSteering("play Instant Crush by Daft Punk"))
        await app.waitForCurrentAction()
        XCTAssertTrue(app.lastError?.contains("Couldn’t find") == true)
        XCTAssertEqual(app.state, .playing)
        XCTAssertEqual(app.currentTrack?.id, RequestCatalog.song.id)

        await app.catalog.ingest([recording])
        app.send(.submitSteering("Hey Mai, never play Daft Punk"))
        await app.waitForCurrentAction()
        XCTAssertTrue(app.memory.bannedArtists().contains("Daft Punk"))
        let hits = await app.suggestions(for: "play instant crush by daft punk")
        XCTAssertTrue(hits.isEmpty)
        app.send(.submitSteering("play Instant Crush by Daft Punk"))
        await app.waitForCurrentAction()
        XCTAssertTrue(app.lastError?.contains("blocked") == true)
        let plays = await provider.played
        XCTAssertEqual(plays.map(\.id), [RequestCatalog.song.id])
        XCTAssertNoThrow(try app.memory.removeBan("Daft Punk"))
        app.send(.submitSteering("queue Instant Crush by Daft Punk next"))
        await app.waitForCurrentAction()
        XCTAssertEqual(app.upcomingQueue.map(\.id), [recording.id])
        XCTAssertEqual(app.currentTrack?.id, RequestCatalog.song.id)
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
    }

    func testTapRevalidatesIDAfterReorderingAndResetInvalidatesSuggestions() async throws {
        let (app, provider) = localRequestSuite()
        await app.catalog.ingest([recording])
        let first = await app.suggestions(for: "insta")
        XCTAssertEqual(first.map(\.id), [recording.id])
        await app.catalog.ingest([cover, remix, .fixture(id: "other", title: "Instant Crush", artist: "Other")])
        app.send(.toggleKeyboardSteer)
        await app.waitForCurrentAction()
        app.send(.playSuggestion(recording, query: "insta"))
        await app.waitForCurrentAction()
        XCTAssertEqual(app.currentTrack?.id, recording.id)
        XCTAssertFalse(app.isListeningKeyboardMode)
        app.send(.loveCurrentTrack)
        let trained = await app.memory.fittedModel()
        XCTAssertEqual(trained.updateCount, 1)
        try await app.resetTasteMemory()
        let reset = await app.memory.fittedModel()
        XCTAssertTrue(reset.isNeutral)
        XCTAssertFalse(app.isCurrentTrackLoved)
        let suggestions = await app.suggestions(for: "insta")
        XCTAssertTrue(suggestions.isEmpty)
        app.send(.playSuggestion(recording, query: "insta"))
        await app.waitForCurrentAction()
        let played = await provider.played
        let searches = await provider.searchCount
        XCTAssertEqual(played.count, 1)
        XCTAssertEqual(searches, 0)
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
    }

    func testPauseResumeAndRestartFromComposerLeaveNoDeadListeningState() async {
        let (app, _) = localRequestSuite()
        app.send(.submitSteering("play Night Drive by Paper Moons"))
        await app.waitForCurrentAction()
        for (command, expected) in [("Pause the music for a minute", AgentState.paused),
                                    ("Resume playback", .playing), ("restart", .playing)] {
            app.send(.toggleKeyboardSteer)
            await app.waitForCurrentAction()
            XCTAssertEqual(app.state, .listening)
            app.send(.submitSteering(command))
            await app.waitForCurrentAction()
            XCTAssertEqual(app.state, expected)
            XCTAssertFalse(app.isListeningKeyboardMode)
        }
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
    }

    func testFavoriteOpensMixWithoutRepeatingOrIgnoringBlocks() async {
        let (app, provider) = localRequestSuite()
        let next = Track.fixture(id: "new", title: "Daybreak", artist: "Paper Moons")
        let blocked = Track.fixture(id: "blocked", title: "Eclipse", artist: "Paper Moons")
        await provider.returnHits([RequestCatalog.song, blocked, cover, next])
        app.memory.addPreference(blocked.title, isBan: true)
        app.memory.recordSignal(track: RequestCatalog.song, kind: .loved)
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        let songs = [app.currentTrack].compactMap { $0 } + app.upcomingQueue
        XCTAssertTrue(songs.contains { $0.id == next.id }, "\(songs.map(\.title))")
        XCTAssertTrue(songs.allSatisfy { ![blocked.id, cover.id].contains($0.id) })
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
    }

    func testLearningUsesOneOutcomePerPlayAndExpiresAtFourteenDays() async {
        let memory = TasteMemoryStore(inMemory: true)
        let date = Date()
        memory.recordPlayStart(track: recording, wasDiscovery: true, at: date)
        for signal in [ListeningSignalKind.loved, .completed, .earlySkip, .earlySkip] {
            memory.recordSignal(track: recording, kind: signal, at: date)
        }
        let snapshot = memory.snapshot(recentFromProvider: [], likedFromProvider: [])
        XCTAssertEqual(snapshot.consecutiveEarlySkips, 0)
        XCTAssertTrue(snapshot.recentlySkipped.isEmpty)
        XCTAssertEqual(snapshot.explorationTemperature, 0.36, accuracy: 0.0001)
        let learned = await memory.fittedModel(now: date.addingTimeInterval(60))
        XCTAssertEqual(learned.updateCount, 1)
        XCTAssertGreaterThan(learned.adjustment(for: CandidateTrack(track: recording, source: .core)), 0)
        let expired = await memory.fittedModel(now: date.addingTimeInterval(14 * 86400))
        XCTAssertTrue(expired.isNeutral)
    }

    func testBoundedReplayAndCachedModelCost() async {
        let memory = TasteMemoryStore(inMemory: true)
        let now = Date()
        for i in 0..<210 {
            let time = now.addingTimeInterval(Double(i - 210) * 60)
            let track = Track.fixture(id: "item-\(i)", title: i.isMultiple(of: 2) ? "Horizon \(i) (Acoustic)" : "Tonight \(i) (VIP Remix)", artist: "Performer \(i)")
            memory.recordSignal(track: track, kind: i.isMultiple(of: 2) ? .loved : .earlySkip, at: time)
        }
        var model = LocalTasteModel()
        let fit = await ContinuousClock().measure { model = await memory.fittedModel(now: now) }
        XCTAssertEqual(model.updateCount, 200)
        let cached = await ContinuousClock().measure {
            for _ in 0..<100 {
                let again = await memory.fittedModel(now: now)
                XCTAssertEqual(again.updateCount, 200)
            }
        }
        print("MAI_BENCH replay=200 fit_seconds=\(fit) cached_100_seconds=\(cached) features=\(model.storedFeatureCount)")
    }

    func testParsingRespectsSongTitlesAndQueueIntent() {
        XCTAssertEqual(SongRequest("Play Stand By Me by Ben E. King")?.title, "Stand By Me")
        XCTAssertEqual(SongRequest("Play Time Moves Slow by BADBADNOTGOOD next")?.queue, true)
        XCTAssertEqual(SongRequest("Queue up Time Moves Slow by BADBADNOTGOOD next")?.artist, "BADBADNOTGOOD")
        XCTAssertNil(SongRequest("Play songs by Radiohead"))
        XCTAssertNil(SongRequest("Play the album In Rainbows by Radiohead"))
        XCTAssertNil(SongRequest("Never play Night Drive by Paper Moons"))
        XCTAssertEqual(SongRequest.suggestionQuery("play Don't Stop"), "Don't Stop")
        XCTAssertNil(SongRequest.suggestionQuery("don't play Prince"))
        XCTAssertEqual(LocalHeuristicAgent.extractBanTarget(from: "never play this song", currentTrack: recording), recording.title)
    }
}
