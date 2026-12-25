import Foundation
import FoundationModels

/// What an agent can do with the music. There are few tools, and each does the whole job: the model says
/// what, how much and where, in the listener's own words, and the app finds the songs, counts and checks them.
/// What to do, and how often, is up to the model.
enum QueueTool: Equatable, Sendable {
    enum Place: Equatable, Sendable {
        /// Instead of everything that plays and waits.
        case now
        /// Instead of everything that waits. The song that's on may finish.
        case instead
        case end, next, spread
        /// In front of the song at this position.
        case before(Int)
        /// Where an order goes on once its first songs are in.
        case behind(String)
    }
    /// “Same” is more of what's on.
    case add(String, howMuch: String, Place)
    case play(String, howMuch: String)
    case remove([Int])
    /// A small model fills in a place even when nobody named one.
    func placed(as said: String) -> QueueTool {
        guard case .add(let what, let howMuch, let place) = self else { return self }
        let text = Direction.plain(said).joined(separator: " ")
        let pattern = switch place {
        case .spread: #"\b(?:between|mix|spread|sprinkle|throw|every|among|imellem|mellem|bland|blandt|hver|ind)\b"#
        case .next: #"\b(?:next|after this|first|now|right away|straight|næste|efter|først|nu|lige)\b"#
        case .before: #"\b(?:before|front|ahead|between|før|inden|foran|\d+)\b"#
        default: ""
        }
        // “At the end” is the end, whatever number comes with it.
        let isSaid = !pattern.isEmpty && text.range(of: pattern, options: .regularExpression) != nil && text.range(of: #"\b(?:at the end|the end|til sidst|bagerst)$"#, options: .regularExpression) == nil
        return .add(what.replacing(#/^(?i)(?:occasion|style|mood|artist|decade|song): ?/#, with: ""), howMuch: howMuch, isSaid ? place : .end)
    }

    /// Exactly these, in this order, from a model that knows enough music to choose them itself.
    case put([Pick], Place)
    /// Anything the player understands: “stop in half an hour”, “shuffle the queue”.
    case player(String)
    /// Only the connected DJ can request these.
    case action(DJAction, String)

    /// “Make the queue longer”, “20 more songs”, and nothing else in it.
    static func onlyWantsMore(_ said: String) -> Bool {
        let small: Set<String> = ["please", "can", "could", "you", "we", "i", "the", "my", "our", "this", "it", "a", "an", "to", "in", "for", "and", "of", "these", "need", "want", "give", "me", "us", "get", "make", "put", "some", "bit", "lot", "up", "is", "too", "way", "just",
                                  "kan", "du", "vi", "jeg", "den", "det", "i", "til", "en", "et", "og", "lidt", "gør", "giv", "mig", "os", "hour", "hours", "minutes", "time", "timer", "minutter", "tak", "tilføj", "queue", "playlist", "list", "køen", "playlisten", "songs", "song", "music", "tracks", "sange", "musik", "numre"]
        let wanting: Set<String> = ["more", "longer", "extend", "expand", "add", "fill", "double", "another", "extra", "short", "mere", "flere", "længere", "forlæng", "udvid", "fyld", "fordobl", "ekstra", "kort"]
        let words = Direction.plain(said)
        return !wanting.isDisjoint(with: words) && words.allSatisfy { small.contains($0) || wanting.contains($0) || PlayerCommand.number($0) != nil }
    }

    /// “The first two”, “everything after Rasputin”: where they are, not what they're called.
    static func pointsAtPlaces(_ said: String) -> Bool {
        Direction.plain(said).joined(separator: " ").range(of: #"\b(?:first|last|next|after|before|except|but|keep|only|rest|everything|all|half|første|sidste|næste|efter|før|undtagen|behold|kun|resten|alt(?! for)|alle|halvdelen)\b"#, options: .regularExpression) != nil
    }

    /// “Take Chic out”, “too much Donna Summer”, about somebody who is in the queue.
    static func wantsLess(_ said: String, of queue: [Track]) -> Bool {
        Direction.plain(said).joined(separator: " ").range(of: #"\b(?:out|too much|too many|less|fewer|enough|rid of|remove|drop|kick|throw|swap|replace|ud|væk|fjern|for meget|for mange|mindre|færre|smid|byt|erstat)\b"#, options: .regularExpression) != nil
            && !named(in: said, among: queue).isEmpty
    }

    static func swaps(_ said: String) -> Bool { Direction.plain(said).contains { ["swap", "replace", "exchange", "instead", "byt", "erstat", "udskift"].contains($0) } }

    /// The places somebody named in so many words, from 1. Counting is where a small model slips.
    static func places(in said: String, among queue: [Track]) -> [Int]? {
        guard !queue.isEmpty else { return nil }
        let words = Direction.plain(said), text = words.joined(separator: " "), all = Array(1...queue.count)
        let keeps = text.range(of: #"\b(?:keep|except|but|only|rest|behold|undtagen|kun|resten)\b"#, options: .regularExpression) != nil
        for (index, word) in words.enumerated() where index + 1 < words.count && ["first", "last", "next", "første", "sidste", "næste", "final"].contains(word) {
            let next = words[index + 1]
            guard let count = PlayerCommand.number(next) ?? (["one", "song", "track", "sang", "nummer"].contains(next) ? 1 : nil), (1...queue.count).contains(count) else { continue }
            let these = ["last", "sidste", "final"].contains(word) ? Array(all.suffix(count)) : Array(all.prefix(count))
            return keeps ? all.filter { !these.contains($0) } : these
        }
        guard !keeps, let after = text.firstMatch(of: /\b(?:after|efter) (.+)$/), let place = queue.lastIndex(where: { song in
            let name = " " + SongTitle.fold(String(after.1)) + " "
            return name.contains(" " + SongTitle(song.title).base + " ") || SongTitle.credits(song.artist).contains { name.contains(" " + $0 + " ") }
        }) else { return nil }
        return Array(all.dropFirst(place + 1))
    }

    /// “Take Chic out”, “there's too much Donna Summer in there”: their songs, or the one with that title.
    static func named(in said: String, among queue: [Track]) -> [Track] {
        guard !pointsAtPlaces(said) else { return [] }
        let text = " " + SongTitle.fold(said) + " "
        // “Replace Bad Girls with something by Donna Summer” takes one song out, not all of hers.
        let songs = queue.filter { let title = SongTitle($0.title).base; return title.count > 3 && text.contains(" " + title + " ") }
        if !songs.isEmpty { return songs }
        let leaving = leaving(in: said)
        return queue.filter { song in SongTitle.credits(song.artist).contains { $0.count > 2 && leaving.contains(" " + $0 + " ") } }
    }

    /// The part of a sentence that says what goes. What comes in for it stands behind a “with” or, in a swap, a “for” or a “med”.
    private static func leaving(in said: String) -> String {
        ([" with "] + (swaps(said) ? [" for ", " med "] : [])).reduce(" " + SongTitle.fold(said) + " ") { $0.components(separatedBy: $1)[0] + " " }
    }

    /// “Take Chic out” is about all of theirs. “Swap Le Freak for something by Chic” isn't.
    static func artist(leavingIn said: String, with gone: [Track]) -> String? {
        let leaving = leaving(in: said)
        guard let artist = gone.first?.leadArtist, gone.allSatisfy({ $0.leadArtist == artist && !leaving.contains(" " + SongTitle($0.title).base + " ") }), leaving.contains(" " + SongTitle.fold(artist) + " ") else { return nil }
        return artist
    }

    enum Pick: Equatable, Sendable {
        case known(Track)
        case named(title: String, artist: String?)

        /// “Dancing Queen by ABBA”
        init?(_ words: String) {
            let parts = words.trimmingCharacters(in: CharacterSet(charactersIn: " “”\"").union(.newlines)).replacing(#/ [–—-] /#, with: " by ").components(separatedBy: " by ").filter { !$0.isEmpty }
            guard let first = parts.first, words.count < 160 else { return nil }
            // “Stand by Me by Ben E. King”
            self = parts.count == 1 ? .named(title: first, artist: nil) : .named(title: parts.dropLast().joined(separator: " by "), artist: parts[parts.count - 1])
        }
    }

    /// Whether it's about the queue as a whole, or about how much music there should be. That's all the app
    /// decides. What exactly they want is for the model to work out.
    static func concerns(_ said: String) -> Bool {
        let text = Direction.plain(said).joined(separator: " ")
        guard HeartCommand(said) == nil, text.range(of: #"\b(?:called|named|hedder|kaldet|liked|favou?rites|favoritter|library)\b"#, options: .regularExpression) == nil else { return false }
        // “One more song” before bed is the end of it.
        if text.range(of: #"^(?:just |only |bare |kun )?(?:one|1|another|en|et|endnu en) (?:more |last |sidste )?(?:song|track|tune|sang|nummer)(?: more| mere| til)?$"#, options: .regularExpression) != nil { return false }
        if text.range(of: about, options: .regularExpression) != nil { return true }
        // “Add September by Earth, Wind & Fire” never means to stop what's on.
        if text.range(of: #"^(?:(?:please|can you|could you|will you|kan du|and|also|og|nu|now) )*(?:add|tilføj) (?!(?:this|it|that|den|det|denne)\b)"#, options: .regularExpression) != nil { return true }
        // “A party until 2”, “fifty songs for a birthday”, but not “jazz for 20 minutes”.
        switch Amount("", said: said) {
        case .songs(let count): return count > 8
        case .seconds(let length): return length >= 2700 && text.range(of: events, options: .regularExpression) != nil
        case .until: return text.range(of: events, options: .regularExpression) != nil
        case .times, nil: return false
        }
    }
    private static let about = #"\b(?:queue|play ?lists?|play ?liste[nr]?|spille ?liste[nr]?|køen|line ?up|mix ?tape"#
        + #"|(?:more|extra|additional|flere|mere) (?:songs?|music|tracks?|tunes?|bangers|of (?:this|these|the same)|sange|musik|numre|af (?:det|de))|(?:songs|sange|numre) (?:more|mere|til)"#
        + #"|(?:longer|længere|extend|expand|lengthen|forlæng|udvid|fordobl|twice as|dobbelt så|keep going until|run(?:s)? out|løber tør|enough (?:music|songs)|nok (?:musik|sange))"#
        + #"|(?:fill|top|fyld) (?:it |den |det )?(?:up|op)|(?:double|triple|stretch) (?:it|this|the)|(?:add|tilføj|throw in|mix in|smid) (?:some|a few|a couple|a bit|more|another|an|\d+|one|two|three|four|five|six|seven|eight|nine|ten|fifteen|twenty|thirty|forty|fifty|noget|nogle|lidt|et par|flere|endnu|en|to|tre|fire|fem|ti|tyve)"#
        + #"|(?:make|get|gør|lav) (?:it|this|that|den|det) (?:last )?(?:\w+ ){1,3}(?:hours?|minutes?|timer?|minutter|songs|sange|numre)|(?:it|den|det) (?:should|has to|needs to|must|skal) (?:be|last|run|vare|være)|(?:in all|altogether|in total|i alt)"#
        + #"|(?:songs|tracks|tunes|sange|numre)\b.*\b(?:next|after this|bagefter|som de næste)|(?:only )?keep (?:only )?the (?:first|last)|(?:the|de) (?:first|last|første|sidste) (?:two|three|four|five|six|seven|\d+|to|tre|fire|fem)|(?:swap|replace|byt|erstat) .+)\b|^(?:more|mere|flere)$"#
    private static let events = #"\b(?:party|parties|wedding|reception|birthday|event|gathering|celebration|bbq|barbecue|dinner|confirmation|graduation|bar|road ?trip|drive|driving|trip|fest|festen|bryllup|bryllupsfest|fødselsdag|konfirmation|middag|reception|køretur|firmafest|sommerfest|julefrokost)\b"#

    static func isSame(_ what: String) -> Bool {
        let words = Set(what.lowercased().split { !$0.isLetter }.map(String.init))
        return words.isEmpty || words.isSubset(of: ["same", "more", "of", "the", "like", "this", "these", "it", "music", "songs", "queue", "similar", "mere", "samme", "det", "af", "flere", "sange", "musik", "current", "as", "playlist", "køen"])
    }
}

/// Apple's model on this phone, with the queue in its hands.
struct QueueAgent: Sendable {
    /// Does it, and says how the queue looks now.
    typealias Hands = @MainActor @Sendable (QueueTool) async throws -> String
    typealias Work = @Sendable (_ said: String, _ scene: String, _ hands: @escaping Hands) async throws -> Void

    static let rules = """
    You are Juju, the DJ in a music app. Do what the listener asks with the tools. Most wishes take one tool, a swap takes two. When it's done, answer “done”.
    """

    /// `scene` says what plays and what waits. The words at the end are the listener's.
    @Sendable static func work(on said: String, scene: String, hands: @escaping Hands) async throws {
        let session = LanguageModelSession(tools: [Add(hands: hands), Play(hands: hands), Remove(hands: hands), Run(hands: hands)], instructions: rules)
        _ = try await session.respond(to: "\(scene)\n\nListener: \(said)", options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 300))
    }

    @Generable
    fileprivate enum Spot: String { case end, next, spread, before }

    fileprivate struct Add: Tool {
        let hands: Hands
        let name = "add_songs"
        let description = "Finds songs and puts them into the queue, as many as you say. What plays and waits stays."

        @Generable
        struct Arguments {
            @Guide(description: "What to add, in the listener's words: a style, an artist, a mood, a decade, an occasion, or a song by name. “same” for more like the queue")
            var what: String
            @Guide(description: "Copy the words that say how many songs, how long, or until when. Empty when they didn't say")
            var howMuch: String
            @Guide(description: "Where they go: at the end, next, spread between the others, or before one of them. The end, unless they say otherwise")
            var place: Spot
            @Guide(description: "Only with “before”: the position of the song they go in front of")
            var position: Int?
        }

        func call(arguments: Arguments) async throws -> String {
            let place: QueueTool.Place = switch arguments.place {
            case .end: .end
            case .next: .next
            case .spread: .spread
            case .before: arguments.position.map { .before($0) } ?? .end
            }
            return try await hands(.add(arguments.what, howMuch: arguments.howMuch, place))
        }
    }

    fileprivate struct Play: Tool {
        let hands: Hands
        let name = "play_something_else"
        let description = "Stops the song that plays, empties the queue and starts other music. Only when they want something else now."

        @Generable
        struct Arguments {
            @Guide(description: "What to play, in the listener's words: a style, an artist, a mood, a decade, an occasion, or a song by name")
            var what: String
            @Guide(description: "Copy the words that say how many songs, how long, or until when. Empty when they didn't say")
            var howMuch: String
        }

        func call(arguments: Arguments) async throws -> String { try await hands(.play(arguments.what, howMuch: arguments.howMuch)) }
    }

    fileprivate struct Remove: Tool {
        let hands: Hands
        let name = "remove_songs"
        let description = "Takes songs out of the queue."

        @Generable
        struct Arguments {
            @Guide(description: "Their positions in the queue, from the list")
            var positions: [Int]
        }

        func call(arguments: Arguments) async throws -> String { try await hands(.remove(arguments.positions)) }
    }

    fileprivate struct Run: Tool {
        let hands: Hands
        let name = "player"
        let description = "Everything else a player does: pause, skip, volume, repeat, shuffle, stop at a time."

        @Generable
        struct Arguments {
            @Guide(description: "What to do, in a few plain words")
            var command: String
        }

        func call(arguments: Arguments) async throws -> String { try await hands(.player(arguments.command)) }
    }
}
