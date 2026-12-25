import Foundation

/// “Skip this and turn it up a bit”: clear wishes, one after the other. “Rock and
/// roll” and “something slow and sad” are one thought and stay whole.
enum Compound {
    /// Every part but the last has only one meaning, so nothing gets cut in half.
    static func parts(of utterance: String) -> [String]? {
        let text = utterance.trimmingCharacters(in: CharacterSet(charactersIn: " .!").union(.newlines))
        var start = text.startIndex
        while let cut = text.range(of: joint, options: [.regularExpression, .caseInsensitive], range: start..<text.endIndex) {
            start = cut.upperBound
            let head = String(text[..<cut.lowerBound]), tail = String(text[cut.upperBound...])
            // “Stop playing this and play some rock” is only about the rock.
            if isOver(head), LocalHeuristicAgent.asksToPlay(tail) { return parts(of: tail) ?? [tail] }
            // “Play jazz and add a song by Prince”: there's no title in the first part, and the second wants more.
            guard !tail.isEmpty, isClear(head) || adds(tail) && Direction.understand(head)?.isEmpty == false else { continue }
            // “Get this off and give me the next tune” is one skip.
            if isNext(head), isNext(tail) { return [tail] }
            if let more = parts(of: tail) { return [head] + more }
            if isClear(tail) || starts(tail) || adds(tail) { return [head, tail] }
        }
        return nil
    }

