/// A style people name, from “rock” to “liquid drum and bass”, and how it relates to others.
struct MusicStyle: Sendable, Hashable {
    /// Lower case, the way most people write it: “hard rock”.
    let name: String
    /// Wider styles it belongs to: “rock”.
    let parents: [String]
    /// Close enough to fill a queue when there isn't enough of the real thing, closest first.
    let near: [String]
    /// What makes it what it is. Lo-fi is instrumental, hard rock is loud. Empty when it varies.
    let traits: [Trait]

    struct Trait: Sendable, Hashable {
        enum Kind: String, Sendable { case instrumental, vocal, intense, gentle, fast, slow, acoustic, electronic }
        let kind: Kind
        /// 1 when a song without it is simply wrong, 0.5 when it's typical.
        let strength: Double
    }
}

/// An answer and how sure it is, both from 0 to 1. No evidence means nil, never 0.
struct Judgement: Sendable, Equatable {
    var value: Double
    var certainty: Double
    /// The release, artist and playlist are context. Only the song itself can veto a filing.
    var isRecording = true
}

/// A broad tag such as jazz does not establish bebop. A release is
/// useful context but can contain music in several styles.
enum StyleEvidence {
    case recording, release, artist, conflictingRecording, conflictingRelease, unknown
}

protocol SongEar: Sendable {
    func styleEvidence(for track: Track, in style: MusicStyle) -> StyleEvidence
    /// At once, from what the phone knows.
    func fit(of track: Track, to style: MusicStyle) -> Judgement?
    /// 1 is sung or rapped from start to end, 0 is instrumental.
    func vocals(in track: Track) -> Judgement?
    /// Asks outside about songs the phone doesn't know. Returns what it has when the time is up.
    func learn(about tracks: [Track], for style: MusicStyle, within limit: Duration) async
}

extension SongEar {
    func styleEvidence(for track: Track, in style: MusicStyle) -> StyleEvidence { .unknown }
}
