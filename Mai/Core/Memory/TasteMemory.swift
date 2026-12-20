import Foundation
import SwiftData

enum ListeningSignalKind: String, Codable, Sendable {
    case completed
    case earlySkip = "early_skip"
    case loved
}

@Model
final class TastePreference {
    var note: String = ""
    var isBan: Bool = false
    var createdAt: Date = Date()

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

/// Persistent 14-day exposure ledger preventing echo-chamber loops across app restarts
/// and powering exponential exposure decay + skip demotion.
@Model
final class PlayedTrackRecord {
    var trackID: String = ""
    var artistNormalized: String = ""
    var trackSummary: String = ""
    var playedAt: Date = Date()
    var wasDiscovery: Bool = false
    var outcomeRaw: String = "started"

    init(
        trackID: String,
        artistNormalized: String,
        trackSummary: String,
        playedAt: Date = Date(),
        wasDiscovery: Bool = false,
        outcomeRaw: String = "started"
    ) {
        self.trackID = trackID
        self.artistNormalized = artistNormalized
        self.trackSummary = trackSummary
        self.playedAt = playedAt
        self.wasDiscovery = wasDiscovery
        self.outcomeRaw = outcomeRaw
    }
}

/// Adaptive exploration bandit state persisted on-device.
@Model
final class CuriosityProfile {
    var explorationTemperature: Double = 0.30
    var consecutiveEarlySkips: Int = 0
    var updatedAt: Date = Date()

    init(explorationTemperature: Double = 0.30, consecutiveEarlySkips: Int = 0, updatedAt: Date = Date()) {
        self.explorationTemperature = explorationTemperature
        self.consecutiveEarlySkips = consecutiveEarlySkips
        self.updatedAt = updatedAt
    }
}

@MainActor
final class TasteMemoryStore {
    let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    private var ledgerInsertsSincePrune: Int = 0
    private static let ledgerPruneCadence = 10

