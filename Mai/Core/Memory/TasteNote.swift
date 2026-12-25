import Foundation
import SwiftData

/// Something the listener told Mai for good: what they like, in their own words, or whom they never want to hear.
struct TasteNote: Identifiable, Hashable, Sendable {
    let id: PersistentIdentifier
    let text: String
    let isBlocked: Bool
    let date: Date

    init(_ saved: TastePreference) {
        (id, text, isBlocked, date) = (saved.persistentModelID, saved.note, saved.isBan, saved.createdAt)
    }

    /// How it reads in a list and out loud.
    var line: String {
        isBlocked ? text.replacing(" — ", with: " by ") : text.prefix(1).uppercased() + text.dropFirst()
    }

    func isAbout(_ words: String) -> Bool { Self.isAbout(words, in: text) }

    /// “Remember that I love brass” is about loving brass.
    static func tidy(_ words: String) -> String {
        words.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacing(#/(?i)^(?:please )?(?:remember|note|keep in mind|husk|notér|noter)\b,?(?: (?:that|this|at|to)\b)?[,:]? /#, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A specific quote, including who said it. “I love jazz” must leave “my wife loves jazz” alone.
    static func mentions(_ words: String, in text: String) -> Bool {
        let target = Direction.plain(words).joined(separator: " ")
        guard !target.isEmpty else { return text.localizedCaseInsensitiveContains(words) }
        return (" " + Direction.plain(text).joined(separator: " ") + " ").contains(" " + target + " ")
    }

    /// The same words, however they were typed: with ’ or ', with a full stop or without.
    static func isSame(_ one: String, _ other: String) -> Bool { mentions(one, in: other) && mentions(other, in: one) }

    /// Whether a note has to do with these words, in any order and close to that spelling.
    static func isAbout(_ words: String, in note: String) -> Bool {
        let wanted = telling(words), said = telling(note)
        guard !wanted.isEmpty else { return false }
        if wanted.allSatisfy({ word in said.contains { SongRequest.likeness($0, word) >= 0.83 } }) { return true }
        // “Hip hop” is about hip-hop, however it was written down.
        guard let style = StyleBook.index(words) else { return false }
        return StyleBook.find(in: Direction.plain(note)).contains { StyleBook.index($0.style.name) == style }
    }

    static func isBy(_ name: String, _ artist: String) -> Bool {
        artist.components(separatedBy: ", ").contains { SongRequest.likeness($0, name) >= 0.9 }
    }

    private static func telling(_ words: String) -> [String] { Direction.plain(words).filter { !small.contains($0) } }
    private static let small: Set<String> = [
        "i", "im", "ive", "id", "me", "my", "we", "us", "our", "you", "your", "they", "them", "their", "that", "this", "the", "a", "an", "to", "of", "in", "on", "at", "and", "or", "but", "for", "from", "with", "by", "it", "its",
        "is", "are", "was", "be", "really", "very", "so", "just", "always", "usually", "often", "also", "love", "loves", "loved", "like", "likes", "liked", "prefer", "enjoy", "hate", "dont", "not", "never", "want", "need",
        "remember", "note", "play", "playing", "hear", "hearing", "listen", "listening", "some", "any", "more", "all", "when", "while", "what", "about", "said", "told", "music", "song", "songs", "track", "tracks", "stuff", "thing", "things",
        "jeg", "mig", "min", "mit", "mine", "vi", "os", "du", "dig", "elsker", "kan", "godt", "bedst", "lide", "er", "en", "et", "det", "den", "de", "der", "og", "eller", "til", "med", "om", "af", "på", "i", "fra", "som", "at", "ikke", "aldrig",
        "altid", "foretrækker", "hører", "høre", "spil", "spille", "husk", "når", "mens", "noget", "nogle", "musik", "sang", "sange", "numre"
    ]
}

/// What went, so “no, keep it” can bring it back. It's never written anywhere, so it's gone for good once the app closes.
@MainActor
struct Forgotten {
    var notes: [TastePreference] = []
    var plays: [PlayedTrackRecord] = []
    var signals: [ListeningSignalRecord] = []
    var hearts: [(track: Track, at: Date)] = []
    var patterns: [TastePattern] = []
    var away: [String: Date] = [:]
    var history: [RecallPlay] = [], heartsInHistory: [RecallHeart] = []
    var asks: [RecallAsk] = []
    /// The dreams from before, when one of them was about it.
    var dreams: DreamBook?

    mutating func add(_ other: Forgotten) {
        notes += other.notes
        plays += other.plays
        signals += other.signals
        hearts += other.hearts
        patterns += other.patterns
        away.merge(other.away) { $1 }
        history += other.history
        heartsInHistory += other.heartsInHistory
        asks += other.asks
        dreams = other.dreams ?? dreams
    }

    var isEmpty: Bool { notes.isEmpty && plays.isEmpty && signals.isEmpty && hearts.isEmpty && patterns.isEmpty && away.isEmpty && history.isEmpty && heartsInHistory.isEmpty && asks.isEmpty }
    /// Who isn't blocked any more.
    var allowed: [String] { notes.filter(\.isBan).map { TasteNote($0).line } + away.keys.sorted() }
}

extension PlayedTrackRecord {
    var copy: PlayedTrackRecord {
        let copy = PlayedTrackRecord(track: trainingTrack, playedAt: playedAt, wasDiscovery: wasDiscovery, outcomeRaw: outcomeRaw)
        (copy.artistNormalized, copy.trackSummary, copy.title, copy.artist) = (artistNormalized, trackSummary, title, artist)
        (copy.provider, copy.wasRequested, copy.moment) = (provider, wasRequested, moment)
        return copy
    }
}

extension ListeningSignalRecord {
    var copy: ListeningSignalRecord {
        let copy = ListeningSignalRecord(trackSummary: trackSummary, kind: .completed, createdAt: createdAt)
        (copy.signalKindRaw, copy.provider) = (signalKindRaw, provider)
        return copy
    }
}
