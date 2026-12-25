import XCTest
@testable import Mai

@MainActor
final class FindItAgainTests: XCTestCase {
    private let soul = Track.fixture(id: "soul", title: "Tell Me Something Good", artist: "Rufus")
    private let jazz = Track.fixture(id: "jazz", title: "Almost Blue", artist: "Chet Baker")
    private let other = Track.fixture(id: "other", title: "Around the World", artist: "Daft Punk")

    private actor Player: MusicProvider {
        var isConnected: Bool { true }
        private(set) var sets: [[Track]] = []
        private(set) var queued: [Track] = []
        private var place = 0.0
        func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) { ([], []) }
        private var shelf: [Track] = []
        func stock(_ tracks: [Track]) { shelf = tracks }
        func searchTracks(query: String, limit: Int) async throws -> [Track] { shelf }
        func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { [] }
        func playSet(tracks: [Track]) async throws { sets.append(tracks); place = 0 }
        func enqueue(track: Track) async throws { queued.append(track) }
        func pause() async throws {}
        func resume() async throws {}
        func stop() async {}
        func seek(to seconds: Double) async throws { place = seconds }
        /// Every look finds the song a second further on.
        func currentPlayback() async throws -> PlaybackSnapshot {
            place += 1
            return PlaybackSnapshot(currentTrack: sets.last?.first, isPlaying: true, elapsedSeconds: place, durationSeconds: 200)
        }
    }

    private func makeApp() -> (MaiOrchestrator, Player, ListeningDiary) {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.found.\(UUID().uuidString)")!, useKeychain: false)
        settings.musicProvider = .youtubeMusic
        settings.talksBetweenSongs = false
        let player = Player(), diary = ListeningDiary()
        let app = MaiOrchestrator(
            settings: settings, memory: TasteMemoryStore(inMemory: true), diary: diary,
            audioDirector: AudioDirector(), lyricsService: LyricsService(session: MockURLProtocol.makeSession()),
            sources: MusicSources(player), forceAgentOverride: LocalHeuristicAgent()
        )
        return (app, player, diary)
    }

    private func say(_ words: String, to app: MaiOrchestrator) async {
        app.send(.submitSteering(words))
        await app.waitForCurrentAction()
    }

    /// Listens long enough for the diary to notice.
    private func listen(_ app: MaiOrchestrator, to song: Track) async throws {
        app.send(.play(song, next: false))
        await app.waitForCurrentAction()
        XCTAssertEqual(app.currentTrack?.id, song.id)
        try await Task.sleep(for: .seconds(1.8))
    }

    func testAskingShowsTheSongAndLeavesTheMusicAlone() async throws {
        let (app, player, diary) = makeApp()
        try await listen(app, to: jazz)
        app.send(.toggleLove)
        try await listen(app, to: other)
        let before = await player.sets.count, place = app.elapsedSeconds

        app.send(.submitSteering("what was that jazz song I loved today?"))
        await app.waitForCurrentAction()
        XCTAssertEqual(app.found?.matches.first?.track.id, "jazz")
        XCTAssertEqual(app.currentTrack?.id, "other")
        XCTAssertGreaterThanOrEqual(app.elapsedSeconds, place)
        let after = await player.sets.count
        XCTAssertEqual(before, after, "Asking never starts a song")

        app.send(.submitSteering("play that"))
        await app.waitForCurrentAction()
        XCTAssertEqual(app.currentTrack?.id, "jazz")
        XCTAssertNil(app.found, "The answer is used up")

        let plays = await diary.plays()
        XCTAssertEqual(plays.suffix(2).map(\.track.id).sorted(), ["jazz", "other"])
        XCTAssertTrue(plays.allSatisfy { ($0.heard ?? 0) > 0 && $0.requested == true })
    }

    /// A look back is over when something else begins, and nobody else gets to see it.
    func testWhatWasFoundIsPutAwayInTime() async throws {
        let (app, _, _) = makeApp()
        try await listen(app, to: jazz)
        try await listen(app, to: other)
        let question = "what was that jazz song I heard today?"
        await say(question, to: app)
        XCTAssertEqual(app.found?.matches.first?.track.id, "jazz")
        await say("what was that polka song I heard today?", to: app)
        XCTAssertEqual(app.found?.matches.first?.track.id, "jazz", "Finding nothing takes nothing away")
        await say("what song is this?", to: app)
        XCTAssertNil(app.found)
        await say(question, to: app)
        XCTAssertNotNil(app.found)
        app.send(.scenePhaseChanged(.background))
        XCTAssertNil(app.found)
    }

    func testAPlayThatDoesNotCountIsGoneFromTheHistory() async throws {
        let (app, _, diary) = makeApp()
        try await listen(app, to: jazz)
        try await listen(app, to: other)
        await say("forget the last song I played", to: app)
        var plays = await diary.plays().map(\.track.id)
        XCTAssertEqual(plays, ["other"])
        XCTAssertEqual(Set(app.memory.recentRecordingIDs()), ["other"])
        await say("don't count this", to: app)
        plays = await diary.plays().map(\.track.id)
        XCTAssertEqual(plays, [])
        XCTAssertEqual(app.currentTrack?.id, "other", "The music goes on")
    }

    /// “Never mind” brings back what was forgotten a moment ago, but not what somebody deleted since.
    func testWhatIsDeletedStaysDeleted() async throws {
        for deletion in ["everything", "the history", "the account"] {
            let (app, _, diary) = makeApp()
            try await listen(app, to: jazz)
            app.addHeart(jazz)
            await say("I love Chet Baker", to: app)
            await say("forget everything about Chet Baker", to: app)
            XCTAssertTrue(app.memory.lovedSongs().isEmpty)
            switch deletion {
            case "everything": try await app.resetTasteMemory()
            case "the history": try await app.deleteHistory()
            default: app.disconnect(.youtubeMusic)
            }
            await say("never mind", to: app)
            let plays = await diary.plays()
            XCTAssertEqual(plays.map(\.track.id), [], deletion)
            XCTAssertTrue(app.memory.recentRecordingIDs().isEmpty, deletion)
            if deletion == "everything" { XCTAssertTrue(app.memory.notes.isEmpty && app.memory.lovedSongs().isEmpty) }
        }
    }

    func testDeletingEverythingDeletesTheHistory() async throws {
        let (app, _, diary) = makeApp()
        try await listen(app, to: soul)
        var plays = await diary.plays()
        XCTAssertEqual(plays.map(\.track.id), ["soul"])
        try await app.resetTasteMemory()
        plays = await diary.plays()
        XCTAssertTrue(plays.isEmpty)
    }

    /// Bringing over older plays can take longer than starting a song.
    func testASongStartedDuringTheImportIsWrittenDownOnce() async throws {
        let memory = TasteMemoryStore(inMemory: true)
        memory.recordPlayStart(track: soul, at: Date().addingTimeInterval(-3600))
        let diary = ListeningDiary(open: { Thread.sleep(forTimeInterval: 0.3); return try ListeningJournal(inMemory: true) })
        diary.prepare(from: memory)
        try await Task.sleep(for: .seconds(0.05))
        memory.recordPlayStart(track: jazz)
        diary.begin(jazz, requested: true)
        for place in 1...3 { diary.hear(Double(place)) }
        diary.finish(.completed)
        let plays = await diary.plays()
        XCTAssertEqual(plays.map(\.track.id).sorted(), ["jazz", "soul"])
    }

    func testSongsCanBeQueuedOrDismissed() async throws {
        let (app, player, _) = makeApp()
        try await listen(app, to: jazz)
        try await listen(app, to: other)
        for (choice, isQueued) in [(RecallIntent.dismiss, false), (.queue(0), true)] {
            app.send(.submitSteering("which jazz song did I play earlier today?"))
            await app.waitForCurrentAction()
            XCTAssertEqual(app.found?.matches.first?.track.id, "jazz")
            app.send(.recall(choice))
            await app.waitForCurrentAction()
            XCTAssertNil(app.found)
            XCTAssertEqual(app.currentTrack?.id, "other")
            let queued = await player.queued.contains { $0.id == "jazz" }
            XCTAssertEqual(queued, isQueued)
        }
    }

    /// Nothing is indexed in private, so the search results themselves have to do.
    func testAPrivateSessionStillFindsSongs() async throws {
        let (app, player, diary) = makeApp()
        await player.stock([Track.fixture(id: "black", title: "Blackbird (Remastered 2009)", artist: "The Beatles")])
        app.setPrivate(true)
        app.send(.submitSteering("play blackbird by the beatles"))
        await app.waitForCurrentAction()
        XCTAssertEqual(app.currentTrack?.id, "black")
        try await Task.sleep(for: .seconds(1.8))
        let plays = await diary.plays()
        XCTAssertTrue(plays.isEmpty)
        let indexed = await app.catalog.recording(id: "black", provider: .youtubeMusic)
        XCTAssertNil(indexed)
    }

    func testAPrivateSessionLeavesNothingBehind() async throws {
        let (app, _, diary) = makeApp()
        app.send(.submitSteering("private session"))
        await app.waitForCurrentAction()
        XCTAssertTrue(diary.isPrivate)
        try await listen(app, to: soul)
        let secret = await diary.plays()
        XCTAssertTrue(secret.isEmpty)
        let given = await app.dreams.sources?()
        XCTAssertNil(given, "No dream looks at it")
        XCTAssertTrue(app.memory.recentRecordingIDs().isEmpty)

        app.send(.submitSteering("end private session"))
        await app.waitForCurrentAction()
        try await listen(app, to: jazz)
        let plays = await diary.plays()
        XCTAssertEqual(plays.map(\.track.id), ["jazz"])
        try await app.deleteHistory()
        let left = await diary.plays()
        XCTAssertTrue(left.isEmpty)
    }

    func testOnlyClearWordsChangePrivacy() {
        for text in ["private session", "go private", "start a private session", "incognito mode"] { XCTAssertEqual(Phrase.privacy(text), true, text) }
        for text in ["end private session", "stop the private session", "private mode off", "leave incognito"] { XCTAssertEqual(Phrase.privacy(text), false, text) }
        for text in ["play private dancer", "private eyes by hall and oates", "something private"] { XCTAssertNil(Phrase.privacy(text), text) }
    }
}
