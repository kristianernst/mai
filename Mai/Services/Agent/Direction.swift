import Foundation

/// Where the music is heading, built up over several requests. “Play some
/// jazz”, “slower” and “with vocals” add up to slow vocal jazz.
struct Direction: Equatable, Sendable {
    /// Two styles keep their own names, e.g. “soul & pop” or “R&B & jazz”.
    var style: String?
    var limits = ListeningLimits()
    var exclusions: [Exclusion] = []
    var sound: String?
    /// A correction belongs to this conversation and to this style alone.
    var rejected: [String: Set<String>] = [:]
    var reference: SongFacts?
    var hasNamedStyle: Bool { style != nil && bookStyles.count == stylesRequested.count }

    enum Exclusion: Equatable, Sendable {
        case style(String), live, ballads, screaming, rapping, christmas

        var name: String {
            switch self {
            case .style(let name): name
            case .live: "live recordings"
            case .ballads: "ballads"
            case .screaming: "screaming"
            case .rapping: "rapping"
            case .christmas: "Christmas songs"
            }
        }

        var style: String? { if case .style(let name) = self { name } else { nil } }
    }

    var stylesRequested: [String] { style?.components(separatedBy: " & ") ?? [] }
    var stylesLeftOut: [String] { exclusions.compactMap(\.style) }
    var bookStyles: [MusicStyle] {
        stylesRequested.compactMap { name in
            if let style = StyleBook.style(named: name) { return style }
            let words = Self.plain(name)
            return StyleBook.find(in: words).first { $0.range == words.indices }?.style
        }
    }

    var voice: Quality? {
        if qualities.contains(.instrumental) { return .instrumental }
        if qualities.contains(where: { [.vocal, .male, .female].contains($0) }) { return .vocal }
        return nil
    }

    /// “Like this artist”, when nobody has named a style.
    var artist: String?
    var qualities: [Quality] = []
    var era: String?
    var origin: String?
    /// “Pop in Swedish” wants Swedish words. “Swedish pop” is by Swedes, and ABBA sing in English.
    var isSung = false
    /// “For focus”, “for dinner”
    var occasion: String?
    /// Artists a model suggested, for a style nobody in the crate plays.
    var suggestions: [String] = []
    /// Asked for in a private session or a hard moment. It stays with everything that's made of this, such as “a bit calmer”.
    var isKept = false

    enum Quality: String, Sendable, CaseIterable {
        case slow, fast, calm, lively, aggressive, dark, sad, happy, warm
        case instrumental, vocal, female, male, acoustic, electronic, old, new

        /// What this replaces. Nobody wants music that is both slow and fast.
        var rules: Set<Quality> {
            switch self {
            case .slow: [.fast, .lively]
            case .calm: [.fast, .lively, .aggressive]
            case .fast, .lively: [.slow, .calm]
            case .aggressive: [.calm, .happy]
            case .dark, .sad: [.happy]
            case .happy: [.dark, .sad, .aggressive]
            case .instrumental: [.vocal, .female, .male]
            case .vocal: [.instrumental]
            case .female: [.instrumental, .male, .vocal]
            case .male: [.instrumental, .female, .vocal]
            case .acoustic: [.electronic]
            case .electronic: [.acoustic]
            case .old: [.new]
            case .new: [.old]
            case .warm: []
            }
        }

        /// What “less” or “too” of it asks for.
        var opposite: Quality {
            switch self {
            case .slow: .fast
            case .fast: .slow
            case .calm: .lively
            case .lively, .aggressive: .calm
            case .dark, .sad: .happy
            case .happy: .calm
            case .warm: .dark
            case .instrumental: .vocal
            case .vocal, .female, .male: .instrumental
            case .acoustic: .electronic
            case .electronic: .acoustic
            case .old: .new
            case .new: .old
            }
        }

        /// How Mai repeats the change back.
        var change: String {
            switch self {
            case .slow: "a bit slower"
            case .fast: "a bit faster"
            case .calm: "something softer"
            case .lively: "more energy"
            case .aggressive: "more aggressive"
            case .dark: "something darker"
            case .sad: "something sadder"
            case .happy: "something brighter"
            case .warm: "something warmer"
            case .instrumental: "no vocals"
            case .vocal: "with vocals"
            case .female: "a female voice"
            case .male: "a male voice"
            case .acoustic: "more acoustic"
            case .electronic: "more electronic"
            case .old: "something older"
            case .new: "something newer"
            }
        }

        fileprivate var adjective: String {
            switch self {
            case .calm: "mellow"
            case .lively: "upbeat"
            case .new: "recent"
            case .old: "classic"
            default: rawValue
            }
        }
    }

    /// A style with nothing else said about it already has a good set of its own.
    var isPlain: Bool { style?.contains(" & ") != true && exclusions.isEmpty && sound == nil && qualities.isEmpty && era == nil && origin == nil && artist == nil && occasion == nil }

