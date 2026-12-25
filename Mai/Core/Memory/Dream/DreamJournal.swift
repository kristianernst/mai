import Foundation

/// Explicit editorial approval of a *recording*, never of everything by an artist.
/// An album needs a verified edition, including its order and complete track count.
struct DreamCredit: Sendable {
    let artist: String
    let title: String
    var release: (album: String, number: Int, total: Int)?
}

enum DreamJournal {
    /// Pass the journal's newest-first rows, with exact, unambiguous moment matches only.
    static func replay(_ plays: [RecallPlay], hearts: [RecallHeart], banned: [String],
                       corrections: [TastePattern: TasteCorrection], knowledge: any SongKnowledge = SongLibrary.shared,
                       approved: [String: DreamCredit] = [:], moments: [UUID: TasteMoment] = [:]) throws -> [DreamPlay] {
        let filter = DreamFilter(banned, corrections)
        var loved = [String: Date]()
        for heart in hearts where heart.provider.allowsLearning && heart.current && heart.isLoved {
            try Task.checkCancellation()
            loved[heart.song] = heart.at
        }
        var result = [DreamPlay]()
        var seen = Set<UUID>()
        for row in plays.reversed() {
            try Task.checkCancellation()
            let track = row.track
            guard track.provider.allowsLearning, !track.id.isEmpty, seen.insert(row.id).inserted,
                  !filter.bans.matches(track), let heard = row.heard, heard.isFinite, heard > 0 else { continue }
            let facts = knowledge.facts(for: track)
            let genres = facts?.genres ?? []
            guard !genres.contains(where: { DreamTopic.style($0.name).isOffLimits }),
                  facts?.feels.contains(where: { DreamCatalogue.sensitiveFeel($0.name) }) != true else { continue }
            let review = DreamCatalogue.review(track.artist, title: track.title)
            guard review != .excluded else { continue }
            let credit = approved[track.id].flatMap { item in
                item.artist == track.artist && item.title == track.title ? item : nil
            }
            let styles = genres.compactMap { label -> String? in
                guard label.weight.isFinite, label.weight > 0 else { return nil }
                return StyleBook.style(named: label.name)?.name
            }
            let sounds = DreamSound.sounds(in: facts)
            guard credit != nil || review == .artist || !styles.isEmpty || !sounds.isEmpty else { continue }
            guard !TasteCues(facts).values.contains(where: { corrections[$0.pattern] != nil }),
                  !styles.contains(where: { filter.blocks(.style($0)) }),
                  !sounds.contains(where: { filter.blocks(.sound($0)) }) else { continue }

            let heart = loved[track.id]
            let likedHere = heart.map { (0...heard).contains($0.timeIntervalSince(row.startedAt)) } ?? false
            let full = row.end == .completed && track.durationSeconds.map {
                $0.isFinite && $0 > 0 && heard >= 0.9 * $0
            } == true
            let outcome: DreamPlay.Outcome
            if row.end == .skipped && heard < 28 { outcome = .skippedEarly }
            else if likedHere || (row.requested == true && full) { outcome = .chosen }
            else { outcome = .heard }

            let conditions = moments[row.id]?.conditions ?? []
            var play = DreamPlay(at: row.startedAt, artist: track.artist, title: track.title, outcome: outcome,
                                 sounds: sounds, styles: styles, headphones: conditions.contains(.headphones),
                                 moving: conditions.contains { [.running, .walking, .cycling].contains($0) },
                                 album: track.album, reviewed: credit != nil || review == .artist,
                                 lovedAt: heart, artistOnly: credit == nil)
            if full, let release = credit?.release, release.album == track.album,
               let session = row.session, let position = row.position {
                play.fullTrack = DreamAlbumTrack(session: session, position: position, number: release.number, total: release.total)
            }
            result.append(play)
        }
        return result
    }
}

extension DreamSound {
    /// The table's common levels are 0.24, 0.50 and 0.76. Require a recording
    /// source for both dimensions, so a slow but loud song is never assumed calm.
    static func sounds(in facts: SongFacts?) -> Set<Self> {
        guard let facts else { return [] }
        func level(_ value: SongFacts.Level?) -> Double? {
            guard let value, value.source != .artist, (0...1).contains(value.value) else { return nil }
            return value.value
        }
        var result = Set<Self>()
        if let pace = level(facts.pace) {
            if pace <= 0.35 { result.insert(.slow) }
            if let energy = level(facts.energy) {
                if pace >= 0.65 && energy >= 0.65 { result.insert(.upbeat) }
                if pace <= 0.50 && energy <= 0.35 { result.insert(.calm) }
            }
        }
        for label in facts.feels where label.source != .artist && (0.6...1).contains(label.weight) {
            let name = label.name.lowercased()
            if let sound = Self(rawValue: name == "playful" ? "fun" : name) { result.insert(sound) }
        }
        return result
    }

    var pattern: TastePattern { self == .slow ? .pace(rawValue) : .feel(rawValue) }
}
