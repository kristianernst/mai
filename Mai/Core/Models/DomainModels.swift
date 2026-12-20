import Foundation
import SwiftUI

// MARK: - Music Source

enum MusicProviderKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case spotify = "spotify"
    case youtubeMusic = "youtube_music"
    #if DEBUG
    case ambient = "ambient"
    #endif

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .spotify: "Spotify"
        case .youtubeMusic: "YouTube Music"
        #if DEBUG
        case .ambient: "Preview"
        #endif
        }
    }

    static var defaultForBuild: MusicProviderKind {
        #if targetEnvironment(simulator) && DEBUG
        return .ambient
        #else
        return .youtubeMusic
        #endif
    }
}

// MARK: - Optical State & Curated Mood Palettes

enum AgentState: Equatable, Sendable {
    case idle
    case playing
    case paused
    case listening
    case thinking
    case speaking
}

/// Curated 5-mood palette mapped cleanly from agent selections — no float hue guessing.
enum MoodVibe: String, CaseIterable, Codable, Sendable {
    case serene
    case twilight
    case golden
    case focus
    case upbeat

    var palette: VibePalette {
        switch self {
        case .serene:   VibePalette(primaryHue: 0.56, secondaryHue: 0.50, energy: 0.35, warmth: 0.32)
        case .twilight: VibePalette(primaryHue: 0.61, secondaryHue: 0.55, energy: 0.38, warmth: 0.30)
        case .golden:   VibePalette(primaryHue: 0.08, secondaryHue: 0.12, energy: 0.52, warmth: 0.85)
        case .focus:    VibePalette(primaryHue: 0.45, secondaryHue: 0.52, energy: 0.28, warmth: 0.24)
        case .upbeat:   VibePalette(primaryHue: 0.04, secondaryHue: 0.10, energy: 0.80, warmth: 0.72)
        }
    }
}

struct VibePalette: Equatable, Codable, Sendable {
    var primaryHue: Double
    var secondaryHue: Double
    var energy: Double
    var warmth: Double

    static let sereneSky = MoodVibe.serene.palette
    static let twilightOcean = MoodVibe.twilight.palette
    static let goldenHour = MoodVibe.golden.palette
    static let deepFocus = MoodVibe.focus.palette
    static let warmCoral = MoodVibe.upbeat.palette

    var primaryColor: Color {
        Color(hue: primaryHue, saturation: 0.42 + energy * 0.22, brightness: 0.94)
    }

    var secondaryColor: Color {
        Color(hue: secondaryHue, saturation: 0.36 + warmth * 0.24, brightness: 0.92)
    }
}

// MARK: - Track, Lyrics & Playback Models

