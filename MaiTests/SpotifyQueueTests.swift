import XCTest
@testable import Mai

/// Spotify never gives a song back, so it gets each one as late as possible and a long list in one go.
@MainActor
final class SpotifyQueueTests: XCTestCase {
    private actor Spotify: MusicProvider {
        var isConnected: Bool { true }
        private(set) var sets: [(songs: [Track], from: Double)] = []
        private(set) var queued: [Track] = []
        private var has: Set<String> = [], isPlaying = false, place = 1.0, current: Track?
        /// The song that's on, and how far it is.
        func go(to song: Track?, at seconds: Double) { if let song { current = song }; place = seconds }
        func fetchTopic(_ topic: String) async throws -> [Track] { XCTFail("Nobody's playlists can be read there"); return [] }
        func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) { ([], []) }
        private var isDecember = false
        func decorate() { isDecember = true }
        /// Everybody has ten songs.
        func searchTracks(query: String, limit: Int) async throws -> [Track] {
            if isDecember, SongTitle.isChristmas(query) {
                return (0..<min(10, limit)).map { Track.fixture(id: query + String($0), title: $0 % 3 == 2 ? "Bohemian Rhapsody \($0)" : "Last Christmas \(query) \($0)", artist: "Singer \($0)", duration: 200, provider: .spotify) }
            }
            return (0..<min(10, limit)).map { Track.fixture(id: query + String($0), title: "Confetti \(query.prefix(3)) \($0)", artist: query, duration: 200, provider: .spotify) }
        }
        func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { [] }
        func playSet(tracks: [Track]) async throws { try await playSet(tracks: tracks, from: 0) }
        func playSet(tracks: [Track], from seconds: Double) async throws {
            sets.append((tracks, seconds))
            (has, current, place, isPlaying) = (Set(tracks.map(\.id)), tracks.first, max(1, seconds), true)
        }
        func enqueue(track: Track) async throws { queued.append(track); has.insert(track.id) }
        func isLinedUp(_ track: Track) async -> Bool { has.contains(track.id) }
        func pause() async throws { isPlaying = false }
        func resume() async throws { isPlaying = true }
        func stop() async { isPlaying = false }
        func seek(to seconds: Double) async throws { place = seconds }
        func currentPlayback() async throws -> PlaybackSnapshot { PlaybackSnapshot(currentTrack: current, isPlaying: isPlaying, elapsedSeconds: place, durationSeconds: 200) }
    }

    private actor Voice: VoiceOutputEngine {
        func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws {}
        func stopSpeaking() async {}
    }

    private struct NoLyrics: LyricsProviding {
        func lyrics(for track: Track) async -> TrackLyrics { TrackLyrics(syncedLines: [], plainLines: [], isInstrumental: false) }
    }

    private func makeApp() async -> (MaiOrchestrator, Spotify) {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.spotify.\(UUID().uuidString)")!, useKeychain: false)
        settings.musicProvider = .spotify
        let spotify = Spotify(), voice = Voice()
        let app = MaiOrchestrator(
            settings: settings, memory: TasteMemoryStore(inMemory: true),
            audioDirector: AudioDirector(), lyricsService: NoLyrics(), sources: MusicSources(spotify),
            forceAgentOverride: LocalHeuristicAgent(), systemVoice: voice, cloudVoice: voice)
        return (app, spotify)
    }

    private func say(_ words: String, to app: MaiOrchestrator) async {
        app.send(.submitSteering(words))
        await app.waitForCurrentAction()
        await app.waitForOrders()
    }

    func testALongerListGoesOverWhileTheMusicPausesAnyway() async throws {
        let (app, spotify) = await makeApp()
        await say("play party music", to: app)
        let song = try XCTUnwrap(app.currentTrack)
        let waiting = app.upcomingQueue.count
        XCTAssertGreaterThan(waiting, 5)
        await spotify.go(to: nil, at: 42)
        for _ in 0..<40 where app.elapsedSeconds < 40 { try await Task.sleep(for: .milliseconds(100)) }
        var scene = ""
        app.queueAgent = { _, seen, hands in
            await MainActor.run { scene = seen }
            _ = try await hands(.add("same", howMuch: "20", .end))
        }
        await say("add 20 more songs", to: app)
        XCTAssertEqual(app.upcomingQueue.count, waiting + 20)
        let sets = await spotify.sets, queued = await spotify.queued
        XCTAssertEqual(sets.count, 2)
        XCTAssertGreaterThan(sets.last?.songs.count ?? 0, waiting + 1, "The song that plays, what waited, and what was found by then. The rest follows when it's time")
        XCTAssertEqual(sets.last?.songs.first, song)
        XCTAssertGreaterThanOrEqual(sets.last?.from ?? 0, 40, "It goes on where it was")
        XCTAssertTrue(queued.isEmpty, "What's in Spotify's own queue would play after every change of mind")
        XCTAssertFalse(scene.contains("Confetti") || scene.contains(song.artist), "No model sees Spotify's songs: \(scene)")
        XCTAssertTrue(scene.contains("\(waiting) songs"), scene)
    }

    func testTheNextSongGoesOverJustBeforeItsTurn() async throws {
        let (app, spotify) = await makeApp()
        await say("play party music", to: app)
        let songs = [try XCTUnwrap(app.currentTrack)] + app.upcomingQueue
        // One is left, and Juju finds more.
        for song in songs.dropFirst().dropLast() {
            await spotify.go(to: song, at: 3)
            for _ in 0..<60 where app.currentTrack?.id != song.id { try await Task.sleep(for: .milliseconds(100)) }
        }
        XCTAssertEqual(app.upcomingQueue.count, 1)
        app.startProactiveRefill()
        await app.waitForRefill()
        XCTAssertGreaterThan(app.upcomingQueue.count, 5)
        var queued = await spotify.queued
        XCTAssertTrue(queued.isEmpty, "Not yet")
        let last = songs[songs.count - 1]
        await spotify.go(to: last, at: 3)
        for _ in 0..<60 where app.currentTrack?.id != last.id { try await Task.sleep(for: .milliseconds(100)) }
        let next = try XCTUnwrap(app.upcomingQueue.first)
        await spotify.go(to: last, at: 193)
        for _ in 0..<60 where queued.isEmpty { try await Task.sleep(for: .milliseconds(100)); queued = await spotify.queued }
        XCTAssertEqual(queued.map(\.id), [next.id], "One song, and only once")
    }

    func testChristmasStaysChristmas() async throws {
        let (app, spotify) = await makeApp()
        await spotify.decorate()
        app.queueAgent = { _, _, hands in _ = try await hands(.play("christmas songs", howMuch: "25")) }
        await say("25 christmas songs for tonight", to: app)
        let songs = [app.currentTrack].compactMap(\.self) + app.upcomingQueue
        XCTAssertEqual(songs.count, 25)
        for song in songs { XCTAssertTrue(SongTitle.isChristmas(song.title), song.title) }
    }
}
