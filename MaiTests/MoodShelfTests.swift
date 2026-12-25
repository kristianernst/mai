import XCTest
@testable import Mai

final class MoodShelfTests: XCTestCase {
    private struct Facts: SongKnowledge {
        var table: [String: SongFacts]
        func facts(for track: Track) -> SongFacts? {
            if track.provider == .spotify { XCTFail("No Spotify analysis") }
            return table[track.id]
        }
    }

    private func context(_ facts: [String: SongFacts] = [:], bans: [String] = []) -> DJContext {
        let taste = TasteSnapshot(recentTracks: [], likedTracks: [], preferenceNotes: [], bannedArtists: bans,
                                  recentlySkipped: [], recentlyLoved: [], recentlyCompleted: [])
        var result = DJContext(currentTrack: nil, recentQueueHistory: [], taste: taste, currentVibe: .sereneSky,
                               activeDirection: nil, timeOfDayLabel: "evening")
        result.knowledge = Facts(table: facts)
        return result
    }

    func testDescriptionMustBeComplete() {
        for text in ["play Whistle by Flo Rida", "play a song by Gym Class Heroes", "play Slow Down",
                     "never play jazz again", "play a song called Happy", "whats playing", "stop after this song"] {
            XCTAssertNil(MoodShelf.request(text), text)
        }
        for text in ["spil noget hyggeligt", "a bit of soul and pop", "musik til madlavning", "sange med fløjt",
                     "aggressive gym music", "noget upbeat til en løbetur", "glade danske sange", "skjulte perler"] {
            XCTAssertNotNil(MoodShelf.request(text), text)
        }
    }

    func testTheMostOrdinaryRequestsNeedNoModel() {
        for text in ["play some rock", "play rock", "play some pop", "spil noget rock", "play lofi", "play some opera", "play some juju music"] {
            XCTAssertNotNil(MoodShelf.request(text), text)
        }
        XCTAssertNil(MoodShelf.request("play happy"), "That one is a song")
        for style in Direction.styles.map(\.name) { XCTAssertNotNil(Crate.artists(for: Direction(style: style)), "\(style) has nobody to play it") }
    }

    func testLanguagesAndTime() throws {
        let danish = try XCTUnwrap(MoodShelf.request("glade danske sange"))
        let era = try XCTUnwrap(MoodShelf.request("hip hop fra 90erne"))
        let scene = context(["x": SongFacts(year: 2011, language: "sv"), "y": SongFacts(year: 1992, language: "da")])
        for shelf in [danish, era] {
            XCTAssertNil(shelf.candidate(.fixture(id: "x"), from: -1, position: 0, context: scene))
            XCTAssertNotNil(shelf.candidate(.fixture(id: "y"), from: -1, position: 0, context: scene))
        }
        XCTAssertNil(danish.candidate(.fixture(id: "z", title: "Flying Away With You"), from: -1, position: 0, context: scene))
    }

    func testFasterStaysNearTheOriginal() throws {
        let song = Track.fixture(id: "now", title: "Nightcall", artist: "Kavinsky")
        let follow = FollowUp("mere som det her men hurtigere", after: .init(), in: .init(playing: song))
        guard case .steer(let direction, _) = follow else { return XCTFail("Not a steer") }
        let shelf = try XCTUnwrap(MoodShelf(direction))
        XCTAssertTrue(shelf.query.contains("synthwave"))
        var scene = context(["now": SongFacts(pace: .init(value: 0.4, source: .measured)),
                             "x": SongFacts(pace: .init(value: 0.35, source: .measured)),
                             "y": SongFacts(pace: .init(value: 0.7, source: .measured))])
        scene.currentTrack = song
        let slower = try XCTUnwrap(shelf.candidate(.fixture(id: "x"), from: -1, position: 0, context: scene))
        let faster = try XCTUnwrap(shelf.candidate(.fixture(id: "y"), from: -1, position: 0, context: scene))
        XCTAssertGreaterThan(faster.tasteProximity, slower.tasteProximity)
    }

    func testNoListOrSlowListStillFindsSongs() async throws {
        let shelf = try XCTUnwrap(MoodShelf.request("songs with whistling"))
        let tools = DJTools(searchCatalog: { _, _ in
            [.fixture(id: "a", title: "Young Folks", artist: "Peter Bjorn and John"),
             .fixture(id: "b", title: "Another Song", artist: "Peter Bjorn and John"),
             .fixture(id: "c", title: "Pumped Up Kicks", artist: "Foster The People")]
        }, fetchRelated: { _, _ in [] }, searchPlaylists: { _, _ in
            try await Task.sleep(for: .seconds(10))
            return []
        }, saveTasteNote: { _, _ in })
        let start = ContinuousClock.now
        let plan = await shelf.plan(in: context(bans: ["Foster The People"]), tools: tools, reason: .autonomous, line: "", queue: false)
        XCTAssertLessThan(start.duration(to: .now), .seconds(3))
        XCTAssertEqual(plan.tracks.map(\.id), ["a"])
    }

