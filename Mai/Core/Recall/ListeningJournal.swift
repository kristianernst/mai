import Foundation
import SQLite3

enum RecallRetention: Int, CaseIterable, Sendable {
    case off = 0, days14 = 14, days90 = 90, days365 = 365
}

struct RecallPlay: Identifiable, Sendable {
    enum End: String, Sendable { case completed, skipped, stopped, failed }

    let id: UUID
    let track: Track
    let startedAt: Date
    let session: UUID?
    let position: Int?
    let requested: Bool?
    let heard: TimeInterval?
    let end: End?
}

struct RecallHeart: Identifiable, Sendable {
    let id: UUID
    let provider: MusicProviderKind
    let song: String
    let at: Date
    let isLoved: Bool
    let current: Bool
}

struct RecallImport: Sendable {
    var plays: [RecallPlay] = []
    var hearts: [RecallHeart] = []
}

actor ListeningJournal {
    typealias Value = JournalDatabase.Value
    let database: JournalDatabase
    let clock: @Sendable () -> Date
    private(set) var isPrivate = false
    private var revision = UUID()

    init(inMemory: Bool = false, file: URL? = nil, now: @escaping @Sendable () -> Date = Date.init) throws {
        let db = try JournalDatabase(inMemory: inMemory, file: file)
        try Self.expire(db, now: now())
        database = db
        clock = now
    }

    func retention() throws -> RecallRetention {
        guard let days = RecallRetention(rawValue: try database.integer("SELECT days FROM settings")) else {
            throw JournalDatabase.Failure.invalidRecord
        }
        return days
    }

    func setRetention(_ retention: RecallRetention) throws {
        // Extending a window must never uncover expired rows.
        try prune()
        try database.transaction {
            try database.run("UPDATE settings SET days = ?", [.number(Double(retention.rawValue))])
            if retention == .off { try sealImport() }
            try Self.expire(database, now: clock())
        }
        revision = UUID()
    }

    func setPrivate(_ enabled: Bool) {
        isPrivate = enabled
        revision = UUID()
    }

    func prune() throws { try Self.expire(database, now: clock()) }

    private static func expire(_ db: JournalDatabase, now: Date) throws {
        let days = try db.integer("SELECT days FROM settings")
        guard RecallRetention(rawValue: days) != nil else { throw JournalDatabase.Failure.invalidRecord }
        let cutoff = now.addingTimeInterval(-Double(days) * 86400)
        let bounds: [Value] = [.date(cutoff), .date(now)]
        try db.run("DELETE FROM plays WHERE started <= ? OR started > ?", bounds)
        try db.run("DELETE FROM hearts WHERE stamp <= ? OR stamp > ?", bounds)
        try db.run("DELETE FROM asks WHERE stamp <= ? OR stamp > ?", bounds)
    }

    func needsImport() throws -> Bool {
        try database.integer("SELECT imported FROM settings") == 0 && retention() != .off
    }

    private func sealImport() throws {
        try database.run("UPDATE settings SET imported = 1")
    }

    func importOnce(_ legacy: RecallImport) throws {
        guard !isPrivate, try needsImport() else { return }
        let now = clock()
        let cutoff = now.addingTimeInterval(-14 * 86400)
        try database.transaction {
            try sealImport()
            for play in legacy.plays where play.startedAt > cutoff && play.startedAt <= now {
                try insert(play)
            }
            for event in legacy.hearts where event.at > cutoff && event.at <= now {
                try insert(event)
            }
        }
    }

    func start(_ track: Track, id: UUID, session: UUID, position: Int, requested: Bool?, at: Date? = nil) throws {
        guard !isPrivate, track.provider.allowsLearning, (0...Int(Int32.max)).contains(position) else { return }
        try prune()
        let now = clock(), date = at ?? now
        guard try accepts(date, now: now) else { return }
        try insert(RecallPlay(id: id, track: track, startedAt: date, session: session, position: position,
                              requested: requested, heard: nil, end: nil))
    }

    private func accepts(_ date: Date, now: Date) throws -> Bool {
        let days = try retention().rawValue
        return days > 0 && date <= now && now.timeIntervalSince(date) < Double(days) * 86400
    }

    private func insert(_ play: RecallPlay) throws {
        let song = play.track
        guard song.provider.allowsLearning, !song.id.isEmpty, !song.title.isEmpty else { return }
        let data = try JSONEncoder().encode(song)
        try database.run("""
            INSERT INTO plays VALUES (?,?,?,?,?,?,?,?,?,?) ON CONFLICT(id) DO NOTHING
            """, [
                .text(play.id.uuidString), .text(song.provider.rawValue), .text(song.id),
                .text(String(decoding: data, as: UTF8.self)), .date(play.startedAt),
                play.session.map { .text($0.uuidString) } ?? .null, play.position.map { .number(Double($0)) } ?? .null,
                play.requested.map { .number($0 ? 1 : 0) } ?? .null, play.heard.map(Value.number) ?? .null,
                play.end.map { .text($0.rawValue) } ?? .null
            ])
    }

    /// The caller accumulates audible intervals, excluding seeks, pauses and stalls.
    func update(_ id: UUID, heard: TimeInterval?, end: RecallPlay.End? = nil) throws {
        guard !isPrivate, heard.map({ $0.isFinite && $0 >= 0 }) ?? true else { return }
        try prune()
        try database.run("""
            UPDATE plays SET heard = CASE WHEN heard IS NULL OR heard < ? THEN ? ELSE heard END, ending = ?
            WHERE id = ? AND ending IS NULL
            """, [heard.map(Value.number) ?? .null, heard.map(Value.number) ?? .null,
                  end.map { .text($0.rawValue) } ?? .null, .text(id.uuidString)])
    }

    /// Only a deliberate correction may replace an already finished outcome.
    func correct(play id: UUID, heard: TimeInterval?, end: RecallPlay.End?, requested: Bool?) throws {
        guard heard.map({ $0.isFinite && $0 >= 0 }) ?? true else { throw JournalDatabase.Failure.invalidRecord }
        try prune()
        try database.run("UPDATE plays SET heard=?, ending=?, requested=? WHERE id=?", [
            heard.map(Value.number) ?? .null, end.map { .text($0.rawValue) } ?? .null,
            requested.map { .number($0 ? 1 : 0) } ?? .null, .text(id.uuidString)
        ])
        revision = UUID()
    }

    func heart(_ track: Track, isLoved: Bool, at: Date? = nil) throws {
        guard !isPrivate, track.provider.allowsLearning, !track.id.isEmpty else { return }
        try prune()
        let now = clock(), date = at ?? now
        guard try accepts(date, now: now) else { return }
        try database.transaction {
            try insert(RecallHeart(id: UUID(), provider: track.provider, song: track.id,
                                   at: date, isLoved: isLoved, current: true))
        }
        revision = UUID()
    }

    private func insert(_ event: RecallHeart) throws {
        guard event.provider.allowsLearning else { return }
        let key: [Value] = [.text(event.provider.rawValue), .text(event.song)]
        // A later withdrawal still wins if its date is subsequently deleted.
        let newer = try database.integer("SELECT EXISTS(SELECT 1 FROM hearts WHERE source=? AND song=? AND stamp>?)",
                                         key + [.date(event.at)]) != 0
        if !newer { try database.run("UPDATE hearts SET current=0 WHERE source=? AND song=?", key) }
        try database.run("INSERT INTO hearts VALUES (?,?,?,?,?,?)", [.text(event.id.uuidString)] + key
                         + [.date(event.at), .number(event.isLoved ? 1 : 0), .number(newer ? 0 : 1)])
    }

    // MARK: - What they asked for

    func note(_ ask: RecallAsk) throws {
        guard !isPrivate else { return }
        try prune()
        guard try accepts(ask.at, now: clock()) else { return }
        try insert(ask)
        revision = UUID()
    }

    private func insert(_ ask: RecallAsk) throws {
        let topic = String(decoding: try JSONEncoder().encode(ask.topic), as: UTF8.self)
        try database.run("INSERT INTO asks VALUES (?,?,?,?,?) ON CONFLICT(id) DO NOTHING",
                         [.text(ask.id.uuidString), .date(ask.at), .text(topic), .number(ask.headphones ? 1 : 0), .number(ask.moving ? 1 : 0)])
    }

    func asks() throws -> [RecallAsk] {
        try prune()
        var results: [RecallAsk] = []
        let decoder = JSONDecoder()
        try database.rows("SELECT id,stamp,topic,headphones,moving FROM asks ORDER BY stamp DESC") { row in
            guard let id = UUID(uuidString: String(cString: sqlite3_column_text(row, 0))),
                  let topic = try? decoder.decode(DreamTopic.self, from: Data(String(cString: sqlite3_column_text(row, 2)).utf8)) else { return }
            results.append(RecallAsk(id: id, at: Date(timeIntervalSince1970: sqlite3_column_double(row, 1)), topic: topic,
                                     headphones: sqlite3_column_int(row, 3) == 1, moving: sqlite3_column_int(row, 4) == 1))
        }
        return results
    }

    /// Returns what went, for a change of mind.
    func forget(asks topic: DreamTopic) throws -> [RecallAsk] {
        let gone = try asks().filter { $0.topic.key == topic.key }
        for ask in gone { try erase(nil, [.text(ask.id.uuidString)], hearts: nil, asks: "id=?") }
        return gone
    }

    func restore(_ asks: [RecallAsk]) throws {
        try database.transaction { for ask in asks { try insert(ask) } }
        try prune()
        revision = UUID()
    }

    /// Everything a dream may look at, read in one go. Nil when there's nothing it may see.
    func dreamRows() throws -> (retention: RecallRetention, plays: [RecallPlay], hearts: [RecallHeart], asks: [RecallAsk])? {
        let keep = try retention()
        guard !isPrivate, keep != .off else { return nil }
        let asks = try asks()
        try Task.checkCancellation()
        let plays = try readPlays()
        try Task.checkCancellation()
        return (keep, plays, try readHearts(), asks)
    }

    func plays(from kinds: [MusicProviderKind] = MusicProviderKind.allCases) throws -> [RecallPlay] {
        try prune()
        // Filter before decoding. A Release build cannot decode a saved Debug preview.
        let slots = kinds.map { _ in "?" }.joined(separator: ",")
        return try readPlays(where: "source IN (\(slots))", kinds.map { .text($0.rawValue) })
    }

    func readPlays(where clause: String = "1", _ values: [Value] = []) throws -> [RecallPlay] {
        var results: [RecallPlay] = []
        let decoder = JSONDecoder()
        // Local to this read, so metadata edits and deletions never leave a stale cache.
        var decoded: [String:Track] = [:]
        try database.rows("""
            SELECT id,track,started,session,position,requested,heard,ending FROM plays
            WHERE \(clause) ORDER BY started DESC, rowid DESC
            """, values) { row in
            func value(_ i: Int32) -> String? { sqlite3_column_text(row, i).map { String(cString: $0) } }
            func number(_ i: Int32) -> Double? {
                sqlite3_column_type(row, i) == SQLITE_NULL ? nil : sqlite3_column_double(row, i)
            }
            guard let id = value(0).flatMap(UUID.init(uuidString:)), let text = value(1) else {
                throw JournalDatabase.Failure.invalidRecord
            }
            let track: Track
            if let cached = decoded[text] {
                track = cached
            } else {
                track = try decoder.decode(Track.self, from: Data(text.utf8))
                guard track.provider.allowsLearning else { return }
                decoded[text] = track
            }
            results.append(RecallPlay(id: id, track: track, startedAt: Date(timeIntervalSince1970: sqlite3_column_double(row, 2)),
                                      session: value(3).flatMap(UUID.init(uuidString:)), position: number(4).map(Int.init),
                                      requested: number(5).map { $0 == 1 }, heard: number(6),
                                      end: value(7).flatMap(RecallPlay.End.init(rawValue:))))
        }
        return results
    }

    func hearts() throws -> [RecallHeart] {
        try prune()
        return try readHearts()
    }

    private func readHearts() throws -> [RecallHeart] {
        var results: [RecallHeart] = []
        try database.rows("SELECT id,source,song,stamp,loved,current FROM hearts ORDER BY stamp DESC") { row in
            guard let id = UUID(uuidString: String(cString: sqlite3_column_text(row, 0))),
                  let source = MusicProviderKind(rawValue: String(cString: sqlite3_column_text(row, 1))),
                  source.allowsLearning else { return }
            results.append(RecallHeart(id: id, provider: source, song: String(cString: sqlite3_column_text(row, 2)),
                                       at: Date(timeIntervalSince1970: sqlite3_column_double(row, 3)),
                                       isLoved: sqlite3_column_int(row, 4) == 1, current: sqlite3_column_int(row, 5) == 1))
        }
        return results
    }

    func delete(track: Track) throws {
        try erase("source=? AND song=?", [.text(track.provider.rawValue), .text(track.id)], hearts: "source=? AND song=?")
    }

    func forget(provider: MusicProviderKind) throws {
        try erase("source=?", [.text(provider.rawValue)], hearts: "source=?")
    }

    func deleteAll() throws { try erase("1", [], hearts: "1", asks: "1") }

    func delete(day: Date, calendar: Calendar = .current) throws {
        guard let interval = calendar.dateInterval(of: .day, for: day) else { throw JournalDatabase.Failure.invalidRecord }
        try erase("started>=? AND started<?", [.date(interval.start), .date(interval.end)],
                  hearts: "stamp>=? AND stamp<?", asks: "stamp>=? AND stamp<?")
    }

    func delete(play id: UUID) throws { try erase("id=?", [.text(id.uuidString)], hearts: nil) }
    func restore(_ plays: [RecallPlay]) throws {
        try database.transaction { for play in plays { try insert(play) } }
        try prune()
        revision = UUID()
    }
    func delete(heart id: UUID) throws { try erase(nil, [.text(id.uuidString)], hearts: "id=?") }

    private func erase(_ plays: String?, _ values: [Value], hearts: String?, asks: String? = nil) throws {
        try database.transaction {
            try sealImport()
            if let plays { try database.run("DELETE FROM plays WHERE \(plays)", values) }
            if let hearts { try database.run("DELETE FROM hearts WHERE \(hearts)", values) }
            if let asks { try database.run("DELETE FROM asks WHERE \(asks)", values) }
        }
        revision = UUID()
    }

    func exportText(from kinds: [MusicProviderKind] = MusicProviderKind.allCases) throws -> String {
        let plays = try plays(from: kinds)
        var lines = ["Listening history (UTC)"]
        var titles: [MusicProviderKind:[String:String]] = [:]
        for play in plays {
            titles[play.track.provider, default: [:]][play.track.id] = play.track.summaryLine
            let order = play.position.map { "song \($0 + 1) in \(play.session?.uuidString ?? "unknown session")" }
            let heard = play.heard.map { "\($0) seconds heard" } ?? "time heard unknown"
            let request = play.requested.map { $0 ? "requested" : "automatic" } ?? "request unknown"
            lines.append([play.startedAt.ISO8601Format(), play.track.summaryLine, play.track.provider.displayName,
                          play.track.id, order ?? "order unknown", heard, play.end?.rawValue ?? "end unknown", request]
                .joined(separator: " · "))
        }
        lines.append("Heart changes (UTC)")
        for heart in try readHearts() where kinds.contains(heart.provider) {
            let title = titles[heart.provider]?[heart.song]
            lines.append([heart.at.ISO8601Format(), heart.isLoved ? "Added" : "Removed",
                          heart.provider.displayName, title ?? heart.song, heart.song].joined(separator: " · "))
        }
        lines.append("What you asked for (UTC)")
        for ask in try asks() {
            let fields: [String?] = [ask.at.ISO8601Format(), ask.topic.name, ask.headphones ? "headphones" : nil, ask.moving ? "moving" : nil]
            lines.append(fields.compactMap(\.self).joined(separator: " · "))
        }
        return lines.joined(separator: "\n")
    }

    var version: UUID { revision }
}
