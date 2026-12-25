import CryptoKit
import Foundation

struct DreamInput: Sendable {
    let now: Date
    let calendar: Calendar
    let revision: UInt64
    let retentionDays: Int
    let enabled: Bool
    let isPrivate: Bool
    let notes: [DreamNote]
    let plays: [DreamPlay]
    var asks: [RecallAsk] = []
    var banned: [String] = []
    var corrections: [TastePattern: TasteCorrection] = [:]
}

/// Album numbering must come from the complete, verified release.
struct DreamAlbumTrack: Sendable {
    let session: UUID
    let position: Int
    let number: Int
    let total: Int
}

/// Raw names are used for exclusions. Only reviewed credits can become named memories.
struct DreamPlay: Sendable {
    enum Outcome: Sendable { case chosen, skippedEarly, heard }
    let at: Date
    let artist: String
    let title: String
    let outcome: Outcome
    var sounds: Set<DreamSound> = []
    var styles: [String] = []
    var headphones = false
    var moving = false
    var album: String?
    var fullTrack: DreamAlbumTrack?
    var reviewed = false
    var lovedAt: Date?
    var artistOnly = false
}

/// The key lives separately in the Keychain. A missing or replaced key must fail closed.
struct DreamPrivacy: Sendable {
    let key: SymmetricKey

    fileprivate func token(_ text: String) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data(text.utf8), using: key))
    }
}

struct DreamBook: Codable, Equatable, Sendable {
    enum Failure: Error { case changedKey, invalidResult }

    private var current: DreamNight?
    private var previous: DreamNight?
    private var ranAt: Date?
    private var revision: UInt64?
    private var mentionedAt: Date?
    private var mentionedTopic: Data?
    private var keyCheck: Data?
    private var exclusions = Set<Data>()

    var canUndo: Bool { previous != nil }

    func isDue(at now: Date, calendar: Calendar, revision newRevision: UInt64) -> Bool {
        if let ranAt, now <= ranAt || calendar.isDate(now, inSameDayAs: ranAt) { return false }
        return revision.map { newRevision > $0 } ?? true
    }

    /// The caller serializes edits and supplies an atomic writer. Never suspend between
    /// checking the live source revision and replacing the two snapshots.
    mutating func publish(_ proposal: Self, basedOn original: Self, liveRevision: UInt64,
                          write: (Self) throws -> Void) throws -> Bool {
        guard self == original, proposal.revision == liveRevision,
              proposal.exclusions == exclusions, proposal.keyCheck == keyCheck else { return false }
        try Task.checkCancellation()
        try write(proposal)
        self = proposal
        return true
    }

    /// Recheck expiry on open, even when there is no new music to process.
    mutating func expire(at now: Date, calendar: Calendar) {
        current = current?.valid(at: now, calendar: calendar)
        previous = previous?.valid(at: now, calendar: calendar)
    }

    func night(at now: Date, calendar: Calendar) -> DreamNight? {
        current?.valid(at: now, calendar: calendar)
    }

    mutating func takeMorning(at now: Date, calendar: Calendar) -> DreamMemory? {
        guard let night = night(at: now, calendar: calendar), let message = night.morning else { return nil }
        current = DreamNight(date: night.date, memories: night.memories, morning: nil)
        return message
    }

    mutating func undo(at now: Date, calendar: Calendar) {
        guard let last = previous else { return }
        current = DreamNight(date: last.date, memories: last.memories, morning: nil).valid(at: now, calendar: calendar)
        previous = nil
    }

    /// Call synchronously for any deletion, correction, new rule, shortened window or opt-out.
    /// Neither a stale result nor undo may reveal earlier evidence.
    mutating func invalidate() {
        current = nil
        previous = nil
        mentionedTopic = nil
        // Counted again right away, and not only the night after.
        (revision, ranAt) = (nil, nil)
    }

    mutating func forget(_ topic: DreamTopic, privacy: DreamPrivacy) throws {
        try check(privacy)
        keyCheck = privacy.token("key")
        exclusions.insert(privacy.token(topic.key))
        invalidate()
    }

