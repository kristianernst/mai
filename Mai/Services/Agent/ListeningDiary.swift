import Foundation
import Observation

/// Writes down what was really heard, so the listener can ask for it again.
/// It stays on this device and is gone after the time they chose.
@MainActor
@Observable
final class ListeningDiary {
    private(set) var isPrivate = false
    private(set) var retention = RecallRetention.days14

    @ObservationIgnored private var journal: ListeningJournal?
    @ObservationIgnored private let makeJournal: @Sendable () throws -> ListeningJournal
    /// Writes happen in the order things happened.
    @ObservationIgnored private var writes: Task<Void, Never>?
    @ObservationIgnored private let knowledge: any SongKnowledge

    @ObservationIgnored private var session = UUID()
    @ObservationIgnored private var position = -1
    @ObservationIgnored private var play: Play?
    @ObservationIgnored private var lastHeardAt = Date()
    /// What they asked for last. It's only written down once three minutes of it have played.
    @ObservationIgnored private var asked: (ask: RecallAsk, heard: Double)?
    /// Told about everything new, and with true about everything that was taken away.
    @ObservationIgnored var onChange: (@MainActor (_ isErased: Bool) -> Void)?

    private struct Play {
        let id = UUID()
        let track: Track
        let requested: Bool
        /// Seconds that came out of the speaker. Seeking and pausing don't count.
        var heard = 0.0
        var place: Double?
        /// Nil until the song has really started, so a failed start is never history.
        var saved: Double?
    }

    init(inMemory: Bool = true, knowledge: any SongKnowledge = RecordShop(),
         open: (@Sendable () throws -> ListeningJournal)? = nil) {
        self.knowledge = knowledge
        self.makeJournal = open ?? { try ListeningJournal(inMemory: inMemory) }
    }

    /// Opens the diary and brings over the last two weeks once.
    func prepare(from memory: TasteMemoryStore) {
        // A song started while this runs is written down as it plays.
        let opened = Date()
        write { [weak self] journal in
            if try await journal.needsImport(), !memory.usingTemporaryStorage {
                try await journal.importOnce(RecallImport.read(from: memory, now: opened))
            }
            let retention = try await journal.retention()
            self?.retention = retention
            memory.keepsPlays = retention != .off
        }
    }

    // MARK: - While music plays

    func begin(_ track: Track, requested: Bool) {
        finish(.stopped)
        if Date().timeIntervalSince(lastHeardAt) > 1800 { newSession() }
        position += 1
        play = Play(track: track, requested: requested)
    }

    /// The kind of music they asked for, never their words.
    func ask(for topic: DreamTopic, headphones: Bool, moving: Bool) {
        asked = isPrivate || retention == .off ? nil : (RecallAsk(id: UUID(), at: Date(), topic: topic, headphones: headphones, moving: moving), 0)
    }

    private func listened(_ seconds: Double) {
        guard let asked else { return }
        self.asked = (asked.ask, asked.heard + seconds)
        guard asked.heard + seconds >= 180 else { return }
        self.asked = nil
        write { try await $0.note(asked.ask) }
        onChange?(false)
    }

    /// Called while a song plays. Only time that passes evenly was listened to.
    func hear(_ place: Double) {
        guard var play else { return }
        defer { self.play = play }
        if let before = play.place, place > before, place - before < 8 {
            play.heard += place - before
            listened(place - before)
        }
        play.place = place
        guard play.heard > 0 else { return }
        lastHeardAt = Date()
        if play.saved == nil {
            let (id, track, requested, session, position) = (play.id, play.track, play.requested, session, position)
            let start = Date().addingTimeInterval(-play.heard)
            write { try await $0.start(track, id: id, session: session, position: position, requested: requested, at: start) }
            play.saved = 0
        } else if play.heard - (play.saved ?? 0) >= 15 {
            save(play)
            play.saved = play.heard
        }
    }

    /// The song moved without being heard.
    func jump() { play?.place = nil }

    func finish(_ end: RecallPlay.End, length: Double = 0) {
        guard var play else { return }
        self.play = nil
        // The last look was a moment before the end.
        if end == .completed, let place = play.place, length > place, length - place < 8 { play.heard += length - place }
        guard play.saved != nil else { return }
        save(play, end: end)
        onChange?(false)
    }

    /// Takes out the last time a song played, also while it still does.
    func forgetLatestPlay(of track: Track) async {
        if play?.track.id == track.id { play = nil }
        if let latest = await plays().filter({ $0.track.id == track.id }).max(by: { $0.startedAt < $1.startedAt }) { await delete(latest) }
    }

    /// iOS may close the app while it's in the background.
    func save() { if let play, play.saved != nil { save(play) } }

    private func save(_ play: Play, end: RecallPlay.End? = nil) {
        let (id, heard) = (play.id, play.heard)
        write { try await $0.update(id, heard: heard, end: end) }
    }

