import XCTest
@testable import Mai

/// `./verify ask "play jazz" "add another hour"`: says something to the whole app, and writes down what it did.
/// Everything is real except the sound: the harness, Apple's model on this Mac, and Apple Music's catalogue.
@MainActor
final class AskTests: XCTestCase {
    private struct Answer: Encodable {
        var notes: [String] = [], replies: [String] = []
        var said = "", state = "", song = "", queue: [String] = [], minutes = 0, reply = "", steps: [String] = [], seconds = 0.0
    }

    func testWhatWasAsked() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let lines = environment["ASK"]?.components(separatedBy: "\n").filter({ !$0.isEmpty }), let out = environment["ASK_OUT"] else { throw XCTSkip("./verify ask") }
        let catalogue = AppleCatalogue(), isOffline = environment["ASK_SOURCE"] == "offline"
        if !isOffline { do { _ = try await catalogue.search("abba", limit: 1) } catch { return XCTFail("Apple Music’s catalogue doesn’t answer: \(error)") } }
        var answers: [Answer] = []
        for line in lines {
            // “find: wedding” shows what the playlists are called that Apple offers for it.
            if let words = line.wholeMatch(of: /find: (.+)/).map({ String($0.1) }) {
                answers.append(Answer(said: line, state: "found", queue: (try? await catalogue.listNames(for: words)) ?? []))
                try JSONEncoder().encode(answers).write(to: URL(filePath: out))
                continue
            }
            // “list: dinner party” shows which playlists that finds.
            if let name = line.wholeMatch(of: /list: (.+)/).map({ String($0.1) }) {
                let began = Date.now, lists = (try? await catalogue.lists(called: name)) ?? []
                answers.append(Answer(said: line, state: "lists", song: "\(lists.count)", queue: lists.map { "\($0.isExact ? "=" : "~") \($0.name), \($0.songs.count): " + $0.songs.prefix(6).map { "\($0.title) – \($0.artistName)" }.joined(separator: "; ") }, seconds: Date.now.timeIntervalSince(began)))
                try JSONEncoder().encode(answers).write(to: URL(filePath: out))
                continue
            }
            let provider: any MusicProvider = isOffline ? MadeUpMusic() : AppleMusicProvider(catalogue: catalogue, player: SilentJukebox())
            answers.append(await answer(to: line, with: provider))
            try JSONEncoder().encode(answers).write(to: URL(filePath: out))
        }
    }

    /// “play jazz >> a bit slower” is one conversation.
    private func answer(to line: String, with provider: any MusicProvider) async -> Answer {
        let rehearsal = Rehearsal(with: provider), app = rehearsal.app
        var answer = Answer(said: line)
        for words in line.components(separatedBy: " => ")[0].components(separatedBy: " >> ") {
            let turn = Self.mayNeedModel(words) ? await Turn.take() : nil, began = Date.now
            // The way somebody types: with the text field open, Juju also shows what it doesn't say out loud.
            app.send(.toggleKeyboardSteer)
            await app.waitForCurrentAction()
            app.send(.submitSteering(words))
            await app.waitForCurrentAction()
            answer.seconds = Date.now.timeIntervalSince(began)
            turn?.end()
        }
        // Only for as long as somebody takes to read it.
        let written = app.conversation?.reply
        await app.waitForOrders()
        (answer.state, answer.song, answer.queue, answer.minutes) = ("\(app.state)", rehearsal.song, rehearsal.queue, rehearsal.minutes)
        answer.notes = app.memory.notes.map(\.text)
        answer.replies = await rehearsal.voice.said
        answer.steps = app.agentSteps
        var heard = [await rehearsal.voice.said.last].compactMap(\.self)
        for shown in [written, app.lastError, app.careCard?.title].compactMap(\.self) where !heard.contains(shown) { heard.append(shown) }
        answer.reply = heard.joined(separator: " | ")
        return answer
    }

    private static func mayNeedModel(_ words: String) -> Bool {
        NoteIntent.mightApply(words) || QueueTool.concerns(words) || SetPlan.hasParts(words) || PlayerCommand(words) == nil && Direction.understand(words) == nil
    }

    /// This Mac has one copy of Apple's model, so whoever may need it waits their turn, on every simulator.
    private struct Turn {
        let file: Int32
        static func take() async -> Turn? {
            let file = open("/tmp/juju-verify-model.lock", O_CREAT | O_RDWR, 0o666)
            guard file >= 0 else { return nil }
            while flock(file, LOCK_EX | LOCK_NB) != 0 { try? await Task.sleep(for: .milliseconds(50)) }
            return Turn(file: file)
        }
        func end() { flock(file, LOCK_UN); close(file) }
    }
}

