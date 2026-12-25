import Foundation

/// What people say to any player, in English and Danish. Each has one right
/// answer, so no planner gets to guess.
enum PlayerCommand: Equatable {
    /// Seconds from here, back when negative.
    case skip(by: Double)
    case jump(to: Double)
    case stop(in: Double)
    case stopAfterSong
    /// “Cancel the timer”
    case keepGoing
    case repeatSong(Bool)
    case shuffle
    case volume(up: Bool)
    /// From silence at 0 to all the way up at 1. Eleven is a joke, and it goes there.
    case volumeAt(Double)
    case pause, resume, next
    /// “Skip two songs”, “go back three songs”
    case advance(Int), back(Int)
    /// “Shh.” Quiet, without a word about it.
    case hush
    /// “Don't skip this”
    case stay
    /// “Skip to the chorus”
    case chorus
    /// “What are the next five?”
    case names(Int)
    case removeNext, clearQueue, lastFirst, swapNext
    /// “Take number three out of the queue”, “play the fourth one on the list”. Minus one is the last.
    case removeNumber(Int), playNumber(Int), removeFew(Int)
    /// “No more of him in the queue”
    case removeArtist
    case queueLength
    /// “Two more songs and then stop”
    case stopAfter(songs: Int)
    /// How long until the music stops, and until the song does.
    case timeLeft, songLeft
    /// “Stop when the album ends”
    case stopAfterQueue
    /// “A timer for the eggs, six minutes”: the music goes on, and Juju says when.
    case timer(Double)
    case addTime(Double)
    /// Seconds before the song ends, and how far into it.
    case fromEnd(Double), share(Double)

    /// Only model tool values, never listener text.
    init?(value: String) {
        let parts = value.split(separator: " ", maxSplits: 1)
        guard let action = parts.first else { return nil }
        let arg = parts.count == 2 ? String(parts[1]) : ""
        let count = (Double(arg) ?? Self.numbers[arg] ?? Self.ordinals[arg])
            .flatMap(Int.init(exactly:)).flatMap { (1...50).contains($0) ? $0 : nil }
        let number = Double(arg) ?? Self.seconds(arg)
        let time = number.flatMap { (0...86400).contains($0) ? $0 : nil }
        switch action {
        case "shuffle": self = .shuffle
        case "repeatSong": guard let flag = Bool(arg) else { return nil }; self = .repeatSong(flag)
        case "queueLength": self = .queueLength
        case "lastFirst": self = .lastFirst
        case "swapNext": self = .swapNext
        case "names": self = .names(min(count ?? 5, 8))
        case "chorus": self = .chorus
        case "stopAfterSong": self = .stopAfterSong
        case "stopAfterQueue": self = .stopAfterQueue
        case "keepGoing": self = .keepGoing
        case "timeLeft": self = .timeLeft
        case "songLeft": self = .songLeft
        case "removeNext": self = .removeNext
        case "removeArtist": self = .removeArtist
        case "clearQueue": self = .clearQueue
        case "playNumber", "removeNumber":
            guard let index = count ?? (arg == "-1" || arg == "last" ? -1 : nil) else { return nil }
            self = action == "playNumber" ? .playNumber(index) : .removeNumber(index)
        case "advance": guard let count else { return nil }; self = .advance(count)
        case "back": guard let count else { return nil }; self = .back(count)
        case "removeFew": guard let count else { return nil }; self = .removeFew(count)
        case "stopAfter": guard let count else { return nil }; self = .stopAfter(songs: count)
        case "stop": guard let time, time > 0 else { return nil }; self = .stop(in: time)
        case "timer": guard let time, time > 0 else { return nil }; self = .timer(time)
        case "addTime": guard let time, time > 0 else { return nil }; self = .addTime(time)
        case "skip": guard let number, abs(number) <= 86400 else { return nil }; self = .skip(by: number)
        case "jump": guard let time else { return nil }; self = .jump(to: time)
        case "fromEnd": guard let time else { return nil }; self = .fromEnd(time)
        case "share": guard let time, time <= 1 else { return nil }; self = .share(time)
        case "volumeAt": guard let time, time <= 1.1 else { return nil }; self = .volumeAt(time)
        case "stay": self = .stay
        default: return nil
        }
    }