    func heart(_ track: Track, isLoved: Bool) {
        let date = Date()
        write { try await $0.heart(track, isLoved: isLoved, at: date) }
        onChange?(!isLoved)
    }

    // MARK: - Asking

    func answer(_ intent: RecallIntent, shown: RecallAnswer?, provider: MusicProviderKind, bannedTerms: [String]) async -> RecallAnswer? {
        await ask { [knowledge] in
            try await $0.answer(intent, shown: shown, provider: provider, knowledge: knowledge, bannedTerms: bannedTerms)
        }
    }

    // MARK: - The listener's own choices

    func setPrivate(_ isPrivate: Bool) {
        guard isPrivate != self.isPrivate else { return }
        finish(.stopped)
        newSession()
        self.isPrivate = isPrivate
        asked = nil
        write { await $0.setPrivate(isPrivate) }
    }

    /// Nil while the diary can't be read. Until then nobody knows what they chose.
    func chosenRetention() async -> RecallRetention? { await ask { try await $0.retention() } }

    func setRetention(_ retention: RecallRetention) {
        if retention == .off { (play, asked) = (nil, nil) }
        newSession()
        self.retention = retention
        write { try await $0.setRetention(retention) }
        onChange?(true)
    }

    func plays(from sources: MusicSources? = nil, since start: Date = .distantPast) async -> [RecallPlay] {
        let kinds = MusicProviderKind.allCases.filter { sources?.supports($0) ?? true }
        return await ask { try await $0.plays(from: kinds, since: start) } ?? []
    }

    func export(from sources: MusicSources? = nil) async -> String? {
        let kinds = MusicProviderKind.allCases.filter { sources?.supports($0) ?? true }
        return await ask { try await $0.exportText(from: kinds) }
    }

    func delete(_ play: RecallPlay) async { await ask { try await $0.delete(play: play.id) }; onChange?(true) }
    func restore(_ plays: [RecallPlay]) async { if !plays.isEmpty { await ask { try await $0.restore(plays) }; onChange?(true) } }
    func asks() async -> [RecallAsk] { await ask { try await $0.asks() } ?? [] }
    func forget(asks topic: DreamTopic) async -> [RecallAsk] {
        if asked?.ask.topic.key == topic.key { asked = nil }
        return await ask { try await $0.forget(asks: topic) } ?? []
    }
    func restore(asks: [RecallAsk]) async { if !asks.isEmpty { await ask { try await $0.restore(asks) }; onChange?(true) } }
    func dreamRows() async -> (retention: RecallRetention, plays: [RecallPlay], hearts: [RecallHeart], asks: [RecallAsk])? {
        guard !isPrivate, retention != .off else { return nil }
        return await ask { try await $0.dreamRows() } ?? nil
    }

    /// Everything by one artist goes. A heart is written down with the song's number only, so the songs that
    /// ever had one are needed, too. Returns it, for a change of mind.
    func forget(artist name: String, hearted songs: [Track]) async -> (plays: [RecallPlay], hearts: [RecallHeart]) {
        let theirs = await plays().filter { TasteNote.isBy(name, $0.track.artist) }
        for play in theirs { await delete(play) }
        let hearts = await ask { try await $0.forget(heartsOf: songs + theirs.map(\.track)) } ?? []
        onChange?(true)
        return (theirs, hearts)
    }
    func restore(_ hearts: [RecallHeart]) async { if !hearts.isEmpty { await ask { try await $0.restore(hearts) }; onChange?(true) } }
    func forget(_ provider: MusicProviderKind) async { await ask { try await $0.forget(provider: provider) }; onChange?(true) }
    func delete(day: Date) async { await ask { try await $0.delete(day: day) }; onChange?(true) }

    func deleteAll() async {
        (play, asked) = (nil, nil)
        newSession()
        await ask { try await $0.deleteAll() }
        onChange?(true)
    }

    func prune() { write { try await $0.prune() } }

    private func newSession() {
        session = UUID()
        position = -1
    }

    // MARK: - One thing at a time

    private func write(_ work: @escaping @MainActor (ListeningJournal) async throws -> Void) {
        let before = writes
        writes = Task { [weak self] in
            await before?.value
            guard let journal = await self?.opened() else { return }
            try? await work(journal)
        }
    }

    @discardableResult
    private func ask<Answer>(_ work: @escaping @MainActor (ListeningJournal) async throws -> Answer) async -> Answer? {
        await writes?.value
        guard let journal = await opened() else { return nil }
        return try? await work(journal)
    }

    /// Nil while the phone is locked and its files can't be read.
    private func opened() async -> ListeningJournal? {
        if let journal { return journal }
        let makeJournal = makeJournal
        let opened = await Task.detached(priority: .utility) { try? makeJournal() }.value
        if journal == nil { journal = opened }
        return journal
    }
}
