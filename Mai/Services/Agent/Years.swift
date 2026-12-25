import Foundation

/// “From before 1990”, “fra 2010 til 2015”, “for my mum, she's turning 60”. People make lists
/// for a year or a decade, and what's written down about each song keeps the rest honest.
struct Years: Equatable {
    let range: ClosedRange<Int>
    /// “Only” and “nothing newer than” hold until the listener lets go of them.
    var isRule = false
    /// What else they said about the music: “rock” in “rock from before 1980”.
    var music: String?
    let line: String
    private(set) var isYouth = false
    /// “1962” brought too little, so this is the years on both sides of it.
    var isAround = false

    /// Two years more on either side.
    var wider: Years? {
        guard range.count == 1 else { return nil }
        let year = range.lowerBound
        var years = Years(range: (year - 2)...(year + 2), line: "Around \(year), then.")
        (years.isRule, years.music, years.isAround) = (isRule, music, true)
        return years
    }

    /// They named their birth and not the year. Nobody has to say it, and it isn't kept.
    enum Unsaid: Equatable {
        case born, older
        case at(age: Int)

        /// The whole request, once they've answered.
        func request(_ answer: String) -> String? {
            guard let year = Years.year(in: answer) else { return nil }
            return switch self {
            case .born: "hits from \(year)"
            case .older: "music from before \(year)"
            case .at(let age): "hits from \(year + age)"
            }
        }
    }

