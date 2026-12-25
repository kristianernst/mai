import Foundation
import FoundationModels

/// “Two slow songs, two fast ones, and finish with Bohemian Rhapsody”: a wish with parts.
///
/// Apple's model gets lost when it may look songs up by itself, so here it only writes down
/// what to look for, all at once. What the words mean is something the app knows better.
struct SetPlan: Equatable, Sendable {
    struct Part: Equatable, Sendable {
        let words: String
        let count: Int
        /// “ABBA”, also when they typed “abba songs”.
        var name: String {
            let bare = words.replacing(#/(?i)^(?:something|songs?|music|noget) (?:by|from|af|med) | (?:songs?|music|sange|musik)$/#, with: "")
            // Somebody calls themselves Calm. It's still a mood.
            guard Direction.understand("music " + bare) == nil else { return words }
            return Crate.entry(for: bare)?.name ?? (NamedMusic.isArtist(bare) || SongLibrary.shared.isTitle(bare) ? bare.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ") : words)
        }
    }
    let parts: [Part]
    let without: [String]
    /// “Every third one should be rock”: the second part goes in between.
    var every: Int?

    /// Whether there is more than one thing in it, and an order to keep.
    static func hasParts(_ utterance: String) -> Bool {
        let words = Direction.plain(utterance), text = words.joined(separator: " ")
        guard words.count >= 4 else { return false }
        if text.range(of: joints, options: .regularExpression) != nil { return true }
        // “Three Queen songs, three by ABBA”, “a trip through Italy, France and Spain”.
        if amounts(in: text) >= 2 { return true }
        if text.range(of: #"\b(?:one|one of (?:them|us)|the first) .+ (?:and|but|while) (?:the other|another|one)\b|\bden ene .+ den anden\b"#, options: .regularExpression) != nil { return true }
        return Set(words.compactMap { Direction.understand($0)?.origin }).count >= 2
    }
    /// “Swap the last three”, “add ten and finish with ABBA”: about the queue that's there, whatever else is in it.
    static func isEdit(_ utterance: String) -> Bool {
        Direction.plain(utterance).joined(separator: " ").range(of: #"^(?:(?:please|can you|could you|kan du|now|so|ok|okay) )*(?:add|put|swap|replace|remove|take|throw|keep|drop|move|clear|extend|expand|double|fill|make (?:it|the queue|the playlist)|tilføj|byt|fjern|smid|behold|flyt|udvid|forlæng|fyld|gør (?:den|det|køen))\b"#, options: .regularExpression) != nil
    }
    private static let joints = #"\b(?:every (?:other|second|third|fourth|fifth) (?:one|song|track|number)|and then|then|after that|afterwards|followed by|half|first|to finish|finish(?:ing|es)? with|end(?:ing|s)? with|start(?:ing|s)? (?:with|off|calm|slow|out|soft|gentle|quiet)|build(?:ing|s)? up|goes? from|going from|in between|in the middle|både|og så|og derefter|derefter|bagefter|først|halvt|halvdelen|til sidst|slut(?:te|ter)? med|start(?:e|er)? (?:med|roligt|stille)|begynd(?:e|er)? med)\b"#
    /// How many times they say how many: “three songs by Queen”, “to fra 80'erne”.
    private static func amounts(in text: String) -> Int {
        text.matches(of: /\b(?:one|two|three|four|five|six|seven|eight|[1-9]|1[0-9]|a couple of|a few|en|to|tre|fire|fem|seks|et par) (?:\p{L}+ ){0,3}?(?:songs?|ones?|tracks?|tunes?|by|from|sange?|numre|nummer|af|med|fra)\b/).count
    }

    init(parts: [Part], without: [String] = []) {
        // A small model likes to say the last part again and again.
        var merged: [Part] = [], without = without
        for part in parts {
            // “No Madonna” is nothing to play.
            if let match = part.words.wholeMatch(of: /(?i)(?:no|not|without|nothing by|uden|ikke|ingen) (.+)/) { without.append(String(match.output.1)); continue }
            var words = part.words.replacing(Self.amount, with: "").trimmingCharacters(in: CharacterSet(charactersIn: " ,.").union(.newlines))
            // “Jazz 2” is two of jazz. “Maroon 5” is a band, and “Summer of 69” is a song.
            if let end = words.firstMatch(of: #/ \d{1,2}$/#), !NamedMusic.isArtist(words), !SongLibrary.shared.isTitle(words) { words.removeSubrange(end.range) }
            guard !words.isEmpty else { continue }
            if let last = merged.last, last.words.caseInsensitiveCompare(words) == .orderedSame { merged[merged.count - 1] = Part(words: last.words, count: min(8, last.count + part.count)) } else { merged.append(Part(words: words, count: part.count)) }
        }
        (self.parts, self.without) = (merged, without)
    }
    /// “Two fast ones” is two of “fast”.
    nonisolated(unsafe) private static let amount = #/(?i)^(?:(?:the )?(?:first|last) )?(?:one|two|three|four|five|six|seven|eight|a couple of|a few|some|half|en|et|to|tre|fire|fem|seks|et par|\d{1,2}) (?=\S)| ones?$|^(?:songs?|music|tracks?|sange|musik|numre) (?:by|from|af|med|fra) /#

    /// “Three songs by Adele”, “fem numre med TV-2”: as many as they say, and nobody else in between.
    static func counted(_ utterance: String) -> (artist: String, count: Int)? {
        let text = utterance.trimmingCharacters(in: CharacterSet(charactersIn: " .!?").union(.newlines))
        guard let match = text.wholeMatch(of: /(?i)(?:(?:please|can you|could you|kan du|play|put on|give me|i want|spil|sæt|giv mig|queue)(?: me)? )*(one|two|three|four|five|six|seven|eight|nine|ten|\d{1,2}|a couple of|a few|en|et|to|tre|fire|fem|seks|syv|otte|ni|ti|et par) (?:\p{L}+ )?(?:songs?|tracks?|tunes?|hits|numbers|sange?|numre|nummer) (?:by|from|of|with|af|med|fra) (.+?)(?:,? (?:please|tak))?/) else { return nil }
        let word = String(match.output.1).lowercased(), name = String(match.output.2)
        let few = ["a couple of": 2, "a few": 3, "et par": 2, "en": 1, "et": 1, "to": 2, "tre": 3, "fire": 4, "fem": 5, "seks": 6, "syv": 7, "otte": 8, "ni": 9, "ti": 10]
        guard let count = few[word] ?? PlayerCommand.number(word), (1...20).contains(count), CatalogueEar.shared.knows(artist: name) || SongLibrary.shared.knows(artist: name) || Crate.entry(for: name) != nil else { return nil }
        return (Crate.entry(for: name)?.name ?? name, count)
    }

    /// How many songs each part gets in a set of about ten, or of the hours they asked for.
    /// What they counted themselves stays as it is.
    func shares(counted: Bool, seconds: TimeInterval? = nil) -> [Int] {
        guard !counted, !parts.isEmpty else { return parts.map(\.count) }
        let songs = seconds.map { max(10, Int($0 / 200)) } ?? 10, even = max(2, (songs + parts.count - 1) / parts.count)
        return parts.map { seconds == nil ? min(8, max(even, $0.count)) : even }
    }

    /// “Sad first, then happy.”
    var line: String {
        let names = parts.map(\.name)
        if let every, names.count == 2 { return "\(names[0].prefix(1).uppercased() + names[0].dropFirst()), and every \(every == 2 ? "other" : every == 3 ? "third" : "\(every)th") one is \(names[1])." }
        switch names.count {
        case 0: return ""
        case 1: return DJLine.topic(names[0])
        case 2: return "\(names[0].prefix(1).uppercased() + names[0].dropFirst()) first, then \(names[1])."
        default: return "\(names[0].prefix(1).uppercased() + names[0].dropFirst()) first, then \(names[1..<(names.count - 1)].joined(separator: ", ")), and \(names[names.count - 1]) to finish."
        }
    }

    /// Whether they said how many themselves.
    static func isCounted(_ utterance: String) -> Bool {
        amounts(in: Direction.plain(utterance).joined(separator: " ")) > 0
    }

    /// “Some jazz, and then three by ABBA”: when every piece of it is music the app knows, no
    /// model has to read it. That's a second or two sooner, and it can't leave anything out.
    static func spoken(_ utterance: String) -> SetPlan? {
        var text = utterance.trimmingCharacters(in: CharacterSet(charactersIn: " .!?").union(.newlines)).replacing(#/(?i)^(?:(?:please|can you|could you|kan du|play|spil|put on|sæt|give me|i want|we want|lets have|let's have|first|først|mostly|mest|start (?:off )?(?:with|out with)|begin with|start med|begynd med),? )+/#, with: "")
        var without: [String] = []
        if let no = text.firstMatch(of: /(?i),? (?:and |but |og |men )?(?:no|without|nothing by|but not|uden|ikke noget med|intet med) ([^,]+)$/) {
            without = [String(no.output.1)]
            text.removeSubrange(no.range)
        }
        if let match = text.wholeMatch(of: /(?i)(.+?),? (?:but |and |with |men |og )?(?:with )?every (other|second|third|fourth|fifth) (?:one|song|track|number)(?: (?:should be|is|being|has to be|must be))? (.+)/) {
            let step = ["other": 2, "second": 2, "third": 3, "fourth": 4, "fifth": 5][match.output.2.lowercased()] ?? 3
            let parts = [String(match.output.1), String(match.output.3)].map(piece)
            guard parts.allSatisfy({ isMusic($0.words) }) else { return nil }
            var plan = SetPlan(parts: [Part(words: parts[0].words, count: 12 - 12 / step), Part(words: parts[1].words, count: 12 / step)], without: without)
            plan.every = step
            return plan
        }
        let pieces: [String]
        if let match = text.wholeMatch(of: /(?i)(?:the first )?(?:half|halvt|halvdelen) (?:of it |with |med )?(.+?),? (?:(?:and|og) )?(?:the other |the second |den anden )?(?:half|halvt|halvdelen) (?:of it |with |med )?(.+)/) {
            pieces = [String(match.output.1), String(match.output.2)]
        } else if let match = text.wholeMatch(of: /(?i).*?\bone\b.*? (?:loves|likes|wants|is into|prefers) (.+?),? (?:and|but|while) (?:the other|another|one)(?: one)? (?:loves|likes|wants|is into|prefers) (.+)/) {
            pieces = [String(match.output.1), String(match.output.2)]
        } else {
            pieces = text.split(separator: #/(?i),? (?:and then|og så|and after that|after that|followed by|efterfulgt af|and finally|og til sidst|til sidst|og derefter|derefter|then|(?:and |then |but |og )*(?:finish|end|close|slut|afslut)(?: off| up| af)?(?: with| on| med))[:,]? /#).map(String.init)
        }
        guard (2...5).contains(pieces.count) else { return nil }
        // “Three Queen songs, two by ABBA then Prince”: commas count when a number follows.
        var all = pieces.flatMap { $0.split(separator: #/(?i), (?=(?:one|two|three|four|five|six|\d{1,2}|a couple of|a few|et|to|tre|fire|fem|seks) )/#).map(String.init) }.map(piece)
        guard all.count <= 6, all.allSatisfy({ isMusic($0.words) }) else { return nil }
        // “Old school hip hop, then a couple of newer ones”: newer hip hop.
        for index in all.indices.dropFirst() {
            guard let steer = Direction.understand("music " + all[index].words), steer.isRelative, steer.style == nil, let style = Direction.understand("music " + all[index - 1].words)?.style else { continue }
            all[index].words += " " + style.replacingOccurrences(of: "old school ", with: "")
        }
        let isCounted = all.contains { $0.isNumbered }
        return SetPlan(parts: all.map { Part(words: $0.words, count: $0.isNumbered ? $0.count : isCounted ? SongLibrary.shared.isTitle($0.words) && !NamedMusic.isArtist($0.words) && Direction.understand($0.words) == nil ? 1 : 4 : $0.count) }, without: without)
    }

    private static func piece(_ text: String) -> (words: String, count: Int, isNumbered: Bool) {
        let numbers = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "a couple of": 2, "a few": 3, "et par": 2, "et": 1, "to": 2, "tre": 3, "fire": 4, "fem": 5, "seks": 6]
        var words = text.trimmingCharacters(in: CharacterSet(charactersIn: " ,.").union(.newlines)), count: Int?
        if let match = words.prefixMatch(of: /(?i)(one|two|three|four|five|six|a couple of|a few|et par|et|to|tre|fire|fem|seks|\d{1,2}) (?=\S)/) {
            count = numbers[match.output.1.lowercased()] ?? Int(match.output.1)
            words.removeSubrange(match.range)
        }
        words = words.replacing(#/(?i)^(?:(?:some|something|a bit of|a little|songs?|music|noget|nogle|lidt|sange|musik|surprise me with|surprise us with|play|spil) )*(?:(?:by|from|af|med) )?/#, with: "").replacing(#/(?i) (?:ones?|please|tak)$/#, with: "")
        // “Queen songs” are Queen's.
        let bare = words.replacing(#/(?i) (?:songs?|music|tracks?|sange|musik|numre)$/#, with: "")
        if bare != words, Direction.understand("music " + bare) == nil, NamedMusic.isArtist(bare) { words = bare }
        return (words, min(max(count ?? 5, 1), 12), count != nil)
    }

    /// Music, a moment, a time, somebody or a song the app knows by name.
    private static func isMusic(_ words: String) -> Bool {
        guard !words.isEmpty else { return false }
        return Direction.understand("music " + words)?.isEmpty == false || NamedMusic.isArtist(words) || Occasion(words) != nil || Years(words) != nil || SongLibrary.shared.isTitle(words)
    }

    static func of(_ utterance: String) async throws -> SetPlan {
        let session = LanguageModelSession(instructions: rules)
        let notes = try await session.respond(to: utterance, generating: Notes.self, options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 220)).content
        // It sometimes copies a part from the examples.
        let said = Set(Direction.plain(utterance))
        func isCopied(_ words: String) -> Bool { !copied.isDisjoint(with: Direction.plain(words).filter { !said.contains($0) }) }
        // “No Madonna” can come back as a part called Madonna.
        let text = Direction.plain(utterance).joined(separator: " ")
        func isUnwanted(_ words: String) -> Bool {
            let name = NSRegularExpression.escapedPattern(for: Direction.plain(words).joined(separator: " "))
            return !name.isEmpty && text.range(of: "\\b(?:no|not|without|nothing (?:by|from)|except|uden|ikke|ingen|intet (?:af|med)) (?:any |more |noget |nogen )?" + name + "\\b", options: .regularExpression) != nil
        }
        // And “surprise me with some jazz” can come back as no jazz. What they said decides.
        let named = notes.parts.map(\.words) + notes.without
        let missed = notes.without.filter { name in !isUnwanted(name) && Direction.plain(name).allSatisfy(said.contains) && (Direction.understand("music " + name)?.isEmpty == false || Crate.entry(for: name) != nil) }
        // “Two by Coldplay and then something new” says two, and then as many as there's room for.
        let isCounted = isCounted(utterance)
        func amount(_ part: Piece) -> Int {
            guard isCounted, let word = Direction.plain(part.words).last(where: said.contains) else { return part.count }
            let isNumbered = text.range(of: "\\b(?:one|two|three|four|five|six|seven|eight|[1-9]|a couple of|a few|en|et|to|tre|fire|fem|seks|par|finish with|end with|slut med) (?:\\p{L}+ ){0,4}?" + NSRegularExpression.escapedPattern(for: word) + "\\b", options: .regularExpression) != nil
            return isNumbered ? part.count : max(part.count, 4)
        }
        let parts = notes.parts.filter { !isCopied($0.words) && !isUnwanted($0.words) }.map { Part(words: $0.words, count: amount($0)) } + missed.map { Part(words: $0, count: 5) }
        return SetPlan(parts: completed(parts, from: utterance, isUnwanted: isUnwanted), without: named.filter(isUnwanted))
    }

    /// What the app can hear for itself and the model left out: a style by name, and how it has to end.
    static func completed(_ parts: [Part], from utterance: String, isUnwanted: (String) -> Bool = { _ in false }) -> [Part] {
        var parts = parts
        let words = Direction.plain(utterance), text = words.joined(separator: " ")
        func isThere(_ name: String) -> Bool { !name.isEmpty && parts.contains { part in !Set(Direction.plain(part.words)).isDisjoint(with: Direction.plain(name).filter { $0.count > 2 }) } }
        for match in StyleBook.find(in: words) where !isUnwanted(words[match.range].joined(separator: " ")) && !isThere(words[match.range].joined(separator: " ")) && !isThere(match.style.name) {
            // “Four by the Beatles and then some jazz”: after whatever was named before it.
            let before = parts.lastIndex { part in Direction.plain(part.words).compactMap(words.firstIndex(of:)).min().map { $0 < match.range.lowerBound } ?? false }
            parts.insert(Part(words: match.style.name, count: 4), at: before.map { $0 + 1 } ?? 0)
        }
        if let match = text.firstMatch(of: /\b(?:finish(?:ing|es)?|end(?:ing|s)?|close|closing|slut(?:te|ter)?|afslut(?:te|ter)?) (?:off |up |det hele |af )?(?:with|on|med) (?:a |some |the song |en |noget )?(.+)$/) {
            let last = String(match.output.1)
            if !isThere(last) { parts.append(Part(words: last, count: 1)) }
            // “Surprise us, but finish with Heroes.”
            if parts.count == 1 { parts.insert(Part(words: mix, count: 6), at: 0) }
        }
        return parts
    }
    /// Whatever this listener likes.
    static let mix = "your mix"

    private static let rules = """
    You are a DJ's assistant. Someone says what they want to hear. Write down which songs to look up, part by part, in the order they should play.
    One wish is one part. “First this, then that” is two parts. Name the music each part takes, and add nothing they didn't ask for.

    “four songs by Nirvana and then some reggae” → Nirvana 4, reggae 6
    “a trip through Greece, Turkey and Egypt” → Greek music 4, Turkish music 3, Egyptian music 3
    “1965 first, then blues, nothing by Elvis” → 1965 5, blues 5, without Elvis
    “start quiet and end wild” → calm songs 5, upbeat songs 5
    “let me sleep a little longer, then get me moving” → calm songs 4, upbeat songs 6
    “one of us loves salsa and the other loves punk” → salsa 5, punk 5
    “to stille sange og så noget med Gnags” → calm songs 2, Gnags 6
    """
    private static let copied: Set<String> = ["nirvana", "reggae", "greek", "turkish", "egyptian", "1965", "blues", "elvis", "salsa", "punk", "gnags"]

    @Generable fileprivate struct Notes {
        @Guide(description: "The parts of the set in playing order", .count(1...5))
        var parts: [Piece]
        @Guide(description: "Artists or music they don't want, or empty", .maximumCount(3))
        var without: [String]
    }

    @Generable fileprivate struct Piece {
        @Guide(description: "An artist, a song, a year, a kind of music or a mood, 1 to 4 words")
        var words: String
        @Guide(description: "How many songs, 1 to 8", .range(1...8))
        var count: Int
    }
}
