import XCTest
@testable import Mai

final class RequestedSetTests: XCTestCase {
    private struct Book: SongKnowledge, SongEar {
        var votes: [String: Judgement] = [:]
        var singing: [String: Judgement] = [:]
        var facts: [String: SongFacts] = [:]

        func facts(for track: Track) -> SongFacts? {
            XCTAssertTrue(track.provider.allowsLearning)
            return facts[track.id]
        }

        func fit(of track: Track, to style: MusicStyle) -> Judgement? {
            XCTAssertTrue(track.provider.allowsLearning)
            return votes[track.id + "/" + style.name] ?? votes[track.id]
        }

        func vocals(in track: Track) -> Judgement? {
            XCTAssertTrue(track.provider.allowsLearning)
            return singing[track.id]
        }

        func learn(about tracks: [Track], for style: MusicStyle, within limit: Duration) async {
            XCTAssertTrue(tracks.allSatisfy { $0.provider.allowsLearning })
        }
    }

    private let yes = Judgement(value: 1, certainty: 0.95)
    private let no = Judgement(value: 0, certainty: 0.95)

    private func context(_ text: String, _ book: Book) throws -> DJContext {
        let taste = TasteSnapshot(recentTracks: [], likedTracks: [], preferenceNotes: [], bannedArtists: [],
                                  recentlySkipped: [], recentlyLoved: [], recentlyCompleted: [])
        var scene = DJContext(currentTrack: nil, recentQueueHistory: [], taste: taste, currentVibe: .sereneSky,
                              activeDirection: text, timeOfDayLabel: "evening")
        scene.direction = Direction(try XCTUnwrap(Direction.understand(text)))
        scene.knowledge = book
        return scene
    }

    private func song(_ id: String, _ artist: String? = nil, title: String? = nil) -> Track {
        .fixture(id: id, title: title ?? "Song " + id, artist: artist ?? "Act " + id)
    }

    private func play(_ songs: [Track], in scene: DJContext, reason: SetPlanReason = .autonomous,
                      playlist: Set<String> = []) -> [String] {
        let candidates = songs.map { CandidateTrack(track: $0, source: .core) }
        return DJCandidateRanker.rankAndMix(candidates: candidates, context: scene, reason: reason,
                                             playlistIDs: playlist).tracks.map(\.id)
    }

    func testNamesOutrankAdjectivesAndCorrectionsStayLocal() throws {
        for text in ["play some hard rock", "spil noget hård rock"] {
            let steer = try XCTUnwrap(Direction.understand(text))
            XCTAssertEqual(steer.style, "hard rock")
            XCTAssertTrue(steer.qualities.isEmpty)
        }
        let first = Direction(try XCTUnwrap(Direction.understand("hard rock for cooking, no blues")))
        XCTAssertEqual(first.exclusions, [.style("blues")])
        XCTAssertEqual(first.occasion, "cooking")
        let harder = first.following(try XCTUnwrap(Direction.understand("harder")))
        XCTAssertEqual(harder.style, "hard rock")
        XCTAssertTrue(harder.qualities.contains(.lively))
        let less = harder.following(try XCTUnwrap(Direction.understand("not so poppy")))
        XCTAssertEqual(less.exclusions, [.style("blues"), .style("pop")])
        XCTAssertEqual(less.style, "hard rock")
        XCTAssertEqual(Direction.understand("no, no vocals at all")?.qualities, [.instrumental])
        for title in ["play Fast Car", "play House of Balloons", "play a song called Hard Rock",
                      "play Blue by Joni Mitchell", "play Pop Smoke", "play Hard Times by Paramore"] {
            XCTAssertNil(MoodShelf.request(title), title)
        }
    }

