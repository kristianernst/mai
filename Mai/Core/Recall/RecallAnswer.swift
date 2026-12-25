import Foundation
import SQLite3

struct RecallMatch: Identifiable, Equatable, Sendable {
    let id: UUID
    let track: Track
    let reason: String
    let startedAt: Date
}

struct RecallAnswer: Equatable, Sendable {
    enum Action: Equatable, Sendable { case show, dismiss, play(Track), queue(Track) }
    var action: Action = .show
    var message: String
    var matches: [RecallMatch] = []
    var selectedIndex: Int?
    /// False for songs the catalogue came up with.
    var isHistory = true
    fileprivate var version = UUID()
    fileprivate var validUntil = Date.distantPast
    fileprivate var danish = false
}

extension RecallAnswer {
    /// Songs from a search, shown and picked like the ones from history.
    static func found(_ songs: [Track], message: String, reason: String) -> Self {
        Self(message: message, matches: songs.map { RecallMatch(id: UUID(), track: $0, reason: reason, startedAt: Date()) }, selectedIndex: 0, isHistory: false)
    }

    /// Nil for a new question.
    func picking(_ intent: RecallIntent) -> Self? {
        var answer = self
        func song(_ index: Int?) -> Track? {
            guard let index = index ?? selectedIndex, matches.indices.contains(index) else { return nil }
            answer.selectedIndex = index
            return matches[index].track
        }
        switch intent {
        case .play(let index): answer.action = song(index).map(Action.play) ?? .show
        case .queue(let index): answer.action = song(index).map(Action.queue) ?? .show
        case .choose(let index): answer.message = song(index)?.summaryLine ?? message
        case .other: answer.message = song(((selectedIndex ?? 0) + 1) % max(1, matches.count))?.summaryLine ?? message
        case .dismiss: answer.action = .dismiss
        case .find, .neighbor: return nil
        }
        return answer
    }
}

extension ListeningJournal {
    private struct Hit {
        let play: RecallPlay
        let score: Double
        let count: Int
        let heart: Date?
        let oldest: Date
    }

