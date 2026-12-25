import Foundation

/// “Jazz for half an hour”, “something Italian, eleven minutes for the pasta”,
/// “until ten past eight”. The time comes out, and what's left is the request.
struct TimedRequest: Equatable {
    enum End: Equatable {
        case after(Double)
        /// Which half of the day stays open when nobody said.
        case clock(hour: Int, minute: Int, isExact: Bool)
        case asleep
    }

    /// Nil when only a time was named.
    let music: String?
    let end: End

    init(end: End) { (music, self.end) = (nil, end) }

    init?(_ utterance: String) {
        // Words keep their spelling, so “AC/DC” survives.
        let spoken = utterance.split(whereSeparator: \.isWhitespace).map(String.init)
        var words: [String] = [], origin: [Int] = [], pauses: Set<Int> = []
        for (index, word) in spoken.enumerated() {
            for plain in Direction.plain(word) { words.append(plain); origin.append(index) }
            if word.hasSuffix(",") { pauses.insert(words.count) }
        }
        guard var found = Self.clock(in: words) ?? Self.asleep(in: words) ?? Self.length(in: words, pauses: pauses) else { return nil }
        end = found.end
        // “Something Italian, eleven minutes for the pasta” isn't about pasta music.
        if let next = words[found.cut.upperBound...].first, Self.reasons.contains(next), !words[..<found.cut.lowerBound].allSatisfy(Self.generic.contains) {
            found.cut = found.cut.lowerBound..<words.count
        }

        let cut = Set(found.cut.map { origin[$0] })
        var rest = spoken.indices.filter { !cut.contains($0) }.map { spoken[$0] }.joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:!?"))
        let plain = Direction.plain(rest)
        if plain.allSatisfy(Self.generic.contains) {
            music = nil
        } else {
            // “A nap” isn't a request yet. “Music for a nap” is.
            if let first = plain.first, Self.starts.contains(first) {
                let link = ["for", "til", "while", "mens", "to"].contains(first) ? "" : found.isDanish ? "til " : "for "
                rest = (found.isDanish ? "musik " : "music ") + link + rest
            }
            music = rest
        }
    }

    func date(after now: Date = .now, calendar: Calendar = .current) -> Date {
        switch end {
        case .after(let seconds): return now + seconds
        case .asleep: return now + 45 * 60
        case .clock(let hour, let minute, let isExact):
            let hours = isExact ? [hour] : [hour % 12, hour % 12 + 12]
            return hours.compactMap { calendar.nextDate(after: now + 30, matching: DateComponents(hour: $0, minute: minute), matchingPolicy: .nextTime) }.min() ?? now
        }
    }

    // MARK: - Finding the time

    private typealias Found = (end: End, cut: Range<Int>, isDanish: Bool)

    private static let generic = Set(("play put on some music a an the please can could you i we want need to listen me us something anything keep playing going just only "
        + "mai hey ok okay set timer start for and then stop it this that song track more longer give lets have hear with now on endnu "
        + "fade out turn off everything switch shut down sluk for det hele den lad "
        + "musik noget spil lidt en et giv mig jeg vi vil have gerne bare videre afspil sæt på til og så tak").split(separator: " ").map(String.init))
    private static let starts: Set<String> = ["a", "an", "my", "our", "the", "for", "to", "while", "en", "et", "min", "mit", "vores", "til", "mens"]
    private static let reasons: Set<String> = ["for", "til", "while", "mens", "before", "until", "to", "så", "so", "when", "når"]
    private static let articles: Set<String> = ["a", "an", "my", "our", "the", "this", "en", "et", "min", "mit", "one"]
    private static let vague: Set<String> = ["about", "around", "roughly", "exactly", "just", "only", "another", "the", "next", "good", "a", "maybe",
                                             "cirka", "ca", "præcis", "omkring", "kun", "de", "den", "næste", "bare", "lige"]
    /// “20 minutes ago” and “4 Minutes by Madonna” say nothing about when to stop.
    private static let otherwise: Set<String> = ["one", "ones", "cut", "edit", "ago", "siden", "in", "into", "from", "by", "later", "long", "longer", "lang", "lange", "old", "early", "late", "version", "versions",
                                                 "edit", "remix", "cut", "song", "songs", "track", "tracks", "tune", "tunes", "sang", "sange", "nummer", "numre", "jam", "af", "fra"]
    private static let danish: Set<String> = ["minut", "minutter", "minutters", "time", "timer", "timers", "times", "kvarter", "kvarters", "sekunder"]