    func testNoAmountOfTasteOrPlaylistRankBuysAnUnrelatedSong() throws {
        var scene = try context("hard rock", Book(votes: ["a": yes, "b": yes, "c": no, "d": .init(value: 1, certainty: 0.05)]))
        let choices = [song("c"), song("d"), song("unknown", title: "Hard Rock"), song("a"), song("b")]
        scene.taste.artistLoveAffinities = ["act c": 100, "act a": 1.5]
        XCTAssertEqual(play(choices, in: scene, playlist: ["c"]), ["a", "b"])
        scene.taste.artistLoveAffinities = ["act d": 100, "act b": 1.5]
        XCTAssertEqual(play(choices, in: scene), ["b", "a"])
        scene.taste.bannedArtists = ["Act B"]
        XCTAssertEqual(play(choices, in: scene), ["a"])
        scene.taste.recentPlayedTrackDates["a"] = Date()
        XCTAssertTrue(play(choices, in: scene).isEmpty)
    }

    func testVoiceEvidenceAndOverrides() throws {
        let book = Book(votes: ["a": yes, "b": yes, "c": yes], singing: ["a": yes, "b": no])
        let songs = [song("a"), song("c"), song("b")]
        XCTAssertEqual(try play(songs, in: context("lofi", book)).first, "b")
        XCTAssertFalse(try play(songs, in: context("lofi", book)).contains("a"))
        XCTAssertEqual(try play(songs, in: context("lofi without vocals", book)), ["b"])
        XCTAssertEqual(try play(songs, in: context("lofi with vocals", book)), ["a"])
        XCTAssertEqual(try play(songs, in: context("jazz uden sang", book)), ["b"])
    }

    func testCorrectionRejectsAnotherIDForTheSameRecordingThroughRefills() throws {
        let first = song("a", "One", title: "A")
        let copy = song("aa", "One", title: "A (Remastered)")
        let other = song("b", "One")
        var scene = try context("hard rock", Book(votes: ["a": yes, "aa": yes, "b": yes]))
        let initial = try XCTUnwrap(scene.direction)
        XCTAssertNil(initial.correcting("that's not jazz", song: first))
        for words in ["that's not hard rock", "det der er ikke hård rock"] {
            let corrected = try XCTUnwrap(initial.correcting(words, song: first))
            scene.direction = corrected.following(try XCTUnwrap(Direction.understand("harder")))
            XCTAssertEqual(play([copy, first, other], in: scene, reason: .refill), ["b"])
        }
        XCTAssertEqual(play([first], in: try context("rock", Book(votes: ["a": yes]))), ["a"])
    }

    func testSetRepairsStrandedPairAndRespectsRefillAndSkipBoundaries() throws {
        let songs = [song("a"), song("b"), song("c", "Pair"), song("d", "Pair"), song("e", title: "Song b (Live)")]
        var book = Book()
        for song in songs { book.votes[song.id] = yes }
        var scene = try context("rock", book)
        scene.taste.artistLoveAffinities = ["act a": 1.5, "act b": 1.0]
        let result = play(songs, in: scene)
        XCTAssertEqual(result.first, "a")
        XCTAssertEqual(result.count, 4)
        XCTAssertEqual(Set(result), Set(["a", "b", "c", "d"]))
        XCTAssertFalse(zip(result, result.dropFirst()).contains { Set([$0, $1]) == Set(["c", "d"]) })
        scene.currentTrack = song("z", "Act a")
        scene.recentQueueHistory = [songs[1]]
        let refill = play(songs, in: scene, reason: .refill)
        XCTAssertNotEqual(refill.first, "a")
        XCTAssertFalse(refill.contains("b"))
        scene.currentTrack = nil
        let skipped = play(songs, in: scene, reason: .earlySkip(song("skip", "Act a")))
        XCTAssertNotEqual(skipped.first, "a")
    }

