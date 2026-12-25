import Foundation
import SQLite3

/// What somebody and their AI said to each other, in a file of its own on this iPhone. Pi Durable writes it.
final class ConversationStore: @unchecked Sendable {
    /// All there is about a request. Whoever looks through these has seen everything `keep` leaves in the file.
    struct Turn: Equatable, Sendable {
        let at: Date
        let said: String
        /// “remember: I love soul”, a line for each call that did something.
        let done: [String]
        /// Nil when the request was cut off, or is still being answered.
        let answer: String?
        /// A button they pressed. It's in brackets, because nobody said it.
        var isPressed: Bool { said.hasPrefix("[") && said.hasSuffix("]") }
    }

    private let file: URL?
    private var database: JournalDatabase?
    private var isOnDisk = false
    /// Also held while Pi works, so forgetting or a newer request never meets half a change.
    let lock = NSRecursiveLock()
    /// The only request that may write.
    private weak var writer: PhonePi?

    static func onThisPhone() -> ConversationStore {
        ConversationStore(file: try? JournalDatabase.folder("Conversation").appending(path: "conversation.sqlite"))
    }

    /// Gone with the app. Also what's used when the file can't be opened.
    static func inMemory() -> ConversationStore { ConversationStore(file: nil) }

    init(file: URL?) { self.file = file }

    /// Oldest first.
    func turns() -> [Turn] { lock.withLock { (try? read()) ?? [] } }

    /// Writes a new file with only the turns that may stay, and takes the old one away for good.
    /// A request that's still being answered is cut off by it. When all of them stay, nothing happens.
    func keep(_ isKept: (Turn) -> Bool) throws {
        try lock.withLock {
            let all = try read(), kept = all.filter(isKept)
            // Nobody knows what's in a file that can't be opened.
            if let file, !isOnDisk, FileManager.default.fileExists(atPath: file.path) { throw JournalDatabase.Failure.unavailable }
            guard kept.count < all.count else { return }
            guard !kept.isEmpty else { return try deleteAll() }
            writer?.stop()
            guard let file, isOnDisk else {
                let fresh = try JournalDatabase(path: ":memory:")
                try PiEngine(on: fresh).write(kept)
                return database = fresh
            }
            let fresh = Self.fresh(file)
            try Self.remove(fresh)
            try PiEngine(on: JournalDatabase(path: fresh.path)).write(kept)
            database = nil
            isOnDisk = false
            // Whoever is killed here still has one whole file, the old or the new one.
            guard rename(fresh.path, file.path) == 0 else { throw JournalDatabase.Failure.unavailable }
        }
    }

    func deleteAll() throws {
        try lock.withLock {
            writer?.stop()
            database = nil
            isOnDisk = false
            guard let file else { return }
            try Self.remove(file)
            try Self.remove(Self.fresh(file))
        }
    }

    /// Opens Pi for one request, with what was said before it. Whoever was writing is stopped.
    func open(for pi: PhonePi, tools: [JSON]) throws -> (PiEngine, [Turn]) {
        writer?.stop()
        writer = pi
        do {
            // More than the model gets to see.
            return try (PiEngine(on: connect(), tools: tools), read(newest: 1000))
        } catch is PiEngine.Unreadable {
            // Written by a newer Juju, say. A conversation that can't be read may not end every new one.
            try deleteAll()
            return try (PiEngine(on: connect(), tools: tools), [])
        }
    }

    /// The file, or memory for as long as it can't be opened.
    private func connect() throws -> JournalDatabase {
        if let database, isOnDisk { return database }
        if let file, let opened = Self.open(file) {
            isOnDisk = true
            database = opened
        }
        let open = try database ?? JournalDatabase(path: ":memory:")
        database = open
        return open
    }

    private static func open(_ file: URL) -> JournalDatabase? {
        // Left behind by an app that was killed while it wrote the file anew.
        try? remove(fresh(file))
        if let database = try? JournalDatabase(path: file.path) {
            var answer = ""
            try? database.rows("PRAGMA quick_check") { answer += String(cString: sqlite3_column_text($0, 0)) }
            if answer == "ok" { return database }
        }
        // Damaged, unless it can't even be read, as before the first unlock.
        guard (try? FileHandle(forReadingFrom: file)) != nil, (try? remove(file)) != nil else { return nil }
        return try? JournalDatabase(path: file.path)
    }

    private static func fresh(_ file: URL) -> URL { file.appendingPathExtension("new") }

    private static func remove(_ file: URL) throws {
        for path in ["", "-journal", "-wal", "-shm"].map({ file.path + $0 }) where FileManager.default.fileExists(atPath: path) {
            try FileManager.default.removeItem(atPath: path)
        }
    }

    /// Pi keeps an entry for each thing that was said or done. Reading them here takes a few milliseconds, without starting it.
    private func read(newest count: Int = -1) throws -> [Turn] {
        let database = try connect()
        // Pi makes its tables with the first request.
        guard try database.integer("SELECT count(*) FROM sqlite_master WHERE name = 'entries'") == 1 else { return [] }
        var turns: [Turn] = []
        try database.rows("""
            SELECT record ->> '$.model[0].role', record ->> '$.model[0].content', record ->> '$.model[0].content[0].text',
                   record -> '$.data.at', record ->> '$.model[0].stopReason', record ->> '$.model[0].isError'
            FROM (SELECT id, record FROM entries ORDER BY id DESC LIMIT ?) ORDER BY id
            """, [.number(Double(count))]) { row in
            func text(_ column: Int32) -> String? { sqlite3_column_text(row, column).map { String(cString: $0) } }
            let role = text(0)
            if role == "user" {
                let at = Date(timeIntervalSinceReferenceDate: text(3).flatMap(Double.init) ?? 0)
                return turns.append(Turn(at: at, said: text(1) ?? "", done: [], answer: nil))
            }
            guard let words = text(2), let turn = turns.last else { return }
            if role == "assistant", text(4) == "stop" {
                turns[turns.count - 1] = Turn(at: turn.at, said: turn.said, done: turn.done, answer: words)
            } else if role == "toolResult", sqlite3_column_int(row, 5) == 0 {
                turns[turns.count - 1] = Turn(at: turn.at, said: turn.said, done: turn.done + [words], answer: turn.answer)
            }
        }
        return turns
    }
}