    /// “Skip, no, don't skip”, “play pop or hang on, just pause”: only the last of it counts.
    /// “My hands are covered in flour, can you turn that down a notch”: the reason comes first.
    static func point(of utterance: String) -> String? {
        let text = utterance.trimmingCharacters(in: CharacterSet(charactersIn: " .!?").union(.newlines))
        guard !isClear(text) || turns.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil else { return nil }
        for (pattern, isTurn) in [(turns, true), (manners, false)] {
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
                guard let range = Range(match.range, in: text), range.lowerBound > text.startIndex, range.upperBound < text.endIndex else { continue }
                let head = String(text[..<range.lowerBound]), tail = String(text[range.upperBound...])
                let isStrong = isTurn && Direction.plain(String(text[range])).count > 1
                guard isClear(tail), isStrong || !isTurn && Direction.plain(head).count > 2 || isTurn && isClear(head) else { continue }
                // “Play It's Oh So Quiet” is no wish for quiet.
                return NamedMusic.isKnownTitle(text) ? nil : tail
            }
        }
        return nil
    }
    private static let turns = try! NSRegularExpression(pattern: #"(?:^|[\s,.;]+)(?:or )?(?:no,? wait|wait,? no|no,? sorry|sorry,? no|no,? i mean|i mean|hang on|hold on|scratch that|or rather|actually,? no|actually|no,? no|no|nej,? vent|vent,? nej|nej,? jeg mener|jeg mener|eller vent|faktisk|nej)[\s,.;]+"#, options: .caseInsensitive)
    private static let manners = try! NSRegularExpression(pattern: #"[\s,.;]+(?:so |then |and |så |og )?(?:can you|could you|would you|will you|please|kan du|vil du|gider du|so|så)[\s,]+"#, options: .caseInsensitive)

    private static func isNext(_ part: String) -> Bool { PlayerCommand(part) == .next || ["skip", "next", "næste", "next song", "next one", "skip this", "skip it"].contains(Direction.plain(part).joined(separator: " ")) }

    private static let joint = #"\s*,?\s+(?:and then|and|then|og så|og|så)\s+|\s*[,;.]\s+"#
    private static let transport: Set<String> = [
        "skip", "skip this", "skip it", "skip this one", "skip this song", "next", "next song", "next one", "next track", "pause", "stop", "pause it", "pause this", "stop the music", "pause the music",
        "resume", "keep playing", "spring over", "næste", "næste sang", "stop musikken", "restart"
    ]

    /// “Skip this song”, “turn it up”
    static func isForPlayer(_ part: String) -> Bool { transport.contains(bare(part)) || PlayerCommand(part) != nil }

    private static func bare(_ part: String) -> String { Direction.plain(part).joined(separator: " ").replacing(#/^(?:just|bare|lige) | (?:now|nu|please|tak)$/#, with: "") }

    private static func isClear(_ part: String) -> Bool {
        let plain = bare(part)
        // “I hate Coldplay, play something else”
        let gone: String? = if case .block(let name)? = MemoryCommand(part) { name } else { LocalHeuristicAgent.extractBanTarget(from: part) }
        if let gone, NamedMusic.isArtist(gone) || StyleBook.style(named: gone) != nil { return true }
        return isForPlayer(part) || HeartCommand(part) != nil || SettingCommand(part) != nil || SongQuestion(part) != nil
            || Track.isAskedFor(in: part) || Phrase.next.matches(plain) || Phrase.replay.matches(plain) || Phrase.previous.matches(plain)
    }

    private static func isOver(_ part: String) -> Bool {
        let plain = bare(part)
        return ["stop playing ", "quit playing ", "stop med at spille ", "stop med ", "stop "].contains { plain.hasPrefix($0) && Exclusion.songs.contains(String(plain.dropFirst($0.count))) }
    }

    private static func adds(_ part: String) -> Bool { part.range(of: #"^(?:add|queue|tilføj)\b"#, options: [.regularExpression, .caseInsensitive]) != nil }

    private static func starts(_ part: String) -> Bool {
        part.range(of: #"^(?:please |can you |now |lets |let's )*(?:play|put on|queue|add|give me|give us|find|more|something|some|tell me|show me|turn|make it|switch to|spil|sæt|mere|noget|find|giv|vis|skru)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

/// “Play these: Dreams, Yellow, Nightcall”, “after this play Dreams and then Yellow”:
/// songs by name, in that order.
struct SongList: Equatable {
    let names: [String]
    /// After the song that is on, instead of now.
    let isNext: Bool

    init?(_ utterance: String) {
        let text = utterance.trimmingCharacters(in: CharacterSet(charactersIn: " .!?").union(.newlines))
        guard let match = text.wholeMatch(of: /(?i)(?:(?:please|can you|could you|kan du),? )*(after this,?|afterwards,?|next,?|bagefter,?)? ?(?:and )?(play|queue|put on|add|line up|spil|sæt|afspil) ?(these(?: songs)?|the following|this list|in this order|først|first|disse|følgende)?:? ?(.+?)(?: (?:in that order|in this order|i den rækkefølge|på|please|tak))*/) else { return nil }
        let isListed = match.3 != nil
        var parts = String(match.4).split(separator: /(?i),?\s+(?:and then|then|followed by|og så|efterfulgt af|og derefter)\s+/).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:")) }
        // “Earth, Wind & Fire” is one band, unless someone says that it's a list.
        if isListed { parts = parts.flatMap { part in part.split(separator: /(?i),\s*|\s+and\s+|\s+og\s+/).map { $0.trimmingCharacters(in: .whitespaces) } } }
        parts.removeAll { $0.isEmpty }
        // “Something like it” is a wish, and every name has to be a name.
        guard (2...12).contains(parts.count), parts.allSatisfy({ part in
            let words = Direction.plain(part)
            return (1...9).contains(words.count) && !Self.wishes.contains(words[0]) && Direction.understand(part) == nil
        }), !NamedMusic.isKnownTitle(text) else { return nil } // “Now and Then by The Beatles” is one song.
        names = parts
        isNext = match.1 != nil || ["queue", "add", "line up"].contains(match.2.lowercased())
    }

    /// “Stick Waterloo at the end”: after everything that's lined up.
    static func last(in utterance: String) -> String? {
        let text = utterance.trimmingCharacters(in: CharacterSet(charactersIn: " .!?").union(.newlines))
        guard let match = text.wholeMatch(of: /(?i)(?:(?:please|can you|could you|kan du),? )*(?:put|stick|add|throw|chuck|slip|play|queue|læg|sæt|tilføj|spil|smid|gem) (?:the song |sangen )?(.+?) (?:(?:at|to) the (?:very )?(?:end|back|bottom)(?: of (?:the|my) (?:queue|list))?|last|til sidst|til slut|bagerst|sidst i køen)(?: please| tak)?/) else { return nil }
        let name = String(match.1).trimmingCharacters(in: CharacterSet(charactersIn: " \"“”")), words = Direction.plain(name)
        guard (1...9).contains(words.count), !wishes.contains(words[0]) || words.count > 1, Direction.understand(name) == nil,
              !NamedMusic.isKnownTitle(text) else { return nil } // “At Last”, “Save the Best for Last”
        return name
    }

    private static let wishes: Set<String> = ["something", "anything", "some", "more", "stop", "pause", "skip", "noget", "nogle", "mere", "turn", "switch", "go", "back", "play", "a", "the", "it", "this", "that"]
}

extension TrackLyrics {
    /// Where the chorus comes in next, or the first time when it won't come again:
    /// the lines that return most often, together.
    func chorus(after now: Double) -> Double? {
        let lines = syncedLines.map { Direction.plain($0.text).joined(separator: " ") }
        guard lines.count >= 8 else { return nil }
        /// How many lines in a row are the same from both places.
        func run(_ a: Int, _ b: Int) -> Int {
            var length = 0
            while length < 6, b + length < lines.count, a + length < b, lines[a + length] == lines[b + length], !lines[a + length].isEmpty { length += 1 }
            return length
        }
        var best: (score: Int, starts: [Int])?
        for first in lines.indices where !lines[first].isEmpty {
            let again = ((first + 1)..<lines.count).filter { lines[$0] == lines[first] }.map { ($0, run(first, $0)) }.filter { $0.1 >= 2 }
            let score = again.reduce(0) { $0 + $1.1 }
            if score > best?.score ?? 2 { best = (score, [first] + again.map(\.0)) }
        }
        guard let best else { return nil }
        let times = best.starts.map { syncedLines[$0].timeSeconds }
        return times.first { $0 > now + 4 } ?? times.first
    }

    /// The line that is being sung, or was a moment ago.
    func line(at now: Double) -> String? {
        syncedLines.last { $0.timeSeconds <= now && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }?.text
    }
}
