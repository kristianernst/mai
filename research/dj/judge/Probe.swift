import Foundation
import XCTest
import CryptoKit
@testable import Mai

private struct Trial: Codable, Sendable {
    let id: String, prior: String, request: String, profile: String
    let seed: UInt64, favorites: [[String]]
}
private struct Config: Decodable, Sendable {
    let mode: String, results: String, tape: String, workers: Int, depth: Int, trials: [Trial]
    let warm: [[String]]?
}
private struct Result: Codable {
    let id: String, profile: String, prior: [Track], songs: [Track]
    let refills: [Int], added: [Int], calls: [String]
    let seconds: Double?, started: Bool, failedPrior: Bool
    let modelAvailable: Bool, modelCalls: Int, modelErrors: Int
    let reply: String?, failure: String?
    let route: String, region: String?, marks: [String: [String]]
}
private let root = URL(fileURLWithPath: "/tmp/juju-judge", isDirectory: true)
private func hash(_ text: String) -> String {
    SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
}
private struct Record: Codable, Sendable {
    let key: [String], tracks: [Track], failed: Bool, seconds: Double
    let votes: [String: [String: Int]]?
}

private actor Tape {
    let mode: String
    let folder: String
    private var active = 0
    private var cache = [String: Record]()
    private var pending = [String: Task<Record, Error>]()
    private var misses = [String: [String]]()
    private var liveIndex = 0
    init(_ config: Config) { mode = config.mode; folder = config.tape }
    private func dispatch(_ key: [String], _ perform: @Sendable () async throws -> [Track]) async -> Record {
        while active >= 4 { try? await Task.sleep(for: .milliseconds(5)) }
        active += 1
        defer { active -= 1 }
        let start = ProcessInfo.processInfo.systemUptime
        let votes = JudgeVotes()
        let tracks = try? await JudgeVotes.$recording.withValue(votes, operation: perform)
        return Record(key: key, tracks: tracks ?? [], failed: tracks == nil,
                      seconds: ProcessInfo.processInfo.systemUptime - start, votes: votes.counts.withLock { $0 })
    }
    private func store(_ key: [String], _ path: URL, _ perform: @Sendable () async throws -> [Track]) async throws -> Record {
        let rec = await dispatch(key, perform)
        try JSONEncoder().encode(rec).write(to: path, options: .atomic)
        return rec
    }
    func load(_ key: [String], _ name: String, _ perform: @escaping @Sendable () async throws -> [Track]) async throws -> [Track] {
        let file = root.appending(path: "\(folder)/\(name).json")
        let record: Record
        if mode == "live" {
            liveIndex += 1
            record = try await store(key, root.appending(path: "live/\(liveIndex).json"), perform)
        } else if let saved = cache[name] {
            record = saved
        } else if let task = pending[name] {
            record = try await task.value
        } else if FileManager.default.fileExists(atPath: file.path) {
            record = try JSONDecoder().decode(Record.self, from: Data(contentsOf: file))
            cache[name] = record
        } else if mode == "capture" {
            let job = Task { try await self.store(key, file, perform) }
            pending[name] = job
            defer { pending.removeValue(forKey: name) }
            record = try await job.value
            cache[name] = record
        } else {
            misses[name] = key
            throw URLError(.resourceUnavailable)
        }
        guard !record.failed, record.key == key else { throw URLError(.badServerResponse) }
        if let votes = record.votes { JudgeVotes.apply(votes) }
        return record.tracks
    }
    func saveMisses(in results: String) throws -> Int {
        if !misses.isEmpty {
            let file = root.appending(path: results + "/missing-searches")
            try JSONEncoder().encode(misses).write(to: file, options: .atomic)
        }
        return misses.count
    }
}
private actor MeasuredEngine: AgentEngine {
    let model = OnDeviceFoundationAgent()
    let permitted: Bool
    init(permitted: Bool) { self.permitted = permitted }
    var calls = 0, errors = 0
    func planNextSet(reason: SetPlanReason, context: DJContext, tools: DJTools) async throws -> DJPlan {
        calls += 1
        guard permitted else { throw URLError(.notConnectedToInternet) }
        do { return try await model.planNextSet(reason: reason, context: context, tools: tools) }
        catch { errors += 1; throw error }
    }
    func handleUserRequest(_ words: String, context: DJContext, tools: DJTools) async throws -> DJResponseKind {
        calls += 1
        guard permitted else { throw URLError(.notConnectedToInternet) }
        do { return try await model.handleUserRequest(words, context: context, tools: tools) }
        catch { errors += 1; throw error }
    }
}

