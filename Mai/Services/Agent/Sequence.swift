import Foundation

/// “Alternate between ABBA and Metallica”, “a track each from Blur and Oasis”.
struct TakingTurns: Equatable {
    let names: [String]
    /// “A mix of” and “versus” only say so between two artists.
    let isCertain: Bool

    init?(_ utterance: String) {
        let text = utterance.trimmingCharacters(in: CharacterSet(charactersIn: " .!?").union(.newlines))
        for (index, pattern) in Self.patterns.enumerated() {
            guard let match = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { continue }
            let found = (1..<match.numberOfRanges).compactMap { Range(match.range(at: $0), in: text).map { String(text[$0]).trimmingCharacters(in: CharacterSet(charactersIn: " ,\"“”")) } }
            guard found.count == 2, found.allSatisfy({ (1...5).contains(Direction.plain($0).count) }), found[0].caseInsensitiveCompare(found[1]) != .orderedSame else { continue }
            (names, isCertain) = (found, index < 5)
            return
        }
        return nil
    }

    private static let patterns: [NSRegularExpression] = {
        let ask = #"^(?:(?:please|can you|could you|kan du|play|put on|spil|sæt|do|just|bare) )*"#, and = #"(?:,? and|,? og|,| & ) ?"#, song = #"(?: (?:songs?|tracks?|tunes?|sange?|numre|nummer))?"#
        return [
            ask + #"(?:alternate|alternating|switch|switching|go back and forth|back and forth|swap|skift|skifte|skiftevis|veksl|veksle)(?: (?:a|one|en|et) (?:song|track|sang|nummer) each)? (?:between|from|with|mellem|fra) (.+?)"# + and + #"(.+?)"# + song + "$",
            ask + #"(?:a|one|en|et) (?:song|track|sang|nummer) (?:each |hver )?(?:from|by|of|af|fra|med) (.+?)"# + and + #"(?:then |so |så )?(?:(?:a|one|en|et) (?:(?:song|track|sang|nummer) )?(?:from|by|of|af|fra|med) )?(.+?)(?:,? (?:in turns?|taking turns|by turns|on repeat|and so on|på skift|og så videre))+$"#,
            ask + #"(?:a|one|en|et) (?:song|track|sang|nummer) each (?:from|by|of|af|fra|med) (.+?)"# + and + "(.+?)$",
            ask + #"(.+?)"# + and + #"(.+?)(?:,? (?:taking turns|in turns?|by turns|on turns?|back to back|på skift|skiftevis|hver anden gang))$"#,
            ask + #"(?:every other|hver anden) (?:song|track|one|sang)(?: (?:by|from|af|med))? (.+?)"# + and + #"(?:the (?:rest|others?) |resten )?(?:(?:by|from|af|med) )?(.+?)$"#,
            // These need both to be artists, or “a mix of pop and rock” would be two bands.
            ask + #"(?:a |an |en |et )?(?:mix|blend|mixture|battle|blanding|face ?off) (?:of|between|af|mellem|with) (.+?)"# + and + "(.+?)$",
            ask + #"(.+?) (?:versus|vs\.?|mod) (.+?)$"#,
            // “Something between Radiohead and Burial”
            ask + #"(?:(?:something|somewhere|anything|music|songs?|in|halfway|half way|noget|musik|et sted|midt|midtvejs|lige) )+(?:between|mellem|imellem) (.+?)"# + and + "(.+?)$"
        ].map { try! NSRegularExpression(pattern: $0, options: .caseInsensitive) }
    }()

    /// One of theirs, one of the others', and so on for as long as both have some.
    static func weave(_ sets: [[Track]]) -> [Track] {
        guard let shortest = sets.map(\.count).min() else { return [] }
        return (0..<shortest).flatMap { index in sets.map { $0[index] } }
    }
}

/// “Warm up with disco, then go full techno”, “take me from jazz to techno”, “start slow
/// and end in a party”: two kinds of music, one after the other.
struct TwoParts: Equatable {
    let first: String, second: String