    private func check(_ privacy: DreamPrivacy) throws {
        if !exclusions.isEmpty, privacy.token("key") != keyCheck { throw Failure.changedKey }
    }

    enum Step: CaseIterable { case open, gather, count, prepare, validate, finish }

    /// Returns an unpublished copy. The owner compares the source revision and original
    /// book again on its serial writer immediately before a single atomic replacement.
    func dreaming(_ input: DreamInput, privacy: DreamPrivacy,
                  checkpoint: (Step) throws -> Void = { _ in }) throws -> Self? {
        try Task.checkCancellation()
        try checkpoint(.open)
        let now = input.now, calendar = input.calendar
        guard input.enabled, !input.isPrivate, [14, 90, 365].contains(input.retentionDays),
              isDue(at: now, calendar: calendar, revision: input.revision),
              !input.plays.isEmpty || !input.asks.isEmpty || current != nil else { return nil }
        try check(privacy)
        let notes = DreamNote.current(input.notes, at: now)
        let rules = Dictionary(uniqueKeysWithValues: notes.map { ($0.topic.key, $0.rule) })
        func forgotten(_ key: String) -> Bool {
            !exclusions.isEmpty && exclusions.contains(privacy.token(key))
        }

        try checkpoint(.gather)
        var counts = DreamCounts(now: now, calendar: calendar, retention: input.retentionDays)
        for play in input.plays {
            try Task.checkCancellation()
            counts.add(play, rules: rules, forgotten: forgotten)
        }
        let filter = DreamFilter(input.banned, input.corrections)
        var seen = Set<UUID>()
        for ask in input.asks {
            try Task.checkCancellation()
            guard seen.insert(ask.id).inserted else { continue }
            counts.add(ask, filter: filter, rules: rules, forgotten: forgotten)
        }
        try checkpoint(.count)
        let memories = try counts.best()
        try checkpoint(.prepare)
        let old = night(at: now, calendar: calendar)
        let canSpeak = mentionedAt.map { now.timeIntervalSince($0) >= 7 * 86400 } ?? true
        let requested = memories.contains { ($0.evidence.askedDays ?? 0) >= 4 }
        let morning = canSpeak ? memories.first { item in
            (!requested || (item.evidence.askedDays ?? 0) >= 4) &&
                item.kind != .cooling && !item.sentence.contains("\n") && item.sentence.count <= 110 &&
                old?.memories.contains(where: { $0.id == item.id }) != true &&
                mentionedTopic != privacy.token(item.id)
        } : nil
        let night = DreamNight(date: now, memories: memories, morning: morning)

        try checkpoint(.validate)
        guard Set(memories.map(\.id)).count == memories.count, memories.count <= 6,
              memories.allSatisfy({ item in
                  let evidence = item.evidence
                  return evidence.first <= evidence.last && evidence.last <= now && now < item.expires &&
                      evidence.first > counts.cutoff && evidence.days >= (item.kind == .cooling ? 3 : 4) &&
                      rules[item.id] == nil && !forgotten(item.id)
              }) else { throw Failure.invalidResult }

        var copy = self
        copy.previous = old ?? DreamNight(date: now, memories: [], morning: nil)
        copy.current = night
        copy.ranAt = now
        copy.revision = input.revision
        // The oldest day's expiry can empty yesterday's snapshot while the
        // same preference is still going strong. Don't announce it again.
        if let morning {
            copy.mentionedAt = now
            copy.mentionedTopic = privacy.token(morning.id)
        }
        try checkpoint(.finish)
        try Task.checkCancellation()
        return copy
    }
}

private extension DreamNight {
    func valid(at now: Date, calendar: Calendar) -> Self {
        let fresh = memories.filter { now >= date && $0.expires > now }
        let message = calendar.isDate(date, inSameDayAs: now) && morning.map(fresh.contains) == true ? morning : nil
        return Self(date: date, memories: fresh, morning: message)
    }
}
