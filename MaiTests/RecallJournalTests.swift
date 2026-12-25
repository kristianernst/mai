import Foundation
import SwiftData
import Synchronization
import XCTest
@testable import Mai

@MainActor
final class RecallJournalTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_798_023_600)

    private func song(_ name: String, source: MusicProviderKind = .youtubeMusic) -> Track {
        Track(id: name, uri: "ytm:track:" + name, title: name, artist: "Test", album: nil, durationSeconds: 240, provider: source)
    }

    func testReadOnlyImportOnceNoSpotifyOrUnknownSources() async throws {
        let now = date
        let store = try ListeningJournal(inMemory: true, now: { now })
        let memory = TasteMemoryStore(inMemory: true)
        let song = song("Old favourite")
        memory.recordPlayStart(track:song, at:now.addingTimeInterval(-3600))
        memory.recordSignal(track:song, kind:.loved, at:now.addingTimeInterval(-3450))
        let context = memory.container.mainContext
        let unknown = PlayedTrackRecord(track:song,playedAt:now,wasDiscovery:false)
        unknown.provider = nil
        context.insert(unknown)
        context.insert(PlayedTrackRecord(track:self.song("Restricted",source:.spotify),playedAt:now,wasDiscovery:false))
        context.insert(PlayedTrackRecord(track:song,playedAt:now.addingTimeInterval(-14*86400),wasDiscovery:false))
        context.insert(PlayedTrackRecord(track:song,playedAt:now.addingTimeInterval(10),wasDiscovery:false))
        try context.save()
        let imported = try RecallImport.read(from:memory,now:now)
        XCTAssertEqual(imported.plays.map(\.track),[song])
        try await store.importOnce(imported)
        try await store.importOnce(RecallImport.read(from:memory,now:now))
        let plays = try await store.plays(), hearts = try await store.readHearts()
        XCTAssertEqual(plays.map(\.track),[song])
        XCTAssertNil(plays.first?.session)
        XCTAssertNil(plays.first?.end)
        XCTAssertNil(plays.first?.heard)
        XCTAssertEqual(hearts.map(\.at),[now.addingTimeInterval(-3450)])
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<PlayedTrackRecord>()),5)
        try await store.deleteAll()
        try await store.importOnce(imported)
        let empty = try await store.plays()
        XCTAssertTrue(empty.isEmpty)
    }

    func testDurableExpiryAndNoResurrectionAfterOff() async throws {
        let now = date
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:url) }
        let ancient = song("TheCanaryToErase")
        do {
            let store = try ListeningJournal(file:url, now:{ now })
            let retention = try await store.retention()
            XCTAssertEqual(retention,.days14)
            try await store.start(ancient,id:UUID(),session:UUID(),position:0,requested:false,at:now)
            try await store.heart(ancient,isLoved:true,at:now)
            let export = try await store.exportText()
            XCTAssertTrue(export.contains(ancient.id))
        }
        let later = now.addingTimeInterval(14*86400)
        let reopened = try ListeningJournal(file:url,now:{later})
        try await reopened.setRetention(.days365)
        let exported = try await reopened.exportText()
        XCTAssertFalse(exported.contains(ancient.id))
        XCTAssertNil(try Data(contentsOf:url).range(of:Data(ancient.id.utf8)))
        try await reopened.start(ancient,id:UUID(),session:UUID(),position:0,requested:true,at:later.addingTimeInterval(-100*86400))
        try await reopened.setRetention(.days90)
        let shortened = try await reopened.plays()
        XCTAssertTrue(shortened.isEmpty)
        try await reopened.start(ancient,id:UUID(),session:UUID(),position:0,requested:true)
        try await reopened.setRetention(.off)
        try await reopened.start(ancient,id:UUID(),session:UUID(),position:0,requested:true)
        try await reopened.heart(ancient,isLoved:true)
        let another = try ListeningJournal(file:url,now:{later})
        let setting = try await another.retention()
        XCTAssertEqual(setting,.off)
        try await another.setRetention(.days14)
        let needsImport = try await another.needsImport()
        XCTAssertFalse(needsImport)
        XCTAssertNil(try Data(contentsOf:url).range(of:Data(ancient.id.utf8)))
    }

    func testDeleteSongDaySourceAndOrderGaps() async throws {
        let now = date
        let store = try ListeningJournal(inMemory:true,now:{ now })
        let yesterday = now.addingTimeInterval(-86400), session = UUID()
        let songs = [song("First"),song("Restricted",source:.spotify),song("Last"),song("First")]
        for (index,track) in songs.enumerated() {
            let instant = (index == 3 ? now : yesterday).addingTimeInterval(Double(index)-4)
            try await store.start(track,id:UUID(),session:session,position:index,requested:false,at:instant)
            try await store.heart(track,isLoved:true,at:instant)
        }
        let text = try await store.exportText()
        XCTAssertFalse(text.contains("Restricted"))
        let response = try await store.answer(.find(try XCTUnwrap(RecallQuery(RecallQuery.tokens("first song I heard yesterday"),
                                                                              now:now,calendar:.current))),
                                              provider:.youtubeMusic,knowledge:CrateKnowledge())
        XCTAssertEqual(response.matches.first?.track,songs[0])
        let adjacent = try await store.answer(.neighbor(1),shown:response,provider:.youtubeMusic,knowledge:CrateKnowledge())
        XCTAssertTrue(adjacent.matches.isEmpty)
        try await store.delete(day:now)
        let remaining = try await store.plays()
        XCTAssertEqual(remaining.count,2)
        try await store.delete(play:remaining[1].id)
        let saved = try await store.plays(), hearts = try await store.readHearts()
        XCTAssertEqual(saved.map(\.track),[songs[2]])
        XCTAssertEqual(hearts.map(\.song),[songs[2].id,songs[0].id])
        try await store.forget(provider:.youtubeMusic)
        let final = try await store.exportText()
        XCTAssertFalse(final.contains(songs[2].title))
    }

    func testASkippedSongIsFoundAgain() async throws {
        let now = date
        let store = try ListeningJournal(inMemory: true, now: { now })
        let id = UUID(), track = song("Sample")
        try await store.start(track, id:id, session:UUID(), position:0, requested:false, at:now.addingTimeInterval(-86400))
        try await store.update(id, heard:11, end:.skipped)
        try await store.start(song("Played to the end"), id:UUID(), session:UUID(), position:0, requested:false, at:now.addingTimeInterval(-80000))
        let intent = try XCTUnwrap(RecallIntent.parse("what song did I skip yesterday?", now:now))
        let shown = try await store.answer(intent, provider:.youtubeMusic, knowledge:CrateKnowledge())
        XCTAssertEqual(shown.matches.map(\.track),[track])
    }

    /// The app can stay open for weeks. Keeping history longer from now on brings nothing back.
    func testALongerWindowBringsNoExpiredPlaysBack() async throws {
        let clock = Mutex(date), store = try ListeningJournal(inMemory:true, now:{ clock.withLock { $0 } })
        try await store.start(song("Old"), id:UUID(), session:UUID(), position:0, requested:false)
        clock.withLock { $0 += 15 * 86400 }
        try await store.setRetention(.days365)
        let plays = try await store.plays()
        XCTAssertTrue(plays.isEmpty)
    }

    /// An older app may have written down what this one may not use.
    func testSpotifysOldPlaysAreNeverRead() async throws {
        let now = date, file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:file) }
        let store = try ListeningJournal(file:file, now:{ now })
        for (name, source) in [("Allowed", MusicProviderKind.youtubeMusic), ("Restricted", .spotify)] {
            let track = String(decoding:try JSONEncoder().encode(song(name, source:source)), as:UTF8.self), at = JournalDatabase.Value.date(now.addingTimeInterval(-60))
            let database = try JournalDatabase(inMemory:false, file:file)
            try database.run("INSERT INTO plays VALUES (?,?,?,?,?,NULL,NULL,NULL,NULL,NULL)", [.text(UUID().uuidString), .text(source.rawValue), .text(name), .text(track), at])
            try database.run("INSERT INTO hearts VALUES (?,?,?,?,1,1)", [.text(UUID().uuidString), .text(source.rawValue), .text(name), at])
        }
        let plays = try await store.plays(), dream = try await store.dreamRows(), export = try await store.exportText(), apples = try await store.exportText(from:[.appleMusic])
        XCTAssertEqual(plays.map(\.track.id), ["Allowed"])
        XCTAssertEqual(dream?.plays.map(\.track.id), ["Allowed"])
        XCTAssertEqual(dream?.hearts.map(\.song), ["Allowed"])
        XCTAssertFalse(export.contains("Restricted"))
        XCTAssertFalse(apples.contains("Allowed"), "Songs and hearts of another service")
    }

    /// What somebody asked for is as private as what they heard.
    func testWhatTheyAskedForGoesWithTheRest() async throws {
        let now = date, file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:file) }
        let store = try ListeningJournal(file:file, now:{ now })
        func ask(_ style: String, ago: Double) -> RecallAsk { RecallAsk(id:UUID(), at:now.addingTimeInterval(-ago * 86400), topic:.style(style)) }
        func left() async throws -> [String] { try await store.asks().map(\.topic.name) }
        for (style, ago) in [("jazz", 0.0), ("soul", 1), ("techno", 2), ("polka", 20)] { try await store.note(ask(style, ago:ago)) }
        var topics = try await left()
        XCTAssertEqual(topics, ["jazz", "soul", "techno"], "Only fourteen days are kept")
        await store.setPrivate(true)
        try await store.note(ask("secret", ago:0))
        await store.setPrivate(false)
        try await store.delete(day:now.addingTimeInterval(-86400))
        topics = try await left()
        XCTAssertEqual(topics, ["jazz", "techno"])
        _ = try await store.forget(asks:.style("techno"))
        topics = try await left()
        XCTAssertEqual(topics, ["jazz"])

        let later = try ListeningJournal(file:file, now:{ now.addingTimeInterval(14 * 86400) })
        let expired = try await later.asks()
        XCTAssertTrue(expired.isEmpty)
        XCTAssertNil(try Data(contentsOf:file).range(of:Data("jazz".utf8)), "It's still in the file")
    }

    /// Whoever deletes something before the old plays came over doesn't want them back.
    func testDeletingADayKeepsTheOldPlaysOut() async throws {
        let now = date, store = try ListeningJournal(inMemory:true, now:{ now })
        try await store.delete(day:now)
        try await store.importOnce(RecallImport(plays:[RecallPlay(id:UUID(), track:song("Old"), startedAt:now.addingTimeInterval(-3600), session:nil, position:nil, requested:nil, heard:nil, end:nil)]))
        let plays = try await store.plays()
        XCTAssertTrue(plays.isEmpty)
    }
}