struct Track: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let uri: String
    let title: String
    let artist: String
    let album: String?
    let durationSeconds: Double?
    let provider: MusicProviderKind
    let artworkURL: URL?
    let releaseYear: Int?

    init(
        id: String,
        uri: String,
        title: String,
        artist: String,
        album: String?,
        durationSeconds: Double?,
        provider: MusicProviderKind,
        artworkURL: URL? = nil,
        releaseYear: Int? = nil
    ) {
        self.id = id
        self.uri = uri
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSeconds = durationSeconds
        self.provider = provider
        self.artworkURL = artworkURL
        self.releaseYear = releaseYear
    }

    var summaryLine: String {
        "\(title) — \(artist)"
    }

    /// Lowercased primary artist name used consistently for author diversity, exposure decay, and bans.
    var primaryArtistNormalized: String {
        let first = artist.split(separator: ",").first.map(String.init) ?? artist
        return first
            .replacingOccurrences(of: "feat.", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    /// Canonical `(normalizedTitle|primaryArtist)` key so audio and music-video duplicates
    /// (e.g. `"Instant Crush"` vs `"Instant Crush (Official Video)"` / `"[Official Audio]"`) collapse cleanly.
    var normalizedDedupKey: String {
        let withoutParentheticals = title.replacingOccurrences(
            of: #"\s*[\(\[][^\)\]]*[\)\]]"#,
            with: "",
            options: .regularExpression
        )
        let withoutTrailingTag = withoutParentheticals.replacingOccurrences(
            of: #"\s*-\s*official\s+(?:music\s+)?(?:video|audio|lyric\s+video|visualizer)\b.*$"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        let cleanTitle = withoutTrailingTag
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let fallbackTitle = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let effectiveTitle = cleanTitle.isEmpty ? fallbackTitle : cleanTitle
        let artistKey = primaryArtistNormalized
        if effectiveTitle.isEmpty && artistKey.isEmpty {
            return id.lowercased()
        }
        return "\(effectiveTitle)|\(artistKey)"
    }
}

struct LyricLine: Identifiable, Hashable, Sendable {
    let id: Int
    let timeSeconds: Double
    let text: String
}

struct TrackLyrics: Equatable, Sendable {
    let syncedLines: [LyricLine]
    let plainLines: [String]
    let isInstrumental: Bool

    var hasSynced: Bool { !syncedLines.isEmpty }
    var isEmpty: Bool { syncedLines.isEmpty && plainLines.isEmpty }

    func activeLineIndex(at elapsedSeconds: Double) -> Int? {
        guard !syncedLines.isEmpty else { return nil }
        var match: Int?
        for (idx, line) in syncedLines.enumerated() {
            if line.timeSeconds <= elapsedSeconds + 0.18 {
                match = idx
            } else {
                break
            }
        }
        return match ?? 0
    }
}

struct PlaybackSnapshot: Equatable, Sendable {
    var currentTrack: Track?
    var isPlaying: Bool
    var elapsedSeconds: Double
    var durationSeconds: Double

    var remainingSeconds: Double {
        max(0, durationSeconds - elapsedSeconds)
    }

    static let empty = PlaybackSnapshot(currentTrack: nil, isPlaying: false, elapsedSeconds: 0, durationSeconds: 0)
}

// MARK: - X-Algo Candidate Sources & Multimodal Context

enum CandidateSource: String, Codable, Sendable {
    case core              // In-network: direct request, liked/recent taste anchors
    case discoveryTwoHop   // Out-of-network: 2-hop related graph walk (artist != seed)
    case discoveryBridge   // Out-of-network: LLM adjacent-scene query
    case freshRelease      // Newly released catalog drop near user's taste neighborhood

    var isDiscovery: Bool {
        self != .core
    }
}

struct CandidateTrack: Sendable {
    let track: Track
    let source: CandidateSource
    /// 0.0...1.0 measure of how close this candidate's retrieval path is to the listener's taste.
    let tasteProximity: Double
    /// True when the listener explicitly asked for this exact song/artist (anchors slot 0).
    let isDirectRequest: Bool

    init(
        track: Track,
        source: CandidateSource,
        tasteProximity: Double = 0.65,
        isDirectRequest: Bool = false
    ) {
        self.track = track
        self.source = source
        self.tasteProximity = max(0, min(1, tasteProximity))
        self.isDirectRequest = isDirectRequest
    }
}

enum MotionActivityKind: String, Codable, Sendable {
    case stationary
    case walking
    case running
    case automotive
    case cycling
    case unknown
}

enum AudioOutputRouteKind: String, Codable, Sendable {
    case headphones
    case speaker
    case carAudio
    case airPlay
    case builtIn
}

/// 100% on-device multimodal listening context (CoreMotion + AVAudioSession route + calendar + ambient light).
struct MultimodalContext: Equatable, Codable, Sendable {
    var activity: MotionActivityKind
    var audioRoute: AudioOutputRouteKind
    var dayOfWeekLabel: String
    var timeOfDayLabel: String
    var isWeekend: Bool
    var ambientBrightness: Double // 0.0 (dark room) ... 1.0 (bright outdoor sun)

    static let `default` = MultimodalContext(
        activity: .unknown,
        audioRoute: .builtIn,
        dayOfWeekLabel: "weekday",
        timeOfDayLabel: DJContext.currentTimeOfDayLabel(),
        isWeekend: false,
        ambientBrightness: 0.5
    )

    var tempoEnergyHint: String {
        switch activity {
        case .running:
            return "running — high-energy momentum (130+ BPM)"
        case .cycling:
            return "cycling — propulsive rhythmic drive (120–135 BPM)"
        case .walking:
            return "walking — effortless forward groove (105–125 BPM)"
        case .automotive:
            return "in transit — steady hypnotic flow"
        case .stationary:
            return isWeekend ? "relaxed stationary — rich, warm listening" : "stationary focus — spacious grooves, lower vocal clutter"
        case .unknown:
            return "\(timeOfDayLabel) flow"
        }
    }

    var routeHint: String {
        switch audioRoute {
        case .headphones: "headphones/AirPods (intimate detail, rich texture)"
        case .carAudio: "car audio (warm bass, driving groove)"
        case .airPlay, .speaker: "external speaker (open, social atmosphere)"
        case .builtIn: "iPhone speaker"
        }
    }

    var promptSummary: String {
        let lightLabel = ambientBrightness < 0.28 ? "low-light" : (ambientBrightness > 0.72 ? "bright daylight" : "ambient light")
        return "\(dayOfWeekLabel) \(timeOfDayLabel), \(tempoEnergyHint), via \(routeHint), \(lightLabel)"
    }
}

// MARK: - Agent Planning & Context

struct TasteSnapshot: Sendable {
    var recentTracks: [Track]
    var likedTracks: [Track]
    var preferenceNotes: [String]
    var bannedArtists: [String]
    var recentlySkipped: [String]
    var recentlyLoved: [String]
    var recentlyCompleted: [String]

    // Wave 2: Persistent 14-day exposure ledger & adaptive curiosity bandit signals
    var recentPlayedTrackDates: [String: Date] = [:]
    var recentPlayedArtistCounts: [String: Int] = [:]
    var recentArtistLastPlayed: [String: Date] = [:]
    var artistSkipPenalties: [String: Double] = [:]
    var artistLoveAffinities: [String: Double] = [:]
    var explorationTemperature: Double = 0.30
    var isStagnating: Bool = false
    var consecutiveEarlySkips: Int = 0
}

struct DJContext: Sendable {
    var currentTrack: Track?
    var recentQueueHistory: [Track]
    var taste: TasteSnapshot
    var currentVibe: VibePalette
    var activeDirection: String?
    var timeOfDayLabel: String
    var multimodal: MultimodalContext
    var lastTrackWasInstrumental: Bool?

    init(
        currentTrack: Track?,
        recentQueueHistory: [Track],
        taste: TasteSnapshot,
        currentVibe: VibePalette,
        activeDirection: String?,
        timeOfDayLabel: String,
        multimodal: MultimodalContext = .default,
        lastTrackWasInstrumental: Bool? = nil
    ) {
        self.currentTrack = currentTrack
        self.recentQueueHistory = recentQueueHistory
        self.taste = taste
        self.currentVibe = currentVibe
        self.activeDirection = activeDirection
        self.timeOfDayLabel = timeOfDayLabel
        self.multimodal = multimodal
        self.lastTrackWasInstrumental = lastTrackWasInstrumental
    }

    static func currentTimeOfDayLabel(date: Date = Date()) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        switch hour {
        case 5..<11: return "morning"
        case 11..<15: return "midday"
        case 15..<19: return "late afternoon"
        case 19..<23: return "evening"
        default: return "late night"
        }
    }
}

enum SetPlanReason: Equatable, Sendable {
    case autonomous
    case earlySkip(Track?)
    case refill
    case discoverFresh // Explicit "surprise me / play something new" exploration burst
}

/// Shared prompt, discovery-intent, and fresh-release taste-scoring helpers used across agents.
enum DJPromptHelpers {
    private static let directionStopWords: Set<String> = [
        "the", "and", "for", "with", "from", "into", "more", "less",
        "play", "music", "song", "songs", "track", "tracks", "some",
        "like", "very", "just", "that", "this", "want", "something",
        "new", "fresh", "good", "nice", "vibe", "vibes", "mood", "set"
    ]

    static func isDiscoveryRequest(_ utterance: String) -> Bool {
        let lower = utterance.lowercased()
        if lower.contains(" by ") { return false }
        let cues = [
            "surprise me",
            "something new",
            "something fresh",
            "new releases",
            "fresh releases",
            "discover something",
            "play fresh music",
            "play new music"
        ]
        return cues.contains { lower.contains($0) }
    }

    static func overplayedArtistsSummary(from taste: TasteSnapshot, limit: Int = 5) -> String {
        guard limit > 0 else { return "" }
        return taste.recentPlayedArtistCounts
            .filter { !$0.key.isEmpty && $0.value > 0 }
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
            .prefix(limit)
            .map { "\($0.key) (\($0.value)x)" }
            .joined(separator: ", ")
    }

    /// Scores newly released tracks against the listener's taste neighborhood.
    /// Unrelated global drops stay strictly below `DJCandidateRanker`'s `0.45` reserved-slot floor.
    static func scoreFreshReleases(
        _ tracks: [Track],
        context: DJContext,
        reason: SetPlanReason,
        relatedArtists: Set<String> = []
    ) -> [CandidateTrack] {
        guard !tracks.isEmpty else { return [] }

        var affinityArtists = Set<String>()
        for (artist, affinity) in context.taste.artistLoveAffinities where affinity > 0.2 {
            let norm = normalizeArtistName(artist)
            if !norm.isEmpty { affinityArtists.insert(norm) }
        }
        for artist in relatedArtists {
            let norm = normalizeArtistName(artist)
            if !norm.isEmpty { affinityArtists.insert(norm) }
        }

        var directionPhrases = context.taste.preferenceNotes
        if let direction = context.activeDirection, !direction.isEmpty {
            directionPhrases.append(direction)
        }
        let directionTokens = tokenizeWords(directionPhrases.joined(separator: " "))

        let baselineProximity: Double = (reason == .discoverFresh) ? 0.30 : 0.12

        return tracks.map { track in
            let normArtist = track.primaryArtistNormalized
            let matchesAffinity = !normArtist.isEmpty && affinityArtists.contains(normArtist)
            let matchesDirection: Bool
            if !matchesAffinity, !directionTokens.isEmpty, !normArtist.isEmpty {
                let artistTokens = tokenizeWords(track.artist)
                matchesDirection = directionTokens.contains(normArtist) || !artistTokens.isDisjoint(with: directionTokens)
            } else {
                matchesDirection = false
            }

            return CandidateTrack(
                track: track,
                source: .freshRelease,
                tasteProximity: (matchesAffinity || matchesDirection) ? 0.85 : baselineProximity
            )
        }
    }

    private static func normalizeArtistName(_ raw: String) -> String {
        let first = raw.split(separator: ",").first.map(String.init) ?? raw
        return first
            .replacingOccurrences(of: "feat.", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private static func tokenizeWords(_ text: String) -> Set<String> {
        let parts = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        var tokens = Set<String>()
        for part in parts where part.count >= 3 {
            let token = String(part)
            if !directionStopWords.contains(token) {
                tokens.insert(token)
            }
        }
        return tokens
    }
}

struct DJPlan: Sendable {
    var tracks: [Track]
    var spokenIntro: String?
    var mood: MoodVibe
    var updatedDirection: String?
    var discoveryTrackIDs: Set<String>
    var directRequestTrackID: String? = nil

    init(
        tracks: [Track],
        spokenIntro: String?,
        mood: MoodVibe,
        updatedDirection: String?,
        discoveryTrackIDs: Set<String> = [],
        directRequestTrackID: String? = nil
    ) {
        self.tracks = tracks
        self.spokenIntro = spokenIntro
        self.mood = mood
        self.updatedDirection = updatedDirection
        self.discoveryTrackIDs = discoveryTrackIDs
        self.directRequestTrackID = directRequestTrackID
    }
}

enum DJResponseKind: Sendable {
    case play(DJPlan)
    case queue(DJPlan)
    case pause(spoken: String?)
    case resume(spoken: String?)
    case say(String)
}

// MARK: - Errors

enum MaiError: LocalizedError, Sendable {
    case notAuthenticated(MusicProviderKind)
    case missingConfiguration(String)
    case providerUnavailable(String)
    case networkFailure(String)
    case noActiveSpotifyDevice
    case speechUnavailable(String)
    case onDeviceModelUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .notAuthenticated(let kind):
            "\(kind.displayName) isn't connected yet."
        case .missingConfiguration(let detail):
            detail
        case .providerUnavailable(let detail):
            detail
        case .networkFailure(let detail):
            detail
        case .noActiveSpotifyDevice:
            "Open Spotify on your iPhone or speaker once so Mai can connect."
        case .speechUnavailable(let detail):
            detail
        case .onDeviceModelUnavailable(let detail):
            detail
        }
    }
}