    /// The actor has no playback or network dependency. Even a direct lookup only shows songs.
    func answer(_ intent: RecallIntent, shown: RecallAnswer? = nil, provider: MusicProviderKind,
                knowledge: any SongKnowledge, bannedTerms: [String] = [],
                calendar: Calendar = .current) throws -> RecallAnswer {
        let now = clock()
        let da: Bool = if case .find(let query) = intent { query.danish } else { shown?.danish ?? false }
        func say(_ english: String, _ danish: String) -> String { da ? danish : english }
        func empty(_ en: String, _ dk: String) -> RecallAnswer { RecallAnswer(message: say(en,dk), danish: da) }
        if case .dismiss = intent { return RecallAnswer(action: .dismiss, message: "") }
        try prune()
        guard provider.allowsLearning else {
            return empty("I don’t keep history for this source.", "Jeg gemmer ikke historik fra denne kilde.")
        }
        let days = try retention().rawValue
        guard days > 0 else { return empty("Listening history is off.", "Lyttehistorik er slået fra.") }
        guard !isPrivate else { return empty("This session is private.", "Denne session er privat.") }
        let banned = DJCandidateRanker.BanFilter(bannedTerms)
        let lifetime = Double(days) * 86400
        func display(_ hits: [Hit], clarify: Bool = false) -> RecallAnswer {
            var expiry = now.addingTimeInterval(45 * 60)
            let matches = hits.map { hit in
                expiry = min(expiry, hit.oldest.addingTimeInterval(lifetime))
                let reason = Self.reason(hit, calendar: calendar, danish: da)
                return RecallMatch(id: hit.play.id, track: hit.play.track, reason: reason, startedAt: hit.play.startedAt)
            }
            let message: String
            if clarify {
                message = say("The first or the second?", "Den første eller den anden?")
            } else {
                message = say("This one looks close.", "Det kunne være den her.")
            }
            return RecallAnswer(message: message, matches: matches, selectedIndex: clarify ? nil : 0,
                                version: version, validUntil: expiry, danish: da)
        }
        func adjacent(_ play: RecallPlay, step: Int) throws -> Hit? {
            guard step == 1 || step == -1, let session = play.session, let index = play.position, index < Int.max else { return nil }
            // Never jump over a private, deleted, blocked or unrecorded position.
            let rows = try readPlays(where: "session=? AND position=? AND source=?",
                                    [.text(session.uuidString), .number(Double(index + step)), .text(provider.rawValue)])
            guard let next = rows.first, Self.usable(next), !banned.matches(next.track) else { return nil }
            return Hit(play: next, score: 0, count: 1, heart: nil, oldest: min(next.startedAt,play.startedAt))
        }
        let missingNeighbor = empty("I don’t have that part of the listening order.", "Jeg mangler den del af rækkefølgen.")
        if case .find(let query) = intent {
            if let range = query.range, range.upperBound <= now.addingTimeInterval(-lifetime) {
                return empty("That’s outside your \(days) days of history.", "Det ligger uden for dine \(days) dages historik.")
            }
            if query.lyrics { return empty("I don’t keep lyrics in history.", "Jeg gemmer ikke sangtekster i historikken.") }
            // For an undated favourite, the heart index often settles the top three.
            // Fall back to the full window unless even a perfect non-heart must lose.
            if query.liked && query.range == nil && !query.first && query.step == nil {
                let favorites = try candidates(query, provider: provider, calendar: calendar, heartsOnly: true)
                let best = try rank(favorites, query: query, provider: provider, knowledge: knowledge,
                                    banned: banned, calendar: calendar)
                if best.count >= 3 && best[2].score > Self.bestWithoutHeart(query) {
                    return display(Array(best.prefix(3)), clarify: best[0].score - best[1].score < 0.3)
                }
            }
            let plays = try candidates(query, provider: provider, calendar: calendar)
            if plays.isEmpty && !query.hearted {
                return empty("I have no plays saved for that time.", "Jeg har ingen afspilninger fra det tidspunkt.")
            }
            let hits = try rank(plays, query: query, provider: provider, knowledge: knowledge, banned: banned, calendar: calendar)
            guard !hits.isEmpty else {
                if query.hearted { return empty("No matching heart in that period.", "Jeg fandt ikke et match med hjerte i den periode.") }
                if query.replayed { return empty("I couldn’t match those repeats.", "Jeg fandt ingen gentagelser der passede.") }
                return empty("No saved song matches those clues.", "Ingen gemte sange passer til det.")
            }
            if let step = query.step {
                var neighbors: [Hit] = []
                for hit in hits.prefix(3) {
                    if let next = try adjacent(hit.play, step: step), !neighbors.contains(where: { $0.play.track.id == next.play.track.id }) {
                        neighbors.append(next)
                    }
                }
                guard !neighbors.isEmpty else { return missingNeighbor }
                return display(neighbors, clarify: neighbors.count > 1)
            }
            return display(Array(hits.prefix(3)), clarify: hits.count > 1 && hits[0].score - hits[1].score < 0.3)
        }

        guard var reply = shown, !reply.matches.isEmpty, reply.version == version, now < reply.validUntil,
              reply.matches.allSatisfy({ $0.track.provider == provider && !banned.matches($0.track) }) else {
            return empty("I need a song to go from.", "Jeg mangler en sang at gå ud fra.")
        }
        let choose = say("Which one?", "Hvilken en?")
        let target: Int?
        switch intent {
        case .choose(let index): target = index
        case .other: target = ((reply.selectedIndex ?? 0) + 1) % reply.matches.count
        case .play(let index), .queue(let index): target = index ?? reply.selectedIndex
        default: target = reply.selectedIndex
        }
        reply.action = .show
        if case .other = intent, reply.matches.count == 1 {
            reply.message = say("That’s the only match.", "Det var det eneste match.")
            return reply
        }
        guard let index = target, reply.matches.indices.contains(index) else {
            reply.message = choose
            return reply
        }
        let match = reply.matches[index]
        guard let play = try readPlays(where: "id=?", [.text(match.id.uuidString)]).first,
              play.track == match.track, Self.usable(play) else {
            return empty("That play is no longer available.", "Den afspilning er ikke længere tilgængelig.")
        }
        reply.selectedIndex = index
        reply.message = match.track.summaryLine
        switch intent {
        case .neighbor(let step):
            guard let hit = try adjacent(play, step: step) else { return missingNeighbor }
            return display([hit])
        case .play: reply.action = .play(play.track)
        case .queue: reply.action = .queue(play.track)
        default: break
        }
        return reply
    }

    private static func usable(_ play: RecallPlay) -> Bool {
        play.end != .failed && play.heard != 0
    }

    private static func bestWithoutHeart(_ query: RecallQuery) -> Double {
        2 * Double(query.clues.count) + 3 * (query.replayed ? 1.5 : 0.4) + 0.25
    }

