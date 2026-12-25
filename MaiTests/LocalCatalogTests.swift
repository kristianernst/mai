import Foundation
import XCTest
@testable import Mai

final class LocalCatalogTests: XCTestCase {
    private final class TestClock: @unchecked Sendable {
        private let lock = NSLock()
        private var current: Date

        init(_ initial: Date = Date(timeIntervalSince1970: 1_750_000_000)) {
            self.current = initial
        }

        func now() -> Date {
            lock.withLock { current }
        }

        func advance(by seconds: TimeInterval) {
            lock.withLock { current = current.addingTimeInterval(seconds) }
        }
    }

    private func makeTempFileURL(name: String = UUID().uuidString) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("mai-local-catalog-tests-\(name).json")
    }

    private func makeTrack(
        id: String,
        title: String,
        artist: String,
        album: String? = "Album",
        duration: Double? = 210,
        provider: MusicProviderKind = .youtubeMusic,
        uri: String? = nil,
        artworkURL: URL? = URL(string: "https://i.scdn.co/image/ab67616d0000b273abcdef123456"),
        releaseYear: Int? = 2022
    ) -> Track {
        let resolvedURI = uri ?? (provider == .spotify ? "spotify:track:\(id)" : "ytm:track:\(id)")
        return Track(
            id: id,
            uri: resolvedURI,
            title: title,
            artist: artist,
            album: album,
            durationSeconds: duration,
            provider: provider,
            artworkURL: artworkURL,
            releaseYear: releaseYear
        )
    }

    // MARK: - Memory-Only Mode

    func testMemoryOnlyCatalogSupportsLookupSearchFlushAndReset() async throws {
        let catalog = LocalCatalog(fileURL: nil, capacity: 50)
        let track = makeTrack(id: "mem-1", title: "Midnight City", artist: "M83", provider: .spotify)

        await catalog.ingest([track])
        await catalog.flush() // No-op for memory-only catalog

        let hit = await catalog.exactMatch(title: "Midnight City", artist: "M83", provider: .spotify)
        XCTAssertEqual(hit?.id, "mem-1")

        let searchHits = await catalog.search("midnight m83", provider: .spotify, limit: 5)
        XCTAssertEqual(searchHits.map(\.id), ["mem-1"])

        let flushCount = await catalog.diskFlushCount
        XCTAssertEqual(flushCount, 0)

        try await catalog.reset()
        let afterReset = await catalog.exactMatch(title: "Midnight City", artist: "M83", provider: .spotify)
        XCTAssertNil(afterReset)
        let afterResetCount = await catalog.liveEntryCount
        XCTAssertEqual(afterResetCount, 0)
    }

    // MARK: - High-Precision Exact Match: Accents, Punctuation, Benign Tags, Co-Artists

    func testExactMatchHandlesAccentsPunctuationAndBenignCatalogTags() async {
        let catalog = LocalCatalog(fileURL: nil, capacity: 100)
        let tracks: [Track] = [
            makeTrack(id: "accent-1", title: "Café del Mar", artist: "Beyoncé"),
            makeTrack(id: "accent-2", title: "Hoppípolla", artist: "Sigur Rós"),
            makeTrack(id: "accent-3", title: "Eple", artist: "Röyksopp"),
            makeTrack(id: "accent-4", title: "Lean On", artist: "MØ"),
            makeTrack(id: "accent-5", title: "Comme des enfants", artist: "Cœur de Pirate"),
            makeTrack(id: "punct-1", title: "Don’t Stop Me Now!", artist: "Queen"),
            makeTrack(id: "punct-2", title: "Mr. Brightside", artist: "The Killers"),
            makeTrack(id: "punct-3", title: "Losing My Religion", artist: "R.E.M."),
            makeTrack(id: "punct-4", title: "The Sound of Silence", artist: "Simon & Garfunkel"),
            makeTrack(id: "punct-5", title: "Dog Days Are Over", artist: "Florence + The Machine"),
            makeTrack(id: "punct-6", title: "Back in Black", artist: "AC/DC"),
            makeTrack(id: "punct-7", title: "(Don't Fear) The Reaper", artist: "Blue Öyster Cult"),
            makeTrack(id: "punct-8", title: "EARFQUAKE", artist: "Tyler, The Creator"),
            makeTrack(id: "punct-9", title: "See You Again", artist: "Tyler, The Creator, Kali Uchis"),
            makeTrack(id: "coartist-1", title: "Over Now", artist: "Calvin Harris, The Weeknd"),
            makeTrack(id: "benign-1", title: "Dreams - 2004 Remaster", artist: "Fleetwood Mac"),
            makeTrack(id: "benign-2", title: "Strobe (Original Mix)", artist: "deadmau5"),
            makeTrack(id: "benign-3", title: "Get Lucky (feat. Pharrell Williams)", artist: "Daft Punk"),
            makeTrack(id: "dup-video", title: "Instant Crush (Official Video)", artist: "Daft Punk"),
            makeTrack(id: "dup-clean", title: "Instant Crush", artist: "Daft Punk")
        ]
        await catalog.ingest(tracks)

        // Accents & special Latin transliterations
        let m1 = await catalog.exactMatch(title: "Cafe del Mar", artist: "Beyonce", provider: .youtubeMusic)
        XCTAssertEqual(m1?.id, "accent-1")
        let m2 = await catalog.exactMatch(title: "Hoppipolla", artist: "Sigur Ros", provider: .youtubeMusic)
        XCTAssertEqual(m2?.id, "accent-2")
        let m3 = await catalog.exactMatch(title: "Eple", artist: "Royksopp", provider: .youtubeMusic)
        XCTAssertEqual(m3?.id, "accent-3")
        let m4 = await catalog.exactMatch(title: "Lean On", artist: "Mo", provider: .youtubeMusic)
        XCTAssertEqual(m4?.id, "accent-4")
        let m5 = await catalog.exactMatch(title: "Comme des enfants", artist: "Coeur de Pirate", provider: .youtubeMusic)
        XCTAssertEqual(m5?.id, "accent-5")

        // Punctuation & leading "The"
        let p1 = await catalog.exactMatch(title: "Dont Stop Me Now", artist: "Queen", provider: .youtubeMusic)
        XCTAssertEqual(p1?.id, "punct-1")
        let p2 = await catalog.exactMatch(title: "Mr Brightside", artist: "Killers", provider: .youtubeMusic)
        XCTAssertEqual(p2?.id, "punct-2")
        let p3 = await catalog.exactMatch(title: "Losing My Religion", artist: "REM", provider: .youtubeMusic)
        XCTAssertEqual(p3?.id, "punct-3")
        let p4 = await catalog.exactMatch(title: "The Sound of Silence", artist: "Simon and Garfunkel", provider: .youtubeMusic)
        XCTAssertEqual(p4?.id, "punct-4")
        let p5 = await catalog.exactMatch(title: "Dog Days Are Over", artist: "Florence and The Machine", provider: .youtubeMusic)
        XCTAssertEqual(p5?.id, "punct-5")
        let p6 = await catalog.exactMatch(title: "Back in Black", artist: "AC DC", provider: .youtubeMusic)
        XCTAssertEqual(p6?.id, "punct-6")
        let p7 = await catalog.exactMatch(title: "Dont Fear The Reaper", artist: "Blue Oyster Cult", provider: .youtubeMusic)
        XCTAssertEqual(p7?.id, "punct-7")
        let p8 = await catalog.exactMatch(title: "EARFQUAKE", artist: "Tyler The Creator", provider: .youtubeMusic)
        XCTAssertEqual(p8?.id, "punct-8")
        let p9 = await catalog.exactMatch(title: "See You Again", artist: "Tyler The Creator", provider: .youtubeMusic)
        XCTAssertEqual(p9?.id, "punct-9")

        // Co-artist starting with "The ..." must not corrupt primary artist lookup
        let co1 = await catalog.exactMatch(title: "Over Now", artist: "Calvin Harris", provider: .youtubeMusic)
        XCTAssertEqual(co1?.id, "coartist-1")
        let coWrong = await catalog.exactMatch(title: "Over Now", artist: "Calvin Harris, Drake", provider: .youtubeMusic)
        XCTAssertNil(coWrong)

        // Benign packaging tags & featuring extraction
        let b1 = await catalog.exactMatch(title: "Dreams", artist: "Fleetwood Mac", provider: .youtubeMusic)
        XCTAssertEqual(b1?.id, "benign-1")
        let b2 = await catalog.exactMatch(title: "Strobe", artist: "deadmau5", provider: .youtubeMusic)
        XCTAssertEqual(b2?.id, "benign-2")
        let b3 = await catalog.exactMatch(title: "Get Lucky", artist: "Daft Punk", provider: .youtubeMusic)
        XCTAssertEqual(b3?.id, "benign-3")
        let b3WithFeat = await catalog.exactMatch(title: "Get Lucky", artist: "Daft Punk feat. Pharrell Williams", provider: .youtubeMusic)
        XCTAssertEqual(b3WithFeat?.id, "benign-3")

        // Prefer clean studio track over "(Official Video)"
        let cleanPreferred = await catalog.exactMatch(title: "Instant Crush", artist: "Daft Punk", provider: .youtubeMusic)
        XCTAssertEqual(cleanPreferred?.id, "dup-clean")

        // High precision guards: empty inputs & partial artist names never match
        let emptyTitle = await catalog.exactMatch(title: "   ", artist: "Daft Punk", provider: .youtubeMusic)
        let emptyArtist = await catalog.exactMatch(title: "Instant Crush", artist: "", provider: .youtubeMusic)
        let partialArtist = await catalog.exactMatch(title: "Instant Crush", artist: "Daft", provider: .youtubeMusic)
        let wrongArtist = await catalog.exactMatch(title: "Dreams", artist: "The Cranberries", provider: .youtubeMusic)
        XCTAssertNil(emptyTitle)
        XCTAssertNil(emptyArtist)
        XCTAssertNil(partialArtist)
        XCTAssertNil(wrongArtist)
    }

    // MARK: - Meaningful Edition Qualifiers (Live, Remix, Acoustic, Instrumental, etc.)

    func testExactMatchRespectsMeaningfulEditionQualifiersAndAvoidsFalseMatches() async {
        let catalog = LocalCatalog(fileURL: nil, capacity: 100)
        await catalog.ingest([
            makeTrack(id: "hc-live", title: "Hotel California (Live)", artist: "Eagles"),
            makeTrack(id: "hc-wembley", title: "Hotel California (Live at Wembley)", artist: "Eagles"),
            makeTrack(id: "bl-chromatics", title: "Blinding Lights (Chromatics Remix)", artist: "The Weeknd"),
            makeTrack(id: "bl-major", title: "Blinding Lights (Major Lazer Remix)", artist: "The Weeknd"),
            makeTrack(id: "tom-acoustic", title: "Take On Me (Acoustic Version)", artist: "a-ha"),
            makeTrack(id: "tom-unplugged", title: "Take On Me (MTV Unplugged)", artist: "a-ha"),
            makeTrack(id: "inst-1", title: "Time (Instrumental)", artist: "Hans Zimmer"),
            makeTrack(id: "slowed-1", title: "After Dark (Slowed + Reverb)", artist: "Mr. Kitty"),
            makeTrack(id: "sped-1", title: "Cupid (Sped Up)", artist: "FIFTY FIFTY"),
            makeTrack(id: "radio-1", title: "Sandstorm (Radio Edit)", artist: "Darude"),
            makeTrack(id: "live-start", title: "Live Forever", artist: "Oasis")
        ])

        // Studio query MUST NOT match Live, Remix, Acoustic, Instrumental, Slowed, Sped Up, Radio Edit
        let hcStudioMiss = await catalog.exactMatch(title: "Hotel California", artist: "Eagles", provider: .youtubeMusic)
        XCTAssertNil(hcStudioMiss)
        let blStudioMiss = await catalog.exactMatch(title: "Blinding Lights", artist: "The Weeknd", provider: .youtubeMusic)
        XCTAssertNil(blStudioMiss)
        let tomStudioMiss = await catalog.exactMatch(title: "Take On Me", artist: "a-ha", provider: .youtubeMusic)
        XCTAssertNil(tomStudioMiss)
        let instStudioMiss = await catalog.exactMatch(title: "Time", artist: "Hans Zimmer", provider: .youtubeMusic)
        XCTAssertNil(instStudioMiss)
        let slowedStudioMiss = await catalog.exactMatch(title: "After Dark", artist: "Mr. Kitty", provider: .youtubeMusic)
        XCTAssertNil(slowedStudioMiss)
        let spedStudioMiss = await catalog.exactMatch(title: "Cupid", artist: "FIFTY FIFTY", provider: .youtubeMusic)
        XCTAssertNil(spedStudioMiss)
        let radioStudioMiss = await catalog.exactMatch(title: "Sandstorm", artist: "Darude", provider: .youtubeMusic)
        XCTAssertNil(radioStudioMiss)

        // Matching Live variants across parentheses, dashes, and bare phrasing
        let hcDash = await catalog.exactMatch(title: "Hotel California - Live", artist: "Eagles", provider: .youtubeMusic)
        XCTAssertEqual(hcDash?.id, "hc-live")
        let hcBare = await catalog.exactMatch(title: "Hotel California Live", artist: "Eagles", provider: .youtubeMusic)
        XCTAssertEqual(hcBare?.id, "hc-live")
        let hcVenue = await catalog.exactMatch(title: "Hotel California - Live at Wembley", artist: "Eagles", provider: .youtubeMusic)
        XCTAssertEqual(hcVenue?.id, "hc-wembley")
        let hcWrongVenue = await catalog.exactMatch(title: "Hotel California (Live in Tokyo)", artist: "Eagles", provider: .youtubeMusic)
        XCTAssertNil(hcWrongVenue)

        // Specific remix disambiguation
        let blChromDash = await catalog.exactMatch(title: "Blinding Lights - Chromatics Remix", artist: "The Weeknd", provider: .youtubeMusic)
        XCTAssertEqual(blChromDash?.id, "bl-chromatics")
        let blChromBare = await catalog.exactMatch(title: "Blinding Lights Chromatics Remix", artist: "The Weeknd", provider: .youtubeMusic)
        XCTAssertEqual(blChromBare?.id, "bl-chromatics")
        let blMajor = await catalog.exactMatch(title: "Blinding Lights [Major Lazer Remix]", artist: "Weeknd", provider: .youtubeMusic)
        XCTAssertEqual(blMajor?.id, "bl-major")
        let blGenericRemixMiss = await catalog.exactMatch(title: "Blinding Lights (Remix)", artist: "The Weeknd", provider: .youtubeMusic)
        XCTAssertNil(blGenericRemixMiss)

        // Acoustic vs Unplugged, Slowed+Reverb equivalence, opening-word "Live Forever"
        let tomAc = await catalog.exactMatch(title: "Take On Me - Acoustic", artist: "a-ha", provider: .youtubeMusic)
        XCTAssertEqual(tomAc?.id, "tom-acoustic")
        let tomUnp = await catalog.exactMatch(title: "Take On Me - MTV Unplugged", artist: "a-ha", provider: .youtubeMusic)
        XCTAssertEqual(tomUnp?.id, "tom-unplugged")
        let slowedEq = await catalog.exactMatch(title: "After Dark - Slowed & Reverb", artist: "Mr Kitty", provider: .youtubeMusic)
        XCTAssertEqual(slowedEq?.id, "slowed-1")
        let liveForever = await catalog.exactMatch(title: "Live Forever", artist: "Oasis", provider: .youtubeMusic)
        XCTAssertEqual(liveForever?.id, "live-start")

        // Now ingest studio "Hotel California" and confirm studio matches studio without colliding with live
        await catalog.ingest([makeTrack(id: "hc-studio", title: "Hotel California", artist: "Eagles")])
        let hcStudioHit = await catalog.exactMatch(title: "Hotel California", artist: "Eagles", provider: .youtubeMusic)
        XCTAssertEqual(hcStudioHit?.id, "hc-studio")
        let hcLiveStill = await catalog.exactMatch(title: "Hotel California (Live)", artist: "Eagles", provider: .youtubeMusic)
        XCTAssertEqual(hcLiveStill?.id, "hc-live")
    }

    // MARK: - Provider Isolation & Duplicate IDs Across Providers

    func testDuplicateIDsAcrossProvidersDoNotCollideAndUpdatesCleanStaleIndices() async {
        let catalog = LocalCatalog(fileURL: nil, capacity: 100)
        let sharedID = "shared-track-42"

        let spotifyTrack = makeTrack(
            id: sharedID,
            title: "Starboy",
            artist: "The Weeknd",
            provider: .spotify
        )
        let ytmTrack = makeTrack(
            id: sharedID,
            title: "Nights",
            artist: "Frank Ocean",
            provider: .youtubeMusic
        )

        await catalog.ingest([spotifyTrack, ytmTrack])

        let count = await catalog.liveEntryCount
        XCTAssertEqual(count, 2)

        let spHit = await catalog.exactMatch(title: "Starboy", artist: "The Weeknd", provider: .spotify)
        XCTAssertEqual(spHit?.id, sharedID)
        XCTAssertEqual(spHit?.provider, .spotify)

        let ytmHit = await catalog.exactMatch(title: "Nights", artist: "Frank Ocean", provider: .youtubeMusic)
        XCTAssertEqual(ytmHit?.id, sharedID)
        XCTAssertEqual(ytmHit?.provider, .youtubeMusic)

        // Strict cross-provider isolation
        let crossMiss1 = await catalog.exactMatch(title: "Starboy", artist: "The Weeknd", provider: .youtubeMusic)
        let crossMiss2 = await catalog.exactMatch(title: "Nights", artist: "Frank Ocean", provider: .spotify)
        XCTAssertNil(crossMiss1)
        XCTAssertNil(crossMiss2)

        let spSearch = await catalog.search("nights frank ocean", provider: .spotify, limit: 5)
        XCTAssertTrue(spSearch.isEmpty)

        // Updating an existing (provider, id) replaces old index postings cleanly
        let updatedYTM = makeTrack(
            id: sharedID,
            title: "Pink + White",
            artist: "Frank Ocean",
            provider: .youtubeMusic
        )
        await catalog.ingest([updatedYTM])

        let staleHit = await catalog.exactMatch(title: "Nights", artist: "Frank Ocean", provider: .youtubeMusic)
        XCTAssertNil(staleHit)
        let freshHit = await catalog.exactMatch(title: "Pink + White", artist: "Frank Ocean", provider: .youtubeMusic)
        XCTAssertEqual(freshHit?.id, sharedID)
        let spUntouched = await catalog.exactMatch(title: "Starboy", artist: "The Weeknd", provider: .spotify)
        XCTAssertEqual(spUntouched?.id, sharedID)
    }

    // MARK: - Search Ranking, Prefix, Edition Preference & Edge Cases

    func testSearchRankingHandlesPrefixesAccentsEditionsAndLimits() async {
        let catalog = LocalCatalog(fileURL: nil, capacity: 100)
        await catalog.ingest([
            makeTrack(id: "s-live", title: "Hotel California (Live)", artist: "Eagles", album: "Hell Freezes Over"),
            makeTrack(id: "s-studio", title: "Hotel California", artist: "Eagles", album: "Hotel California"),
            makeTrack(id: "s-remix", title: "Hotel California (Club Remix)", artist: "Eagles", album: "Remixes"),
            makeTrack(id: "s-accent", title: "Café del Mar", artist: "Beyoncé", album: "Renaissance"),
            makeTrack(id: "s-other", title: "Midnight City", artist: "M83", album: "Hurry Up, We're Dreaming")
        ])

        // Without edition qualifier, studio version ranks first
        let generalHits = await catalog.search("hotel california", provider: .youtubeMusic, limit: 3)
        XCTAssertEqual(generalHits.first?.id, "s-studio")
        XCTAssertEqual(generalHits.count, 3)

        // With explicit "live" query, live edition ranks first
        let liveHits = await catalog.search("hotel california live", provider: .youtubeMusic, limit: 3)
        XCTAssertEqual(liveHits.first?.id, "s-live")

        // Prefix + accent folding
        let prefixHits = await catalog.search("midn m83", provider: .youtubeMusic, limit: 5)
        XCTAssertEqual(prefixHits.first?.id, "s-other")

        let accentHits = await catalog.search("cafe beyon", provider: .youtubeMusic, limit: 5)
        XCTAssertEqual(accentHits.first?.id, "s-accent")

        // Edge cases
        let zeroLimit = await catalog.search("hotel", provider: .youtubeMusic, limit: 0)
        let emptyQuery = await catalog.search("   !!!   ", provider: .youtubeMusic, limit: 5)
        XCTAssertTrue(zeroLimit.isEmpty)
        XCTAssertTrue(emptyQuery.isEmpty)
    }

    // MARK: - Capacity Bound & LRU Eviction

    func testCapacityBoundAndLRUEvictionPreservesRecentlyMatchedTracks() async {
        let clock = TestClock()
        let catalog = LocalCatalog(
            fileURL: nil,
            capacity: 3,
            ttl: 3600,
            now: { clock.now() }
        )

        await catalog.ingest([makeTrack(id: "t1", title: "Song One", artist: "Artist A")])
        clock.advance(by: 10)
        await catalog.ingest([makeTrack(id: "t2", title: "Song Two", artist: "Artist B")])
        clock.advance(by: 10)
        await catalog.ingest([makeTrack(id: "t3", title: "Song Three", artist: "Artist C")])

        // Touch t1 via exactMatch so t2 becomes least-recently-used
        clock.advance(by: 10)
        let touched = await catalog.exactMatch(title: "Song One", artist: "Artist A", provider: .youtubeMusic)
        XCTAssertEqual(touched?.id, "t1")

        // Ingest t4 -> should evict t2, preserving t1, t3, t4
        clock.advance(by: 10)
        await catalog.ingest([makeTrack(id: "t4", title: "Song Four", artist: "Artist D")])

        let liveCount = await catalog.liveEntryCount
        XCTAssertEqual(liveCount, 3)

        let hit1 = await catalog.exactMatch(title: "Song One", artist: "Artist A", provider: .youtubeMusic)
        let hit2 = await catalog.exactMatch(title: "Song Two", artist: "Artist B", provider: .youtubeMusic)
        let hit3 = await catalog.exactMatch(title: "Song Three", artist: "Artist C", provider: .youtubeMusic)
        let hit4 = await catalog.exactMatch(title: "Song Four", artist: "Artist D", provider: .youtubeMusic)
        XCTAssertNotNil(hit1)
        XCTAssertNil(hit2)
        XCTAssertNotNil(hit3)
        XCTAssertNotNil(hit4)

        // Zero capacity stores nothing
        let zeroCatalog = LocalCatalog(fileURL: nil, capacity: 0)
        await zeroCatalog.ingest([makeTrack(id: "z1", title: "Never Stored", artist: "Nobody")])
        let zeroCount = await zeroCatalog.liveEntryCount
        XCTAssertEqual(zeroCount, 0)
    }

    // MARK: - TTL Expiration & Renewal

    func testTTLExpirationDropsStaleEntriesInMemoryAndOnReload() async {
        let clock = TestClock()
        let fileURL = makeTempFileURL(name: "ttl-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let catalog = LocalCatalog(
            fileURL: fileURL,
            capacity: 100,
            ttl: 3600,
            flushDebounceInterval: .seconds(60),
            now: { clock.now() }
        )

        let track = makeTrack(id: "ttl-1", title: "Ephemeral Song", artist: "Timekeeper")
        await catalog.ingest([track])
        await catalog.flush()

        clock.advance(by: 3599)
        let beforeExpiry = await catalog.exactMatch(title: "Ephemeral Song", artist: "Timekeeper", provider: .youtubeMusic)
        XCTAssertEqual(beforeExpiry?.id, "ttl-1")

        clock.advance(by: 1)
        let afterExpiry = await catalog.exactMatch(title: "Ephemeral Song", artist: "Timekeeper", provider: .youtubeMusic)
        XCTAssertNil(afterExpiry)
        let searchAfterExpiry = await catalog.search("ephemeral timekeeper", provider: .youtubeMusic, limit: 5)
        XCTAssertTrue(searchAfterExpiry.isEmpty)

        // Reloading the persisted file at expired timestamp drops expired rows on load
        let reloadedExpired = LocalCatalog(
            fileURL: fileURL,
            capacity: 100,
            ttl: 3600,
            now: { clock.now() }
        )
        let reloadedCount = await reloadedExpired.liveEntryCount
        XCTAssertEqual(reloadedCount, 0)

        // Re-ingesting renews TTL
        clock.advance(by: 100)
        await catalog.ingest([track])
        clock.advance(by: 1800)
        let renewed = await catalog.exactMatch(title: "Ephemeral Song", artist: "Timekeeper", provider: .youtubeMusic)
        XCTAssertEqual(renewed?.id, "ttl-1")
    }

    // MARK: - Persistence, Versioned Envelope, Batched Writes & Corruption Recovery

    func testVersionedPersistenceBatchesWritesFlushesAndRecoversFromCorruption() async throws {
        let fileURL = makeTempFileURL(name: "persist-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let catalog = LocalCatalog(
            fileURL: fileURL,
            capacity: 100,
            ttl: LocalCatalog.defaultTTL,
            flushDebounceInterval: .seconds(30)
        )

        // Rapid consecutive ingests must coalesce rather than flushing synchronously each time
        for i in 0..<10 {
            await catalog.ingest([makeTrack(id: "batch-\(i)", title: "Track \(i)", artist: "Batch Artist")])
        }
        let writesBeforeFlush = await catalog.diskFlushCount
        XCTAssertEqual(writesBeforeFlush, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        // Explicit flush writes a single versioned file
        await catalog.flush()
        let writesAfterFlush = await catalog.diskFlushCount
        XCTAssertEqual(writesAfterFlush, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))

        // Verify schemaVersion in persisted JSON
        let rawData = try Data(contentsOf: fileURL)
        let jsonObject = try JSONSerialization.jsonObject(with: rawData) as? [String: Any]
        XCTAssertEqual(jsonObject?["schemaVersion"] as? Int, LocalCatalog.schemaVersion)
        let persistedEntries = jsonObject?["entries"] as? [[String: Any]]
        XCTAssertEqual(persistedEntries?.count, 10)

        // Reload into a fresh instance
        let reloaded = LocalCatalog(fileURL: fileURL, capacity: 100)
        let hit = await reloaded.exactMatch(title: "Track 7", artist: "Batch Artist", provider: .youtubeMusic)
        XCTAssertEqual(hit?.id, "batch-7")

        // Unsupported schema version loads cleanly as empty
        let wrongVersionJSON = #"{"schemaVersion":999,"savedAt":1750000000,"entries":[]}"#
        try Data(wrongVersionJSON.utf8).write(to: fileURL, options: [.atomic])
        let wrongVersionCatalog = LocalCatalog(fileURL: fileURL, capacity: 100)
        let wrongVersionCount = await wrongVersionCatalog.liveEntryCount
        XCTAssertEqual(wrongVersionCount, 0)

        // Corrupted JSON loads cleanly as empty
        try Data("{not valid json".utf8).write(to: fileURL, options: [.atomic])
        let corruptCatalog = LocalCatalog(fileURL: fileURL, capacity: 100)
        let corruptCount = await corruptCatalog.liveEntryCount
        XCTAssertEqual(corruptCount, 0)
    }

    // MARK: - Safe Reset During Pending Batched Writes

    func testResetReportsDiskFailureAndCanBeRetriedWithoutRemovingADirectory() async throws {
        let url = makeTempFileURL()
        let catalog = LocalCatalog(fileURL: url)
        await catalog.ingest([makeTrack(id: "song", title: "Test", artist: "Artist")])
        let manager = FileManager.default
        try manager.createDirectory(at: url, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: url) }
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

    func testResetSafelyCancelsPendingBatchedWriteAndPreventsResurrection() async throws {
        let fileURL = makeTempFileURL(name: "reset-race-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let catalog = LocalCatalog(
            fileURL: fileURL,
            capacity: 100,
            ttl: LocalCatalog.defaultTTL,
            flushDebounceInterval: .milliseconds(80)
        )

        // Case 1: Reset while a debounced write is pending (file does not yet exist)
        await catalog.ingest([makeTrack(id: "stale-1", title: "Stale Song", artist: "Ghost")])
        try await catalog.reset()

        // Sleep past debounce window; stale batched write must NEVER fire
        try await Task.sleep(for: .milliseconds(180))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
        let staleAfterWait = await catalog.exactMatch(title: "Stale Song", artist: "Ghost", provider: .youtubeMusic)
        XCTAssertNil(staleAfterWait)

        // Case 2: Flush -> ingest more -> reset -> wait past debounce -> file stays removed
        await catalog.ingest([makeTrack(id: "persisted-1", title: "Old Song", artist: "Past")])
        await catalog.flush()
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))

        await catalog.ingest([makeTrack(id: "pending-2", title: "Pending Song", artist: "Future")])
        try await catalog.reset()
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        try await Task.sleep(for: .milliseconds(180))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        // Calling flush() after reset with no new ingests must not recreate the file
        await catalog.flush()
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        // Case 3: Ingest A -> reset -> immediately ingest B -> only B persists after debounce
        await catalog.ingest([makeTrack(id: "only-a", title: "Alpha", artist: "Group A")])
        try await catalog.reset()
        await catalog.ingest([makeTrack(id: "only-b", title: "Beta", artist: "Group B")])

        try await Task.sleep(for: .milliseconds(180))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))

        let reloaded = LocalCatalog(fileURL: fileURL, capacity: 100)
        let alphaHit = await reloaded.exactMatch(title: "Alpha", artist: "Group A", provider: .youtubeMusic)
        let betaHit = await reloaded.exactMatch(title: "Beta", artist: "Group B", provider: .youtubeMusic)
        XCTAssertNil(alphaHit)
        XCTAssertEqual(betaHit?.id, "only-b")
    }

    // MARK: - Reject Sensitive URLs & Signed Media Data

    func testRejectsSensitiveURLsSignedMediaDataAndUnsafePersistencePaths() async throws {
        let fileURL = makeTempFileURL(name: "sanitize-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let catalog = LocalCatalog(
            fileURL: fileURL,
            capacity: 100,
            ttl: LocalCatalog.defaultTTL,
            flushDebounceInterval: .seconds(30)
        )

        // Tracks with sensitive/signed artwork URLs: metadata kept, artworkURL stripped to nil
        let sensitiveArtworkTracks: [Track] = [
            makeTrack(id: "art-http", title: "Plain HTTP", artist: "SecTest", artworkURL: URL(string: "http://i.scdn.co/image/abc")),
            makeTrack(id: "art-file", title: "File Scheme", artist: "SecTest", artworkURL: URL(string: "file:///etc/passwd")),
            makeTrack(id: "art-cred", title: "Embedded Creds", artist: "SecTest", artworkURL: URL(string: "https://user:supersecret@i.scdn.co/img.jpg")),
            makeTrack(id: "art-local", title: "Loopback Host", artist: "SecTest", artworkURL: URL(string: "https://127.0.0.1:8765/cover.jpg")),
            makeTrack(id: "art-lan", title: "Private LAN", artist: "SecTest", artworkURL: URL(string: "https://192.168.1.42:8765/cover.jpg")),
            makeTrack(id: "art-token", title: "Query Token", artist: "SecTest", artworkURL: URL(string: "https://cdn.example.com/art.jpg?token=secret123")),
            makeTrack(id: "art-signed", title: "Signed CDN", artist: "SecTest", artworkURL: URL(string: "https://cdn.example.com/art.jpg?sig=deadbeef&expire=1999999999")),
            makeTrack(id: "art-s3", title: "Presigned S3", artist: "SecTest", artworkURL: URL(string: "https://bucket.s3.amazonaws.com/art.jpg?X-Amz-Signature=s3secret")),
            makeTrack(id: "art-media-cdn", title: "Media CDN", artist: "SecTest", artworkURL: URL(string: "https://rr1---sn.googlevideo.com/videoplayback?id=123")),
            makeTrack(id: "art-m4a", title: "Media Ext", artist: "SecTest", artworkURL: URL(string: "https://cdn.example.com/audio.m4a")),
            makeTrack(id: "art-valid", title: "Safe Cover", artist: "SecTest", artworkURL: URL(string: "https://lh3.googleusercontent.com/safe-cover=w544-h544-l90-rj"))
        ]

        // Tracks with signed media / sensitive URIs: rejected completely
        let signedMediaURITracks: [Track] = [
            makeTrack(
                id: "uri-ytm-signed",
                title: "Signed Stream",
                artist: "BadURI",
                uri: "https://rr3---sn.googlevideo.com/videoplayback?expire=1750009999&sig=topsecret"
            ),
            makeTrack(
                id: "uri-bridge",
                title: "Bridge Stream",
                artist: "BadURI",
                uri: "http://192.168.1.10:8765/stream/abc?x-mai-token=bridge-secret"
            ),
            makeTrack(
                id: "uri-file",
                title: "Local Audio File",
                artist: "BadURI",
                uri: "file:///var/mobile/song.m4a"
            ),
            makeTrack(
                id: "uri-data",
                title: "Data URI",
                artist: "BadURI",
                uri: "data:audio/mpeg;base64,AAAA"
            ),
            makeTrack(
                id: "uri-s3",
                title: "Signed S3 Audio",
                artist: "BadURI",
                uri: "https://bucket.s3.amazonaws.com/song.m4a?X-Amz-Signature=aws-secret"
            )
        ]

        await catalog.ingest(sensitiveArtworkTracks + signedMediaURITracks)
        await catalog.flush()

        for track in sensitiveArtworkTracks where track.id != "art-valid" {
            let matched = await catalog.exactMatch(title: track.title, artist: track.artist, provider: .youtubeMusic)
            XCTAssertNotNil(matched, "Valid metadata for \(track.id) should still be stored")
            XCTAssertNil(matched?.artworkURL, "Sensitive artworkURL for \(track.id) must be stripped")
        }

        let validCover = await catalog.exactMatch(title: "Safe Cover", artist: "SecTest", provider: .youtubeMusic)
        XCTAssertEqual(validCover?.artworkURL?.absoluteString, "https://lh3.googleusercontent.com/safe-cover=w544-h544-l90-rj")

        for track in signedMediaURITracks {
            let matched = await catalog.exactMatch(title: track.title, artist: track.artist, provider: .youtubeMusic)
            XCTAssertNil(matched, "Signed media URI track \(track.id) must be rejected")
        }

        // Verify persisted JSON text contains zero sensitive tokens/URLs
        let persistedText = try String(contentsOf: fileURL, encoding: .utf8)
        for forbidden in ["supersecret", "secret123", "deadbeef", "s3secret", "topsecret", "bridge-secret", "aws-secret", "googlevideo", "videoplayback", "file:///etc/passwd", "127.0.0.1", "192.168.1."] {
            XCTAssertFalse(persistedText.contains(forbidden), "Persisted index must never contain \(forbidden)")
        }

        // Unsafe persistence fileURLs fall back safely to memory-only without touching disk
        let remoteFileCatalog = LocalCatalog(fileURL: URL(string: "https://example.com/catalog.json"), capacity: 10)
        await remoteFileCatalog.ingest([makeTrack(id: "u1", title: "Safe", artist: "MemoryOnly")])
        await remoteFileCatalog.flush()
        let remoteFlushes = await remoteFileCatalog.diskFlushCount
        XCTAssertEqual(remoteFlushes, 0)

        let systemPathCatalog = LocalCatalog(fileURL: URL(fileURLWithPath: "/etc/mai_catalog_should_not_write.json"), capacity: 10)
        await systemPathCatalog.ingest([makeTrack(id: "u2", title: "Safe", artist: "MemoryOnly")])
        await systemPathCatalog.flush()
        let systemFlushes = await systemPathCatalog.diskFlushCount
        XCTAssertEqual(systemFlushes, 0)

        let traversalCatalog = LocalCatalog(fileURL: URL(fileURLWithPath: "/tmp/../etc/mai_traversal.json"), capacity: 10)
        await traversalCatalog.ingest([makeTrack(id: "u3", title: "Safe", artist: "MemoryOnly")])
        await traversalCatalog.flush()
        let traversalFlushes = await traversalCatalog.diskFlushCount
        XCTAssertEqual(traversalFlushes, 0)
    }

    // MARK: - Reproducible 1,500-Track Latency & Footprint Benchmark

    func testBenchmark1500TrackLatencyAndFootprint() async throws {
        let trackCount = 1500
        let fileURL = makeTempFileURL(name: "benchmark-1500-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let artists = [
            "Daft Punk", "The Weeknd", "Beyoncé", "Sigur Rós", "Röyksopp",
            "Fleetwood Mac", "Radiohead", "Tame Impala", "Khruangbin", "Bonobo",
            "Frank Ocean", "Fred again..", "Four Tet", "Caribou", "Jamie xx",
            "Bicep", "RÜFÜS DU SOL", "Parcels", "Glass Beams", "Nujabes",
            "Tyler, The Creator", "Simon & Garfunkel", "Florence + The Machine", "R.E.M.", "M83"
        ]
        let adjectives = [
            "Midnight", "Golden", "Electric", "Velvet", "Solar",
            "Glass", "Amber", "Neon", "Quiet", "Cosmic",
            "Café", "Nocturne", "Emerald", "Drift", "Crystal",
            "Horizon", "Mirage", "Analog", "Lunar", "Coastal"
        ]
        let nouns = [
            "City", "Pulse", "Dreams", "Echoes", "Waves",
            "Signals", "Garden", "Rain", "Lights", "Voyage",
            "Memory", "Avenue", "Skyline", "Rhythm", "Breeze"
        ]
        let suffixes = [
            "", "", "", "", "", "", "", // 70% studio
            " (Live)", " (Chromatics Remix)", " (Acoustic)"
        ]

        // Deterministic 1,500-track corpus (no randomness)
        var corpus: [Track] = []
        corpus.reserveCapacity(trackCount)
        for idx in 0..<trackCount {
            let artist = artists[idx % artists.count]
            let adj = adjectives[(idx / artists.count) % adjectives.count]
            let noun = nouns[(idx / (artists.count * 2) + idx) % nouns.count]
            let suffix = suffixes[idx % suffixes.count]
            let title = "\(adj) \(noun) \(idx)\(suffix)"
            let provider: MusicProviderKind = (idx % 3 == 0) ? .spotify : .youtubeMusic
            corpus.append(
                Track(
                    id: String(format: "bench-%04d", idx),
                    uri: provider == .spotify ? String(format: "spotify:track:bench-%04d", idx) : String(format: "ytm:track:bench-%04d", idx),
                    title: title,
                    artist: artist,
                    album: "Session Volume \((idx % 40) + 1)",
                    durationSeconds: Double(160 + (idx % 180)),
                    provider: provider,
                    artworkURL: URL(string: "https://i.scdn.co/image/ab67616d0000b273\(String(format: "%012d", idx))"),
                    releaseYear: 2005 + (idx % 22)
                )
            )
        }

        let clock = ContinuousClock()
        let catalog = LocalCatalog(fileURL: fileURL, capacity: trackCount)

        let ingestDuration = await clock.measure {
            await catalog.ingest(corpus)
        }
        let liveCount = await catalog.liveEntryCount
        XCTAssertEqual(liveCount, trackCount)

        let flushDuration = await clock.measure {
            await catalog.flush()
        }
        let persistedBytes = (try FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int) ?? 0
        XCTAssertGreaterThan(persistedBytes, 0)

        let reloaded = LocalCatalog(fileURL: fileURL, capacity: trackCount)
        let reloadDuration = await clock.measure {
            await reloaded.prepare()
        }
        let reloadedCount = await reloaded.liveEntryCount
        XCTAssertEqual(reloadedCount, trackCount)

        // 200 deterministic exactMatch queries (hits across accents/editions + negative misses)
        var exactLatenciesMs: [Double] = []
        exactLatenciesMs.reserveCapacity(200)
        var exactHits = 0
        for i in 0..<200 {
            let sample = corpus[(i * 7) % corpus.count]
            let queryTitle = (i % 5 == 0) ? sample.title.replacingOccurrences(of: "Café", with: "Cafe") : sample.title
            let queryArtist = (i % 4 == 0) ? sample.artist.replacingOccurrences(of: "é", with: "e") : sample.artist
            var matched: Track?
            let elapsed = await clock.measure {
                matched = await reloaded.exactMatch(title: queryTitle, artist: queryArtist, provider: sample.provider)
            }
            exactLatenciesMs.append(Self.milliseconds(elapsed))
            if matched?.id == sample.id {
                exactHits += 1
            }
        }
        XCTAssertEqual(exactHits, 200)

        // 200 deterministic search queries (multi-token, prefix, accented)
        var searchLatenciesMs: [Double] = []
        searchLatenciesMs.reserveCapacity(200)
        var nonEmptySearches = 0
        for i in 0..<200 {
            let sample = corpus[(i * 11) % corpus.count]
            let query: String
            switch i % 4 {
            case 0:
                query = "\(sample.title) \(sample.artist)"
            case 1:
                query = String(sample.artist.prefix(5))
            case 2:
                query = "\(adjectives[i % adjectives.count]) \(nouns[i % nouns.count])"
            default:
                query = "\(sample.artist) \(nouns[i % nouns.count])"
            }
            var hits: [Track] = []
            let elapsed = await clock.measure {
                hits = await reloaded.search(query, provider: sample.provider, limit: 10)
            }
            searchLatenciesMs.append(Self.milliseconds(elapsed))
            if !hits.isEmpty {
                nonEmptySearches += 1
            }
        }
        XCTAssertGreaterThan(nonEmptySearches, 150)

        let exactStats = Self.summarize(exactLatenciesMs)
        let searchStats = Self.summarize(searchLatenciesMs)
        let bytesPerTrack = Double(persistedBytes) / Double(trackCount)

        // Log numeric benchmark summary (intentionally no absolute timing assertions)
        print(
            """
            [LocalCatalog Benchmark | N=\(trackCount)]
              ingest: \(String(format: "%.2f", Self.milliseconds(ingestDuration))) ms
              flush:  \(String(format: "%.2f", Self.milliseconds(flushDuration))) ms
              reload: \(String(format: "%.2f", Self.milliseconds(reloadDuration))) ms
              disk footprint: \(persistedBytes) bytes (\(String(format: "%.1f", Double(persistedBytes) / 1024.0)) KB, \(String(format: "%.1f", bytesPerTrack)) B/track)
              exactMatch (200 queries): min=\(String(format: "%.4f", exactStats.min))ms p50=\(String(format: "%.4f", exactStats.p50))ms p95=\(String(format: "%.4f", exactStats.p95))ms max=\(String(format: "%.4f", exactStats.max))ms mean=\(String(format: "%.4f", exactStats.mean))ms
              search     (200 queries): min=\(String(format: "%.4f", searchStats.min))ms p50=\(String(format: "%.4f", searchStats.p50))ms p95=\(String(format: "%.4f", searchStats.p95))ms max=\(String(format: "%.4f", searchStats.max))ms mean=\(String(format: "%.4f", searchStats.mean))ms
            """
        )
    }

    // MARK: - Benchmark Helpers

    private static func milliseconds(_ duration: Duration) -> Double {
        let comps = duration.components
        return Double(comps.seconds) * 1000.0 + Double(comps.attoseconds) / 1e15
    }

    private static func summarize(_ values: [Double]) -> (min: Double, p50: Double, p95: Double, max: Double, mean: Double) {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return (0, 0, 0, 0, 0) }
        let sum = sorted.reduce(0, +)
        let p50 = sorted[Int(Double(sorted.count - 1) * 0.50)]
        let p95 = sorted[Int(Double(sorted.count - 1) * 0.95)]
        return (
            min: sorted.first ?? 0,
            p50: p50,
            p95: p95,
            max: sorted.last ?? 0,
            mean: sum / Double(sorted.count)
        )
    }
}
