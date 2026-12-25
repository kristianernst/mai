import Foundation

/// A listening session owns these rules. They are never added to a preference,
/// a system prompt or a search string.
struct ListeningLimits: Equatable, Sendable {
    enum Familiarity: Sendable { case familiar, unheard }
    enum Rule: Hashable, Sendable {
        case women, clean, noChristmas, distinctArtists, live, noRemix, noCover, noRemaster, danish
    }

    var rules: Set<Rule> = []
    var duration: Int?
    var familiarity: Familiarity?
    /// “Only songs from before 1991.”
    var years: ClosedRange<Int>?
    var omitted: Set<String> = []
    private var playedArtists = Set<String>()
    private var played = Set<String>()
    private var historyIDs = Set<String>()
    private(set) var recent: [Track] = []

    var active: Bool { !rules.isEmpty || duration != nil || familiarity != nil || years != nil || !omitted.isEmpty }

    func hasPlayed(artist: String) -> Bool { playedArtists.contains(SongTitle.fold(artist)) }

    mutating func started(_ track: Track) {
        playedArtists.insert(SongTitle.fold(track.leadArtist))
        played.insert(track.normalizedDedupKey)
        if track.provider.allowsLearning {
            recent.insert(track, at: 0)
            if recent.count > 40 { recent.removeLast() }
        }
    }

    mutating func remember(_ songs: [Track]) {
        played.formUnion(songs.map(\.normalizedDedupKey))
    }

    mutating func remember(_ taste: TasteSnapshot) {
        played.formUnion(taste.recentPlayedRecordingDates.keys)
        historyIDs.formUnion(taste.recentPlayedTrackDates.keys)
    }

    mutating func clearHistory() {
        playedArtists.removeAll()
        played.removeAll()
        historyIDs.removeAll()
        recent.removeAll()
    }

    func allows(_ track: Track, knowledge: (any SongKnowledge)?) -> Bool {
        guard active else { return true }
        if let duration {
            guard let seconds = track.durationSeconds, seconds > 0, seconds <= Double(duration) else { return false }
        }
        if let familiarity {
            let known = played.contains(track.normalizedDedupKey) || historyIDs.contains(track.id)
            guard known == (familiarity == .familiar) else { return false }
        }
        if rules.contains(.clean), track.isExplicit != false { return false }
        // A remaster has the year of its album. The song's own comes first.
        if let years {
            guard let year = knowledge?.facts(for: track)?.year ?? track.releaseYear, years.contains(year) else { return false }
        }
        if rules.contains(.women), Crate.entry(for: track.leadArtist)?.has(.female) != true { return false }
        if rules.contains(.distinctArtists), hasPlayed(artist: track.leadArtist) { return false }
        if rules.contains(.danish) {
            guard track.provider.allowsLearning else { return false }
            // Nationality alone says nothing about the language of this recording.
            let language = knowledge?.facts(for: track)?.language
            if language != "da" {
                guard language == nil, RecordingCheck.home(of: track.leadArtist, includes: "Danish"),
                      Crate.styles(of: track.leadArtist)?.contains(where: { ["jazz", "classical", "ambient", "techno", "house", "metal"].contains($0) }) != true,
                      RecordingCheck.plausible(track, language: "da") else { return false }
            }
        }
        if rules.contains(.noChristmas), track.isChristmas { return false }
        let title = SongTitle(track.title)
        if omitted.contains(track.normalizedDedupKey) { return false }
        let edits = Set(title.editions.flatMap { $0.split(separator: " ") })
        if rules.contains(.clean), edits.contains("explicit") { return false }
        if rules.contains(.live), !edits.contains("live") { return false }
        if rules.contains(.noCover), !edits.isDisjoint(with: ["cover", "tribute"]) { return false }
        if rules.contains(.noRemix), !edits.isDisjoint(with: ["remix", "rework", "mashup", "mix"]) { return false }
        if rules.contains(.noRemaster), edits.contains("remaster") { return false }
        return true
    }

