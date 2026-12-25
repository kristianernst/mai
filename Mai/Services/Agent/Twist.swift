import Foundation

/// “Like The Strokes, but Danish”, “the Danish answer to The Strokes”: somebody's kind of
/// music with one thing changed. Nil unless the app knows the artist and the change.
struct Twist: Equatable {
    let artist: String
    let direction: Direction

    init?(_ utterance: String) {
        let text = Direction.plain(utterance).joined(separator: " "), name: Substring, change: Substring
        if let match = text.wholeMatch(of: Self.but) {
            (name, change) = (match.output.1, match.output.2)
        } else if let match = text.wholeMatch(of: Self.answer) {
            (name, change) = (match.output.2, match.output.1)
        } else { return nil }
        guard let entry = Crate.entry(for: String(name)), let steer = Direction.understand("music " + change),
              let style = steer.style ?? entry.styles.first(where: { StyleBook.style(named: $0) != nil }) else { return nil }
        artist = entry.name
        var wanted = Direction(steer)
        wanted.style = style
        // “Like Metallica, but metal” changes nothing.
        guard wanted != Direction(style: style) || steer.style != nil else { return nil }
        direction = wanted
    }

    nonisolated(unsafe) private static let but = /(?:(?:please|can you|could you|play|put on|give me|i want|find|queue|something|anything|music|songs?|some|a band|bands|an artist|artists|somebody|someone|stuff|more|kan du|spil|sæt|giv mig|noget|musik|sange|et band|en kunstner|mere) )*(?:(?:that|which|who|der|som) )?(?:(?:sounds?|is|are|lyder|er|minder) )?(?:a bit |a lot |kind of |lidt |meget )?(?:like|similar to|in the style of|a la|som|ligesom|i stil med|om) (.+?) (?:but|only|just|except|men|bare) (.+)/
    nonisolated(unsafe) private static let answer = /(?:(?:please|play|give me|find|what is|whats|who is|who are|whos|spil|hvem er|hvad er) )*(?:the|a|an|den|det|en|et) (\w+(?: \w+)?) (?:answer|version|equivalent|counterpart|reply|response|svar|udgave|pendant) (?:to|of|på|af|til) (.+)/
}
