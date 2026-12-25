import Foundation

enum RecallIntent: Sendable {
    case find(RecallQuery)
    case neighbor(Int)
    case choose(Int), other, dismiss
    case play(Int?), queue(Int?)

    static func parse(_ words: String, showingResults: Bool = false,
                      now: Date = Date(), calendar: Calendar = .current) -> Self? {
        guard !words.isEmpty, words.utf8.count <= 1024 else { return nil }
        let tokens = RecallQuery.tokens(words)
        if showingResults, let reply = reply(tokens) {
            switch reply {
            case .play, .queue:
                if words.contains(where: { "\"“”‘’'«»?".contains($0) }) { return .dismiss }
            default: break
            }
            return reply
        }
        guard let query = RecallQuery(tokens, now: now, calendar: calendar) else { return nil }
        if let step = query.step, query.names.isEmpty, query.clues.isEmpty, !query.first {
            if !showingResults && step == -1 { return nil }
            return .neighbor(step)
        }
        return .find(query)
    }

    /// Whole utterances only. A quoted command or a negation must never become consent.
    private static func reply(_ words: [String]) -> Self? {
        var text = words.joined(separator: " ")
        for prefix in ["okay ", "ok ", "yes ", "yeah ", "ja ", "please "] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
        }
        for suffix in [" please", " tak"] where text.hasSuffix(suffix) { text.removeLast(suffix.count) }
        switch text {
        case "none of those", "none of them", "neither", "not these", "not that", "no", "never mind",
             "ingen af dem", "ingen af de tre", "nej", "glem det", "ikke den": return .dismiss
        case "the other one", "the other", "other one", "no the other one", "den anden i stedet": return .other
        case "play that", "play it", "play that one", "play this one", "spil den", "afspil den": return .play(nil)
        case "queue that", "queue it", "queue that one", "queue this one", "sæt den i kø", "i kø med den": return .queue(nil)
        default: break
        }
        let affirmative = text
        for prefix in ["no ", "nej ", "i meant ", "jeg mente ", "what about ", "and "] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
        }
        switch text {
        case "the one right after", "the one right after that", "the one after that", "the one after it",
             "the one after", "the next one", "right after", "after that", "den efter", "den lige efter",
             "den bagefter", "den der kom efter", "den næste": return .neighbor(1)
        case "the one before", "the one before that", "the one right before", "the one before it",
             "right before", "before that", "den før", "den lige før", "den inden": return .neighbor(-1)
        default: break
        }
        let ordinals = [
            ["the first", "the first one", "first", "first one", "number one", "1", "den første", "nummer et"],
            ["the second", "the second one", "second", "second one", "number two", "2", "den anden", "nummer to"],
            ["the third", "the third one", "third", "third one", "number three", "3", "den tredje", "nummer tre"]
        ]
        for (index, options) in ordinals.enumerated() {
            if options.contains(text) { return .choose(index) }
            // Only the original affirmative wording may contain a transport verb.
            guard text == affirmative else { continue }
            for option in options {
                if text == "play " + option || text == "spil " + option { return .play(index) }
                if text == "queue " + option || text == "sæt " + option + " i kø" { return .queue(index) }
            }
        }
        return nil
    }
}

struct RecallQuery: Sendable {
    var range: Range<Date>?
    var hours: Range<Int>?
    var step: Int?
    var first = false
    var liked = false
    var hearted = false
    var replayed = false
    var times: Int?
    var consecutive = false
    var requested = false
    var skipped = false
    var danish = false
    var names: [String] = []
    var clues: Set<String> = []
    var lyrics = false
    /// “Play that Daft Punk song from yesterday” has already said what to do with it.
    var isCommand = false

    func covers(_ date: Date, calendar: Calendar = .current) -> Bool {
        range?.contains(date) ?? true && hours?.contains(calendar.component(.hour, from: date)) ?? true
    }

