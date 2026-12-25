import CryptoKit
import Foundation
import XCTest
@testable import Mai

final class DreamEngineTests: XCTestCase {
    private let day = 86400.0
    private let now = Date(timeIntervalSince1970: 1_767_225_600 + 23 * 3600)
    private let privacy = DreamPrivacy(key: SymmetricKey(size: .bits256))
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    private func play(_ ago: Int, artist: String = "Velvet", outcome: DreamPlay.Outcome = .chosen) -> DreamPlay {
        DreamPlay(at: now.addingTimeInterval(-Double(ago) * day - 3600), artist: artist, title: "Record",
                  outcome: outcome, reviewed: true)
    }

    private var week: [DreamPlay] { (0..<5).reversed().map { play($0) } }

    private func input(_ plays: [DreamPlay], days: Int = 0, revision: UInt64 = 1, notes: [DreamNote] = [],
                       retention: Int = 90, enabled: Bool = true, isPrivate: Bool = false) -> DreamInput {
        DreamInput(now: now.addingTimeInterval(Double(days) * day), calendar: calendar, revision: revision,
                   retentionDays: retention, enabled: enabled, isPrivate: isPrivate, notes: notes, plays: plays)
    }

    private func night(_ input: DreamInput) throws -> DreamNight {
        let copy = try XCTUnwrap(DreamBook().dreaming(input, privacy: privacy))
        return try XCTUnwrap(copy.night(at: input.now, calendar: calendar))
    }

