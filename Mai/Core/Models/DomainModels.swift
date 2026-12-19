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

    init(
        id: String,
        uri: String,
        title: String,
        artist: String,
        album: String?,
        durationSeconds: Double?,
        provider: MusicProviderKind,
        artworkURL: URL? = nil
    ) {
        self.id = id
        self.uri = uri
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSeconds = durationSeconds
        self.provider = provider
        self.artworkURL = artworkURL
    }

    var summaryLine: String {
        "\(title) — \(artist)"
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

// MARK: - Agent Planning & Context

struct TasteSnapshot: Sendable {
    var recentTracks: [Track]
    var likedTracks: [Track]
    var preferenceNotes: [String]
    var bannedArtists: [String]
    var recentlySkipped: [String]
    var recentlyLoved: [String]
    var recentlyCompleted: [String]
}

struct DJContext: Sendable {
    var currentTrack: Track?
    var recentQueueHistory: [Track]
    var taste: TasteSnapshot
    var currentVibe: VibePalette
    var activeDirection: String?
    var timeOfDayLabel: String

    static func currentTimeOfDayLabel() -> String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<11: return "morning"
        case 11..<15: return "midday"
        case 15..<19: return "late afternoon"
        case 19..<23: return "evening"
        default: return "late night"
        }
    }
}

enum SetPlanReason: Sendable {
    case autonomous
    case earlySkip(Track?)
    case refill
}

struct DJPlan: Sendable {
    var tracks: [Track]
    var spokenIntro: String?
    var mood: MoodVibe
    var updatedDirection: String?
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