    init?(_ utterance: String) {
        let text = Direction.plain(utterance).joined(separator: " ")
        for pattern in Self.patterns {
            guard let match = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), match.numberOfRanges == 3,
                  let a = Range(match.range(at: 1), in: text), let b = Range(match.range(at: 2), in: text) else { continue }
            let parts = [String(text[a]), String(text[b])]
            // Both have to be music. “From here to eternity” isn't.
            guard parts.allSatisfy({ Direction.understand($0).map { !$0.isEmpty && $0.exclusions.isEmpty } == true }), Direction.understand(parts[0])?.style != Direction.understand(parts[1])?.style || Direction.understand(parts[0])?.qualities != Direction.understand(parts[1])?.qualities else { continue }
            (first, second) = (parts[0], parts[1])
            return
        }
        return nil
    }

    private static let patterns: [NSRegularExpression] = {
        let ask = "^(?:(?:please|can you|could you|kan du|play|spil|lets|lad os) )*"
        let then = "(?: (?:and|then|og|så|but|men|before|inden))+ (?:(?:go|going|move|moving|switch|change|end|ending|end up|finish|finishing|build|building|build up|slide|slut|slutte|gå|skift|over|up|on|into|to|in|with|as|til|i|af|med|ud|slowly|gradually|langsomt|full|fully|all) )*"
        return [
            ask + "(?:start|start off|start out|begin|open|warm up|kick off|ease in|begynd|start ud|varm op)(?: (?:with|in|on|by|as|off|out|med))* (.+?)" + then + "(.+?)$",
            ask + "(?:take|bring|guide|walk|move|get|tag|før) (?:me|us|it|this|things|mig|os) (?:(?:slowly|gradually|gently|smoothly|langsomt) )?(?:from|fra) (.+?) (?:to|into|til) (.+?)(?: (?:without|uden|so|over|in|på|i) .+)?$",
            ask + "(?:go |gå )?(?:from|fra) (.+?) (?:to|into|til) (.+?)(?: (?:without|uden|over|slowly|gradually) .+)?$",
            ask + "(?:(?:give me|make me|i want|jeg vil have|lav) )?(?:a |an |en |et )?(?:set|mix|playlist|evening|hour|journey|something|music|musik|noget) (?:that |which |der |som )?(?:goes|going|moves|moving|travels|slides|builds|går|bevæger sig|glider) (?:(?:slowly|gradually|gently|langsomt) )?(?:from|fra) (.+?) (?:to|into|til) (.+?)$",
            ask + "(?:first |først )?(.+?) first(?: and)?(?: then) (.+?)$", ask + "først (.+?)(?: og)? så (.+?)$", ask + "(?:some )?(.+?) (?:now|nu) (?:and |then |og |så )+(.+?) (?:later|after that|afterwards|senere|bagefter)$"
        ].map { try! NSRegularExpression(pattern: $0) }
    }()
}

/// “One song from every decade since the sixties.”
struct Decades: Equatable {
    /// 1960, 1970 and so on.
    let years: [Int]

    init?(_ utterance: String, now: Date = Date()) {
        let text = Direction.plain(utterance).joined(separator: " ")
        guard let match = text.wholeMatch(of: Self.pattern) else { return nil }
        let start = match.output.1.flatMap { word -> Int? in
            if let index = ["fifties", "sixties", "seventies", "eighties", "nineties"].firstIndex(of: String(word)) { return 1950 + index * 10 }
            if let index = ["halvtredserne", "tresserne", "halvfjerdserne", "firserne", "halvfemserne"].firstIndex(of: String(word)) { return 1950 + index * 10 }
            guard let digits = Int(word.prefix { $0.isNumber }) else { return nil }
            return digits < 100 ? 1900 + digits : digits
        } ?? 1960
        guard (1950...2010).contains(start) else { return nil }
        years = Array(stride(from: start, through: Calendar.current.component(.year, from: now) / 10 * 10, by: 10))
    }

    nonisolated(unsafe) private static let pattern = /(?:play |give me |spil |giv mig |put on )*(?:(?:one|a|1|en|et) )?(?:song|track|hit|sang|nummer) (?:from |for |of |per |fra |pr )?(?:each |every |hvert |a )?(?:decade|årti)(?: (?:since|from|starting(?: in| with| from)?|beginning in|siden|fra|startende (?:i|med)) (?:the )?(\w+))?(?: (?:until|to|til|up to) .+)?/
    func list(for year: Int) -> String { Years.hits(of: year) }
}

/// “Something calm now, and in half an hour something for the party”, “switch to jazz in
/// ten minutes”: a wish for later.
struct Later: Equatable {
    /// What should start now, if anything.
    let now: String?
    let seconds: Double
    let wish: String