private actor Silent: VoiceOutputEngine {
    func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws {}
    func stopSpeaking() async {}
}
private struct NoLyrics: LyricsProviding {
    func lyrics(for track: Track) async -> TrackLyrics { TrackLyrics(syncedLines: [], plainLines: [], isInstrumental: false) }
}

private actor Shelf: MusicProvider {
    let tape: Tape, real: YouTubeMusicProvider, favorites: [Track]
    var calls: [String] = []
    var first: Double?
    var playing: Track?
    init(_ tape: Tape, _ real: YouTubeMusicProvider, _ favorites: [Track]) {
        self.tape = tape
        self.real = real
        self.favorites = favorites
    }
    var isConnected: Bool { true }
    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) { (favorites, favorites) }
    private func get(_ parts: [String], _ work: @escaping @Sendable (YouTubeMusicProvider) async throws -> [Track]) async throws -> [Track] {
        let name = hash(parts.joined(separator: "\u{1f}"))
        calls.append(name)
        return try await tape.load(parts, name) { [real] in try await work(real) }
    }
    func searchTracks(query: String, limit: Int) async throws -> [Track] {
        try await get(["search",query,String(limit)]) { try await $0.searchTracks(query: query, limit: limit) }
    }
    func fetchRelated(to track: Track, limit: Int) async throws -> [Track] {
        guard !track.id.hasPrefix("seed-") else { return [] }
        return try await get(["related",track.id,String(limit)]) { try await $0.fetchRelated(to: track, limit: limit) }
    }
    func fetchAlbum(_ query: String) async throws -> [Track] {
        try await get(["album",query]) { try await $0.fetchAlbum(query) }
    }
    func fetchTopSongs(by artist: String) async throws -> [Track] {
        try await get(["top",artist]) { try await $0.fetchTopSongs(by: artist) }
    }
    func fetchLatest(by artist: String, _ kind: Release) async throws -> [Track] {
        try await get(["latest",artist,kind.rawValue]) { try await $0.fetchLatest(by: artist, kind) }
    }
    func searchPlaylists(_ query: String, limit: Int) async throws -> [Track] {
        try await get(["playlist",query,String(limit)]) { try await $0.searchPlaylists(query, limit: limit) }
    }
    #if JUDGE_TOPIC
    func fetchTopic(_ topic: String) async throws -> [Track] {
        try await get(["topic",topic]) { try await $0.fetchTopic(topic) }
    }
    #endif
    func fetchNewReleases(limit: Int) async throws -> [Track] {
        try await get(["new",String(limit)]) { try await $0.fetchNewReleases(limit: limit) }
    }
    func playSet(tracks: [Track]) async throws {
        if first == nil && !tracks.isEmpty { first = ProcessInfo.processInfo.systemUptime }
        playing = tracks.first
    }
    func resetClock() { first = nil }
    func enqueue(track: Track) async throws {}
    func pause() async throws {}
    func resume() async throws {}
    func stop() async { playing = nil }
    func seek(to seconds: Double) async throws {}
    func currentPlayback() async throws -> PlaybackSnapshot {
        PlaybackSnapshot(currentTrack: playing, isPlaying: playing != nil, elapsedSeconds: 0,
                         durationSeconds: playing?.durationSeconds ?? 200)
    }
}

@MainActor
final class JudgeProbe: XCTestCase {
    private var todo = [Trial]()
    private func take() -> Trial? { todo.popLast() }
    func testJudge() async throws {
        let config = try JSONDecoder().decode(Config.self, from: Data(contentsOf: root.appending(path: "config.json")))
        let tape = Tape(config)
        if config.mode == "live" && config.workers != 1 { return XCTFail("Use serial live model requests") }
        // A spare artist search only runs when another artist beats the playlist.
        // Retrying the same trial need not trigger the same spare a second time.
        if config.mode == "capture", let warm = config.warm {
            let provider = YouTubeMusicProvider(baseURLProvider: { "http://127.0.0.1:18766" },
                                               tokenProvider: { "" }, audioDirector: AudioDirector())
            let shelf = Shelf(tape, provider, [])
            for parts in warm {
                #if JUDGE_TOPIC
                if parts.count == 2, parts[0] == "topic" {
                    _ = try? await shelf.fetchTopic(parts[1])
                    continue
                }
                #endif
                guard parts.count == 3, let limit = Int(parts[2]) else { continue }
                switch parts[0] {
                case "search":
                    _ = try? await shelf.searchTracks(query: parts[1], limit: limit)
                case "playlist":
                    _ = try? await shelf.searchPlaylists(parts[1], limit: limit)
                case "related":
                    // This endpoint takes only the actual provider ID and limit.
                    let seed = Track(id: parts[1], uri: "ytm:track:\(parts[1])", title: "", artist: "",
                                     album: nil, durationSeconds: nil, provider: .youtubeMusic)
                    _ = try? await shelf.fetchRelated(to: seed, limit: limit)
                default: continue
                }
            }
        }
        todo = Array(config.trials.reversed())
        let workers = (0..<config.workers).map { _ in
            Task { @MainActor in
                while let t = self.take() {
                    let result = await JudgeRandom.$allowModel.withValue(config.mode == "live") {
                        await JudgeVotes.$session.withValue(.init()) {
                            await JudgeRandom.$seed.withValue(t.seed) { await self.runTrial(t, tape, config.depth) }
                        }
                    }
                    let file = root.appending(path: "\(config.results)/\(t.id)-\(t.profile).json")
                    try JSONEncoder().encode(result).write(to: file, options: .atomic)
                }
            }
        }
        for worker in workers { try await worker.value }
        let missing = try await tape.saveMisses(in: config.results)
        XCTAssertEqual(missing, 0, "Missing searches. Capture new keys, then replay both versions.")
    }

