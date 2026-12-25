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

    func testTasteMemoryRecordsBansNotesSignalsAndPrunesOver200() {
        let store = TasteMemoryStore(inMemory: true)
        store.addPreference("Warm analog synths", isBan: false)
        store.addPreference("Nickelback", isBan: true)
        store.addPreference("   ", isBan: false) // ignored

        for i in 0..<215 {
            store.recordSignal(
                track: Track.fixture(id: "t-\(i)", title: "Song \(i)", artist: "Artist \(i)"),
                kind: i % 3 == 0 ? .loved : (i % 3 == 1 ? .earlySkip : .completed)
            )
        }

        let snap = store.snapshot(recentFromProvider: [], likedFromProvider: [])
        XCTAssertEqual(snap.preferenceNotes, ["Warm analog synths"])
        XCTAssertEqual(snap.bannedArtists, ["Nickelback"])
        XCTAssertEqual(snap.recentlyLoved.count, 12)
        XCTAssertEqual(snap.recentlySkipped.count, 10)
        XCTAssertEqual(snap.recentlyCompleted.count, 10)

        XCTAssertNoThrow(try store.resetAll())
        let empty = store.snapshot(recentFromProvider: [], likedFromProvider: [])
        XCTAssertTrue(empty.preferenceNotes.isEmpty)
        XCTAssertTrue(empty.bannedArtists.isEmpty)
        XCTAssertTrue(empty.recentlyLoved.isEmpty)
    }

    func testArtworkPaletteExtractorReadsDominantHueAndIgnoresGrayscale() {
        let blueRenderer = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64))
        let oceanBlue = blueRenderer.image { ctx in
            UIColor(hue: 0.58, saturation: 0.72, brightness: 0.85, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        let palette = ArtworkPaletteExtractor.extractPalette(from: oceanBlue)
        XCTAssertNotNil(palette)
        XCTAssertEqual(palette!.primaryHue, 0.58, accuracy: 0.05)

        let grayRenderer = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64))
        let pureGray = grayRenderer.image { ctx in
            UIColor(white: 0.5, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        XCTAssertNil(ArtworkPaletteExtractor.extractPalette(from: pureGray))
    }

    func testArtworkPaletteHistogramDoesNotInventPurpleFromBlueAndGoldCover() {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64))
        let splitCover = renderer.image { ctx in
            UIColor(hue: 0.58, saturation: 0.72, brightness: 0.85, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 28, height: 64))
            UIColor(hue: 0.11, saturation: 0.85, brightness: 0.90, alpha: 1).setFill()
            ctx.fill(CGRect(x: 28, y: 0, width: 36, height: 64))
        }
        let palette = ArtworkPaletteExtractor.extractPalette(from: splitCover)
        XCTAssertNotNil(palette)
        // Must pick dominant warm gold (~0.11), NOT a blended purple midpoint (~0.75..0.85)
        XCTAssertEqual(palette!.primaryHue, 0.11, accuracy: 0.05)
    }

    nonisolated func testArtworkCacheCoalescesConcurrentDownloadsIntoSingleHTTPRequest() async {
        let pngData: Data = await MainActor.run {
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16))
            let img = renderer.image { ctx in
                UIColor.systemBlue.setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
            }
            return img.pngData()!
        }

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
