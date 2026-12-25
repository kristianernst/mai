import Foundation
import XCTest
@testable import Mai

actor RequestCatalog: MusicProvider {
    static let song = Track.fixture(id: "night", title: "Night Drive", artist: "Paper Moons")
    var isConnected: Bool { true }
    private(set) var searchCount = 0
    private(set) var libraryCount = 0
    private(set) var relatedCount = 0
    private(set) var played: [Track] = []
    var hits = [song]
    func returnHits(_ tracks: [Track]) { hits = tracks }

    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) {
        libraryCount += 1
        return ([], [])
    }
    func searchTracks(query: String, limit: Int) async throws -> [Track] {
        searchCount += 1
        return Array(hits.prefix(limit))
    }
    func fetchRelated(to track: Track, limit: Int) async throws -> [Track] {
        relatedCount += 1
        return [Track.fixture(id: "related-\(relatedCount)", title: "Track \(relatedCount)", artist: "Artist \(relatedCount)")]
    }
    func playSet(tracks: [Track]) async throws {
        if let first = tracks.first { played.append(first) }
    }
    func currentPlayback() async throws -> PlaybackSnapshot { .empty }
    func enqueue(track: Track) async throws {}
    func pause() async throws {}
    func resume() async throws {}
    func stop() async {}
    func seek(to seconds: Double) async throws {}
}

private struct NoVoice: VoiceOutputEngine {
    func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws {}
    func stopSpeaking() async {}
}

@MainActor
func localRequestSuite() -> (MaiOrchestrator, RequestCatalog) {
    let source = RequestCatalog()
    let defaults = UserDefaults(suiteName: "mai.request.\(UUID().uuidString)")!
    let settings = AppSettings(defaults: defaults, useKeychain: false)
    settings.musicProvider = .youtubeMusic
    settings.talksBetweenSongs = false
    let orchestrator = MaiOrchestrator(
        settings: settings, memory: TasteMemoryStore(inMemory: true),
        audioDirector: AudioDirector(), lyricsService: LyricsService(session: MockURLProtocol.makeSession()),
        sources: MusicSources(source),
        forceAgentOverride: LocalHeuristicAgent(), systemVoice: NoVoice()
    )
    return (orchestrator, source)
}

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
            await app.finish(.submitSteering(command))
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
    }

    func testMissLeavesPlaybackAloneAndBanWinsEvenWhenARecordingIsIndexed() async {
        let (app, provider) = localRequestSuite()
        await app.finish(.submitSteering("play Night Drive by Paper Moons"))
        await provider.returnHits([cover, remix])
        await app.finish(.submitSteering("play Instant Crush by Daft Punk"))
        XCTAssertTrue(app.lastError?.contains("Couldn’t find") == true)
        XCTAssertEqual(app.state, .playing)
        XCTAssertEqual(app.currentTrack?.id, RequestCatalog.song.id)

        await app.catalog.ingest([recording])
        await app.finish(.submitSteering("Hey Mai, never play Daft Punk"))
        XCTAssertTrue(app.memory.bannedArtists().contains("Daft Punk"))
        let hits = await app.suggestions(for: "play instant crush by daft punk")
        XCTAssertTrue(hits.isEmpty)
        await app.finish(.submitSteering("play Instant Crush by Daft Punk"))
        XCTAssertTrue(app.lastError?.contains("blocked") == true)
        let plays = await provider.played
        XCTAssertEqual(plays.map(\.id), [RequestCatalog.song.id])
        XCTAssertNoThrow(try app.memory.removeBan("Daft Punk"))
        await app.finish(.submitSteering("queue Instant Crush by Daft Punk next"))
        XCTAssertEqual(app.upcomingQueue.map(\.id), [recording.id])
        XCTAssertEqual(app.currentTrack?.id, RequestCatalog.song.id)
    }

    func testTapRevalidatesIDAfterReorderingAndResetInvalidatesSuggestions() async throws {
        let (app, provider) = localRequestSuite()
        await app.catalog.ingest([recording])
        let first = await app.suggestions(for: "insta")
        XCTAssertEqual(first.map(\.id), [recording.id])
        await app.catalog.ingest([cover, remix, .fixture(id: "other", title: "Instant Crush", artist: "Other")])
        await app.finish(.toggleKeyboardSteer, .playSuggestion(recording, query: "insta"))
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
        await app.finish(.playSuggestion(recording, query: "insta"))
        let played = await provider.played
        let searches = await provider.searchCount
        XCTAssertEqual(played.count, 1)
        XCTAssertEqual(searches, 0)
    }

    func testPauseResumeAndRestartFromComposerLeaveNoDeadListeningState() async {
        let (app, _) = localRequestSuite()
        await app.finish(.submitSteering("play Night Drive by Paper Moons"))
        for (command, expected) in [("Pause the music for a minute", AgentState.paused),
                                    ("Resume playback", .playing), ("restart", .playing)] {
            await app.finish(.toggleKeyboardSteer)
            XCTAssertEqual(app.state, .listening)
            await app.finish(.submitSteering(command))
            XCTAssertEqual(app.state, expected)
            XCTAssertFalse(app.isListeningKeyboardMode)
        }
    }

    func testFavoriteOpensMixWithoutRepeatingOrIgnoringBlocks() async {
        let (app, provider) = localRequestSuite()
        let next = Track.fixture(id: "new", title: "Daybreak", artist: "Paper Moons")
        let blocked = Track.fixture(id: "blocked", title: "Eclipse", artist: "Paper Moons")
        await provider.returnHits([RequestCatalog.song, blocked, cover, next])
        app.memory.addPreference(blocked.title, isBan: true)
        app.memory.recordSignal(track: RequestCatalog.song, kind: .loved)
        await app.finish(.togglePlayPause)
        let songs = [app.currentTrack].compactMap { $0 } + app.upcomingQueue
        XCTAssertTrue(songs.contains { $0.id == next.id }, "\(songs.map(\.title))")
        XCTAssertTrue(songs.allSatisfy { ![blocked.id, cover.id].contains($0.id) })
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

    func testOnlyTheLastTwoHundredSignalsCount() async {
        let memory = TasteMemoryStore(inMemory: true)
        let now = Date()
        for i in 0..<210 {
            let time = now.addingTimeInterval(Double(i - 210) * 60)
            let track = Track.fixture(id: "item-\(i)", title: i.isMultiple(of: 2) ? "Horizon \(i) (Acoustic)" : "Tonight \(i) (VIP Remix)", artist: "Performer \(i)")
            memory.recordSignal(track: track, kind: i.isMultiple(of: 2) ? .loved : .earlySkip, at: time)
        }
        let model = await memory.fittedModel(now: now)
        XCTAssertEqual(model.updateCount, 200)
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