    init?(_ utterance: String) {
        let text = Direction.plain(utterance).joined(separator: " ")
        let time = #"((?:[\p{L}\d]+ ){1,4}?(?:seconds?|minutes?|mins?|hours?|minutter|minut|timer?|kvarter|hour and a half))"#
        for (pattern, order) in [
            (#"^(.+?) (?:and |then |but |og |så |men )+(?:in|after|om|efter) "# + time + #" (?:from now )?(?:(?:switch|change|go|move|play|put on|skift|spil|sæt)(?: over)? (?:to |til |på )?)?(.+)$"#, [1, 2, 3]),
            (#"^(?:in|after|om|efter) "# + time + #" (?:from now )?(?:(?:please|can you|could you|kan du|skal du|then) )*(?:switch|change|go|move|play|put on|skift|spil|spille|skifte)(?: over)? (?:to |til )?(.+)$"#, [0, 1, 2]),
            (#"^(?:(?:please|can you|could you|kan du) )*(?:switch|change|go|move|skift|skifte) (?:over )?(?:to |til )(.+?) (?:in|after|om|efter) "# + time + "$", [0, 2, 1]),
            (#"^(?:(?:please|can you|could you|kan du) )*(?:play|put on|spil|spille) (.+?) (?:in|om) "# + time + #"(?: from now| fra nu)?$"#, [0, 2, 1])
        ] {
            guard let regex = try? NSRegularExpression(pattern: pattern), let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { continue }
            func part(_ index: Int) -> String? { index == 0 ? nil : Range(match.range(at: index), in: text).map { String(text[$0]) } }
            guard let length = part(order[1]).flatMap(PlayerCommand.seconds), (20...21_600).contains(length), let wish = part(order[2]), Direction.gist(of: wish) != nil || Occasion(wish) != nil else { continue }
            // “Stop in ten minutes and in five …” isn't music.
            if let first = part(order[0]), PlayerCommand(first) != nil { continue }
            (now, seconds, self.wish) = (part(order[0]).map { $0.replacing(#/ (?:now|nu|first|først)$/#, with: "") }, length, wish)
            return
        }
        return nil
    }
}

/// “90s Danish pop, but nothing by Aqua”, “Shu-bi-dua men ikke Vuggevise”.
struct Except: Equatable {
    let wish: String
    /// The artist or the song that stays out.
    let left: String

    init?(_ utterance: String) {
        let text = utterance.trimmingCharacters(in: CharacterSet(charactersIn: " .!?").union(.newlines))
        guard let match = text.wholeMatch(of: /(?i)(.{3,}?),? (?:(?:but|just|only|men|bare|and|og) (?:please )?(?:nothing (?:by|from)|not(?: anything by| the song)?|no|never|without|skip|ikke(?: noget (?:af|med))?|intet (?:af|med)|ingen|uden|drop)|except(?: for)?|other than|apart from|anything but|undtagen|bortset fra|without(?: any)?|uden) (.{2,40})/) else { return nil }
        let wanted = String(match.1), left = String(match.2).replacing(#/(?i)^(?:any|the song|songs by|anything by|noget af|sangen|sange af) /#, with: "")
        // “Music without singing for homework” is a kind of music as a whole.
        guard Direction.understand(text) == nil else { return nil }
        // “But not too slow” describes. Only a name can be left out.
        let describes = Direction.understand(left) != nil || Direction.understand("no " + left) != nil
        guard !describes || Direction.understand(wanted) == nil && Direction.gist(of: wanted) == nil, (1...6).contains(Direction.plain(left).count), PlayerCommand(wanted) == nil else { return nil }
        (wish, self.left) = (wanted, left)
    }
}

/// “Musical chairs”, “let's play freeze dance”: the music stops when nobody expects it.
enum PartyGame: String, Equatable {
    case chairs, freeze

    init?(_ utterance: String) {
        let text = Direction.plain(utterance).joined(separator: " ")
        if Self.chairsAsked.matches(text) { self = .chairs } else if Self.freezeAsked.matches(text) { self = .freeze } else { return nil }
    }

    private static let start = "(?:(?:lets|let us|can we|we want to|we are going to|were going to|start|play|do|lad os|vi vil|skal vi|spil|lege?|start) )*(?:play |do |lege |a game of )?"
    private static let more = "(?: (?:game|with .+|for .+|stop when .+|music|and .+|leg|med .+|til .+|musik))*"
    private static let chairsAsked = Phrase(start + "(?:musical chairs|stole ?dans|stole ?leg)" + more)
    private static let freezeAsked = Phrase(start + "(?:freeze dance|dance freeze|musical statues|statue dance|red light green light|stop ?dans|musik ?stop|frys ?dans)" + more)
    static let over = Phrase("(?:stop|end|quit|finish|cancel|slut|stop med|afslut) (?:the |this |playing |with )*(?:game|musical chairs|freeze dance|legen|stoledans|stopdans)|(?:the )?game(?: is|s)? over|legen er slut|(?:we |i )(?:have a winner|won)|vi har en vinder")

    /// Long enough to forget about it.
    var untilStop: ClosedRange<Double> { self == .chairs ? 12...34 : 9...26 }
    /// Time to sit down and take a chair away, or to stand still.
    var silence: Double { self == .chairs ? 11 : 5 }
    var line: String {
        self == .chairs ? "Walk around the chairs. When I stop, sit down. Say “game over” when someone has won." : "Dance until I stop, then freeze. Say “game over” when you’ve had enough."
    }
}
