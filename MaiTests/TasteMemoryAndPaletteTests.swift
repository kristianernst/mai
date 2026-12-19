import UIKit
import XCTest
@testable import Mai

@MainActor
final class TasteMemoryAndPaletteTests: XCTestCase {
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

        store.resetAll()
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
    }
}
