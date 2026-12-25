import Foundation

/// “James Bond themes”, “all the number ones from 1994”, “noget til fredagsbar”. It's no
/// style and no name, and still people have made public playlists for it. Only these
/// few words leave the phone, never the whole sentence.
struct Topic: Equatable {
    /// What a playlist for it would be called, without the small words that every list has different.
    let words: String
    /// The way they said it.
    let phrase: String

    /// Nil for a sentence about somebody's life. That takes someone who understands it.
    init?(_ utterance: String) {
        var text = utterance.lowercased().replacing(/[“”"?!.,:;]/, with: " ").replacing(/['’]/, with: "").split(separator: " ").joined(separator: " ")
        while let start = text.firstMatch(of: Self.start), !start.output.isEmpty { text.removeSubrange(start.range) }
        while let end = text.firstMatch(of: Self.end), !end.output.isEmpty { text.removeSubrange(end.range) }
        self.init(named: text)
        guard !phrase.hasPrefix("i ") else { return nil }
    }

    /// The name of a list that is known to exist.
    init(list: String) { (words, phrase) = (list, list) }

    /// Words that already name it, such as a model's.
    init?(named text: String) {
        var all = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        // “To knead dough to” is about the dough.
        while let last = all.last, Self.loose.contains(last) { all.removeLast() }
        guard Set(all).isDisjoint(with: Self.somebody) else { return nil }
        let telling = all.filter { !Self.small.contains($0) }
        // “Cat” on its own is Cat Stevens, sooner than music for a cat.
        guard (1...5).contains(telling.count), all.count <= 8, telling.count > 1 || telling[0].count > 3 else { return nil }
        words = all.filter { !Self.small.contains($0) || ["about", "om", "songs", "sange"].contains($0) }.joined(separator: " ")
        phrase = all.joined(separator: " ")
    }

    nonisolated(unsafe) private static let start = /^(?:please|can you|could you|kan du|will you|just|bare|lige|play|put on|queue|find|spil|afspil|sæt|give me|giv mig|gimme|get me|i want to hear|i want|i need|we need|we want|jeg vil have|jeg vil høre|vi skal have|make me|make|lav|hvad skal vi høre til|what should we (?:play|listen to|hear) (?:for|at|to)|some|something|anything|noget|nogle|lidt|a|an|the|my|our|en|et|de|det|den|min|mit|all|all of|every|alle|hele|good|gode?|best|bedste|(?:a )?(?:playlist|mix|set)|(?:the )?(?:music|musik)|(?:songs|tracks|sange|numre)(?= (?:for|to|til)\b)|for|to|til|med|with|like|som)(?: |$)/
    nonisolated(unsafe) private static let end = #/ (?:please|tak|now|nu|tonight|today|in order|in a row|i rækkefølge|for me|for us|på|vibes?|music|musik|playlist)$/#
    private static let small: Set<String> = ["a", "an", "the", "of", "to", "for", "in", "on", "at", "and", "or", "from", "with", "by", "about", "that", "our", "my", "songs", "song", "music", "tracks", "hits", "i", "og", "vores", "til", "med", "fra", "om", "en", "et", "den", "det", "de", "der", "på", "af", "sange", "musik", "som"]
    private static let loose: Set<String> = ["to", "for", "with", "of", "in", "on", "at", "and", "or", "til", "med", "på", "i", "af", "og"]
    /// Somebody is telling something, or talking about the player.
    private static let somebody: Set<String> = ["im", "ive", "id", "we", "were", "my", "me", "you", "your", "he", "she", "they", "his", "her", "their", "is", "are", "was", "has", "have", "got", "its", "this", "but", "not", "dont", "if", "when", "because", "like", "else",
                                                "ok", "okay", "yes", "no", "yeah", "nope", "go", "forget", "volume", "feel", "feeling", "feels", "unknown", "random", "whatever", "thing", "things", "stuff", "exactly", "lasts", "never", "think", "cant", "wont", "didnt",
                                                "other", "another", "second", "third", "last", "next", "previous", "skip", "stop", "pause", "queue", "timer", "minutes", "seconds", "hear", "said", "say", "meant", "mean", "these", "those",
                                                "nej", "ja", "glem", "anden", "andet", "næste", "forrige", "sidste", "første", "køen", "minutter", "lyd", "lyden", "høre", "mener", "mente",
                                                "jeg", "vi", "du", "min", "mit", "mig", "han", "hun", "er", "har", "var", "men", "ikke", "hvis", "når", "kan", "skal", "vil", "denne", "dette"]

    /// All listeners get the same public queries. The taste profile never
    /// leaves the phone. Keep a named collection, children's list or sound intact.
    func searches(for occasion: Occasion? = nil, general: Bool = false) -> [String] {
        guard occasion?.isSound != true, occasion?.isForKids != true else { return [words] }
        let more: [String]
        if occasion?.label == "songs everyone knows" {
            more = ["greatest hits of all time", "songs everyone knows"]
        } else if SongTitle.isChristmas(words) {
            more = [words + " classics", words + " hits"]
        } else if occasion != nil || general {
            if words.wholeMatch(of: /[0-9]0s hits/) != nil {
                more = [words.prefix(3) + " rock", words.prefix(3) + " pop"]
            } else if words.wholeMatch(of: /[0-9]0s party/) != nil {
                more = [words.prefix(3) + " hits"]
            } else {
                more = Self.alike[words] ?? []
            }
        } else {
            return [words]
        }
        var seen = Set<String>()
        return ([words] + more).filter { seen.insert($0).inserted }.prefix(3).map { $0 }
    }

    /// What else people call the same list, so that every taste finds something on it. The mood
    /// has to be the same, too: “rainy day classics” and “night drive classics” are eighties hits.
    private static let alike: [String: [String]] = [
        "charts": ["top 40", "top 100 hits"], "top 40": ["charts", "top 100 hits"], "oldies": ["60s oldies"],
        "happy songs": ["happy music", "feel good"], "upbeat songs": ["feel good songs"], "sad pop songs": ["songs to cry to", "sad songs"],
        "calm songs": ["calm music"], "calm music": ["calm songs"], "chill beats": ["lofi study beats", "lofi hip hop"],
        "dark songs": ["dark pop"], "rage": ["angry music"], "love songs": ["romantic songs"], "slow jams": ["sexy r b"],
        "party": ["party classics"], "dance party": ["dance hits", "party hits"], "teen party": ["teen hits"],
        "wedding party": ["wedding reception"], "new years eve party": ["new years eve"], "summer bbq": ["bbq classics"],
        "dinner party": ["dinner music", "dinner party jazz"], "dinner": ["dinner music", "dinner party jazz"],
        "cooking": ["cooking music", "music for cooking"], "road trip": ["road trip songs", "road trip rock"],
        "workout": ["workout rock", "workout hip hop"], "workout music": ["workout rock", "workout hip hop"],
        "running": ["running music"], "pump up songs": ["walk out songs"], "yoga flow": ["yoga vibes"],
        "night drive": ["driving at night"], "rainy day": ["rainy day vibes"], "danske hits": ["nye danske hits"], "lazy sunday": ["sunday morning"]
    ]

    /// One loud song spoils a quiet hour, and one ballad a workout. What nobody has written down may stay.
    func suits(_ facts: SongFacts?) -> Bool {
        guard let energy = facts?.energy?.value else { return true }
        if Self.quiet.contains(words) { return energy < 0.65 }
        return energy > 0.35 || !Self.loud.contains(words)
    }
    private static let quiet: Set<String> = ["lazy sunday", "calm songs", "calm music", "slow songs", "rainy day", "yoga flow", "dinner party", "dinner"]
    private static let loud: Set<String> = ["workout", "workout music", "running", "pump up songs", "rage", "party", "dance party", "upbeat songs"]

    static func yearQueries(_ name: String, listCount: Int) -> [String] {
        if listCount == 1 { return Topic(list: name).searches(general: true) }
        // Years also asks for hits, best-of and decade lists. A bare year
        // tends to bring back albums named after it.
        if name.wholeMatch(of: /[0-9]{4}/) != nil { return [name + " top 100"] }
        return [name]
    }

    /// Calm lists tend to be all ballads. Include a few quiet beats from
    /// the same specialist for everybody. Taste stays out of the search.
    static func calmArtist(for queries: [String]) -> String? {
        guard queries.contains("calm songs"), queries.contains("calm music") else { return nil }
        var mood = Direction(style: "lo-fi")
        mood.qualities = [.calm, .slow, .instrumental]
        return Crate.matching(mood, minimum: 1)?.first
    }

    static func quiet(_ songs: [Track], by artist: String) -> [Track] {
        let lead = SongTitle.fold(artist)
        return songs.filter { song in
            guard song.provider.allowsLearning, song.leadKey == lead, SongTitle.credits(song.artist).count == 1,
                  SongTitle(song.title).guests.isEmpty else { return false }
            let facts = SongLibrary.shared.facts(for: song)
            return (facts?.energy?.value ?? 0) < 0.65 && (CatalogueEar.shared.vocals(in: song)?.value ?? 0) < 0.5
        }
    }

    /// Interleave in source order regardless of which server answered first.
    /// Keep a second vote from a different list until the final selection.
    /// Nil when nobody could be reached, which says nothing about the lists.
    static func pool(_ queries: [String], from provider: any MusicProvider) async -> [Track]? {
        if queries.count == 1 { return try? await provider.fetchTopic(queries[0]) }
        return await withTaskGroup(of: (Int, [Track]?).self) { group in
            for (index, query) in queries.enumerated() {
                group.addTask { (index, try? await provider.fetchTopic(query)) }
            }
            let specialist = calmArtist(for: queries)
            if let artist = specialist {
                group.addTask {
                    let songs = (try? await provider.searchTracks(query: artist, limit: 6)) ?? []
                    return (queries.count, quiet(songs, by: artist))
                }
            }
            // The first list is the one they mean. The others only help out.
            for patience in [2100, 3600] {
                group.addTask {
                    try? await Task.sleep(for: .milliseconds(patience))
                    return (-patience, [])
                }
            }
            defer { group.cancelAll() }
            var lists = [[Track]](repeating: [], count: queries.count)
            var extra = [Track](), answered = false
            var remaining = queries.count + (specialist == nil ? 0 : 1), waited = 0
            for await (index, songs) in group {
                if index < 0 { waited = -index }
                else if index == queries.count { remaining -= 1; extra = songs ?? [] }
                else {
                    remaining -= 1
                    if songs != nil { answered = true }
                    var seen = Set<String>()
                    lists[index] = (songs ?? []).filter { seen.insert($0.normalizedDedupKey).inserted }
                }
                if remaining == 0 || waited > 0 && lists[0].count >= 30 || waited > 3000 && lists.contains(where: { $0.count >= 30 }) { break }
            }
            return answered ? interleave(lists) + extra : nil
        }
    }

    static func interleave<Item>(_ lists: [[Item]]) -> [Item] {
        (0..<(lists.map(\.count).max() ?? 0)).flatMap { row in
            lists.compactMap { row < $0.count ? $0[row] : nil }
        }
    }

    /// Choose membership before sequencing. The original source order and
    /// agreement between lists are the default for a listener with no history.
    static func arrange(_ songs: [Track], loving: [String: Double], isFestive: Bool = false,
                        isSound: Bool = false, familiarOnly: Bool = false, preferKnown: Bool = false,
                        hasHeard: (Track) -> Bool = { _ in false }) -> [Track] {
        if isSound { return songs.shuffled() }
        let taste = Crowd.Affinity(loving)
        var votes = [String: Int](), pool = [(song: Track, key: String, lead: String)]()
        for song in songs {
            guard !LocalHeuristicAgent.isHardUnofficialVariant(song),
                  !LocalHeuristicAgent.isLongFormOrMixSpam(song) else { continue }
            let key = song.normalizedDedupKey
            votes[key, default: 0] += 1
            if votes[key] == 1 { pool.append((song, key, song.leadKey)) }
        }
        let festive = isFestive || pool.allSatisfy(\.song.isChristmas)
        var ranked = [(song: Track, lead: String, score: Double, order: Int)]()
        for (index, row) in pool.enumerated() {
            let song = row.song
            guard song.isChristmas == festive else { continue }
            let shared = (votes[row.key] ?? 1) - 1
            let known = (preferKnown || familiarOnly) && song.provider.allowsLearning && NamedMusic.isWellKnown(song)
            guard !familiarOnly || known || shared > 0 else { continue }
            let crowd = Double(min(shared, 2)) * 0.45 + (known ? 0.3 : 0)
            let place = Double(index) / Double(max(1, pool.count))
            let score = crowd + taste.preference(for: song, lead: row.lead) - place - (hasHeard(song) ? 5 : 0)
            ranked.append((song, row.lead, score, index))
        }
        ranked.sort { $0.score == $1.score ? $0.order < $1.order : $0.score > $1.score }
        var arranged = [Track](), count = [String: Int](), last: String?
        while !ranked.isEmpty {
            let next = ranked.firstIndex { $0.lead != last && count[$0.lead, default: 0] < 2 }
                ?? ranked.firstIndex { $0.lead != last }
            guard let next else { break }
            let row = ranked.remove(at: next)
            count[row.lead, default: 0] += 1
            arranged.append(row.song)
            last = row.lead
        }
        return arranged
    }
}
