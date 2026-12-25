import XCTest
@testable import Mai

/// Everyday requests through the whole app, with a pretend music service.
@MainActor
final class EverydayRequestsTests: XCTestCase {
    private actor Service: MusicProvider {
        var isConnected: Bool { true }
        private(set) var sets: [[Track]] = []
        private(set) var isPlaying = false
        private(set) var place = 0.0
        private var shelf: [Track] = [], record: [Track] = [], top: [Track] = [], length = 200.0
        func know(_ songs: [Track]) { top = songs }
        func fetchTopSongs(by artist: String) async throws -> [Track] { top }
        func fetchLatest(by artist: String, _ kind: Release) async throws -> [Track] { kind == .album ? record : Array(record.prefix(1)) }
        func stock(_ songs: [Track], album: [Track] = [], length: Double = 200) { (shelf, record, self.length) = (songs, album, length) }
        func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) { ([], []) }
        func searchTracks(query: String, limit: Int) async throws -> [Track] { shelf }
        func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { [] }
        func fetchAlbum(_ query: String) async throws -> [Track] { record }
        func playSet(tracks: [Track]) async throws { sets.append(tracks); place = 0; isPlaying = true }
        func enqueue(track: Track) async throws {}
        func pause() async throws { isPlaying = false }
        func resume() async throws { isPlaying = true }
        func stop() async { isPlaying = false }
        func seek(to seconds: Double) async throws { place = seconds }
        /// Every look finds the song a second further on.
        func currentPlayback() async throws -> PlaybackSnapshot {
            if isPlaying { place += 1 }
            return PlaybackSnapshot(currentTrack: sets.last?.first, isPlaying: isPlaying, elapsedSeconds: place, durationSeconds: length)
        }
    }

    private actor Voice: VoiceOutputEngine {
        private(set) var said: [String] = []
        func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws { said.append(text) }
        func stopSpeaking() async {}
    }

    private struct Words: LyricsProviding {
        var lines: [String: String] = [:]
        func lyrics(for track: Track) async -> TrackLyrics {
            TrackLyrics(syncedLines: [], plainLines: lines[track.id].map { [$0] } ?? [], isInstrumental: false)
        }
    }

    private func song(_ id: String, _ title: String, _ artist: String, album: String? = nil) -> Track {
        Track(id: id, uri: "ytm:track:" + id, title: title, artist: artist, album: album, durationSeconds: 200, provider: .youtubeMusic, artworkURL: nil, releaseYear: nil)
    }

    private func makeApp(lyrics: [String: String] = [:], memory: TasteMemoryStore? = nil) -> (MaiOrchestrator, Service, Voice) {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.everyday.\(UUID().uuidString)")!, useKeychain: false)
        settings.musicProvider = .youtubeMusic
        let service = Service(), voice = Voice()
        let app = MaiOrchestrator(
            settings: settings, memory: memory ?? TasteMemoryStore(inMemory: true),
            audioDirector: AudioDirector(), lyricsService: Words(lines: lyrics), sources: MusicSources(service),
            forceAgentOverride: LocalHeuristicAgent(), systemVoice: voice, cloudVoice: voice)
        return (app, service, voice)
    }

    private func say(_ words: String, to app: MaiOrchestrator) async {
        app.send(.submitSteering(words))
        await app.waitForCurrentAction()
    }

    private func start(_ track: Track, in app: MaiOrchestrator) async {
        app.send(.play(track, next: false))
        await app.waitForCurrentAction()
        XCTAssertEqual(app.currentTrack?.id, track.id)
    }

    // MARK: - Finding

    func testALineFromTheLyricsFindsTheRightSong() async {
        let wrong = song("w", "Hello From the Other Side", "Jennifer"), hello = song("h", "Hello", "Adele")
        let (app, service, voice) = makeApp(lyrics: ["h": "Hello from the other side, I must’ve called a thousand times", "w": "La la la"])
        await service.stock([wrong, hello])

        await say("what's that song that goes hello from the other side", to: app)
        XCTAssertNil(app.currentTrack, "A question never starts a song")
        XCTAssertEqual(app.found?.matches.map(\.track.id), ["h"])
        XCTAssertEqual(app.found?.isHistory, false)
        let said = await voice.said
        XCTAssertEqual(said.last, "That’s Hello, by Adele.")

        await say("play it", to: app)
        XCTAssertEqual(app.currentTrack?.id, "h")
        XCTAssertNil(app.found)

        await start(wrong, in: app)
        await say("play the one that goes hello from the other side", to: app)
        XCTAssertEqual(app.currentTrack?.id, "h")
    }

    func testWithoutLyricsMaiSaysItMightBe() async {
        let (app, service, voice) = makeApp()
        await service.stock([song("a", "One", "Somebody"), song("b", "Two", "Somebody"), song("k", "One (Karaoke Version)", "Sing")])
        await say("which song goes la di da di da", to: app)
        XCTAssertEqual(app.found?.matches.map(\.track.id), ["a", "b"])
        let said = await voice.said
        XCTAssertEqual(said.last, "That could be One, by Somebody.")
        await say("the second one", to: app)
        await say("play that", to: app)
        XCTAssertEqual(app.currentTrack?.id, "b")
    }

    func testADanishQuestionDoesNotSilenceAnEnglishAnswer() async {
        let (app, service, voice) = makeApp()
        await service.stock([song("a", "One", "Somebody"), song("b", "Two", "Somebody")])
        await say("hvad hørte jeg i går?", to: app)
        let silent = await voice.said
        XCTAssertTrue(silent.isEmpty, "The voice only speaks English")
        await say("which song goes la di da di da", to: app)
        await say("the second one", to: app)
        let said = await voice.said
        XCTAssertTrue(said.last?.contains("Two") == true, said.last ?? "nothing")
    }

    func testATitleOnItsOwnPlaysThatSong() async {
        let (app, service, _) = makeApp()
        await service.stock([song("live", "Wonderwall (Live)", "Oasis"), song("w", "Wonderwall (Remastered)", "Oasis")])
        for words in ["play wonderwall", "spil wonderwall", "Mai, put on Wonderwall please"] {
            await start(song("x", "Something", "Else"), in: app)
            await say(words, to: app)
            XCTAssertEqual(app.currentTrack?.id, "w", words)
        }
    }

    func testAnArtistStartsWithOneOfTheBigSongs() async {
        let (app, service, voice) = makeApp()
        let big = (1...12).map { song("b\($0)", "Hit \($0)", "Brødrene Olsen") }
        await service.know(big)
        await say("play something by olsen brothers", to: app)
        XCTAssertTrue(big.prefix(4).contains { $0.id == app.currentTrack?.id })
        XCTAssertEqual(app.upcomingQueue.count, 7)
        XCTAssertEqual(Set(app.upcomingQueue.map(\.artist)), ["Brødrene Olsen"])
        let said = await voice.said
        XCTAssertTrue(said.last?.contains("Brødrene Olsen") == true)

        // The same band under its English name, and a song that isn't among the first hits.
        await service.stock([song("fly", "Fly on the Wings of Love", "Brødrene Olsen")])
        await say("play fly on the wings of love by olsen brothers", to: app)
        XCTAssertEqual(app.currentTrack?.id, "fly")
    }

    func testTheLatestIsAskedForByNameOnly() async {
        let (app, service, _) = makeApp()
        let record = ["Encore", "Second"].enumerated().map { song("n\($0)", $1, "Taylor Swift") }
        await service.stock([song("old", "Shake It Off", "Taylor Swift")], album: record)
        for (words, songs) in [("play the new taylor swift", 1), ("play the latest song by taylor swift", 1), ("play taylor swift's newest album", 2)] {
            await start(song("x", "Something", "Else"), in: app)
            await say(words, to: app)
            XCTAssertEqual(app.currentTrack?.id, "n0", words)
            XCTAssertEqual(app.upcomingQueue.count, songs - 1, words)
        }
        // Whatever “the new wallpaper” is, it isn't Taylor Swift.
        await start(song("x", "Something", "Else"), in: app)
        await say("play the new wallpaper", to: app)
        XCTAssertNotEqual(app.currentTrack?.id, "n0")
    }

    func testAnAlbumPlaysInOrder() async {
        let (app, service, _) = makeApp()
        let record = ["Second Hand News", "Dreams", "Never Going Back Again"].enumerated().map { song("r\($0)", $1, "Fleetwood Mac", album: "Rumours") }
        await service.stock([record[1]], album: record)
        await say("play the album rumours by fleetwood mac", to: app)
        XCTAssertEqual([app.currentTrack?.id].compactMap(\.self) + app.upcomingQueue.map(\.id), ["r0", "r1", "r2"])

        await start(record[1], in: app)
        await say("play this whole album", to: app)
        XCTAssertEqual(app.currentTrack?.id, "r0")
        // Another record of that name isn't it.
        await start(record[1], in: app)
        await say("play the album rumours by somebody else entirely", to: app)
        XCTAssertNotEqual(app.currentTrack?.id, "r0")
    }

    func testLikedSongsPlayNewestFirstOrFromOne() async {
        let memory = TasteMemoryStore(inMemory: true)
        let songs = (1...3).map { song("l\($0)", "Liked \($0)", "Artist \($0)") }
        for (index, song) in songs.enumerated() { memory.recordSignal(track: song, kind: .loved, at: Date().addingTimeInterval(Double(index - 10) * 60)) }
        let (app, _, _) = makeApp(memory: memory)
        await say("play my liked songs", to: app)
        XCTAssertEqual([app.currentTrack?.id].compactMap(\.self) + app.upcomingQueue.map(\.id), ["l3", "l2", "l1"])
        app.send(.playLiked(from: songs[1]))
        await app.waitForCurrentAction()
        XCTAssertEqual([app.currentTrack?.id].compactMap(\.self) + app.upcomingQueue.map(\.id), ["l2", "l1", "l3"])

        let (empty, service, _) = makeApp()
        empty.send(.playLiked(from: nil))
        await empty.waitForCurrentAction()
        let sets = await service.sets
        XCTAssertTrue(sets.isEmpty)
    }

    func testAPastEveningPlaysAgainInOrder() async {
        let (app, service, _) = makeApp()
        for id in ["one", "two", "three"] {
            await start(song(id, "Song \(id)", "Artist \(id)"), in: app)
            // Each one plays for a few seconds, without anybody waiting for it.
            for place in [1.0, 4, 7] { app.diary.hear(place) }
        }
        await say("play what I listened to today", to: app)
        let set = await service.sets.last?.map(\.id) ?? []
        XCTAssertEqual(set.prefix(2), ["one", "two"])
        let count = await service.sets.count
        await say("play what I listened to yesterday", to: app)
        let after = await service.sets.count
        XCTAssertEqual(count, after, "Nothing was played yesterday, so the music stays as it is")
    }

    // MARK: - The player itself

    func testSeekingShufflingAndRepeating() async {
        let (app, service, _) = makeApp()
        let record = (1...8).map { song("s\($0)", "Song \($0)", "Artist \($0)", album: "Eight") }
        await service.stock([], album: record)
        await say("play the album eight", to: app)
        XCTAssertEqual(app.currentTrack?.id, "s1")

        let before = app.elapsedSeconds
        await say("fast forward a minute", to: app)
        XCTAssertEqual(app.elapsedSeconds, before + 60, accuracy: 3)
        await say("go to 0:30", to: app)
        XCTAssertEqual(app.elapsedSeconds, 30, accuracy: 3)
        XCTAssertEqual(app.currentTrack?.id, "s1")

        let queue = app.upcomingQueue.map(\.id)
        await say("shuffle the queue", to: app)
        XCTAssertEqual(Set(app.upcomingQueue.map(\.id)), Set(queue))

        await say("put this on repeat", to: app)
        XCTAssertTrue(app.repeatsSong)
        XCTAssertEqual(app.upcomingQueue.first?.id, "s1")
        await say("stop repeating", to: app)
        XCTAssertFalse(app.repeatsSong)
        XCTAssertFalse(app.upcomingQueue.contains { $0.id == "s1" })
        await say("loop this song", to: app)
        await say("skip", to: app)
        XCTAssertFalse(app.repeatsSong, "Skipping ends the repeat")
        XCTAssertNotEqual(app.currentTrack?.id, "s1")
    }

    func testSeekingStopsAtTheEndOfTheSong() async {
        let (app, _, _) = makeApp()
        await start(song("a", "Song", "Artist"), in: app)
        await say("fast forward five minutes", to: app)
        XCTAssertEqual(app.elapsedSeconds, 200, accuracy: 1)
        await say("rewind ten minutes", to: app)
        XCTAssertLessThan(app.elapsedSeconds, 3)
    }

    /// The English voice makes a mess of it, so it's written instead.
    func testANameTheVoiceCannotSayIsWritten() async {
        let (app, _, voice) = makeApp()
        await start(song("y", "夜に駆ける", "ヨルシカ"), in: app)
        app.send(.toggleKeyboardSteer)
        await app.waitForCurrentAction()
        await say("what song is this?", to: app)
        let said = await voice.said
        XCTAssertEqual(said, [])
        XCTAssertTrue(app.conversation?.reply?.contains("夜に駆ける") == true)
    }

    func testTheSleepTimerStopsTheMusicAndCanBeTakenBack() async throws {
        let (app, service, voice) = makeApp()
        await start(song("a", "Song", "Artist"), in: app)
        await say("stop the music in 30 minutes", to: app)
        XCTAssertEqual(app.state, .playing, "Not yet")
        XCTAssertEqual(try XCTUnwrap(app.stopsAt).timeIntervalSinceNow, 1800, accuracy: 5)
        let said = await voice.said
        XCTAssertEqual(said.last, "Okay. I’ll stop in 30 minutes.")
        await say("cancel the timer", to: app)
        XCTAssertNil(app.stopsAt)

        await say("stop in one second", to: app)
        try await Task.sleep(for: .seconds(1.8))
        XCTAssertEqual(app.state, .paused)
        let isPlaying = await service.isPlaying
        XCTAssertFalse(isPlaying)
    }

    func testATimeForThePausedMusicStartsItAgain() async {
        let (app, service, _) = makeApp()
        await start(song("a", "Song", "Artist"), in: app)
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .paused)
        await say("play for 20 minutes", to: app)
        XCTAssertEqual(app.state, .playing)
        let isPlaying = await service.isPlaying
        XCTAssertTrue(isPlaying)
        XCTAssertEqual(app.currentTrack?.id, "a")
        XCTAssertNotNil(app.stopsAt)
    }

    func testStopAfterThisSongWaitsForItsEnd() async throws {
        let (app, service, _) = makeApp()
        await service.stock([], length: 6)
        await start(song("a", "Song", "Artist"), in: app)
        await say("stop after this song", to: app)
        XCTAssertTrue(app.stopsAfterSong)
        XCTAssertEqual(app.state, .playing)
        for _ in 0..<60 where app.state != .paused { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(app.state, .paused)
        XCTAssertEqual(app.currentTrack?.id, "a")
        XCTAssertGreaterThan(app.elapsedSeconds, 5)
        XCTAssertFalse(app.stopsAfterSong)
    }

    func testAskingForADanceOpensItAndKeepsTheMusic() async {
        let (app, _, _) = makeApp()
        await start(song("a", "Song", "Artist"), in: app)
        for words in ["dance with me", "Mai, let's dance!", "do you want to dance with me?", "dans med mig", "skal vi danse"] {
            app.wish = nil
            await say(words, to: app)
            XCTAssertEqual(app.wish, .dance, words)
            XCTAssertEqual(app.state, .playing, words)
            XCTAssertNil(app.conversation, words)
        }
        for words in ["play dance music", "play dance with me by 112", "dance pop", "dancing queen"] {
            XCTAssertFalse(Phrase.dance.matches(Direction.plain(words).joined(separator: " ")), words)
        }
    }

    func testQuestionsAboutTheSongLeaveItAlone() async {
        let (app, service, voice) = makeApp()
        await start(song("n", "Nightcall", "Kavinsky", album: "OutRun"), in: app)
        let sets = await service.sets.count
        await say("what album is this from", to: app)
        let said = await voice.said
        XCTAssertEqual(said.last, "It’s from OutRun.")
        XCTAssertEqual(app.currentTrack?.id, "n")
        XCTAssertEqual(app.state, .playing)
        let after = await service.sets.count
        XCTAssertEqual(sets, after)
    }
}
