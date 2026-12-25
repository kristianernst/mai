import Foundation

/// A replay is worth at most one day, however often the same track went round.
struct DreamCounts {
    private struct Days {
        var dates = Set<Date>()
        var asked = Set<Date>()
        var first = Date.distantFuture
        var last = Date.distantPast

        mutating func record(_ day: Date, _ time: Date, request: Bool = false) {
            if request { asked.insert(day) }
            dates.insert(day)
            first = min(first, time)
            last = max(last, time)
        }

        var count: Int { dates.count }
        var evidence: DreamEvidence {
            DreamEvidence(first: first, last: last, days: count, askedDays: asked.isEmpty ? nil : asked.count)
        }
    }

    private struct Votes {
        let topic: DreamTopic
        var choices = Days()
        var when = [DreamContext: Days]()
        var skips = [Date: Date]()
        var heard = Date.distantPast
        var heart: Date?
        var albumStart = Date.distantFuture

        mutating func choose(_ time: Date, day: Date, contexts: [DreamContext], request: Bool = false) {
            choices.record(day, time, request: request)
            for context in contexts { when[context, default: Days()].record(day, time, request: request) }
        }

        mutating func record(_ play: DreamPlay, day: Date, contexts: [DreamContext]) {
            heard = max(heard, play.at)
            if let date = play.lovedAt { heart = date }
            if play.outcome == .skippedEarly {
                skips[day] = max(skips[day] ?? .distantPast, play.at)
            } else if play.outcome == .chosen {
                choose(play.at, day: day, contexts: contexts)
            }
        }
    }

    let now: Date
    let calendar: Calendar
    let cutoff: Date
    private let retention: TimeInterval
    private var votes = [String: Votes]()
    private var sequence: (album: String, track: DreamAlbumTrack, start: Date, last: Date)?
    private var hasHearts = false
    private var active = Days()
    private var activeWhen = [DreamContext: Days]()

    init(now: Date, calendar: Calendar, retention: Int) {
        self.now = now
        self.calendar = calendar
        self.retention = Double(retention) * 86400
        cutoff = now.addingTimeInterval(-self.retention)
    }

    private mutating func contexts(at time: Date, day: Date, headphones: Bool, moving: Bool,
                                   chosen: Bool) -> [DreamContext] {
        let hour = calendar.component(.hour, from: time)
        var contexts = [DreamContext]()
        if hour >= 19 { contexts.append(.evening) }
        if (6..<12).contains(hour), calendar.isDateInWeekend(time) { contexts.append(.weekendMorning) }
        if headphones { contexts.append(.headphones) }
        if moving { contexts.append(.moving) }
        if chosen {
            active.record(day, time)
            for context in contexts { activeWhen[context, default: Days()].record(day, time) }
        }
        return contexts
    }

    mutating func add(_ ask: RecallAsk, filter: DreamFilter, rules: [String: DreamNote.Rule],
                      forgotten: (String) -> Bool) {
        guard ask.at > max(cutoff, now.addingTimeInterval(-14 * 86400)), ask.at <= now else { return }
        let topic = ask.topic.canonical
        guard !topic.isOffLimits, !filter.blocks(topic), rules[topic.key] == nil, !forgotten(topic.key) else { return }
        for parent in topic.parents {
            if forgotten(parent.key) { return }
            if let rule = rules[parent.key], rule != .like { return }
        }
        let day = calendar.startOfDay(for: ask.at)
        let when = contexts(at: ask.at, day: day, headphones: ask.headphones, moving: ask.moving, chosen: true)
        votes[topic.key, default: Votes(topic: topic)].choose(ask.at, day: day, contexts: when, request: true)
    }

