import CryptoKit
import Foundation
import Observation

/// Once a night Juju looks back at what the listener picked and asked for. This owns what came of it:
/// one book, changed in one place, so a deletion and a dream never cross. It stays on this iPhone.
@MainActor
@Observable
final class DreamKeeper {
    /// Everything a dream may look at, collected at the moment it starts.
    struct Sources: Sendable {
        var retention: RecallRetention
        var plays: [RecallPlay]
        var hearts: [RecallHeart]
        var asks: [RecallAsk]
        var notes: [DreamNote]
        var banned: [String]
        var corrections: [TastePattern: TasteCorrection]
        var moments: [UUID: TasteMoment]
        var knowledge: any SongKnowledge
    }

    private(set) var book = DreamBook()
    /// Off means that nothing is worked out and nothing of it is left.
    private(set) var isOn: Bool

    /// Nil when there's nothing to dream about, such as in a private session.
    @ObservationIgnored var sources: (() async -> Sources?)?
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private let vault: DreamVault
    /// Goes up with everything that happens, so a dream that began before it can't be written down after it.
    @ObservationIgnored private var revision: UInt64
    /// False while the book can't be read. Then nothing may be written over it.
    @ObservationIgnored private var isOpen: Bool
    @ObservationIgnored private var run: Task<Bool, Never>?
    @ObservationIgnored private var recount: Task<Void, Never>?

    /// In memory unless there's a file.
    init(file: URL? = nil, vault: DreamVault = .temporary(), defaults: UserDefaults? = nil) {
        (self.file, self.vault, self.defaults) = (file, vault, defaults)
        isOn = defaults?.object(forKey: "mai.dreams") as? Bool ?? true
        revision = UInt64(defaults?.string(forKey: "mai.dreams.revision") ?? "") ?? 0
        isOpen = file == nil
        open()
    }

    /// Next to the listening journal, which no backup takes along.
    static func onDisk() -> DreamKeeper {
        DreamKeeper(file: URL.applicationSupportDirectory.appending(path: "ListeningJournal/dreams.json"), vault: .keychain, defaults: .standard)
    }

    // MARK: - Reading

    private var night: DreamNight? { isOn ? book.night(at: Date(), calendar: .current) : nil }
    var memories: [DreamMemory] { night?.memories ?? [] }
    /// One new thing, at most once a week, and only on the day after.
    var morning: DreamMemory? { night?.morning }
    /// What a dream mix is made of.
    var mix: [DreamMemory] { night?.mix ?? [] }

    // MARK: - Dreaming

    /// True when there's a new night. An interrupted dream changes nothing.
    @discardableResult
    func dream(at now: Date = Date(), calendar: Calendar = .current) async -> Bool {
        if let run { return await run.value }
        open()
        let original = book, began = revision
        guard isOn, isOpen, original.isDue(at: now, calendar: calendar, revision: began), let sources, let privacy = try? vault.privacy() else { return false }
        let task = Task { [weak self] in
            guard let given = await sources(), !Task.isCancelled,
                  let proposal = try? await Self.count(given, from: original, at: now, calendar: calendar, revision: began, privacy: privacy),
                  let self, !Task.isCancelled, isOn else { return false }
            return (try? book.publish(proposal, basedOn: original, liveRevision: revision, write: Self.writer(to: file))) == true
        }
        run = task
        defer { run = nil }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    nonisolated private static func count(_ given: Sources, from book: DreamBook, at now: Date, calendar: Calendar,
                                          revision: UInt64, privacy: DreamPrivacy) async throws -> DreamBook? {
        let plays = try DreamJournal.replay(given.plays, hearts: given.hearts, banned: given.banned, corrections: given.corrections,
                                            knowledge: given.knowledge, moments: given.moments)
        return try book.dreaming(DreamInput(now: now, calendar: calendar, revision: revision, retentionDays: given.retention.rawValue,
                                            enabled: true, isPrivate: false, notes: given.notes, plays: plays, asks: given.asks,
                                            banned: given.banned, corrections: given.corrections), privacy: privacy)
    }

    func stop() {
        run?.cancel()
        recount?.cancel()
    }

    // MARK: - Changes

    /// Something new was played or liked. It counts from the next night on.
    func touch() { move() }

    /// Something was taken away, corrected or ruled out. What was concluded from it goes at once, and is counted again.
    func edited() {
        stop()
        guard isOpen else { return move() }
        book.invalidate()
        save()
        guard isOn else { return }
        recount = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { await self?.dream() }
        }
    }