    /// What everybody calls their lists of it, the best first: “80s hits”, “calm songs”. None when there's more to the wish than that.
    var lists: [String] {
        let isDanish = origin == "Danish", quality = qualities.first
        if style == "christmas", qualities == [.instrumental], origin == nil, era == nil, occasion == nil { return ["christmas piano"] }
        // A style that's left out is left out of the lists as well. Nobody can say that of ballads.
        let isWhole = stylesLeftOut.count == exclusions.count
        if style == nil, qualities == [.instrumental], sound == nil, artist == nil, isWhole, era == nil, origin == nil, [nil, "focus", "reading"].contains(occasion) {
            return occasion == nil ? ["instrumental music"] : ["instrumental study music", "focus music"]
        }
        guard sound == nil, artist == nil, isWhole, voice == nil, qualities.count < 2 else { return [] }
        // Roxette made a Christmas record, and most of what they made isn't on it. People's own lists know the difference.
        if style == "christmas" {
            guard era == nil, occasion == nil else { return [] }
            if let quality {
                guard origin == nil else { return [] }
                return switch quality {
                case .calm, .slow, .warm: ["calm christmas", "cozy christmas"]
                case .acoustic: ["acoustic christmas"]
                case .happy, .lively, .old: ["christmas hits"]
                default: []
                }
            }
            return isDanish ? ["danske julesange", "julemusik"] : origin == nil ? ["christmas songs", "christmas hits"] : []
        }
        guard style == nil else { return [] }
        if let occasion {
            guard era == nil, origin == nil, quality == nil else { return [] }
            return switch occasion {
            case "the gym": ["workout music", "workout"]
            case "running": ["running"]
            case "dinner": ["dinner party", "dinner"]
            case "cooking": ["cooking"]
            case "cleaning": ["cleaning"]
            case "driving": ["road trip"]
            case "romance": ["love songs"]
            case "dancing": ["dance party"]
            default: []
            }
        }
        if isDanish, era == "2020s" && quality == nil || era == nil && quality == .new { return ["nye danske hits", "danske hits"] }
        if let era {
            guard quality.map({ [.happy, .lively, .old].contains($0) }) ?? true else { return [] }
            if isDanish { return era.count == 3 ? ["dansk \(era.prefix(2))er"] : [] }
            return origin == nil ? era == "2000s" ? ["00s hits", "2000s pop hits"] : [era + " hits"] : []
        }
        guard origin == nil, let quality else { return [] }
        return switch quality {
        case .old: ["oldies"]
        case .new: ["new releases", "new pop hits", "new hits"]
        case .slow: ["slow songs", "slow jams"]
        case .calm: ["calm songs"]
        case .lively: ["upbeat songs", "feel good songs"]
        case .fast: ["upbeat songs"]
        case .happy: ["happy songs"]
        case .sad: ["sad pop songs", "songs to cry to"]
        case .dark: ["dark songs"]
        case .aggressive: ["rage"]
        default: []
        }
    }

    /// What Juju calls that list.
    var listName: String {
        guard exclusions.isEmpty else {
            var all = self
            all.exclusions = []
            return exclusions.reduce(all.listName) { $0 + " without " + $1.name }
        }
        if style == "christmas" { return qualities.isEmpty ? origin == nil ? "Christmas songs" : "danske julesange" : text }
        if occasion == "romance" { return "love songs" }
        if occasion == nil, era == nil, qualities == [.sad] { return "sad songs" }
        if occasion == nil, era == nil, origin == nil, qualities == [.new] { return "new music" }
        return occasion == nil ? lists.first.map { $0 == "00s hits" ? "2000s hits" : $0 } ?? text : text
    }

    /// A guitar on its own hardly ever sings, and nobody writes that down.
    var isInstrument: Bool { ["guitar", "piano", "solo piano", "saxophone", "violin", "cello", "harp", "flute", "trumpet", "organ", "banjo", "ukulele", "fingerstyle", "classical guitar", "flamenco"].contains(style ?? "") }

    /// The same wish with less in it, for when all of it together is more than anybody has.
    /// The country goes last, and what must not play always stays.
    var looser: [Direction] {
        var steps = plainer, next = steps.last ?? self
        if era != nil, style != nil || origin != nil { next.era = nil; steps.append(next) }
        if origin != nil, style != nil { (next.origin, next.isSung) = (nil, false); steps.append(next) }
        return steps.filter { !$0.isVague }
    }

    /// Where the music goes once nobody has more of it: the same wish with less around it, then the styles next door.
    /// The language, the country, the years, the voice and what must not play always stay.
    var nextDoor: [Direction] {
        var steps = plainer, next = steps.last ?? self
        if let style, let known = StyleBook.style(named: style) {
            for name in known.near.prefix(2) {
                var near = next
                near.style = name
                steps.append(near)
            }
            // Danish pop goes on as Danish music. French house has more in common with house.
            if origin != nil, isSung || !known.traits.contains(where: { [.electronic, .instrumental].contains($0.kind) }) { next.style = nil; steps.append(next) }
        }
        return steps.filter { !$0.isVague }
    }

    /// Without the occasion, and then without the mood. The voice stays.
    private var plainer: [Direction] {
        var steps: [Direction] = [], next = self
        let voices: [Quality] = [.instrumental, .vocal, .female, .male]
        if occasion != nil { next.occasion = nil; steps.append(next) }
        if qualities.contains(where: { !voices.contains($0) }) { next.qualities.removeAll { !voices.contains($0) }; steps.append(next) }
        return steps
    }

    /// What's left of a wish once somebody or some kind of music is out of it. Nil when that was all of it.
    func without(_ isOut: (String) -> Bool) -> Direction? {
        var rest = self
        let styles = stylesRequested.filter { !isOut($0) }
        rest.style = styles.isEmpty ? nil : styles.joined(separator: " & ")
        if let artist, isOut(artist) { rest.artist = nil }
        if rest != self { (rest.reference, rest.suggestions) = (nil, []) }
        return rest.isVague && rest.artist == nil ? nil : rest
    }

    /// Nothing but “like this artist” says little about the music.
    var isVague: Bool { style == nil && exclusions.isEmpty && sound == nil && qualities.isEmpty && era == nil && origin == nil && occasion == nil }

