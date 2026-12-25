import XCTest
@testable import Mai

final class SetEvidenceTests: XCTestCase {
    private struct Book: SongKnowledge, SongEar {
        func facts(for track: Track) -> SongFacts? { nil }
        func fit(of track: Track, to style: MusicStyle) -> Judgement? { nil }
        func vocals(in track: Track) -> Judgement? { nil }
        func learn(about tracks: [Track], for style: MusicStyle, within limit: Duration) async {}
        func styleEvidence(for track: Track, in style: MusicStyle) -> StyleEvidence {
            switch track.id {
            case "clash": .conflictingRecording
            case "direct", "second": .recording
            case "album": .release
            default: .unknown
            }
        }
    }

    private func song(_ id: String, _ artist: String) -> Track {
        .fixture(id: id, title: "Piece " + id, artist: artist)
    }

    private func scene(history: [Track] = []) -> DJContext {
        var taste = TasteSnapshot(recentTracks: [], likedTracks: [], preferenceNotes: [], bannedArtists: [],
                                  recentlySkipped: [], recentlyLoved: [], recentlyCompleted: [])
        taste.artistLoveAffinities = ["favourite": 1.5]
        var scene = DJContext(currentTrack: history.first, recentQueueHistory: history, taste: taste,
                              currentVibe: .sereneSky, activeDirection: "jazz", timeOfDayLabel: "evening")
        scene.direction = Direction(style: "jazz")
        scene.knowledge = Book()
        return scene
    }

    private func rank(_ songs: [Track], history: [Track] = []) -> [Track] {
        DJCandidateRanker.rankAndMix(candidates: songs.map { CandidateTrack(track: $0, source: .core) },
                                     context: scene(history: history), reason: history.isEmpty ? .autonomous : .refill,
                                     playlistIDs: Set(songs.map(\.id)), exhausted: true).tracks
    }

    func testRecordingAndReleaseEvidenceBeforeAnUnsupportedFavourite() {
        let options = [song("list", "Favourite"), song("album", "Group"), song("direct", "Quartet"),
                       song("clash", "Favourite"), song("second", "Quintet")]
        for history in [[], (0..<8).map { song(String($0), "Previous \($0)") }] {
            let ids = rank(options, history: history).map(\.id)
            XCTAssertEqual(Set(ids.prefix(2)), ["direct", "second"])
            XCTAssertEqual(ids.suffix(2), ["album", "list"])
            XCTAssertFalse(ids.contains("clash"))
        }
    }

    func testOneLeadAcrossPunctuationAccentsAndRefillsWithoutChangingHearts() {
        let a = song("a", "saib."), b = song("b", "Saib")
        XCTAssertEqual(a.leadKey, b.leadKey)
        XCTAssertNotEqual(a.primaryArtistNormalized, b.primaryArtistNormalized)
        XCTAssertEqual(song("guest", "Saib feat Roni").leadKey, a.leadKey)
        let history = ["Other", "noda yûki", "Group", "noda yuki", "Third", "Noda Yûki", "Previous"]
            .enumerated().map { song(String($0.offset), $0.element) }
        let fresh = rank([song("direct", "noda yuki"), song("album", "Fourth")], history: history)
        XCTAssertEqual(fresh.map(\.id), ["album"])
        let set = rank([a, b, song("c", "SAIB."), song("d", "Saib"), song("e", "First"),
                        song("f", "Second"), song("g", "Third"), song("h", "Fourth")])
        XCTAssertLessThanOrEqual(set.count(where: { $0.leadKey == "saib" }), 3)
        XCTAssertFalse(zip(set, set.dropFirst()).contains { $0.leadKey == $1.leadKey })
    }

    func testOriginalRecordingCorrectionsNeverTravelToOtherMixes() throws {
        let ear = CatalogueEar()
        let bebop = try XCTUnwrap(StyleBook.style(named: "bebop"))
        let modal = Track.fixture(id: "m", title: "So What (feat. Bill Evans)", artist: "Miles Davis")
        XCTAssertEqual(ear.styleEvidence(for: modal, in: bebop), .conflictingRecording)
        let modalJazz = try XCTUnwrap(StyleBook.style(named: "modal jazz"))
        XCTAssertEqual(ear.styleEvidence(for: modal, in: modalJazz), .recording)
        for (artist, title) in [("Idealism", "sweven"), ("Boards of Canada", "Julie and Candy")] {
            let original = Track.fixture(id: "a", title: title, artist: artist)
            let other = Track.fixture(id: "b", title: title + " (Instrumental)", artist: artist)
            let spotify = Track.fixture(id: "c", title: title, artist: artist, provider: .spotify)
            XCTAssertEqual(ear.vocals(in: original)?.value, 1)
            XCTAssertEqual(ear.vocals(in: other)?.value, 0)
            XCTAssertNil(ear.vocals(in: spotify))
        }
    }

