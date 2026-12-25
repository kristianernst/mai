import SwiftData
import UIKit
import XCTest
@testable import Mai

@MainActor
final class TasteMemoryAndPaletteTests: XCTestCase {
    func testExpiredFeedbackLeavesSuggestionsAndIsPrunedWithPlays() throws {
        let store = TasteMemoryStore(inMemory: true)
        let start = Date(timeIntervalSince1970: 1_798_761_600)
        store.addPreference("Keep this block", isBan: true)
        let signals: [ListeningSignalKind] = [.loved, .completed, .earlySkip, .earlySkip]
        for (i, kind) in signals.enumerated() {
            store.recordSignal(track: .fixture(id: "old\(i)", title: "Old \(i)", artist: "Old"),
                               kind: kind, wasDiscovery: true, at: start.addingTimeInterval(Double(i)))
        }
        let before = store.snapshot(recentFromProvider: [], likedFromProvider: [], now: start.addingTimeInterval(4))
        XCTAssertTrue(before.isStagnating)
        XCTAssertEqual(before.recentlySkipped, ["Old 3 — Old", "Old 2 — Old"])
        let now = start.addingTimeInterval(14 * 86400 + 3)
        let expired = store.snapshot(recentFromProvider: [], likedFromProvider: [], now: now)
        XCTAssertTrue(expired.recentlySkipped.isEmpty && expired.recentlyCompleted.isEmpty && expired.recentlyLoved.isEmpty)
        XCTAssertTrue(expired.recentPlayedTrackDates.isEmpty)
        XCTAssertFalse(expired.isStagnating)
        XCTAssertEqual(expired.explorationTemperature, 0.30)
        XCTAssertEqual(expired.bannedArtists, ["Keep this block"])
        store.pruneLedgerIfNeeded(now: now, force: true)
        XCTAssertEqual(try store.container.mainContext.fetchCount(FetchDescriptor<ListeningSignalRecord>()), 0)
        store.recordSignal(track: .fixture(id: "new", title: "New", artist: "Current"), kind: .earlySkip, at: now)
        let fresh = store.snapshot(recentFromProvider: [], likedFromProvider: [], now: now)
        XCTAssertEqual(fresh.consecutiveEarlySkips, 1)
        XCTAssertEqual(fresh.recentlySkipped, ["New — Current"])
    }

    func testOnlyAChoiceTeachesMaiAnArtist() {
        let store = TasteMemoryStore(inMemory: true)
        for (artist, wasRequested) in [("Asked For", true), ("Just Played", false)] {
            let song = Track.fixture(id: artist, title: artist, artist: artist)
            store.recordPlayStart(track: song, wasRequested: wasRequested)
            store.recordSignal(track: song, kind: .completed)
        }
        let taste = store.snapshot(recentFromProvider: [], likedFromProvider: [])
        XCTAssertGreaterThan(taste.artistLoveAffinities["asked for"] ?? 0, 0)
        XCTAssertNil(taste.artistLoveAffinities["just played"])
    }

    /// Whoever skips through a queue has started many songs and chosen none.
    func testASongThatOnlyStartedTeachesNothing() async {
        let store = TasteMemoryStore(inMemory: true)
        for i in 0..<12 { store.recordPlayStart(track: .fixture(id: "\(i)", title: "Piano \(i)", artist: "Same Artist"), wasRequested: true) }
        let taste = store.snapshot(recentFromProvider: [], likedFromProvider: []), model = await store.fittedModel()
        XCTAssertTrue(taste.artistLoveAffinities.isEmpty && taste.artistSkipPenalties.isEmpty)
        XCTAssertTrue(model.isNeutral)
        XCTAssertEqual(model.updateCount, 0)
        XCTAssertEqual(taste.recentPlayedTrackDates.count, 12, "They were heard, so they don't come again right away")
    }

    func testAHeartIsForOneRecordingByOneArtist() {
        let store = TasteMemoryStore(inMemory: true)
        store.recordSignal(track: .fixture(id: "hello", title: "Hello", artist: "Adele"), kind: .loved)
        XCTAssertTrue(store.isLoved(.fixture(id: "upload", title: "Hello ", artist: "Adele")), "Another upload of it")
        for other in [Track.fixture(id: "lionel", title: "Hello", artist: "Lionel Richie"), .fixture(id: "live", title: "Hello (Live)", artist: "Adele"),
                      .fixture(id: "easy", title: "Easy on Me", artist: "Adele")] {
            XCTAssertFalse(store.isLoved(other), other.summaryLine)
            store.removeHeart(other)
        }
        XCTAssertEqual(store.lovedSongs().map(\.id), ["hello"], "Taking away another heart leaves this one")
    }