    init?(_ utterance: String) {
        let plain = Direction.plain(utterance).joined(separator: " ")
        // “Skipppp”, “or just pause”, “five more minutes”
        let text = plain.replacing(#/(\p{L})\1{2,}/#) { String($0.output.1) }.replacing(#/^(?:(?:or|just|bare|lige|and|og|so|så|now|nu|eller) )+/#, with: "")
            .replacing(#/ (?:more|extra) (minutes?|mins?|hours?)$/#) { " \($0.output.1) more" }
        func seconds(_ phrase: Phrase) -> Double? { phrase.capture(text).flatMap(Self.seconds) }
        func count(_ phrase: Phrase) -> Int? { phrase.capture(text).flatMap(Self.number) }
        if text != plain, Self.skipOnly.matches(text) { self = .next; return }
        if text != plain, Self.stopOnly.matches(text) { self = .pause; return }

        if let time = Self.position.capture(text) {
            let parts = time.split(separator: " ").compactMap { Double($0) }
            if parts.count == 2, parts[1] < 60 { self = .jump(to: parts[0] * 60 + parts[1]); return }
        }
        if let time = seconds(Self.positionInWords) { self = .jump(to: time); return }
        if let time = seconds(Self.back) { self = .skip(by: -time); return }
        if let time = seconds(Self.forward) { self = .skip(by: time); return }
        if Self.backABit.matches(text) { self = .skip(by: -15); return }
        if Self.forwardABit.matches(text) { self = .skip(by: 30); return }
        if let time = seconds(Self.timer) { self = .stop(in: time); return }
        if let time = Self.kitchenTimer.capture(text).flatMap(Self.lastSeconds) { self = .timer(time); return }
        if let time = seconds(Self.moreTime) { self = .addTime(time); return }
        if let time = seconds(Self.lastPart) { self = .fromEnd(time); return }
        if let level = Self.level(in: text) { self = .volumeAt(level); return }
        if let number = count(Self.nthPlayed), number != 0, number <= 50 { self = .playNumber(number); return }
        if let number = count(Self.nthOut), number != 0, number <= 50 { self = .removeNumber(number); return }
        if let songs = count(Self.fewOut), (1...20).contains(songs) { self = songs == 1 ? .removeNext : .removeFew(songs); return }
        if let songs = count(Self.fewAhead), (1...20).contains(songs) { self = songs == 1 ? .next : .advance(songs); return }
        if let songs = count(Self.fewBack), (1...12).contains(songs) { self = .back(songs); return }
        if let songs = count(Self.nextFew), songs > 1 { self = .names(min(songs, 8)); return }
        if let songs = count(Self.lastFew), (1...50).contains(songs) { self = songs == 1 ? .stopAfterSong : .stopAfter(songs: songs); return }
        if let songs = count(Self.fewMore), (2...50).contains(songs) { self = .stopAfter(songs: songs); return }
        let simple: [(Phrase, PlayerCommand)] = [
            (Self.noTimer, .keepGoing), (Self.hushed, .hush), (Self.staying, .stay), (Self.paused, .pause), (Self.waiting, .pause), (Self.resumed, .resume), (Self.goingOn, .resume), (Self.skipped, .next), (Self.movingOn, .next), (Self.toChorus, .chorus), (Self.wholeQueue, .names(5)),
            (Self.noNext, .removeNext), (Self.noQueue, .clearQueue), (Self.lastUp, .lastFirst), (Self.swapped, .swapNext), (Self.untilEnd, .timeLeft), (Self.untilSongEnd, .songLeft),
            (Self.noneByThem, .removeArtist), (Self.howMany, .queueLength), (Self.isLinedUp, .names(5)), (Self.afterQueue, .stopAfterQueue), (Self.nearEnd, .fromEnd(20)), (Self.halfway, .share(0.5)),
            (Self.afterSong, .stopAfterSong),
            (Self.repeatOff, .repeatSong(false)), (Self.repeatOn, .repeatSong(true)), (Self.mixed, .shuffle),
            (Self.louder, .volume(up: true)), (Self.quieter, .volume(up: false))
        ]
        guard let command = simple.first(where: { $0.0.matches(text) })?.1 else { return nil }
        self = command
    }

    // MARK: - Time

    private static let units: [String: Double] = {
        var units: [String: Double] = [:]
        for (names, seconds) in [("second seconds sec secs sekund sekunder", 1.0), ("minute minutes min mins minut minutter", 60), ("hour hours time timer", 3600)] {
            for name in names.split(separator: " ") { units[String(name)] = seconds }
        }
        return units
    }()
    private static let wholes: [String: Double] = [
        "half an hour": 1800, "a half hour": 1800, "half hour": 1800, "en halv time": 1800, "halv time": 1800, "half a minute": 30, "et halvt minut": 30,
        "a quarter of an hour": 900, "quarter of an hour": 900, "et kvarter": 900, "kvarter": 900, "three quarters of an hour": 2700, "tre kvarter": 2700,
        "an hour and a half": 5400, "a hour and a half": 5400, "halvanden time": 5400
    ]
    /// One to ninety-nine, in English and Danish.
    static let numbers: [String: Double] = {
        var numbers: [String: Double] = ["a": 1, "an": 1, "et": 1, "couple": 2, "a couple": 2, "couple of": 2, "a couple of": 2, "par": 2, "et par": 2, "few": 3, "a few": 3, "another": 1, "endnu en": 1]
        for (small, tens, isDanish) in [
            ("one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen",
             "twenty thirty forty fifty sixty seventy eighty ninety", false),
            ("en to tre fire fem seks syv otte ni ti elleve tolv tretten fjorten femten seksten sytten atten nitten",
             "tyve tredive fyrre halvtreds tres halvfjerds firs halvfems", true)
        ] {
            let small = small.split(separator: " ")
            for (index, name) in small.enumerated() { numbers[String(name)] = Double(index + 1) }
            for (index, ten) in tens.split(separator: " ").enumerated() {
                let value = Double(index + 2) * 10
                numbers[String(ten)] = value
                for (one, name) in small.prefix(9).enumerated() { numbers[isDanish ? "\(name)og\(ten)" : "\(ten) \(name)"] = value + Double(one + 1) }
            }
        }
        return numbers
    }()

    private static let ordinals: [String: Double] = {
        var ordinals: [String: Double] = ["last": -1, "sidste": -1, "andet": 2]
        for names in ["first second third fourth fifth sixth seventh eighth ninth tenth", "første anden tredje fjerde femte sjette syvende ottende niende tiende", "1st 2nd 3rd 4th 5th 6th 7th 8th 9th 10th"] {
            for (index, name) in names.split(separator: " ").enumerated() { ordinals[String(name)] = Double(index + 1) }
        }
        return ordinals
    }()
    /// “Three”, “3”, “third” and “tredje”
    static func number(_ word: String) -> Int? { (Double(word) ?? numbers[word] ?? ordinals[word]).map(Int.init) }

    /// “Half an hour”, “90 seconds”, “et kvarter”, “an hour and ten minutes”, “two minutes and six seconds”
    static func seconds(_ text: String) -> Double? {
        if let whole = wholes[text] { return whole }
        var words = text.split(separator: " ").map(String.init)
        if let unit = words.dropLast().firstIndex(where: { (units[$0] ?? 0) >= 60 }), unit > 0, let size = units[words[unit]] {
            var rest = words[(unit + 1)...]
            if rest.first == "and" || rest.first == "og" { rest.removeFirst() }
            guard let whole = seconds(words[...unit].joined(separator: " ")), let more = seconds(rest.joined(separator: " ")), more < size else { return nil }
            return whole + more
        }
        guard let unit = words.popLast(), let length = units[unit], !words.isEmpty else { return nil }
        var amount = words.joined(separator: " ")
        // “One time” isn't an hour. “En time” is.
        if unit == "time" || unit == "timer", ["a", "an", "one"].contains(amount) { return nil }
        var half = 0.0
        for ending in [" and a half", " og en halv", " 5"] where amount.hasSuffix(ending) && (ending != " 5" || Double(words[0]) != nil) {
            amount.removeLast(ending.count)
            half = 0.5
        }
        guard let count = Double(amount) ?? numbers[amount], count > 0 else { return nil }
        return (count + half) * length
    }

    // MARK: - Phrases

    private static let unit = "(?:seconds?|secs?|sekund(?:er)?|minutes?|mins?|minut(?:ter)?|hours?|timer?|kvarter|hour and a half)"
    private static let span = "((?:[\\p{L}\\d]+ ){0,6}\(unit))"
    private static let it = "(?:it|this|that|the (?:song|music|sound|volume|track))"
    private static let bit = "(?: a (?:bit|little|lot|notch|tad)| lidt| meget)?"

    private static let position = Phrase("(?:(?:go|skip|jump|move|play|start|spol|hop)(?: \(it))?(?: ahead| forward| back| frem| tilbage)?|back|tilbage) (?:to|from|at|til|fra) (\\d{1,2} \\d{2})")
    private static let positionInWords = Phrase("(?:go|skip|jump|move|spol|hop)(?: \(it))?(?: ahead| forward| back| frem| tilbage)? (?:to|til) \(span)(?: in)?")
    private static let back = Phrase("(?:rewind|(?:go|skip|jump|move) back|(?:spol|hop) tilbage)(?: \(it))?(?: by| med)? \(span)|(?:go|skip|jump|move|spol|hop) \(span) (?:back|backwards?|tilbage)")
    private static let forward = Phrase("(?:fast ?forward|(?:skip|jump|go|move)(?: ahead| forward)?|(?:spol|hop)(?: frem| fremad)?)(?: \(it))?(?: by| med)? \(span)(?: ahead| forward| frem| fremad| in)?")
    private static let backABit = Phrase("(?:rewind|(?:skip|jump) back|(?:spol|hop)(?: lidt)? tilbage)\(bit)|go back\(bit.dropLast())")
    private static let forwardABit = Phrase("(?:fast ?forward|(?:skip|jump) (?:ahead|forward)|(?:spol|hop)(?: lidt)? frem(?:ad)?)(?: \(it))?\(bit)")

    private static let timer = Phrase("(?:stop|pause|(?:turn|switch) (?:\(it) )?off|shut (?:down|off)|sluk|stands)(?: \(it)| playing| musikken| for musikken| det hele| yourself)? (?:in|after|om|efter) \(span)"
        + "|(?:set |start |put on |sæt )?(?:a |the |en )?sleep ?timer(?: for| to| on| in| på| til)? \(span)|(?:go to )?sleep in \(span)")
    private static let afterSong = Phrase("(?:stop|pause|turn off|sluk|stands)(?: \(it)| playing| musikken)? (?:after|when|once|efter|når) (?:this|that|it|the|den|denne|det|dette)(?: (?:song|one|track|sang|nummer|her|current|last))*(?: (?:is|ends?|finishes|has finished|stops|er|slutter))?(?: (?:over|done|finished|slut|færdig))?"
        + "|(?:this is|make this|this will be|one|just one) (?:the )?last (?:song|one|track)|(?:den her|det her|denne) er den sidste(?: sang)?")
    private static let noTimer = Phrase("(?:cancel|stop|turn off|remove|delete|forget|clear|annuller|fjern|slå) (?:the |my |a |det |den )?(?:sleep ?)?timer(?:en)?(?: fra)?|(?:dont|do not) stop(?: \(it)| playing)?(?: after this(?: song| one)?)?|stop ikke|bliv ved|keep (?:it |the music )?going")

    private static let skipOnly = Phrase("skip(?: (?:it|this|that))?(?: (?:one|song))?|next(?: (?:one|song))?")
    private static let stopOnly = Phrase("stop|pause|wait")
    /// As few words as will do, for a time with more to come after it.
    private static let shortSpan = "((?:[\\p{L}\\d]+ ){0,6}?\(unit))"
    private static let kitchen = "(?:(?:egg|kitchen|pasta|tea|pizza|rice|oven|cooking|køkken|æg|te|ris) ?)?"
    /// “A timer for the eggs, 6 minutes”: what it's for may stand in front of the time.
    private static let kitchenTimer = Phrase("(?:(?:set|start|give me|put on|sæt|start|stil|giv mig) )?(?:(?:a|an|the|my|et|en) )?\(kitchen)(?:timer|æggeur|minutur|countdown|nedtælling) ((?:[\\p{L}\\d]+ ){1,9}\(unit))"
        + "|(?:(?:set|start|give me|sæt) )?(?:(?:a|an|en|et) )?\(span) (?:timer|countdown|æggeur)(?: (?:for|til) .+)?|(?:remind me|tell me|let me know|say something|ping me|sig til|sig noget|giv mig besked)(?: .+?)? (?:in|after|om|efter) \(span)")
    private static func lastSeconds(in text: String) -> Double? {
        let words = text.split(separator: " ")
        return words.indices.lazy.compactMap { seconds(words[$0...].joined(separator: " ")) }.first
    }
    private static let moreTime = Phrase("(?:add|give me|give it|put|læg|giv mig|giv den) \(shortSpan)(?: more| extra| mere| ekstra)?(?: (?:to|on|onto|til|på)(?: (?:the|my))? ?(?:sleep )?(?:timer(?:en)?|it)?)?|(?:extend|prolong|forlæng)(?: (?:the|my|it))?(?: (?:sleep )?timer(?:en)?)? (?:by|with|med) \(span)|\(shortSpan) (?:more|longer|extra|mere|længere|ekstra)")
    private static let afterQueue = Phrase("(?:stop|pause|turn off|end)(?: playing| the music| it)? (?:when|after|once) (?:the |this |my )?(?:album|queue|list|playlist|record)(?: (?:is|ends?|finishes|has|runs))?(?: (?:over|done|finished|empty|ends|out))?|no auto ?play(?: .+)?|(?:turn|switch) off auto ?play|(?:dont|do not) (?:keep playing|play anything|play anything else|play more|continue|go on) (?:after|when) (?:this|the) (?:album|queue|list|record)(?: .+)?"
        + "|stop (?:når|efter) (?:albummet|køen|listen|pladen)(?: (?:slutter|er slut|er færdig|er forbi))?|ingen autoplay(?: .+)?")

    private static let lastPart = Phrase("(?:(?:go|skip|jump|take me|move|play|spol|hop|spil) )?(?:to |til )?(?:the |de |det )?(?:last|final|sidste) \(span)(?: (?:of|af) .+)?")
    private static let nearEnd = Phrase("(?:skip|go|jump|fast ?forward|take me|spol|hop) (?:right |straight |all the way |helt )?(?:to|til) (?:the )?(?:end|ending|outro|slutningen|enden)(?: of (?:it|this|the song)| af sangen)?")
    private static let halfway = Phrase("(?:skip|go|jump|fast ?forward|take me|spol|hop) (?:to|til) (?:the )?(?:middle|half ?way|halfway point|midten|halvvejs)(?: .+)?")

    private static let louderWords = "volume|volumen|lydstyrken?|styrke"
    private static let setTo = Phrase("(?:(?:turn|set|put|bring|skru|sæt)(?: (?:it|this|that|the (?:volume|music|sound)|volume|lyden|lydstyrken|volumen|den|det|musikken))?(?: (?:up|down|op|ned))? (?:to|at|på|til)|(?:the )?(?:\(louderWords))(?: (?:to|at|on|på|til))?) ((?:\\w+ )?\\w+?)(?: (?:percent|pct|per cent|procent))?(?: (?:\(louderWords)|please))?")
    private static let percent = Phrase("((?:\\w+ )?\\w+) (?:percent|pct|per cent|procent)(?: (?:\(louderWords)))?")
    private static let half = Phrase("(?:half|halv) (?:the |as )?(?:loud|\(louderWords))|(?:turn|skru)(?: (?:it|the music|den|musikken))? (?:down|ned) (?:by )?(?:half|half ?way|halvt|til halvdelen|til det halve)|halve the volume|halvér (?:lyden|lydstyrken)")
    /// “Volume at thirty percent”, “half volume”, “volume 5”. Out of ten, unless they say percent.
    private static func level(in text: String) -> Double? {
        if half.matches(text) { return 0.5 }
        if text.range(of: "^(?:max|maximum|full|fuld|maks) (?:\(louderWords))$", options: .regularExpression) != nil { return 1 }
        guard let word = (setTo.capture(text) ?? percent.capture(text))?.replacing(#/ (?:percent|pct|per cent|procent|volume|volumen|styrke|lydstyrke)$/#, with: "") else { return nil }
        if ["half", "halvt", "halv", "halvdelen"].contains(word) { return 0.5 }
        if ["max", "maximum", "full", "maks", "fuldt", "the max"].contains(word) { return 1 }
        guard let value = word == "zero" || word == "nul" ? 0 : Double(word) ?? numbers[word], (0...100).contains(value) else { return nil }
        let isPercent = text.range(of: #"\b(?:percent|pct|per cent|procent)\b"#, options: .regularExpression) != nil
        if value == 11, !isPercent { return 11 }
        return !isPercent && value <= 10 ? value / 10 : value / 100
    }

    private static let nth = "(?:(?:the|number|no|song|track|den|nummer|sang|nr) )*(\\w+)(?: (?:song|one|track|tune|sang|nummer))?"
    private static let fromQueue = "(?: (?:out|from|of|in|on|off|ud|fra|af|i|på))+(?: (?:the|my|your|de))* (?:queue|list|up next|play ?list|køen|listen|kø)"
    private static let nthPlayed = Phrase("(?:play|skip to|jump to|go to|start|spil|hop til|spring til|gå til) \(nth)\(fromQueue)")
    private static let nthOut = Phrase("(?:remove|take|delete|drop|kick|cut|get rid of|fjern|slet|tag|smid)(?: out| ud)? \(nth)\(fromQueue)")
    private static let fewOut = Phrase("(?:skip|remove|drop|delete|spring|fjern|slet)(?: over)? (?:the |de )?(?:next|næste) (\\w+)(?: (?:songs|tracks|ones|sange|numre))?(?: over)?")
    private static let fewAhead = Phrase("(?:skip|jump|go|spring|hop)(?: (?:over|past|forward|ahead|frem|over))? (\\w+) (?:songs|tracks|tunes|sange|numre)(?: (?:over|ahead|forward|frem|fremad))?")
    private static let fewBack = Phrase("(?:(?:go|skip|jump|gå|hop|spring) )?(?:back|tilbage) (\\w+) (?:songs|tracks|tunes|sange|numre)|(?:(?:go|gå|spring|hop) )?(\\w+) (?:songs|tracks|tunes|sange|numre) (?:back|tilbage)")
    private static let noneByThem = Phrase("(?:no more|ingen flere|ikke flere|ikke mere|remove|take|drop|delete|clear|get rid of|fjern|slet|smid)(?: (?:all|any|of|the|out|everything|songs|sange|alle|alt|more|by|from|af|med|fra|ud))* (?:him|her|them|this (?:artist|band|guy|singer|one)|that (?:artist|band|guy|singer)|ham|hende|dem|denne kunstner|det band)(?: (?:songs|sange))?\(fromQueue)")
    private static let howMany = Phrase("how long (?:is|are)(?: (?:the|my|your|this))? (?:queue|list|mix|set|playlist)|how (?:many|much)(?: more)?(?: (?:songs|tracks|music))?(?: (?:is|are|do (?:you|we|i) have|have (?:you|we|i) got)(?: there)?)? (?:left|waiting|queued(?: up)?|lined up|coming(?: up)?|to go|(?:in|on)(?: (?:the|my|your))? (?:queue|list|up next))(?: (?:in|on) (?:the|my) (?:queue|list))?"
        + "|hvor (?:lang er (?:køen|listen|min kø)|mange (?:sange|numre) (?:er der )?(?:i køen|tilbage|på listen|venter(?: der)?))")
    private static let isLinedUp = Phrase("(?:is|are) there (?:any|some|more|anything)(?: .+)? (?:lined up|in the queue|coming up|queued(?: up)?|up next|on the list)|er der (?:mere|noget|flere)(?: .+)? (?:i køen|på vej|på listen)")

    /// Why somebody can't listen just now.
    private static let busy = "(?:i (?:need to|have to|gotta|got to|must) .+|ive got to .+|im (?:on|in|at) (?:the|a|my) .+|(?:someone|somebody)(?:s| is)? .+|(?:theres|there is) (?:someone|somebody) .+|(?:the|my) (?:phone|door|door ?bell|bell|baby|kids?|boss|neighbou?rs?|mum|mom|mother|wife|husband|taxi|food|pizza)\\b.*|jeg (?:skal|er nødt til|bliver nødt til|må) .+|der er nogen .+|(?:telefonen|døren|babyen|dørklokken|maden|pizzaen)\\b.*|det ringer.*)"
    private static let waiting = Phrase("(?:hold|hang)(?: (?:it|on|up|there))*(?: (?:just |for )?(?:a|one|1) (?:sec|secs|second|minute|min|moment|bit|tick))?|wait(?: up)?(?: (?:just |for )?(?:a|one|1) (?:sec|second|minute|min|moment|bit|tick))?"
        + "|(?:give me |giv mig |i |om )?(?:a|one|et|1) (?:sec|secs|second|minute|moment|øjeblik|sekund)|vent(?: (?:lige|lidt|nu|et øjeblik|et sekund|et minut))*|time ?out|hold op(?: med at spille)?|hold lige op|(?:(?:pause|stop) )+(?:pause|stop)"
        + "|(?:(?:sh+|hush|quiet|hang on|hold on|wait|pause|pause it|pause this|stop|vent|vent lige|stop lige|stille|ti stille)(?: (?:a (?:sec|second|minute|moment)|lige|et øjeblik|for|because|cause|fordi))* )+\(busy)|\(busy) (?:so |så )?(?:pause|stop|hold|vent)(?: (?:it|this|den|det|the music|musikken))?")
    private static let goingOn = Phrase("(?:(?:im|were|we are|i am|jeg er|vi er) (?:back|tilbage) )?(?:keep playing|keep going|play on|spil videre)|play the (?:music|song)|spil musikken|go on|go ahead|(?:bare |kør )?fortsæt|kør(?: bare)? videre|(?:press|hit|push|tryk(?: på)?) play|(?:(?:start|play|continue|resume|pick|carry|fortsæt|begynd|spil|kør|sæt)(?: (?:it|den|det|up|on|playing|musikken|the music|again|igen|i gang))* )(?:from )?(?:where (?:we|i|you|it) (?:left off|stopped|left|were|was)|hvor (?:vi|jeg|du|den) (?:slap|kom til|stoppede|var))"
        + "|(?:im|were) back|(?:jeg|vi) er tilbage")
    private static let movingOn = Phrase("videre(?: videre)*|næste(?: næste)+|next(?: next)+|skip(?: skip)+|(?:get|take) (?:this|it|that) off|(?:tag|få) (?:den|det)(?: her)? (?:af|væk)|neste|moving on|(?:ive had |thats )?enough of (?:this|that)(?: (?:one|song))?|give me the next (?:song|one|track|tune)|den næste|(?:skip|skib) (?:den|denne|det)(?: her)?(?: (?:sang|nummer))?|næste(?: (?:sang|nummer))? tak")

    private static let repeatOff = Phrase("(?:stop|turn off|no more|quit|end) (?:the )?(?:repeat|repeating|loop|looping)(?: \(it)| this song)?|(?:turn )?(?:repeat|loop) off|no repeat(?:s|ing)?|(?:dont|do not) repeat(?: (?:it|this|that))?(?: song)?|(?:stop med at gentage|gentag ikke)(?: den| sangen)?|slå (?:gentagelse|gentag|repeat|loop) fra|sluk(?: for)? (?:gentagelse|gentag|repeat|loop)|stop gentagelsen?")
    private static let repeatOn = Phrase("(?:put |play |set |keep |sæt |spil )?(?:this|it|that|the|den|denne|det|sangen)(?: (?:song|one|track|sang|her))* (?:on (?:repeat|loop|a loop)|på (?:repeat|gentag|loop))"
        + "|(?:repeat|loop)(?: (?:this|it|that|the))?(?: (?:song|one|track))?(?: forever| over and over)?|(?:turn )?(?:repeat|loop) on|turn on (?:repeat|loop)|gentag (?:den|denne|sangen)(?: her)?(?: sang)?")
    private static let mixed = Phrase("(?:shuffle|mix up)(?: (?:the |my |these |this |up )?(?:queue|songs|it|list|playlist|next|them|order|mix|music))?|(?:bland|ryst)(?: (?:køen|dem|sangene|numrene|rækkefølgen))")
    /// The rest of what people call it. The bare words are handled where nothing has to be playing.
    private static let paused = Phrase("(?:pause|stop|halt|freeze) (?:the |this )?(?:song|track|music|playback|playing|afspilningen|musikken|sangen|nummeret)|(?:put|sæt|sætte) (?:it|this|the music|den|det|sangen|musikken|nummeret) (?:on|på) pause|(?:lige )?en pause|stop (?:lige )?(?:musikken|sangen|den)|sluk(?: for)? musikken|turn (?:it|the music|this) off|(?:mute|unplug)(?: (?:\(it)|yourself))?|(?:turn|switch) (?:the sound off|off the sound|off the music)|sluk (?:for )?lyden|slå lyden fra|sluk(?: (?:den|det|nu))?")
    private static let resumed = Phrase("(?:resume|continue|unpause|restart|start) (?:the )?(?:song|track|music|playback|playing)|(?:fortsæt|genoptag)(?: (?:musikken|afspilningen|sangen|med at spille))?|carry on(?: (?:playing|where we left off|from where we were))?|keep playing|(?:unmute|turn)(?: (?:the music|it|the sound))? (?:back )?on(?: again)?|unmute|spil videre|(?:tænd|start) (?:for )?musikken(?: igen)?")
    private static let skipped = Phrase("næste(?: (?:sang|nummer))?|(?:spring|hop|skip) (?:den|den her|denne|sangen|nummeret|det her)(?: (?:sang|nummer))? over|gå (?:videre )?til (?:den |det )?næste(?: (?:sang|nummer))?|skip (?:the|the current) (?:song|track)|(?:can we |lets |let us )?move on|(?:play |go to |skip to )the next (?:song|one|track)|next (?:song|track|one) please|skift(?: sang| nummer)?")
    private static let hushed = Phrase("sh+|hush|quiet|silence|be quiet|shut up|shut it|zip it|(?:ti |vær )?stille|hold (?:kæft|mund|bøtte|kaje)")
    private static let staying = Phrase("(?:dont|do not|please dont) (?:skip|change|touch|stop|turn off)(?: (?:this|it|that|the song|the music|anything))?(?: (?:song|one|track|yet))*(?: (?:just )?keep .+)?|leave (?:it|this|that)(?: (?:song|one|on|alone|playing))*|keep (?:this|that|it)(?: (?:song|one|on|playing|like this))+|(?:wait )?no leave it|let (?:it|this|the (?:song|music)) (?:play|go|run|finish|keep (?:going|playing))(?: on| out)?|keep (?:it|them) coming(?: like this)?|i (?:dont|do not) want (?:you to |it to |to )(?:turn|skip|stop|change|pause|touch).*|jeg vil ikke (?:have |at |skifte|stoppe|skrue)(?:.*(?:skifter?|stopper?|skruer?).*)?"
        + "|(?:lad|la) (?:den|det|sangen) (?:her )?(?:spille|køre|være)(?: færdig)?|(?:lad være med at |du skal ikke )(?:skifte|springe)(?: (?:den|sangen))?(?: over)?|skift ikke")
    private static let toChorus = Phrase("(?:(?:skip|jump|go|fast ?forward|take me|get|cut|spol|hop|spring)(?: \(it))?(?: ahead| forward| back| straight| right| frem| tilbage)? (?:to|til) )(?:the )?(?:next )?(?:chorus|hook|refrain|good (?:bit|part)|best (?:bit|part)|drop|omkvædet|det gode)")
    private static let nextFew = Phrase("(?:(?:what|which|who|name|show me|list|hvad|hvilke|sig)(?:s| are| is| comes?| er)? )(?:the |de )?(?:next|coming|upcoming|følgende|næste) (\\w+)(?: (?:songs?|tracks?|ones|sange|numre))?(?: (?:called|up|in the queue|coming up|hedder))*")
    private static let wholeQueue = Phrase("(?:whats|what is|what have you got|whats up|read (?:me )?|tell me whats) ?(?:in|on) (?:the|your|my) (?:queue|list)|what(?:s| is| are) (?:the )?(?:next|upcoming|coming) (?:few |couple of )?(?:songs|tracks|ones)|whats coming up later|hvad (?:er der|ligger der|står der) (?:i|på) (?:køen|listen)")
    private static let noNext = Phrase("(?:remove|take out|drop|delete|kick out|cancel|skip|fjern|slet|spring)(?: over)? (?:the |den )?(?:next|næste|upcoming)(?: (?:song|one|track|sang|over))*(?: (?:from|in) the queue)?(?: (?:but|and|men|og) (?:keep|leave|stay|behold|lad) .+)?|not the next (?:song|one)")
    private static let noQueue = Phrase("(?:clear|empty|delete|remove|reset|wipe|drop|ryd|tøm|slet) (?:the |my |whole |entire |all |everything in |hele )*(?:queue|up next|upcoming songs|list|køen|listen)|(?:remove|delete) everything (?:from|in) the queue")
    private static let lastUp = Phrase("(?:move|put|bring|flyt|sæt) (?:the |den )?(?:last|bottom|sidste)(?: (?:song|one|track|sang))? (?:in the queue |on the list )?(?:up|(?:up )?(?:to the|in) (?:front|top|start|beginning)|first|next|up next|op|frem|først|forrest|øverst)(?: (?:som|til) .+)?")
    private static let swapped = Phrase("(?:swap|switch|flip|byt)(?: om på)? (?:(?:the|around|de) )*(?:next two|two next|next 2|næste to|to næste)(?: (?:songs|around|sange))*|(?:play|put) the one after (?:the )?next first")
    private static let lastFew = Phrase("(?:play |just |only |give me |ill (?:hear|take) |spil |kun |bare |lige )*(\\w+)(?:(?: more| other)? (?:songs?|tracks?|tunes?|ones|sange|numre|sang|nummer)(?: more| mere| til)?| more| mere| til) (?:and |then |og |så |but |thats |that s |its |im |i |det er )*(?:stop|pause|turn off|done|out|sluk|slut|færdig|nok|all|it|enough|er det slut|skal i seng)(?: .+)?"
        + "|(?:stop|pause|end|turn off|stands|sluk)(?: \(it)| playing| musikken)? (?:after|when|efter) (?!this|that|it|the song|den|denne|det)(?:the next )?(\\w+)(?: more| other)? (?:songs?|tracks?|tunes?|ones|sange|numre)(?: .+)?"
        + "|(?:(?:only|just|kun|bare|lige) )+(\\w+) (?:more |other )?(?:songs?|tracks?|sange|numre|sang)(?: more| mere| til)?")
    private static let fewMore = Phrase("(\\w+) (?:more (?:songs?|tracks?)|(?:sange|numre|sang) (?:mere|til))(?: (?:only|and thats it|so|og så ikke mere|tak))*")
    private static let untilEnd = Phrase("(?:how (?:long|much time)(?: (?:is|do|have))?(?: (?:left|we|i))?(?: (?:have|got|left))* (?:until|till|before|til) (?:the music |it |you |everything |the sleep timer )?(?:stops?|ends?|turns? off|goes off|runs out)|when (?:does|do|will|is) (?:the music|you|it|this|the timer|the sleep timer)(?: going to| gonna)? (?:stop|end|turn off|done|over)(?:ping)?)"
        + "|how (?:long|much)(?: time)? (?:is |have i got |do i have )?(?:left )?(?:on|of) (?:the |my )?(?:sleep )?timer|is there a (?:sleep )?timer(?: on)?|hvornår (?:stopper|slutter|slukker) (?:musikken|du|det)|hvor (?:lang tid|længe)(?: er der)?(?: til)? (?:til )?(?:musikken|du) (?:stopper|slutter|spiller)(?: endnu)?")
    private static let untilSongEnd = Phrase("how (?:much|long|much time) (?:is |do we have |have we got )?(?:left|to go|remaining)(?: (?:of|on|in) \(it)(?: one)?)?|how (?:long|much time) (?:is )?(?:until|till|before) (?:the next (?:song|one|track)|\(it) (?:ends|is over|finishes))|when(?: is|s) \(it)(?: song)? over|hvor (?:meget|lang tid|længe) (?:er der |mangler der )?(?:tilbage|igen)(?: af .+)?")

    private static let louder = Phrase("(?:turn|put|crank) (?:\(it)|musikken) up\(bit)|(?:turn|crank) up(?: \(it))?\(bit)|(?:a (?:bit|little|lot) |(?:just |a )*(?:tiny|wee|slight|small) (?:bit|touch) |slightly |a touch |much |even )?louder|volume up|(?:its |this is |thats )?(?:way )?too quiet|skru(?: lidt)? op(?: for (?:musikken|lyden|den))?|(?:lidt )?højere|(?:raise|increase|boost|hæv|øg|forøg) (?:the )?(?:volume|sound|music|lyden|lydstyrken|volumen)\(bit)|(?:volume|sound|lyd|lyden) (?:up|op)|(?:kan du )?skrue?(?: lidt)? (?:volume|volumen|lyden) op\(bit)|skru helt op|crank it|op|up(?: a (?:bit|notch))?|mere (?:lyd|volumen|skrald)|more volume|skrue?(?: lidt| meget)? op")
    private static let quieter = Phrase("(?:turn|put) (?:\(it)|musikken) down\(bit)|turn down(?: \(it))?\(bit)|(?:a (?:bit|little|lot) |(?:just |a )*(?:tiny|wee|slight|small) (?:bit|touch) |slightly |a touch |much |even )?(?:quieter|less loud)|volume down|(?:its |this is |thats )?(?:way )?too loud|skru(?: lidt)? ned(?: for (?:musikken|lyden|den))?|(?:lidt )?lavere|(?:lower|decrease|reduce|sænk|dæmp|reducer) (?:the )?(?:volume|sound|music|lyden|lydstyrken|musikken|volumen)\(bit)|(?:sound|lyd|lyden) (?:down|ned)|(?:kan du )?skrue?(?: lidt)? (?:volume|volumen|lyden) (?:down|ned)(?: en smule| lidt)?|(?:kan du )?skrue lidt ned(?: for .+)?|ned|down(?: a (?:bit|notch))?|mindre (?:lyd|volumen)|less volume|skrue?(?: lidt| meget)? ned")
}

/// Questions about the song that is playing, answered from what Mai knows.
enum SongQuestion: String {
    case album, year, genre, length, story

    init?(_ utterance: String) {
        let text = Direction.plain(utterance).joined(separator: " ")
        guard let question = Self.phrases.first(where: { $0.phrase.matches(text) })?.question else { return nil }
        self = question
    }

    private static let it = "(?:this|it|that|the song|den|det|sangen|denne)(?: (?:song|one|track|tune|her|sang|nummer))*"
    private static let phrases: [(question: SongQuestion, phrase: Phrase)] = [
        (.album, Phrase("(?:what|which) album (?:is|was) \(it)(?: from| on| off)?|(?:whats|what is) the (?:name of the )?album(?: called)?|hvilket album (?:er|kommer) \(it)(?: fra| på)?")),
        (.year, Phrase("(?:when|what year|which year) (?:did|was|is|were) \(it)(?: come out| released| made| recorded| written| from| out)+(?: in)?|how old is \(it)|hvornår (?:er|udkom|kom|blev) \(it)(?: ud| fra| lavet| udgivet)?|hvor gammel er \(it)|hvilket år er \(it) fra")),
        (.genre, Phrase("(?:what|which) (?:genre|style|(?:kind|sort|type) of (?:music|song)) (?:is|would you call) \(it)|hvilken (?:genre|slags musik) er \(it)")),
        (.length, Phrase("how long is \(it)|hvor lang er \(it)")),
        (.story, Phrase("tell me more|fortæl(?: mig)? mere|tell me(?: something| more| a bit| a little)? about (?:\(it)|the (?:artist|band|singer))|(?:what|do you) (?:do you )?know (?:anything )?about \(it)|(?:whats|what is) the story (?:of|behind|with) \(it)|fortæl(?: mig)?(?: lidt| noget| mere)? om (?:\(it)|kunstneren|bandet)"))
    ]

    /// Only what is certain. A gap is said out loud, never filled in.
    /// An album can be years younger than the song, so its year is only the album's.
    func answer(about song: Track, facts: SongFacts?, albumYear: Int? = nil) -> String {
        let year = facts?.year ?? song.releaseYear
        let genres = (facts?.genres ?? []).filter { $0.source > .artist }.sorted { $0.weight > $1.weight }.prefix(2).map(\.name)
        let artist = song.leadArtist
        switch self {
        case .album:
            return song.album.map { "It’s from \($0)." } ?? "I don’t know which album it’s from."
        case .year:
            if let year { return "It’s from \(year)." }
            if let album = song.album, let albumYear { return "It’s on \(album), which is from \(albumYear)." }
            return "I don’t know when it came out."
        case .genre:
            return genres.isEmpty ? "I’m not sure what to call it." : "I’d call it \(genres.formatted(.list(type: .and)))."
        case .length:
            guard let length = song.durationSeconds, length > 0 else { return "I don’t know how long it is." }
            return "It’s \(DJLine.length(length)) long."
        case .story:
            var parts = ["That’s \(song.plainTitle), by \(artist)\(year.map { ", from \($0)" } ?? "")."]
            if let album = song.album, album != song.plainTitle {
                parts.append("It’s on \(album)\(year == nil ? albumYear.map { ", which is from \($0)" } ?? "" : "").")
            }
            if !genres.isEmpty { parts.append("I’d call it \(genres.formatted(.list(type: .and))).") }
            return parts.joined(separator: " ")
        }
    }
}