/// The whole app with nobody's data and no sound, for `./verify ask` and `./verify talk`.
@MainActor
struct Rehearsal {
    actor Voice: VoiceOutputEngine {
        private(set) var said: [String] = []
        func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws { said.append(text) }
        func stopSpeaking() async {}
    }

    private struct NoLyrics: LyricsProviding {
        func lyrics(for track: Track) async -> TrackLyrics { TrackLyrics(syncedLines: [], plainLines: [], isInstrumental: false) }
    }

    let app: MaiOrchestrator, voice = Voice()

    init(with provider: any MusicProvider, chatGPT: ChatGPTAccount? = nil) {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.ask.\(UUID().uuidString)")!, useKeychain: false)
        settings.musicProvider = .appleMusic
        app = MaiOrchestrator(settings: settings, memory: TasteMemoryStore(inMemory: true), audioDirector: AudioDirector(), lyricsService: NoLyrics(),
                              sources: MusicSources(provider), chatGPT: chatGPT, systemVoice: voice, cloudVoice: voice)
        app.send(.scenePhaseChanged(.active))
    }

    var song: String { app.currentTrack.map(Self.name) ?? "" }
    var queue: [String] { app.upcomingQueue.map(Self.name) }
    var minutes: Int { Int(SetOrder.length(of: app.upcomingQueue) / 60) }
    private static func name(_ song: Track) -> String { "\(song.title) – \(song.artist)" + (song.releaseYear.map { " (\($0))" } ?? "") }
}

/// A catalogue with songs for everything, made up on the spot and always the same. It needs no network.
actor MadeUpMusic: MusicProvider {
    private let player = SilentJukeboxBox()
    var isConnected: Bool { true }

    private func songs(_ count: Int, for query: String, by artists: [String]) -> [Track] {
        guard !artists.isEmpty else { return [] }
        return (0..<count).map { Track(id: "\(query)-\($0)", uri: "", title: "\(query.capitalized) \($0 + 1)", artist: artists[$0 % artists.count], album: "Made up", durationSeconds: 200, provider: .appleMusic, releaseYear: 1990 + $0 % 30, isExplicit: false) }
    }
    private func artists(for query: String) -> [String] { StyleBook.style(named: query).map(StyleBook.artists) ?? Crate.artists(for: Direction(style: query)) ?? ["ABBA", "Queen", "Robyn", "Chic", "Coldplay", "Dua Lipa", "Prince", "Adele"] }

    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) { ([], []) }
    func searchTracks(query: String, limit: Int) async throws -> [Track] { songs(limit, for: query, by: [query]) }
    func fetchTopSongs(by artist: String) async throws -> [Track] { songs(20, for: artist, by: [artist]) }
    func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { songs(limit, for: "like \(track.title)", by: artists(for: "pop")) }
    func searchPlaylists(_ query: String, limit: Int) async throws -> [Track] { songs(limit, for: query, by: artists(for: query)) }
    func fetchTopic(_ topic: String) async throws -> [Track] { songs(60, for: topic, by: artists(for: topic)) }
    func playSet(tracks: [Track]) async throws { try await player.player.playSet(tracks: tracks) }
    func lineUp(_ tracks: [Track]) async throws -> Bool { try await player.player.lineUp(tracks) }
    func enqueue(track: Track) async throws { try await player.player.enqueue(track: track) }
    func advance(to track: Track) async -> Bool { await player.player.advance(to: track) }
    func pause() async throws { try await player.player.pause() }
    func resume() async throws { try await player.player.resume() }
    func stop() async { await player.player.stop() }
    func seek(to seconds: Double) async throws { try await player.player.seek(to: seconds) }
    func currentPlayback() async throws -> PlaybackSnapshot { try await player.player.currentPlayback() }
}

/// The silent player belongs to the main actor, and the catalogue above doesn't.
private struct SilentJukeboxBox: Sendable {
    let player: AppleMusicProvider = MainActor.assumeIsolated { AppleMusicProvider(catalogue: AppleCatalogue { _, _, _ in throw URLError(.notConnectedToInternet) }, player: SilentJukebox()) }
}