    func testTasteChangesMembershipAndKeepsTheSubject() {
        let front = (0..<40).map { song(String($0), "Another \($0)") }
        let deep = song("deep", "Saib.")
        let crowd = Topic.arrange(front + [deep], loving: [:])
        XCTAssertFalse(crowd.prefix(30).contains { $0.id == "deep" })
        let beats = Topic.arrange(front + [deep], loving: ["saib": 1])
        XCTAssertEqual(beats.first?.id, deep.id)
        let holiday = Track.fixture(id: "x", title: "White Christmas", artist: "Bing Crosby")
        XCTAssertEqual(Topic.arrange([deep, holiday], loving: ["saib": 1], isFestive: true).map(\.id), ["x"])
        let known = Topic.arrange([front[0], deep, front[0]], loving: ["saib": 1], familiarOnly: true)
        XCTAssertEqual(known.map(\.id), ["0"])
        XCTAssertEqual(Topic.interleave([[deep, front[0]], [front[1]]]).map(\.id), ["deep", "1", "0"])
    }

    func testExpandedQueriesKeepTheirSubject() throws {
        let topic = Topic(list: "dinner party")
        XCTAssertEqual(topic.searches(), ["dinner party"])
        let queries = topic.searches(general: true)
        XCTAssertTrue(queries.count > 1 && queries.count <= 3)
        XCTAssertTrue(queries.allSatisfy { $0.contains("dinner") })
        XCTAssertEqual(Topic.yearQueries("1985", listCount: 4), ["1985 top 100"])
        XCTAssertTrue(Topic.yearQueries("80s hits", listCount: 1).allSatisfy { $0.hasPrefix("80s") })
        let calm = Topic(list: "calm songs").searches(general: true)
        let lead = try XCTUnwrap(Topic.calmArtist(for: calm))
        XCTAssertNil(Topic.calmArtist(for: queries))
        let cuts = Topic.quiet([song("one", lead), song("two", lead + ", A Voice"), song("three", "Another")], by: lead)
        XCTAssertEqual(cuts.map(\.id), ["one"])
        let shelf = try XCTUnwrap(MoodShelf.request("instrumental hip hop please"))
        XCTAssertFalse(shelf.query.contains("instrumental instrumental"))
    }

    func testANarrowListNeedsCorroborationEvenOnRefill() throws {
        let row = song("unsupported", "Unknown singer")
        let direction = Direction(style: "ambient")
        let request = try XCTUnwrap(RequestedSet(direction, knowledge: Book(), playlistIDs: [row.id], seedArtists: ["Specialist"]))
        let candidates = [CandidateTrack(track: row, source: .core)]
        let result = request.choose(candidates, in: scene(), afterSkip: nil, count: 8, exhausted: true)
        XCTAssertTrue(result.tracks.isEmpty)
    }

    func testPlayableFirstBatchDoesNotWaitForStalledPublicList() async throws {
        let shelf = try XCTUnwrap(MoodShelf.request("play some jazz"))
        let artists = Set(shelf.seeds.prefix(3))
        let tools = DJTools(searchCatalog: { artist, _ in
            guard artists.contains(artist) else { return [] }
            return (0..<2).map { Track.fixture(id: artist + String($0), title: artist + String($0), artist: artist) }
        }, fetchRelated: { _, _ in [] }, searchPlaylists: { _, _ in
            try await Task.sleep(for: .seconds(5))
            return []
        }, saveTasteNote: { _, _ in })
        let start = ContinuousClock.now
        let plan = await shelf.plan(in: scene(), tools: tools, reason: .autonomous, line: "", queue: false)
        XCTAssertLessThan(start.duration(to: .now), .seconds(3.2))
        XCTAssertEqual(plan.tracks.count, 6)
        XCTAssertFalse(plan.isShort)
    }
}
