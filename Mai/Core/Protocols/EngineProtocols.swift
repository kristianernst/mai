import Foundation

// MARK: - Music

/// A service's catalogue and its player. `MusicService` says which of it a service can do, and
/// whatever it can't has an answer below. So a new service only writes what it's good at.
protocol MusicProvider: Sendable {
    var isConnected: Bool { get async }

    // The catalogue

    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track])
    func searchTracks(query: String, limit: Int) async throws -> [Track]
    func fetchRelated(to track: Track, limit: Int) async throws -> [Track]
    func fetchNewReleases(limit: Int) async throws -> [Track]
    /// The songs of the best matching album, in order. Empty when there is none.
    func fetchAlbum(_ query: String) async throws -> [Track]
    /// An artist's best known songs, most popular first. The service may know the artist by another name.
    func fetchTopSongs(by artist: String) async throws -> [Track]
    /// What an artist brought out last, newest first.
    func fetchLatest(by artist: String, _ kind: Release) async throws -> [Track]
    /// Songs that turn up in people's public playlists for a mood, a sound or a decade.
    func searchPlaylists(_ query: String, limit: Int) async throws -> [Track]
    /// Songs from public playlists that carry exactly this name. Empty when there are none.
    func fetchTopic(_ topic: String) async throws -> [Track]
    /// The people behind a song. Nil when the service doesn't say.
    func fetchCredits(for track: Track) async throws -> SongCredits?

    // The player

    /// Plays these in this order, the first one now.
    func playSet(tracks: [Track]) async throws
    /// The same, from this second of the first song.
    func playSet(tracks: [Track], from seconds: Double) async throws
    /// Gets a set ready while Juju still talks, so that it starts at once.
    func prepare(_ tracks: [Track]) async
    func pause() async throws
    func resume() async throws
    func stop() async
    func seek(to seconds: Double) async throws
    /// True when the service repeats the song itself.
    func repeatSong(_ isOn: Bool) async throws -> Bool
    func currentPlayback() async throws -> PlaybackSnapshot
    /// Returns when it's time to look at the player again, or at once when it says that something changed.
    func waitForChange(atMost time: Duration) async

    // What waits

    /// One more song at the end.
    func enqueue(track: Track) async throws
    /// All that comes after the song that's on, in this order. False when the player can't change it.
    func lineUp(_ tracks: [Track]) async throws -> Bool
    /// Goes on to this song without a gap, when it's the next one waiting.
    func advance(to track: Track) async -> Bool
    /// This one doesn't play after all.
    @MainActor func takeOut(_ track: Track)
    /// The music ends with the song that's on, even when Juju sleeps by then.
    func stopAfterSong(_ isOn: Bool) async
    /// Whether the player has this song waiting. Some of them get it only when it's nearly its turn.
    func isLinedUp(_ track: Track) async -> Bool

    // The listener's library

    func setLiked(_ liked: Bool, track: Track) async throws -> LikeResult
    /// Keeps these songs as a playlist in the listener's account. False when the service doesn't let Juju do that.
    func savePlaylist(_ name: String, of tracks: [Track]) async throws -> Bool
    /// Nothing that plays now belongs in the service's own history.
    func setPrivate(_ isPrivate: Bool) async
}

/// A service whose songs Juju plays itself, so its player goes on to the next one by itself, too.
@MainActor
protocol StreamingProvider: MusicProvider {
    /// The song that plays now, if it was the next one waiting.
    func reconcileAutoAdvance(toTrackID id: String) -> Track?
}

/// “The new Adele” can be a song or an album.
enum Release: String, Sendable { case any, song, album }

/// Whether a heart also reached the listener's music account.
enum LikeResult: Sendable { case saved, deviceOnly }