    private static func length(in words: [String], pauses: Set<Int>) -> Found? {
        for start in words.indices {
            for end in stride(from: min(words.count, start + 9), to: start + 1, by: -1) {
                var span = Array(words[start..<end])
                // “20 minutters jazz”, “en halv times musik”
                let isGenitive = ["minutters", "timers", "kvarters"].contains(span.last!)
                    || span.last == "times" && ["en", "halv", "halvanden"].contains(span[span.count - 2])
                if isGenitive { span[span.count - 1].removeLast() }
                guard let seconds = PlayerCommand.seconds(span.joined(separator: " ")) else { continue }
                guard (60...8 * 3600).contains(seconds),
                      let cut = cut(for: start..<end, in: words, isGenitive: isGenitive, pauses: pauses) else { return nil }
                return (.after(seconds), cut, danish.contains(words[end - 1]))
            }
        }
        return nil
    }

    /// What to take out with the time, or nil when the time means something else.
    private static func cut(for span: Range<Int>, in words: [String], isGenitive: Bool, pauses: Set<Int>) -> Range<Int>? {
        let next = span.upperBound < words.count ? words[span.upperBound] : nil
        if let next, otherwise.contains(next) { return nil }
        // “25 min study beats”
        if span.lowerBound == 0, let next, !["nap", "lur", "run", "walk", "drive", "of", "med", "for", "til", "to", "and", "og"].contains(next), Direction.understand(words[span.upperBound...].joined(separator: " ")) != nil { return span }
        // “A 20 minute nap”, “my 30 minute run”
        let isSingular = ["minute", "min", "hour"].contains(words[span.upperBound - 1])
        if isSingular, let next, !["of", "for", "to", "and", "please", "while", "until", "before", "so", "then", "or", "with"].contains(next) {
            if articles.contains(words[span.lowerBound]) { return span.lowerBound + 1..<span.upperBound }
            return span.lowerBound > 0 && articles.contains(words[span.lowerBound - 1]) ? span : nil
        }
        var start = span.lowerBound
        while start > 0, vague.contains(words[start - 1]) { start -= 1 }
        if let next, ["of", "med"].contains(next) { return start..<span.upperBound + 1 }
        if isGenitive { return next == nil ? nil : start..<span.upperBound }

        let before = words[..<start], previous = before.last
        switch previous {
        case "for", "i", "til": return start - 1..<span.upperBound
        case "under", "over", "than", "least", "most", "in", "within", "after", "om", "efter", "inden", "last", "past", "sidste", "seneste", "first", "første", "every", "hver": return nil
        // “I've got 20 minutes before the bus”
        case "have", "got", "har", "ive":
            guard before.count <= 3 else { return nil }
            // “I have nine minutes until the train, play something cinematic”
            if let verb = words[span.upperBound...].firstIndex(where: { ["play", "spil"].contains($0) }), verb + 1 < words.count { return 0..<verb }
            let isPlan = next.map { ["to", "til", "play", "spil"].contains($0) } ?? false
            return isPlan ? 0..<span.upperBound : 0..<words.count
        // “The pasta takes eleven minutes”
        case "takes", "needs", "lasts", "tager", "varer":
            return before.contains { ["it", "this", "that", "song", "den", "det", "sangen"].contains($0) } ? nil : start - 1..<words.count
        default: break
        }
        // “Something Italian, eleven minutes for the pasta”
        guard next == nil || reasons.contains(next!) || ["please", "tak", "and", "og", "then"].contains(next!) else { return nil }
        if before.isEmpty { return ["for", "til", "while", "mens"].contains(next) ? start..<span.upperBound : nil }
        let isMusic = pauses.contains(start) || Direction.understand(before.joined(separator: " ")) != nil || !Set(before).isDisjoint(with: ["music", "musik", "songs", "sange", "mix"])
        return isMusic ? start..<span.upperBound : nil
    }