    init?(_ utterance: String, now: Date = Date()) {
        let text = Direction.plain(utterance).joined(separator: " "), this = Calendar.current.component(.year, from: now)
        // “1979 by the Smashing Pumpkins” is a song, and a year somebody wrote something in is another matter.
        guard text.range(of: #"\b(?:by (?!(?:a )?(?:wom[ae]n|m[ae]n|female|male)\b)|written|recorded|skrevet|indspillet|called|remaster\w*|live)"#, options: .regularExpression) == nil else { return nil }
        // “80s music for my dad's 60th” has already said when.
        guard !text.split(separator: " ").contains(where: { Direction.understand("music " + $0)?.era != nil }) else { return nil }
        let isRule = text.range(of: #"\b(?:only|nothing|kun|intet|ikke noget|dont play anything|stick to|keep it to|hold dig til)\b"#, options: .regularExpression) != nil
        func find(_ pattern: String) -> (parts: [Int], rest: String)? {
            guard let regex = try? NSRegularExpression(pattern: "\\b" + pattern.replacingOccurrences(of: "YEAR", with: "((?:19[2-9]|20[0-4])\\d)") + "\\b"),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let all = Range(match.range, in: text) else { return nil }
            let parts = (1..<match.numberOfRanges).compactMap { Range(match.range(at: $0), in: text).flatMap { Self.number(String(text[$0])) } }
            return (parts, text.replacingCharacters(in: all, with: " "))
        }
        /// The words around the years have to be about music, or this is about something else.
        func kind(_ rest: String) -> String?? {
            var words = rest.split(separator: " ").map(String.init)
            words.removeAll { Self.around.contains($0) }
            if words.isEmpty { return .some(nil) }
            let left = words.joined(separator: " ")
            guard let steer = Direction.understand("music " + left), steer.era == nil else { return nil }
            return .some(left)
        }

        // Whoever it's for, the songs of their youth are the ones they know by heart.
        if let (parts, rest) = find(#"(?:my|our|a|an|the|min|mit|vores|en|et)?\s?(?:\w+ )?(?:dad|father|mum|mom|mother|mam|grand\w+|gran|nan|parents|in laws|uncle|aunt|boss|neighbour|wife|husband|far|mor|bedste\w*|mormor|morfar|farmor|farfar|onkel|tante|svigermor|svigerfar|forældre|chef|nabo|kone|mand)s?\b.*?\b(?:born|født)(?: in| i)? YEAR"#), let born = parts.first,
           Self.isAboutMusic(rest) {
            (range, line) = Self.youth(of: born, this)
            isYouth = true
            return
        }
        if let (parts, rest) = find(#"(\d{2}) ?(?:th|st|nd|rd|års)(?: birthday)?(?: ?fødselsdag)?(?: party| fest)?"#), let age = parts.first, (30...99).contains(age),
           text.range(of: #"birthday|fødselsdag|\b(?:dad|father|mum|mom|mother|grand\w+|gran|nan|parent|uncle|aunt|wife|husband|boss|friend|far|mor|\w*mor|\w*far|onkel|tante|kone|mand|chef|ven|veninde)s \d{2} ?(?:th|st|nd|rd|års)\b"#, options: .regularExpression) != nil, Self.isAboutMusic(rest) {
            (range, line) = Self.youth(of: this - age, this)
            isYouth = true
            return
        }
        if let (parts, rest) = find(#"(?:she|he|they|who|hun|han|der|som|dad|mum|mom|mother|father|grand\w+|mor|far|mormor|morfar|farmor|farfar)(?:s| is| are|re| er)?(?: turning| turns| fylder| bliver| almost| about| around| over| snart| næsten)? (\d{2})(?: years old| år gammel| år)?"#), let age = parts.first, (45...99).contains(age), Self.isAboutMusic(rest) {
            (range, line) = Self.youth(of: this - age, this)
            isYouth = true
            return
        }

        let found: (ClosedRange<Int>, String, String)? = {
            if let (parts, rest) = find(#"(?:when|da) (?:i|jeg) (?:was|var) (?:about |around |like |cirka |omkring )?(\d{1,2})\b.*?\b(?:born|født)(?: in| i)? YEAR"#), parts.count == 2, parts[0] <= this - parts[1] {
                return ((parts[0] + parts[1])...(parts[0] + parts[1]), rest, "\(parts[0] + parts[1]), when you were \(parts[0]).")
            }
            if let (parts, rest) = find(#"(?:from |between |fra |mellem )?YEAR (?:to |and |until |till |through |til |og )?YEAR"#), parts.count == 2, parts[0] < parts[1] {
                return (parts[0]...parts[1], rest, "\(parts[0]) to \(parts[1]). Got it.")
            }
            let born = #"(?:i was born |jeg blev født |me |mig |jeg )?(?:(?:and )?(?:i was |im |jeg er |jeg blev )?(?:born |from |født )?(?:in |i |fra )?)?"#
            if let (parts, rest) = find(#"(?:from |fra )?(?:nothing |not |no |intet |ikke |ikke noget )(?:newer than|later than|after|beyond|nyere end|efter|senere end) YEAR"#) ?? find(#"(?:up to|up until|until|no later than|til og med|senest fra) YEAR"#), let year = parts.first {
                return (1920...year, rest, "Nothing newer than \(year), then.")
            }
            if let (parts, rest) = find(#"(?:from |fra )?(?:nothing |not |no |intet |ikke |ikke noget )(?:older than|earlier than|before|ældre end|før) YEAR"#) ?? find(#"(?:since|siden) YEAR"#)
                ?? find(#"(?:from |fra )YEAR (?:on|onwards?|and (?:on|later|newer|up)|forwards?|to now|til now|until now|to today|og (?:frem|nyere|op)|til nu|til i dag)"#), let year = parts.first {
                return (year...this, rest, "Nothing older than \(year), then.")
            }
            if let (parts, rest) = find(#"(?:from |fra )?(?:before|older than|earlier than|prior to|pre|før|ældre end) "# + born + "YEAR"), let year = parts.first {
                return (1920...(year - 1), rest, "Nothing newer than \(year - 1), then.")
            }
            if let (parts, rest) = find(#"(?:from |fra )?(?:after|newer than|later than|post|efter|nyere end) YEAR"#), let year = parts.first, year < this {
                return ((year + 1)...this, rest, "Nothing older than \(year + 1), then.")
            }
            if let (parts, rest) = find(#"(?:from |in |of |fra |i )?(?:the |de |det )?(?:last|past|sidste|seneste) (\d{1,2}|two|three|four|five|six|seven|eight|nine|ten|to|tre|fire|fem|seks|syv|otte|ni|ti) (?:years|år)"#), let count = parts.first, (1...60).contains(count) {
                return ((this - count + 1)...this, rest, "Nothing older than \(this - count + 1), then.")
            }
            if let (parts, rest) = find(#"(\d{1,2}|ten|twenty|thirty|forty|fifty|ti|tyve|tredive|fyrre|halvtreds) (?:years ago|år siden)"#), let count = parts.first, (1...90).contains(count) {
                return ((this - count)...(this - count), rest, "\(this - count). Got it.")
            }
            if let (_, rest) = find(#"(?:from |fra )(?:last year|sidste år)"#) { return ((this - 1)...(this - 1), rest, "Last year’s, then.") }
            if let (parts, rest) = find(#"(?:the year |the day |året |den dag )?(?:i was born|jeg blev født|im born|jeg er født|born)(?: in| i)?(?: \d{1,2})?(?: \w+)? YEAR"#) ?? find(#"(?:from|in|of|fra|i|year|året|anno|årgang|summer of|sommeren) (?:the year |året |the summer of |the \w+ of )?YEAR"#)
                ?? find(#"YEAR(?= (?:hits?|songs|music|tunes|bangers|classics|sange|musik|hittene))"#), let year = parts.first, year <= this {
                return (year...year, rest, "\(year). Got it.")
            }
            return nil
        }()
        guard let found, case .some(let left) = kind(found.1) else { return nil }
        (range, line, self.isRule, self.music) = (found.0, isRule ? found.2.replacingOccurrences(of: ", then.", with: " from now on.") : found.2, isRule, left)
    }

    /// “The year I was born”, and no year. Nil when they said one, or meant something else.
    static func unsaid(in utterance: String) -> Unsaid? {
        let text = Direction.plain(utterance).joined(separator: " ")
        guard year(in: text) == nil else { return nil }
        if text.wholeMatch(of: /.*\b(?:music|songs?|hits?|something|anything|stuff|musik|sange|noget)\b.*\b(?:older than (?:me|i am)|from before i was born|before i was born|ældre end (?:mig|jeg er)|fra før jeg blev født)/) != nil { return .older }
        if text.wholeMatch(of: /.*\b(?:music|songs?|hits?|number one|no 1|something|charts?|big|popular|musik|sange|nummer et|noget|hittede)\b.*\b(?:the (?:year|day|month) i was born|when i was born|on my birthday|det år jeg blev født|den dag jeg blev født|da jeg blev født|fra mit fødselsår|my birth year)/) != nil { return .born }
        if let match = text.wholeMatch(of: /.*\b(?:music|songs?|hits?|something|big|popular|musik|sange|noget|hittede)\b.*\b(?:when i was|da jeg var) (?:about |around |like |cirka )?(?:(\d{1,2})|(a kid|a child|little|small|barn|lille)|(a teenager|a teen|in high school|young|teenager|ung|i gymnasiet))/) {
            return .at(age: match.output.1.flatMap { Int($0) } ?? (match.output.2 == nil ? 16 : 8))
        }
        return nil
    }

    /// “1991”, “91”, “in '85”.
    static func year(in text: String) -> Int? {
        let words = Direction.plain(text), this = Calendar.current.component(.year, from: Date())
        guard words.count <= 6 || words.contains(where: { $0.count == 4 && Int($0) != nil }) else { return nil }
        for (index, word) in words.enumerated() {
            guard let number = Int(word), word.count == 4 || word.count == 2 && (words.count <= 3 || index > 0 && ["in", "from", "born", "fra", "i", "født", "årgang"].contains(words[index - 1])) else { continue }
            let year = word.count == 4 ? number : number > this % 100 ? 1900 + number : 2000 + number
            if (1920...this).contains(year) { return year }
        }
        return nil
    }

    // MARK: - Lists

    /// Which playlists to ask for, and the years each one is about.
    var lists: [(name: String, span: ClosedRange<Int>)] {
        let decade = range.lowerBound / 10 * 10, around = Self.hits(of: decade)
        // Few have made one for 1962. The ones for the decade know a song or two.
        if range.count == 1 { return [("\(range.lowerBound) hits", range), ("\(range.lowerBound)", range), ("best of \(range.lowerBound)", range), (around, decade...(decade + 9))] }
        // The decade, and every other year of it.
        if isYouth { return [(around, decade...(decade + 9))] + stride(from: range.lowerBound + 1, through: range.upperBound, by: 2).map { ("\($0) hits", $0...$0) } }
        if range.count <= 5, !isAround { return range.map { ("\($0) hits", $0...$0) } }
        if isAround { return stride(from: max(decade, 1950), through: range.upperBound / 10 * 10, by: 10).map { (Self.hits(of: $0), $0...($0 + 9)) } }
        let first = max(range.lowerBound, 1950) / 10 * 10, decades = stride(from: first, through: max(first, range.upperBound / 10 * 10), by: 10).map { $0...($0 + 9) }
        // Half a year of the nineties isn't worth asking for.
        let worthwhile = decades.filter { $0.clamped(to: range).count >= 3 || decades.count == 1 }
        // “Before 1990” is mostly the three decades before it.
        return worthwhile.suffix(range.lowerBound <= 1920 ? 3 : 5).map { (Self.hits(of: $0.lowerBound), $0) }
    }

    /// “2000s hits” is what Lagos calls its lists. The ones called “00s” have the songs from everywhere else.
    static func hits(of decade: Int) -> String { decade == 2000 ? "00s hits" : decade < 2000 ? "\(decade % 100)s hits" : "\(decade)s hits" }

    /// What people call the time, for the music that comes after the lists.
    var era: String {
        let year = range.count == 1 ? range.lowerBound : range.lowerBound <= 1920 ? max(1950, range.upperBound - 4) : (range.lowerBound + min(range.upperBound, range.lowerBound + 8)) / 2, decade = year / 10 * 10
        return decade < 2000 ? "\(decade % 100)s" : "\(decade)s"
    }

    /// “80s”, “2010s” or “2026”.
    static func span(of era: String) -> ClosedRange<Int>? {
        guard let number = Int(era.prefix { $0.isNumber }) else { return nil }
        let first = number < 100 ? 1900 + number : number
        return era.hasSuffix("s") ? first...(first + 9) : first...first
    }

    /// Songs from the turn of the year are on both lists.
    func fits(_ released: Int?, on list: ClosedRange<Int>) -> Bool {
        // Somebody who was twenty in 1976 danced to all of the seventies.
        if isYouth { return released.map { (range.lowerBound - 2...range.upperBound + 2).contains($0) } ?? list.overlaps(range) }
        guard let released else { return !isRule && list.clamped(to: range) == list }
        return range.contains(released) || range.count == 1 && !isRule && abs(released - range.lowerBound) == 1
    }

    // MARK: - Words

    private init(range: ClosedRange<Int>, line: String) { (self.range, self.line) = (range, line) }

    init(_ range: ClosedRange<Int>) { self.init(range: range, line: range.count == 1 ? "\(range.lowerBound). Got it." : "\(range.lowerBound) to \(range.upperBound). Got it.") }

    private static func youth(of born: Int, _ this: Int) -> (ClosedRange<Int>, String) {
        let from = min(born + 14, this - 5), to = min(born + 20, this)
        return (from...to, "The songs of \(from) to \(to), then. Nobody forgets those.")
    }

    /// “En 70 års fødselsdag, spil noget de kan danse til”: the first half says what to play.
    static func isForSomebody(_ utterance: String) -> Bool { Years(utterance)?.isYouth == true }

    private static func isAboutMusic(_ rest: String) -> Bool {
        guard !rest.contains("birthday song"), Direction.understand("music " + rest)?.era == nil else { return false }
        return rest.range(of: #"\b(?:play|music|songs?|something|playlist|mix|party|put on|find|what|for|musik|sange?|noget|spil|fest|til|sæt|hvad)\b"#, options: .regularExpression) != nil
    }

    private static func number(_ word: String) -> Int? {
        Int(word) ?? ["two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50,
                      "to": 2, "tre": 3, "fire": 4, "fem": 5, "seks": 6, "syv": 7, "otte": 8, "ni": 9, "ti": 10, "tyve": 20, "tredive": 30, "fyrre": 40, "halvtreds": 50][word]
    }

    /// Words that ask for music and say nothing about it.
    private static let around: Set<String> = [
        "please", "can", "could", "you", "play", "put", "on", "give", "me", "us", "i", "we", "want", "wanna", "need", "to", "hear", "listen", "some", "something", "anything", "nothing", "only", "just", "the", "a", "all", "any", "music", "songs", "song", "tracks", "tunes",
        "hits", "hit", "stuff", "what", "was", "were", "is", "big", "popular", "then", "back", "that", "came", "out", "from", "of", "in", "year", "number", "one", "ones", "no", "1", "now", "for", "lets", "stick", "keep", "it", "and", "but", "not", "dont", "best", "top", "biggest", "greatest", "charts", "released",
        "people", "listening", "dancing", "day", "born", "im", "my", "with", "go", "time", "how", "about", "like", "sounds", "ok", "okay", "thanks", "tonight", "today",
        "tak", "kan", "du", "spil", "sæt", "på", "giv", "mig", "os", "jeg", "vi", "vil", "gerne", "have", "høre", "noget", "nogle", "kun", "intet", "ikke", "musik", "sange", "numre", "hvad", "hittede", "det", "der", "de", "er", "var", "fra", "dengang", "bedste", "største", "og", "men", "blev", "født", "året", "år", "lad", "hits"
    ]
}
