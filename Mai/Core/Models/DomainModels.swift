import Foundation
import SwiftUI
import Synchronization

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
    var durationSeconds: Double?
    let provider: MusicProviderKind
    let artworkURL: URL?
    let releaseYear: Int?
    /// A missing provider badge is unknown unless the provider supplies a boolean.
    let isExplicit: Bool?

    init(
        id: String,
        uri: String,
        title: String,
        artist: String,
        album: String?,
        durationSeconds: Double?,
        provider: MusicProviderKind,
        artworkURL: URL? = nil,
        releaseYear: Int? = nil,
        isExplicit: Bool? = nil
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
        self.isExplicit = isExplicit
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

    private static let duplicateTags = [
        #"\s*[\(\[][^\)\]]*[\)\]]"#,
        #"\s*-\s*official\s+(?:music\s+)?(?:video|audio|lyric\s+video|visualizer)\b.*$"#
    ].map { try! NSRegularExpression(pattern: $0, options: .caseInsensitive) }

    var normalizedTitle: String { Self.normalizeTitle(title) }

    private static func normalizeTitle(_ title: String) -> String {
        var stripped = title
        if title.contains("(") || title.contains("[") || title.contains("-") {
            for pattern in Self.duplicateTags {
                let range = NSRange(stripped.startIndex..<stripped.endIndex, in: stripped)
                stripped = pattern.stringByReplacingMatches(in: stripped, range: range, withTemplate: "")
            }
        }
        let cleanTitle = stripped.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        let fallbackTitle = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return cleanTitle.isEmpty ? fallbackTitle : cleanTitle
    }

    /// The same song by the same artist, in any version and from any upload. Nobody
    /// wants to hear it again a few songs later because the second one is live.
    var normalizedDedupKey: String {
        Self.recordingKey(title: title, artistKey: primaryArtistNormalized, id: id)
    }

    static func recordingKey(title: String, artistKey: String, id: String) -> String {
        // The same few hundred names are compared again for every plan.
        let name = title + "\u{1F}" + artistKey
        if let known = recordingKeys.withLock({ $0[name] }) { return known }
        let song = SongTitle(title).base, artist = SongTitle.fold(artistKey)
        guard !song.isEmpty || !artist.isEmpty else { return id.lowercased() }
        let key = song + "|" + artist
        recordingKeys.withLock { keys in
            if keys.count >= 4000 { keys.removeAll(keepingCapacity: true) }
            keys[name] = key
        }
        return key
    }
    private static let recordingKeys = Mutex<[String: String]>([:])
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
    /// What the player goes on with, where it can say so.
    var upcoming: [Track]?
    /// The last song is over, and nothing waits.
    var hasEnded = false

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
    /// Those of them that may go to OpenAI, because the service they're from allows it.
    var shareable: Set<String> = []

    // Wave 2: Persistent 14-day exposure ledger & adaptive curiosity bandit signals
    var recentPlayedTrackDates: [String: Date] = [:]
    var recentPlayedRecordingDates: [String: Date] = [:]
    var recentPlayedArtistCounts: [String: Int] = [:]
    var recentArtistLastPlayed: [String: Date] = [:]
    var artistSkipPenalties: [String: Double] = [:]
    var artistLoveAffinities: [String: Double] = [:]
    var explorationTemperature: Double = 0.30
    var isStagnating: Bool = false
    var consecutiveEarlySkips: Int = 0
    var localModel = LocalTasteModel()

    func lastPlayed(_ track: Track) -> Date? {
        let byID = recentPlayedTrackDates[track.id]
        guard !recentPlayedRecordingDates.isEmpty,
              let byName = recentPlayedRecordingDates[track.normalizedDedupKey] else { return byID }
        return max(byID ?? byName, byName)
    }
}

struct DJContext: Sendable {
    /// Where the music comes from. The app says so. Otherwise the songs do.
    var provider: MusicProviderKind? {
        get { said ?? currentTrack?.provider ?? taste.likedTracks.first?.provider ?? taste.recentTracks.first?.provider }
        set { said = newValue }
    }
    private var said: MusicProviderKind?

    var currentTrack: Track?
    var recentQueueHistory: [Track]
    var taste: TasteSnapshot
    var currentVibe: VibePalette
    var activeDirection: String?
    var timeOfDayLabel: String
    var multimodal: MultimodalContext
    var lastTrackWasInstrumental: Bool?
    /// What has been said so far, and where it has led the music.
    var conversation = ConversationHistory()
    var direction: Direction?
    var knowledge: (any SongKnowledge)?
    /// The first songs of a session set the tone: something familiar, a neighbour, then a contrast.
    var isFirstMix = false
    /// More to choose from when the music has to end on time.
    var songCount = 8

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
    /// An album or someone's own songs, played as they are.
    var isList = false
    /// All sources answered, but fewer songs qualified than requested.
    /// The caller alone decides whether to say anything about this.
    var isShort = false
    /// Somebody didn't answer in time, so no songs doesn't mean that there are none.
    var isLate = false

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
    case followUp(FollowUp)
}

// MARK: - Errors

enum MaiError: LocalizedError, Sendable {
    case notAuthenticated(MusicProviderKind)
    case missingConfiguration(String)
    case providerUnavailable(String)
    case networkFailure(String)
    /// The service's own player can't be reached. Says what to do about it.
    case playerAsleep(String)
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
        case .playerAsleep(let advice):
            advice
        case .speechUnavailable(let detail):
            detail
        case .onDeviceModelUnavailable(let detail):
            detail
        }
    }
}