    private static func asleep(in words: [String]) -> Found? {
        let sleep: Set<String> = ["asleep", "sleep", "sleeping", "søvn", "sover"], between: Set<String> = ["i", "we", "im", "were", "jeg", "vi", "am", "are", "fall", "falling", "have", "fallen",
                                                                                                          "falder", "er", "faldet", "to", "the", "kids", "baby", "is", "babyen", "børnene", "falls"]
        guard let start = words.firstIndex(where: { ["until", "till", "til", "indtil", "while", "mens"].contains($0) }),
              let end = words[(start + 1)...].firstIndex(where: sleep.contains), end > start + 1,
              words[start + 1..<end].allSatisfy(between.contains) else { return nil }
        return (.asleep, start..<end + 1, ["til", "indtil", "mens"].contains(words[start]))
    }

    /// “Until 5”, “until the bus at 8:10”, “til klokken halv ni”
    private static func clock(in words: [String]) -> Found? {
        for start in words.indices where ["until", "till", "til", "indtil"].contains(words[start]) {
            let isDanish = ["til", "indtil"].contains(words[start])
            for index in start + 1..<min(words.count, start + 8) {
                let named = ["klokken", "kl", "at"].contains(words[index - 1])
                guard index == start + 1 || named || ["about", "around", "ca", "cirka", "its"].contains(words[index - 1]) else { continue }
                guard let time = time(at: index, in: words, isAlone: named || words[start] != "til") else { continue }
                return (.clock(hour: time.hour, minute: time.minute, isExact: time.isExact), start..<time.end, isDanish)
            }
        }
        return nil
    }

    private static func time(at index: Int, in words: [String], isAlone: Bool) -> (hour: Int, minute: Int, isExact: Bool, end: Int)? {
        func word(_ offset: Int) -> String { index + offset < words.count ? words[index + offset] : "" }
        func number(_ offset: Int) -> Int? { Int(word(offset)) ?? PlayerCommand.numbers[word(offset)].map(Int.init) }
        var hour: Int?, minute = 0, used = 1
        switch (word(0), word(1)) {
        case ("noon", _), ("midday", _): return (12, 0, true, index + 1)
        case ("midnight", _), ("midnat", _): return (0, 0, true, index + 1)
        case ("half", "past"): (hour, minute, used) = (number(2), 30, 3)
        case ("halv", _): (hour, minute, used) = (number(1).map { $0 - 1 }, 30, 2)
        case ("quarter", "past"), ("kvart", "over"): (hour, minute, used) = (number(2), 15, 3)
        case ("quarter", "to"), ("kvart", "i"): (hour, minute, used) = (number(2).map { $0 - 1 }, 45, 3)
        default:
            let named = ["minutes", "minutter"].contains(word(1)) ? 1 : 0
            if let amount = number(0), (1..<60).contains(amount), ["past", "over", "to", "i"].contains(word(1 + named)), let next = number(2 + named) {
                let isPast = ["past", "over"].contains(word(1 + named))
                (hour, minute, used) = (isPast ? next : next - 1, isPast ? amount : 60 - amount, 3 + named)
            } else if let joined = word(0).firstMatch(of: /^(\d{1,2})(am|pm)$/) {
                return Int(joined.1).flatMap { half($0, 0, joined.2 == "pm") }.map { ($0.0, $0.1, true, index + 1) }
            } else if Int(word(0)) != nil, word(1).count == 2, let minutes = Int(word(1)), minutes < 60 {
                (hour, minute, used) = (Int(word(0)), minutes, 2)
            } else if isAlone {
                hour = number(0)
                if word(1) == "oclock" { used = 2 } else if word(1) == "o", word(2) == "clock" { used = 3 }
            }
        }
        guard let hour, (-1...23).contains(hour) else { return nil }
        let day = hour < 0 ? hour + 12 : hour

        // Then the half of the day, if they said.
        let tail = words[min(index + used, words.count)...].joined(separator: " ") + " "
        let halves: [(String, Bool)] = [("am ", false), ("a m ", false), ("pm ", true), ("p m ", true), ("in the morning ", false), ("om morgenen ", false), ("tomorrow morning ", false),
                                        ("in the evening ", true), ("in the afternoon ", true), ("tonight ", true), ("this evening ", true), ("om aftenen ", true), ("om eftermiddagen ", true), ("i aften ", true)]
        if let (name, isLate) = halves.first(where: { tail.hasPrefix($0.0) }), let exact = half(day, minute, isLate) {
            return (exact.0, exact.1, true, index + used + name.split(separator: " ").count)
        }
        // “Until 3 more songs” is a count.
        let next = index + used < words.count ? words[index + used] : nil
        guard next == nil || ["please", "and", "so", "then", "for", "with", "when", "while", "play", "something", "some", "music", "og", "så", "med", "mens", "når", "tak", "spil", "noget", "or"].contains(next!) else { return nil }
        return (day, minute, day > 12 || day == 0 || word(0).hasPrefix("0"), index + used)
    }