    /// “slow vocal jazz from the 60s”
    var text: String {
        let voice: Set<Quality> = [.female, .male]
        var words = qualities.filter { !voice.contains($0) }.map(\.adjective)
        if let origin, !isSung { words.append(origin) }
        words.append(style.map { $0 == "christmas" ? "Christmas music" : $0 } ?? (artist == nil ? "music" : "songs"))
        var text = words.joined(separator: " ")
        if let sound { text += " with \(sound)" }
        if let artist { text += " like \(artist)" }
        if let singer = qualities.first(where: voice.contains) { text += " with a \(singer.rawValue) singer" }
        if let origin, isSung { text += " in \(origin)" }
        if let era { text += Self.from(era) }
        if let occasion { text += " for \(occasion)" }
        for exclusion in exclusions { text += " without " + exclusion.name }
        return text
    }

    /// “From the 80s”, and “from 2026”.
    private static func from(_ era: String) -> String { era.hasSuffix("s") ? " from the \(era)" : " from \(era)" }

    // MARK: - Steering

    /// What one sentence says about the music.
    struct Steer: Equatable {
        var style: String?
        var exclusions: [Exclusion] = []
        var sound: String?
        var qualities: [Quality] = []
        var era: String?
        var origin: String?
        var isSung = false
        var occasion: String?
        /// “Slower” and “with vocals” only mean something next to what is playing.
        var isRelative = false

        var isEmpty: Bool { exclusions.isEmpty && wantsNothing }
        private var wantsNothing: Bool { style == nil && sound == nil && qualities.isEmpty && era == nil && origin == nil && occasion == nil }
        /// The styles that are out, when they didn't ask for anything else.
        var onlyWithout: [String]? {
            let styles = exclusions.compactMap(\.style)
            return wantsNothing && !styles.isEmpty && styles.count == exclusions.count ? styles : nil
        }

        /// “a bit slower”, “from the 90s”
        var change: String? {
            if let exclusion = exclusions.last { return "no " + exclusion.name }
            if let quality = qualities.last { return quality.change }
            if let era { return String(Direction.from(era).dropFirst()) }
            return origin.map { isSung ? "something in \($0)" : "something \($0)" } ?? occasion.map { "something for \($0)" }
        }
    }

    init(style: String? = nil, artist: String? = nil) {
        self.style = style
        self.artist = artist
    }

    init(_ steer: Steer) {
        exclusions = steer.exclusions
        sound = steer.sound
        (style, qualities, era, origin, occasion) = (steer.style, steer.qualities, steer.era, steer.origin, steer.occasion)
        isSung = steer.isSung
    }

    /// The same wish under the name of a list.
    func called(_ name: String) -> Direction {
        var next = Direction(style: name)
        next.isKept = isKept
        return next
    }

    func following(_ steer: Steer) -> Direction {
        var next = self
        next.suggestions = []
        if let style = steer.style {
            next.style = style
            next.reference = nil
            next.artist = nil
            let requested = style.components(separatedBy: " & ").map(Exclusion.style)
            next.exclusions.removeAll(where: requested.contains)
        }
        if let sound = steer.sound { next.sound = sound }
        for exclusion in steer.exclusions where !next.exclusions.contains(exclusion) {
            next.exclusions.append(exclusion)
        }
        for quality in steer.qualities {
            next.qualities.add(quality)
            if quality == .old || quality == .new { next.era = nil }
        }
        if let era = steer.era {
            next.era = era
            next.qualities.removeAll { $0 == .old || $0 == .new }
        }
        if let origin = steer.origin { (next.origin, next.isSung) = (origin, steer.isSung) }
        if let occasion = steer.occasion { next.occasion = occasion }
        return next
    }

    /// Only a judgement of the current selection may remove a recording.
    func correcting(_ utterance: String, song: Track) -> Direction? {
        guard let judged = Self.judged(in: utterance), let steer = Self.understand(judged),
              let name = steer.style, stylesRequested.contains(name), steer.exclusions.isEmpty else { return nil }
        var result = self
        result.rejected[name, default: []].insert(song.normalizedDedupKey)
        return result
    }

    /// “Jazz” in “that's not jazz”. It's about the song that's on, and says that they do want jazz.
    static func judged(in utterance: String) -> String? {
        let text = plain(utterance).joined(separator: " ")
        return ["thats not ", "that is not ", "that isnt ", "this isnt ", "this is not ", "its not ", "it isnt ", "it is not ", "det er ikke ", "det der er ikke ", "det her er ikke ", "den her er ikke "]
            .first(where: text.hasPrefix).map { String(text.dropFirst($0.count)) }
    }

    // MARK: - Listening

