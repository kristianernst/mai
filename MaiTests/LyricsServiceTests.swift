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
            return request.reply(200, #"{"instrumental":false,"plainLyrics":"line \#(count)"}"#)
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

    /// Somebody starts a private session, or leaves, while the words are still on their way.
    func testAnAnswerFromBeforeTheCacheWasClearedIsNotKept() async throws {
        let lock = NSLock(), asked = expectation(description: "On its way"), release = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var reads = 0
        MockURLProtocol.handler = { request in
            let count = lock.withLock { reads += 1; return reads }
            if count == 1 { asked.fulfill(); release.wait() }
            return request.reply(200, #"{"instrumental":false,"plainLyrics":"line \#(count)"}"#)
        }
        let service = LyricsService(session: MockURLProtocol.makeSession()), song = Track.fixture(id: "one")
        let early = Task { await service.lyrics(for: song) }
        await fulfillment(of: [asked], timeout: 5)
        await service.clearCache()
        release.signal()
        let old = await early.value, new = await service.lyrics(for: song)
        XCTAssertTrue(old.isEmpty)
        XCTAssertEqual(new.plainLines, ["line 2"])
    }

    /// The song stays without words when LRCLIB doesn't have them, and only then.
    func testAnOutageIsTriedAgainAndAMissingSongIsNot() async {
        for (status, isAskedAgain) in [(503, true), (404, false)] {
            let lock = NSLock()
            nonisolated(unsafe) var reads = 0
            MockURLProtocol.handler = { request in
                lock.withLock { reads += 1 }
                return request.reply(status)
            }
            let service = LyricsService(session: MockURLProtocol.makeSession()), song = Track.fixture(id: "one")
            _ = await service.lyrics(for: song)
            let first = lock.withLock { reads }
            _ = await service.lyrics(for: song)
            XCTAssertEqual(lock.withLock { reads } > first, isAskedAgain, "\(status)")
        }
    }

    func testASearchPrefersWordsThatRunAlong() async {
        MockURLProtocol.handler = { request in
            guard request.url!.path == "/api/search" else { return request.reply(404) }
            return request.reply(200, #"[{"plainLyrics":"Only the words"},{"plainLyrics":"In time","syncedLyrics":"[00:10.00]In time"}]"#)
        }
        let lyrics = await LyricsService(session: MockURLProtocol.makeSession()).lyrics(for: .fixture(id: "one"))
        XCTAssertEqual(lyrics.syncedLines.map(\.text), ["In time"])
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

        MockURLProtocol.handler = { req in
            let comps = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)
            let title = comps?.queryItems?.first(where: { $0.name == "track_name" })?.value ?? ""
            let isFirst = lock.withLock { requestedTitles.append(title); return requestedTitles.count == 1 }
            if isFirst { return req.reply(503) }
            guard title == "Instant Crush" else { return req.reply(404) }
            return req.reply(200, #"{"instrumental":false,"syncedLyrics":"[00:10.00]I didn't want to be the one to forget","plainLyrics":"I didn't want to be the one to forget"}"#)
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