    private static func half(_ hour: Int, _ minute: Int, _ isLate: Bool) -> (Int, Int)? {
        (0...12).contains(hour) ? (hour % 12 + (isLate ? 12 : 0), minute) : hour < 24 ? (hour, minute) : nil
    }
}

/// Songs that end when the pasta is done.
enum TimedSet {
    /// Between two songs.
    static let gap = 0.5
    /// Nobody notices this many seconds.
    static let slack = 8.0

    static func length(of songs: [Track]) -> Double { songs.reduce(0) { $0 + ($1.durationSeconds ?? 0) + gap } }

    /// A new set that opens with one of its best songs and ends on time. A
    /// song they named always opens.
    static func arrange(_ songs: [Track], toLast seconds: Double, opensWithFirst: Bool) -> [Track]? {
        let openers = opensWithFirst ? 1 : seconds > 600 ? 3 : songs.count
        for index in songs.indices.prefix(openers) {
            guard let length = songs[index].durationSeconds else { continue }
            var others = songs
            others.remove(at: index)
            if let rest = fit(others, into: seconds - length - gap) { return [songs[index]] + rest }
        }
        return nil
    }

    /// Songs from the pool, in its order, that last as long as asked. The pool
    /// starts with the best, so minutes from further down cost more.
    static func fit(_ pool: [Track], into seconds: Double) -> [Track]? {
        if abs(seconds) <= slack { return [] }
        guard seconds > 0, seconds < 6 * 3600 else { return nil }
        let songs = pool.filter { ($0.durationSeconds ?? 0) >= 45 }.prefix(40)
        // In half seconds, so a long set doesn't drift.
        let lengths = songs.map { Int((($0.durationSeconds! + gap) * 2).rounded()) }
        let target = Int((seconds * 2).rounded()), margin = Int(slack * 2), end = target + margin
        guard lengths.reduce(0, +) >= target - margin else { return nil }

        // The cheapest way to reach every moment, one song at a time.
        var cost = [Double](repeating: .infinity, count: end + 1)
        var takes = [[Bool]](repeating: [Bool](repeating: false, count: end + 1), count: songs.count)
        cost[0] = 0
        for (index, length) in lengths.enumerated() where length <= end {
            let price = Double(index * length)
            for moment in stride(from: end, through: length, by: -1) where cost[moment - length] + price < cost[moment] {
                cost[moment] = cost[moment - length] + price
                takes[index][moment] = true
            }
        }
        // Three seconds off weigh as much as taking the next song down the list.
        func total(_ moment: Int) -> Double { cost[moment] / 440 + Double(abs(moment - target)) / 6 }
        guard var moment = (max(0, target - margin)...end).min(by: { total($0) < total($1) }), cost[moment] < .infinity else { return nil }
        var chosen: [Track] = []
        for index in songs.indices.reversed() where takes[index][moment] {
            chosen.append(songs[index])
            moment -= lengths[index]
        }
        return chosen.reversed()
    }
}