    /// Nil unless every word is understood. Guessing at half a sentence is how
    /// a song called “Slow Down” turns into slow music.
    static func understand(_ utterance: String) -> Steer? {
        let words = plain(utterance), text = words.joined(separator: " ")
        // “I don't want you to turn it down” is about what Juju does, not about sad songs.
        guard !words.isEmpty, !text.contains("dont want you"), !text.contains("do not want you") else { return nil }
        let names = StyleBook.find(in: words)
        // “Play some dance” names a style. In “pop to dance to” it is an occasion.
        if let match = names.first, match.range.upperBound == words.count,
           words.prefix(match.range.lowerBound).allSatisfy({ ["play", "some", "spil", "noget", "lidt"].contains($0) }),
           match.style.name == words[match.range].joined(separator: " ") {
            return Steer(style: match.style.name)
        }
        var steer = Steer(), index = 0
        var isOpposite = false, namesSubject = false, wasLeftOut = false
        while index < words.count {
            var found: (term: Term, length: Int)?
            for length in stride(from: min(longestPhrase, words.count - index), through: 1, by: -1) {
                if let term = vocabulary[words[index..<index + length].joined(separator: " ")] {
                    found = (term, length)
                    break
                }
            }
            // The book knows that “hard rock” is a name. A longer grammatical
            // phrase such as “without vocals” must still win over a single tag.
            if let match = names.first(where: { $0.range.lowerBound == index }),
               match.range.count > (found?.length ?? 0) {
                found = (.style(match.style.name), match.range.count)
            }
            guard let found else { return nil }
            defer { if case .style = found.term {} else { wasLeftOut = false } }
            switch found.term {
            case .style(let name):
                wasLeftOut = isOpposite
                if isOpposite {
                    steer.exclusions.append(.style(name))
                    isOpposite = false
                } else if let first = steer.style {
                    guard first != name, !first.contains(" & ") else { return nil }
                    steer.style = first + " & " + name
                } else {
                    steer.style = name
                }
            case .quality(let quality, let isRelative):
                let alreadyNegative = ["no", "without", "uden", "ingen"].contains(words[index])
                let quality = isOpposite && !alreadyNegative ? quality.opposite : quality
                steer.qualities.add(quality)
                if isRelative || isOpposite { steer.isRelative = true }
                isOpposite = false
            case .exclude(let exclusion):
                steer.exclusions.append(exclusion)
                isOpposite = false
            case .sound(let name):
                guard !isOpposite else { return nil }
                steer.sound = name
                if name == "string quartet", steer.style == nil { steer.style = "chamber music" }
            case .era(let era): steer.era = era
            case .origin(let origin): (steer.origin, steer.isSung) = (origin, isSung(words, at: index))
            case .occasion(let occasion): steer.occasion = occasion
            case .less: isOpposite = true; steer.isRelative = true
            // “No jazz or blues” wants neither. “Jazz or blues” leaves the choice to somebody else.
            case .either:
                guard wasLeftOut else { return nil }
                isOpposite = true
            // “Enough jazz” has had it, “not enough jazz” wants more, and “loud enough” is about something else.
            case .enough where index > 0 && !names.contains { $0.range.lowerBound == index + 1 }: break
            case .enough: isOpposite.toggle()
            case .negative:
                isOpposite = true
                if steer.style == nil { steer.isRelative = true }
            case .relative: steer.isRelative = true
            case .opening: if index == 0 { steer.isRelative = true }
            case .subject: namesSubject = true
            case .filler: break
            }
            index += found.length
        }
        guard !steer.isEmpty, !isOpposite else { return nil }
        // “Instrumental” on its own continues a thought. “Play something calm” starts one.
        if steer.style == nil, !namesSubject { steer.isRelative = true }
        if steer.style != nil, namesSubject || !steer.exclusions.isEmpty { steer.isRelative = false }
        return steer
    }

    /// What's left when nobody can say what the whole sentence means: the words that
    /// describe the moment or the music. “Dinner with my in-laws, nothing weird” is dinner music.
    static func gist(of utterance: String) -> Steer? {
        let words = plain(utterance), names = StyleBook.find(in: words)
        var steer = Steer(), index = 0, isNegated = false
        while index < words.count {
            if let match = names.first(where: { $0.range.lowerBound == index }) {
                // “My house is a mess” isn't about house.
                if isNegated { steer.exclusions.append(.style(match.style.name)) } else if steer.style == nil, match.range.count > 1 || !everyday.contains(words[index]) { steer.style = match.style.name }
                (index, isNegated) = (match.range.upperBound, false)
                continue
            }
            let hit = stride(from: min(longestPhrase, words.count - index), through: 1, by: -1).lazy
                .compactMap { length in vocabulary[words[index..<index + length].joined(separator: " ")].map { ($0, length) } }.first
            guard let (term, length) = hit else { (index, isNegated) = (index + 1, false); continue }
            index += length
            switch term {
            case .less, .negative: isNegated = true; continue
            case .enough where names.contains { $0.range.lowerBound == index }: isNegated.toggle(); continue
            case .filler, .subject, .opening, .relative, .either, .enough: continue
            // “Without singing” asks for something. “Nothing weird” asks for nothing.
            case .quality(.vocal, _) where isNegated: steer.qualities.append(.instrumental)
            case .quality(.instrumental, _) where isNegated: steer.qualities.append(.vocal)
            case _ where isNegated: break
            case .quality(let quality, _):
                steer.qualities.add(quality)
            case .era(let era): steer.era = era
            case .origin(let origin): (steer.origin, steer.isSung) = (origin, isSung(words, at: index - length))
            case .occasion(let occasion): steer.occasion = steer.occasion ?? occasion
            case .sound(let name): steer.sound = name
            case .style, .exclude: break
            }
            isNegated = false
        }
        return steer.isEmpty ? nil : steer
    }
    /// “In Swedish”, “på dansk”, “danske tekster”: the words are what matters.
    private static func isSung(_ words: [String], at index: Int) -> Bool {
        index > 0 && ["in", "på", "auf"].contains(words[index - 1]) && !["i", "fra", "from"].contains(words[index]) && !["denmark", "sweden", "norway", "germany", "france", "italy", "spain", "danmark", "sverige", "norge", "tyskland", "frankrig", "italien", "spanien"].contains(words[index])
            || !Set(words).isDisjoint(with: ["sung", "singing", "lyrics", "dansksproget", "dansksprogede", "synger", "tekst", "tekster", "sprog", "language"])
    }

    /// Styles that are ordinary words first.
    private static let everyday: Set<String> = ["house", "garage", "trap", "swing", "country", "metal", "rock", "soul", "folk", "drone", "bounce", "score", "dance", "pop", "industrial", "hardcore", "jungle", "glitch", "wave", "beat", "club", "lounge", "march", "opera"]

