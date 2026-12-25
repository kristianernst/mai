import Foundation

/// Only fast-path explicit single-recording commands. Leave artist stations,
/// moods and comparisons to the DJ.
struct SongRequest: Equatable {
    let title: String
    private(set) var artist: String
    let queue: Bool

    func by(_ artist: String) -> Self {
        var request = self
        request.artist = artist
        return request
    }

    init?(_ text: String) {
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let intent = LocalHeuristicAgent.parseQueueIntent(from: words)
        let command = intent.isQueue ? "queue " + intent.innerUtterance : intent.innerUtterance
        // “Spil Pause med Klovn”: in Danish “med” is “by” as often as it's “with”, so it takes a name the app has heard.
        let danish = command.wholeMatch(of: /(?i)(?:spil(?: mig)?|afspil|sæt) (.+) med (.+?)(?: på)?/).flatMap { found in
            Crate.entry(for: String(found.2)) != nil || SongLibrary.shared.knows(artist: String(found.2)) ? (String(found.1), String(found.2)) : nil
        }
        guard let match = command.wholeMatch(of: /(?i)(?:please )?(?:play(?: me)?|put on|listen to|spin|queue|spil(?: mig)?|afspil|sæt) (.+) (?:by|af) (.+)/).map({ (String($0.1), String($0.2)) }) ?? danish else { return nil }
        let edge = CharacterSet(charactersIn: " \"“”?!.,")
        let title = match.0.trimmingCharacters(in: edge)
        let artist = match.1.replacingOccurrences(of: #"(?i),? please[.!?]?$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: edge)
        let topic = title.lowercased()
        guard !title.isEmpty, !artist.isEmpty, NamedMusic.latest(in: text) == nil,
              !["album", "the album", "hits", "top songs", "the best", "a mix", "a playlist", "a live set", "music", "songs", "some songs", "something", "anything", "a song", "a track", "some music", "more", "tracks", "the latest", "new music",
               "noget", "musik", "sange", "nogle sange", "en sang", "et nummer", "alt", "mere", "en", "et", "det nye", "det nyeste", "det bedste", "albummet"].contains(topic),
              !["me", "you", "myself", "my side"].contains(artist.lowercased()),
              // “Something in the Way by Nirvana”, “Missing by Everything But the Girl”: a song people know may have any word in it.
              !artist.contains(",") && NamedMusic.isWellKnown(Track(named: title, by: artist)) ||
              !["the album ", "an album ", "albummet ", "a mix ", "the best of ", "songs like ", "something ", "more like ", "some ", "anything ", "new releases ", "music like "].contains(where: topic.hasPrefix)
              && ![" and then ", " then ", " followed by ", " similar to "].contains(where: words.lowercased().contains)
              && !artist.lowercased().contains(" but ") && !artist.lowercased().contains(" men ")
        else { return nil }
        self.title = title
        self.artist = artist
        self.queue = intent.isQueue
    }

    /// What to search for when the title is “the James Bond song” or “that slow one”.
    var description: String? {
        title.wholeMatch(of: /(?i)(?:the|that|den|det) (.+?) (?:song|one|track|tune|sang|nummer)/).map { "\($0.1) \(artist)" }
    }

    static func suggestionQuery(_ draft: String) -> String? {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        guard !["queue", "don’t ", "don't ", "never ", "ban ", "avoid ", "block ", "stop playing ", "no more "].contains(where: lower.hasPrefix) else { return nil }
        let query = trimmed
            .replacingOccurrences(of: #"(?i)^(?:play(?: me)?|put on|listen to|spin)\s+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\s+by(?:\s+|$)"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return query.count >= 2 ? query : nil
    }

    /// Speech can bend a name slightly, as in “Kovinsky”. Accept the catalogue's
    /// answer when it sounds like what was asked for. A remix, a live cut or a
    /// cover is a different recording, so it still has to be named.
    func closest(in tracks: [Track]) -> Track? {
        let wanted = SongTitle(title)
        let candidates = tracks.compactMap { track -> (track: Track, title: SongTitle, isPlain: Bool)? in
            guard track.isOfficial else { return nil }
            let found = SongTitle(track.title), isPlain = wanted.acceptsEdition(of: found)
            return isPlain || wanted.acceptsStudioCut(of: found) ? (track, found, isPlain) : nil
        }
        return candidates
            .map { track, found, isPlain -> (track: Track, title: Double, score: Double, rank: Double) in
                let artist = track.artist.components(separatedBy: ", ").map { Self.likeness(self.artist, $0) }.max() ?? 0
                let whole = Self.likeness(wanted.base, found.base)
                let short = SongTitle.shortName(of: track.title).map { Self.likeness(wanted.base, $0) } ?? 0
                let title = max(whole, short, artist >= 0.85 && wanted.opens(found) ? 0.9 : 0)
                let score = (title + artist) / 2
                // Given the choice, the plain recording under exactly this name comes first.
                return (track, title, score, score - (title > whole ? 0.02 : 0) - (isPlain ? 0 : 0.03))
            }
            .filter { $0.title >= 0.7 && $0.score >= 0.75 }
            .max { $0.rank < $1.rank }?.track
            // “Blinded by the Light” is all title.
            ?? candidates.first { Self.likeness("\(title) by \(artist)", $0.title.base) >= 0.85 }?.track
    }

    /// 1 for the same letters, falling with each letter that has to change.
    static func likeness(_ a: String, _ b: String) -> Double {
        func letters(_ text: String) -> [Character] {
            text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
        }
        // “30 Seconds to Mars” call themselves Thirty.
        func counted(_ name: String) -> String {
            let words = name.lowercased().split(separator: " ")
            for length in [2, 1] where words.count > length {
                if let number = PlayerCommand.numbers[words.prefix(length).joined(separator: " ")] { return "\(Int(number)) " + words.dropFirst(length).joined(separator: " ") }
            }
            return name
        }
        let isSpelled = (a.first?.isNumber == true) != (b.first?.isNumber == true)
        let a = letters(isSpelled ? counted(a) : a), b = letters(isSpelled ? counted(b) : b)
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var diagonal = row[0]
            row[0] = i
            for j in 1...b.count {
                let previous = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, diagonal + (a[i - 1] == b[j - 1] ? 0 : 1))
                diagonal = previous
            }
        }
        return 1 - Double(row[b.count]) / Double(max(a.count, b.count))
    }
}

