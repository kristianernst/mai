import Foundation
import SwiftData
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
        try await store.importOnce(imported)
        try await store.importOnce(RecallImport.read(from:memory,now:now))
        let plays = try await store.plays(), hearts = try await store.hearts()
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
        try await store.delete(track:songs[0])
        let saved = try await store.plays(), hearts = try await store.hearts()
        XCTAssertEqual(saved.map(\.track),[songs[2]])
        XCTAssertEqual(hearts.map(\.song),[songs[2].id])
        try await store.forget(provider:.youtubeMusic)
        let final = try await store.exportText()
        XCTAssertFalse(final.contains(songs[2].title))
    }
    func testCorrectionAndExpiredSelection() async throws {
        let now = date
        let store = try ListeningJournal(inMemory: true, now: { now })
        let id = UUID(), track = song("Sample")
        try await store.start(track, id:id, session:UUID(), position:0, requested:false, at:now.addingTimeInterval(-86400))
        try await store.update(id, heard:11, end:.skipped)
        let intent = try XCTUnwrap(RecallIntent.parse("what song did I skip yesterday?", now:now))
        let shown = try await store.answer(intent, provider:.youtubeMusic, knowledge:CrateKnowledge())
        XCTAssertEqual(shown.matches.first?.track,track)
        try await store.correct(play:id, heard:210, end:.completed, requested:true)
        let plays = try await store.plays()
        XCTAssertEqual(plays.first?.heard,210)
        XCTAssertEqual(plays.first?.end,.completed)
        XCTAssertEqual(plays.first?.requested,true)
        let stale = try await store.answer(.play(nil),shown:shown,provider:.youtubeMusic,knowledge:CrateKnowledge())
        XCTAssertEqual(stale.action,.show)
        XCTAssertTrue(stale.matches.isEmpty)
    }
}
