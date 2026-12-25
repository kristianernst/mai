import Foundation

/// What is known about how a song sounds and feels. Anything missing is unknown, not zero.
struct SongFacts: Codable, Equatable, Sendable {
    /// Where a fact comes from, weakest first. A stronger one replaces a weaker one.
    enum Source: Int, Codable, Comparable, Sendable {
        /// What the artist is known for. This song may be the exception.
        case artist
        /// Published about this very song.
        case catalogue
        /// Worked out from sound that may be analysed.
        case measured
        /// The listener said so.
        case listener

        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    /// A song can be 0.8 soul and 0.6 pop. The weights don't have to add up to one.
    struct Label: Codable, Equatable, Sendable {
        var name: String
        var weight: Double
        var source: Source
    }

    struct Level: Codable, Equatable, Sendable {
        /// 0 to 1.
        var value: Double
        var source: Source
    }

    var genres: [Label] = []
    /// Calm, bright, playful, wistful, tense, warm, dark. About the music, never about the listener.
    var feels: [Label] = []
    /// Vocals, piano, brass, acoustic, electronic and so on.
    var sounds: [Label] = []
    /// From slow to fast. Slow songs can still be lively, so this isn't energy.
    var pace: Level?
    /// From gentle to intense.
    var energy: Level?
    var year: Int?
    var language: String?
}

/// Says what it knows about a song at once, without the network.
protocol SongKnowledge: Sendable {
    /// Nil when nothing is known, and for songs from a service that doesn't allow it.
    func facts(for track: Track) -> SongFacts?
}

/// The styles Mai's hand-tagged artists are known for.
struct CrateKnowledge: SongKnowledge {
    func facts(for track: Track) -> SongFacts? {
        guard track.provider.allowsLearning,
              let styles = track.artist.components(separatedBy: ", ").lazy.compactMap(Crate.styles(of:)).first else { return nil }
        return SongFacts(genres: styles.map { .init(name: $0, weight: 0.5, source: .artist) }, year: track.releaseYear)
    }
}

extension SongFacts {
    /// A sparse or uncertain estimate can stay unspoken.
    var paceWord: String? {
        pace.map { $0.value <= 0.35 ? "slow" : $0.value >= 0.65 ? "fast" : "midtempo" }
    }

    var energyWord: String? {
        energy.map { $0.value <= 0.35 ? "gentle" : $0.value >= 0.65 ? "intense" : "moderate" }
    }
}
