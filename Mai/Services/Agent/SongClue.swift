import Foundation

/// A song someone remembers but can't name: a line from it, or where they know
/// it from. Catalogue searches are good at both once the small talk is gone.
struct SongClue: Equatable {
    enum Kind: Equatable {
        /// “The one that goes hello from the other side”
        case lyrics
        /// “That Kate Bush song from Stranger Things”
        case description(artist: String?)
    }

    let kind: Kind
    /// What to search for.
    let words: String
    /// “What’s that song…” asks for a name. “Play the one…” asks for the song.
    let isQuestion: Bool

    init(line: String, play: Bool) { (kind, words, isQuestion) = (.lyrics, line, !play) }

    init?(_ utterance: String) {
        let text = utterance.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”?!.…").union(.newlines))
        isQuestion = text.firstMatch(of: /(?i)^(?:(?:hey |ok(?:ay)? )?mai,? )?(?:please |can you |could you |kan du )*(?:play|put on|queue|spil|afspil|sæt|i want to hear|let me hear)\b/) == nil

        for pattern in Self.lyrics {
            guard var line = text.captures(pattern, trimming: " ,\"“”")?.first ?? nil else { continue }
            line = line.replacing(#/(?i)[,.]? (?:what(?:s| is|’s|'s)? (?:it|that|the song|this)(?: called| song)?(?: is it)?|what song is (?:it|that)|who is it|hvad hedder den|hvad er det)$/#, with: "")
            let plain = Direction.plain(line)
            // “A song that goes well with rain” isn't a quote, and neither is one word.
            guard plain.count >= 3 || (plain.count == 2 && plain[0] == plain[1]), !Self.goesWhere.contains(plain[0]) || plain.count > 6 && !Self.goesWith.contains(plain[0]) else { return nil }
            kind = .lyrics
            words = line
            return
        }
        for (pattern, search) in Self.descriptions {
            guard let parts = text.captures(pattern, trimming: " ,\"“”"), let subject = parts.last ?? nil else { continue }
            let who = parts.count > 1 ? parts[0].map(Self.withoutAdjectives) : nil
            // “The song from last night” and “from the eighties” mean something else.
            guard Direction.understand(subject) == nil, Direction.understand("music from " + subject) == nil, !["order", "a row", "rækkefølge"].contains(subject.lowercased()),
                  Set(Direction.plain(subject)).isDisjoint(with: Self.pointsBack) else { return nil }
            let artist = who.flatMap { $0.isEmpty ? nil : $0 }
            kind = .description(artist: artist)
            words = search(artist, subject)
            return
        }
        return nil
    }

    /// Lines that nearly everybody hears wrong, and what's sung.
    var misheard: (sung: String, title: String, artist: String)? {
        let line = Direction.plain(words).joined(separator: " ")
        return Self.mondegreens.first { line.contains($0.heard) }.map { ($0.sung, $0.title, $0.artist) }
    }
    private static let mondegreens: [(heard: String, sung: String, title: String, artist: String)] = [
        ("kiss this guy", "kiss the sky", "Purple Haze", "Jimi Hendrix"), ("bathroom on the right", "a bad moon on the rise", "Bad Moon Rising", "Creedence Clearwater Revival"),
        ("tony danza", "tiny dancer", "Tiny Dancer", "Elton John"), ("starbucks lovers", "a long list of ex-lovers", "Blank Space", "Taylor Swift"),
        ("made of cheese", "made of this", "Sweet Dreams", "Eurythmics"), ("up like a douche", "up like a deuce", "Blinded by the Light", "Manfred Mann's Earth Band"),
        ("secret asian man", "secret agent man", "Secret Agent Man", "Johnny Rivers"), ("girl with colitis", "the girl with kaleidoscope eyes", "Lucy in the Sky with Diamonds", "The Beatles"),
        ("lorraine is gone", "the rain is gone", "I Can See Clearly Now", "Johnny Nash"), ("jason waterfalls", "chasing waterfalls", "Waterfalls", "TLC"),
        ("jed had a light on", "big old jet airliner", "Jet Airliner", "Steve Miller Band"), ("if were naked or not", "if we make it or not", "Livin' on a Prayer", "Bon Jovi"),
        ("bring me an iron lung", "bring me a higher love", "Higher Love", "Steve Winwood"), ("poppadom preach", "papa, don't preach", "Papa Don't Preach", "Madonna")
    ]

    private static let end = #"["“”]?\s*(.+)$"#
    private static let lyrics = [
        #"^(?:hvad hedder|hvem synger|hvad er|hvilken sang er|kender du)\b.{0,24}?\b(?:den|sangen|nummeret|sang|nummer)(?: der)?,? (?:hvor (?:han|hun|de) synger|med)(?! (?:ham|hende|dem|den|det))\s*[:,]?\s*"# + end,
        #"\b(?:song|one|track|tune|sang|sangen|nummer|nummeret|den)\b[^"“]{0,30}?\b(?:goes|go|says|sings?|går|synger|siger)\b(?:\s+(?:something like|kind of like|a bit like|like|sådan her|sådan|noget i retning af))?(?:\s+this)?\s*[:,]?\s*"# + end,
        #"\b(?:with|has|med) (?:the |these )?(?:lyrics?|words|line|text|teksten|ordene|linjen)\b(?:\s+(?:that go(?:es)?|like))?\s*[:,]?\s*"# + end,
        #"\b(?:lyrics|words|teksten|ordene) (?:are|go|goes|sound|sounds|er|lyder|går)\b(?:\s+(?:something like|like|sådan|noget med))?\s*[:,]?\s*"# + end,
        #"\b(?:the|that|den) (?:one|song|track|sang)? ?(?:with|med) (.+?) (?:in it|in the (?:lyrics|chorus)|i(?: teksten)?)$"#,
        #"\b(?:stuck in my head|på hjernen)\b[,:.]?\s*(?:(?:and )?it goes(?: like)?|den går)?\s*[:,]?\s*"# + end,
        #"^(?:it|the song|den|sangen) (?:goes|går)\b(?:\s+(?:something like|like|sådan her|sådan))?(?:\s+this)?\s*[:,]?\s*"# + end
    ]
    private static let goesWith: Set<String> = ["well", "good", "great", "with", "best", "nicely", "together", "godt", "med"]
    private static let goesWhere: Set<String> = [
        "well", "good", "great", "with", "hard", "on", "off", "together", "nicely", "up", "down", "back", "by", "viral", "in", "to", "for", "best", "godt", "til", "med", "op", "ned"
    ]

    private static let descriptions: [(String, @Sendable (String?, String) -> String)] = [
        (#"\b(?:theme(?: song| music| tune)?|title (?:song|track)|main theme|intro(?: song)?|temaet|titelsangen|introen)\s+(?:from|of|to|in|for|fra|til)\s+(?:the\s+)?(.+?)(?:\s+(?:movie|film|show|series|filmen|serien))?$"#,
         { _, subject in subject + " theme song" }),
        (#"\b(?:the|that|den|det)\s+((?:[\p{L}\d'’.&-]+\s+){0,4}?)(?:song|track|tune|sang|nummer)\s+(?:from|in|fra|i)\s+(?:the\s+)?(?:(?:movie|film|show|series|game|ad|filmen|serien)\s+)?(.+?)(?:\s+(?:movie|film|soundtrack))?$"#,
         { who, subject in who.map { $0 + " " + subject } ?? "song from " + subject }),
        (#"^(?:hvad hedder|hvem synger|hvad er|hvilken sang).*\bhvor (?:han|hun|de) synger (?:om )?(.+)$"#, { _, subject in subject }),
        (#"\b(?:the|that|den)\s+(?:[\p{L}'’-]+\s+){0,2}?(?:song|track|tune|sang|one)\s+(?:about|om|der handler om)\s+(?:the\s+|an?\s+|en\s+|et\s+)?(.+)$"#,
         { _, subject in subject + " song" })
    ]
    private static let pointsBack: Set<String> = [
        "yesterday", "today", "last", "earlier", "before", "ago", "morning", "evening", "night", "week", "queue", "library", "history", "list", "playlist", "album",
        "him", "her", "them", "this", "that", "it", "beginning", "start", "now", "going", "går", "dag", "aftes", "morges", "sidste", "uge", "kø", "listen", "ham", "hende", "dem"
    ]

    /// “That old Kate Bush song” is about Kate Bush.
    private static func withoutAdjectives(_ text: String) -> String {
        text.split(separator: " ").drop { ["old", "new", "sad", "slow", "fast", "famous", "big", "great", "good", "main", "one", "gamle", "nye", "kendte"].contains($0.lowercased()) }.joined(separator: " ")
    }

    /// “The one from the video where they walk on treadmills”: that takes somebody who knows.
    /// A guess would be a song they never asked for.
    static func isRiddle(_ utterance: String) -> Bool {
        let text = Direction.plain(utterance).joined(separator: " ")
        return text.range(of: riddle, options: .regularExpression) != nil
    }
    private static let riddle = [
        #"\b(?:the|that|this|den|det) (?:one|song|track|ad|advert|tune|clip|sang|nummer|reklame)? ?(?:from|in|with|where|when|which|fra|i|med|hvor) .*\b(?:video|advert|advertisement|ad|commercial|scene|reklamen?|videoen|scenen)\b"#,
        #"\bwho (?:sang|sings|made) (?:that|it)$"#, #"^(?:it|the song|den|sangen) (?:starts|begins|opens|ends|starter|begynder|slutter) (?:with|med)\b"#,
        #"^(?:(?:play|find|name|whats) )?(?:the |that |a )?(?:\w+ )?(?:song|one|track|tune) (?:(?:that|which) )?(?:plays|played|comes on|goes on|they (?:always )?played?|playing) (?:when|while|as|in|at|during)\b"#,
        // Who made it, or what it's called, is another matter.
        #"^(?!.* by )(?:(?:play|find|what was|whats) )?(?:that|the) (?:\w+ )?(?:song|one|track|tune) (?:with|where|from|that has|thats got|about) .*\b(?:solo|saxophone|sax|bagpipes?|whistl\w*|choir|intro|ending|at the (?:end|beginning|start)|something about|colou?r|video)\b"#,
        #"^i think (?:the|its|it|hes|shes|they)\b.*\b(?:song|band|singer|name|called|about)\b"#, #"^den med (?:den|det|de|ham|hende|en|et) \S+ .*\b(?:og|der|hvor)\b"#
    ].joined(separator: "|")

    // MARK: - Checking the words

    /// The last few words of a longer line.
    var ending: String? {
        let all = words.split(separator: " ")
        return all.count >= 5 ? all.suffix(4).joined(separator: " ") : nil
    }

    /// “Firework” is in “cause baby you’re a firework”.
    func contains(title: String) -> Bool {
        let title = SongTitle(title).base, line = " " + SongTitle.fold(words) + " "
        return title.count >= 4 && line.contains(" " + title + " ")
    }

    /// A song people know whose title is in the line, or the one whose title takes up most of it.
    func namesake(in songs: [Track]) -> Track? {
        let named = songs.filter { contains(title: $0.title) }
        if let known = named.first(where: { NamedMusic.isWellKnown($0) }) { return known }
        return named.enumerated()
            .max { (SongTitle($0.element.title).base.count, $1.offset) < (SongTitle($1.element.title).base.count, $0.offset) }?.element
    }

    /// A search that knows the words of songs brings back the right one in many versions, and others that are only
    /// called like the line. So it's a title that at least two of them have, best one that people know.
    func original(in songs: [Track]) -> (song: Track, isKnown: Bool)? {
        let titles = songs.map { SongTitle.fold(SongTitle($0.title).base) }, counts = Dictionary(titles.map { ($0, 1) }, uniquingKeysWith: +)
        let shared = zip(songs, titles).filter { counts[$1, default: 0] > 1 }
        if let known = shared.first(where: { NamedMusic.isWellKnown($0.0) }) { return (known.0, true) }
        // A title that isn't in the line was found by its words.
        return (shared.first { !contains(title: $0.1) } ?? shared.first).map { ($0.0, false) }
    }

    /// How much of the remembered line is in these lyrics, from 0 to 1. People
    /// mishear, swap and drop words, so the order counts more than every single one.
    static func share(of line: String, in lyrics: TrackLyrics) -> Double {
        let wanted = Direction.plain(line).map(unstretched)
        let text = (lyrics.plainLines.isEmpty ? lyrics.syncedLines.map(\.text) : lyrics.plainLines).flatMap(Direction.plain).map(unstretched)
        guard !wanted.isEmpty, !text.isEmpty else { return 0 }
        var best = 0
        for start in text.indices where wanted.contains(where: { sounds($0, like: text[start]) }) {
            var row = [Int](repeating: 0, count: wanted.count + 1)
            for word in text[start..<min(text.count, start + wanted.count + 3)] {
                var diagonal = 0
                for (i, other) in wanted.enumerated() {
                    let above = row[i + 1]
                    row[i + 1] = sounds(other, like: word) ? max(diagonal + 1, above) : max(above, row[i])
                    diagonal = above
                }
            }
            best = max(best, row[wanted.count])
        }
        return Double(best) / Double(wanted.count)
    }

    private static func sounds(_ a: String, like b: String) -> Bool {
        a == b || (min(a.count, b.count) >= 4 && SongRequest.likeness(a, b) >= 0.7)
    }

    /// “Goodbyeee” is still goodbye.
    private static func unstretched(_ word: String) -> String { word.replacing(#/(.)\1{2,}/#) { "\($0.output.1)" } }
}

extension String {
    /// What the groups of a pattern found, upper or lower case. Nil when it isn't in here.
    func captures(_ pattern: String, trimming edge: String = " \"“”") -> [String?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: self, range: NSRange(startIndex..., in: self)) else { return nil }
        return (1..<match.numberOfRanges).map { group in
            Range(match.range(at: group), in: self).map { self[$0].trimmingCharacters(in: CharacterSet(charactersIn: edge)) }
        }
    }

    /// Without the quotes and full stops around it.
    var unquoted: String { trimmingCharacters(in: CharacterSet(charactersIn: " \"“”?!.").union(.newlines)) }
}

/// “Play Wonderwall”: a song, an artist or an album, with nothing else to go on.
/// The catalogue decides which.
enum NamedMusic {
    /// The name, or nil when the words describe music instead.
    static func name(in utterance: String) -> String? { title(in: utterance).flatMap { Direction.understand($0) == nil ? $0 : nil } }

    /// Words that describe music and could still be a title, such as “Fast Car” or “Happy”.
    static func doubleMeaning(in utterance: String) -> String? {
        guard let title = title(in: utterance), let steer = Direction.understand(title) else { return nil }
        // “The song called Jazz” leaves no doubt.
        if isCalled(utterance) { return title }
        // “Play happy” is the song. Someone in a good mood says “something happy”.
        if isSongFirst(title) { return title }
        // Nobody who says “play jazz” or “play it slower” means a song called that.
        let changes: Set<String> = ["slower", "faster", "louder", "quieter", "calmer", "softer", "langsommere", "hurtigere"]
        guard !Direction.plain(title).allSatisfy({ pointers.contains($0) || changes.contains($0) }) else { return nil }
        let words = Direction.plain(title)
        // “Some rock”, “heavy metal” and “hip hop” are kinds of music and nothing else.
        guard !["some", "any", "more", "noget", "lidt", "mere"].contains(words[0]), !words.allSatisfy(kinds.contains) else { return nil }
        let isStyle = steer.style != nil || steer.occasion != nil || steer.era != nil || steer.origin != nil
        return !title.contains(" ") && isStyle ? nil : title
    }

    /// “Songs like Enjoy the Silence, but don't play it”: the song to go by.
    static func model(in utterance: String) -> String? {
        let text = utterance.unquoted
        guard let match = text.wholeMatch(of: /(?i)(?:(?:please|can you|kan du|play|put on|spil|find|give me|giv mig|queue|some|more|a few|noget|nogle|mere|i want|jeg vil have) )*(?:songs?|music|tracks?|something|stuff|sange?|musik|noget|numre)(?: (?:that|which|der|som))?(?: (?:sounds?|feels?|are|is|er|lyder|minder))?(?: (?:a bit|a lot|kind of|lidt|meget))? (?:like|similar to|in the style of|close to|som|om|i stil med|i samme stil som) (.{2,60}?)(?:,? (?:but|men|except|only|just) .+)?/) else { return nil }
        let name = String(match.1), words = Direction.plain(name)
        return (1...8).contains(words.count) && !words.allSatisfy(pointers.contains) && !["this", "that", "it", "the", "den", "det", "denne"].contains(name.lowercased()) ? name : nil
    }

    /// Words that mean the song after “play”, and a mood nearly everywhere else.
    static func isSongFirst(_ title: String) -> Bool { ["happy", "bad", "dark horse", "electric feel", "feel good inc"].contains(title.lowercased()) }

    /// Titles that say what someone wants, or how it is, when they stand alone.
    static func isWishFirst(_ words: String) -> Bool {
        ["a slow song", "a little work", "a little soul", "its a rainy day", "have a party", "lets have a party", "have some fun", "can we chill", "can we dance", "something to dance for", "i wanna dance", "i wanna rock", "bring me down",
         "slow it down", "turn it up", "crank it up", "pick it up", "put it down", "in the dark", "in the disco", "on the run", "up and down", "good old days", "lets rock the house", "i love america", "all about soul", "punk rock song", "slow dancing song"]
            .contains(Direction.plain(words).joined(separator: " "))
    }

    static func isCalled(_ utterance: String) -> Bool { utterance.range(of: #"\b(?:called|named|titled|der hedder|ved navn)\b"#, options: [.regularExpression, .caseInsensitive]) != nil }

    /// “Højt fra træets grønne top”, “wonderwall”: a title and not a word about playing it.
    static func bare(_ utterance: String) -> String? {
        let words = Direction.plain(utterance)
        guard (1...9).contains(words.count), title(in: utterance) == nil, !Question.wantsAnswer(utterance), !["something", "some", "anything", "music", "more", "noget", "nogle", "musik", "mere", "i", "jeg"].contains(words[0]),
              let name = title(in: "play " + utterance), Direction.understand(name) == nil else { return nil }
        return name
    }

    /// Without “play” in front it has to be a song people know, or one that many have sung.
    static func isSung(_ name: String, in results: [Track]) -> (song: Track, isKnown: Bool)? {
        let base = SongTitle(name).base
        let called = results.filter { $0.isOfficial && (SongRequest.likeness(SongTitle($0.title).base, base) >= 0.9 || SongTitle.shortName(of: $0.title).map { SongRequest.likeness($0, base) >= 0.9 } == true) }
        if let known = called.first(where: isWellKnown) { return (known, true) }
        // “Re-Sepp-Ten”: three words that are exactly a title are no coincidence.
        return Direction.plain(name).count >= 3 || Direction.plain(name).count == 2 && Set(called.map(\.leadArtist)).count >= 2 ? called.first.map { ($0, false) } : nil
    }

    private static let kinds = Set(Direction.styles.flatMap { $0.heard.split(separator: " ").map(String.init) } + ["heavy", "hard", "soft", "classic", "old", "school", "modern"])

    /// “Play At Last”, “play Headlines by Drake”: exactly a song people know, so nothing in it is an order.
    static func isKnownTitle(_ utterance: String) -> Bool {
        if let song = SongRequest(utterance) { return isWellKnown(Track(named: song.title, by: song.artist)) }
        let match = utterance.unquoted.wholeMatch(of: /(?i)(?:please |can you |could you |kan du )*(?:play|put on|spil|afspil|sæt) (.+)/)
        return match.map { SongLibrary.shared.isTitle(String($0.1)) } == true
    }

    /// “Rock with You” is a song. Nobody describes a mood with a “you” in it.
    static func isPersonal(_ title: String) -> Bool {
        let words = Direction.plain(title)
        return words.count > 2 && !Set(words).isDisjoint(with: ["you", "u", "me", "my", "your", "we", "i", "her", "him"])
    }

    private static func title(in utterance: String) -> String? {
        let text = utterance.unquoted
        guard let match = text.wholeMatch(of: /(?i)(?:(?:hey |ok(?:ay)? )?mai,? )?(?:please |can you |could you |kan du )*(?:play|put on|listen to|spin|spil|afspil|sæt)(?: me| mig)? (.+?)(?: på)?(?:, (?:now|nu))?(?:,? (?:please|for me|tak|for mig))*/) else { return nil }
        var name = String(match.1).replacing(/(?i)^(?:the song called|the track called|the one called|a song called|a track called|sangen der hedder|en sang der hedder|den der hedder|the song|the track|sangen|nummeret)\s/, with: "").trimmingCharacters(in: CharacterSet(charactersIn: " \"“”"))
        name = Self.homophones[name.lowercased()] ?? name
        let words = Direction.plain(name)
        // “Another one” points somewhere. “Another One Bites the Dust” is a title.
        guard (1...9).contains(words.count), !words.allSatisfy(pointers.contains),
              !describes.matches(words.joined(separator: " ")),
              !collections.contains(words[words.count - 1]) || words.count == 1 && words[0] == "radio" else { return nil }
        return name
    }

    /// The artist of at least two results whose name is part of what was said.
    private static func performer(inside name: String, of songs: [Track]) -> String? {
        let said = " " + SongTitle.fold(name) + " "
        let artists = songs.flatMap { $0.artist.components(separatedBy: ", ") }
        return Set(artists).filter { artist in
            let folded = SongTitle.fold(artist)
            return folded.count >= 3 && said.contains(" \(folded) ") && said.trimmingCharacters(in: .whitespaces) != folded
                && artists.count { $0 == artist } >= 2
        }.max { $0.count < $1.count }
    }

    /// “The top 5 Queen songs”, “the best of ABBA”, “Queen's greatest hits”: somebody the
    /// app has heard of, so “the best wedding songs” stays a wish.
    static func favourites(in utterance: String) -> String? {
        let text = utterance.unquoted
        guard let match = text.wholeMatch(of: /(?i)(?:(?:please|can you|could you|kan du) )*(?:(?:play|put on|spil|sæt)(?: me| mig)? )?(?:(?:the |de )?(?:top|best|biggest|greatest|most famous|most popular|number one|bedste|største|mest kendte)(?: \w+)? (?:songs? |hits? |sange |numre )?(?:of |by |from |af |med |fra )?(.+?)(?: (?:songs?|hits?|tracks?|sange|numre))?|(?:the )?(?:hits|classics) (?:of|by|from|af|med|fra) (.+?)|(.+?)(?:['’]s|s['’]|s)? (?:greatest|biggest|best|top|bedste|største) (?:hits|songs|tracks|sange|numre|\d+|ten|five|three))(?:,? (?:please|now|tak|på))*/),
              let name = [match.1, match.2, match.3].compactMap(\.self).first.map(String.init) else { return nil }
        // “Top 5 Queen songs” puts the number before the name.
        let artist = name.replacing(#/(?i)^(?:\d+|three|five|ten|twenty|tre|fem|ti) /#, with: "").replacing(#/(?i)^(?:songs|hits|sange|numre) (?:of|by|from|af|med|fra) /#, with: "")
        guard Crate.entry(for: artist) != nil || CatalogueEar.shared.knows(artist: artist) || SongLibrary.shared.knows(artist: artist) else { return nil }
        return artist
    }

    /// “Some Daft Punk”, “something by Olsen Brothers”, “noget med Kim Larsen”
    static func performer(in utterance: String) -> String? {
        let text = utterance.unquoted
        let asked = text.wholeMatch(of: /(?i)(?:(?:hey |ok(?:ay)? )?mai,? )?(?:please |can you |could you |kan du )*(?:play|put on|listen to|spin|spil|afspil|sæt)(?: me| mig)? (?:(?:something|anything|some|songs|music|some songs|some music|tracks|noget|noget musik|nogle sange|sange|musik) (?:by|af|med)|(?:some|noget|nogle|a bit of|a little|lidt)(?: good| gode?)?) (.+?)(?: på)?(?:,? (?:please|now|for me|nu|tak|for mig))*/)?.output.1
        // Without a word about playing, it has to be somebody the app has heard of.
        let named = text.wholeMatch(of: /(?i)(?:(?:something|anything|some songs|some music|noget|noget musik|nogle sange) (?:by|af|med)|(?:some|noget|nogle|a bit of|a little|lidt)(?: good| gode?)?) (.+?)(?:,? (?:please|now|for me|nu|tak|for mig))*/)?.output.1
        guard let name = asked.map(String.init) ?? named.map(String.init).flatMap({ isArtist($0) && !everyday.contains($0.lowercased()) ? $0 : nil }) else { return nil }
        let words = Direction.plain(name)
        guard (1...6).contains(words.count), Direction.understand(name) == nil, Direction.understand("music from " + name) == nil,
              !words.allSatisfy(pointers.contains), !collections.contains(words[words.count - 1]),
              Set(words).isDisjoint(with: ["but", "men", "yesterday", "earlier", "i", "jeg"]) else { return nil }
        return name
    }

    static func isArtist(_ name: String) -> Bool {
        StyleBook.style(named: name) == nil && (Crate.entry(for: name) != nil || CatalogueEar.shared.knows(artist: name) || SongLibrary.shared.knows(artist: name))
    }

    /// Whom somebody can't stand, spelled like in the catalogue. “Traffic” is a band as well, but mostly it's traffic.
    static func hated(_ name: String, in results: [Track]?) -> String? {
        // Without an answer, only somebody the app has heard of.
        guard let results, !results.isEmpty else { return isArtist(name) && !everyday.contains(name) ? Crate.entry(for: name)?.name ?? name.capitalized : nil }
        guard case .artist(let theirs)? = find(name, in: results), theirs.count >= 3 || isArtist(name) else { return nil }
        return leadArtist(of: theirs)
    }

    /// Bands, and what people want some of on any other day.
    private static let everyday: Set<String> = ["love", "space", "time", "peace", "air", "noise", "silence", "help", "magic", "heart", "rain", "food", "ro", "tid", "luft", "hjælp"]

    /// Names that dictation writes as words.
    private static let homophones = ["you too": "U2", "you two": "U2", "u too": "U2", "u two": "U2", "in excess": "INXS", "acdc": "AC/DC", "ac dc": "AC/DC", "cold play": "Coldplay", "easy e": "Eazy-E"]
    private static let pointers: Set<String> = [
        "it", "this", "that", "these", "those", "one", "ones", "song", "track", "tune", "same", "other", "another", "else", "more", "less", "again", "back", "now",
        "something", "anything", "different", "similar", "like", "the", "a", "an", "of", "by", "to", "me", "for", "some", "any", "next", "last", "first", "new", "old",
        "good", "nice", "random", "him", "her", "them", "his", "their", "please", "den", "det", "denne", "en", "et", "sang", "nummer", "igen", "mere", "noget", "andet", "anden"
    ]
    private static let describes = Phrase("(?:something|anything|noget|nogle)(?: .+)?"
        + "|(?:music|musik|songs|sange|tracks|numre)(?: (?:for|to|from|that|with|by|like|i|we|til|fra|som|jeg|vi)(?: .+)?)?"
        + "|(?:what|everything|all|hvad|alt)(?: that| the songs| det)? (?:i|we|ive|weve|jeg|vi)(?: just| have| had| har)* (?:listened|heard|played|liked|loved|skipped|hørte|hørt|spillede|likede)(?: .+)?")
    private static let collections: Set<String> = [
        "music", "songs", "tunes", "hits", "classics", "beats", "sounds", "playlist", "playlists", "mix", "radio", "tracks", "stuff", "vibes",
        "anthems", "bangers", "queue", "album", "next", "musik", "sange", "numre", "køen", "bagefter"
    ]

    enum Finding: Equatable { case song(Track), artist([Track]), album }

    /// “Happy (From "Despicable Me 2")” is Happy.
    private static func names(of track: Track) -> [String] {
        let plain = track.title.replacing(#/(?i)\s*[(\[](?:from|fra|theme from|feat|ft)\b.*$/#, with: "")
        return [SongTitle(track.title).base, SongTitle(plain).base, SongTitle.shortName(of: track.title)].compactMap(\.self)
    }
    /// The one people mean by that name, when it is a song people know.
    static func known(_ name: String, in results: [Track], orFirst: Bool = false) -> Track? {
        let wanted = SongTitle(name).base
        let called = results.filter { !LocalHeuristicAgent.isHardUnofficialVariant($0) && names(of: $0).contains { SongRequest.likeness($0, wanted) >= 0.95 } }
        return called.first(where: isWellKnown) ?? (orFirst ? called.first : nil)
    }

    static func isWellKnown(_ track: Track) -> Bool {
        names(of: track).contains {
            SongLibrary.shared.facts(for: Track(named: $0, by: track.artist)) != nil
        }
    }

    /// What the catalogue makes of a name: several songs by an artist of that
    /// name, a song among the first hits, an album they're all on, or a lesser known song.
    static func find(_ name: String, in results: [Track]) -> Finding? {
        let official = results.filter { $0.isOfficial }
        let byArtist = official.filter { $0.artist.components(separatedBy: ", ").contains { SongRequest.likeness($0, name) >= 0.88 } }
        if byArtist.count >= 2 { return .artist(byArtist) }
        // “ABBA Gold” is ABBA's, whatever a brass band calls its song.
        if let artist = performer(inside: name, of: official) {
            let rest = SongTitle.fold(name).replacingOccurrences(of: SongTitle.fold(artist), with: "").trimmingCharacters(in: .whitespaces)
            let theirs = official.filter { $0.artist.components(separatedBy: ", ").contains(artist) }
            return theirs.first { SongRequest.likeness(SongTitle.shortName(of: $0.title) ?? $0.title, rest) >= 0.88 }.map(Finding.song) ?? .album
        }
        let wanted = SongTitle(name)
        func isCalledThat(_ track: Track) -> Bool {
            let title = SongTitle(track.title)
            guard wanted.acceptsEdition(of: title) || wanted.acceptsStudioCut(of: title) else { return false }
            return SongRequest.likeness(wanted.base, title.base) >= 0.88
                || SongTitle.shortName(of: track.title).map { SongRequest.likeness(wanted.base, $0) >= 0.88 } == true
        }
        let isAlbum = official.contains { isAlbum($0.album ?? "", by: $0.artist, named: name, artist: nil) }
        // “Bad” is Michael Jackson's before it's anybody else's.
        let called = official.filter(isCalledThat)
        if let known = called.first(where: isWellKnown) { return .song(known) }
        if let song = official.prefix(3).first(where: isCalledThat), !isAlbum || called.count > 1 { return .song(song) }
        if isAlbum { return .album }
        /// The service often knows what a misspelt title was meant to be.
        /// “Bohemain rapsody” is misspelt. “Can't stop me” is another song than “don't stop me”.
        func isMisspelt(_ track: Track) -> Bool {
            let said = wanted.base.split(separator: " "), meant = SongTitle(track.title).base.split(separator: " ")
            return wanted.base.count >= 9 && said.count == meant.count && zip(said, meant).allSatisfy { SongRequest.likeness(String($0), String($1)) >= 0.7 }
        }
        return called.first.map(Finding.song) ?? official.first(where: isMisspelt).map(Finding.song)
    }
}

extension NamedMusic {
    struct Album: Equatable {
        /// Nil for the album the current song is from.
        let name: String?
        let artist: String?
    }

    /// “Play the album Rumours”, “spil albummet Midt om natten af Kim Larsen”, “play this whole album”
    static func album(in utterance: String) -> Album? {
        let text = utterance.unquoted
        let verb = #"^(?:(?:hey |ok(?:ay)? )?mai,? )?(?:please |can you |could you |kan du )*(?:play|put on|listen to|spil|afspil|sæt)(?: me| mig)?\s+"#
        let end = #"(?:\s+(?:by|af|med)\s+(.+?))?(?:,? (?:please|now|tak|på))*$"#
        func parts(_ pattern: String) -> [String?]? { text.captures(verb + pattern + end) }
        if parts(#"(?:the )?(?:rest of )?(?:this|that|the|denne|resten af|hele|dette)(?: whole| entire| full| hele)?\s+(?:album|record|albummet|plade|pladen)(?: this is from| it(?:s|’s|'s) from)?"#) != nil
            || text.wholeMatch(of: /(?i)(?:no,? |nej,? )?(?:i (?:meant|mean|want|wanted) |jeg mente )?(?:the |hele )?(?:whole |full )?album(?:met)?,? (?:not|ikke) (?:the |just the |bare )?(?:song|single|sangen|nummeret)/) != nil {
            return Album(name: nil, artist: nil)
        }
        let found = parts(#"(?:the whole of|all of|every song (?:on|from)|everything on|hele|alt fra)\s+(?:the album\s+|albummet\s+)?(.+?)(?:\s+(?:without|but not|minus|uden)(?: the| any)? (?:bonus tracks?|bonus|extras|skits|interludes|bonusnumre))?"#)
            ?? parts(#"(?:the |my |hele )?(?:whole |full |entire )?(?:album|record|lp|albummet|pladen)(?: called| der hedder)?\s+(.+?)"#)
            ?? parts(#"(?:the |hele )?(?:whole |full |entire )?(.+?)\s+(?:album|albummet|lp)"#)
        guard let found, let name = found[0], !Direction.plain(name).allSatisfy(pointers.union(["latest", "newest", "nyeste", "debut"]).contains) else { return nil }
        return Album(name: name, artist: found[1])
    }

    struct Latest: Equatable {
        let artist: String
        let kind: Release
        /// “The new album by Adele” names her. “The new Adele” might be anything.
        let isCertain: Bool
    }

    /// “Play the new Taylor Swift”, “Adele's latest album”, “det nye nummer med The Minds of 99”
    static func latest(in utterance: String) -> Latest? {
        let text = utterance.unquoted
        let verb = #"^(?:(?:hey |ok(?:ay)? )?mai,? )?(?:please |can you |could you |kan du |kan vi |can we |må vi )*(?:play|put on|listen to|hear|have|få|høre|spil|spille|afspil|sæt)(?: me| mig)?\s+(?:(?:something|noget|some songs|a song|en sang|nogle sange|lidt) (?:from|off|fra|af) )?"#
        let new = #"(?:brand new|newest|latest|new|nyeste|nye|seneste)"#, album = #"(?:album|record|lp|plade|albummet)"#
        let release = #"((?:album|record|lp|plade|song|single|track|tune|one|music|stuff|sang|nummer|musik))"#
        let end = #"(?:\s+(?:please|now|tak|på))*$"#
        func parts(_ pattern: String, needsVerb: Bool = true) -> [String?]? {
            text.captures((needsVerb ? verb : "^(?:" + verb.dropFirst() + ")?") + pattern + end)
        }
        let artist: String?, word: String?, isCertain: Bool
        if let found = parts(#"(?:the |that |this |den |det |some |something |anything |noget |hans |hendes |deres )?"# + new + "(?: " + release + #")? (?:by|from|af|med|fra) (.+?)"#, needsVerb: false) {
            (word, artist, isCertain) = (found[0], found[1], true)
        } else if let found = parts(#"(.+?)(?:['’]s?|s) "# + new + " " + release) {
            (artist, word, isCertain) = (found[0], found[1], true)
        } else if let found = parts(#"(?:the |den |det )"# + new + #" (.+?)(?: "# + release + ")?") {
            (artist, word, isCertain) = (found[0], found[1], false)
        } else { return nil }
        // “Den nye med ham der Gilli”
        guard let artist = artist?.replacing(/(?i)^(?:(?:ham|hende|dem|him|her|that|the)(?: (?:der|guy|girl|singer|rapper|band|sanger|sangeren|rapperen))+|ham|hende) (?=\S)/, with: "") else { return nil }
        let words = Direction.plain(artist)
        guard (1...6).contains(words.count), !words.allSatisfy(pointers.contains), !collections.contains(words[words.count - 1]), !["song", "single", "track"].contains(words[0]),
              Direction.understand(artist) == nil, Direction.understand("new " + artist) == nil else { return nil }
        let kind: Release = switch word?.lowercased() {
        case let word? where word.range(of: "^" + album + "$", options: .regularExpression) != nil: .album
        case "song", "single", "track", "tune", "sang", "nummer": .song
        default: .any
        }
        return Latest(artist: artist, kind: kind, isCertain: isCertain)
    }

    /// The artist most of these songs are by. Beyoncé's best known songs include one by Destiny's Child.
    static func leadArtist(of songs: [Track]) -> String? {
        let names = songs.compactMap { $0.artist.components(separatedBy: ", ").first }
        return Dictionary(grouping: names, by: \.self).max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.key
    }

    static func isAlbum(_ title: String, by performer: String, named name: String, artist: String?) -> Bool {
        let wanted = SongTitle.fold(name), names = [SongTitle.fold(title), SongTitle.shortName(of: title)].compactMap(\.self)
        // “Nirvana Unplugged” is what people call “MTV Unplugged in New York”.
        let said = Set(wanted.split(separator: " ")), theirs = Set(SongTitle.fold(performer).split(separator: " ")), called = Set(SongTitle.fold(title).split(separator: " "))
        let isNickname = !said.isDisjoint(with: theirs) && !said.subtracting(theirs).isEmpty && said.subtracting(theirs).isSubset(of: called)
        guard isNickname || names.contains(where: { SongRequest.likeness(wanted, $0) >= 0.85 }) else { return false }
        return artist.map { artist in performer.components(separatedBy: ", ").contains { SongRequest.likeness($0, artist) >= 0.75 } } ?? true
    }
}

/// Songs from the listener's own past, to play again as a set.
struct PastSongs {
    /// Nil for liked songs from any time.
    let when: RecallQuery?
    let likedOnly: Bool

    init?(_ utterance: String, now: Date = Date()) {
        let text = Direction.plain(utterance).joined(separator: " ")
        if Self.liked.matches(text) {
            (when, likedOnly) = (nil, true)
            return
        }
        // “Last night's music”
        let whose = Self.whose.capture(text).map { $0 == "gårsdagens" ? "yesterday" : $0.hasSuffix("s") ? String($0.dropLast()) : $0 }
        guard let time = Self.heard.capture(text) ?? Self.likedThen.capture(text) ?? Self.from.capture(text) ?? Self.same.capture(text) ?? whose,
              time.range(of: #"\b(?:years?|år|decade)\b"#, options: .regularExpression) == nil,
              let query = RecallQuery(RecallQuery.tokens("what was the song i played " + time), now: now, calendar: .current), query.range != nil else { return nil }
        (when, likedOnly) = (query, Self.likedThen.matches(text))
    }

    private static let play = "(?:play|put on|shuffle|start|spil|afspil|sæt)(?: me| mig)?(?: all| alle)?(?: of| af)?"
    private static let songs = "(?:what|everything|songs|music|(?:the|de) (?:songs|ones|music|tracks|sange)|hvad|alt|det|sangene|musikken|sange)(?: that| som| hvad| det)?"
    private static let me = "(?:i|we|ive|weve|jeg|vi)(?: have| had| just| was| were| har| really)*"
    private static let liked = Phrase("(?:(?:make|give me|build|lav|giv mig)(?: me)? )?(?:a |an |et |en )?(?:mix|set|playlist) (?:of|from|with|af|med|fra) (?:only |just |all |kun |alle )?(?:my |mine |de )?(?:liked|loved|saved|hearted|likede|gemte)(?: songs| tracks| music| sange| numre)?(?:,? (?:but|and|men|og) .+)?|\(play)(?: my| the| mine| de)? (?:liked|loved|hearted|favou?rited?|likede|elskede)(?: songs| tracks| music| ones| sange| numre)?"
        + "|\(play)(?: my| mine) (?:likes|loves|hearts|favou?rites|favoritter|yndlingssange|yndlingsnumre)(?: (?:newest first|latest first|in order|nyeste først))?"
        + "|\(play) \(songs) \(me) (?:liked?|loved?|hearted|favou?rited|likede|liket|elsker|elsket)(?: so far| ever| before)?")
    private static let heard = Phrase("\(play) \(songs) \(me) (?:listened to|listening to|heard|hearing|played|playing|had on|hørte|hørt|lyttede til|spillede)(?: on)? (.+)")
    private static let likedThen = Phrase("\(play) \(songs) \(me) (?:liked|loved|hearted|likede|elskede) (.+)")
    private static let whose = Phrase("(?:\(play) )?(last nights?|yesterdays?|this mornings?|last weeks?|last weekends?|gårsdagens|(?:last )?(?:mon|tues|wednes|thurs|fri|satur|sun)days?) (?:music|songs|mix|set|playlist|tunes|musik)")
    /// “Det samme som i går”
    private static let same = Phrase("(?:\(play) )?(?:the same(?: (?:music|songs|thing|mix|playlist))?|det samme|samme musik) (?:as|from|like|som|fra) (.+)")
    private static let from = Phrase("\(play) (?:the (?:songs|music|set|mix|tracks)|sangene|musikken|mixet) (?:from|of|fra) (.+)")
}