    /// Whether a song that is on has to go at once. Most rules are about what comes next.
    func forbids(_ track: Track) -> Bool {
        rules.contains(.clean) && track.isExplicit == true || rules.contains(.noChristmas) && track.isChristmas
            || rules.contains(.women) && Crate.entry(for: track.leadArtist)?.has(.male) == true || omitted.contains(track.normalizedDedupKey)
    }

    func filter(_ tracks: [Track], knowledge: (any SongKnowledge)?, after queue: [Track] = []) -> [Track] {
        guard active else { return tracks }
        var used = Set(queue.map { SongTitle.fold($0.leadArtist) })
        return tracks.filter { track in
            allows(track, knowledge: knowledge) &&
                (!rules.contains(.distinctArtists) || used.insert(SongTitle.fold(track.leadArtist)).inserted)
        }
    }

    struct Change {
        var artist: String?
        var music: String?
        var reply: String
    }

    /// Parse only complete clauses. "Play Live Forever" is still a song.
    mutating func hear(_ utterance: String) -> Change? {
        var words = Direction.plain(utterance)
        while let last = words.last, ["today", "tonight", "please", "tak"].contains(last) { words.removeLast() }
        var text = words.joined(separator: " ")
        if ["clear the limits", "remove all limits", "no more restrictions", "anything goes", "drop the rules",
            "fjern alle begrænsninger", "spil hvad som helst"].contains(text) {
            rules.removeAll()
            omitted.removeAll()
            familiarity = nil
            duration = nil
            years = nil
            return Change(reply: "Okay, I’ve cleared the limits for this session.")
        }
        if let split = text.range(of: " but not "), text.hasPrefix("play ") {
            let artist = String(text[..<split.lowerBound].dropFirst(5))
            let title = String(text[split.upperBound...])
            guard !artist.isEmpty, !title.isEmpty, StyleBook.style(named: artist) == nil,
                  Crate.entry(for: artist) != nil || LocalHeuristicAgent.familiarArtists.contains(where: {
                      SongTitle.fold($0) == SongTitle.fold(artist)
                  }) else { return nil }
            omitted.insert(Track.recordingKey(title: title, artistKey: artist, id: ""))
            return Change(artist: Crate.entry(for: artist)?.name ?? artist, reply: "I’ll leave that song out.")
        }
        // “Dansk rap uden bandeord”, “party songs with no swearing”: the rule comes last.
        if let match = utterance.wholeMatch(of: /(?i)(.{3,}?),? (?:(?:but |and |with |men |og )?(?:no|without(?: any)?|uden) (?:swearing|cursing|swear words|curse words|bad words|bad language|explicit (?:songs|lyrics|words)|bandeord|grimt sprog)|(?:but |and )?(?:keep it |make it )?(?:clean|family friendly)(?: please)?|(?:clean|non explicit) versions? only)[.!]?/), PlayerCommand(String(match.1)) == nil {
            rules.insert(.clean)
            return Change(music: String(match.1), reply: "I’ll skip songs marked explicit. Labels can miss things.")
        }
        if text.wholeMatch(of: /(?:(?:play|give me|i want|find|spil|giv mig|jeg vil have|can you|kan du) )*(?:some|something|anything|music|songs?|noget|musik|sange|bare)? ?(?:(?:thats?|which|that is|that are|der|som) )?(?:(?:is|are|isnt|arent|er) )?(?:not|non|isnt|arent|ikke|other than|andet end) ?(?:er )?(?:about )?(?:christmas(?:sy)?|xmas|jul|julemusik|julesange|julet)(?: music| songs?| stuff)?/) != nil {
            rules.insert(.noChristmas)
            return Change(reply: "No Christmas songs, then.")
        }
        let parts = utterance.split(separator: ",").map { Direction.plain(String($0)).joined(separator: " ") }
        if parts.count > 1, parts.first?.hasPrefix("play ") == true || parts.first?.hasPrefix("spil ") == true {
            var revised = self
            guard var change = revised.hear(parts.dropFirst().joined(separator: ", ")), change.artist == nil, change.music == nil else { return nil }
            self = revised
            change.music = parts[0]
            return change
        }
        if text.hasPrefix("play only ") { text.removeFirst(5) }
        if text.hasPrefix("spil kun ") { text.removeFirst(5) }
        let editions = ["no remixes": Rule.noRemix, "no covers": .noCover, "no remasters": .noRemaster]
        let versions = text.replacingOccurrences(of: " and no ", with: " no ").components(separatedBy: " no ")
        let clauses = versions.enumerated().map { $0 == 0 ? $1 : "no " + $1 }
        if clauses.allSatisfy({ editions[$0] != nil }) {
            rules.formUnion(clauses.compactMap { editions[$0] })
            return Change(reply: "I’ll skip versions marked that way.")
        }
        switch text {
        case "only women", "only female singers", "women only", "kun kvinder", "kun kvindelige sangere":
            rules.insert(.women)
            return Change(reply: "I’ll stick to women I know as lead singers.")
        case "nothing with swearing", "nothing with swearing my kids are here", "no swearing", "clean songs only",
             "only clean songs", "no explicit songs", "no explicit lyrics", "ingen bandeord":
            rules.insert(.clean)
            return Change(reply: "I’ll skip songs marked explicit. Labels can miss things.")
        case "only songs ive never heard", "only songs i have never heard", "only songs ive never heard before",
             "only songs i havent heard", "only songs i dont know", "kun sange jeg ikke kender":
            familiarity = .unheard
            return Change(reply: "I can’t know everything you’ve heard. I’ll skip your recent plays and likes.")
        case "only songs i already know", "only songs i know", "only familiar songs", "kun sange jeg kender":
            familiarity = .familiar
            return Change(reply: "I’ll use your recent plays and likes.")
        case "anything but christmas", "no christmas", "no christmas songs", "no christmas music", "ingen julemusik":
            rules.insert(.noChristmas)
        case "never the same artist twice", "no repeat artists", "no repeated artists", "no artist twice", "aldrig samme kunstner to gange":
            rules.insert(.distinctArtists)
        case "only live recordings", "live recordings only", "only live versions", "kun liveoptagelser":
            rules.insert(.live)
            return Change(reply: "I’ll use recordings marked live.")
        case "kun sange på dansk", "kun danske sange", "only songs in danish", "only songs sung in danish":
            rules.insert(.danish)
            return Change(reply: "Kun sange, jeg ved er på dansk.")
        case "any length", "no time limit": duration = nil
        case "any year", "any decade", "all years", "all decades", "new songs too", "old songs too", "alle år", "alle årtier", "også nye sange", "også gamle sange": years = nil
        case "remixes are fine": rules.remove(.noRemix)
        case "covers are fine": rules.remove(.noCover)
        case "remasters are fine": rules.remove(.noRemaster)
        case "repeats are fine", "artists can repeat": rules.remove(.distinctArtists)
        case "any language", "alle sprog": rules.remove(.danish)
        case "any singer", "men too": rules.remove(.women)
        case "explicit songs are fine", "swearing is fine": rules.remove(.clean)
        case "studio versions too": rules.remove(.live)
        case "christmas is fine": rules.remove(.noChristmas)
        case "familiar and new", "mix familiar and new": familiarity = nil
        default:
            let minutes = ["one":1, "two":2, "three":3, "four":4, "five":5, "six":6, "seven":7, "eight":8, "nine":9, "ten":10]
            guard words.count == 6, words[0] == "no", ["song", "songs", "track", "tracks"].contains(words[1]),
                  words[2...3] == ["longer", "than"], ["minute", "minutes"].contains(words[5]),
                  let amount = minutes[words[4]] ?? Int(words[4]), (1...120).contains(amount) else { return nil }
            duration = amount * 60
        }
        return Change(reply: "Okay, I’ll remember that for this session.")
    }
}

