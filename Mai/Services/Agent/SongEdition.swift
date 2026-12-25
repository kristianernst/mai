import Foundation

/// “The live version of Hotel California”, “All Too Well, the ten minute one”, “the
/// original of Hallelujah, not the cover”: one song, and which recording of it.
struct EditionRequest: Equatable {
    enum Edition: Equatable {
        /// A word the title has to carry, and others for the same thing.
        case marked([String])
        case original, clean, explicit, long, short
        case minutes(Double)
    }

    let title: String
    let artist: String?
    let edition: Edition
    /// How they called it, to say it back.
    let name: String

    init?(_ utterance: String) {
        let text = utterance.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”?!.").union(.newlines)).replacing(#/(?i),? (?:please|pls|tak|for me)$/#, with: "")
        let manners = #"^(?:(?:please|can you|could you|can i(?: have| hear)?|may i hear|just|only|kan du|kan jeg høre|må jeg høre|bare|kun) )*"#, verb = #"(?:play|put on|spil|afspil|sæt|find|i want(?: to hear)?|jeg vil høre)(?: me| mig)? "#
        let words = #"(live|acoustic|akustiske?|unplugged|original(?:e)?|remix(?:ed)?|instrumental(?:e)?|extended|long(?:er)?|lange|full|12 inch|short(?:er)?|korte|radio|demo|clean|explicit|uncensored|sped[ -]?up|slowed(?: down)?|piano|orchestral|studio|(?:\w+)[ -]minutes?|(?:\w+)[ -]minutters?)"#
        let kind = #"(?: (?:version(?:en)?|edit|mix|cut|recording|take|one|udgaven?|remix|optagelsen?))"#
        let without = #"(?:,? (?:and )?(?:not|ikke) .+)?$"#
        func parts(_ pattern: String) -> [String]? {
            guard let regex = try? NSRegularExpression(pattern: manners + pattern + without, options: .caseInsensitive),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
            return (1..<match.numberOfRanges).compactMap { Range(match.range(at: $0), in: text).map { String(text[$0]).trimmingCharacters(in: CharacterSet(charactersIn: " ,\"“”")) } }
        }
        // “99 Luftballons in German”, “the Danish version of Last Christmas”
        let tongue = "(" + Self.tongues.keys.sorted().joined(separator: "|") + ")"
        if let hit = parts("(?:" + verb + #")(?:the |den )?(.+?) (?:in|på|auf|en) "# + tongue) ?? parts("(?:" + verb + ")?(?:the |a |den |en )?" + tongue + #" (?:version|cover|udgave|udgaven) (?:of|to|af) (.+?)"#).map({ $0.reversed() }), hit.count == 2,
           let words = Self.tongues[hit[1].lowercased()], Direction.understand(hit[0]) == nil, !["something", "music", "songs", "anything", "noget", "musik", "sange"].contains(Direction.plain(hit[0]).first ?? "") {
            (title, artist, edition, name) = (hit[0], nil, .marked(words), hit[1].capitalized)
            return
        }
        let found: (edition: String, title: String)
        if let hit = parts("(?:" + verb + #")?(?:the |a |an |that |den |det |en |et )?"# + words + kind + #" (?:of|to|af|fra) (.+?)"#)
            // “A remix of”, but “Live to Tell” is a song.
            ?? parts("(?:" + verb + #")?(?:the |a |an |den |et |en )(original(?:e)?|remix|instrumental|demo) (?:of|af) (.+?)"#), hit.count == 2 {
            found = (hit[0], hit[1])
        } else if let hit = parts(verb + #"(.+?),? (?:in |i )?(?:the |a |an |den |det )"# + words + kind)
            // “Dancing On My Own piano version”
            ?? parts("(?:" + verb + #")?(.+?),? (?:in |i |as )?(?:the |a |an |den |det )?(live|acoustic|akustisk|unplugged|instrumental|piano|orchestral|extended|demo|radio|clean|slowed|sped up) (?:version(?:en)?|edit|mix|cut|udgaven?)"#), hit.count == 2 {
            found = (hit[1], hit[0])
        } else { return nil }
        let plain = Direction.plain(found.title)
        // “No, the live version” names no song.
        let filler: Set<String> = ["the", "no", "now", "and", "try", "or", "maybe", "how", "what", "about", "i", "want", "meant", "mean", "play", "actually", "ok", "okay", "just", "only", "yes", "a", "an", "nej", "ja", "og", "hvad", "med", "jeg", "vil", "have", "can", "we", "get", "not", "same", "but"]
        guard !plain.allSatisfy(filler.contains) else { return nil }
        guard !plain.isEmpty, plain.count <= 9, !["this", "it", "that", "den", "det", "denne", "them", "my", "a", "some", "something", "music", "songs"].contains(plain[0]), Direction.understand(found.title) == nil || plain.count > 1,
              let edition = Self.edition(found.edition.lowercased()) else { return nil }
        self.edition = edition
        name = found.edition.lowercased()
        // “Layla by Eric Clapton”
        if let by = found.title.range(of: #" (?:by|af) (?=[^ ].*$)"#, options: [.regularExpression, .caseInsensitive]) {
            (title, artist) = (String(found.title[..<by.lowerBound]), String(found.title[by.upperBound...]))
        } else {
            (title, artist) = (found.title, nil)
        }
    }

    private static let tongues = ["danish": ["dansk", "danish"], "dansk": ["dansk", "danish"], "german": ["deutsch", "german"], "tysk": ["deutsch", "german"], "french": ["français", "francais", "french"], "fransk": ["français", "francais", "french"],
                                  "spanish": ["español", "espanol", "spanish"], "spansk": ["español", "espanol", "spanish"], "italian": ["italiano", "italian"], "swedish": ["svenska", "swedish"], "svensk": ["svenska", "swedish"], "norwegian": ["norsk", "norwegian"],
                                  "english": ["english"], "engelsk": ["english"], "japanese": ["japanese"], "korean": ["korean"]]

    private static func edition(_ word: String) -> Edition? {
        switch word {
        case "live": return .marked(["live"])
        case "acoustic", "akustisk", "akustiske", "unplugged": return .marked(["acoustic", "unplugged", "akustisk"])
        case "remix", "remixed": return .marked(["remix", "rework", "mix"])
        case "instrumental", "instrumentale": return .marked(["instrumental"])
        case "demo": return .marked(["demo"])
        case "piano": return .marked(["piano"])
        case "orchestral": return .marked(["orchestra", "orchestral", "symphonic"])
        case "original", "originale": return .original
        case "clean": return .clean
        case "explicit", "uncensored": return .explicit
        case "radio", "short", "shorter", "korte": return .short
        case "long", "longer", "lange", "extended", "full", "12 inch": return .long
        case "studio": return .original
        case let word where word.hasPrefix("sped"): return .marked(["sped up", "speed up"])
        case let word where word.hasPrefix("slowed"): return .marked(["slowed"])
        default:
            let number = word.split { " -".contains($0) }.first.map(String.init) ?? ""
            return (Double(number) ?? PlayerCommand.numbers[number]).map { .minutes($0) }
        }
    }

    /// What to add to the search.
    var query: String {
        let extra = switch edition {
        // On its own, “piano” finds pianists with a song by that name.
        case .marked(let words): words[0] == "piano" ? "piano version" : words[0]
        case .minutes(let minutes): "\(Int(minutes)) minute version"
        case .long: "extended"
        case .short: "radio edit"
        case .original, .clean, .explicit: ""
        }
        return [title, artist ?? "", extra].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The recording they mean. `known` is the usual one, and its artist goes first.
    func choose(from results: [Track], known: Track?) -> Track? {
        let base = SongTitle(title).base
        let own = results.filter { song in
            guard SongRequest.likeness(SongTitle(song.title).base, base) >= 0.85 || SongTitle.fold(song.title).hasPrefix(base + " ") else { return false }
            return artist.map { wanted in song.artist.components(separatedBy: ", ").contains { SongRequest.likeness($0, wanted) >= 0.8 } } ?? true
        }
        func plain(_ name: String) -> String { SongTitle.fold(name).replacingOccurrences(of: "^the ", with: "", options: .regularExpression) }
        let theirs = own.filter { song in known.map { SongRequest.likeness(plain($0.leadArtist), plain(song.leadArtist)) >= 0.85 } ?? true }
        /// Anybody can do a remix. A clean or a longer cut is the same people's.
        let isTheirs: Bool = switch edition { case .marked, .original: false; default: known != nil }
        func says(_ song: Track, _ words: [String]) -> Bool {
            // The title itself doesn't count: “Live Forever” isn't live.
            let rest = " " + Direction.plain(song.title).dropFirst(Direction.plain(title).count).joined(separator: " ") + " "
            return words.contains { rest.contains(" \($0) ") }
        }
        for songs in isTheirs ? [theirs] : [theirs, own] where !songs.isEmpty {
            let length = songs.compactMap(\.durationSeconds)
            let hit: Track? = switch edition {
            case .marked(let words): songs.first { says($0, words) }
            case .clean: songs.first { $0.isExplicit == false && !says($0, ["explicit"]) } ?? songs.first { says($0, ["clean"]) }
            case .explicit: songs.first { $0.isExplicit == true }
            case .minutes(let minutes): songs.first { says($0, ["\(Int(minutes)) minute", "\(Int(minutes)) min"]) } ?? songs.min { abs(($0.durationSeconds ?? 0) - minutes * 60) < abs(($1.durationSeconds ?? 0) - minutes * 60) }.flatMap { abs(($0.durationSeconds ?? 0) - minutes * 60) <= max(40, minutes * 9) ? $0 : nil }
            case .long: songs.first { says($0, ["extended", "12", "long"]) } ?? songs.first { song in (song.durationSeconds ?? 0) > (known?.durationSeconds ?? length.min() ?? 0) * 1.25 }
            case .short: songs.first { says($0, ["radio"]) } ?? songs.first { song in (song.durationSeconds ?? .infinity) < (known?.durationSeconds ?? length.max() ?? 0) * 0.85 }
            case .original: songs.first
            }
            if let hit { return hit }
        }
        return nil
    }
}

/// “The soundtrack from Interstellar”, “side two of Abbey Road”, “something by the guy
/// who sang Take On Me”: a record or an artist, said the long way round.
enum Roundabout: Equatable {
    case soundtrack(of: String)
    /// The first half of a record or the second.
    case side(second: Bool, of: String, by: String?)
    case artistOf(song: String)
    case track(Int, of: String, by: String?)

    init?(_ utterance: String) {
        let text = utterance.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”?!.").union(.newlines))
        func parts(_ pattern: String) -> [String?]? {
            guard let regex = try? NSRegularExpression(pattern: #"^(?:(?:please|can you|could you|kan du) )*(?:(?:play|put on|spil|afspil|sæt|i want(?: to hear)?)(?: me| mig)? )?"# + pattern + #"(?:,? (?:please|now|tak|på))*$"#, options: .caseInsensitive),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
            return (1..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]).trimmingCharacters(in: CharacterSet(charactersIn: " \"“”")) } }
        }
        let film = #"(?:the |a )?(?:movie |film |show |series |game |musical |filmen |serien |spillet )?"#
        if let found = parts(#"(?:the |some of the |hele )?(?:soundtrack|score|soundtracket|filmmusikken|musical|original soundtrack) (?:from|to|of|for|fra|til) "# + film + #"(.+?)(?: (?:movie|film|show|series|soundtrack))?"#)
            ?? parts(#"(?:the )?(?:music|songs|musikken|sangene) (?:from|in|fra|i) (?:the )?(?:movie|film|show|series|game|musical|filmen|serien|spillet|musicalen) (.+?)"#)
            ?? parts(#"(?:the )?(.+?) (?:soundtrack|original score|ost)"#), let name = found[0], !["the", "a", "this", "that", "some"].contains(name.lowercased()) {
            self = .soundtrack(of: name)
        // “Start Blonde at track 2, no shuffle”
        } else if let found = parts(#"(?:start |begin )(?:the album |albummet )?(.+?)(?: by (.+?))? (?:at|from|on|with) (?:track|song|number) (?:number )?(\w+)(?:,? (?:no shuffle|in order|without shuffle|and play on))?"#), let name = found[0], let word = found[2]?.lowercased(), let number = PlayerCommand.number(word), (1...40).contains(number) {
            self = .track(number, of: name, by: found[1])
        } else if let found = parts(#"(?:the )?(?:track|song|number|nummer|sang) (?:number |nummer )?(\w+) (?:of|off|on|from|på|fra|af) (?:the album |albummet )?(.+?)(?: (?:by|af|med) (.+?))?"#), let word = found[0]?.lowercased(), let name = found[1],
                  let number = Int(word) ?? PlayerCommand.numbers[word].map(Int.init), (1...40).contains(number), !["a", "an", "few", "couple"].contains(word), !["the", "this", "that", "my"].contains(name.lowercased().split(separator: " ").first.map(String.init) ?? "") || name.contains(" ") {
            self = .track(number, of: name, by: found[2])
        // “Abbey Road side two”
        } else if let found = parts(#"(?:the album |albummet )?(.+?)(?: by (.+?))?,? (?:the )?(?:side|siden?) (one|two|a|b|1|2|en|et|to)"#), let name = found[0], let side = found[2], !["the", "this", "that", "other", "your", "my"].contains(name.lowercased()) {
            self = .side(second: ["two", "b", "2", "to"].contains(side.lowercased()), of: name, by: found[1])
        } else if let found = parts(#"(?:the )?(?:side|siden?) (one|two|a|b|1|2|en|et|to) (?:of|af|on|på) (?:the album |albummet )?(.+?)(?: (?:by|af|med) (.+?))?"#), let side = found[0], let name = found[1] {
            self = .side(second: ["two", "b", "2", "to"].contains(side.lowercased()), of: name, by: found[2])
        } else if let found = parts(#"(?:something|anything|some(?: songs| music| more)?|more|songs|a song|music|noget(?: andet)?|en sang|sange)(?: else)? (?:by|from|med|af|fra) (?:the |that |those |den |det |ham |hende |dem )?(?:guy|guys|man|woman|girl|lady|dude|band|bandet|one|ones|people|singer|sanger|artist|group|kunstner|der)? ?(?:who|that|which|der|som)?(?:s|’s|'s)? ?(?:sang|sings|did|made|makes|wrote|played|sung|synger|lavede|spillede|skrev) (.+?)"#), let name = found[0], name.count > 2 {
            self = .artistOf(song: name)
        } else { return nil }
    }

    /// Where the needle would have been turned over: closest to half of the playing time.
    static func half(_ songs: [Track], second: Bool) -> [Track] {
        guard songs.count > 1 else { return songs }
        let lengths = songs.map { $0.durationSeconds ?? 210 }, total = lengths.reduce(0, +)
        var run = 0.0, best = (index: 1, miss: Double.infinity)
        for index in 0..<(songs.count - 1) {
            run += lengths[index]
            if abs(run - total / 2) < best.miss { best = (index + 1, abs(run - total / 2)) }
        }
        return Array(second ? songs[best.index...] : songs[..<best.index])
    }
}
