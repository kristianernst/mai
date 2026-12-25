import CryptoKit
import XCTest
@testable import Mai

final class DreamAskTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_767_225_600 + 23 * 3600)
    private let privacy = DreamPrivacy(key: SymmetricKey(size: .bits256))
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func ask(_ ago: Int, _ topic: DreamTopic) -> RecallAsk {
        RecallAsk(id: UUID(), at: now.addingTimeInterval(-3600 - 86400 * Double(ago)), topic: topic)
    }

    private func week(_ topic: DreamTopic) -> [RecallAsk] { (0...4).map { ask($0, topic) } }

    private func dream(_ asks: [RecallAsk], _ plays: [DreamPlay] = [], book: DreamBook = DreamBook(),
                       notes: [DreamNote] = [], banned: [String] = [], corrections: [TastePattern: TasteCorrection] = [:],
                       isPrivate: Bool = false, days: Int = 14) throws -> DreamNight? {
        let input = DreamInput(now: now, calendar: calendar, revision: 1, retentionDays: days,
                               enabled: true, isPrivate: isPrivate, notes: notes, plays: plays, asks: asks,
                               banned: banned, corrections: corrections)
        return try book.dreaming(input, privacy: privacy)?.night(at: now, calendar: calendar)
    }

    func testOneChoicePerDayAndTruthfulRequestWording() throws {
        let asks = week(.style("lofi"))
        let extra = (0...18).map { _ in ask(1, .style("lo-fi")) }
        let result = try XCTUnwrap(dream(asks + asks + extra))
        XCTAssertEqual(result.memories.count, 1)
        XCTAssertEqual(result.morning?.sentence, "You asked for lo-fi on 5 evenings.")
        XCTAssertEqual(result.morning?.evidence.askedDays, 5)
        let plays = (0...4).map { DreamPlay(at: asks[$0].at, artist: "Group", title: "Record",
                                           outcome: .chosen, styles: ["lo-fi"]) }
        XCTAssertEqual(try dream(asks, plays)?.morning, result.morning)
        let mixed = try XCTUnwrap(dream(Array(asks.prefix(3)), plays)?.morning)
        XCTAssertEqual(mixed.sentence, "You picked lo-fi on 5 evenings.")
        XCTAssertEqual(mixed.evidence.askedDays, 3)
        XCTAssertTrue(try XCTUnwrap(dream(extra)).memories.isEmpty)
        let sameID = asks.map { RecallAsk(id: asks[0].id, at: $0.at, topic: $0.topic) }
        XCTAssertTrue(try XCTUnwrap(dream(sameID)).memories.isEmpty)
    }

    func testAsksRespectAliasesBlocksCorrectionsExpiryAndPrivacy() throws {
        let asks = week(.style("hip-hop"))
        XCTAssertEqual(try dream(asks)?.morning?.topic, .style("hip hop"))
        XCTAssertNil(try dream(asks, isPrivate: true))
        XCTAssertNil(try dream(asks, days: 0))
        var book = DreamBook()
        try book.forget(.style("rap"), privacy: privacy)
        let note = DreamNote(id: 1, topic: .style("rap"), words: "No rap", rule: .avoid, at: now)
        let old = [0, 1, 2, 14, 15, -1].map { ask($0, .style("hip hop")) }
        let cases = try [
            dream(asks, book: book), dream(asks, notes: [note]), dream(asks, banned: ["rap"]),
            dream(asks, corrections: [.genre("hiphop"): .wrong]), dream(old),
            dream(week(.sound(.fun)), corrections: [.feel("playful"): .wrong]),
            dream(week(.sound(.upbeat)), corrections: [.pace("fast"): .only(.headphones)]),
            dream(week(.artist("Metallica")), banned: ["Metallica"]),
            dream(week(.style("lofi")), book: book)
        ]
        for result in cases { XCTAssertTrue(try XCTUnwrap(result).memories.isEmpty) }
    }

    func testOnlyReviewedMusicTopics() throws {
        for style in ["soul", "rnb", "metal", "country", "folk", "indie", "punk", "blues", "rap"] {
            XCTAssertFalse(DreamTopic.style(style).isOffLimits, style)
        }
        let topics: [DreamTopic] = [.style("gospelmusik"), .style("spiritual jazz"), .style("kids music"),
                                    .style("julesalmer"), .style("politisk rap"), .style("sad"),
                                    .style("therapy music"), .artist("Mahalia Jackson"), .artist("Gummibär"),
                                    .artist("Made up x8s3"), .album(artist: "Metallica", title: "Unknown")]
        for topic in topics {
            XCTAssertTrue(topic.isOffLimits, topic.name)
            XCTAssertTrue(try XCTUnwrap(dream(week(topic))).memories.isEmpty)
        }
        XCTAssertEqual(try dream(week(.artist("Metallica")))?.morning?.sentence, "You asked for Metallica on 5 evenings.")
    }

    func testStyleHierarchyAndUbiquitousPop() throws {
        let plays = (0...5).map { DreamPlay(at: ask($0, .sound(.slow)).at, artist: "Group", title: "Record",
                                           outcome: .chosen, styles: ["pop", "house", "deep house"]) }
        let result = try XCTUnwrap(dream([], plays))
        XCTAssertEqual(result.memories.map(\.topic), [.style("deep house")])
        XCTAssertTrue(try XCTUnwrap(dream([], plays, notes: [
            DreamNote(id: 1, topic: .style("house"), words: "Avoid", rule: .avoid, at: now)
        ])).memories.isEmpty)
    }

    func testTwoNewerChoiceDaysInSameSettingRetireAnOldHabit() throws {
        let old = (2...6).map { ask($0, .style("metal")) }
        let other = [ask(1, .style("jazz")), ask(0, .style("jazz"))]
        XCTAssertTrue(try XCTUnwrap(dream(old + other)).memories.isEmpty)
        let lunches = other.map { RecallAsk(id: $0.id, at: $0.at.addingTimeInterval(-9 * 3600), topic: $0.topic) }
        XCTAssertEqual(try dream(old + lunches)?.morning?.topic, .style("metal"))
    }

    func testPaceAndEnergyNeedReliableRecordingEvidence() {
        func sounds(_ pace: Double, _ energy: Double, _ source: SongFacts.Source = .catalogue) -> Set<DreamSound> {
            DreamSound.sounds(in: SongFacts(pace: .init(value: pace, source: source),
                                            energy: .init(value: energy, source: source)))
        }
        XCTAssertEqual(sounds(0.35, 0.35), [.slow, .calm])
        XCTAssertEqual(sounds(0.50, 0.24), [.calm])
        XCTAssertEqual(sounds(0.24, 0.76), [.slow])
        XCTAssertEqual(sounds(0.65, 0.65, .measured), [.upbeat])
        XCTAssertTrue(sounds(0.76, 0.50).isEmpty)
        XCTAssertTrue(sounds(0.76, 0.76, .artist).isEmpty)
        XCTAssertTrue(sounds(.nan, 0.35).isEmpty)
        XCTAssertTrue(sounds(0.7, 1.1).isEmpty)
    }

    func testKnownArtistDoesNotAuthorizeUnknownRecordingOrAlbum() throws {
        let rows = (25...29).map { ago -> RecallPlay in
            let candidate = Track(id: "m", uri: "", title: "Unknown recording", artist: "Metallica",
                                  album: "Unreviewed release", durationSeconds: 180, provider: .youtubeMusic)
            return RecallPlay(id: UUID(), track: candidate, startedAt: now.addingTimeInterval(-Double(ago) * 86400),
                              session: UUID(), position: 0, requested: true, heard: 180, end: .completed)
        }
        let heart = RecallHeart(id: UUID(), provider: .youtubeMusic, song: "m", at: rows[0].startedAt,
                                isLoved: true, current: true)
        let plays = try DreamJournal.replay(rows, hearts: [heart], banned: [], corrections: [:])
        XCTAssertEqual(plays.count, 5)
        XCTAssertTrue(plays.allSatisfy { $0.reviewed && $0.artistOnly && $0.fullTrack == nil })
        XCTAssertTrue(try XCTUnwrap(dream([], plays, days: 90)).memories.isEmpty)
    }

    func testAskProofFollowsTheContextAndForgetAllowsImmediateRecount() throws {
        let asks = week(.style("soul"))
        let plays = asks.map {
            DreamPlay(at: $0.at.addingTimeInterval(-8 * 3600), artist: "Group", title: "Song",
                      outcome: .chosen, styles: ["soul"], headphones: true)
        }
        let result = try XCTUnwrap(dream(asks, plays))
        XCTAssertEqual(result.morning?.sentence, "You asked for soul on 5 evenings.")
        let lunches = asks.map { RecallAsk(id: $0.id, at: $0.at.addingTimeInterval(-8 * 3600), topic: $0.topic) }
        let mixed = try XCTUnwrap(dream(lunches, plays))
        XCTAssertEqual(mixed.morning?.sentence, "You picked soul on headphones on 5 different days.")

        let input = DreamInput(now: now, calendar: calendar, revision: 1, retentionDays: 14, enabled: true,
                               isPrivate: false, notes: [], plays: [], asks: asks)
        var book = try XCTUnwrap(DreamBook().dreaming(input, privacy: privacy))
        try book.forget(.style("soul"), privacy: privacy)
        XCTAssertTrue(book.isDue(at: now, calendar: calendar, revision: 2))
        XCTAssertTrue(try XCTUnwrap(dream(asks, book: book)).memories.isEmpty)
    }

    func testRollingEvidenceDoesNotAnnounceTheSameHabitAgain() throws {
        var book = DreamBook()
        var asks = [RecallAsk]()
        var messages = [DreamTopic]()
        for day in 1...35 {
            let time = now.addingTimeInterval(Double(day) * 86400)
            asks.append(RecallAsk(id: UUID(), at: time.addingTimeInterval(-3600), topic: .style(day <= 24 ? "lofi" : "jazz")))
            book.expire(at: time, calendar: calendar)
            let input = DreamInput(now: time, calendar: calendar, revision: UInt64(day), retentionDays: 14,
                                   enabled: true, isPrivate: false, notes: [], plays: [], asks: asks)
            book = try XCTUnwrap(book.dreaming(input, privacy: privacy))
            if let message = book.takeMorning(at: time, calendar: calendar) { messages.append(message.topic) }
        }
        XCTAssertEqual(messages, [.style("lo-fi"), .style("jazz")])
    }

    func testIncidentalTagDoesNotDisplaceAnExplicitRequestInTheMorning() throws {
        let asks = (0...11).map { ask($0, .style("jazz")) }
        let first = DreamInput(now: now.addingTimeInterval(-8 * 86400), calendar: calendar, revision: 1,
                               retentionDays: 14, enabled: true, isPrivate: false, notes: [], plays: [], asks: asks)
        let book = try XCTUnwrap(DreamBook().dreaming(first, privacy: privacy))
        let plays = asks.prefix(8).map { DreamPlay(at: $0.at, artist: "Group", title: "Record",
                                                   outcome: .chosen, sounds: [.fun]) }
        let next = DreamInput(now: now, calendar: calendar, revision: 2, retentionDays: 14, enabled: true,
                              isPrivate: false, notes: [], plays: plays, asks: asks)
        let night = try XCTUnwrap(book.dreaming(next, privacy: privacy)?.night(at: now, calendar: calendar))
        XCTAssertEqual(night.memories.count, 2)
        XCTAssertNil(night.morning)
    }
}