    private func candidates(_ query: RecallQuery, provider: MusicProviderKind, calendar: Calendar,
                            heartsOnly: Bool = false) throws -> [RecallPlay] {
        var selection = "source=?"
        var values: [Value] = [.text(provider.rawValue)]
        if heartsOnly || (query.hearted && !query.first) {
            selection += " AND song IN (SELECT song FROM hearts WHERE source=? AND loved=1 AND current=1)"
            values.append(.text(provider.rawValue))
        }
        if let range = query.range {
            selection += " AND started>=? AND started<?"
            values += [.date(range.lowerBound), .date(range.upperBound)]
        }
        let plays = try readPlays(where: selection, values).filter { play in
            Self.usable(play) && (query.hours?.contains(calendar.component(.hour, from: play.startedAt)) ?? true)
        }
        return query.first ? Array(plays.suffix(1)) : plays
    }

    private func rank(_ plays: [RecallPlay], query: RecallQuery, provider: MusicProviderKind,
                      knowledge: any SongKnowledge, banned: DJCandidateRanker.BanFilter,
                      calendar: Calendar) throws -> [Hit] {
        var likes: [String:Date] = [:]
        var selection = "source=? AND loved=1 AND current=1"
        var values: [Value] = [.text(provider.rawValue)]
        if let range = query.range {
            selection += " AND stamp>=? AND stamp<?"
            values += [.date(range.lowerBound), .date(range.upperBound)]
        }
        try database.rows("SELECT song,stamp FROM hearts WHERE \(selection)", values) { row in
            let date = Date(timeIntervalSince1970: sqlite3_column_double(row, 1))
            guard query.hours?.contains(calendar.component(.hour, from: date)) ?? true else { return }
            likes[String(cString: sqlite3_column_text(row, 0))] = date
        }
        var hits: [Hit] = []
        for (song, group) in Dictionary(grouping: plays, by: { $0.track.id }) {
            let heart = likes[song]
            guard !query.hearted || heart != nil, !query.replayed || group.count >= 2,
                  query.consecutive || query.times == nil || query.times == group.count else { continue }
            if query.consecutive {
                var run = 1, longest = 1
                for (a,b) in zip(group,group.dropFirst()) {
                    run = a.session != nil && a.session == b.session && a.position == (b.position ?? -2) + 1 ? run + 1 : 1
                    longest = max(longest, run)
                }
                guard longest >= (query.times ?? 2) else { continue }
            }
            let eligible = group.filter { (!query.requested || $0.requested == true) && (!query.skipped || $0.end == .skipped) }
            guard let newest = eligible.first, let oldest = group.last, !banned.matches(newest.track),
                  query.matchesName(newest.track) else { continue }
            let track = newest.track
            let facts = query.clues.isEmpty ? nil : knowledge.facts(for: track)
            let affinity = query.clues.isEmpty ? 0 : query.affinity(track, facts: facts)
            // A liked song still counts when nobody knows what it sounds like.
            guard query.clues.isEmpty || affinity > 0 || (query.liked && heart != nil && facts?.genres.isEmpty ?? true) else { continue }
            var score = 2 * affinity
            if heart != nil { score += query.liked ? 3 : 0.55 }
            if group.count > 1 { score += (query.replayed ? 1.5 : 0.4) * min(3, log2(Double(group.count))) }
            if newest.requested == true { score += 0.25 }
            if newest.end == .skipped && !query.skipped { score -= 0.7 }
            // For a heart question, keep the actual occurrence closest before the heart.
            let anchor = query.liked ? (heart.flatMap { date in eligible.first { $0.startedAt <= date } } ?? newest) : newest
            hits.append(Hit(play: anchor, score: score, count: group.count, heart: heart,
                            oldest: min(oldest.startedAt, heart ?? .distantFuture)))
        }
        return hits.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            if $0.play.startedAt != $1.play.startedAt { return $0.play.startedAt > $1.play.startedAt }
            return $0.play.track.id < $1.play.track.id
        }
    }

    private static func reason(_ hit: Hit, calendar: Calendar, danish: Bool) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: danish ? "da_DK" : "en_GB")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE d MMM")
        let when = formatter.string(from: hit.play.startedAt)
        let period: String = switch calendar.component(.hour, from: hit.play.startedAt) {
        case 5..<12: danish ? "morgen" : "morning"
        case 12..<18: danish ? "eftermiddag" : "afternoon"
        case 18..<23: danish ? "aften" : "evening"
        default: danish ? "nat" : "night"
        }
        var evidence = [when, period]
        if hit.count == 2 { evidence.append(danish ? "spillet to gange" : "played twice") }
        else if hit.count > 2 { evidence.append(danish ? "spillet \(hit.count) gange" : "played \(hit.count) times") }
        else if hit.heart != nil { evidence.append(danish ? "med hjerte" : "liked") }
        else if hit.play.requested == true { evidence.append(danish ? "dit ønske" : "you asked for it") }
        else if hit.play.end == .skipped { evidence.append(danish ? "sprunget over" : "skipped") }
        return evidence.joined(separator: " · ")
    }
}