    func testOwnWordsWinWithoutChangingRowsOrSavingCopies() throws {
        var notes = (1...3).map { DreamNote(id: $0, topic: .style($0 == 3 ? "TECHNO" : "techno"),
                                           words: "I love techno!", rule: .like, at: now) }
        XCTAssertEqual(DreamNote.current(notes, at: now), [notes[2]])
        let temporary = DreamNote(id: 4, topic: .style("Techno"), words: "No techno tonight", rule: .avoid,
                                  at: now, until: now.addingTimeInterval(3600))
        notes.append(temporary)
        XCTAssertEqual(DreamNote.current(notes, at: now), [temporary])
        XCTAssertEqual(DreamNote.current(notes, at: temporary.until!), [notes[2]])
        notes.append(DreamNote(id: 5, topic: .style("techno"), words: "Never play techno", rule: .avoid, at: now))
        XCTAssertEqual(DreamNote.current(notes, at: now).first?.words, "Never play techno")
        let book = try DreamBook().dreaming(input(week, notes: notes), privacy: privacy)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(book), as: UTF8.self).lowercased().contains("techno"))
        XCTAssertEqual(notes.count, 5)
        for rule in [DreamNote.Rule.like, .avoid, .wrong, .only(.headphones)] {
            let rule = DreamNote(id: 1, topic: .artist("Vélvet"), words: "Original", rule: rule, at: now)
            XCTAssertTrue(try night(input(week, notes: [rule])).memories.isEmpty)
        }
    }

    func testVisitsAndAutoplayCannotVoteButSeparateDaysCount() throws {
        let guest = Array(repeating: play(1), count: 60) + [play(0), play(2), play(3, outcome: .heard)]
        XCTAssertTrue(try night(input(guest)).memories.isEmpty)
        let actual = try night(input(week + [play(0), play(-1), play(15)]))
        let item = try XCTUnwrap(actual.memories.first)
        XCTAssertEqual(item.evidence.days, 5)
        XCTAssertEqual(item.context, .evening)
        XCTAssertEqual(item.sentence, "You picked Velvet on 5 evenings.")
        XCTAssertEqual(actual.morning, item)
        XCTAssertEqual(actual.mix, [item])
        XCTAssertTrue(try night(input(week, days: 4)).memories.isEmpty)
    }

    func testSkipReversalIsNeverSuggestedOrSpoken() throws {
        let older = (4...8).map { play($0) }
        let skips = (0...2).map { play($0, outcome: .skippedEarly) }
        let result = try night(input(older + skips))
        XCTAssertEqual(result.memories.first?.kind, .cooling)
        XCTAssertEqual(result.memories.first?.evidence.earlierDays, 5)
        XCTAssertEqual(result.memories.first?.evidence.days, 3)
        XCTAssertTrue(result.mix.isEmpty)
        XCTAssertNil(result.morning)
    }

    func testRediscoveryNeedsCurrentHeartHistoryAndNoInterveningPlay() throws {
        let old = (25...29).map { i in
            var value = play(i)
            value.lovedAt = now.addingTimeInterval(-28 * day)
            return value
        }
        let result = try night(input(old))
        XCTAssertEqual(result.memories.map(\.kind), [.rediscovery])
        XCTAssertEqual(result.memories[0].evidence.heart, old[0].lovedAt)
        XCTAssertTrue(try night(input(old, retention: 14)).memories.isEmpty)
        var replay = play(1, outcome: .heard)
        XCTAssertTrue(try night(input(old + [replay])).memories.isEmpty)
        replay.lovedAt = old.first?.lovedAt
        XCTAssertTrue(try night(input(old + [replay])).memories.isEmpty)
        XCTAssertTrue(try night(input((25...29).map { play($0) })).memories.isEmpty)
    }

    func testHardCapsOrderingAndContexts() throws {
        let many = (1...15).flatMap { i in week.map { sample -> DreamPlay in
            DreamPlay(at: sample.at.addingTimeInterval(-8 * 3600), artist: "Group \(i)", title: "Song",
                      outcome: .chosen, sounds: [.fun], moving: true, reviewed: true)
        } }
        let result = try night(input(many))
        XCTAssertEqual(result.memories.count, 6)
        XCTAssertEqual(result.mix.count, 3)
        XCTAssertTrue(result.memories.allSatisfy { $0.context == .moving })
        XCTAssertEqual(try night(input(Array(many.reversed()))), result)
    }

    func testOnlyOncePerDayWithNewEvidenceAndNoPrivateRuns() throws {
        let blank = DreamBook()
        for request in [input([]), input(week, enabled: false), input(week, isPrivate: true), input(week, retention: 0)] {
            XCTAssertNil(try blank.dreaming(request, privacy: privacy))
        }
        var copy = try XCTUnwrap(blank.dreaming(input(week), privacy: privacy))
        XCTAssertNil(try copy.dreaming(input(week, revision: 2), privacy: privacy))
        XCTAssertNil(try copy.dreaming(input(week, days: 1), privacy: privacy))
        XCTAssertNotNil(copy.takeMorning(at: now, calendar: calendar))
        XCTAssertNil(copy.takeMorning(at: now, calendar: calendar))
        let other = (0...4).map { play($0, artist: "Another") }
        var next = try XCTUnwrap(copy.dreaming(input(other, days: 1, revision: 2), privacy: privacy))
        let tomorrow = now.addingTimeInterval(day)
        XCTAssertNil(next.night(at: tomorrow, calendar: calendar)?.morning)
        XCTAssertEqual(next.night(at: tomorrow, calendar: calendar)?.memories.map(\.topic), [.artist("Another")])
        next.undo(at: tomorrow, calendar: calendar)
        XCTAssertEqual(next.night(at: tomorrow, calendar: calendar)?.memories.map(\.topic), [.artist("Velvet")])
        XCTAssertFalse(next.canUndo)
        XCTAssertNil(try next.dreaming(input(other, days: 1, revision: 3), privacy: privacy))
        next.expire(at: now.addingTimeInterval(6 * day), calendar: calendar)
        XCTAssertTrue(next.night(at: now.addingTimeInterval(6 * day), calendar: calendar)!.memories.isEmpty)
    }

    func testForgetClearsBothGenerationsAndSurvivesReimportAndUndo() throws {
        let first = try XCTUnwrap(DreamBook().dreaming(input(week), privacy: privacy))
        var book = try XCTUnwrap(first.dreaming(input(week, days: 1, revision: 2), privacy: privacy))
        try book.forget(.artist("VÉLVET"), privacy: privacy)
        let data = try JSONEncoder().encode(book)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).lowercased().contains("velvet"))
        var loaded = try JSONDecoder().decode(DreamBook.self, from: data)
        XCTAssertFalse(loaded.canUndo)
        loaded.undo(at: now, calendar: calendar)
        let next = input(week, days: 2, revision: 3)
        let retried = try XCTUnwrap(loaded.dreaming(next, privacy: privacy))
        XCTAssertTrue(retried.night(at: next.now, calendar: calendar)!.memories.isEmpty)
        XCTAssertThrowsError(try loaded.dreaming(next, privacy: DreamPrivacy(key: SymmetricKey(size: .bits256))))
    }

    func testPublishRefusesStaleReadsDuplicatesAndFailedWrites() throws {
        let base = DreamBook()
        var live = base
        let proposal = try XCTUnwrap(base.dreaming(input(week), privacy: privacy))
        XCTAssertFalse(try live.publish(proposal, basedOn: base, liveRevision: 2) { _ in XCTFail() })
        XCTAssertThrowsError(try live.publish(proposal, basedOn: base, liveRevision: 1) { _ in throw CancellationError() })
        XCTAssertEqual(live, base)
        XCTAssertTrue(try live.publish(proposal, basedOn: base, liveRevision: 1) { XCTAssertEqual($0, proposal) })
        XCTAssertFalse(try live.publish(proposal, basedOn: base, liveRevision: 1) { _ in XCTFail() })
        let copy = live
        let second = try XCTUnwrap(copy.dreaming(input(week, days: 1, revision: 2), privacy: privacy))
        try live.forget(.artist("Velvet"), privacy: privacy)
        XCTAssertFalse(try live.publish(second, basedOn: copy, liveRevision: 2) { _ in XCTFail() })
        XCTAssertNil(live.night(at: now, calendar: calendar))
    }

    func testWeekendsUseLocalCalendarAndNoStaleMorning() throws {
        let weekend = (0..<14).compactMap { ago -> DreamPlay? in
            let time = now.addingTimeInterval(-Double(ago) * day - 14 * 3600)
            guard calendar.isDateInWeekend(time) else { return nil }
            return DreamPlay(at: time, artist: "Group", title: "Test", outcome: .chosen,
                             sounds: [.upbeat], reviewed: false)
        }
        let latest = try XCTUnwrap(weekend.map(\.at).max())
        let request = DreamInput(now: latest, calendar: calendar, revision: 1, retentionDays: 14, enabled: true,
                                 isPrivate: false, notes: [], plays: weekend)
        var book = try XCTUnwrap(DreamBook().dreaming(request, privacy: privacy))
        XCTAssertEqual(book.night(at: latest, calendar: calendar)?.memories.first?.context, .weekendMorning)
        XCTAssertNil(book.takeMorning(at: latest.addingTimeInterval(day), calendar: calendar))
    }

    func testEveryInterruptedStepPreservesBookAndUndo() throws {
        let first = try XCTUnwrap(DreamBook().dreaming(input(week), privacy: privacy))
        let original = try JSONDecoder().decode(DreamBook.self, from: JSONEncoder().encode(first))
        for stop in DreamBook.Step.allCases {
            var saved = first
            let start = ContinuousClock.now
            XCTAssertThrowsError(try {
                if let proposal = try first.dreaming(input(week, days: 1, revision: 2), privacy: privacy,
                                                     checkpoint: { if $0 == stop { throw CancellationError() } }) {
                    saved = proposal
                }
            }()) { XCTAssertTrue($0 is CancellationError) }
            XCTAssertEqual(saved, original)
            XCTAssertLessThan(start.duration(to: .now), .seconds(1))
        }
    }
}