    func testSuggestionsAndSpotifyHaveNoSpecialTrust() async throws {
        let shelf = try XCTUnwrap(MoodShelf.request("some hard rock"))
        let scene = try context("hard rock", Book(votes: ["a": yes, "b": no]))
        let tools = DJTools(searchCatalog: { _, _ in [] }, fetchRelated: { _, _ in [] },
                            searchPlaylists: { _, _ in [.fixture(id: "s", artist: "Stranger", provider: .spotify)] },
                            saveTasteNote: { _, _ in })
        let plan = await shelf.plan(in: scene, tools: tools, reason: .autonomous, line: "", queue: false,
                                    suggestions: [song("b"), song("a"), song("x")])
        XCTAssertEqual(plan.tracks.map(\.id), ["a"])
    }
}

extension RequestedSetTests {
    func testLookingAtBothNeighboursReducesTempoJumps() {
        var set = [0.2, 0.9, 0.3, 0.8, 0.4, 0.7].enumerated().map { index, pace in
            let id = String(index)
            return RequestedSet.Choice(candidate: CandidateTrack(track: song(id), source: .core), title: id, artist: id,
                                       evidence: 0.9, taste: 0.8, familiar: false, pace: pace, energy: 0.5)
        }
        func jumps(_ sequence: [RequestedSet.Choice]) -> Double {
            zip(sequence, sequence.dropFirst()).reduce(0) { $0 + abs($1.0.pace! - $1.1.pace!) }
        }
        let before = jumps(set)
        RequestedSet.smooth(&set)
        XCTAssertLessThan(jumps(set), before / 2)
        XCTAssertEqual(set.first?.title, "0")
    }

    func testKnownContradictionsBeatPlaylistMembership() throws {
        let scene = try context("hard rock without blues, no live recordings",
                                Book(votes: ["a": yes, "b": yes, "b/blues": yes, "c": yes, "a/blues": no, "c/blues": no]))
        let songs = [song("a"), song("b"), song("c", title: "Something (Live at Wembley)")]
        XCTAssertEqual(play(songs, in: scene, playlist: ["a", "b", "c"]), ["a"])
    }

    func testPlainStyleRefillsAndPivotsNeverNeedTheRadioGraph() async throws {
        let scene = try context("hard rock", Book(votes: ["right": yes, "wrong": no]))
        let tools = DJTools(searchCatalog: { _, _ in [] }, fetchRelated: { _, _ in
            XCTFail("Stay with the requested style")
            return []
        }, searchPlaylists: { query, _ in
            XCTAssertTrue(query.contains("hard rock"))
            return [.fixture(id: "wrong", title: "First"), .fixture(id: "right", title: "Second")]
        }, saveTasteNote: { _, _ in })
        for reason in [SetPlanReason.refill, .earlySkip(song("skip"))] {
            let result = try await LocalHeuristicAgent().planNextSet(reason: reason, context: scene, tools: tools)
            XCTAssertEqual(result.tracks.map(\.id), ["right"])
        }
    }
}

extension RequestedSetTests {
    func testEighthSongAndFirstRefillHaveToPassTheSameChecks() async throws {
        let catalog = (0..<16).map { song(String($0)) }
        var book = Book()
        for track in catalog { book.votes[track.id] = yes }
        book.votes["0"] = no
        let tools = DJTools(searchCatalog: { _, _ in [] }, fetchRelated: { _, _ in
            XCTFail("No artist radio")
            return []
        }, searchPlaylists: { _, _ in catalog }, saveTasteNote: { _, _ in })
        var scene = try context("hard rock", book)
        scene.taste.artistLoveAffinities = ["act 0": 1.5]
        let agent = LocalHeuristicAgent()
        let first = try await agent.planNextSet(reason: .autonomous, context: scene, tools: tools)
        XCTAssertEqual(first.tracks.count, 8)
        scene.recentQueueHistory = first.tracks
        scene.currentTrack = first.tracks.last
        let next = try await agent.planNextSet(reason: .refill, context: scene, tools: tools)
        XCTAssertEqual(next.tracks.count, 7)
        XCTAssertEqual(Set((first.tracks + next.tracks).map(\.id)), Set(catalog.dropFirst().map(\.id)))
    }
}
