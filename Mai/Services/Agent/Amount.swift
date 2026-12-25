import Foundation

/// “Another hour”, “until 2”, “about fifty songs”, “hele aftenen”: how much music somebody wants.
enum Amount: Equatable, Sendable {
    case songs(Int)
    case seconds(Double)
    case until(TimedRequest.End)
    /// “Twice as much”
    case times(Int)

    /// `words` is what a model copied out of `said`. It likes to take a number from somewhere else,
    /// so only what the listener said counts, unless the model may do the sums.
    init?(_ words: String, said: String, trusted: Bool = false) {
        let spoken = Direction.plain(said), copied = Direction.plain(words)
        let whole = Self.read(spoken, isAlone: false)
        if copied.count == 1, Self.isInName(copied[0], in: spoken) { return nil }
        // “5” out of “it takes five hours” isn't five songs.
        if copied.count == 1, PlayerCommand.number(copied[0]) != nil, let whole { self = whole; return }
        if let amount = Self.read(copied, isAlone: true), trusted || amount.isSaid(in: spoken) { self = amount; return }
        guard let whole else { return nil }
        self = whole
    }

    /// “20 more” comes on top of what's there. “Make it 3 hours” is all of it together.
    static func isMore(_ said: String) -> Bool {
        let words = Direction.plain(said)
        return !Set(words).isDisjoint(with: ["more", "another", "extra", "additional", "add", "further", "longer", "extend", "mere", "endnu", "ekstra", "yderligere", "tilføj", "forlæng", "flere"]) && !words.contains("long") && !words.contains("altogether")
            || words.last == "til"
    }

    /// What's left of the sentence without the amount: “a playlist for a party tonight”.
    static func cut(from said: String) -> String {
        let number = "(?:\\d{1,3}(?:[-–]\\d{1,3})?|an?|another|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|fifteen|twenty|thirty|forty|fifty|sixty|eighty|a hundred|half an?|en halv|en|to|tre|fire|fem|seks|syv|otte|ni|ti|femten|tyve|tredive|fyrre|halvtreds|hundrede)"
        // “50 Cent” isn't fifty of something.
        guard !isName(said) else { return said }
        var text = said
        for pattern in ["(?:,? ?(?:for|of|about|around|roughly|at least|lasting|that lasts|på|i|med|cirka|ca\\.?|omkring|mindst|der varer|som varer) )*\\b(?:\\d{3,5} seconds?|\(number)[ -](?:and a half )?(?:hours?|minutes?|mins?|timers?|time|minutters?))(?: (?:long|lang|in all|in total|i alt))?(?: (?:of|med)\\b)?",
                        "\\b\(number) (?=(?:\\p{L}+ ){0,3}(?:songs?|tracks?|tunes?|bangers|\\p{L}*sange|numre)\\b)",
                        ",? ?(?:for|to|til|i) (?:the )?(?:whole|entire|full|all|rest of the|hele|resten af) (?:the )?(?:night|evening|day|party|afternoon|aftenen|natten|dagen|festen)", "(?<=\\ba |\\ben )(?:really |very )?(?:long|big|huge|lang|stor) (?=playlist|mix|playliste|spilleliste)",
                        ",? ?(?:until|till|indtil|til kl(?:okken|\\.)?) [\\d:.]+ ?(?:am|pm)?|,? ?(?:until|till|indtil|til klokken) \(number)"] {
            text = text.replacingOccurrences(of: pattern, with: pattern.hasPrefix(",") || pattern.hasPrefix("(?:,") ? " " : "", options: [.regularExpression, .caseInsensitive])
        }
        return text.split(separator: " ").joined(separator: " ").replacingOccurrences(of: " ,", with: ",").trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:!?"))
    }

