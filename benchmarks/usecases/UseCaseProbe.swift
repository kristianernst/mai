import XCTest
@testable import Mai

/// Temporary. Things people really say, run through the whole app with real search
/// results. Nothing plays and nothing is spoken.
@MainActor
final class UseCaseProbe: XCTestCase {
    private actor Shelf: MusicProvider {
        let real: YouTubeMusicProvider
        private(set) var asked: [String] = []
        private(set) var queued: [Track] = []
        private(set) var isPlaying = false
        private var set: [Track] = []
        private(set) var place = 0.0
        init(_ real: YouTubeMusicProvider) { self.real = real }
        var isConnected: Bool { true }
        func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) { ([], []) }
        func searchTracks(query: String, limit: Int) async throws -> [Track] { asked.append(query); return try await real.searchTracks(query: query, limit: limit) }
        func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { asked.append("~" + track.title); return try await real.fetchRelated(to: track, limit: limit) }
        func fetchAlbum(_ query: String) async throws -> [Track] { asked.append("album " + query); return try await real.fetchAlbum(query) }
        func fetchTopSongs(by artist: String) async throws -> [Track] { asked.append("top " + artist); return try await real.fetchTopSongs(by: artist) }
        func fetchLatest(by artist: String, _ kind: Release) async throws -> [Track] { asked.append("latest " + artist); return try await real.fetchLatest(by: artist, kind) }
        func searchPlaylists(_ query: String, limit: Int) async throws -> [Track] { asked.append("playlists " + query); return try await real.searchPlaylists(query, limit: limit) }
        func fetchNewReleases(limit: Int) async throws -> [Track] { asked.append("new"); return try await real.fetchNewReleases(limit: limit) }
        func playSet(tracks: [Track]) async throws { set = tracks; place = 0; isPlaying = true }
        func enqueue(track: Track) async throws { queued.append(track) }
        func pause() async throws { isPlaying = false }
        func resume() async throws { isPlaying = true }
        func stop() async { isPlaying = false }
        func seek(to seconds: Double) async throws { place = seconds }
        func currentPlayback() async throws -> PlaybackSnapshot {
            if isPlaying { place += 0.5 }
            return PlaybackSnapshot(currentTrack: set.first, isPlaying: isPlaying, elapsedSeconds: place, durationSeconds: set.first?.durationSeconds ?? 240)
        }
    }

    private actor Ear: VoiceOutputEngine {
        private(set) var said: [String] = []
        func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws { said.append(text) }
        func stopSpeaking() async {}
    }

    private struct Outcome: Codable, Sendable {
        var id = "", playing = "", said = "", wanted = "", now = "", queue: [String] = [], found: [String] = [], reply: [String] = []
        var seconds = 0.0, sounding = false, place = 0.0, asked: [String] = [], loved = false, banned: [String] = []
    }

    private static let past: [(String, String, Double, Int, Bool)] = [
        ("Tell Me Something Good", "Rufus", 6, 20, true), ("Let's Stay Together", "Al Green", 6, 20, false), ("Cruisin'", "Smokey Robinson", 6, 21, false),
        ("Leave The Door Open", "Silk Sonic", 5, 19, true), ("Redbone", "Childish Gambino", 4, 22, false), ("Dreams", "Fleetwood Mac", 3, 18, false),
        ("Instant Crush", "Daft Punk", 3, 18, false), ("Take Five", "Dave Brubeck", 2, 8, false), ("Blue in Green", "Miles Davis", 2, 8, true),
        ("Yellow", "Coldplay", 2, 9, false), ("Midt om natten", "Kim Larsen", 1, 20, false), ("Blinding Lights", "The Weeknd", 1, 20, false),
        ("Nightcall", "Kavinsky", 1, 21, true), ("Texas Sun", "Khruangbin", 1, 21, false),
    ]

    private var pending: [[String]] = [], results: [Outcome] = []
    private func take() -> [String]? { pending.isEmpty ? nil : pending.removeFirst() }

    private static func provider() -> YouTubeMusicProvider {
        YouTubeMusicProvider(baseURLProvider: { "http://127.0.0.1:18766" }, tokenProvider: { "" }, audioDirector: AudioDirector())
    }

    func testEverythingPeopleSay() async throws {
        continueAfterFailure = true
        let real = Self.provider(), shelf = Shelf(real)
        var known: [String: Track] = [:]
        for (title, artist, _, _, _) in Self.past {
            let hits = (try? await shelf.searchTracks(query: "\(title) \(artist)", limit: 5)) ?? []
            known[title] = SongRequest("play \(title) by \(artist)")?.closest(in: hits) ?? hits.first
        }
        let only = ProcessInfo.processInfo.environment["CASES"].map { Set($0.map(String.init)) }
        let cases = try String(contentsOfFile: "/tmp/mai-probe/cases/cases.txt", encoding: .utf8).split(separator: "\n").map { $0.components(separatedBy: "|") }
            .filter { only?.contains(String($0[0].prefix(1))) ?? true }
        let past = known
        pending = cases
        let workers = (0..<4).map { _ in Task { while let one = self.take() { self.results.append(await Self.run(one, known: past)); try? JSONEncoder().encode(self.results).write(to: URL(fileURLWithPath: "/tmp/mai-probe/cases/partial.json")) } } }
        for worker in workers { await worker.value }
        let order = Dictionary(uniqueKeysWithValues: cases.enumerated().map { ($0.element[0], $0.offset) })
        results.sort { order[$0.id]! < order[$1.id]! }
        try JSONEncoder().encode(results).write(to: URL(fileURLWithPath: "/tmp/mai-probe/cases/out.json"))
    }

    private static func run(_ one: [String], known: [String: Track]) async -> Outcome {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.case.\(UUID().uuidString)")!, useKeychain: false)
        settings.musicProvider = .youtubeMusic
        settings.talksBetweenSongs = true
        let memory = TasteMemoryStore(inMemory: true), calendar = Calendar.current
        for (index, (title, _, days, hour, loved)) in past.enumerated() {
            guard let track = known[title] else { continue }
            let day = calendar.date(byAdding: .day, value: -Int(days), to: calendar.startOfDay(for: Date()))!
            let date = calendar.date(byAdding: .minute, value: hour * 60 + index * 4 % 50, to: day)!
            memory.recordPlayStart(track: track, at: date)
            if loved { memory.recordSignal(track: track, kind: .loved, at: date.addingTimeInterval(60)) }
        }
        let shelf = Shelf(provider()), ear = Ear()
        let app = MaiOrchestrator(
            settings: settings, memory: memory,
            spotifyAuth: SpotifyAuthManager(session: MockURLProtocol.makeSession(), secrets: InMemorySecretStore()),
            audioDirector: AudioDirector(), lyricsService: LyricsService(),
            spotifyProvider: shelf, ytmProvider: shelf, systemVoice: ear, cloudVoice: ear)
        if !one[1].isEmpty {
            let name = one[1].components(separatedBy: " / ")
            if let track = known[name[0]] {
                app.send(.play(track, next: false))
                await app.waitForCurrentAction()
                try? await Task.sleep(for: .seconds(1.2))
            }
        }
        let before = app.currentTrack
        var notes: [String] = [], began = Date()
        for words in one[2].components(separatedBy: " >> ") {
            began = Date()
            app.send(.submitSteering(words))
            let done = Task { await app.waitForCurrentAction() }
            let limit = Task { try? await Task.sleep(for: .seconds(20)); done.cancel() }
            let watch = Task { @MainActor in
                while !Task.isCancelled {
                    for note in [app.conversation?.reply, app.lastError] { if let note, notes.last != note { notes.append(note) } }
                    try? await Task.sleep(for: .milliseconds(40))
                }
            }
            await done.value
            limit.cancel(); watch.cancel()
            for note in [app.conversation?.reply, app.lastError] { if let note, notes.last != note { notes.append(note) } }
        }
        let took = Date().timeIntervalSince(began)
        try? await Task.sleep(for: .seconds(1))
        func name(_ track: Track?) -> String { track.map { "\($0.title) — \($0.artist)" } ?? "" }
        // Give the queue a moment to fit.
        if app.stopsAt != nil {
            for _ in 0..<16 where app.upcomingQueue.isEmpty { try? await Task.sleep(for: .milliseconds(500)) }
            try? await Task.sleep(for: .seconds(1.5))
        }
        var timing: [String] = []
        if let end = app.stopsAt {
            let left = end.timeIntervalSinceNow, music = app.durationSeconds - app.elapsedSeconds + TimedSet.length(of: app.upcomingQueue)
            timing = ["ENDS in \(Int(left)) s, music for \(Int(music)) s, off by \(Int(music - left)) s, \(app.upcomingQueue.count + 1) songs"]
        }
        let isPlaying = await shelf.isPlaying, asked = await shelf.asked, place = await shelf.place
        let result = Outcome(
            id: one[0], playing: name(before), said: one[2], wanted: one[3],
            now: app.currentTrack?.id == before?.id && before != nil ? "(same)" : name(app.currentTrack),
            queue: app.upcomingQueue.prefix(18).map(name), found: app.found?.matches.map { name($0.track) } ?? [],
            reply: timing + (await ear.said.isEmpty ? notes : ear.said), seconds: (took * 10).rounded() / 10, sounding: isPlaying, place: place, asked: asked,
            loved: app.isCurrentTrackLoved, banned: memory.bannedArtists())
        try? await app.resetTasteMemory()
        return result
    }
}
