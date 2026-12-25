import Foundation

/// Metadata can suggest duplicates. Only the original scoped offer owns a durable heart.
enum SongIdentity {
    enum Match: Equatable, Sendable {
        case sameOffer, likelySameRecording, anotherVersion, sameWorkDifferentArtist, possibleCover, different, unknown
    }

    static func compare(_ a: Track, _ b: Track) -> Match {
        guard a.provider.allowsLearning, b.provider.allowsLearning else { return .unknown }
        let left = SongTitle(a.title), right = SongTitle(b.title)
        let first = SongTitle.credits(a.artist), second = SongTitle.credits(b.artist)
        guard !left.base.isEmpty, !right.base.isEmpty, !first.isEmpty, !second.isEmpty else { return .unknown }
        guard left.base == right.base else { return .different }
        // A shared title cannot prove a cover. Never use this as a work ID.
        guard first.first == second.first else {
            return SongLibrary.shared.sameWork(a, b) ? .sameWorkDifferentArtist : .possibleCover
        }
        guard left.editions == right.editions else { return .anotherVersion }
        let guests = Set(first.dropFirst() + left.guests)
        let others = Set(second.dropFirst() + right.guests)
        guard guests == others else { return .unknown }
        if let x = a.durationSeconds, let y = b.durationSeconds, x > 0, y > 0,
           abs(x - y) > max(2, min(x, y) * 0.01) { return .unknown }
        if let key = heartKey(for: a), key == heartKey(for: b) { return .sameOffer }
        return .likelySameRecording
    }

    /// Broad, temporary suppression across uploads even if one omitted the featured artist.
    static func cooldownKey(title: String, artist: String, id: String) -> String {
        let parsed = SongTitle(title)
        guard !parsed.base.isEmpty, let lead = SongTitle.credits(artist).first else { return "id|" + id }
        return ([lead, parsed.base] + parsed.performance).joined(separator: "|")
    }

    static func cooldownKey(for track: Track) -> String? {
        guard track.provider.allowsLearning else { return nil }
        return cooldownKey(title: track.title, artist: track.artist, id: track.id)
    }

    /// The caller must also scope storage to the connected account. IDs are case sensitive.
    static func heartKey(for track: Track) -> String? {
        guard track.provider.allowsLearning, !track.id.isEmpty else { return nil }
        return "v2|\(track.provider.rawValue)|\(track.id)"
    }

    /// Filter editions *before* fuzzy spelling scores. Keep artist and title thresholds at the call site.
    static func acceptsEdition(requested title: String, candidate: Track) -> Bool {
        guard candidate.provider.allowsLearning else { return false }
        let wanted = SongTitle(title), found = SongTitle(candidate.title)
        guard !wanted.base.isEmpty, !found.base.isEmpty, wanted.acceptsEdition(of: found) else { return false }
        let credits = SongTitle.credits(candidate.artist) + found.guests
        return wanted.guests.allSatisfy(credits.contains)
    }
}

extension Track {
    /// For exposure and adjacency only. Keep the provider's spelling for display and taste.
    var leadKey: String {
        let lead = leadArtist
        let folded = lead.localizedCaseInsensitiveContains(" f") ? SongTitle.credits(lead).first ?? "" : SongTitle.fold(lead)
        return folded.isEmpty ? primaryArtistNormalized : folded
    }
}