    init(inMemory: Bool = false) {
        let schema = Schema([
            TastePreference.self,
            ListeningSignalRecord.self,
            PlayedTrackRecord.self,
            CuriosityProfile.self
        ])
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

    /// Lightweight predicate fetch returning only banned artists/terms (avoids rebuilding a full snapshot).
    func bannedArtists() -> [String] {
        let descriptor = FetchDescriptor<TastePreference>(
            predicate: #Predicate<TastePreference> { $0.isBan == true },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        let bans = (try? context.fetch(descriptor)) ?? []
        return bans.map(\.note)
    }

    /// Logs track playback start to the persistent 14-day exposure ledger.
    func recordPlayStart(track: Track, wasDiscovery: Bool = false, at date: Date = Date()) {
        context.insert(
            PlayedTrackRecord(
                trackID: track.id,
                artistNormalized: track.primaryArtistNormalized,
                trackSummary: track.summaryLine,
                playedAt: date,
                wasDiscovery: wasDiscovery,
                outcomeRaw: "started"
            )
        )
        ledgerInsertsSincePrune += 1
        try? context.save()
        pruneLedgerIfNeeded(now: date)
    }

    /// Records a listening outcome (`completed`, `earlySkip`, `loved`) and updates the
    /// adaptive exploration bandit temperature + consecutive-skip stagnation detector idempotently.
    func recordSignal(
        track: Track,
        kind: ListeningSignalKind,
        wasDiscovery: Bool = false,
        at date: Date = Date()
    ) {
        // Targeted predicate fetch for the most recent play of this track (no full-table scan).
        let targetTrackID = track.id
        var ledgerDesc = FetchDescriptor<PlayedTrackRecord>(
            predicate: #Predicate<PlayedTrackRecord> { $0.trackID == targetTrackID },
            sortBy: [SortDescriptor(\.playedAt, order: .reverse)]
        )
        ledgerDesc.fetchLimit = 1
        let latest = (try? context.fetch(ledgerDesc))?.first
        let matchingPlay = latest.flatMap { date.timeIntervalSince($0.playedAt) < 3600 ? $0 : nil }

        let previousOutcome = matchingPlay?.outcomeRaw
        let isDuplicateOutcome = previousOutcome == kind.rawValue
        let effectiveDiscovery = wasDiscovery || (matchingPlay?.wasDiscovery ?? false)

        if !isDuplicateOutcome {
            context.insert(ListeningSignalRecord(trackSummary: track.summaryLine, kind: kind, createdAt: date))
        }

        let shouldUpdateBandit: Bool
        if let matchingPlay {
            if isDuplicateOutcome {
                // Idempotent: repeated identical signals (e.g. tapping Heart 5x) never re-apply bandit deltas.
                shouldUpdateBandit = false
            } else if previousOutcome == ListeningSignalKind.loved.rawValue && kind == .completed {
                // Preserve `.loved` over `.completed` without double-warming explorationTemperature.
                shouldUpdateBandit = false
            } else {
                if previousOutcome != ListeningSignalKind.loved.rawValue {
                    matchingPlay.outcomeRaw = kind.rawValue
                }
                shouldUpdateBandit = true
            }
            if wasDiscovery { matchingPlay.wasDiscovery = true }
        } else {
            context.insert(
                PlayedTrackRecord(
                    trackID: track.id,
                    artistNormalized: track.primaryArtistNormalized,
                    trackSummary: track.summaryLine,
                    playedAt: date,
                    wasDiscovery: wasDiscovery,
                    outcomeRaw: kind.rawValue
                )
            )
            ledgerInsertsSincePrune += 1
            shouldUpdateBandit = true
        }

        if shouldUpdateBandit {
            let profile = fetchOrCreateCuriosityProfile()
            switch kind {
            case .loved:
                profile.consecutiveEarlySkips = 0
                if effectiveDiscovery {
                    // If transitioning from `.completed` -> `.loved`, apply only the remaining upgrade delta
                    // so a single play warms temperature by at most +0.06 regardless of event order.
                    let delta = previousOutcome == ListeningSignalKind.completed.rawValue ? 0.035 : 0.06
                    profile.explorationTemperature = min(0.55, profile.explorationTemperature + delta)
                }
            case .completed:
                profile.consecutiveEarlySkips = 0
                if effectiveDiscovery {
                    profile.explorationTemperature = min(0.55, profile.explorationTemperature + 0.025)
                }
            case .earlySkip:
                profile.consecutiveEarlySkips += 1
                if effectiveDiscovery {
                    profile.explorationTemperature = max(0.15, profile.explorationTemperature - 0.05)
                }
            }
            profile.updatedAt = date
        }

        try? context.save()
        if !isDuplicateOutcome {
            pruneSignalsIfNeeded()
        }
        pruneLedgerIfNeeded(now: date)
    }

    func snapshot(
        recentFromProvider: [Track],
        likedFromProvider: [Track],
        now: Date = Date()
    ) -> TasteSnapshot {
        let prefDescriptor = FetchDescriptor<TastePreference>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        let signalDescriptor = FetchDescriptor<ListeningSignalRecord>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        let ledgerDescriptor = FetchDescriptor<PlayedTrackRecord>(
            sortBy: [SortDescriptor(\.playedAt, order: .reverse)]
        )

        let prefs = (try? context.fetch(prefDescriptor)) ?? []
        let signals = (try? context.fetch(signalDescriptor)) ?? []
        let ledger = (try? context.fetch(ledgerDescriptor)) ?? []
        let profile = fetchOrCreateCuriosityProfile()

        let notes = prefs.filter { !$0.isBan }.prefix(16).map(\.note)
        let bans = prefs.filter(\.isBan).prefix(16).map(\.note)
        let skipped = uniquePrefix(signals.filter { $0.signalKind == .earlySkip }.map(\.trackSummary), limit: 10)
        let loved = uniquePrefix(signals.filter { $0.signalKind == .loved }.map(\.trackSummary), limit: 12)
        let completed = uniquePrefix(signals.filter { $0.signalKind == .completed }.map(\.trackSummary), limit: 10)

        var trackDates: [String: Date] = [:]
        var artistCounts: [String: Int] = [:]
        var artistLastPlayed: [String: Date] = [:]
        var skipPenalties: [String: Double] = [:]
        var loveAffinities: [String: Double] = [:]

        for entry in ledger {
            let ageHours = max(0, now.timeIntervalSince(entry.playedAt) / 3600.0)
            guard ageHours <= 24 * 14 else { continue }

            if trackDates[entry.trackID] == nil {
                trackDates[entry.trackID] = entry.playedAt
            }

            let artist = entry.artistNormalized
            if !artist.isEmpty {
                if ageHours <= 24 * 7 {
                    artistCounts[artist, default: 0] += 1
                }
                if artistLastPlayed[artist] == nil {
                    artistLastPlayed[artist] = entry.playedAt
                }

                // Exponential time-decay for negative skips (half-life ~25h) and positive affinities (half-life ~5 days)
                switch entry.outcomeRaw {
                case ListeningSignalKind.earlySkip.rawValue:
                    skipPenalties[artist, default: 0] += exp(-ageHours / 36.0)
                case ListeningSignalKind.loved.rawValue:
                    loveAffinities[artist, default: 0] += 1.4 * exp(-ageHours / 168.0)
                case ListeningSignalKind.completed.rawValue:
                    loveAffinities[artist, default: 0] += 0.45 * exp(-ageHours / 120.0)
                default:
                    break
                }
            }
        }

        // Seed positive affinity from connected subscription library as well
        for track in likedFromProvider {
            let artist = track.primaryArtistNormalized
            if !artist.isEmpty { loveAffinities[artist, default: 0] += 0.65 }
        }
        for track in recentFromProvider {
            let artist = track.primaryArtistNormalized
            if !artist.isEmpty { loveAffinities[artist, default: 0] += 0.25 }
        }

        // Echo-chamber / stagnation detector: 2+ consecutive skips OR last 6 plays within 7 days
        // stuck on <= 2 artists WITH at least 1 early skip (happily finishing an album never triggers a pivot).
        let recentWithinSevenDays = ledger.filter { entry in
            now.timeIntervalSince(entry.playedAt) <= 7 * 24 * 3600
        }
        let recentSix = Array(recentWithinSevenDays.prefix(6))
        let distinctRecentArtists = Set(recentSix.map(\.artistNormalized).filter { !$0.isEmpty })
        let hasEarlySkipInRecentSix = recentSix.contains { $0.outcomeRaw == ListeningSignalKind.earlySkip.rawValue }
        let artistClustered = recentSix.count >= 6 && distinctRecentArtists.count <= 2 && hasEarlySkipInRecentSix
        let isStagnating = profile.consecutiveEarlySkips >= 2 || artistClustered

        return TasteSnapshot(
            recentTracks: Array(recentFromProvider.prefix(15)),
            likedTracks: Array(likedFromProvider.prefix(20)),
            preferenceNotes: Array(notes),
            bannedArtists: Array(bans),
            recentlySkipped: skipped,
            recentlyLoved: loved,
            recentlyCompleted: completed,
            recentPlayedTrackDates: trackDates,
            recentPlayedArtistCounts: artistCounts,
            recentArtistLastPlayed: artistLastPlayed,
            artistSkipPenalties: skipPenalties,
            artistLoveAffinities: loveAffinities,
            explorationTemperature: profile.explorationTemperature,
            isStagnating: isStagnating,
            consecutiveEarlySkips: profile.consecutiveEarlySkips
        )
    }

    func resetAll() {
        try? context.delete(model: TastePreference.self)
        try? context.delete(model: ListeningSignalRecord.self)
        try? context.delete(model: PlayedTrackRecord.self)
        try? context.delete(model: CuriosityProfile.self)
        ledgerInsertsSincePrune = 0
        try? context.save()
    }

    private func fetchOrCreateCuriosityProfile() -> CuriosityProfile {
        let desc = FetchDescriptor<CuriosityProfile>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        if let existing = (try? context.fetch(desc))?.first {
            return existing
        }
        let created = CuriosityProfile()
        context.insert(created)
        return created
    }

    private func pruneSignalsIfNeeded() {
        let desc = FetchDescriptor<ListeningSignalRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        guard let all = try? context.fetch(desc), all.count > 200 else { return }
        for stale in all.dropFirst(200) {
            context.delete(stale)
        }
        try? context.save()
    }

    func pruneLedgerIfNeeded(now: Date = Date(), force: Bool = false) {
        guard force || ledgerInsertsSincePrune >= Self.ledgerPruneCadence else { return }
        ledgerInsertsSincePrune = 0

        let cutoff = now.addingTimeInterval(-14 * 24 * 3600)
        try? context.delete(model: PlayedTrackRecord.self, where: #Predicate<PlayedTrackRecord> { $0.playedAt < cutoff })

        let desc = FetchDescriptor<PlayedTrackRecord>(
            sortBy: [SortDescriptor(\.playedAt, order: .reverse)]
        )
        if let remaining = try? context.fetch(desc), remaining.count > 400 {
            for record in remaining.dropFirst(400) {
                context.delete(record)
            }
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