    /// The first search of the day over a mobile network takes longer than the shelf likes to wait.
    func testASlowNetworkIsWaitedForWhenNothingHasArrived() async throws {
        let shelf = try XCTUnwrap(MoodShelf.request("something italian"))
        let tools = DJTools(searchCatalog: { query, _ in
            try await Task.sleep(for: .milliseconds(1900))
            return (0..<6).map { .fixture(id: query + "\($0)", title: "Canzone \($0)", artist: query) }
        }, fetchRelated: { _, _ in [] }, searchPlaylists: { _, _ in
            try await Task.sleep(for: .seconds(30))
            return []
        }, saveTasteNote: { _, _ in })
        let began = Date()
        let plan = await shelf.plan(in: context(), tools: tools, reason: .autonomous, line: "", queue: false)
        XCTAssertFalse(plan.tracks.isEmpty, "1.25 seconds were over, but nothing had come yet")
        XCTAssertLessThan(Date().timeIntervalSince(began), 6, "The stalled playlist holds nobody up")
    }

    func testThisYearAndChristmas() async throws {
        let year = Calendar.current.component(.year, from: Date())
        let shelf = try XCTUnwrap(MoodShelf.request("new music from this year"))
        @Sendable func song(_ title: String, _ year: Int?) -> Track {
            Track(id: title, uri: "", title: title, artist: title, album: nil, durationSeconds: 200, provider: .youtubeMusic, artworkURL: nil, releaseYear: year)
        }
        let tools = DJTools(searchCatalog: { _, _ in [] }, fetchRelated: { _, _ in [] }, fetchNewReleases: { _ in [song("Fresh", year)] },
                            searchPlaylists: { _, _ in [song("Older", year - 1), song("Unknown", nil), song("Last Christmas", nil)] }, saveTasteNote: { _, _ in })
        let plan = await shelf.plan(in: context(), tools: tools, reason: .autonomous, line: "", queue: false)
        XCTAssertEqual(Set(plan.tracks.map(\.title)), ["Fresh", "Unknown"])
        for title in ["Last Christmas", "Santa Baby", "En julenat med dig", "Let It Snow! Let It Snow!", "What Are You Doing New Year’s Eve?", "Kender I den om Rudolf"] {
            XCTAssertTrue(SongTitle.isChristmas(title), title)
        }
        for title in ["Juliet", "Jules et Jim", "Noah", "Midt om natten", "Snow (Hey Oh)", "July", "New Year's Day"] { XCTAssertFalse(SongTitle.isChristmas(title), title) }
    }

    func testPlaylistGuardrailsAndSpotifyFallback() async throws {
        let shelf = try XCTUnwrap(MoodShelf.request("something fun for cooking"))
        let tools = DJTools(searchCatalog: { _, _ in [] }, fetchRelated: { _, _ in [] }, searchPlaylists: { _, _ in
            [.fixture(id: "1", title: "The Song", artist: "Band"),
             .fixture(id: "2", title: "The Song (Official Audio)", artist: "Band"),
             .fixture(id: "3", title: "Spam", duration: 3600),
             .fixture(id: "4", title: "Karaoke"),
             .fixture(id: "5", artist: "Band, Banned"),
             .fixture(id: "6", title: "Side B (Cover)")]
        }, saveTasteNote: { _, _ in })
        let clean = await shelf.plan(in: context(bans: ["Banned"]), tools: tools, reason: .autonomous, line: "", queue: false)
        XCTAssertEqual(clean.tracks.count, 1)
        XCTAssertEqual(clean.tracks.first?.artist, "Band")
        var scene = context()
        scene.currentTrack = .fixture(id: "s", provider: .spotify)
        let spotify = DJTools(searchCatalog: { query, _ in
            [.fixture(id: query, title: query, artist: query, provider: .spotify)]
        }, fetchRelated: { _, _ in [] }, searchPlaylists: { _, _ in
            XCTFail("Spotify has no public playlists to look through")
            return []
        }, saveTasteNote: { _, _ in })
        let plan = await shelf.plan(in: scene, tools: spotify, reason: .autonomous, line: "", queue: false)
        XCTAssertEqual(plan.tracks.count, 4)
    }
}