    /// It won't come back, whatever plays from now on. Returns the book from before, for a change of mind right away.
    func forget(_ topic: DreamTopic) -> DreamBook? {
        stop()
        open()
        let before = book
        guard isOpen, let privacy = try? vault.privacy(), (try? book.forget(topic, privacy: privacy)) != nil else { return nil }
        edited()
        return before
    }

    func restore(_ before: DreamBook) {
        stop()
        book = before
        edited()
    }

    var canUndo: Bool { isOn && book.canUndo }
    /// Back to the night before the last one.
    func undo() {
        stop()
        book.undo(at: Date(), calendar: .current)
        save()
    }

    /// It has been said or played, so it isn't news any more.
    func takeMorning() {
        guard book.takeMorning(at: Date(), calendar: .current) != nil else { return }
        save()
    }

    func turn(on: Bool) {
        guard isOn != on else { return }
        isOn = on
        defaults?.set(on, forKey: "mai.dreams")
        edited()
    }

    /// Everything goes, also what was kept so that forgotten things stay forgotten.
    func clear() {
        stop()
        if let file { try? FileManager.default.removeItem(at: file) }
        vault.delete()
        (book, isOpen) = (DreamBook(), true)
        move()
    }

    // MARK: - The file

    private func move() {
        revision += 1
        defaults?.set(String(revision), forKey: "mai.dreams.revision")
    }

    /// The phone may have been locked since it started. A book that can't be read is never replaced by an empty one.
    private func open() {
        guard !isOpen, let file else { return }
        guard FileManager.default.fileExists(atPath: file.path) else { isOpen = true; return }
        guard let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(DreamBook.self, from: data) else { return }
        (book, isOpen) = (saved, true)
        book.expire(at: Date(), calendar: .current)
    }

    private func save() {
        move()
        guard isOpen else { return }
        try? Self.writer(to: file)(book)
    }

    private static func writer(to file: URL?) -> (DreamBook) throws -> Void {
        { book in
            guard let file else { return }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(book).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}

/// The key that makes a forgotten thing unreadable. It's made once and never leaves this iPhone.
struct DreamVault: Sendable {
    enum Failure: Error { case unreadable(OSStatus) }
    let privacy: @Sendable () throws -> DreamPrivacy
    let delete: @Sendable () -> Void

    static func temporary() -> DreamVault {
        let key = SymmetricKey(size: .bits256)
        return DreamVault(privacy: { DreamPrivacy(key: key) }, delete: {})
    }

    static let keychain = DreamVault {
        var found: CFTypeRef?
        let status = SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found)
        if status == errSecSuccess, let data = found as? Data, data.count == 32 { return DreamPrivacy(key: SymmetricKey(data: data)) }
        // Locked or damaged isn't missing. A new key would let everything forgotten come back.
        guard status == errSecItemNotFound else { throw Failure.unreadable(status) }
        let key = SymmetricKey(size: .bits256)
        let added = SecItemAdd(item.merging([kSecValueData: key.withUnsafeBytes { Data($0) }, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil)
        guard added == errSecSuccess else { throw Failure.unreadable(added) }
        return DreamPrivacy(key: key)
    } delete: {
        SecItemDelete(item as CFDictionary)
    }

    private static var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.mai.agent.dreams", kSecAttrAccount: "key", kSecAttrSynchronizable: false]
    }
}