    mutating func add(_ play: DreamPlay, rules: [String: DreamNote.Rule], forgotten: (String) -> Bool) {
        let prior = sequence
        sequence = nil
        let recent = now.addingTimeInterval(-14 * 86400)
        guard play.at > cutoff, play.at <= now,
              play.at > recent || hasHearts || (play.reviewed && play.lovedAt != nil) else { return }
        let artist = DreamTopic.artist(play.artist)
        let song = DreamTopic.song(artist: play.artist, title: play.title)
        let album = play.album.map { DreamTopic.album(artist: play.artist, title: $0) }
        let styles = play.styles.map { DreamTopic.style($0).canonical }
        let topics = play.sounds.map(DreamTopic.sound) + styles
        let subjects = [artist, song] + [album].compactMap { $0 } + topics + styles.flatMap(\.parents)
        for topic in subjects {
            let key = topic.key
            if forgotten(key) { return }
            if let rule = rules[key], rule != .like { return }
        }

        let day = calendar.startOfDay(for: play.at)
        if play.reviewed, !play.artistOnly, let heart = play.lovedAt, heart > cutoff, heart <= now, rules[song.key] == nil {
            hasHearts = true
            votes[song.key, default: Votes(topic: song)].record(play, day: day, contexts: [])
        } else if hasHearts {
            // Another upload of a liked recording can disprove a long absence.
            votes[song.key]?.heard = play.at
        }
        guard play.at > recent else { return }
        if play.reviewed, !play.artistOnly, let album, let track = play.fullTrack, track.total >= 2,
           (1...track.total).contains(track.number), track.position >= 0, rules[album.key] == nil {
            if track.number == 1, play.outcome == .chosen {
                sequence = (album.key, track, play.at, play.at)
            } else if let prior, prior.album == album.key, prior.last < play.at,
                      prior.track.session == track.session, prior.track.position == track.position - 1,
                      prior.track.number == track.number - 1, prior.track.total == track.total {
                sequence = (album.key, track, prior.start, play.at)
                if track.number == track.total {
                    let key = album.key
                    votes[key, default: Votes(topic: album)].choices.record(day, play.at)
                    let earliest = min(votes[key]?.albumStart ?? prior.start, prior.start)
                    votes[key]?.albumStart = earliest
                }
            }
        }
        guard play.outcome != .heard else { return }
        let contexts = contexts(at: play.at, day: day, headphones: play.headphones, moving: play.moving,
                                chosen: play.outcome == .chosen)
        let eligible = (play.reviewed ? [artist] : []) + topics
        for topic in eligible where rules[topic.key] == nil {
            votes[topic.key, default: Votes(topic: topic)].record(play, day: day, contexts: contexts)
        }
    }

    func best() throws -> [DreamMemory] {
        var result = [DreamMemory]()
        var styles = [DreamMemory]()
        var parents = Set<DreamTopic>()
        for group in votes.values {
            try Task.checkCancellation()
            guard let item = memory(group) else { continue }
            if case .style = item.topic {
                styles.append(item)
                parents.formUnion(item.topic.parents)
            } else {
                result.append(item)
            }
        }
        result += styles.filter { !parents.contains($0.topic) }
        result.sort { a, b in
            let aAsked = a.evidence.askedDays ?? 0, bAsked = b.evidence.askedDays ?? 0
            if aAsked != bAsked { return aAsked > bAsked }
            if a.evidence.days != b.evidence.days { return a.evidence.days > b.evidence.days }
            if a.evidence.last != b.evidence.last { return a.evidence.last > b.evidence.last }
            return a.id < b.id
        }
        return Array(result.prefix(6))
    }

    private func memory(_ group: Votes) -> DreamMemory? {
        let choices = group.choices
        guard choices.count >= 4 else { return nil }
        if case .song = group.topic {
            guard let heart = group.heart, now.timeIntervalSince(max(group.heard, heart)) > 21 * 86400,
                  !group.skips.values.contains(where: { $0 >= choices.last }) else { return nil }
            var evidence = choices.evidence
            evidence.heart = heart
            return DreamMemory(topic: group.topic, kind: .rediscovery, context: nil, evidence: evidence,
                               expires: min(choices.first, heart).addingTimeInterval(retention))
        }
        let recent = now.addingTimeInterval(-4 * 86400)
        var skips = Days()
        for (day, time) in group.skips where time > choices.last { skips.record(day, time) }
        if skips.count >= 3, skips.last > recent {
            var evidence = skips.evidence
            evidence.earlierDays = choices.count
            return DreamMemory(topic: group.topic, kind: .cooling, context: nil, evidence: evidence,
                               expires: min(choices.first.addingTimeInterval(14 * 86400), skips.last.addingTimeInterval(4 * 86400)))
        }
        guard skips.count == 0, group.skips.count * 2 < choices.count else { return nil }
        let context = DreamContext.allCases.first {
            guard let days = group.when[$0] else { return false }
            return days.count >= 4 && days.count * 4 >= choices.count * 3 && days.last > recent
                && days.count * 2 >= (activeWhen[$0]?.count ?? 0)
        }
        if case .sound = group.topic, context == nil, choices.count * 3 < active.count * 2 { return nil }
        let days = context.flatMap { group.when[$0] } ?? choices
        // Quiet days tell us nothing. Two newer days spent choosing something
        // else in the same setting are a reason to stop offering this one.
        let opportunities = context.flatMap { activeWhen[$0] } ?? active
        guard days.last > recent, opportunities.dates.lazy.filter({ $0 > days.last }).prefix(2).count < 2 else { return nil }
        // A broad tag is interesting if it is twice as common in this setting.
        if case .style(let name) = group.topic, ["pop", "rock"].contains(name), choices.asked.isEmpty {
            guard context != nil, days.count * active.count >= 2 * choices.count * opportunities.count else { return nil }
        }
        let expiry = min(min(days.first, group.albumStart).addingTimeInterval(14 * 86400),
                         days.last.addingTimeInterval(4 * 86400))
        return DreamMemory(topic: group.topic, kind: group.albumStart == .distantFuture ? .choice : .fullAlbum,
                           context: context, evidence: days.evidence, expires: expiry)
    }
}