extension Track {
    private static let song = "(?:song|track|tune|record|one|artist|band|singer)"
    private static let this = "(?:this|that|it|playing|on)"
    private static let question = Phrase("what(?:s| is)? (?:this |that )?\(song) (?:is |are )?\(this)(?: one)?(?: by)?"
        + "|(?:whats|what is) \(this)(?: \(song))?(?: called)?"
        + "|(?:(?:whats|what is) )?(?:the )?(?:name|title) of (?:this|that|the)(?: \(song))?|(?:song|track) (?:name|id|title)|title|track id|identify (?:this|that|it)(?: \(song))?|name (?:this|that) \(song)"
        + "|what am i (?:listening to|hearing)"
        + "|(?:whos|who is) (?:this|that|it|singing|playing|the \(song))(?: this| that| it)?(?: \(song))?(?: by)?"
        + "|who (?:sings|sang|plays|made|makes) (?:this|that|it)(?: \(song))?"
        + "|what (?:this|that|it)(?: \(song))? is(?: called)?|who (?:this|that|it) is(?: by)?"
        + "|(?:what|which) \(song) (?:is (?:on|playing)|are we (?:listening to|hearing))|what are we (?:listening to|hearing)"
        + "|hvad (?:er det(?: her)?(?: for (?:en sang|et nummer|noget))?|hedder (?:den|det|sangen|nummeret)(?: her)?(?: (?:sang|nummer))?|spiller (?:du|der)(?: lige)?(?: nu)?|(?:hører|lytter) (?:jeg|vi)(?: til)?)"
        + "|hvem (?:er (?:det|sangeren|kunstneren|bandet)(?: her)?|(?:er det der )?(?:synger|spiller)(?: (?:den|det|den her|sangen|her))?(?: lige)?(?: nu)?)|hvil(?:ken|ket) (?:sang|nummer) (?:er|spiller) (?:det|der|du)(?: her)?")

    /// “What song is this?” has one right answer, so it doesn't need a planner.
    static func isAskedFor(in utterance: String) -> Bool { question.matches(Direction.plain(utterance).joined(separator: " ")) }
}

/// Feedback on the song that is playing, such as “I love this one”. Without
/// this, “I like this song” searches for a song called “This Song”.
enum HeartCommand: Equatable {
    case love, remove, dislike
    /// “Unlike that last song”
    case removeBefore