    static func tokens(_ text: String) -> [String] {
        var plain = text.lowercased()
        if plain.contains("&") { plain = plain.replacingOccurrences(of: "r&b", with: "rnb") }
        if plain.contains("'") || plain.contains("’") { plain.removeAll { $0 == "'" || $0 == "’" } }
        return plain.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    init?(_ words: [String], now: Date, calendar: Calendar) {
        guard words.count >= 2 else { return nil }
        let set = Set(words)
        func any(_ tokens: String...) -> Bool { !set.isDisjoint(with: tokens) }
        let phrases = Self.phrases(words)
        func has(_ phrase: String) -> Bool { phrases.contains(phrase) }
        let past = any("played", "heard", "hearing", "listened", "spun", "liked", "loved", "hearted", "skipped", "requested",
                       "hørte", "lyttede", "spillede", "elskede", "likede", "sprang", "bad", "gav", "satte")
        let asks = any("what", "which", "who", "when", "name", "find", "remember", "hvad", "hvilken", "hvilket", "hvem", "huske", "hed")
        let points = any("one", "song", "tune", "track", "record", "something", "that", "thing", "den", "det", "nummer", "sang", "nummeret")
        let when = any("yesterday", "last", "earlier", "ago", "sidste", "går", "forgårs", "siden", "torsdags",
                       "mandags", "tirsdags", "onsdags", "fredags", "lørdags", "søndags", "morges")
            || words.contains(where: { Self.weekdays[$0] != nil }) || has("this week") || has("this morning")
            || has("i dag") || has("denne uge") || has("i nat") || has("i weekenden") || has("the other day") || any("forleden")
        let order = any("before", "after", "followed", "før", "efter", "inden")
            && (any("came", "did", "was", "followed", "kom", "spillede", "hørte", "heard", "played")
                || has("one before") || has("one after") || has("den før") || has("den efter"))
        guard past || when || order else { return nil }
        // “Sounds like the seventies but was made last year” is about the record, not about the listener.
        guard !any("already", "stop", "dont", "never", "why", "hvorfor", "altid", "aldrig", "tomorrow", "made", "released", "recorded", "sounds", "sounding", "udgivet", "indspillet", "lavet", "lyder"),
              !any("again") || has("again and again"),
              !has("before this"), !has("efter denne"), !has("for tomorrow"), !has("i morgen") else { return nil }
        let music = any("song","songs","track","music","tune","record","nummer","sang","sangen","nummeret")
            || words.contains(where: { Self.labels[$0] != nil })
        let recall = past || order || any("did","was","were","var","hed","heard","lyttede","heart","hjerte")
            || has("i had") || has("we had") || has("on repeat") || has("went back")
            || any("ago","siden","had") || (when && points && any("from","fra"))
            || has("the one") || has("den jeg") || has("i går") || has("last week") || has("sidste uge")
        guard recall && (music || past || order || points || has("did i play") || has("did you play")
                         || has("did i hear") || has("did i heart") || has("did i skip") || has("did i listen")
                         || has("what did i") || has("what did we") || has("what did you") || has("hvad hed")) else { return nil }
        guard !has("the same song"), !has("den samme"), !has("like yesterday"), !has("som i går"),
              !has("last song"), !has("last track"), !has("last one"), !has("previous song") else { return nil }
        let command = ["play","queue","spil","afspil","put","start"].contains(words.first ?? "") || has("can you play")
        if command && !(points && (past || any("ago", "siden", "forleden") || has("other day")
                                   || has("from last") || has("from yesterday") || has("fra i") || has("fra sidste"))) {
            return nil
        }
        isCommand = command
        guard (asks || points || has("i had") || has("jeg hørte") || has("i heard") || has("i liked") || has("we heard")),
              when || (order && asks) || (past && points && (asks || words.count >= 5)) else { return nil }
        if order {
            step = any("before", "før", "inden") ? -1 : 1
            if !when && !past && !any("came", "followed", "kom", "play") && words.count < 6 { return nil }
        }
        danish = any("hvad","hvilken","hvilket","jeg","den","det","hørte","sidste","går","nummeret","torsdags")
        first = any("first","første")
        hearted = any("hearted","heart","hjerte","hjertet")
        liked = hearted || any("loved","liked","elskede","likede") || has("rigtig godt lide") || has("did i like")
        requested = any("requested","asked","ask","bad")
        skipped = any("skipped","skip","skippede") || has("sprang over")
        consecutive = has("in a row") || has("efter hinanden")
        if any("twice") { times = 2 }
        for (i, word) in words.enumerated() where i > 0 && ["times","gange"].contains(word) {
            times = Self.number(words[i - 1])
        }
        replayed = times != nil || any("replayed","kept","repeat","repeatedly","begge","både")
            || has("igen og igen") || has("again and again") || has("flere gange")
        if consecutive { step = nil }
        lyrics = has("the words") || any("lyrics","ordene","teksten")
        range = Self.dates(words, phrases: phrases, now: now, calendar: calendar)
        if any("morning","morges","morgen","formiddag","morgenen") { hours = 5..<12 }
        if any("afternoon","eftermiddag","eftermiddags") { hours = 12..<18 }
        if any("evening","night","aften","aftes","aftenen","nat") { hours = 18..<24 }
        if has("last night") || has("i nat") {
            let today = calendar.startOfDay(for: now)
            if let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
               let from = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: yesterday),
               let to = calendar.date(bySettingHour: 5, minute: 0, second: 0, of: today) {
                range = from..<to
                hours = nil
            }
        }
        // Keep immediate "what was that?" and ordinary steering with FollowUp.
        guard range != nil || step != nil || liked || replayed || requested || skipped || has("i heard") || has("jeg hørte") else { return nil }
        if has("hip hop") { clues.insert("hip hop") }
        if has("went back") { liked = true }
        for word in words {
            if let clue = Self.labels[word] { clues.insert(clue) }
            else if !Self.filler.contains(word), Self.weekdays[word] == nil, Self.number(word) == nil {
                names.append(word)
            }
        }
    }

