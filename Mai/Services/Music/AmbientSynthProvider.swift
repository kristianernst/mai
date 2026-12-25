import Foundation

#if DEBUG
/// Debug/Simulator preview soundscape provider so local UI, Lyrics, and Background testing
/// work without requiring live Spotify/YouTube Music credentials. Excluded from Release builds.
actor AmbientSynthProvider: MusicProvider {
    private let audioDirector: AudioDirector

    private var currentTrack: Track?
    private var accumulatedElapsed: Double = 0
    private var resumedAt: Date?
    private var isPlayingState = false

    private let catalog: [(track: Track, vibe: VibePalette, tags: [String])] = [
        (
            Track(id: "amb-1", uri: "mai:ambient:1", title: "Glass Horizon", artist: "Mai Harmonic", album: "Stillness", durationSeconds: 62, provider: .ambient),
            .sereneSky,
            ["calm", "ambient", "chill", "focus", "sky", "morning", "study", "serene"]
        ),
        (
            Track(id: "amb-2", uri: "mai:ambient:2", title: "Velvet Midnight", artist: "Mai Harmonic", album: "Nocturne", durationSeconds: 64, provider: .ambient),
            .twilightOcean,
            ["night", "late", "deep", "indigo", "dark", "rain", "sleep", "slow"]
        ),
        (
            Track(id: "amb-3", uri: "mai:ambient:3", title: "Amber Tape Loop", artist: "Mai Harmonic", album: "Warmth", durationSeconds: 60, provider: .ambient),
            .goldenHour,
            ["warm", "analog", "sunset", "golden", "cozy", "vinyl", "lofi", "evening"]
        ),
        (
            Track(id: "amb-4", uri: "mai:ambient:4", title: "Quiet Pulse", artist: "Mai Harmonic", album: "Flow", durationSeconds: 58, provider: .ambient),
            .deepFocus,
            ["focus", "work", "instrumental", "minimal", "no vocals", "clean"]
        ),
        (
            Track(id: "amb-5", uri: "mai:ambient:5", title: "Coral Drift", artist: "Mai Harmonic", album: "Kinetic", durationSeconds: 56, provider: .ambient),
            .warmCoral,
            ["energy", "upbeat", "fast", "run", "drive", "electric", "synth", "bright"]
        )
    ]

    init(audioDirector: AudioDirector) {
        self.audioDirector = audioDirector
    }

    var isConnected: Bool { true }

    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) {
        let all = catalog.map(\.track)
        return (recent: Array(all.prefix(3)), liked: all)
    }

    func searchTracks(query: String, limit: Int = 5) async throws -> [Track] {
        let lower = query.lowercased()
        let scored = catalog.map { item -> (Track, Int) in
            let matches = item.tags.reduce(0) { $0 + (lower.contains($1) ? 2 : 0) }
            let titleHit = lower.contains(item.track.title.lowercased()) ? 3 : 0
            return (item.track, matches + titleHit)
        }
        return Array(scored.sorted { $0.1 > $1.1 }.map(\.0).prefix(max(1, limit)))
    }

    func fetchRelated(to track: Track, limit: Int = 4) async throws -> [Track] {
        Array(catalog.map(\.track).filter { $0.id != track.id }.shuffled().prefix(limit))
    }

    func playSet(tracks: [Track]) async throws {
        guard let first = tracks.first else { return }
        currentTrack = first
        accumulatedElapsed = 0
        resumedAt = Date()
        isPlayingState = true
        let vibe = catalog.first(where: { $0.track.id == first.id })?.vibe ?? .sereneSky
        await MainActor.run { audioDirector.playAmbientPad(vibe: vibe) }
    }

    func enqueue(track: Track) async throws {}

    func pause() async throws {
        if isPlayingState, let resumedAt {
            accumulatedElapsed += Date().timeIntervalSince(resumedAt)
        }
        self.resumedAt = nil
        isPlayingState = false
        await MainActor.run { audioDirector.pauseSynth() }
    }

    func resume() async throws {
        resumedAt = Date()
        isPlayingState = true
        await MainActor.run { audioDirector.resumeSynth() }
    }

    func stop() async {
        isPlayingState = false
        accumulatedElapsed = 0
        resumedAt = nil
        currentTrack = nil
        await MainActor.run { audioDirector.stopSynth() }
    }

    func seek(to seconds: Double) async throws {
        let duration = currentTrack?.durationSeconds ?? 60
        accumulatedElapsed = max(0, min(duration, seconds))
        if isPlayingState { resumedAt = Date() }
    }

    func currentPlayback() async throws -> PlaybackSnapshot {
        let duration = currentTrack?.durationSeconds ?? 60
        let liveDelta = (isPlayingState ? resumedAt.map { Date().timeIntervalSince($0) } : nil) ?? 0
        let elapsed = min(duration, accumulatedElapsed + liveDelta)
        return PlaybackSnapshot(
            currentTrack: currentTrack,
            isPlaying: isPlayingState,
            elapsedSeconds: elapsed,
            durationSeconds: duration,
            hasEnded: duration > 5 && elapsed >= duration - 0.6
        )
    }
}
#endif
