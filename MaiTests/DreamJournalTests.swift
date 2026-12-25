import CryptoKit
import XCTest
@testable import Mai

final class DreamJournalTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_767_225_600 + 23 * 3600)
    private let privacy = DreamPrivacy(key: SymmetricKey(size: .bits256))
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private struct Knowledge: SongKnowledge {
        func facts(for track: Track) -> SongFacts? {
            XCTAssertEqual(track.provider, .youtubeMusic, "Restricted songs must be filtered before lookup")
            if track.title == "Unknown" { return nil }
            let genre = track.title == "Hymn" ? "worship" : "jazz"
            let feel = track.title == "Ballad" ? "sad" : "calm"
            return SongFacts(genres: [.init(name: genre, weight: 1, source: .catalogue)],
                             feels: [.init(name: feel, weight: 1, source: .catalogue)])
        }
    }

    private func row(_ title: String, ago: Int = 0, session: UUID = UUID(), position: Int = 0,
                     provider: MusicProviderKind = .youtubeMusic, requested: Bool = true,
                     heard: Double? = 179, end: RecallPlay.End = .completed) -> RecallPlay {
        let track = Track(id: title, uri: "", title: title, artist: "Group", album: "Album", durationSeconds: 180, provider: provider)
        let at = now.addingTimeInterval(-Double(ago) * 86400 - 3600 + Double(position) * 190)
        return RecallPlay(id: UUID(), track: track, startedAt: at, session: session, position: position,
                          requested: requested, heard: heard, end: end)
    }

    private func replay(_ rows: [RecallPlay], hearts: [RecallHeart] = [], banned: [String] = [],
                        corrections: [TastePattern: TasteCorrection] = [:], approved: [String: DreamCredit] = [:],
                        moments: [UUID: TasteMoment] = [:]) throws -> [DreamPlay] {
        try DreamJournal.replay(rows, hearts: hearts, banned: banned, corrections: corrections,
                                knowledge: Knowledge(), approved: approved, moments: moments)
    }

    private func night(_ plays: [DreamPlay], book: DreamBook = DreamBook()) throws -> DreamNight {
        let input = DreamInput(now: now, calendar: calendar, revision: 1, retentionDays: 90, enabled: true,
                               isPrivate: false, notes: [], plays: plays)
        return try XCTUnwrap(book.dreaming(input, privacy: privacy)?.night(at: now, calendar: calendar))
    }

    func testRestrictedUnknownSensitiveBannedAndCorrected() throws {
        let rows = [row("Ballad"), row("Hymn"), row("Unknown"), row("Ignored", provider: .spotify),
                    row("Legacy", heard: nil), row("Empty", heard: 0)]
        XCTAssertTrue(try replay(rows).isEmpty)
        let song = row("Single")
        XCTAssertTrue(try replay([song], banned: ["Group"]).isEmpty)
        XCTAssertTrue(try replay([song], corrections: [.feel("calm"): .wrong]).isEmpty)
        XCTAssertTrue(try replay([song], corrections: [.genre("jazz"): .only(.headphones)]).isEmpty)
        let mismatch = try replay([song], approved: ["Single": DreamCredit(artist: "Wrong", title: "Single")])
        XCTAssertFalse(mismatch[0].reviewed)
    }

    func testAnonymousByDefaultAndOnlyDeliberateChoicesCount() throws {
        let requests = (0...4).map { row("Single", ago: $0) }
        let mixed = try replay(requests + requests)
        XCTAssertEqual(mixed.count, 5)
        let result = try night(mixed)
        XCTAssertEqual(Set(result.memories.map(\.topic)), [.sound(.calm), .style("jazz")])
        XCTAssertFalse(result.memories[0].sentence.contains("Group"))
        XCTAssertTrue(try night(replay((0...4).map { row("Single", ago: $0, requested: false) })).memories.isEmpty)
        let heard = row("Single", requested: false)
        let heart = RecallHeart(id: UUID(), provider: .youtubeMusic, song: "Single",
                                at: heard.startedAt.addingTimeInterval(30), isLoved: true, current: true)
        let voted = try replay([heard], hearts: [heart], moments: [heard.id: TasteMoment(.walking)])
        XCTAssertTrue(voted[0].moving)
        XCTAssertEqual(voted[0].outcome, .chosen)
        let takenBack = RecallHeart(id: UUID(), provider: .youtubeMusic, song: "Single", at: heart.at, isLoved: false, current: true)
        XCTAssertEqual(try replay([heard], hearts: [takenBack])[0].outcome, .heard)
        XCTAssertEqual(try replay([row("Single", heard: 3, end: .skipped)])[0].outcome, .skippedEarly)
        XCTAssertEqual(try replay([row("Single", heard: 3)])[0].outcome, .heard)
    }

    func testAlbumNeedsUnbrokenAudibleSequenceAndFullEdition() throws {
        let titles = ["First", "Second", "Third"]
        let credits = Dictionary(uniqueKeysWithValues: titles.enumerated().map { n, title in
            (title, DreamCredit(artist: "Group", title: title, release: ("Album", n + 1, 3)))
        })
        var rows = [RecallPlay]()
        for ago in 0...3 {
            let session = UUID()
            for position in (0...2).reversed() {
                rows.append(row(titles[position], ago: ago, session: session, position: position, requested: position == 0))
            }
        }
        let plays = try replay(rows, approved: credits)
        let result = try night(plays)
        let album = try XCTUnwrap(result.memories.first { $0.kind == .fullAlbum })
        XCTAssertEqual(album.evidence.days, 4)
        XCTAssertEqual(result.mix.filter { $0.topic.artist == "Group" }.count, 1)
        rows.remove(at: 1)
        XCTAssertFalse(try night(replay(rows, approved: credits)).memories.contains(album))
        var book = DreamBook()
        try book.forget(.song(artist: "Group", title: "Second"), privacy: privacy)
        XCTAssertFalse(try night(plays, book: book).memories.contains(album))
    }
}