    /// Whom or what “some more of ABBA” and “3 songs by 50 Cent” are about.
    static func subject(of value: String) -> String {
        var name = cut(from: value)[...]
        while !isName(String(name)), let word = name.prefixMatch(of: #/(?i)(?:some|more|another|extra|of|by|songs?|sange|af|med|tilføj|\d+) /#) { name = name[word.range.upperBound...] }
        return String(name)
    }

    /// “7 Years”, “twenty one pilots songs”. “One more song” and “two hours” are none, whoever has called a song that.
    private static func isName(_ words: String) -> Bool {
        let name = words.replacing(#/(?i) (?:songs?|tracks?|music|sange|musik|numre)$/#, with: "")
        guard name.contains(" "), !QueueTool.onlyWantsMore(name), PlayerCommand.seconds(name) == nil else { return false }
        return NamedMusic.isArtist(name) || NamedMusic.isKnownTitle("play " + name)
    }

    /// The “5” out of “add 5 Seconds of Summer”
    private static func isInName(_ number: String, in words: [String]) -> Bool {
        words.indices.contains { start in
            words[start] == number && (start + 2..<start + 6).contains { end in
                let name = words[start..<min(end, words.count)].joined(separator: " ")
                return name.contains(" ") && !QueueTool.onlyWantsMore(name) && NamedMusic.isArtist(name)
            }
        }
    }

    // MARK: - Reading

    /// Alone, a bare number is a number of songs. In a whole sentence it could be anything.
    private static func read(_ words: [String], isAlone: Bool) -> Amount? {
        // “Two more hours” is two hours.
        let words = words.enumerated().filter { !(["more", "extra", "additional", "whole", "full", "good", "ekstra", "hele"].contains($1) && $0 + 1 < words.count && ["hours", "hour", "minutes", "timer", "time", "minutter"].contains(words[$0 + 1])) }.map(\.element)
        let text = words.joined(separator: " ")
        if text.range(of: #"\b(?:double|twice|dobbelt|fordobl)\b"#, options: .regularExpression) != nil { return .times(2) }
        if text.range(of: #"\b(?:triple|three times|tre gange)\b"#, options: .regularExpression) != nil { return .times(3) }
        if let start = words.firstIndex(where: { ["until", "till", "til", "indtil"].contains($0) }) {
            // “Til 2” on its own is a time, too.
            var rest = words[start...].joined(separator: " ")
            if isAlone, words[start] == "til", words.count == start + 2, PlayerCommand.number(words[start + 1]) != nil { rest = "until " + words[start + 1] }
            if case .clock(let hour, let minute, let isExact)? = TimedRequest("music " + rest)?.end { return .until(.clock(hour: hour, minute: minute, isExact: isExact)) }
        }
        if let songs = count(in: words, isAlone: isAlone) { return .songs(songs) }
        for start in words.indices {
            for end in stride(from: min(words.count, start + 7), to: start + 1, by: -1) {
                guard let seconds = PlayerCommand.seconds(words[start..<end].joined(separator: " ")), seconds >= 300 else { continue }
                return .seconds(min(seconds, longest))
            }
        }
        for (pattern, hours) in stretches where text.range(of: "\\b(?:\(pattern))\\b", options: .regularExpression) != nil { return .seconds(hours * 3600) }
        if isAlone, text.range(of: #"\b(?:lots?|loads|plenty|tons|masser|masse)\b"#, options: .regularExpression) != nil { return .songs(30) }
        return nil
    }

    /// “50 songs”, “thirty rock songs”, “twenty five more”, but never “80s songs” or “top 40”.
    private static func count(in words: [String], isAlone: Bool) -> Int? {
        for index in words.indices {
            var value = (PlayerCommand.numbers[words[index]] ?? round[words[index]]).map(Int.init) ?? Int(words[index]), next = index + 1
            if next < words.count, let both = PlayerCommand.numbers[words[index] + " " + words[next]].map(Int.init) { (value, next) = (both, next + 1) }
            guard let value, (1...200).contains(value), index == 0 || !["top", "the", "my", "from", "in", "fra", "blink", "sum"].contains(words[index - 1]) else { continue }
            if isAlone, next == words.count || words[next...].allSatisfy(["more", "extra", "mere", "til", "in", "all", "total", "of", "them", "these", "ialt", "i", "alt", "or", "so"].contains) { return value }
            // “A few slow songs” may have a word or two in between, “a party with lots of songs” is no one song.
            let noun = words[next...].prefix(4).firstIndex { nouns.contains($0) || $0.hasSuffix("sange") }
            guard let noun, value > 1 || noun == next, !words[next..<noun].contains(where: { ["for", "and", "hours", "hour", "minutes", "timer", "people", "years", "year", "to", "og"].contains($0) }) else { continue }
            // “Twenty One Pilots songs” are by a band. “3 songs” aren't, though there's one called 3.
            guard value == 1 || noun == next || !NamedMusic.isArtist(words[index..<noun].joined(separator: " ")) else { continue }
            return value
        }
        return nil
    }

    private static let round = ["hundred": 100.0, "hundrede": 100, "dozen": 12]
    private static let nouns: Set<String> = ["song", "songs", "track", "tracks", "tune", "tunes", "bangers", "numbers", "sang", "sange", "nummer", "numre"]
    /// Nobody plans further ahead than this.
    static let longest = 9.0 * 3600
    private static let stretches: [(pattern: String, hours: Double)] = [
        ("(?:long|longer|big|huge|massive|lang|stor|kæmpe) (?:play ?list|mix|queue|set|list|playliste|spilleliste|kø)", 3),
        ("(?:whole|entire|full|all|rest of the) (?:the )?night(?: long)?|(?:hele|resten af) natten", 6),
        ("(?:whole|entire|full|all|rest of the) (?:the )?(?:evening|party|event|wedding|reception)|(?:hele|resten af) (?:aftenen|festen|brylluppet|receptionen)", 5),
        ("(?:whole|entire|full|all|rest of the) (?:the )?(?:day|shift)(?: long)?|(?:hele|resten af) (?:dagen|vagten)", 8),
        ("(?:whole|entire|full|all|rest of the) (?:the )?(?:afternoon|morning|drive|trip|way|dinner)|(?:hele|resten af) (?:eftermiddagen|formiddagen|køreturen|turen|vejen|middagen)", 4)
    ]

    /// Whether these numbers were in the listener's own words.
    private func isSaid(in words: [String]) -> Bool {
        func has(_ values: [Double]) -> Bool {
            words.indices.contains { index in
                guard let value = Double(words[index]) ?? PlayerCommand.numbers[words[index]] ?? Self.round[words[index]] else { return false }
                let both = index + 1 < words.count ? PlayerCommand.numbers[words[index] + " " + words[index + 1]] : nil
                return values.contains(value) || both.map(values.contains) == true
            }
        }
        switch self {
        case .songs(30) where !has([30]): return Self.read(words, isAlone: true) == self
        case .songs(let count): return has([Double(count)])
        case .seconds: return Self.read(words, isAlone: false) == self || Self.lengths(in: words).contains(self)
        case .until(.clock(let hour, _, _)): return has([Double(hour), Double(hour + 1), Double(hour > 12 ? hour - 12 : hour)]) || !Set(words).isDisjoint(with: ["midnight", "midnat", "noon", "midday"])
        case .until, .times: return true
        }
    }

    private static func lengths(in words: [String]) -> [Amount] {
        words.indices.flatMap { start in
            (start + 1..<min(words.count, start + 7) + 1).compactMap { end in PlayerCommand.seconds(words[start..<end].joined(separator: " ")).map { .seconds($0) } }
        }
    }
}

/// One order of an agent's while it's being filled: what, and how much of it is still to come.
struct SetOrder: Equatable, Sendable {
    /// Songs whose length nobody knows count as this long.
    static let usual = 215.0

    let what: String
    let amount: Amount?
    var place: QueueTool.Place = .end
    /// How often it has been looked for.
    var round = 0
    /// How many other lists for the same occasion have been opened.
    var lists = 0
    /// Nobody has more of exactly this.
    var isDry = false
    /// The songs it comes instead of. They stay until there are others.
    var instead: [Track] = []
    private var songs: Int?
    private var seconds = 0.0

    /// `waiting` is what the queue holds already, when the amount is meant for all of it.
    init(_ what: String, _ amount: Amount?, place: QueueTool.Place = .end, onTopOf waiting: [Track]? = nil, rest: Double = 0, isSong: Bool = false, now: Date = .now) {
        (self.what, self.amount, self.place) = (what, amount, place)
        let there = waiting.map(Self.length) ?? 0
        switch amount {
        case _ where isSong: songs = 1
        case .songs(let count)?: songs = max(0, count - (waiting?.count ?? 0))
        case .seconds(let length)?: seconds = length - there - (waiting == nil ? 0 : rest)
        case .until(let end)?: seconds = min(Amount.longest, TimedRequest(end: end).date(after: now).timeIntervalSince(now)) - Self.length(of: waiting ?? []) - rest
        case .times(let times)?: songs = max(0, (waiting?.count ?? 0) * (times - 1))
        case nil: songs = QueueTool.isSame(what) ? 12 : 8
        }
    }

    static func length(of songs: [Track]) -> Double { songs.reduce(0) { $0 + ($1.durationSeconds ?? usual) + TimedSet.gap } }

    /// How many songs are still missing, about. Half a song either way is close enough.
    var missing: Int { songs ?? max(0, Int((seconds / Self.usual).rounded())) }

    /// Takes as many as are missing.
    mutating func take(_ found: [Track]) -> [Track] {
        var taken: [Track] = []
        for song in found {
            guard missing > 0 else { break }
            taken.append(song)
            if let songs { self.songs = songs - 1 } else { seconds -= (song.durationSeconds ?? Self.usual) + TimedSet.gap }
        }
        return taken
    }
}
