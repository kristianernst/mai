import Foundation

/// Which song to add where they post it, and from where, so that it fits the picture.
struct SongHint: Equatable, Sendable {
    var song: String, artist: String, from: String?

    init?(_ review: DanceReview, _ cut: DanceReview.Cut) {
        let take = review.take
        guard let last = cut.parts.last, !take.notes.isEmpty else { return nil }
        // After a change of songs the second one matters. The best moment is never in the first.
        let note = take.notes[take.index(at: last.end - 0.5)], before = cut.length - 0.5
        guard !note.scene.song.isEmpty else { return nil }
        (song, artist) = (note.scene.song, note.scene.artist)
        guard let at = note.at, at - before > -0.5 else { return }
        let start = Int(max(0, at - before).rounded())
        from = String(format: "%d:%02d", start / 60, start % 60)
    }
}

extension DanceReview.Cut {
    /// One round of a loop, in the order it plays.
    init(_ loop: DanceReview.Loop, _ take: DanceTake) {
        let from = take.notes[loop.from].time, to = take.notes[loop.to].time, opening = take.notes[loop.opening].time
        self.init(parts: [.init(start: opening, length: to - opening), .init(start: from, length: opening - from)])
    }
}