extension MoodShelfTests {
    func testArtistOnlyEvidenceDoesNotVetoAFilingOrARealSinger() throws {
        for (request, artist) in [("synthwave", "Kavinsky"), ("jazz with vocals", "Billie Holiday"),
                                  ("slow jazz with a female singer", "Ella Fitzgerald")] {
            let style = try XCTUnwrap(MoodShelf.request(request)).direction
            var scene = context()
            scene.knowledge = RecordShop()
            scene.direction = style
            let unknown = Track.fixture(id: artist, title: "Unknown recording 217", artist: artist)
            let result = DJCandidateRanker.rankAndMix(candidates: [.init(track: unknown, source: .core)],
                                                       context: scene, reason: .autonomous)
            XCTAssertEqual(result.tracks, [unknown], request)
        }
    }

    func testTypicalVoiceIsAPreferenceAndExplicitVoiceIsRequired() throws {
        let song = Track.fixture(id: "s", title: "A singer", artist: "Unknown musician")
        let vocal = SongFacts(sounds: [.init(name: "vocals", weight: 1, source: .measured)])
        var scene = context(["s": vocal])
        for (request, count) in [("play some bebop", 1), ("bebop without vocals", 0), ("lo-fi", 0), ("lo-fi with vocals", 1)] {
            scene.direction = try XCTUnwrap(MoodShelf.request(request)).direction
            let result = DJCandidateRanker.rankAndMix(candidates: [.init(track: song, source: .core)],
                                                       context: scene, reason: .autonomous, playlistIDs: ["s"])
            XCTAssertEqual(result.tracks.count, count, request)
        }
    }

    func testNamedSpotifySetsFillFromNamesAlone() async throws {
        var scene = context()
        scene.currentTrack = .fixture(id: "playing", artist: "Earlier", provider: .spotify)
        let tools = DJTools(searchCatalog: { artist, _ in
            (1...4).map { Track.fixture(id: artist + String($0), title: artist + " song " + String($0),
                                        artist: artist, provider: .spotify) }
        }, fetchRelated: { _, _ in XCTFail("No artist radio"); return [] },
           searchPlaylists: { _, _ in XCTFail("No playlist lookup"); return [] }, saveTasteNote: { _, _ in })
        for text in ["play some synthwave", "hard rock", "lo-fi beats"] {
            let shelf = try XCTUnwrap(MoodShelf.request(text))
            let plan = await shelf.plan(in: scene, tools: tools, reason: .autonomous, line: "", queue: false)
            XCTAssertEqual(plan.tracks.count, 8, text)
            XCTAssertTrue(plan.tracks.allSatisfy { $0.provider == .spotify })
        }
    }

    func testSessionRulesRefuseMissingFactsAndCanBeReversed() throws {
        var limits = ListeningLimits()
        let short = Track(id: "x", uri: "", title: "Train (Live at the Hall)", artist: "Billie Holiday",
                          album: nil, durationSeconds: 180, provider: .youtubeMusic, isExplicit: false)
        let unknown = Track.fixture(id: "u", title: "Song", artist: "Billie Holiday")
        XCTAssertNil(limits.hear("play Live Forever"))
        XCTAssertNil(limits.hear("play No Woman No Cry"))
        XCTAssertNotNil(limits.hear("nothing with swearing, my kids are here"))
        XCTAssertFalse(limits.allows(unknown, knowledge: nil))
        XCTAssertNotNil(limits.hear("no song longer than three minutes"))
        var long = short
        long.durationSeconds = 181
        XCTAssertFalse(limits.allows(long, knowledge: nil))
        long.durationSeconds = nil
        XCTAssertFalse(limits.allows(long, knowledge: nil))
        XCTAssertNotNil(limits.hear("only women today"))
        XCTAssertNotNil(limits.hear("only live recordings tonight"))
        XCTAssertNotNil(limits.hear("kun sange på dansk"))
        XCTAssertFalse(limits.allows(short, knowledge: nil))
        XCTAssertTrue(limits.allows(short, knowledge: Facts(table: ["x": SongFacts(language: "da")])))
        XCTAssertNotNil(limits.hear("clear the limits"))
        XCTAssertTrue(limits.allows(unknown, knowledge: nil))
        XCTAssertNotNil(limits.hear("only songs I've never heard"))
        limits.started(short)
        XCTAssertFalse(limits.allows(short, knowledge: nil))
        XCTAssertTrue(limits.allows(unknown, knowledge: nil))
        XCTAssertNotNil(limits.hear("only songs I already know"))
        XCTAssertTrue(limits.allows(short, knowledge: nil))
        XCTAssertFalse(limits.allows(unknown, knowledge: nil))
    }

