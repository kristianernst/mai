import Foundation

/// What kind of music somebody asked for, as a subject and never as their words. “Jazz for dinner” is jazz.
struct RecallAsk: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let at: Date
    let topic: DreamTopic
    var headphones = false
    var moving = false
}

extension DreamTopic {
    /// The one thing a wish was about. Nil for a mood of the moment, a place or a playlist's name.
    init?(_ wish: Direction) {
        if let style = wish.style.flatMap(StyleBook.style(named:)) { self = .style(style.name) }
        else if wish.style != nil { return nil }
        else if let artist = wish.artist { self = .artist(artist) }
        else if wish.qualities.contains(.slow) { self = .sound(.slow) }
        else if wish.qualities.contains(.calm) { self = .sound(.calm) }
        else if !Set(wish.qualities).isDisjoint(with: [.fast, .lively]) { self = .sound(.upbeat) }
        else if wish.qualities.contains(.happy) { self = .sound(.fun) }
        else { return nil }
    }

    /// What a note is about, when that's clear. “Brass in the morning” stays a note and nothing else.
    init?(note: String, isBlocked: Bool) {
        let song = note.components(separatedBy: " — ")
        if isBlocked, song.count == 2 { self = .song(artist: song[1], title: song[0]); return }
        if let style = StyleBook.style(named: note) ?? StyleBook.find(in: Direction.plain(note)).first?.style { self = .style(style.name); return }
        let name = note.replacing(#/(?i)^(?:i|jeg) (?:(?:really|always|just) )*(?:love|like|prefer|adore|elsker|kan (?:godt )?lide|foretrækker) /#, with: "").trimmingCharacters(in: .punctuationCharacters)
        if isBlocked || NamedMusic.isArtist(name) { self = .artist(name); return }
        guard let topic = Direction.understand(name).flatMap({ DreamTopic(Direction($0)) }) else { return nil }
        self = topic
    }
}