    static let weekdays = [
        "sunday":1, "søndag":1, "søndags":1, "monday":2, "mandag":2, "mandags":2,
        "tuesday":3, "tirsdag":3, "tirsdags":3, "wednesday":4, "onsdag":4, "onsdags":4,
        "thursday":5, "torsdag":5, "torsdags":5, "friday":6, "fredag":6, "fredags":6,
        "saturday":7, "lørdag":7, "lørdags":7
    ]

    private static func number(_ word: String) -> Int? {
        switch word {
        case "one", "en": 1
        case "two", "to": 2
        case "three", "tre": 3
        case "four", "fire": 4
        case "five", "fem": 5
        case "six", "seks": 6
        case "seven", "syv": 7
        case "eight", "otte": 8
        case "nine", "ni": 9
        case "ten", "ti": 10
        default: Int(word).flatMap { (1...999).contains($0) ? $0 : nil }
        }
    }

    private static func phrases(_ words: [String]) -> Set<String> {
        var result = Set(words)
        for i in words.indices where i > 0 {
            let pair = words[i - 1] + " " + words[i]
            result.insert(pair)
            if i >= 2 { result.insert(words[i - 2] + " " + pair) }
        }
        return result
    }

    private static func dates(_ words: [String], phrases: Set<String>, now: Date, calendar c: Calendar) -> Range<Date>? {
        func has(_ phrase: String) -> Bool { phrases.contains(phrase) }
        let today = c.startOfDay(for: now)
        func shift(_ date: Date, _ days: Int) -> Date { c.date(byAdding: .day, value: days, to: date) ?? date }
        func day(_ offset: Int) -> Range<Date> { shift(today, offset)..<shift(today, offset + 1) }
        if has("yesterday") || has("i går") { return day(-1) }
        if has("forgårs") { return day(-2) }
        if has("the other day") || has("forleden") { return shift(today, -7)..<today }
        if has("this morning") || has("i morges") || has("today") || has("i dag") { return day(0) }
        if has("ago") || has("siden") {
            for (i, word) in words.enumerated() where i > 0 {
                let n = number(words[i-1]) ?? 1
                // “A few days ago” is somewhere in the last week, not yesterday.
                let reach = words[max(0, i - 2)..<i].lazy.compactMap { ["few": 7, "nogle": 7, "couple": 4, "par": 4][$0] }.first
                if let reach {
                    if ["days", "dage"].contains(word) { return shift(today, -reach)..<today }
                    if ["weeks", "uger"].contains(word) { return shift(today, -7 * reach / 2)..<shift(today, -6) }
                }
                switch word {
                case "days","day","dag","dage": return day(-n)
                case "week","weeks","uge","uger": return day(-7*n)
                case "month","months","måned","måneder":
                    if let date = c.date(byAdding: .month, value: -n, to: today) { return date..<shift(date, 1) }
                default: continue
                }
            }
        }
        for (unit,en,da) in [(Calendar.Component.month, "last month", "sidste måned"), (.year,"last year","sidste år")] {
            if has(en) || has(da), let previous = c.date(byAdding: unit, value: -1, to: today),
               let period = c.dateInterval(of: unit, for: previous) { return period.start..<period.end }
        }
        if has("last seven days") || has("last 7 days") || has("sidste syv dage") { return shift(today,-6)..<shift(today,1) }
        if has("weekend") || has("weekenden") {
            if let interval = c.nextWeekend(startingAfter: now, direction: .backward) {
                return interval.start..<interval.end
            }
        }
        let namedPreviousWeek = zip(words, words.dropFirst()).contains {
            ($0 == "last" || $0 == "sidste") && weekdays[$1] != nil
        }
        let last = has("last week") || has("sidste uge") || namedPreviousWeek
        let this = has("this week") || has("denne uge")
        let week = c.dateInterval(of: .weekOfYear, for: shift(today, last ? -7 : 0))?.start
        let days = words.compactMap { weekdays[$0] }
        if let weekday = days.first {
            if days.count == 2, Set(days) == [7,1], let interval = c.nextWeekend(startingAfter: now, direction: .backward) {
                return interval.start..<interval.end
            }
            if last || this, let week {
                let start = shift(week, (weekday - c.firstWeekday + 7) % 7)
                return start..<shift(start,1)
            }
            let delta = (c.component(.weekday, from: today) - weekday + 7) % 7
            return day(delta == 0 ? -7 : -delta)
        }
        if last || this, let week { return week..<shift(week,7) }
        return nil
    }
}