    func testLimitsSeparateRecordingsFromArtistsAndEdits() throws {
        var limits = ListeningLimits()
        XCTAssertNotNil(limits.hear("play Abba but not Dancing Queen"))
        XCTAssertNotNil(limits.hear("anything but Christmas"))
        XCTAssertNotNil(limits.hear("no remixes, no covers, no remasters"))
        for title in ["Dancing Queen (Live)", "Last Christmas", "Waterloo (Club Remix)", "Waterloo [Cover]", "Waterloo (Remastered 2009)"] {
            XCTAssertFalse(limits.allows(.fixture(id: title, title: title, artist: "ABBA"), knowledge: nil), title)
        }
        let a = Track.fixture(id: "a", title: "Waterloo", artist: "ABBA")
        let b = Track.fixture(id: "b", title: "SOS", artist: "ABBA")
        XCTAssertEqual(limits.filter([a, b], knowledge: nil), [a, b])
        XCTAssertNotNil(limits.hear("never the same artist twice"))
        XCTAssertEqual(limits.filter([a, b], knowledge: nil), [a])
        limits.started(a)
        XCTAssertTrue(limits.filter([b], knowledge: nil).isEmpty)
    }
}

extension MoodShelfTests {
    @MainActor
    func testYouTubeBadgeDistinguishesFalseFromMissing() async throws {
        defer { MockURLProtocol.handler = nil }
        MockURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            let json = """
            {"tracks":[
              {"id":"yt000000001","title":"One","artist":"Artist","explicit":true},
              {"id":"yt000000002","title":"Two","artist":"Artist","explicit":false},
              {"id":"yt000000003","title":"Three","artist":"Artist"}
            ]}
            """
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
        }
        let provider = YouTubeMusicProvider(baseURLProvider: { "https://example.invalid" },
                                            tokenProvider: { "" }, audioDirector: AudioDirector(),
                                            session: MockURLProtocol.makeSession())
        let songs = try await provider.searchTracks(query: "test", limit: 3)
        XCTAssertEqual(songs.map(\.isExplicit), [true, false, nil])
        var limits = ListeningLimits()
        XCTAssertNotNil(limits.hear("nothing with swearing, my kids are here"))
        XCTAssertEqual(limits.filter(songs, knowledge: nil).map(\.title), ["Two"])
    }

    func testSoloPianoTurnsDownAnOrchestraEvenOnTheRightPlaylist() {
        var scene = context()
        scene.direction = Direction(style: "solo piano")
        let concerto = Track.fixture(id: "concert", title: "Piano Concerto No. 5", artist: "Glenn Gould")
        let solo = Track.fixture(id: "solo", title: "Goldberg Variations", artist: "Glenn Gould")
        let candidates = [concerto, solo].map { CandidateTrack(track: $0, source: .core) }
        let result = DJCandidateRanker.rankAndMix(candidates: candidates, context: scene, reason: .autonomous,
                                                   playlistIDs: ["concert", "solo"])
        XCTAssertEqual(result.tracks, [solo])
    }

    func testOnlyFamiliarUsesSessionHistoryEvenWithNoLibraryOrService() async throws {
        var scene = context()
        var direction = Direction(style: "jazz")
        let track = Track.fixture(id: "x", title: "One", artist: "Ella Fitzgerald")
        direction.limits.started(track)
        XCTAssertNotNil(direction.limits.hear("only songs I already know"))
        scene.direction = direction
        scene.taste.recentPlayedRecordingDates[track.normalizedDedupKey] = Date()
        let tools = DJTools(searchCatalog: { _, _ in XCTFail("No search"); return [] },
                            fetchRelated: { _, _ in XCTFail("No radio"); return [] },
                            searchPlaylists: { _, _ in XCTFail("No list"); return [] },
                            saveTasteNote: { _, _ in })
        let plan = try await LocalHeuristicAgent().planNextSet(reason: .autonomous, context: scene, tools: tools)
        XCTAssertEqual(plan.tracks, [track])
        direction.limits.clearHistory()
        XCTAssertFalse(direction.limits.allows(track, knowledge: nil))
    }
}

extension MoodShelfTests {
    func testFiveArtistsCanStandInForAStalledPlaylist() async throws {
        let shelf = try XCTUnwrap(MoodShelf.request("play some hard rock"))
        let allowed = Set(shelf.seeds.prefix(5))
        XCTAssertEqual(allowed.count, 5)
        let tools = DJTools(searchCatalog: { artist, _ in
            XCTAssertTrue(allowed.contains(artist), "A second round should be unnecessary")
            return (0..<3).map { .fixture(id: artist + String($0), title: artist + String($0), artist: artist) }
        }, fetchRelated: { _, _ in XCTFail("No radio"); return [] }, searchPlaylists: { _, _ in
            try await Task.sleep(for: .seconds(15))
            return []
        }, saveTasteNote: { _, _ in })
        let plan = await shelf.plan(in: context(), tools: tools, reason: .autonomous, line: "", queue: false)
        XCTAssertEqual(plan.tracks.count, 8)
        XCTAssertEqual(Set(plan.tracks.map(\.leadArtist)), allowed)
    }
}
