import Foundation
import SwiftData

enum ListeningSignalKind: String, Codable, Sendable {
    case completed
    case earlySkip = "early_skip"
    case loved
}

@Model
final class TastePreference {
    var note: String
    var isBan: Bool
    var createdAt: Date

    init(note: String, isBan: Bool = false, createdAt: Date = Date()) {
        self.note = note
        self.isBan = isBan
        self.createdAt = createdAt
    }
}

@Model
final class ListeningSignalRecord {
    var trackSummary: String = ""
    var signalKindRaw: String = ListeningSignalKind.completed.rawValue
    var createdAt: Date = Date()

    var signalKind: ListeningSignalKind? {
        ListeningSignalKind(rawValue: signalKindRaw)
    }

    init(trackSummary: String, kind: ListeningSignalKind, createdAt: Date = Date()) {
        self.trackSummary = trackSummary
        self.signalKindRaw = kind.rawValue
        self.createdAt = createdAt
    }
}

@MainActor
final class TasteMemoryStore {
    let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init(inMemory: Bool = false) {
        let schema = Schema([TastePreference.self, ListeningSignalRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        do {
            self.container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            // If an incompatible dev schema exists on disk, recreate a clean persistent store
            if !inMemory {
                let storeURL = config.url
                let fm = FileManager.default
                for suffix in ["", "-wal", "-shm"] {
                    let candidate = URL(fileURLWithPath: storeURL.path + suffix)
                    try? fm.removeItem(at: candidate)
                }
                if let fresh = try? ModelContainer(for: schema, configurations: [config]) {
                    self.container = fresh
                    return
                }
            }
            let memConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            self.container = try! ModelContainer(for: schema, configurations: [memConfig])
        }
    }

    func addPreference(_ note: String, isBan: Bool = false) {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        context.insert(TastePreference(note: trimmed, isBan: isBan))
        try? context.save()
    }

    func recordSignal(track: Track, kind: ListeningSignalKind) {
        context.insert(ListeningSignalRecord(trackSummary: track.summaryLine, kind: kind))
        try? context.save()
        pruneIfNeeded()
    }

    func snapshot(recentFromProvider: [Track], likedFromProvider: [Track]) -> TasteSnapshot {
        let prefDescriptor = FetchDescriptor<TastePreference>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        let signalDescriptor = FetchDescriptor<ListeningSignalRecord>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )

        let prefs = (try? context.fetch(prefDescriptor)) ?? []
        let signals = (try? context.fetch(signalDescriptor)) ?? []

        let notes = prefs.filter { !$0.isBan }.prefix(16).map(\.note)
        let bans = prefs.filter(\.isBan).prefix(16).map(\.note)
        let skipped = uniquePrefix(signals.filter { $0.signalKind == .earlySkip }.map(\.trackSummary), limit: 10)
        let loved = uniquePrefix(signals.filter { $0.signalKind == .loved }.map(\.trackSummary), limit: 12)
        let completed = uniquePrefix(signals.filter { $0.signalKind == .completed }.map(\.trackSummary), limit: 10)

        return TasteSnapshot(
            recentTracks: Array(recentFromProvider.prefix(15)),
            likedTracks: Array(likedFromProvider.prefix(20)),
            preferenceNotes: Array(notes),
            bannedArtists: Array(bans),
            recentlySkipped: skipped,
            recentlyLoved: loved,
            recentlyCompleted: completed
        )
    }

    func resetAll() {
        try? context.delete(model: TastePreference.self)
        try? context.delete(model: ListeningSignalRecord.self)
        try? context.save()
    }

    private func pruneIfNeeded() {
        let desc = FetchDescriptor<ListeningSignalRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        guard let all = try? context.fetch(desc), all.count > 200 else { return }
        for stale in all.dropFirst(200) {
            context.delete(stale)
        }
        try? context.save()
    }

    private func uniquePrefix(_ items: [String], limit: Int) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in items where seen.insert(item).inserted {
            result.append(item)
            if result.count >= limit { break }
        }
        return result
    }
}