    private static let song = "(?:this|it|that)(?: (?:one|song|track|tune|record))?"
    private static let den = "(?:den|denne|det|sangen|nummeret)(?: her| der)?(?: (?:sang|nummer))?"
    private static let removingBefore = Phrase("(?:unlike|unlove|unheart|unfavou?rite) (?:the |that )?(?:last|previous) (?:one|song|track)|(?:remove|take) (?:the |that )?(?:last|previous) (?:one|song|track) (?:from|off|out of) my (?:likes|loves|favou?rites|loved songs|liked songs)")
    private static let removing = Phrase("(?:unlike|unlove|unheart|unfavou?rite) \(song)|fjern (?:hjertet|den fra (?:mine )?(?:favoritter|likes|likede(?: sange)?))|(?:fjern|tag) \(den) (?:fra|af) (?:mine )?(?:favoritter|likes|likede(?: sange)?)"
        + "|(?:remove|take back|undo) (?:the |my |that )?(?:heart|like|love)(?: (?:from|on) \(song))?"
        + "|remove \(song) from my (?:likes|loves|favou?rites|loved songs|liked songs|library)")
    private static let disliking = Phrase("(?:i )?(?:really |just |absolutely )*(?:dont|do not|didnt) (?:really )?(?:like|love|want) \(song)(?: anymore)?"
        + "|(?:i )?(?:hate|dislike) \(song)|(?:im )?not (?:really )?(?:feeling|into) \(song)|jeg (?:hader|kan (?:virkelig |slet )?ikke (?:lide|fordrage|udstå|klare)) \(den)|(?:den|det)(?: her)? er (?:(?:så|virkelig|bare|lidt|for) )*(?:dårlig|elendig|kedelig|træls|irriterende|rædselsfuld)(?: sang)?")
    private static let loving = Phrase("(?:i )?(?:really |just |absolutely |totally )*(?:love|like|heart|favou?rite) \(song)"
        + "|(?:add|save|keep|bookmark|remember) \(song)(?: (?:to|in|among) (?:my |the )?(?:likes|loves|favou?rites|loved songs|liked songs|library))?(?: (?:for later|so .+))?|this is my (?:new )?(?:favou?rite(?: song)?|jam|song|anthem)|this (?:one |song )?is a keeper"
        + "|(?:føj|tilføj|læg|gem|husk) \(den)(?: (?:til|i|blandt) (?:mine )?(?:favoritter|yndlingssange|yndlings|likes|likede(?: sange)?|gemte(?: sange)?))?(?: (?:så|til senere).*)?|jeg (?:elsker|er vild med|kan (?:godt |virkelig |rigtig godt |ret godt )*lide) \(den)|like \(den)")

    init?(_ utterance: String) {
        let text = Direction.plain(utterance).joined(separator: " ")
        let ways: [(Phrase, HeartCommand)] = [(Self.removingBefore, .removeBefore), (Self.removing, .remove), (Self.disliking, .dislike), (Self.loving, .love)]
        guard let command = ways.first(where: { $0.0.matches(text) })?.1 else { return nil }
        self = command
    }
}

/// “No more of this artist tonight”, “never play this again”, “ikke mere Medina i
/// dag”, “no jazz”. Only what is meant for good is kept for good.
struct Exclusion: Equatable {
    enum Target: Equatable { case song, artist, named(String), styles([String]) }
    let target: Target
    let isForNow: Bool

    init(target: Target, isForNow: Bool) {
        self.target = target
        self.isForNow = isForNow
    }