extension MusicProvider {
    func playSet(tracks: [Track], from seconds: Double) async throws {
        try await playSet(tracks: tracks)
        if seconds > 0 { try? await seek(to: seconds) }
    }
    func prepare(_ tracks: [Track]) async {}
    func waitForChange(atMost time: Duration) async { try? await Task.sleep(for: time) }
    func lineUp(_ tracks: [Track]) async throws -> Bool { false }
    func advance(to track: Track) async -> Bool { false }
    @MainActor func takeOut(_ track: Track) {}
    func stopAfterSong(_ isOn: Bool) async {}
    func isLinedUp(_ track: Track) async -> Bool { true }
    func setLiked(_ liked: Bool, track: Track) async throws -> LikeResult { .deviceOnly }
    func savePlaylist(_ name: String, of tracks: [Track]) async throws -> Bool { false }
    func setPrivate(_ isPrivate: Bool) async {}
    func fetchNewReleases(limit: Int) async throws -> [Track] { [] }
    func fetchAlbum(_ query: String) async throws -> [Track] { [] }
    func fetchTopSongs(by artist: String) async throws -> [Track] { [] }
    func fetchLatest(by artist: String, _ kind: Release) async throws -> [Track] { [] }
    func searchPlaylists(_ query: String, limit: Int) async throws -> [Track] { [] }
    func fetchCredits(for track: Track) async throws -> SongCredits? { nil }
    func fetchTopic(_ topic: String) async throws -> [Track] { [] }
    func repeatSong(_ isOn: Bool) async throws -> Bool { false }
}

// MARK: - Agent Brain & Tools

/// Concrete tool bridge passed into on-device and cloud agents.
struct DJTools: Sendable {
    let searchCatalog: @Sendable (_ query: String, _ limit: Int) async throws -> [Track]
    let fetchRelated: @Sendable (_ track: Track, _ limit: Int) async throws -> [Track]
    let fetchNewReleases: @Sendable (_ limit: Int) async throws -> [Track]
    let searchPlaylists: @Sendable (_ query: String, _ limit: Int) async throws -> [Track]
    let saveTasteNote: @Sendable (_ note: String, _ isBan: Bool) async -> Void
    /// Forgets what the listener said about these words, and tells how much that was.
    let forget: @Sendable (_ words: String) async -> Int
    /// Everything else an agent can look up, as songs that exist.
    let find: @Sendable (_ tool: MusicTool) async -> [Track]

    init(
        searchCatalog: @escaping @Sendable (_ query: String, _ limit: Int) async throws -> [Track],
        fetchRelated: @escaping @Sendable (_ track: Track, _ limit: Int) async throws -> [Track],
        fetchNewReleases: @escaping @Sendable (_ limit: Int) async throws -> [Track] = { _ in [] },
        searchPlaylists: @escaping @Sendable (_ query: String, _ limit: Int) async throws -> [Track] = { _, _ in [] },
        saveTasteNote: @escaping @Sendable (_ note: String, _ isBan: Bool) async -> Void,
        forget: @escaping @Sendable (_ words: String) async -> Int = { _ in 0 },
        find: @escaping @Sendable (_ tool: MusicTool) async -> [Track] = { _ in [] }
    ) {
        self.searchCatalog = searchCatalog
        self.fetchRelated = fetchRelated
        self.fetchNewReleases = fetchNewReleases
        self.searchPlaylists = searchPlaylists
        self.saveTasteNote = saveTasteNote
        self.forget = forget
        self.find = find
    }
}

protocol SetPlanner: Sendable {
    func planNextSet(reason: SetPlanReason, context: DJContext, tools: DJTools) async throws -> DJPlan
}

protocol AgentEngine: SetPlanner {
    func handleUserRequest(_ utterance: String, context: DJContext, tools: DJTools) async throws -> DJResponseKind
    /// Load whatever the next request needs while the listener is still talking.
    func prewarm()
}

extension AgentEngine {
    func prewarm() {}
}

// MARK: - Voice Output Protocol

protocol VoiceOutputEngine: Sendable {
    /// Returns when the line has been heard, or when `stopSpeaking()` interrupts it.
    func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws
    func stopSpeaking() async
}
