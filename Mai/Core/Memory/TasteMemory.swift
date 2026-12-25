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
    var provider: String?

    var signalKind: ListeningSignalKind? {
        ListeningSignalKind(rawValue: signalKindRaw)
    }

    init(trackSummary: String, kind: ListeningSignalKind, createdAt: Date = Date(), provider: MusicProviderKind? = nil) {
        self.trackSummary = trackSummary
        self.provider = provider?.rawValue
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
    // Optional columns let older plays continue to train from their summary.
    var title: String?
    var artist: String?
    var album: String?
    var duration: Double?
    var year: Int?
    var provider: String?
    /// Whether the listener named this song themselves.
    var wasRequested: Bool?
    /// Time of day, movement and headphones or speaker, as a `TasteMoment`.
    var moment: Data?

    init(track: Track, playedAt: Date, wasDiscovery: Bool, outcomeRaw: String = "started") {
        trackID = track.id
        artistNormalized = track.primaryArtistNormalized
        trackSummary = track.summaryLine
        self.playedAt = playedAt
        self.wasDiscovery = wasDiscovery
        self.outcomeRaw = outcomeRaw
        title = track.title
        artist = track.artist
        album = track.album
        duration = track.durationSeconds
        year = track.releaseYear
        provider = track.provider.rawValue
    }

    var trainingTrack: Track {
        let parts = title == nil || artist == nil ? trackSummary.components(separatedBy: " — ") : []
        // Playback identifiers and provider are deliberately excluded from the features.
        return Track(named: title ?? parts.dropLast().joined(separator: " — "), by: artist ?? parts.last ?? artistNormalized,
                     id: trackID, album: album, durationSeconds: duration, releaseYear: year)
    }
}

/// A song the listener loves. Unlike listening history, it never expires.
@Model
final class LovedSong {
    var trackID: String = ""
    var recording: String = ""
    var title: String = ""
    var artist: String = ""
    var provider: String = ""
    var lovedAt: Date = Date()
    /// False once removed. The row stays until the music account knows.
    var isLoved: Bool = true
    var needsSync: Bool = false

    init(track: Track, lovedAt: Date, needsSync: Bool) {
        trackID = track.id
        recording = Self.recording(track)
        title = track.title
        artist = track.artist
        provider = track.provider.rawValue
        self.lovedAt = lovedAt
        self.needsSync = needsSync
    }

    /// Match another upload of the same recording, but not a remix or live cut.
    static func recording(_ track: Track) -> String {
        track.title.lowercased().trimmingCharacters(in: .whitespaces) + "|" + track.primaryArtistNormalized
    }

    var track: Track? {
        guard let kind = MusicProviderKind(rawValue: provider) else { return nil }
        return Track(id: trackID, uri: kind.service.uri(for: trackID),
                     title: title, artist: artist, album: nil, durationSeconds: nil, provider: kind)
    }
}

/// What the listener said about something Mai learned, such as “that’s wrong”.
@Model
final class SavedCorrection {
    var pattern: Data = Data()
    var correction: Data = Data()

