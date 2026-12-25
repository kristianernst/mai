import XCTest
@testable import Mai

/// Music that lasts as long as you say.
@MainActor
final class TimedSetTests: XCTestCase {
    private actor Service: MusicProvider {
        var isConnected: Bool { true }
        private(set) var sets: [[Track]] = []
        private var shelf: [Track] = [], isPlaying = false, place = 0.0, current: Track?
        func stock(_ songs: [Track]) { shelf = songs }
        /// The app moves on by itself, so tell the player which song it's on.
        func go(to track: Track, at seconds: Double) { (current, place) = (track, seconds) }
        func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) { ([], []) }
        func searchTracks(query: String, limit: Int) async throws -> [Track] { shelf }
        func searchPlaylists(_ query: String, limit: Int) async throws -> [Track] { shelf }
        func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { shelf.filter { $0.id != track.id } }
        func playSet(tracks: [Track]) async throws { sets.append(tracks); (current, place, isPlaying) = (tracks.first, 0, true) }
        func enqueue(track: Track) async throws {}
        func pause() async throws { isPlaying = false }
        func resume() async throws { isPlaying = true }
        func stop() async { isPlaying = false }
        func seek(to seconds: Double) async throws { place = seconds }
        func currentPlayback() async throws -> PlaybackSnapshot {
            PlaybackSnapshot(currentTrack: current, isPlaying: isPlaying, elapsedSeconds: place, durationSeconds: current?.durationSeconds ?? 0)
        }
    }

    private actor Voice: VoiceOutputEngine {
        private(set) var said: [String] = []
        func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws { said.append(text) }
        func stopSpeaking() async {}
    }

    private struct NoLyrics: LyricsProviding {
        func lyrics(for track: Track) async -> TrackLyrics { TrackLyrics(syncedLines: [], plainLines: [], isInstrumental: false) }
    }

    /// Real-looking lengths, from 2:20 to 5:55.
    private func shelf(_ count: Int) -> [Track] {
        let artists = ["Chet Baker", "Bill Evans", "Nina Simone", "Stan Getz", "Ella Fitzgerald", "Miles Davis", "John Coltrane", "Dave Brubeck"]
        return (0..<count).map { index in
            Track(id: "j\(index)", uri: "ytm:track:j\(index)", title: "Blue Number \(index)", artist: artists[index % artists.count], album: nil,
                  durationSeconds: Double(140 + (index * 61) % 215), provider: .youtubeMusic, artworkURL: nil, releaseYear: nil)
        }
    }

    private func makeApp(_ songs: [Track]) async -> (MaiOrchestrator, Service, Voice) {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.timed.\(UUID().uuidString)")!, useKeychain: false)
        settings.musicProvider = .youtubeMusic
        let service = Service(), voice = Voice()
        await service.stock(songs)
        let app = MaiOrchestrator(
            settings: settings, memory: TasteMemoryStore(inMemory: true),
            audioDirector: AudioDirector(), lyricsService: NoLyrics(), sources: MusicSources(service),
            forceAgentOverride: LocalHeuristicAgent(), systemVoice: voice, cloudVoice: voice)
        return (app, service, voice)
    }

    private func say(_ words: String, to app: MaiOrchestrator) async {
        app.send(.submitSteering(words))
        await app.waitForCurrentAction()
    }

    /// Seconds between the last note and the time that was asked for.
    private func miss(_ app: MaiOrchestrator) -> Double {
        guard let end = app.stopsAt else { return .infinity }
        return abs(app.durationSeconds - app.elapsedSeconds + TimedSet.length(of: app.upcomingQueue) - end.timeIntervalSinceNow)
    }

    private func eventually(_ what: String, _ isTrue: () -> Bool) async {
        for _ in 0..<60 where !isTrue() { try? await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(isTrue(), what)
    }

    // MARK: - Understanding

    func testTimesComeOutOfTheRequest() {
        for (said, music, minutes) in [
            ("play jazz for half an hour", "play jazz", 30.0), ("Something Italian, eleven minutes for the pasta", "Something Italian", 11),
            ("play Wonderwall, 15 minutes", "play Wonderwall", 15), ("play jazz for 20 minutes while I cook", "play jazz", 20), ("play something for 20 minutes while I cook", "play something while I cook", 20),
            ("25 minutes of focus music", "focus music", 25), ("music for the next 45 minutes", nil, 45), ("I've got 20 minutes before the bus", nil, 20),
            ("I have 15 minutes to clean the kitchen", "music to clean the kitchen", 15), ("a 20 minute nap", "music for a nap", 20), ("music for my 30-minute run", "music for my run", 30),
            ("the pasta takes 11 minutes", "music for the pasta", 11), ("play the Beatles for an hour and a half", "play the Beatles", 90), ("play AC/DC for 1 hour 20 minutes", "play AC/DC", 80),
            ("play for 30 minutes then stop", nil, 30), ("keep playing for another hour", nil, 60), ("play this for another 10 minutes", nil, 10), ("jazz, 20 minutes", "jazz", 20),
            ("I need to focus for an hour", "I need to focus", 60),
            ("spil jazz i en halv time", "spil jazz", 30), ("en halv times jazz", "jazz", 30), ("20 minutters rolig musik", "rolig musik", 20), ("spil soul i femogtyve minutter", "spil soul", 25),
            ("et kvarter med soul", "soul", 15), ("jeg har 20 minutter", nil, 20), ("musik i 25 minutter", nil, 25)
        ] as [(String, String?, Double)] {
            let request = TimedRequest(said)
            XCTAssertEqual(request?.end, .after(minutes * 60), said)
            XCTAssertEqual(request?.music, music, said)
        }
        for (said, music, end) in [
            ("play disco until 5", "play disco", .clock(hour: 5, minute: 0, isExact: false)), ("play some jazz until the bus at 8:10", "play some jazz", .clock(hour: 8, minute: 10, isExact: false)),
            ("until 17:30", nil, .clock(hour: 17, minute: 30, isExact: true)), ("something mellow until half past eight", "something mellow", .clock(hour: 8, minute: 30, isExact: false)),
            ("play soul until 5pm", "play soul", .clock(hour: 17, minute: 0, isExact: true)), ("jazz till quarter to nine", "jazz", .clock(hour: 8, minute: 45, isExact: false)),
            ("spil disko til klokken halv ni", "spil disko", .clock(hour: 8, minute: 30, isExact: false)), ("musik til midnat", nil, .clock(hour: 0, minute: 0, isExact: true)),
            ("calm music until I fall asleep", "calm music", .asleep), ("rolig musik indtil jeg falder i søvn", "rolig musik", .asleep)
        ] as [(String, String?, TimedRequest.End)] {
            let request = TimedRequest(said)
            XCTAssertEqual(request?.end, end, said)
            XCTAssertEqual(request?.music, music, said)
        }
    }

    func testTitlesAndOtherTimesAreLeftAlone() {
        for said in ["play 7 minutes in heaven", "4 minutes by madonna", "play 4 minutes", "play all too well (10 minute version)", "what did I play 20 minutes ago", "play time after time by cyndi lauper",
                     "what did I play in the last 30 minutes", "songs under 3 minutes", "a ten minute song", "play it one time", "until the end of time by tupac", "play until it sleeps by metallica",
                     "play til the world ends", "musik til middag", "musik til madlavning", "en sang til", "spil den en gang til", "play five hours by deorro", "i gotta feeling", "play 25 by adele",
                     "play til i collapse", "play rock around the clock", "while my guitar gently weeps", "stop in 20 minutes", "fast forward a minute", "play five minutes to midnight", "play some jazz for an hour long dinner"] {
            XCTAssertNil(TimedRequest(said), said)
        }
    }

    func testAClockTimeIsTheNextOne() throws {
        let calendar = Calendar.current
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 16, minute: 20)))
        for (said, day, hour, minute) in [("until 5", 23, 17, 0), ("until 17:30", 23, 17, 30), ("until 4", 24, 4, 0), ("until 8 in the morning", 24, 8, 0), ("until midnight", 24, 0, 0)] {
            let date = try XCTUnwrap(TimedRequest(said)).date(after: now)
            let parts = calendar.dateComponents([.day, .hour, .minute], from: date)
            XCTAssertEqual([parts.day, parts.hour, parts.minute], [day, hour, minute], said)
        }
    }

    // MARK: - Fitting

    func testRealLengthsEndOnTime() throws {
        for minutes in [9.0, 11, 15, 20, 25, 30, 45] {
            let songs = shelf(20)
            let set = try XCTUnwrap(TimedSet.arrange(songs, toLast: minutes * 60, opensWithFirst: false), "\(minutes)")
            XCTAssertEqual(TimedSet.length(of: set), minutes * 60, accuracy: TimedSet.slack + 1, "\(minutes)")
            XCTAssertEqual(set.map(\.id), songs.filter { set.contains($0) }.map(\.id), "The order they came in stays")
        }
        XCTAssertNil(TimedSet.fit(shelf(3), into: 3600), "Three songs don't last an hour")
        XCTAssertEqual(TimedSet.fit(shelf(3), into: 4), [], "Nothing fits in four seconds, and nothing has to")
    }

    /// Whoever asks for Wonderwall and fifteen minutes gets Wonderwall first, or no timed set at all.
    func testTheSongTheyNamedOpens() {
        var songs = shelf(20)
        songs[0].durationSeconds = 1200
        XCTAssertEqual(TimedSet.arrange(songs, toLast: 1800, opensWithFirst: true)?.first, songs[0])
        XCTAssertNil(TimedSet.arrange(songs, toLast: 900, opensWithFirst: true), "It's too long, and nothing may take its place")
        XCTAssertNotNil(TimedSet.arrange(songs, toLast: 900, opensWithFirst: false))
    }

    /// The pool starts with the best. Four seconds are no reason to take the worst one.
    func testTheBestSongsWinOverAnExactEnd() {
        let lengths = [200.0, 203] + [Double](repeating: 290, count: 10) + [199]
        let pool = lengths.enumerated().map { Track.fixture(id: "\($0)", duration: $1) }
        XCTAssertEqual(TimedSet.fit(pool, into: 400)?.map(\.id), ["0", "1"])
    }

    // MARK: - The whole app

    func testASetEndsWhenAsked() async throws {
        let (app, service, voice) = await makeApp(shelf(24))
        await say("play some jazz for 20 minutes", to: app)
        XCTAssertNotNil(app.currentTrack)
        let end = try XCTUnwrap(app.stopsAt)
        XCTAssertEqual(end.timeIntervalSinceNow, 1200, accuracy: 15)
        await eventually("It ends on time, off by \(miss(app))") { self.miss(app) < 14 }
        let said = await voice.said
        XCTAssertTrue(said.first?.contains("I’ll stop in 20 minutes.") == true, "\(said)")

        // A skip leaves a hole. The rest is chosen again.
        app.send(.next)
        await app.waitForCurrentAction()
        await app.waitForTailReplan()
        if let song = app.currentTrack { await service.go(to: song, at: 0) }
        await eventually("After a skip it still ends on time, off by \(miss(app))") { self.miss(app) < 14 }
        XCTAssertEqual(app.stopsAt, end)
    }

    func testTheLastSongEndsTheMusic() async throws {
        let (app, service, _) = await makeApp(shelf(24))
        await say("play some jazz for 10 minutes", to: app)
        let song = try XCTUnwrap(app.currentTrack), length = try XCTUnwrap(song.durationSeconds)
        // Jump to where this song ends together with the ten minutes.
        await say("stop in 1 minute", to: app)
        await service.go(to: song, at: length - 60)
        await eventually("The song that ends on time is the last") { app.stopsAfterSong }
        XCTAssertEqual(app.state, .playing)
        await service.go(to: song, at: length - 0.3)
        await eventually("It stops with the song") { app.state == .paused }
        XCTAssertNil(app.stopsAt)
    }

    func testOnlyATimeKeepsTheMusicThatIsOn() async throws {
        let (app, service, _) = await makeApp(shelf(24))
        await say("play some jazz", to: app)
        let song = try XCTUnwrap(app.currentTrack)
        XCTAssertNil(app.stopsAt)
        await say("keep playing for 25 minutes", to: app)
        XCTAssertEqual(app.currentTrack?.id, song.id)
        await eventually("The queue is made to fit") { self.miss(app) < 14 }
        let sets = await service.sets
        XCTAssertEqual(sets.count, 1, "Nothing starts over")
    }

    /// What's left of the song that's on, not all of it.
    func testASongThatIsHalfOverCountsHalf() async throws {
        let (app, service, _) = await makeApp(shelf(24))
        await say("play some jazz", to: app)
        await service.go(to: try XCTUnwrap(app.currentTrack), at: 100)
        await eventually("Juju looks how far it is") { app.elapsedSeconds >= 100 }
        await say("keep playing for 25 minutes", to: app)
        await eventually("It ends on time, off by \(miss(app))") { self.miss(app) < 14 }
    }

    func testNothingFoundLeavesNoTimerBehind() async {
        let (app, _, _) = await makeApp([])
        await say("play some jazz for 20 minutes", to: app)
        XCTAssertNil(app.stopsAt)
        await say("play some jazz until 5", to: app)
        XCTAssertNil(app.stopsAt)
    }
}
