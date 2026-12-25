import Foundation
import SQLite3

/// One connection, confined to whoever opened it. Bound values never enter SQL or errors.
final class JournalDatabase {
    enum Failure: Error { case unavailable, invalidRecord }
    enum Value {
        case text(String), number(Double), null
        static func date(_ date: Date) -> Self { .number(date.timeIntervalSince1970) }
    }
    private let handle: OpaquePointer

    /// The listening history.
    convenience init(inMemory: Bool, file: URL?) throws {
        try self.init(path: inMemory ? ":memory:" : (file ?? Self.folder("ListeningJournal").appending(path: "journal.sqlite")).path)
        try run("CREATE TABLE IF NOT EXISTS settings (days INTEGER NOT NULL, imported INTEGER NOT NULL)")
        try run("INSERT INTO settings SELECT 14, 0 WHERE NOT EXISTS (SELECT 1 FROM settings)")
        try run("""
            CREATE TABLE IF NOT EXISTS plays (
                id TEXT PRIMARY KEY, source TEXT NOT NULL, song TEXT NOT NULL, track TEXT NOT NULL,
                started REAL NOT NULL, session TEXT, position INTEGER, requested INTEGER,
                heard REAL, ending TEXT, UNIQUE(session, position)
            )
            """)
        try run("CREATE INDEX IF NOT EXISTS byTime ON plays(started)")
        // Source first would tempt SQLite to sort the whole year for a one-day search.
        try run("CREATE INDEX IF NOT EXISTS bySong ON plays(song, source)")
        try run("""
            CREATE TABLE IF NOT EXISTS hearts (
                id TEXT PRIMARY KEY, source TEXT NOT NULL, song TEXT NOT NULL,
                stamp REAL NOT NULL, loved INTEGER NOT NULL, current INTEGER NOT NULL
            )
            """)
        try run("""
            CREATE TABLE IF NOT EXISTS asks (
                id TEXT PRIMARY KEY, stamp REAL NOT NULL, topic TEXT NOT NULL, headphones INTEGER NOT NULL, moving INTEGER NOT NULL
            )
            """)
        try run("CREATE INDEX IF NOT EXISTS heartTime ON hearts(stamp)")
        try run("CREATE INDEX IF NOT EXISTS heartSong ON hearts(source, song)")
    }

    init(path: String) throws {
        var database: OpaquePointer?
        var flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        #if os(iOS)
        flags |= SQLITE_OPEN_FILEPROTECTION_COMPLETEUNTILFIRSTUSERAUTHENTICATION
        #endif
        guard sqlite3_open_v2(path, &database, flags, nil) == SQLITE_OK, let database else {
            sqlite3_close(database)
            throw Failure.unavailable
        }
        handle = database
        // No long-lived WAL containing expired or erased rows.
        try run("PRAGMA journal_mode = DELETE")
        try run("PRAGMA secure_delete = ON")
        try run("PRAGMA temp_store = MEMORY")
    }

    /// Stays out of every backup.
    static func folder(_ name: String) throws -> URL {
        var folder = URL.applicationSupportDirectory.appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        return folder
    }

    deinit { sqlite3_close(handle) }

    func transaction(_ body: () throws -> Void) throws {
        try run("BEGIN IMMEDIATE")
        do {
            try body()
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    func run(_ sql: String, _ values: [Value] = []) throws {
        try rows(sql, values) { _ in }
    }

    func rows(_ sql: String, _ values: [Value] = [], _ read: (OpaquePointer) throws -> Void) throws {
        var pointer: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &pointer, nil) == SQLITE_OK, let pointer else {
            throw Failure.unavailable
        }
        defer { sqlite3_finalize(pointer) }
        for (index, value) in values.enumerated() {
            let slot = Int32(index + 1)
            let status: Int32
            switch value {
            case .number(let n): status = sqlite3_bind_double(pointer, slot, n)
            case .null: status = sqlite3_bind_null(pointer, slot)
            case .text(let s):
                status = sqlite3_bind_text(pointer, slot, s, Int32(s.utf8.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
            guard status == SQLITE_OK else { throw Failure.unavailable }
        }
        while true {
            switch sqlite3_step(pointer) {
            case SQLITE_ROW: try read(pointer)
            case SQLITE_DONE: return
            default: throw Failure.unavailable
            }
        }
    }

    func integer(_ sql: String, _ values: [Value] = []) throws -> Int {
        var result: Int?
        try rows(sql, values) { result = Int(sqlite3_column_int($0, 0)) }
        guard let result else { throw Failure.invalidRecord }
        return result
    }
}