    init?(_ utterance: String) {
        var text = Direction.plain(utterance).joined(separator: " ")
        for word in ["hey ", "ok ", "okay ", "please ", "can you ", "could you ", "can we ", "and ", "i said ", "i asked for ", "vil du ", "kan du ", "kan vi ", "jeg sagde ", "jeg bad om "] where text.hasPrefix(word) { text.removeFirst(word.count) }
        text.replace(#/^(?:take|leave|cut|throw|turn|switch) (.+) (?:out|off|away)$/#) { "remove \($0.1)" }
        // “Something without country”, “I'm tired of techno”, but not “that's not jazz” or “is there no jazz?”
        let without = Direction.judged(in: text) == nil && !Question.wantsAnswer(text) ? Direction.understand(text)?.onlyWithout : nil
        guard let verb = Self.verbs.first(where: { text.hasPrefix($0 + " ") }) else {
            guard let without else { return nil }
            (target, isForNow) = (.styles(without), true)
            return
        }
        text.removeFirst(verb.count + 1)
        var isForNow = false, isForGood = false
        // “Never play them again, please”
        while let end = Self.endings.first(where: { text.hasSuffix(" " + $0.words) }) {
            text.removeLast(end.words.count + 1)
            if end.isForNow == true { isForNow = true } else if end.isForNow == false { isForGood = true }
        }
        while let start = Self.starts.first(where: { text.hasPrefix($0 + " ") }) { text.removeFirst(start.count + 1) }
        if let styles = Self.styles(in: text) ?? without {
            target = .styles(styles)
            // Whoever has had enough of jazz today may want it next week.
            isForNow = isForNow || !isForGood && !Self.lasting.contains(verb)
        } else if Self.forStyles.contains(verb) {
            return nil
        } else if Self.songs.contains(text) {
            // “Stop playing this” and “don't play this” are about right now. “No, that one” isn't about leaving anything out.
            guard isForNow || isForGood || Self.stopping.contains(verb) else { return nil }
            target = .song
            isForNow = !isForGood
        } else if Self.artists.contains(text) {
            target = .artist
        } else {
            // A name that is out for good has a way of its own.
            guard isForNow, text.count >= 2, Direction.plain(text).count <= 5 else { return nil }
            target = .named(text)
        }
        self.isForNow = isForNow
    }

    /// “Jazz”, “any of that country music”, “rock or metal”. Nil when they name anything else.
    static func styles(in text: String) -> [String]? {
        let words = Direction.plain(text), found = StyleBook.find(in: words).sorted { $0.range.lowerBound < $1.range.lowerBound }
        // Ballads are slow songs of any style.
        guard !found.isEmpty, !found.contains(where: { $0.style.name == "ballad" }),
              words.indices.allSatisfy({ index in around.contains(words[index]) || found.contains { $0.range.contains(index) } }) else { return nil }
        // Whoever says rap hears rap.
        return found.map { words[$0.range] == ["rap"] ? "rap" : written[$0.style.name] ?? $0.style.name }
    }
    private static let written = ["r&b": "R&B", "k pop": "K-pop", "j pop": "J-pop", "edm": "EDM", "uk garage": "UK garage", "french house": "French house", "christmas": "Christmas music"]
    private static let around: Set<String> = ["a", "the", "this", "that", "all", "any", "some", "of", "more", "and", "or", "nor", "no", "music", "song", "songs", "tracks", "stuff",
                                              "og", "eller", "noget", "mere", "flere", "den", "det", "her", "der", "musik", "sange", "numre"]

    private static let stopping: Set<String> = ["dont play", "do not play", "stop playing", "quit playing", "spil ikke"]
    /// These are never about today only.
    private static let lasting: Set<String> = ["never ever play", "never play", "dont ever play", "never", "block", "ban", "hate", "dont like", "cant stand", "spil aldrig", "aldrig", "blokér", "bloker"]
    private static let verbs = [
        "no more", "never ever play", "never play", "never", "dont ever play", "dont play", "do not play", "stop playing", "quit playing", "skip everything", "skip anything", "skip all", "block", "ban", "leave out", "avoid", "no",
        "ikke mere", "ikke flere", "spil aldrig", "aldrig", "spil ikke", "undgå", "blokér", "bloker", "ingen"
    ] + forStyles
    /// “Stop the jazz” is clear. “Drop this band” is no reason to block it for good.
    private static let forStyles = ["stop", "turn off", "cut", "drop", "lose", "remove", "take out", "get rid of", "hate", "dont like", "cant stand", "sluk for", "fjern"]
    private static let endings: [(words: String, isForNow: Bool?)] = [
        ("tonight", true), ("today", true), ("this evening", true), ("for now", true), ("for a while", true), ("for a bit", true), ("right now", true), ("this time", true), ("i aften", true), ("i dag", true), ("lige nu", true), ("for nu", true), ("et stykke tid", true), ("for", nil),
        ("ever again", false), ("again", false), ("ever", false), ("anymore", false), ("any more", false), ("from now on", false), ("for good", false), ("permanently", false), ("forever", false), ("nogensinde", false), ("mere", false), ("igen", false), ("fra nu af", false), ("for altid", false), ("please", nil), ("tak", nil), ("ok", nil), ("play something else", nil), ("something else", nil), ("instead", nil), ("spil noget andet", nil), ("noget andet", nil)
    ]
    private static let starts = ["any more", "any", "more", "of", "songs by", "songs from", "music by", "music from", "anything by", "anything from", "everything by", "everything from", "stuff by", "tracks by", "by", "from", "sange af", "sange med", "musik af", "musik med", "noget med", "noget af", "med", "af", "fra", "mere"]
    static let songs: Set<String> = ["this", "that", "it", "this song", "that song", "the song", "this track", "that track", "this one", "that one", "this tune", "den", "den her", "denne", "denne sang", "den her sang", "det", "det her", "det her nummer", "sangen", "nummeret"]
    private static let artists: Set<String> = [
        "him", "her", "them", "these", "those", "these guys", "this artist", "that artist", "the artist", "this band", "that band", "the band", "this singer", "that singer", "the singer", "this guy", "that guy", "this group", "this woman", "this man",
        "ham", "hende", "dem", "kunstneren", "sangeren", "bandet", "den her kunstner", "denne kunstner", "det her band", "dette band"
    ]
}