    func testAHeartTakenBackTeachesNothing() async {
        let store = TasteMemoryStore(inMemory: true), song = Track.fixture(id: "a", title: "Drift", artist: "Night Arcade")
        store.recordPlayStart(track: song, wasDiscovery: true)
        store.recordSignal(track: song, kind: .loved)
        let loved = await store.fittedModel()
        XCTAssertGreaterThan(loved.adjustment(for: CandidateTrack(track: song, source: .core)), 0)
        store.removeHeart(song)
        let taste = store.snapshot(recentFromProvider: [], likedFromProvider: []), model = await store.fittedModel()
        XCTAssertTrue(model.isNeutral)
        XCTAssertTrue(taste.artistLoveAffinities.isEmpty && taste.recentlyLoved.isEmpty)
        XCTAssertEqual(taste.explorationTemperature, 0.30, accuracy: 0.001, "Not more adventurous than before either")
    }

    func testForgettingAnArtistLeavesNoTraceOfThem() async {
        let store = TasteMemoryStore(inMemory: true)
        for (i, kind) in [ListeningSignalKind.loved, .completed, .earlySkip].enumerated() {
            for artist in ["Coldplay", "Sade"] {
                let song = Track.fixture(id: "\(artist)\(i)", title: "Song \(i)", artist: artist)
                store.recordPlayStart(track: song, wasRequested: true)
                store.recordSignal(track: song, kind: kind)
            }
        }
        _ = store.forget(artist: "Coldplay")
        let taste = store.snapshot(recentFromProvider: [], likedFromProvider: []), model = await store.fittedModel()
        XCTAssertEqual(Set(taste.recentPlayedTrackDates.keys), ["Sade0", "Sade1", "Sade2"])
        XCTAssertEqual([taste.recentlyLoved, taste.recentlyCompleted, taste.recentlySkipped], [["Song 0 — Sade"], ["Song 1 — Sade"], ["Song 2 — Sade"]])
        XCTAssertEqual(model.updateCount, 3)
    }

    /// Holds the learning up in the middle.
    private final class Gate: SongKnowledge, @unchecked Sendable {
        let reached = XCTestExpectation(description: "It's learning"), open = DispatchSemaphore(value: 0)
        func facts(for track: Track) -> SongFacts? {
            reached.fulfill()
            _ = open.wait(timeout: .now() + 5)
            return nil
        }
    }

    func testDeletingTheHistoryDeletesWhatWasLearned() async throws {
        let store = TasteMemoryStore(inMemory: true), song = Track.fixture(id: "a", title: "Drift", artist: "Night Arcade")
        store.recordSignal(track: song, kind: .loved)
        var model = await store.fittedModel()
        XCTAssertFalse(model.isNeutral)
        try store.forgetPlays()
        model = await store.fittedModel()
        XCTAssertTrue(model.isNeutral)

        // And when it's deleted while the model is still learning.
        let gate = Gate()
        store.knowledge = gate
        store.recordSignal(track: song, kind: .loved)
        let learning = Task { await store.fittedModel() }
        await fulfillment(of: [gate.reached], timeout: 5)
        try store.forgetPlays()
        gate.open.signal()
        model = await learning.value
        XCTAssertTrue(model.isNeutral)
    }

    func testUnblockingAlsoEndsTonightsBlock() throws {
        let store = TasteMemoryStore(inMemory: true)
        store.addPreference("Nickelback", isBan: true)
        store.leaveOut("nickelback", until: Date() + 3600)
        try store.removeBan("Nickelback")
        XCTAssertEqual(store.bannedArtists(), [])
    }

    /// Started twice within seconds, once with headphones: nobody knows which play was which.
    func testAMomentIsNeverGuessed() {
        let store = TasteMemoryStore(inMemory: true), now = Date(), song = Track.fixture(id: "a")
        let play = RecallPlay(id: UUID(), track: song, startedAt: now, session: UUID(), position: 0, requested: true, heard: 200, end: .completed)
        store.recordPlayStart(track: song, moment: TasteMoment(.headphones), at: now)
        XCTAssertEqual(store.moments(of: [play]), [play.id: TasteMoment(.headphones)])
        store.recordPlayStart(track: song, moment: TasteMoment(.speaker), at: now + 10)
        XCTAssertEqual(store.moments(of: [play]), [:])
    }

    func testAPrivateSessionTeachesNothing() async {
        for (name, silence) in [("private", { (store: TasteMemoryStore) in store.isPrivate = true }), ("history off", { $0.keepsPlays = false })] {
            let store = TasteMemoryStore(inMemory: true)
            silence(store)
            for (i, kind) in [ListeningSignalKind.earlySkip, .earlySkip, .completed, .loved].enumerated() {
                let song = Track.fixture(id: "\(i)", title: "Song \(i)", artist: "Artist \(i)")
                store.recordPlayStart(track: song, wasDiscovery: true, wasRequested: true)
                store.recordSignal(track: song, kind: kind, wasDiscovery: true)
            }
            let taste = store.snapshot(recentFromProvider: [], likedFromProvider: []), model = await store.fittedModel()
            XCTAssertTrue(taste.recentPlayedTrackDates.isEmpty && taste.artistSkipPenalties.isEmpty && taste.artistLoveAffinities.isEmpty, name)
            XCTAssertTrue(taste.recentlySkipped.isEmpty && taste.recentlyLoved.isEmpty && taste.recentlyCompleted.isEmpty, name)
            XCTAssertEqual(taste.explorationTemperature, 0.30, name)
            XCTAssertFalse(taste.isStagnating, name)
            XCTAssertTrue(model.isNeutral, name)
            XCTAssertEqual(store.lovedSongs().map(\.id), ["3"], "A heart is given on purpose, so it stays. \(name)")
        }
    }