    init(pattern: Data, correction: Data) {
        self.pattern = pattern
        self.correction = correction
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
    private static let historyWindow: TimeInterval = 14 * 86400
    let container: ModelContainer
    private(set) var usingTemporaryStorage = false
    /// A private session leaves no trace. A heart still counts, because it was given on purpose.
    var isPrivate = false
    /// Told when something the listener said, corrected or took away changes what may be concluded.
    var onEdit: (() -> Void)?
    /// False while the listener has turned their history off.
    var keepsPlays = true
    private var isSilent: Bool { isPrivate || !keepsPlays }
    /// What Mai knows about songs. Without it, taste goes by title and artist alone.
    var knowledge: (any SongKnowledge)? { didSet { invalidateFit() } }
    private var fitted: (model: LocalTasteModel, asOf: Date, expires: Date)?
    private var revision: UInt64 = 0
    private func invalidateFit() {
        revision &+= 1
        fitted = nil
    }
    private var context: ModelContext { container.mainContext }
    private var ledgerInsertsSincePrune: Int = 0
    private static let ledgerPruneCadence = 10

    init(inMemory: Bool = false) {
        let schema = Schema([
            TastePreference.self,
            ListeningSignalRecord.self,
            PlayedTrackRecord.self,
            LovedSong.self,
            CuriosityProfile.self,
            SavedCorrection.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        do {
            self.container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            // A locked or unavailable store must never erase the listener's history.
            usingTemporaryStorage = !inMemory
            let memConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            self.container = try! ModelContainer(for: schema, configurations: [memConfig])
        }
        keepEarlierHearts()
    }

    // MARK: - For a dream

    /// What they said and blocked, oldest first, as far as it's clear what it's about.
    var dreamNotes: [DreamNote] {
        told.reversed().enumerated().compactMap { index, saved in
            DreamTopic(note: saved.note, isBlocked: saved.isBan).map {
                DreamNote(id: index, topic: $0, words: saved.note, rule: saved.isBan ? .avoid : .like, at: saved.createdAt)
            }
        }
    }

    /// Headphones and movement, for plays that can't be mistaken for another one.
    func moments(of plays: [RecallPlay]) -> [UUID: TasteMoment] {
        let records = ((try? context.fetch(FetchDescriptor<PlayedTrackRecord>(predicate: #Predicate { $0.moment != nil }))) ?? [])
        let bySong = Dictionary(grouping: records, by: \.trackID), decoder = JSONDecoder()
        return Dictionary(uniqueKeysWithValues: plays.compactMap { play in
            let near = (bySong[play.track.id] ?? []).filter { abs($0.playedAt.timeIntervalSince(play.startedAt)) < 30 }
            guard near.count == 1, let moment = near[0].moment.flatMap({ try? decoder.decode(TasteMoment.self, from: $0) }) else { return nil }
            return (play.id, moment)
        })
    }

    // MARK: - Loved songs

    /// Hearts used to live in the 14-day history. Move them before it expires.
    private func keepEarlierHearts() {
        guard (try? context.fetchCount(FetchDescriptor<LovedSong>())) == 0 else { return }
        let loved = ListeningSignalKind.loved.rawValue
        let plays = (try? context.fetch(FetchDescriptor<PlayedTrackRecord>(
            predicate: #Predicate { $0.outcomeRaw == loved }, sortBy: [SortDescriptor(\.playedAt, order: .reverse)]
        ))) ?? []
        var seen = Set<String>()
        for play in plays {
            let track = play.trainingTrack
            guard seen.insert(LovedSong.recording(track)).inserted else { continue }
            // Earlier versions sent each heart once and never checked.
            context.insert(LovedSong(track: track, lovedAt: play.playedAt, needsSync: true))
        }
        if !seen.isEmpty { try? context.save() }
    }

    private func lovedSong(for track: Track) -> LovedSong? {
        let id = track.id, provider = track.provider.rawValue, recording = LovedSong.recording(track)
        let matches = (try? context.fetch(FetchDescriptor<LovedSong>(
            predicate: #Predicate { ($0.trackID == id && $0.provider == provider) || $0.recording == recording }
        ))) ?? []
        return matches.first { $0.trackID == id } ?? matches.first
    }

    func isLoved(_ track: Track) -> Bool { lovedSong(for: track)?.isLoved == true }

    /// True when the listener removed this heart but the account doesn't know yet.
    func isUnloved(_ track: Track) -> Bool { lovedSong(for: track)?.isLoved == false }

    func lovedSongs(limit: Int? = nil) -> [Track] {
        var desc = FetchDescriptor<LovedSong>(
            predicate: #Predicate { $0.isLoved }, sortBy: [SortDescriptor(\.lovedAt, order: .reverse)]
        )
        desc.fetchLimit = limit
        return ((try? context.fetch(desc)) ?? []).compactMap(\.track)
    }

    /// Hearts to add to or remove from a music account, oldest first.
    func unsentHearts(for provider: MusicProviderKind) -> [(track: Track, isLoved: Bool)] {
        let kind = provider.rawValue
        return ((try? context.fetch(FetchDescriptor<LovedSong>(
            predicate: #Predicate { $0.needsSync && $0.provider == kind }, sortBy: [SortDescriptor(\.lovedAt)]
        ))) ?? []).compactMap { song in song.track.map { ($0, song.isLoved) } }
    }

    /// Ignore a reply that arrives after the listener changed their mind again.
    func markHeartSent(_ track: Track, isLoved: Bool) {
        guard let song = lovedSong(for: track), song.isLoved == isLoved else { return }
        song.needsSync = false
        if !isLoved { context.delete(song) }
        try? context.save()
    }

    /// Take back a heart along with what it taught the ranker.
    func removeHeart(_ track: Track, at date: Date = Date()) {
        let song = lovedSong(for: track) ?? {
            // The heart came from the music account, so it's new here.
            let song = LovedSong(track: track, lovedAt: date, needsSync: true)
            context.insert(song)
            return song
        }()
        song.isLoved = false
        song.needsSync = true
        let id = track.id, loved = ListeningSignalKind.loved.rawValue, summary = track.summaryLine
        for play in (try? context.fetch(FetchDescriptor<PlayedTrackRecord>(
            predicate: #Predicate { $0.trackID == id && $0.outcomeRaw == loved }))) ?? [] {
            play.outcomeRaw = "started"
            if play.wasDiscovery {
                let profile = fetchOrCreateCuriosityProfile()
                profile.explorationTemperature = max(0.15, profile.explorationTemperature - 0.06)
            }
        }
        try? context.delete(model: ListeningSignalRecord.self,
                            where: #Predicate { $0.trackSummary == summary && $0.signalKindRaw == loved })
        invalidateFit()
        try? context.save()
    }

    // MARK: - What the listener told Mai

    /// Their own words, newest first. Blocked music has a list of its own.
    var notes: [TasteNote] { told.filter { !$0.isBan }.map(TasteNote.init) }

    private var told: [TastePreference] {
        (try? context.fetch(FetchDescriptor<TastePreference>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
    }

    /// The same thing said twice is one note. In a private session only a block is written down.
    @discardableResult
    func addPreference(_ note: String, isBan: Bool = false) -> TasteNote? {
        let words = isBan ? note.trimmingCharacters(in: .whitespacesAndNewlines) : TasteNote.tidy(note)
        guard !words.isEmpty, isBan || !isPrivate else { return nil }
        let known = told.first { $0.isBan == isBan && $0.note.caseInsensitiveCompare(words) == .orderedSame }
        let saved = known ?? TastePreference(note: words, isBan: isBan)
        if known == nil { context.insert(saved) } else { saved.createdAt = Date() }
        try? context.save()
        onEdit?()
        return TasteNote(saved)
    }

    func forget(_ note: TasteNote) -> Forgotten { remove(told.filter { $0.persistentModelID == note.id }) }

    /// “Forget what I said about techno.” Their words about it go, and a block on it ends.
    func forget(about words: String) -> Forgotten {
        var gone = remove(told.filter { TasteNote($0).isAbout(words) })
        gone.away = welcomeBack(about: words)
        return gone
    }

    /// “You can play Nickelback again.”
    func allow(_ name: String) -> Forgotten {
        var gone = remove(told.filter { $0.isBan && TasteNote($0).isAbout(name) })
        gone.away = welcomeBack(about: name)
        return gone
    }

    /// “I don't like techno anymore.” What Mai concluded about it no longer counts either.
    func forget(style name: String) -> Forgotten {
        var gone = remove(told.filter { !$0.isBan && TasteNote($0).isAbout(name) })
        let pattern = TastePattern.genre(name.lowercased())
        if corrections[pattern] == nil {
            correct(pattern, .wrong)
            gone.patterns = [pattern]
        }
        return gone
    }

    private func remove(_ rows: [TastePreference]) -> Forgotten {
        var gone = Forgotten()
        gone.notes = rows.map { TastePreference(note: $0.note, isBan: $0.isBan, createdAt: $0.createdAt) }
        rows.forEach(context.delete)
        if !rows.isEmpty {
            try? context.save()
            onEdit?()
        }
        return gone
    }

    /// “No, keep it.” Everything is back where it was.
    func restore(_ gone: Forgotten) {
        for (track, date) in gone.hearts {
            let song = lovedSong(for: track) ?? {
                let song = LovedSong(track: track, lovedAt: date, needsSync: true)
                context.insert(song)
                return song
            }()
            (song.isLoved, song.lovedAt, song.needsSync) = (true, date, true)
        }
        gone.notes.forEach(context.insert)
        gone.plays.forEach(context.insert)
        gone.signals.forEach(context.insert)
        away.merge(gone.away) { $1 }
        for pattern in gone.patterns { correct(pattern, nil) }
        try? context.save()
        invalidateFit()
        onEdit?()
    }

    /// Lightweight predicate fetch returning only banned artists/terms (avoids rebuilding a full snapshot).
    func bannedArtists() -> [String] {
        let descriptor = FetchDescriptor<TastePreference>(
            predicate: #Predicate<TastePreference> { $0.isBan == true },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        let bans = (try? context.fetch(descriptor)) ?? []
        return bans.map(\.note) + leftOut
    }

    /// What nobody wants to hear tonight. It's forgotten when the time is up or the app closes.
    private var away: [String: Date] = [:]
    private var leftOut: [String] { away.filter { $0.value > Date() }.keys.sorted() }

    func leaveOut(_ term: String, until date: Date) { away[term] = date }
    func welcomeBack(_ term: String) { away = away.filter { $0.key.caseInsensitiveCompare(term) != .orderedSame } }
    private func welcomeBack(about words: String) -> [String: Date] {
        let back = away.filter { TasteNote.isAbout(words, in: $0.key) }
        for term in back.keys { away[term] = nil }
        return back
    }

    /// Logs track playback start to the persistent 14-day exposure ledger.
    func recordPlayStart(track: Track, wasDiscovery: Bool = false, wasRequested: Bool = false, moment: TasteMoment? = nil,
                         at date: Date = Date()) {
        guard !isSilent else { return }
        let play = PlayedTrackRecord(track: track, playedAt: date, wasDiscovery: wasDiscovery)
        play.wasRequested = wasRequested
        if track.provider.allowsLearning { play.moment = moment.flatMap { try? JSONEncoder().encode($0) } }
        context.insert(play)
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
        guard !isSilent || kind == .loved else { return }
        // Targeted predicate fetch for the most recent play of this track (no full-table scan).
        let targetTrackID = track.id
        var ledgerDesc = FetchDescriptor<PlayedTrackRecord>(
            predicate: #Predicate<PlayedTrackRecord> { $0.trackID == targetTrackID },
            sortBy: [SortDescriptor(\.playedAt, order: .reverse)]
        )
        ledgerDesc.fetchLimit = 1
        let latest = (try? context.fetch(ledgerDesc))?.first
        let matchingPlay = latest.flatMap { (0..<3600).contains(date.timeIntervalSince($0.playedAt)) ? $0 : nil }

        if kind == .loved {
            if let song = lovedSong(for: track) {
                if !song.isLoved { song.isLoved = true; song.lovedAt = date; song.needsSync = true }
            } else {
                context.insert(LovedSong(track: track, lovedAt: date, needsSync: true))
            }
            try? context.save()
        }
        guard !isSilent else { return }

        let previousOutcome = matchingPlay?.outcomeRaw
        // A transport event cannot undo an explicit heart on the same play.
        guard previousOutcome != kind.rawValue, previousOutcome != ListeningSignalKind.loved.rawValue else { return }
        let effectiveDiscovery = wasDiscovery || (matchingPlay?.wasDiscovery ?? false)
        context.insert(ListeningSignalRecord(trackSummary: track.summaryLine, kind: kind, createdAt: date, provider: track.provider))
        if let matchingPlay {
            matchingPlay.outcomeRaw = kind.rawValue
            matchingPlay.wasDiscovery = effectiveDiscovery
        } else {
            context.insert(PlayedTrackRecord(track: track, playedAt: date, wasDiscovery: wasDiscovery,
                                             outcomeRaw: kind.rawValue))
            ledgerInsertsSincePrune += 1
        }
        invalidateFit()

        let profile = fetchOrCreateCuriosityProfile()
        if date.timeIntervalSince(profile.updatedAt) >= Self.historyWindow {
            profile.explorationTemperature = 0.30
            profile.consecutiveEarlySkips = 0
        }
        switch kind {
        case .loved:
            profile.consecutiveEarlySkips = 0
            if effectiveDiscovery { profile.explorationTemperature = min(0.55, profile.explorationTemperature + 0.06) }
        case .completed:
            // A song that played to its end may have played to an empty room.
            profile.consecutiveEarlySkips = 0
        case .earlySkip:
            profile.consecutiveEarlySkips += 1
            if effectiveDiscovery {
                profile.explorationTemperature = max(0.15, profile.explorationTemperature - 0.05)
            }
        }
        profile.updatedAt = date
        try? context.save()
        pruneSignalsIfNeeded()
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
        let cutoff = now.addingTimeInterval(-Self.historyWindow)
        let signalDescriptor = FetchDescriptor<ListeningSignalRecord>(
            predicate: #Predicate { $0.createdAt > cutoff && $0.createdAt <= now },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        let ledgerDescriptor = FetchDescriptor<PlayedTrackRecord>(
            sortBy: [SortDescriptor(\.playedAt, order: .reverse)]
        )

        let prefs = (try? context.fetch(prefDescriptor)) ?? []
        let signals = (try? context.fetch(signalDescriptor)) ?? []
        let ledger = (try? context.fetch(ledgerDescriptor)) ?? []
        let profile = fetchOrCreateCuriosityProfile()
        let profileActive = profile.updatedAt > cutoff && profile.updatedAt <= now
        let consecutiveSkips = profileActive ? profile.consecutiveEarlySkips : 0

        let notes = prefs.filter { !$0.isBan }.prefix(16).map(\.note)
        let bans = prefs.filter(\.isBan).map(\.note) + leftOut
        var summaries: [ListeningSignalKind: [String]] = [:], shareable = Set<String>()
        for signal in signals {
            guard let kind = signal.signalKind,
                  summaries[kind, default: []].count < (kind == .loved ? 12 : 10) else { continue }
            let summary = signal.trackSummary
            if !summaries[kind, default: []].contains(summary) {
                summaries[kind, default: []].append(summary)
            }
            if signal.provider.flatMap(MusicProviderKind.init)?.service.terms.sharingTaste == true { shareable.insert(summary) }
        }

        var trackDates: [String: Date] = [:]
        var recordingDates: [String: Date] = [:]
        var artistCounts: [String: Int] = [:]
        var artistLastPlayed: [String: Date] = [:]
        var skipPenalties: [String: Double] = [:]
        var loveAffinities: [String: Double] = [:]
        var recentCount = 0
        var distinctRecentArtists = Set<String>()
        var hasEarlySkipInRecentSix = false

        // SwiftData reads are main-actor work. Visit the newest-first ledger once.
        for entry in ledger {
            let playedAt = entry.playedAt
            guard playedAt > cutoff else { break }
            guard playedAt <= now else { continue }
            let ageHours = now.timeIntervalSince(playedAt) / 3600.0

            let id = entry.trackID
            let outcome = entry.outcomeRaw
            if trackDates[id] == nil {
                trackDates[id] = playedAt
            }
            // The ledger already holds the normalized artist. Avoid decoding
            // every training field on the main actor just to check duplicates.
            let artist = entry.artistNormalized
            let key = Track.recordingKey(title: entry.title ?? entry.trainingTrack.title,
                                         artistKey: artist, id: id)
            if recordingDates[key] == nil { recordingDates[key] = playedAt }

            if ageHours <= 24 * 7 && recentCount < 6 {
                recentCount += 1
                if !artist.isEmpty { distinctRecentArtists.insert(artist) }
                if outcome == ListeningSignalKind.earlySkip.rawValue { hasEarlySkipInRecentSix = true }
            }

            if !artist.isEmpty {
                if ageHours <= 24 * 7 {
                    artistCounts[artist, default: 0] += 1
                }
                if artistLastPlayed[artist] == nil {
                    artistLastPlayed[artist] = playedAt
                }

                // Exponential time-decay for negative skips (half-life ~25h) and positive affinities (half-life ~5 days)
                switch outcome {
                case ListeningSignalKind.earlySkip.rawValue:
                    skipPenalties[artist, default: 0] += exp(-ageHours / 36.0)
                case ListeningSignalKind.loved.rawValue:
                    loveAffinities[artist, default: 0] += 1.4 * exp(-ageHours / 168.0)
                case ListeningSignalKind.completed.rawValue where entry.wasRequested == true:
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
        let artistClustered = recentCount == 6 && distinctRecentArtists.count <= 2 && hasEarlySkipInRecentSix
        let isStagnating = consecutiveSkips >= 2 || artistClustered

        return TasteSnapshot(
            recentTracks: Array(recentFromProvider.prefix(15)),
            likedTracks: Array(likedFromProvider.prefix(20)),
            preferenceNotes: Array(notes),
            bannedArtists: Array(bans),
            recentlySkipped: summaries[.earlySkip] ?? [],
            recentlyLoved: summaries[.loved] ?? [],
            recentlyCompleted: summaries[.completed] ?? [],
            shareable: shareable,
            recentPlayedTrackDates: trackDates,
            recentPlayedRecordingDates: recordingDates,
            recentPlayedArtistCounts: artistCounts,
            recentArtistLastPlayed: artistLastPlayed,
            artistSkipPenalties: skipPenalties,
            artistLoveAffinities: loveAffinities,
            explorationTemperature: profileActive ? profile.explorationTemperature : 0.30,
            isStagnating: isStagnating,
            consecutiveEarlySkips: consecutiveSkips
        )
    }

    /// Show an existing heart on replay without training the same love again.
    func recentlyLoved(_ track: Track, now: Date = Date()) -> Bool {
        let id = track.id
        let artist = track.primaryArtistNormalized
        let cutoff = now.addingTimeInterval(-Self.historyWindow)
        let loved = ListeningSignalKind.loved.rawValue
        var desc = FetchDescriptor<PlayedTrackRecord>(
            predicate: #Predicate {
                $0.trackID == id && $0.artistNormalized == artist && $0.outcomeRaw == loved &&
                $0.playedAt > cutoff && $0.playedAt <= now
            }
        )
        desc.fetchLimit = 1
        return (try? context.fetch(desc).isEmpty) == false
    }

    func recentRecordingIDs() -> [String] {
        let now = Date()
        let cutoff = now.addingTimeInterval(-Self.historyWindow)
        var desc = FetchDescriptor<PlayedTrackRecord>(
            predicate: #Predicate { $0.playedAt > cutoff && $0.playedAt <= now && $0.outcomeRaw != "early_skip" },
            sortBy: [SortDescriptor(\.playedAt, order: .reverse)]
        )
        desc.fetchLimit = 24
        return (try? context.fetch(desc).map(\.trackID)) ?? []
    }

    /// Replay one outcome per exposure off the UI thread. Only the capped ledger
    /// persists. Rebuild on feedback, expiry, or a change to the training window.
    func fittedModel(now: Date = Date()) async -> LocalTasteModel {
        // Feedback can change while the fit runs. Retry with the new ledger, never
        // publish weights from before a reset.
        for _ in 0..<3 where !Task.isCancelled {
            if let result = await fitIfCurrent(now: now) { return result }
        }
        return LocalTasteModel()
    }

    private func fitIfCurrent(now: Date) async -> LocalTasteModel? {
        if let fitted, now >= fitted.asOf, now < fitted.expires { return fitted.model }
        let cutoff = now.addingTimeInterval(-Self.historyWindow)
        var desc = FetchDescriptor<PlayedTrackRecord>(
            predicate: #Predicate { $0.playedAt > cutoff && $0.playedAt <= now && $0.outcomeRaw != "started" },
            sortBy: [SortDescriptor(\.playedAt, order: .reverse)]
        )
        desc.fetchLimit = 200
        // Some services don't allow their content to train anything.
        let plays = ((try? context.fetch(desc)) ?? []).filter { $0.provider.flatMap(MusicProviderKind.init)?.allowsLearning != false }
        let examples = plays.reversed().compactMap { entry in
            ListeningSignalKind(rawValue: entry.outcomeRaw).map {
                LocalTasteModel.Example(track: entry.trainingTrack, kind: $0, discovery: entry.wasDiscovery, date: entry.playedAt,
                                        moment: entry.moment.flatMap { try? JSONDecoder().decode(TasteMoment.self, from: $0) } ?? TasteMoment())
            }
        }
        let version = revision, knowledge = knowledge, corrections = corrections
        let model = await Task.detached(priority: .userInitiated) {
            // Learning by genre and feel only works once Mai knows most of what they play.
            let known = knowledge.map { shop in examples.count { shop.facts(for: $0.track) != nil } } ?? 0
            return LocalTasteModel.fit(examples, now: now, knowledge: known * 2 >= max(1, examples.count) ? knowledge : nil, corrections: corrections)
        }.value
        guard version == revision else { return nil }
        let expires = min(now.addingTimeInterval(600), (examples.first?.date ?? now).addingTimeInterval(Self.historyWindow))
        fitted = (model, now, expires)
        return model
    }

    /// What the listener has put right. It outlives the plays Mai learned from.
    var corrections: [TastePattern: TasteCorrection] {
        let saved = (try? context.fetch(FetchDescriptor<SavedCorrection>())) ?? [], decoder = JSONDecoder()
        return Dictionary(saved.compactMap { row in
            guard let pattern = try? decoder.decode(TastePattern.self, from: row.pattern),
                  let correction = try? decoder.decode(TasteCorrection.self, from: row.correction) else { return nil }
            return (pattern, correction)
        }) { _, last in last }
    }

    func correct(_ pattern: TastePattern, _ correction: TasteCorrection?) {
        var all = corrections
        all[pattern] = correction
        try? context.delete(model: SavedCorrection.self)
        let encoder = JSONEncoder()
        for (pattern, correction) in all {
            guard let pattern = try? encoder.encode(pattern), let correction = try? encoder.encode(correction) else { continue }
            context.insert(SavedCorrection(pattern: pattern, correction: correction))
        }
        try? context.save()
        invalidateFit()
        onEdit?()
    }

    func removeBan(_ term: String) throws {
        welcomeBack(term)
        try context.transaction {
            try context.delete(model: TastePreference.self, where: #Predicate { $0.isBan && $0.note == term })
        }
        onEdit?()
    }

    /// “That was my kid, don't count it.” The last time this song played teaches nothing. A heart stays.
    func forgetLatestPlay(of track: Track) {
        let id = track.id, summary = track.summaryLine, loved = ListeningSignalKind.loved.rawValue
        var latest = FetchDescriptor<PlayedTrackRecord>(predicate: #Predicate { $0.trackID == id }, sortBy: [SortDescriptor(\.playedAt, order: .reverse)])
        latest.fetchLimit = 1
        guard let play = (try? context.fetch(latest))?.first else { return }
        let since = play.playedAt
        try? context.delete(model: ListeningSignalRecord.self, where: #Predicate { $0.trackSummary == summary && $0.createdAt >= since && $0.signalKindRaw != loved })
        context.delete(play)
        try? context.save()
        invalidateFit()
    }

    /// “Forget that I like Coldplay”: their words, the hearts and the plays go, and nobody is blocked.
    func forget(artist name: String) -> Forgotten {
        func isTheirs(_ artist: String) -> Bool { TasteNote.isBy(name, artist) }
        let hearts = ((try? context.fetch(FetchDescriptor<LovedSong>(predicate: #Predicate { $0.isLoved }))) ?? []).filter { isTheirs($0.artist) }
        let plays = ((try? context.fetch(FetchDescriptor<PlayedTrackRecord>())) ?? []).filter { isTheirs($0.artist ?? "") }
        let signals = ((try? context.fetch(FetchDescriptor<ListeningSignalRecord>())) ?? []).filter { $0.trackSummary.localizedCaseInsensitiveContains(name) }
        // Copy them first. Taking a heart back changes the plays as well.
        var gone = remove(told.filter { !$0.isBan && TasteNote($0).isAbout(name) })
        gone.hearts = hearts.compactMap { song in song.track.map { ($0, song.lovedAt) } }
        gone.plays = plays.map(\.copy)
        gone.signals = signals.map(\.copy)
        for (song, _) in gone.hearts { removeHeart(song) }
        plays.forEach(context.delete)
        signals.forEach { if !$0.isDeleted { context.delete($0) } }
        try? context.save()
        invalidateFit()
        return gone
    }

    /// Everything learned from one music account, for when it is disconnected.
    func forget(_ provider: MusicProviderKind) throws {
        let name = provider.rawValue
        try context.transaction {
            try context.delete(model: PlayedTrackRecord.self, where: #Predicate { $0.provider == name })
            try context.delete(model: ListeningSignalRecord.self, where: #Predicate { $0.provider == name })
            try context.delete(model: LovedSong.self, where: #Predicate { $0.provider == name })
        }
        invalidateFit()
    }

    /// What played goes, and with it everything concluded from it. Hearts, blocked
    /// music and corrections were given on purpose and stay.
    func forgetPlays() throws {
        try context.transaction {
            try context.delete(model: PlayedTrackRecord.self)
            try context.delete(model: ListeningSignalRecord.self)
            try context.delete(model: CuriosityProfile.self)
        }
        invalidateFit()
        ledgerInsertsSincePrune = 0
    }

    func resetAll() throws {
        try context.transaction {
            try context.delete(model: TastePreference.self)
            try context.delete(model: ListeningSignalRecord.self)
            try context.delete(model: PlayedTrackRecord.self)
            try context.delete(model: LovedSong.self)
            try context.delete(model: CuriosityProfile.self)
            try context.delete(model: SavedCorrection.self)
        }
        invalidateFit()
        ledgerInsertsSincePrune = 0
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
        let cutoff = now.addingTimeInterval(-Self.historyWindow)
        try? context.delete(model: PlayedTrackRecord.self, where: #Predicate<PlayedTrackRecord> { $0.playedAt <= cutoff })
        try? context.delete(model: ListeningSignalRecord.self, where: #Predicate<ListeningSignalRecord> { $0.createdAt <= cutoff })

        let desc = FetchDescriptor<PlayedTrackRecord>(
            sortBy: [SortDescriptor(\.playedAt, order: .reverse)]
        )
        if let remaining = try? context.fetch(desc), remaining.count > 400 {
            invalidateFit()
            for record in remaining.dropFirst(400) {
                context.delete(record)
            }
        }
        try? context.save()
    }
}