    static func plain(_ utterance: String) -> [String] {
        utterance.lowercased()
            .replacingOccurrences(of: "[\u{2019}']", with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\br ?(?:&|and|n) ?b\b"#, with: "rnb", options: .regularExpression)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private enum Term {
        case style(String), quality(Quality, isRelative: Bool), era(String), origin(String), occasion(String)
        case less, negative, either, enough, relative, opening, subject, filler, exclude(Exclusion), sound(String)
    }

    private static let longestPhrase = vocabulary.keys.map { $0.split(separator: " ").count }.max() ?? 1
    private static let vocabulary: [String: Term] = {
        var terms: [String: Term] = [:]
        func add(_ phrases: String, _ term: Term) {
            for phrase in phrases.components(separatedBy: ", ") { terms[phrase] = term }
        }
        add("any, a, an, the, bit, little, lot, of, please, maybe, perhaps, hmm, um, uh, ok, okay, nah, actually, now, then, just, really, "
            + "can, could, you, we, i, im, id, ill, want, need, would, love, lets, let, us, me, it, its, is, this, that, thats, "
            + "make, go, going, keep, get, be, being, one, ones, kind, sort, vibe, vibes, thing, stuff, feel, feeling, feels, "
            + "try, how, what, about, for, to, on, so, very, much, hey, mai, thanks, tonight, today, all, right, in the mood, "
            + "was, thinking, give, gimme, find, have, hear, listen, do, up, turn, something like, bring, goes, gonna, wanna, gotta, dunno, dont know, "
            + "guess, i guess, think, know, you know, sort of, kind of, well, oh, ah, er, eh, yeah, yes, yep, alright, look, man, mate, dude, bro, sorry, "
            + "wait, literally, totally, pretty, quite, slightly, little bit, tiny bit, touch, way, there, here, them, these, those, they, are, ive, got, "
            + "had, been, should, might, at, by the way, if, possible, would be, sounds, sound, sounding, getting, getting a bit, side, please do", .filler)
        add("enough, nok", .enough)
        add("or, nor, eller", .either)
        add("some, something, anything, music, song, songs, track, tracks, tune, tunes, play, put, put on, start", .subject)
        add("more, even, instead, but, same, similar, still, also, other, rather, something like this, like this, like that, "
            + "than this, than that, change it to, switch to", .relative)
        add("with, and, in, from", .opening)
        add("less, too, not so, not as, not too, not that, not, way too, bit too, little too, less of the", .less)

        // Base words describe. Comparisons ask for a change.
        let qualities: [(Quality, base: String, compared: String)] = [
            (.slow, "slow, slow tempo, slow paced, ballads, slow songs, slowly", "slower, slow down, slow it down, slow things down, slowed down"),
            (.fast, "fast, uptempo, up tempo, fast paced, quick", "faster, quicker, speed up, speed it up"),
            (.calm, "calm, mellow, chill, chilled, soft, gentle, quiet, relaxed, relaxing, peaceful, laid back, low key, light, subtle, minimal, smooth, sleepy, boring, soothing, "
             + "calming, tame, dull",
             "calmer, mellower, softer, gentler, quieter, lighter, chiller, smoother, tone it down, bring it down, bring it down a notch, ease off, settle down, take it down, take it down a notch, wind down, wind it down"),
            (.lively, "lively, energy, energetic, upbeat, intense, loud, bouncy, danceable, dancey, heavy, hard, groovy, funky, high energy, party, noisy, "
             + "wild, hectic, exciting, punchy, beat, a beat, a kick, peppy, perky, zippy",
             "livelier, louder, harder, heavier, dancier, groovier, funkier, bouncier, pump it up, turn it up, crank it up, pick it up, pick up, wake things up, liven it up, bring it up, go hard, goes hard"),
            (.aggressive, "aggressive, harsh, aggressiv, aggressivt", "more aggressive, harsher, mere aggressiv"),
            (.dark, "dark, moody, brooding, gloomy, creepy, spooky", "darker, moodier"),
            (.sad, "sad, melancholy, melancholic, heartbreaking, depressing, miserable, bleak, down, emotional", "sadder"),
            (.happy, "happy, cheerful, bright, sunny, uplifting, fun, positive, feel good, joyful, cheery, light hearted", "happier, brighter, sunnier, cheer up, more cheerful"),
            (.warm, "warm, cozy, cosy", "warmer, cozier, cosier"),
            (.instrumental, "instrumental, instrumentals", "no lyrics, no vocals, no singing, no words, no voice, without lyrics, without vocals, "
             + "without singing, without words, less vocals, less singing, fewer vocals, fewer lyrics"),
            (.vocal, "vocal, vocals, singing, singer, lyrics, sung", "with vocals, with singing, with lyrics, with a singer, with words, more vocals"),
            (.female, "female, female vocals, female singer, female voice, female singers, woman singing, women singing, women",
             "with a female singer, with female vocals, with a woman singing, by a woman, by women"),
            (.male, "male, male vocals, male singer, male voice, man singing", "with a male singer, with male vocals, with a man singing, by a man"),
            (.acoustic, "acoustic, unplugged", "more acoustic"),
            (.electronic, "synthy", "more electronic, more synths, with synths"),
            (.old, "old, classic, classics, vintage, retro, old school, oldies", "older, old stuff, the old stuff, more classic"),
            (.new, "new, brand new, modern, recent, contemporary, current, latest, fresh", "newer, more recent, more modern, more current, new stuff, the new stuff")
        ]
        for (quality, base, compared) in qualities {
            add(base, .quality(quality, isRelative: false))
            add(compared, .quality(quality, isRelative: true))
        }

        for (phrases, occasion) in [
            ("focus, focusing, focused, study, studying, study to, work, working, work to, coding, concentrate, concentration, homework", "focus"),
            ("a run, run, running, jogging, my run", "running"), ("the gym, gym, workout, a workout, working out, exercise, lifting", "the gym"),
            ("dinner, dinner party, dinner with friends", "dinner"), ("sleep, sleeping, bed, bedtime, falling asleep, fall asleep, fall asleep to, sleep to, drift off, drift off to, doze off, doze off to", "sleep"),
            ("a drive, driving, road trip, a road trip, the car, long drive, night drive, late night drive, drive home, the drive, car ride, in the car, commute, the commute, my commute, køretur, køreturen, bilen, i bilen", "driving"), ("reading, read to, a book", "reading"), ("cleaning, chores", "cleaning")
        ] { add(phrases, .occasion(occasion)) }

        for (heard, name) in styles { terms[heard] = .style(name) }

        let decades = ["fifties": 5, "sixties": 6, "seventies": 7, "eighties": 8, "nineties": 9]
        for (word, decade) in decades { terms[word] = .era("\(decade)0s") }
        for decade in 2...9 {
            for form in ["\(decade)0s", "19\(decade)0s", "\(decade)0 s"] { terms[form] = .era(decade == 2 ? "1920s" : "\(decade)0s") }
        }
        for (forms, era) in [("2000s, two thousands, noughties, early 2000s", "2000s"), ("2010s, twenty tens", "2010s"), ("2020s", "2020s")] {
            add(forms, .era(era))
        }

        add("only, not louder, but not louder, not too loud, ikke højere, uden at være højere, dog, også, gang", .filler)
        add("stadig, stadigvæk, stadig sådan her, sådan her, sådan, still like this", .relative)
        add("zero, minus, absolutely no", .negative)
        add("kinda, a blend of, a mix of, mixed with, mixed, blend, hits, hit, og, til, med, en, et, lidt, der, hvor, de, tak, blandet, bare, lige, meget, gerne", .filler)
        add("noget, spil, musik, numre, sange, sang, sangene, nummer", .subject)
        add("men, det samme, samme, mere som det her, som denne, som den her, samme stil, samme lyd, mere, stil, som det her", .relative)
        add("fra, på", .opening)
        add("stille, rolig, roligt, rolige, afslappet, blød, bløde, afslappende", .quality(.calm, isRelative: false))
        add("langsommere, lavere tempo", .quality(.slow, isRelative: true))
        add("sjæler, sjælere, en sjæler, slowere, trykkere, langsom, langsomme, langsomt", .quality(.slow, isRelative: false))
        add("hurtigere, højere tempo", .quality(.fast, isRelative: true))
        add("hurtig, hurtige, hurtigt", .quality(.fast, isRelative: false))
        add("glad, glade, munter, sjovt, sjove, sjov, solskinsdag, sommer, feelgood", .quality(.happy, isRelative: false))
        add("varm, varmt, hyggelig, hyggeligt, hyggelige", .quality(.warm, isRelative: false))
        add("trist, triste, sørgelig, sørgelige", .quality(.sad, isRelative: false))
        add("mørk, mørkt, mørke", .quality(.dark, isRelative: false))
        add("energi, energisk, hård, hårdt, hårde, fest, festen, fester, festlige, festlig, festligt, der rykker, der sparker røv, der sparker, der svinger, der swinger, der groover, der gynger, der fiser, med gang i, tempo, knald på, smæk på, fuld skrue", .quality(.lively, isRelative: false))
        // Rain is for staying in. It doesn't have to be sad.
        add("regnvejrsdag, regnvejr, rainy day, a rainy day, rainy days, rainy", .quality(.calm, isRelative: false))
        add("gammel, gamle, gammelt, gammeldags, klassiker, klassikere", .quality(.old, isRelative: false))
        add("ældre", .quality(.old, isRelative: true))
        // Nobody writes down whether there are drums on a song. Acoustic is the closest.
        add("no drums, without drums, zero drums, no percussion, without percussion, no drum, uden trommer, ingen trommer", .quality(.acoustic, isRelative: false))
        add("or vocals, or singing, or lyrics, or words, or voices, nor vocals, nor singing, eller sang, eller vokal, eller vokaler, eller tekst", .quality(.instrumental, isRelative: false))
        // A few words from the neighbours.
        add("ruhig, ruhiges, ruhige, entspannt, entspanntes, tranquilo, tranquila, tranquilla, calme, tranquille, lugnt, lugn, lugna", .quality(.calm, isRelative: false))
        add("fröhlich, fröhliches, alegre, alegres, feliz, joyeux, joyeuse, allegro, allegra, glatt, glada", .quality(.happy, isRelative: false))
        add("traurig, trauriges, tristes, sorgligt, sorgsen", .quality(.sad, isRelative: false))
        add("spiel, spiele, spiel mir, bitte, etwas, was, für, zum, zur, mir, mal, pon, ponme, pon algo de, algo de, algo, para, por favor, toca, joue, mets, mets moi, du, des, de la, quelque chose de, pour, metti, suona, un po di, un po, qualcosa di, per favore, per, spela, spill, spelar, något, noe, för, att, och, litt, lite", .filler)
        add("musica, música, musique, musikk, canciones, chansons, lieder, låtar, låter", .subject)
        add("dormir, dormire, schlafen, einschlafen, sova, sovna", .occasion("sleep"))
        add("bailar, danser, ballare, tanzen, dansa", .occasion("dancing"))
        add("estudiar, trabajar, arbeiten, lernen, travailler, étudier, studiare, lavorare, plugga, jobba, studera", .occasion("focus"))
        add("cocinar, kochen, cuisiner, cucinare, laga mat", .occasion("cooking"))
        add("uden sang, uden vokal, uden ord, uden tekst", .quality(.instrumental, isRelative: false))
        add("vokal, med sang", .quality(.vocal, isRelative: false))
        add("kvindelig vokal, kvindelig sanger, en kvinde der synger, sangerinde", .quality(.female, isRelative: false))
        add("akustisk, akustiske", .quality(.acoustic, isRelative: false))
        add("ny, nye, nyere, moderne", .quality(.new, isRelative: false))
        add("dough, the dough, baking bread, bread, bake, bage brød, brød, a cake, kage, kagen, dej, dejen, cooking, cooking dinner, cook, madlavning, lave mad, køkkenet, pasta, the pasta, pastaen, spaghetti, baking, bage, the kitchen, kitchen, "
            + "the dishes, dishes, opvasken", .occasion("cooking"))
        add("clean, clean up, cleaning up, tidy up, tidying, clean the house, cleaning the house, clean the kitchen, cleaning the kitchen, rengøring, gøre rent, rydde op", .occasion("cleaning"))
        add("shower, a shower, the shower, showering, et bad, brusebad", .occasion("the shower"))
        add("nap, a nap, my nap, lur, en lur", .occasion("sleep"))
        add("romantic, romantisk, romantiske, love songs, kærlighedssange, romantic dinner, romantisk middag", .occasion("romance"))
        add("træning, træne, styrketræning, fitness", .occasion("the gym"))
        add("løb, løbe, løbetur, løbetræning", .occasion("running"))
        add("dancing, dance, danse, dans", .occasion("dancing"))
        add("søvn, falde i søvn, falde i søvn til, sove, sengetid", .occasion("sleep"))
        add("help me sleep, help me fall asleep, cant sleep, i cant sleep, hjælp mig med at sove, hjælp mig med at falde i søvn, kan ikke sove, jeg kan ikke sove", .occasion("sleep"))
        add("help me focus, help me concentrate, help me study, hjælp mig med at koncentrere mig", .occasion("focus"))
        add("make me cry, make us cry, something to cry to, a good cry, få mig til at græde, noget at græde til", .quality(.sad, isRelative: false))
        add("in a good way, på den gode måde", .filler)
        add("help me relax, help me unwind, help me calm down, hjælp mig med at slappe af", .quality(.calm, isRelative: false))
        add("læsning, læse", .occasion("reading"))
        add("fokus, koncentration, koncentrere mig, arbejde, studere, lektier", .occasion("focus"))
        add("hidden gems, unknown, underrated, obscure, deep cuts, nobody knows, lesser known, skjulte perler, ukendt, ukendte, overset, oversete, ingen kender", .occasion("discovery"))
        add("this year, i år", .era(String(Calendar.current.component(.year, from: Date()))))
        add("elektronisk, elektroniske", .style("electronic"))
        add("synth, synthpop", .style("synth pop"))
        add("guitar", .style("guitar"))
        add("klaver, klavermusik", .style("piano"))
        add("whistling, whistles, fløjter, fløjt, fløjten", .style("whistling"))
        add("clapping, handclaps, hand claps, håndklap", .style("handclaps"))
        add("sax, saxophone, saxofon", .style("saxophone"))
        add("basslines, heavy bass, heavy basslines, tunge basgange, dyb bas", .style("basslines"))
        add("funky house", .style("funky house"))
        for (index, decade) in ["halvtredserne", "tresserne", "halvfjerdserne", "firserne", "halvfemserne", "nullerne", "tierne", "tyverne"].enumerated() {
            let year = 1950 + index * 10
            let short = String(String(year).suffix(2))
            add("\(decade), \(short)erne, \(short)er, \(year)erne", .era(year < 2000 ? short + "s" : "\(year)s"))
        }
        for (origin, words) in [
            ("Danish", "danish, denmark, danmark, dansk, danske, dansksproget"), ("Swedish", "swedish, sweden, sverige, svensk, svenske"), ("Norwegian", "norwegian, norway, norge, norsk, norske"),
            ("Finnish", "finnish, finland, finsk, finske"), ("Icelandic", "icelandic, iceland, island, islandsk, islandske"), ("Nordic", "nordic, nordisk, nordiske"),
            ("Scandinavian", "scandinavian, skandinavisk, skandinaviske"), ("German", "german, germany, tyskland, tysk, tyske"), ("French", "french, france, frankrig, fransk, franske"),
            ("Italian", "italian, italy, italien, italiensk, italienske"), ("Spanish", "spanish, spain, spanien, spansk, spanske"), ("Portuguese", "portuguese, portugal, portugisisk, portugisiske"),
            ("Brazilian", "brazilian, brazil, brasilien, brasiliansk, brasilianske"), ("Latin", "latin"), ("Cuban", "cuban, cuba"),
            ("British", "british, england, britain, the uk, storbritannien, scotland, wales, britisk, britiske"), ("Irish", "irish, ireland, irland, irsk, irske"),
            ("American", "american, amerikansk, amerikanske, america, amerika"), ("Australian", "australian, australia, australien, australsk, australske"),
            ("Japanese", "japanese, japan, japansk, japanske"), ("Korean", "korean, korea, south korea, sydkorea, koreansk, koreanske"), ("African", "african, afrikansk, afrikanske, africa, afrika"),
            ("Nigerian", "nigerian, nigeria"), ("Jamaican", "jamaican, jamaica, jamaicansk"), ("Belgian", "belgian, belgium, belgien, belgisk, belgiske"),
            ("Greek", "greek, greece, grækenland, græsk, græske"), ("Turkish", "turkish, turkey, tyrkiet, tyrkisk, tyrkiske"), ("Dutch", "dutch, the netherlands, holland, hollandsk, hollandske"),
            ("Canadian", "canadian, canada, canadisk, canadiske"), ("Mexican", "mexican, mexico, mexicansk, mexicanske"), ("Colombian", "colombian, colombia, colombiansk, colombianske"),
            ("Argentinian", "argentinian, argentina, argentinsk, argentinske"), ("Polish", "polish, poland, polen, polsk, polske"), ("Ukrainian", "ukrainian, ukraine, ukrainsk, ukrainske"),
            ("Indian", "indian, india, indien, indisk, indiske"), ("Ghanaian", "ghanaian, ghana, ghanesisk"), ("Malian", "malian, mali, malisk"),
            ("Faroese", "faroese, the faroe islands, faroe islands, færøerne, færøsk, færøske"), ("Austrian", "austrian, austria, østrig, østrigsk, østrigske"),
            ("South African", "south african, south africa, sydafrika, sydafrikansk, sydafrikanske"), ("English", "english, engelsk, engelske")
        ] { add(words, .origin(origin)) }
        add("kan, kunne, vi, jeg, vil, høre, spille, sæt, sætte, nu, helt, kun, masser af, "
            + "fyr op for, man kan, synger, i stedet, proper, out, at all, beats, beat music, søndag, sunday, "
            + "saturdays, saturday, weekend, late night, early morning", .filler)
        add("uden, ingen, ikke, no, without, skip the, avoid, except, excluding, anything but, other than, leave out, stop playing, quit playing, dont play, do not play, stop with, "
            + "dont want, do not want, dont really want, dont want to hear, dont want to listen to, dont feel like, dont really feel like, not in the mood for, tired of, sick of, bored of, bored with, "
            + "fed up with, done with, i am tired of, i am sick of, i am bored of, i am bored with, "
            + "thats enough, enough of, enough with, had enough, had enough of, andet end, spil ikke, stop med, stop med at spille, hold op med, hold op med at spille, lad være med at spille, "
            + "vil ikke have, vil ikke høre, gider ikke, gider ikke høre, træt af, nok af, nok med", .negative)
        add("mindre, for meget", .less)
        add("poppy", .style("pop"))
        add("jazzy, jazzet", .style("jazz"))
        add("cinematic, filmic, like a movie, like a film, filmisk, som en film", .style("film score"))
        add("rocksange, rockmusik", .style("rock"))
        add("klassisk musik, klassisk", .style("classical"))
        add("angry, vred, furious, rage, raging, so angry, pissed off, pissed, mad, rasende, sur, arrig, let it out, frustrated", .quality(.aggressive, isRelative: false))
        add("tung, tunge, gang i, tryk på", .quality(.lively, isRelative: false))
        add("hårdere, tungere", .quality(.lively, isRelative: true))
        add("stille og roligt, stille og rolig", .quality(.calm, isRelative: false))
        add("aftensmad, aftensmaden, middag, middagen", .occasion("dinner"))
        add("uden vokaler, ingen vokal, ingen sang, no vocal, no singers, no singer, no talking", .quality(.instrumental, isRelative: true))
        add("with strings, med strygere", .sound("strings"))
        add("with guitar, med guitar", .sound("guitar"))
        add("guitar riff, guitar riffs, guitarriff", .sound("guitar riffs"))
        add("big, huge, strong, biggest, greatest, best, most popular, of all time, ever, største, bedste", .filler)
        add("string quartet, string quartets, strygekvartet, strygekvartetter", .sound("string quartet"))
        add("solo piano, kun klaver", .style("solo piano"))
        add("no live recordings, no live versions, no live, without live recordings, uden live", .exclude(.live))
        add("skip the ballads, no ballads, without ballads, ingen ballader, uden ballader", .exclude(.ballads))
        add("no screaming, without screaming, no growling, no harsh vocals, uden skrig", .exclude(.screaming))
        add("no rapping, without rapping, no rap, without rap, without any rap, no rappers, without rappers, uden rap, ingen rap", .exclude(.rapping))
        add("no christmas songs, ikke julesange, uden julesange, ingen julesange", .exclude(.christmas))
        return terms
    }()

    /// How a style is heard, and what to call it.
    static let styles: [(heard: String, name: String)] = [
        ("drum and bass", "drum and bass"), ("dnb", "drum and bass"), ("rock and roll", "rock and roll"), ("trip hop", "trip hop"),
        ("hip hop", "hip hop"), ("hiphop", "hip hop"), ("rap", "hip hop"), ("bossa nova", "bossa nova"), ("bossa", "bossa nova"),
        ("dream pop", "dream pop"), ("city pop", "city pop"), ("synth pop", "synth pop"), ("indie rock", "indie rock"), ("indie pop", "indie pop"),
        ("neo soul", "neo soul"), ("juju", "jùjú"), ("jùjú", "jùjú"), ("acoustic soul", "acoustic soul"), ("disco house", "disco house"), ("deep house", "deep house"),
        ("french house", "French house"), ("nu disco", "nu disco"), ("uk garage", "UK garage"), ("lo fi", "lo-fi"), ("lofi", "lo-fi"), ("rnb", "R&B")
    ] + ["jazz", "house", "disco", "techno", "trance", "ambient", "electronic", "synthwave", "garage", "indie", "shoegaze", "folk",
         "funk", "soul", "gospel", "blues", "reggae", "reggaeton", "dub", "afrobeats", "amapiano", "salsa", "rock", "metal", "punk",
         "grunge", "pop", "country", "classical", "opera", "piano"].map { ($0, $0) }
}

private extension [Direction.Quality] {
    /// The latest wish wins over what it rules out.
    mutating func add(_ quality: Direction.Quality) {
        removeAll { quality.rules.contains($0) || $0 == quality }
        append(quality)
    }
}
