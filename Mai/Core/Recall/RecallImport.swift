import Foundation
import SwiftData

extension RecallImport {
    /// The old ledger cannot prove adjacency, audible duration or request intent.
    /// Its trainingTrack fabricates a provider, so never use that as an eligibility test.
    @MainActor
    static func read(from memory: TasteMemoryStore, now: Date = Date()) throws -> Self {
        let context = ModelContext(memory.container)
        let cutoff = now.addingTimeInterval(-14 * 86400)
        let records = try context.fetch(FetchDescriptor<PlayedTrackRecord>(
            predicate: #Predicate { $0.playedAt > cutoff && $0.playedAt <= now },
            sortBy: [SortDescriptor(\.playedAt)]
        ))
        let loved = try context.fetch(FetchDescriptor<LovedSong>(
            predicate: #Predicate { $0.lovedAt > cutoff && $0.lovedAt <= now && $0.isLoved }
        ))
        var result = Self()
        for row in records {
            guard let name = row.provider, let provider = MusicProviderKind(rawValue: name),
                  provider.allowsLearning, !row.trackID.isEmpty else { continue }
            let metadata = row.trainingTrack
            // A standalone heart can create a synthetic start at the identical instant.
            if row.outcomeRaw == "loved", loved.contains(where: {
                $0.trackID == row.trackID && $0.provider == name && $0.lovedAt == row.playedAt
            }) { continue }
            let track = Track(id: row.trackID, uri: provider.service.uri(for: row.trackID),
                              title: metadata.title, artist: metadata.artist, album: metadata.album,
                              durationSeconds: metadata.durationSeconds, provider: provider, releaseYear: metadata.releaseYear)
            guard !track.title.isEmpty, !track.artist.isEmpty else { continue }
            let end: RecallPlay.End? = switch row.outcomeRaw {
            case "completed": .completed
            case "early_skip": .skipped
            default: nil
            }
            result.plays.append(RecallPlay(id: UUID(), track: track, startedAt: row.playedAt,
                                           session: nil, position: nil, requested: nil, heard: nil, end: end))
        }
        for row in loved {
            guard let kind = MusicProviderKind(rawValue: row.provider), kind.allowsLearning,
                  result.plays.contains(where: { $0.track.provider == kind && $0.track.id == row.trackID }) else { continue }
            result.hearts.append(RecallHeart(id: UUID(), provider: kind, song: row.trackID,
                                             at: row.lovedAt, isLoved: true, current: true))
        }
        return result
    }
}
