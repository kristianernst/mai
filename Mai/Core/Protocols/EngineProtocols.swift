import Foundation

// MARK: - Music Subscription Protocol

/// Unified playback and catalog interface across Spotify and YouTube Music.
protocol MusicProvider: Sendable {
    var isConnected: Bool { get async }

    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track])
    func searchTracks(query: String, limit: Int) async throws -> [Track]
    func fetchRelated(to track: Track, limit: Int) async throws -> [Track]
    func fetchNewReleases(limit: Int) async throws -> [Track]

    /// Play a curated arc atomically (tracks[0] plays now, remaining tracks pre-buffer/queue).
    func playSet(tracks: [Track]) async throws
    func enqueue(track: Track) async throws
    func pause() async throws
    func resume() async throws
    func stop() async
    func seek(to seconds: Double) async throws
    func like(track: Track) async throws
    func currentPlayback() async throws -> PlaybackSnapshot
}

extension MusicProvider {
    func like(track: Track) async throws {}
    func fetchNewReleases(limit: Int) async throws -> [Track] { [] }
}

// MARK: - Agent Brain & Tools

/// Concrete tool bridge passed into on-device and cloud agents.
struct DJTools: Sendable {
    let searchCatalog: @Sendable (_ query: String, _ limit: Int) async throws -> [Track]
    let fetchRelated: @Sendable (_ track: Track, _ limit: Int) async throws -> [Track]
    let fetchNewReleases: @Sendable (_ limit: Int) async throws -> [Track]
    let saveTasteNote: @Sendable (_ note: String, _ isBan: Bool) async -> Void

    init(
        searchCatalog: @escaping @Sendable (_ query: String, _ limit: Int) async throws -> [Track],
        fetchRelated: @escaping @Sendable (_ track: Track, _ limit: Int) async throws -> [Track],
        fetchNewReleases: @escaping @Sendable (_ limit: Int) async throws -> [Track] = { _ in [] },
        saveTasteNote: @escaping @Sendable (_ note: String, _ isBan: Bool) async -> Void
    ) {
        self.searchCatalog = searchCatalog
        self.fetchRelated = fetchRelated
        self.fetchNewReleases = fetchNewReleases
        self.saveTasteNote = saveTasteNote
    }
}

protocol AgentEngine: Sendable {
    func planNextSet(reason: SetPlanReason, context: DJContext, tools: DJTools) async throws -> DJPlan
    func handleUserRequest(_ utterance: String, context: DJContext, tools: DJTools) async throws -> DJResponseKind
}

// MARK: - Voice Output Protocol

protocol VoiceOutputEngine: Sendable {
    func speak(
        _ text: String,
        onAmplitude: @escaping @Sendable (Float) -> Void
    ) async throws
    func stopSpeaking() async
}