    func testCorrectionsStayUntilTheyAreTakenBack() async throws {
        let store = TasteMemoryStore(inMemory: true)
        store.correct(.genre("soul"), .wrong)
        store.correct(.style("slow", "jazz"), .only(.evening))
        XCTAssertEqual(store.corrections, [.genre("soul"): .wrong, .style("slow", "jazz"): .only(.evening)])
        let model = await store.fittedModel()
        XCTAssertEqual(model.corrections, store.corrections, "New taste keeps what was put right")
        store.correct(.genre("soul"), nil)
        XCTAssertEqual(store.corrections, [.style("slow", "jazz"): .only(.evening)])
        try store.resetAll()
        XCTAssertTrue(store.corrections.isEmpty)
    }

    func testTasteMemoryRecordsBansNotesSignalsAndPrunesOver200() throws {
        let store = TasteMemoryStore(inMemory: true)
        store.addPreference("Warm analog synths")
        store.addPreference("Nickelback", isBan: true)
        store.addPreference("   ")

        for i in 0..<215 {
            store.recordSignal(
                track: Track.fixture(id: "t-\(i)", title: "Song \(i)", artist: "Artist \(i)"),
                kind: i % 3 == 0 ? .loved : (i % 3 == 1 ? .earlySkip : .completed)
            )
        }

        XCTAssertEqual(try store.container.mainContext.fetchCount(FetchDescriptor<ListeningSignalRecord>()), 200)
        let snap = store.snapshot(recentFromProvider: [], likedFromProvider: [])
        XCTAssertEqual(snap.preferenceNotes, ["Warm analog synths"])
        XCTAssertEqual(snap.bannedArtists, ["Nickelback"])
        XCTAssertEqual(snap.recentlyLoved.count, 12)
        XCTAssertEqual(snap.recentlySkipped.count, 10)
        XCTAssertEqual(snap.recentlyCompleted.count, 10)

        try store.resetAll()
        let empty = store.snapshot(recentFromProvider: [], likedFromProvider: [])
        XCTAssertTrue(empty.preferenceNotes.isEmpty)
        XCTAssertTrue(empty.bannedArtists.isEmpty)
        XCTAssertTrue(empty.recentlyLoved.isEmpty)
    }

    /// Side by side, each as wide as its share.
    private static func cover(_ colours: [(UIColor, CGFloat)]) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).image { context in
            var x = 0.0
            for (colour, share) in colours {
                colour.setFill()
                context.fill(CGRect(x: x, y: 0, width: 64 * share, height: 64))
                x += 64 * share
            }
        }
    }

    func testAPaletteIsTheDominantHueAndNothingForGrey() throws {
        let blue = UIColor(hue: 0.58, saturation: 0.72, brightness: 0.85, alpha: 1), gold = UIColor(hue: 0.11, saturation: 0.85, brightness: 0.90, alpha: 1)
        XCTAssertEqual(try XCTUnwrap(ArtworkPaletteExtractor.extractPalette(from: Self.cover([(blue, 1)]))).primaryHue, 0.58, accuracy: 0.05)
        let both = try XCTUnwrap(ArtworkPaletteExtractor.extractPalette(from: Self.cover([(blue, 0.4375), (gold, 0.5625)])))
        XCTAssertEqual(both.primaryHue, 0.11, accuracy: 0.05, "Not the purple between them")
        XCTAssertNil(ArtworkPaletteExtractor.extractPalette(from: Self.cover([(UIColor(white: 0.5, alpha: 1), 1)])))
    }

    nonisolated func testArtworkCacheCoalescesConcurrentDownloadsIntoSingleHTTPRequest() async {
        let pngData = await MainActor.run { Self.cover([(.systemBlue, 1)]).pngData()! }
        let lock = NSLock()
        nonisolated(unsafe) var fetchCount = 0
        MockURLProtocol.handler = { req in
            lock.withLock { fetchCount += 1 }
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, pngData)
        }
        defer { MockURLProtocol.handler = nil }

        let cache = await MainActor.run { ArtworkCache(session: MockURLProtocol.makeSession()) }
        let url = URL(string: "https://example.com/album.png")!

        async let a = cache.image(for: url)
        async let b = cache.image(for: url)
        async let c = cache.image(for: url)
        let results = await [a, b, c]

        XCTAssertEqual(results.compactMap { $0 }.count, 3)
        XCTAssertEqual(lock.withLock { fetchCount }, 1)
        let cached = await MainActor.run { cache.cachedImage(for: url) }
        XCTAssertNotNil(cached)
        await cache.removeAll()
        let cleared = await cache.cachedImage(for: url)
        XCTAssertNil(cleared)
    }
}
