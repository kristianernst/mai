import Foundation
import Synchronization
import XCTest
@testable import Mai

private struct RecallTestKnowledge: SongKnowledge {
    func facts(for track: Track) -> SongFacts? {
        if !track.provider.allowsLearning { XCTFail("Restricted source reached knowledge") }
        return SongFacts(genres: [.init(name: "neo soul", weight: 0.9, source: .catalogue),
                                  .init(name: "pop", weight: 0.6, source: .artist)],
                         pace: .init(value: 0.22, source: .measured))
    }
}

@MainActor
final class RecallTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_023_600)
    private let facts = RecallTestKnowledge()

    private func song(_ name: String, artist: String = "Grove", source: MusicProviderKind = .youtubeMusic) -> Track {
        Track(id: name, uri: "ytm:track:" + name, title: name, artist: artist, album: nil, durationSeconds: 240, provider: source)
    }

    private func memory() throws -> ListeningJournal {
        let instant = now
        return try ListeningJournal(inMemory: true, now: { instant })
    }

    private func find(_ text: String, in store: ListeningJournal, shown: RecallAnswer? = nil) async throws -> RecallAnswer {
        let intent = try XCTUnwrap(RecallIntent.parse(text, showingResults: shown != nil, now: now, calendar: calendar), text)
        return try await store.answer(intent, shown: shown, provider: .youtubeMusic, knowledge: facts, calendar: calendar)
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Copenhagen")!
        calendar.firstWeekday = 2
        return calendar
    }

    func testOrdinaryRequestsStayWithExistingRoutes() {
        for text in [
            "what was that last song?", "play that again", "you played this already", "didn't we just hear that?",
            "what was that one called?", "what did you just play", "what did you play before this",
            "play Yesterday by The Beatles", "play Last Night", "play Friday I'm in Love", "play pop after Sade",
            "put on some soul", "I love this song", "less bass today", "what's next?", "what comes after this?",
            "play something like yesterday", "pause", "play the previous track", "can we hear Sade again?",
            "play me something for Friday night", "what day was yesterday?", "I loved that", "more jazz",
            "spil noget roligt", "hvad kommer efter den her?", "spil den igen", "spring over",
            "why did you play that song again last night?", "what are we doing on Friday?", "find a song for Sunday"
        ] {
            XCTAssertNil(RecallIntent.parse(text), text)
        }
    }

    func testOnlyExplicitCommandsMayMovePlayback() throws {
        for words in ["the second one", "the other one", "no, the one right after", "none of those",
                      "yes", "not the first", "what if I said play it?", "no play the second one",
                      "“play it”", "don't play it", "ikke spil den", "what about play the second one",
                      "what came after that one?", "what did you play before Sade?", "play that one from last week"] {
            switch RecallIntent.parse(words, showingResults: true) {
            case .play, .queue: XCTFail(words)
            default: break
            }
        }
        XCTAssertNil(RecallIntent.parse("yes, play that"))
        XCTAssertNil(RecallIntent.parse("the other one"))
    }

    func testWindowsFollowLocalTimeWeekStartAndDST() throws {
        let c = calendar
        let now = try XCTUnwrap(c.date(from: DateComponents(year: 2026, month: 3, day: 30, hour: 10)))
        func period(_ words: String, _ c: Calendar) throws -> Range<Date> {
            guard case .find(let query) = RecallIntent.parse(words, now: now, calendar: c) else {
                throw NSError(domain: words, code: 0)
            }
            return try XCTUnwrap(query.range)
        }
        let yesterday = try period("den jeg hørte i går",c)
        XCTAssertEqual(yesterday.upperBound.timeIntervalSince(yesterday.lowerBound),23*3600)
        let week = try period("what did I hear last week",c)
        XCTAssertEqual(c.component(.weekday,from:week.lowerBound),2)
        XCTAssertEqual(week.upperBound,yesterday.upperBound)
        var sunday = c
        sunday.firstWeekday = 1
        let otherWeek = try period("what did I hear last week", sunday)
        XCTAssertEqual(c.component(.weekday,from:otherWeek.lowerBound),1)
        XCTAssertEqual(otherWeek.upperBound,yesterday.lowerBound)
        var pacific = c
        pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        XCTAssertNotEqual(try period("what did I hear yesterday",pacific), yesterday)
    }

    /// It's noon on Christmas Day, a Friday. Each line starts on the first day and ends before the second.
    func testTheDaysPeopleMean() throws {
        let c = calendar, noon = try XCTUnwrap(c.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 12)))
        let style = Date.ISO8601FormatStyle(timeZone: c.timeZone).year().month().day()
        for (words, from, to) in [
            ("what was that song I heard today", "2026-12-25", "2026-12-26"), ("what did I hear yesterday", "2026-12-24", "2026-12-25"),
            ("what did I hear on Monday", "2026-12-21", "2026-12-22"), ("what did I hear on Friday", "2026-12-18", "2026-12-19"),
            ("what did I hear last Saturday", "2026-12-19", "2026-12-20"), ("hvad hørte jeg sidste lørdag", "2026-12-19", "2026-12-20"),
            ("what did I hear last Monday", "2026-12-14", "2026-12-15"), ("what did I hear last weekend", "2026-12-19", "2026-12-21"),
            ("what did I hear two days ago", "2026-12-23", "2026-12-24"), ("hvad hørte jeg i forgårs", "2026-12-23", "2026-12-24"),
            ("what did I hear a few days ago", "2026-12-18", "2026-12-25"), ("what did I hear two weeks ago", "2026-12-11", "2026-12-12"),
            ("what did I hear a month ago", "2026-11-25", "2026-11-26"), ("what did I hear last month", "2026-11-01", "2026-12-01"),
            ("hvad hørte jeg sidste år", "2025-01-01", "2026-01-01")
        ] {
            guard case .find(let query) = RecallIntent.parse(words, now: noon, calendar: c) else { XCTFail(words); continue }
            let days = query.range.map { [$0.lowerBound, $0.upperBound].map(style.format) }
            XCTAssertEqual(days, [from, to], words)
        }
    }

    func testTheTimeOfDayPeopleMean() throws {
        let c = calendar, noon = try XCTUnwrap(c.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 12)))
        for (words, inside, outside) in [
            ("what did I hear yesterday morning", [(24, 6), (24, 11)], [(24, 4), (24, 12), (25, 9)]),
            ("what did I hear yesterday afternoon", [(24, 12), (24, 17)], [(24, 11), (24, 18)]),
            ("hvad hørte jeg i går aftes", [(24, 18), (24, 23)], [(24, 17), (25, 1)]),
            // A night goes on after midnight.
            ("what did I hear last night", [(24, 19), (25, 1), (25, 4)], [(24, 17), (25, 6)])
        ] {
            guard case .find(let query) = RecallIntent.parse(words, now: noon, calendar: c) else { XCTFail(words); continue }
            for (times, isMeant) in [(inside, true), (outside, false)] {
                for (day, hour) in times {
                    let date = try XCTUnwrap(c.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: 30)))
                    XCTAssertEqual(query.covers(date, calendar: c), isMeant, "\(words), on the \(day)th at \(hour):30")
                }
            }
        }
    }

    func testASongThatNeverSoundedIsNoAnswer() async throws {
        let store = try memory(), session = UUID(), ids = (0..<4).map { _ in UUID() }
        for (i, title) in ["Broken", "Silent", "Heard", "Skipped"].enumerated() {
            try await store.start(song(title), id: ids[i], session: session, position: i, requested: false, at: now.addingTimeInterval(-86400 + Double(i) * 200))
        }
        try await store.update(ids[0], heard: 4, end: .failed)
        try await store.update(ids[1], heard: 0, end: .stopped)
        try await store.update(ids[3], heard: 9, end: .skipped)
        try await store.update(ids[2], heard: 200, end: .completed)
        let answer = try await find("what was that song from yesterday", in: store)
        XCTAssertEqual(answer.matches.map(\.track.title), ["Heard", "Skipped"], "One they skipped is less likely, even when it came later")
    }

    func testAHeartFromTodayIsNotFromLastWeek() async throws {
        let store = try memory(), track = song("Late love")
        try await store.start(track, id: UUID(), session: UUID(), position: 0, requested: false, at: now.addingTimeInterval(-7 * 86400))
        try await store.heart(track, isLoved: true, at: now)
        let answer = try await find("what did I heart last week?", in: store)
        XCTAssertEqual(answer.matches.map(\.track.title), [])
    }

    func testABlockedNeighbourIsNotShown() async throws {
        let store = try memory(), session = UUID(), at = now.addingTimeInterval(-86400)
        try await store.start(song("Fine", artist: "Sade"), id: UUID(), session: session, position: 0, requested: false, at: at)
        try await store.start(song("Blocked", artist: "Grove"), id: UUID(), session: session, position: 1, requested: false, at: at.addingTimeInterval(200))
        let shown = try await find("what was that Sade song from yesterday", in: store)
        for (banned, titles) in [([], ["Blocked"]), (["Grove"], [])] as [([String], [String])] {
            let next = try await store.answer(.neighbor(1), shown: shown, provider: .youtubeMusic, knowledge: facts, bannedTerms: banned, calendar: calendar)
            XCTAssertEqual(next.matches.map(\.track.title), titles)
        }
    }

    /// “The second one” an hour later is about something else.
    func testAnAnswerIsForgottenAfterAWhile() async throws {
        let clock = Mutex(now)
        let store = try ListeningJournal(inMemory: true, now: { clock.withLock { $0 } })
        for (i, title) in ["A", "B"].enumerated() {
            try await store.start(song(title), id: UUID(), session: UUID(), position: 0, requested: false, at: now.addingTimeInterval(-86400 + Double(i)))
        }
        let shown = try await find("that song from yesterday", in: store)
        for (minutes, isPlayed) in [(44.0, true), (2, false)] {
            clock.withLock { $0 += minutes * 60 }
            let answer = try await store.answer(.play(1), shown: shown, provider: .youtubeMusic, knowledge: facts, calendar: calendar)
            XCTAssertEqual(answer.action == .play(song("A")), isPlayed, "\(minutes) minutes later")
        }
    }

    func testItAnswersInTheirLanguageAndSaysWhatItDoesNotKeep() async throws {
        let store = try memory()
        try await store.start(song("Alene"), id: UUID(), session: UUID(), position: 0, requested: false, at: now.addingTimeInterval(-86400))
        let danish = try await find("hvad hed sangen jeg hørte i går", in: store)
        XCTAssertEqual(danish.matches.count, 1)
        let next = try await store.answer(.neighbor(1), shown: danish, provider: .youtubeMusic, knowledge: facts, calendar: calendar)
        XCTAssertEqual(next.message, "Jeg mangler den del af rækkefølgen.")
        let words = try await find("what were the lyrics of that song I heard yesterday", in: store)
        XCTAssertEqual(words.message, "I don’t keep lyrics in history.")
    }

    func testACalmSongIsTheOneWithLittleEnergy() async throws {
        struct Levels: SongKnowledge {
            func facts(for track: Track) -> SongFacts? { SongFacts(energy: .init(value: track.title == "Calm" ? 0.1 : 0.9, source: .catalogue)) }
        }
        let store = try memory()
        for title in ["Calm", "Loud"] { try await store.start(song(title), id: UUID(), session: UUID(), position: 0, requested: false, at: now.addingTimeInterval(-86400)) }
        for (words, title) in [("what was that calm song I heard yesterday", "Calm"), ("what was that energetic song I heard yesterday", "Loud")] {
            let intent = try XCTUnwrap(RecallIntent.parse(words, now: now, calendar: calendar))
            let answer = try await store.answer(intent, provider: .youtubeMusic, knowledge: Levels(), calendar: calendar)
            XCTAssertEqual(answer.matches.map(\.track.title), [title], words)
        }
    }

    /// “That soul song I loved last week” is the liked one, even when it's filed
    /// under R&B or nobody knows its genre.
    func testLikedSongsCountWithNearbyOrUnknownGenres() async throws {
        struct Shelves: SongKnowledge {
            func facts(for track: Track) -> SongFacts? {
                let genre: [String: String] = ["Soul": "soul", "RnB": "contemporary r&b", "Jazz": "jazz"]
                return genre[track.title].map { SongFacts(genres: [.init(name: $0, weight: 0.85, source: .catalogue)]) }
            }
        }
        let store = try memory()
        for (index, title) in ["Soul", "RnB", "Jazz", "Unknown"].enumerated() {
            let at = now.addingTimeInterval(-7 * 86400 + Double(index) * 600)
            try await store.start(song(title), id: UUID(), session: UUID(), position: 0, requested: false, at: at)
            if title != "Soul" { try await store.heart(song(title), isLoved: true, at: at.addingTimeInterval(60)) }
        }
        let intent = try XCTUnwrap(RecallIntent.parse("what was that soul song I loved last week", now: now, calendar: calendar))
        let answer = try await store.answer(intent, provider: .youtubeMusic, knowledge: Shelves(), calendar: calendar)
        XCTAssertEqual(answer.matches.map(\.track.title), ["RnB", "Unknown", "Soul"])
    }

    /// “Punk” is a genre, and half of Daft Punk.
    func testAGenreInsideAnArtistsNameStillNamesTheArtist() async throws {
        let store = try memory()
        let crush = song("Instant Crush", artist: "Daft Punk, Julian Casablancas")
        try await store.start(crush, id: UUID(), session: UUID(), position: 0, requested: true, at: now.addingTimeInterval(-3 * 86400))
        for text in ["play that daft punk song from a few days ago", "what was that daft punk song from the other day"] {
            let answer = try await find(text, in: store)
            XCTAssertEqual(answer.matches.map(\.track.title), ["Instant Crush"], text)
        }
    }

    func testOccurrenceOrderFeedbackAndDeletion() async throws {
        let store = try memory(), session = UUID(), one = song("North"), two = song("South",artist:"Sade")
        let three = song("West"), fourth = song("East")
        let ids = (0..<4).map { _ in UUID() }
        let when = now.addingTimeInterval(-7*86400)
        for (i,track) in [one,two,three,one].enumerated() {
            try await store.start(track, id: ids[i], session: session, position:i, requested:i==2,
                                  at:when.addingTimeInterval(Double(i)*200))
        }
        try await store.start(one,id:ids[0],session:session,position:0,requested:false,at:when)
        try await store.update(ids[0],heard:18)
        try await store.update(ids[0],heard:14,end:.skipped)
        try await store.update(ids[0],heard:200,end:.completed)
        try await store.heart(one,isLoved:true,at:when.addingTimeInterval(10))
        let rows = try await store.plays()
        XCTAssertEqual(rows.count,4)
        XCTAssertEqual(rows.last?.end,.skipped)
        XCTAssertEqual(rows.last?.heard,18)
        XCTAssertNil(rows.first?.end)
        let repeats = try await find("what was that soul-pop song I kept playing last week?",in:store)
        XCTAssertEqual(repeats.action,.show)
        XCTAssertEqual(repeats.matches.map(\.id),[ids[3]])
        XCTAssertTrue(repeats.matches[0].reason.contains("twice"))
        let before = try await find("what did you play before the Sade song?", in:store)
        XCTAssertEqual(before.matches.first?.id,ids[0])
        let after = try await find("no, the one right after",in:store,shown:before)
        XCTAssertEqual(after.matches.first?.track,two)
        let next = try await find("what came after that one?",in:store,shown:after)
        XCTAssertEqual(next.matches.first?.track,three)
        let heart = try await find("what did I heart last week?",in:store)
        XCTAssertEqual(heart.matches.first?.id,ids[0])
        try await store.heart(one,isLoved:false,at:now)
        let noHeart = try await find("what did I heart last week?",in:store)
        XCTAssertTrue(noHeart.matches.isEmpty)
        let changes = try await store.readHearts()
        XCTAssertEqual(changes.map(\.isLoved),[false,true])
        try await store.delete(day:now,calendar:calendar)
        let noResurrection = try await find("what did I heart last week?",in:store)
        XCTAssertTrue(noResurrection.matches.isEmpty)
        try await store.delete(play:ids[1])
        let stale = try await find("play it",in:store,shown:after)
        XCTAssertEqual(stale.action,.show)
        try await store.start(fourth,id:UUID(),session:UUID(),position:0,requested:false,at:now)
        let boundary = try await find("the one after", in:store,shown:try await find("the one I played twice last week",in:store))
        XCTAssertTrue(boundary.matches.isEmpty)
    }

    func testSelectionIsStableAndCannotOutlivePrivacyOrABlock() async throws {
        let store = try memory()
        let date = now.addingTimeInterval(-86400)
        for (i,name) in ["A","B","C","D"].enumerated() {
            try await store.start(song(name),id:UUID(),session:UUID(),position:0,requested:false,at:date.addingTimeInterval(Double(i)))
        }
        let first = try await find("that slow song from yesterday",in:store)
        XCTAssertNil(first.selectedIndex)
        XCTAssertEqual(first.matches.map(\.track.id),["D","C","B"])
        let ambiguous = try await find("play it",in:store,shown:first)
        XCTAssertEqual(ambiguous.action,.show)
        let second = try await find("the second one",in:store,shown:first)
        XCTAssertEqual(second.action,.show)
        XCTAssertEqual(second.selectedIndex,1)
        try await store.start(song("New"),id:UUID(),session:UUID(),position:0,requested:false,at:now)
        let play = try await find("yes, play that",in:store,shown:second)
        XCTAssertEqual(play.action,.play(song("C")))
        let queue = try await find("queue it",in:store,shown:second)
        XCTAssertEqual(queue.action,.queue(song("C")))
        let other = try await find("the other one",in:store,shown:first)
        XCTAssertEqual(other.selectedIndex,1)
        let blocked = try await store.answer(.play(1),shown:first,provider:.youtubeMusic,knowledge:facts,bannedTerms:["Grove"])
        XCTAssertTrue(blocked.matches.isEmpty)
        let none = try await find("none of those",in:store,shown:second)
        XCTAssertEqual(none.action,.dismiss)
        await store.setPrivate(true)
        try await store.start(song("Hidden"),id:UUID(),session:UUID(),position:0,requested:false)
        try await store.heart(song("Hidden"),isLoved:true)
        await store.setPrivate(false)
        let stale = try await find("yes play that",in:store,shown:second)
        XCTAssertEqual(stale.action,.show)
        let export = try await store.exportText()
        XCTAssertFalse(export.contains("Hidden"))
    }
}
