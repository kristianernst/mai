import Foundation
import XCTest
@testable import Mai

final class LocalCatalogTests: XCTestCase {
    private final class TestClock: @unchecked Sendable {
        private let lock = NSLock()
        private var current = Date(timeIntervalSince1970: 1_750_000_000)

        func now() -> Date { lock.withLock { current } }
        func advance(by seconds: TimeInterval) { lock.withLock { current += seconds } }
    }

    private func temporaryFile() -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "mai-local-catalog-\(UUID().uuidString).json", directoryHint: .notDirectory)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func song(_ id: String, _ title: String, _ artist: String, album: String = "Album", provider: MusicProviderKind = .appleMusic,
                      uri: String? = nil, artwork: String = "https://is1-ssl.mzstatic.com/image/thumb/a/600x600bb.jpg") -> Track {
        Track(id: id, uri: uri ?? "music:song:\(id)", title: title, artist: artist, album: album, durationSeconds: 210,
              provider: provider, artworkURL: URL(string: artwork), releaseYear: 2022)
    }

    private func find(_ title: String, _ artist: String, in catalog: LocalCatalog, provider: MusicProviderKind = .appleMusic) async -> String? {
        await catalog.exactMatch(title: title, artist: artist, provider: provider)?.id
    }

    // MARK: - Finding

    func testASongIsFoundHoweverItsNameIsWritten() async {
        let catalog = LocalCatalog()
        await catalog.ingest([
            song("cafe", "Café del Mar", "Beyoncé"), song("hoppipolla", "Hoppípolla", "Sigur Rós"), song("eple", "Eple", "Röyksopp"),
            song("lean", "Lean On", "MØ"), song("enfants", "Comme des enfants", "Cœur de Pirate"),
            song("stop", "Don’t Stop Me Now!", "Queen"), song("bright", "Mr. Brightside", "The Killers"), song("religion", "Losing My Religion", "R.E.M."),
            song("silence", "The Sound of Silence", "Simon & Garfunkel"), song("dog", "Dog Days Are Over", "Florence + The Machine"),
            song("black", "Back in Black", "AC/DC"), song("reaper", "(Don't Fear) The Reaper", "Blue Öyster Cult"),
            song("quake", "EARFQUAKE", "Tyler, The Creator"), song("again", "See You Again", "Tyler, The Creator, Kali Uchis"),
            song("over", "Over Now", "Calvin Harris, The Weeknd"), song("dreams", "Dreams - 2004 Remaster", "Fleetwood Mac"),
            song("strobe", "Strobe (Original Mix)", "deadmau5"), song("lucky", "Get Lucky (feat. Pharrell Williams)", "Daft Punk"),
            song("video", "Instant Crush (Official Video)", "Daft Punk"), song("crush", "Instant Crush", "Daft Punk")
        ])
        let cases: [(String, String, String?)] = [
            ("Cafe del Mar", "Beyonce", "cafe"), ("Hoppipolla", "Sigur Ros", "hoppipolla"), ("Eple", "Royksopp", "eple"),
            ("Lean On", "Mo", "lean"), ("Comme des enfants", "Coeur de Pirate", "enfants"),
            ("Dont Stop Me Now", "Queen", "stop"), ("Mr Brightside", "Killers", "bright"), ("Losing My Religion", "REM", "religion"),
            ("The Sound of Silence", "Simon and Garfunkel", "silence"), ("Dog Days Are Over", "Florence and The Machine", "dog"),
            ("Back in Black", "AC DC", "black"), ("Dont Fear The Reaper", "Blue Oyster Cult", "reaper"),
            ("EARFQUAKE", "Tyler The Creator", "quake"), ("See You Again", "Tyler The Creator", "again"),
            ("Over Now", "Calvin Harris", "over"), ("Over Now", "Calvin Harris, Drake", nil),
            ("Dreams", "Fleetwood Mac", "dreams"), ("Dreams", "The Cranberries", nil),
            ("Strobe", "deadmau5", "strobe"), ("Get Lucky", "Daft Punk", "lucky"), ("Get Lucky", "Daft Punk feat. Pharrell Williams", "lucky"),
            // The one without “(Official Video)” comes first.
            ("Instant Crush", "Daft Punk", "crush"), ("Instant Crush", "Daft", nil), ("Instant Crush", "", nil), ("   ", "Daft Punk", nil)
        ]
        for (title, artist, id) in cases {
            let found = await find(title, artist, in: catalog)
            XCTAssertEqual(found, id, "\(title) by \(artist)")
        }
    }

    func testAnotherEditionIsAnotherSong() async {
        let catalog = LocalCatalog()
        await catalog.ingest([
            song("live", "Hotel California (Live)", "Eagles"), song("wembley", "Hotel California (Live at Wembley)", "Eagles"),
            song("chromatics", "Blinding Lights (Chromatics Remix)", "The Weeknd"), song("major", "Blinding Lights (Major Lazer Remix)", "The Weeknd"),
            song("acoustic", "Take On Me (Acoustic Version)", "a-ha"), song("unplugged", "Take On Me (MTV Unplugged)", "a-ha"),
            song("instrumental", "Time (Instrumental)", "Hans Zimmer"), song("slowed", "After Dark (Slowed + Reverb)", "Mr. Kitty"),
            song("sped", "Cupid (Sped Up)", "FIFTY FIFTY"), song("radio", "Sandstorm (Radio Edit)", "Darude"), song("forever", "Live Forever", "Oasis")
        ])
        let cases: [(String, String, String?)] = [
            ("Hotel California", "Eagles", nil), ("Blinding Lights", "The Weeknd", nil), ("Take On Me", "a-ha", nil), ("Time", "Hans Zimmer", nil),
            ("After Dark", "Mr. Kitty", nil), ("Cupid", "FIFTY FIFTY", nil), ("Sandstorm", "Darude", nil),
            ("Hotel California - Live", "Eagles", "live"), ("Hotel California Live", "Eagles", "live"),
            ("Hotel California - Live at Wembley", "Eagles", "wembley"), ("Hotel California live at Wembley", "Eagles", "wembley"),
            ("Hotel California (Live in Tokyo)", "Eagles", nil),
            ("Blinding Lights - Chromatics Remix", "The Weeknd", "chromatics"), ("Blinding Lights Chromatics Remix", "The Weeknd", "chromatics"),
            ("Blinding Lights [Major Lazer Remix]", "Weeknd", "major"), ("Blinding Lights (Remix)", "The Weeknd", nil),
            ("Take On Me - Acoustic", "a-ha", "acoustic"), ("Take On Me - MTV Unplugged", "a-ha", "unplugged"),
            ("After Dark - Slowed & Reverb", "Mr Kitty", "slowed"), ("Live Forever", "Oasis", "forever")
        ]
        for (title, artist, id) in cases {
            let found = await find(title, artist, in: catalog)
            XCTAssertEqual(found, id, "\(title) by \(artist)")
        }
        await catalog.ingest([song("studio", "Hotel California", "Eagles")])
        let studio = await find("Hotel California", "Eagles", in: catalog), live = await find("Hotel California (Live)", "Eagles", in: catalog)
        XCTAssertEqual(studio, "studio")
        XCTAssertEqual(live, "live")
    }

    func testServicesStayApartAndANewNameReplacesTheOldOne() async {
        let catalog = LocalCatalog()
        await catalog.ingest([song("same", "Starboy", "The Weeknd", provider: .spotify), song("same", "Nights", "Frank Ocean")])
        let count = await catalog.liveEntryCount
        XCTAssertEqual(count, 2)
        let there = await find("Starboy", "The Weeknd", in: catalog, provider: .spotify), here = await find("Starboy", "The Weeknd", in: catalog)
        XCTAssertEqual(there, "same")
        XCTAssertNil(here)
        let search = await catalog.search("nights frank ocean", provider: .spotify, limit: 5)
        XCTAssertTrue(search.isEmpty)

        await catalog.ingest([song("same", "Pink + White", "Frank Ocean")])
        let old = await find("Nights", "Frank Ocean", in: catalog), new = await find("Pink + White", "Frank Ocean", in: catalog)
        XCTAssertNil(old)
        XCTAssertEqual(new, "same")
    }

    func testSearchPutsTheRightEditionFirst() async {
        let catalog = LocalCatalog()
        await catalog.ingest([
            song("live", "Hotel California (Live)", "Eagles", album: "Hell Freezes Over"), song("studio", "Hotel California", "Eagles", album: "Hotel California"),
            song("remix", "Hotel California (Club Remix)", "Eagles", album: "Remixes"), song("accent", "Café del Mar", "Beyoncé", album: "Renaissance"),
            song("other", "Midnight City", "M83", album: "Hurry Up, We're Dreaming")
        ])
        for (query, first, count) in [("hotel california", "studio", 3), ("hotel california live", "live", 3), ("midn m83", "other", 1),
                                      ("cafe beyon", "accent", 1), ("   !!!   ", nil, 0)] as [(String, String?, Int)] {
            let hits = await catalog.search(query, provider: .appleMusic, limit: 3)
            XCTAssertEqual(hits.first?.id, first, query)
            XCTAssertEqual(hits.count, count, query)
        }
    }

    /// Everything else about these is the same, and the wrong one would win by its ID.
    func testTheSongItselfComesBeforeItsVideoAndTheirsBeforeACover() async {
        let catalog = LocalCatalog()
        await catalog.ingest([
            song("a", "Instant Crush (Official Video)", "Daft Punk"), song("b", "Instant Crush", "Daft Punk"),
            song("c", "Hallelujah", "Somebody"), song("d", "Hallelujah", "Jeff Buckley")
        ])
        let video = await catalog.search("instant crush", provider: .appleMusic, limit: 1), cover = await catalog.search("hallelujah", provider: .appleMusic, limit: 1, recentIDs: ["d"])
        XCTAssertEqual(video.map(\.id), ["b"])
        XCTAssertEqual(cover.map(\.id), ["d"], "They played this one lately")
    }

    func testASongIsFoundByItsAlbumAndSuggestionsNeedEveryWord() async {
        let catalog = LocalCatalog()
        await catalog.ingest([song("time", "Time", "Pink Floyd", album: "The Dark Side of the Moon"), song("money", "Money", "Abba", album: "Arrival")])
        let album = await catalog.search("pink floyd moon", provider: .appleMusic, limit: 5, requireAllTerms: true)
        let half = await catalog.search("pink arrival", provider: .appleMusic, limit: 5, requireAllTerms: true)
        XCTAssertEqual(album.map(\.id), ["time"])
        XCTAssertEqual(half.map(\.id), [])
    }

    // MARK: - What Stays

    func testTheSongUsedLeastLatelyMakesRoom() async {
        let clock = TestClock()
        let catalog = LocalCatalog(capacity: 3, now: { clock.now() })
        for name in ["One", "Two", "Three"] {
            await catalog.ingest([song(name, name, "Artist")])
            clock.advance(by: 10)
        }
        _ = await find("One", "Artist", in: catalog)
        clock.advance(by: 10)
        await catalog.ingest([song("Four", "Four", "Artist")])
        for (name, stays) in [("One", true), ("Two", false), ("Three", true), ("Four", true)] {
            let found = await catalog.recording(id: name, provider: .appleMusic)
            XCTAssertEqual(found != nil, stays, name)
        }
    }

    func testSongsExpireInMemoryAndInTheFile() async throws {
        let clock = TestClock(), file = temporaryFile()
        let catalog = LocalCatalog(fileURL: file, ttl: 3600, flushDelay: .seconds(60), now: { clock.now() })
        let track = song("a", "Ephemeral Song", "Timekeeper")
        await catalog.ingest([track])
        await catalog.flush()
        clock.advance(by: 3599)
        let before = await find("Ephemeral Song", "Timekeeper", in: catalog)
        XCTAssertEqual(before, "a")

        clock.advance(by: 1)
        let after = await find("Ephemeral Song", "Timekeeper", in: catalog), byID = await catalog.recording(id: "a", provider: .appleMusic)
        let hits = await catalog.search("ephemeral timekeeper", provider: .appleMusic, limit: 5)
        let reloaded = await LocalCatalog(fileURL: file, ttl: 3600, now: { clock.now() }).liveEntryCount
        XCTAssertNil(after)
        XCTAssertNil(byID)
        XCTAssertTrue(hits.isEmpty)
        XCTAssertEqual(reloaded, 0)
        await catalog.flush()
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("Ephemeral"), "It's still in the file")

        await catalog.ingest([track])
        clock.advance(by: 1800)
        let renewed = await find("Ephemeral Song", "Timekeeper", in: catalog)
        XCTAssertEqual(renewed, "a")
    }

    // MARK: - The File

    /// People have this file on their phones, so its shape stays.
    func testTheFileStaysReadableAndABrokenOneIsStartedAgain() async throws {
        let clock = TestClock(), file = temporaryFile()
        func count(in text: String) async throws -> Int {
            try Data(text.utf8).write(to: file)
            return await LocalCatalog(fileURL: file, now: { clock.now() }).liveEntryCount
        }
        let saved = """
        {"schemaVersion":1,"savedAt":1750000000,"entries":[{"id":"a","uri":"music:song:a","title":"Song","artist":"Artist","album":"Album","durationSeconds":210,
        "provider":"apple_music","artworkURL":"https://is1-ssl.mzstatic.com/image/thumb/a/600x600bb.jpg","releaseYear":2022,"ingestedAt":1750000000,"lastAccessedAt":1750000000}]}
        """
        let readable = try await count(in: saved)
        XCTAssertEqual(readable, 1)
        let catalog = LocalCatalog(fileURL: file, now: { clock.now() })
        let track = await catalog.recording(id: "a", provider: .appleMusic)
        XCTAssertEqual(track, song("a", "Song", "Artist"))
        await catalog.ingest([song("a", "Song", "Artist")])
        await catalog.flush()
        XCTAssertEqual(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? NSDictionary,
                       try JSONSerialization.jsonObject(with: Data(saved.utf8)) as? NSDictionary)

        // Its dates count, too. Read wrongly, an old song would stay for years.
        clock.advance(by: 7 * 24 * 60 * 60)
        let old = try await count(in: saved)
        XCTAssertEqual(old, 0)

        let newer = try await count(in: saved.replacing("\"schemaVersion\":1", with: "\"schemaVersion\":999")), broken = try await count(in: "{not valid json")
        XCTAssertEqual(newer, 0)
        XCTAssertEqual(broken, 0)
    }

    func testManySongsAreWrittenOnceAndAServiceCanBeForgotten() async throws {
        let file = temporaryFile()
        let catalog = LocalCatalog(fileURL: file, flushDelay: .seconds(30))
        for i in 0..<10 { await catalog.ingest([song("\(i)", "Track \(i)", "Artist", provider: i < 4 ? .spotify : .appleMusic)]) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        await catalog.flush()
        let all = await LocalCatalog(fileURL: file).liveEntryCount
        XCTAssertEqual(all, 10)

        await catalog.forget(.spotify)
        let left = await LocalCatalog(fileURL: file).liveEntryCount
        XCTAssertEqual(left, 6)
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("spotify"))
    }

    func testResetReportsDiskFailureAndCanBeRetriedWithoutRemovingADirectory() async throws {
        let url = temporaryFile()
        let catalog = LocalCatalog(fileURL: url)
        await catalog.ingest([song("song", "Test", "Artist")])
        let manager = FileManager.default
        try manager.createDirectory(at: url, withIntermediateDirectories: false)
        let marker = url.appendingPathComponent("unrelated")
        try Data([42]).write(to: marker)
        do {
            try await catalog.reset()
            XCTFail("The index path is a directory. Reset must report the failure.")
        } catch is POSIXError {}
        XCTAssertEqual(try Data(contentsOf: marker), Data([42]))
        let count = await catalog.liveEntryCount
        XCTAssertEqual(count, 0)
        try manager.removeItem(at: url)
        try Data([1]).write(to: url)
        try await catalog.reset()
        XCTAssertFalse(manager.fileExists(atPath: url.path))
        try await catalog.reset()
    }

    func testNothingComesBackAfterAReset() async throws {
        let file = temporaryFile()
        let catalog = LocalCatalog(fileURL: file, flushDelay: .milliseconds(80))
        func isWritten() -> Bool { FileManager.default.fileExists(atPath: file.path) }

        // While a write is waiting, before there is a file.
        await catalog.ingest([song("a", "Stale Song", "Ghost")])
        try await catalog.reset()
        try await Task.sleep(for: .milliseconds(180))
        XCTAssertFalse(isWritten())
        let stale = await catalog.recording(id: "a", provider: .appleMusic)
        XCTAssertNil(stale)

        // While a write is waiting, with a file.
        await catalog.ingest([song("b", "Old Song", "Past")])
        await catalog.flush()
        XCTAssertTrue(isWritten())
        await catalog.ingest([song("c", "Pending Song", "Future")])
        try await catalog.reset()
        try await Task.sleep(for: .milliseconds(180))
        await catalog.flush()
        XCTAssertFalse(isWritten())

        // What comes after a reset is written, alone.
        await catalog.ingest([song("d", "Alpha", "Group A")])
        try await catalog.reset()
        await catalog.ingest([song("e", "Beta", "Group B")])
        try await Task.sleep(for: .milliseconds(180))
        let reloaded = LocalCatalog(fileURL: file)
        let alpha = await reloaded.recording(id: "d", provider: .appleMusic), beta = await reloaded.recording(id: "e", provider: .appleMusic)
        XCTAssertNil(alpha)
        XCTAssertEqual(beta?.title, "Beta")
    }

    func testNoSecretsSignedAddressesOrPrivateServersAreWrittenDown() async throws {
        let file = temporaryFile()
        let catalog = LocalCatalog(fileURL: file, flushDelay: .seconds(30))
        let pictures = [
            "http://i.scdn.co/image/abc", "file:///etc/passwd", "https://user:supersecret@i.scdn.co/img.jpg", "https://127.0.0.1:8765/cover.jpg",
            "https://192.168.1.42:8765/cover.jpg", "https://nas.local/cover.jpg", "https://[fe80::1]/cover.jpg", "https://cdn.example.com/art.jpg?token=secret123",
            "https://cdn.example.com/art.jpg?sig=deadbeef&expire=1999999999", "https://bucket.s3.amazonaws.com/art.jpg?X-Amz-Signature=s3secret",
            "https://cdn.example.com/art.jpg?a=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.c2lnbmF0dXJl", "https://cdn.example.com/art.jpg#token=fragment",
            "https://rr1---sn.googlevideo.com/videoplayback?id=123", "https://cdn.example.com/audio.m4a"
        ]
        let addresses = [
            "https://rr3---sn.googlevideo.com/videoplayback?expire=1750009999&sig=topsecret", "http://192.168.1.10:8765/stream/abc?x-mai-token=bridge-secret",
            "file:///var/mobile/song.m4a", "data:audio/mpeg;base64,AAAA", "https://bucket.s3.amazonaws.com/song.m4a?X-Amz-Signature=aws-secret",
            "ytm:track:a?token=opaque-secret"
        ]
        await catalog.ingest(pictures.enumerated().map { song("picture\($0)", "Song", "Artist", artwork: $1) }
                             + addresses.enumerated().map { song("address\($0)", "Song", "Artist", uri: $1) }
                             + [song("safe", "Song", "Artist")])
        await catalog.flush()

        for (index, address) in pictures.enumerated() {
            let kept = await catalog.recording(id: "picture\(index)", provider: .appleMusic)
            XCTAssertNotNil(kept, address)
            XCTAssertNil(kept?.artworkURL, address)
        }
        for (index, address) in addresses.enumerated() {
            let kept = await catalog.recording(id: "address\(index)", provider: .appleMusic)
            XCTAssertNil(kept, address)
        }
        let safe = await catalog.recording(id: "safe", provider: .appleMusic)
        XCTAssertNotNil(safe?.artworkURL)

        let written = try String(contentsOf: file, encoding: .utf8)
        for word in ["secret", "deadbeef", "eyJ", "fragment", "googlevideo", "videoplayback", "etc", "127.0.0.1", "192.168.1.", "nas.local", "fe80"] {
            XCTAssertFalse(written.contains(word), word)
        }
    }
}