    private func runTrial(_ t: Trial, _ tape: Tape, _ depth: Int) async -> Result {
        let suite = "judge.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults, useKeychain: false)
        settings.musicProvider = .youtubeMusic
        settings.talksBetweenSongs = false
        let memory = TasteMemoryStore(inMemory: true)
        let favorites = t.favorites.enumerated().map { index, pair in
            let id = "seed-\(t.profile)-\(index)"
            let song = Track(id: id, uri: "ytm:track:\(id)", title: pair[1], artist: pair[0],
                             album: nil, durationSeconds: 220, provider: .youtubeMusic)
            let date = Date().addingTimeInterval(-Double(1+index)*86400)
            memory.recordPlayStart(track: song, at: date)
            memory.recordSignal(track: song, kind: .loved, at: date.addingTimeInterval(60))
            return song
        }
        let audio = AudioDirector()
        let real = YouTubeMusicProvider(baseURLProvider: { "http://127.0.0.1:18766" }, tokenProvider: { "" }, audioDirector: audio)
        let shelf = Shelf(tape, real, favorites)
        let silent = Silent(), measured = MeasuredEngine(permitted: tape.mode == "live")
        let blocked = MeasuredEngine(permitted: false)
        let app = MaiOrchestrator(settings: settings, memory: memory,
            spotifyAuth: SpotifyAuthManager(session: MockURLProtocol.makeSession(), secrets: InMemorySecretStore()),
            audioDirector: audio, lyricsService: NoLyrics(), spotifyProvider: shelf, ytmProvider: shelf,
            onDeviceAgent: measured, cloudAgent: blocked, systemVoice: silent, cloudVoice: silent)
        var prior = [Track](), songs = [Track](), refills = [Int](), added = [Int]()
        if !t.prior.isEmpty {
            app.send(.submitSteering(t.prior))
            await app.waitForCurrentAction()
            app.judgeFreezeClock()
            if let song = app.currentTrack {
                prior.append(song)
                if await app.judgeAdvance().advanced, let second = app.currentTrack { prior.append(second) }
            }
        }
        await shelf.resetClock()
        app.judgeMarks.removeAll()
        let start = ProcessInfo.processInfo.systemUptime
        app.send(.submitSteering(t.request))
        await app.waitForCurrentAction()
        app.judgeFreezeClock()
        let delay = await shelf.first.map { $0 - start }
        let route = delay == nil ? "silent" : app.judgeMarks["list"] != nil ? "list" :
                    app.judgeMarks["mind"] != nil ? "mind" : "other"
        if delay != nil, let song = app.currentTrack {
            songs.append(song)
            while songs.count < depth {
                let step = await app.judgeAdvance()
                if let n = step.refill { refills.append(songs.count); added.append(n) }
                guard step.advanced, let next = app.currentTrack else { break }
                songs.append(next)
            }
        }
        let cloudCalls = await blocked.calls
        let deviceCalls = await measured.calls
        XCTAssertEqual(cloudCalls, 0)
        if tape.mode != "live" { XCTAssertEqual(deviceCalls, 0) }
        let outcome = Result(id: t.id, profile: t.profile, prior: prior, songs: songs, refills: refills, added: added,
                             calls: await shelf.calls, seconds: delay, started: delay != nil,
                             failedPrior: !t.prior.isEmpty && prior.count < 2,
                             modelAvailable: OnDeviceFoundationAgent.isSystemModelAvailable,
                             modelCalls: deviceCalls, modelErrors: await measured.errors,
                             reply: delay == nil ? app.conversation?.reply : nil,
                             failure: delay == nil ? app.lastError : nil,
                             route: route, region: Locale.current.region?.identifier, marks: app.judgeMarks)
        try? await app.resetTasteMemory()
        return outcome
    }
}
