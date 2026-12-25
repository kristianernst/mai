import Foundation
import XCTest
@testable import Mai

final class LyricsServiceTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.handler = nil
        super.tearDown()
    }

    func testCacheIsScopedToProviderAndClearsWithSession() async {
        let lock = NSLock()
        nonisolated(unsafe) var reads = 0
        MockURLProtocol.handler = { request in
            let count = lock.withLock { reads += 1; return reads }
            let json = #"{"instrumental":false,"plainLyrics":"line \#(count)"}"#
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
        }
        let service = LyricsService(session: MockURLProtocol.makeSession())
        let first = Track.fixture(id: "shared", provider: .youtubeMusic)
        let second = Track.fixture(id: "shared", provider: .spotify)
        let one = await service.lyrics(for: first)
        let replay = await service.lyrics(for: first)
        let two = await service.lyrics(for: second)
        await service.clearCache()
        let three = await service.lyrics(for: first)
        XCTAssertEqual(one.plainLines, ["line 1"])
        XCTAssertEqual(one, replay)
        XCTAssertEqual(two.plainLines, ["line 2"])
        XCTAssertEqual(three.plainLines, ["line 3"])
        XCTAssertNil(URLSession.maiMedia.configuration.urlCache)
    }

    func testParseLRCSupportsCentisecondsMillisecondsAndMultiTimestamps() {
        let raw = """
        [ar:Daft Punk]
        [00:12.50]First line
        [00:18.125][01:02.5]Repeated chorus
        [00:05.00]
        [00:08.00]Intro line
        """

        let lines = LyricsService.parseLRC(raw)
        XCTAssertEqual(lines.count, 4)
        XCTAssertEqual(lines[0].text, "Intro line")
        XCTAssertEqual(lines[0].timeSeconds, 8.0, accuracy: 0.001)
        XCTAssertEqual(lines[1].text, "First line")
        XCTAssertEqual(lines[1].timeSeconds, 12.5, accuracy: 0.001)
        XCTAssertEqual(lines[2].text, "Repeated chorus")
        XCTAssertEqual(lines[2].timeSeconds, 18.125, accuracy: 0.001)
        XCTAssertEqual(lines[3].text, "Repeated chorus")
        XCTAssertEqual(lines[3].timeSeconds, 62.5, accuracy: 0.001)
    }

    func testActiveLineIndexTimingWithLeadTolerance() {
        let lines = [
            LyricLine(id: 0, timeSeconds: 5.0, text: "A"),
            LyricLine(id: 1, timeSeconds: 12.0, text: "B"),
            LyricLine(id: 2, timeSeconds: 20.0, text: "C")
        ]
        let lyrics = TrackLyrics(syncedLines: lines, plainLines: [], isInstrumental: false)

        XCTAssertEqual(lyrics.activeLineIndex(at: 0.0), 0)
        XCTAssertEqual(lyrics.activeLineIndex(at: 11.85), 1) // within +0.18s lead
        XCTAssertEqual(lyrics.activeLineIndex(at: 19.5), 1)
        XCTAssertEqual(lyrics.activeLineIndex(at: 25.0), 2)
    }

    func testNormalizeTitleStripsStreamingSuffixes() {
        XCTAssertEqual(LyricsService.normalizeTitle("Instant Crush (feat. Julian Casablancas)"), "Instant Crush")
        XCTAssertEqual(LyricsService.normalizeTitle("Dreams - Remastered 2004"), "Dreams")
        XCTAssertEqual(LyricsService.normalizeTitle("Midnight City [Official Audio]"), "Midnight City")
        XCTAssertEqual(LyricsService.normalizeTitle("Veridis Quo"), "Veridis Quo")
    }

    func testLRCLIBFallsBackToNormalizedTitleAndRetriesAfterTransientError() async {
        let lock = NSLock()
        nonisolated(unsafe) var requestedTitles: [String] = []
        nonisolated(unsafe) var failFirstCall = true

        MockURLProtocol.handler = { req in
            let comps = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)
            let title = comps?.queryItems?.first(where: { $0.name == "track_name" })?.value ?? ""
            let shouldFail = lock.withLock { () -> Bool in
                requestedTitles.append(title)
                if failFirstCall {
                    failFirstCall = false
                    return true
                }
                return false
            }

            if shouldFail {
                let resp = HTTPURLResponse(url: req.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!
                return (resp, Data())
            }

            if title == "Instant Crush" {
                let json = """
                {"instrumental":false,"syncedLyrics":"[00:10.00]I didn't want to be the one to forget","plainLyrics":"I didn't want to be the one to forget"}
                """
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (resp, Data(json.utf8))
            }
            let resp = HTTPURLResponse(url: req.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
            return (resp, Data())
        }

        let service = LyricsService(session: MockURLProtocol.makeSession())
        let track = Track.fixture(
            id: "ytm-ic",
            title: "Instant Crush (feat. Julian Casablancas)",
            artist: "Daft Punk, Julian Casablancas",
            duration: 338
        )

        let lyrics = await service.lyrics(for: track)
        XCTAssertTrue(lyrics.hasSynced)
        XCTAssertEqual(lyrics.syncedLines.first?.text, "I didn't want to be the one to forget")
        XCTAssertEqual(lock.withLock { requestedTitles }, ["Instant Crush (feat. Julian Casablancas)", "Instant Crush"])
    }
}