extension ListeningLimits {
    private enum SearchResult: Sendable {
        case answer([Track]?)
        case deadline
    }

    /// With no named style, start from verifiable local history or a public
    /// catalogue. The rule and its reason never go to an outside planner.
    func plan(in context: DJContext, tools: DJTools, reason: SetPlanReason) async -> DJPlan {
        var tracks = context.taste.likedTracks + context.taste.recentTracks + context.recentQueueHistory
        var answered = true
        func rank(_ tracks: [Track]) -> RankedSetResult {
            let candidates = tracks.filter {
                !LocalHeuristicAgent.isHardUnofficialVariant($0) && !LocalHeuristicAgent.isLongFormOrMixSpam($0)
            }.map { CandidateTrack(track: $0, source: .core) }
            return DJCandidateRanker.rankAndMix(candidates: candidates, context: context, reason: reason,
                                                       targetCount: context.songCount)
        }
        if familiarity == .familiar { tracks += recent }
        if familiarity != .familiar {
            let recent = Set(context.recentQueueHistory.map { SongTitle.fold($0.leadArtist) })
            let names: [String]
            if rules.contains(.danish) {
                var danish = Direction()
                danish.origin = "Danish"
                names = Crate.matching(danish, minimum: 1) ?? []
            } else if rules.contains(.women) {
                names = Crate.women
            } else {
                // Whom this listener likes, and otherwise whom most people do.
                let loved = context.taste.artistLoveAffinities.filter { $0.value > 0 }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key)
                let played = context.taste.recentTracks.map(\.leadArtist)
                var seen = Set<String>()
                names = (loved + played + (StyleBook.style(named: "pop").map(StyleBook.artists) ?? [])).filter { seen.insert(SongTitle.fold($0)).inserted }
            }
            let seeds = names.filter { !recent.contains(SongTitle.fold($0)) && !hasPlayed(artist: $0) }
            let query = rules.contains(.danish) ? "danske sange" : rules.contains(.live) ? "live performances" : "popular hits"
            let pages = (context.knowledge as? RecordShop)?.pages ?? PublicPlaylists()
            let provider = context.provider
            let refill = reason == .refill
            let key = "limits " + query
            let hasLists = provider?.service.hasPublicLists != false
            let page = hasLists ? await pages.page(for: key, refill: refill) : 0
            if refill, hasLists { tracks += await pages.take(key) }
            let terms = query + ["", " mix", " favorites", " playlist", " essentials", " hits", " classics"][page]
            let list = !hasLists ? nil : PublicPlaylists.Request(terms, key: key, in: pages, tools: tools)
            defer { if Task.isCancelled { list?.cancel() } }
            let offset = seeds.isEmpty ? 0 : (page * 3) % seeds.count
            let artists = (Array(seeds.dropFirst(offset)) + seeds.prefix(offset)).prefix(5)
            let batch = await withTaskGroup(of: SearchResult.self) { group in
                if let list { group.addTask { .answer(await list.answer()) } }
                for name in artists {
                    let text = name + (rules.contains(.live) ? " live" : "")
                    // A search for ABBA also finds “Abba Da Vachan” by somebody else.
                    group.addTask {
                        let artist = SongTitle.fold(name)
                        let hits = try? await tools.searchCatalog(text, 12)
                        return .answer(hits?.filter {
                            SongTitle.fold($0.leadArtist) == artist || !SongTitle.fold($0.title).contains(artist)
                        })
                    }
                }
                var found = [Track]()
                group.addTask {
                    try? await Task.sleep(for: .milliseconds(refill ? 1350 : 4000))
                    return .deadline
                }
                let sources = artists.count + (list == nil ? 0 : 1)
                for remaining in (0..<sources).reversed() {
                    guard case .answer(let songs) = await group.next() else { answered = false; break }
                    if let songs { found += songs } else { answered = false }
                    // Usually only the list is still on its way. If the
                    // artists already qualify, the listener can start now.
                    if remaining == 1, found.count + tracks.count >= context.songCount {
                        let ready = rank(tracks + found).tracks
                        if ready.count >= context.songCount,
                           Set(ready.map(\.primaryArtistNormalized)).count >= min(5, context.songCount) {
                            answered = false
                            break
                        }
                    }
                }
                group.cancelAll()
                return found
            }
            tracks += batch
        }
        let ranked = rank(tracks)
        var plan = DJPlan(tracks: ranked.tracks, spokenIntro: nil, mood: .serene, updatedDirection: nil)
        plan.isShort = answered && !Task.isCancelled && ranked.tracks.count < context.songCount
        return plan
    }
}
