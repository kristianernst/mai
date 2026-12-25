import XCTest
@testable import Mai

final class RoundThreeTests: XCTestCase {
    private struct Book: SongKnowledge, SongEar {
        var rows: [String: SongFacts] = [:]
        func facts(for track: Track) -> SongFacts? {
            XCTAssertTrue(track.provider.allowsLearning)
            return rows[track.id]
        }
        func fit(of track: Track, to style: MusicStyle) -> Judgement? {
            XCTAssertTrue(track.provider.allowsLearning)
            return .init(value: 1, certainty: 0.9)
        }
        func vocals(in track: Track) -> Judgement? {
            XCTAssertTrue(track.provider.allowsLearning)
            if rows[track.id]?.sounds.contains(where: { $0.name == "vocals" }) == true {
                return .init(value: 1, certainty: 0.95)
            }
            return .init(value: 0, certainty: 0.9, isRecording: track.id == "safe")
        }
        func learn(about tracks: [Track], for style: MusicStyle, within limit: Duration) async {
            XCTAssertTrue(tracks.allSatisfy { $0.provider.allowsLearning })
        }
    }

    private func context(_ direction: Direction, history: [Track] = [], rows: [String: SongFacts] = [:]) -> DJContext {
        let taste = TasteSnapshot(recentTracks: [], likedTracks: [], preferenceNotes: [], bannedArtists: [],
                                  recentlySkipped: [], recentlyLoved: [], recentlyCompleted: [])
        var scene = DJContext(currentTrack: history.first, recentQueueHistory: history, taste: taste,
                              currentVibe: .sereneSky, activeDirection: direction.text, timeOfDayLabel: "evening")
        scene.direction = direction
        scene.knowledge = Book(rows: rows)
        return scene
    }

    private func mix(_ choices: [Track], in scene: DJContext, reason: SetPlanReason = .autonomous) -> [String] {
        let candidates = choices.map { CandidateTrack(track: $0, source: .core) }
        return DJCandidateRanker.rankAndMix(candidates: candidates, context: scene, reason: reason,
                                             playlistIDs: Set(choices.map(\.id))).tracks.map(\.id)
    }

    func testPerformanceContradictionsBeatAPlaylistAndAnArtistPriorAtEveryPosition() {
        let guest = Track.fixture(id: "guest", title: "A", artist: "Duo, Someone Else")
        let sample = Track.fixture(id: "sample", title: "B", artist: "Band")
        let spoken = Track.fixture(id: "speech", title: "C (Spoken Intro)", artist: "Orchestra")
        let safe = Track.fixture(id: "safe", title: "D", artist: "Players")
        let live = Track(id: "concert", uri: "ytm:concert", title: "E", artist: "Group", album: "Live at the Arena",
                         durationSeconds: 240, provider: .youtubeMusic)
        var direction = Direction(style: "jazz")
        direction.exclusions = [.live]
        direction.qualities = [.instrumental]
        let rows = ["sample": SongFacts(sounds: [.init(name: "vocal sample", weight: 1, source: .catalogue)])]
        for reason in [SetPlanReason.autonomous, .refill] {
            XCTAssertEqual(mix([guest, sample, spoken, live, safe], in: context(direction, rows: rows), reason: reason), ["safe"])
            var noRap = Direction(style: "jazz")
            noRap.exclusions = [.rapping]
            let rap = ["sample": SongFacts(sounds: [.init(name: "rap", weight: 1, source: .catalogue)])]
            XCTAssertEqual(mix([guest, sample, safe], in: context(noRap, rows: rap), reason: reason), ["safe"])
        }
    }

    func testExclusionsWithoutANamedGenreAreNotLostAtRefill() {
        let guest = Track.fixture(id: "guest", title: "North", artist: "Ensemble, Guest")
        let safe = Track.fixture(id: "safe", title: "South", artist: "Band")
        var direction = Direction()
        direction.qualities = [.instrumental]
        XCTAssertEqual(mix([guest, safe], in: context(direction), reason: .refill), ["safe"])
        direction.qualities = []
        direction.exclusions = [.rapping]
        XCTAssertEqual(mix([guest, safe], in: context(direction), reason: .refill), ["safe"])
    }

    func testLanguageEvidenceAndOriginalYearPrecedeReleaseAndTaste() {
        var direction = Direction(style: "pop")
        direction.origin = "Swedish"
        direction.isSung = true
        let safe = Track.fixture(id: "safe", title: "River", artist: "Other")
        let unknown = Track.fixture(id: "unknown", title: "Winter Sunrise", artist: "Trio")
        let guess = Track.fixture(id: "guess", title: "Jag och du", artist: "Favourite")
        let vocals = SongFacts.Label(name: "vocals", weight: 1, source: .catalogue)
        var scene = context(direction, rows: [
            "safe": SongFacts(sounds: [vocals], language: "sv"),
            "guess": SongFacts(sounds: [vocals])
        ])
        scene.taste.artistLoveAffinities = ["favourite": 10, "trio": 10]
        XCTAssertEqual(mix([guess, unknown, safe], in: scene), ["safe", "guess"])
        direction.origin = nil
        direction.isSung = false
        direction.era = "1990s"
        let old = Track(id: "old", uri: "ytm:old", title: "Sea (Remastered 1995)", artist: "Band",
                        album: nil, durationSeconds: 210, provider: .youtubeMusic, releaseYear: 1995)
        let rows = ["safe": SongFacts(year: 1998), "old": SongFacts(year: 1975)]
        XCTAssertEqual(mix([old, unknown, safe], in: context(direction, rows: rows)), ["safe"])
    }

    func testAReissueUsesTheRecordingYearAndNeverBorrowsAcrossPerformances() {
        let shop = RecordShop()
        func song(_ version: String) -> Track {
            Track(id: version, uri: "ytm:recording", title: "Somebody to Love (\(version))", artist: "Queen",
                  album: nil, durationSeconds: 296, provider: .youtubeMusic, releaseYear: 2011)
        }
        XCTAssertEqual(shop.facts(for: song("Remastered 2011"))?.year, 1976)
        XCTAssertNotEqual(shop.facts(for: song("Live at Wembley"))?.year, 1976)
        XCTAssertNil(shop.facts(for: .fixture(id: "s", title: "Somebody to Love", artist: "Queen", provider: .spotify)))
    }

    func testAnInstrumentalArtistCannotHideALyricLanguage() {
        var direction = Direction(style: "jazz")
        direction.qualities = [.instrumental]
        let sung = Track.fixture(id: "sung", title: "North", artist: "Ensemble")
        let safe = Track.fixture(id: "safe", title: "South", artist: "Band")
        let rows = ["sung": SongFacts(language: "fr")]
        XCTAssertEqual(mix([sung, safe], in: context(direction, rows: rows)), ["safe"])
    }

    func testAnExcludedStyleChecksCreditedArtists() throws {
        var direction = Direction(style: "rock")
        direction.exclusions = [.style("pop punk")]
        let punk = try XCTUnwrap(StyleBook.style(named: "pop punk"))
        let artist = try XCTUnwrap(StyleBook.artists(for: punk).first)
        var scene = context(direction)
        scene.knowledge = nil
        let band = Track.fixture(id: "band", title: "A", artist: artist)
        let guest = Track.fixture(id: "guest", title: "B (feat. \(artist))", artist: "Quartet")
        let safe = Track.fixture(id: "safe", title: "C", artist: "Trio")
        XCTAssertEqual(mix([band, guest, safe], in: scene), ["safe"])
    }

    func testSkipSixthAlternationAndEighthAppearanceAcrossRefills() {
        func song(_ n: Int, _ artist: String) -> Track { .fixture(id: String(n), title: "Song \(n)", artist: artist) }
        let history = ["A","B","A","B","A","C","C","C","C","C","C","C"].enumerated().map { song($0.offset, $0.element) }
        let scene = context(Direction(style: "jazz"), history: history)
        XCTAssertEqual(mix([song(20, "B"), song(21, "C"), song(22, "D")], in: scene, reason: .refill), ["22","20"])
    }

    func testMovementsStayTogetherAndInOrder() {
        let tracks: [Track] = [.fixture(id: "2", title: "Suite No. 8: II. Largo", artist: "Four"),
                               .fixture(id: "x", title: "Summer", artist: "Band"),
                               .fixture(id: "1", title: "Suite No. 8: I. Allegro", artist: "Four")]
        let direction = Direction(style: "classical")
        let sequence = mix(tracks, in: context(direction))
        XCTAssertTrue(sequence == ["1","2","x"] || sequence == ["x","1","2"], "\(sequence)")
        let later = context(direction, history: [tracks[0]])
        XCTAssertEqual(mix(tracks, in: later, reason: .refill), ["x"])
    }

    func testTwoIndependentSearchesAndALateListCanRescueTheFirstSet() async throws {
        var direction = Direction(style: "jazz")
        direction.qualities = [.instrumental]
        let shelf = try XCTUnwrap(MoodShelf(direction))
        let songs = (0..<8).map { Track.fixture(id: String($0), title: "Piece \($0)", artist: "Act \($0)") }
        let query = shelf.query
        let tools = DJTools(searchCatalog: { _, _ in [] }, fetchRelated: { _, _ in XCTFail("No radio"); return [] },
                            searchPlaylists: { text, _ in
            if text == query { return [] }
            try await Task.sleep(for: .milliseconds(2051))
            return songs
        }, saveTasteNote: { _, _ in })
        let plan = await shelf.plan(in: context(direction), tools: tools, reason: .autonomous, line: "", queue: false)
        XCTAssertEqual(Set(plan.tracks.map(\.id)), Set(songs.map(\.id)))
    }

    func testLatePlaylistIsRecheckedWithCurrentBansOnRefill() async throws {
        var direction = Direction(style: "jazz")
        direction.exclusions = [.live]
        var scene = context(direction)
        let shop = RecordShop(ear: Book())
        scene.knowledge = shop
        let shelf = try XCTUnwrap(MoodShelf(direction))
        let songs = [Track.fixture(id: "banned", title: "A", artist: "Banned"),
                     Track.fixture(id: "safe", title: "B", artist: "Players")]
        let late = DJTools(searchCatalog: { artist, _ in
            (0..<3).map { .fixture(id: artist + String($0), title: artist + String($0), artist: artist) }
        }, fetchRelated: { _, _ in XCTFail("No radio"); return [] }, searchPlaylists: { _, _ in
            try await Task.sleep(for: .milliseconds(2_051))
            return songs
        }, saveTasteNote: { _, _ in })
        let first = await shelf.plan(in: scene, tools: late, reason: .autonomous, line: "", queue: false)
        XCTAssertEqual(first.tracks.count, 8)
        XCTAssertFalse(first.tracks.contains { $0.id == "safe" })
        scene.currentTrack = first.tracks.last
        scene.recentQueueHistory = first.tracks.reversed()
        scene.taste.bannedArtists = ["Banned"]
        try await Task.sleep(for: .milliseconds(2_200))
        let empty = DJTools(searchCatalog: { _, _ in [] }, fetchRelated: { _, _ in XCTFail("No radio"); return [] },
                            searchPlaylists: { _, _ in [] }, saveTasteNote: { _, _ in })
        let refill = await shelf.plan(in: scene, tools: empty, reason: .refill, line: "", queue: false)
        XCTAssertEqual(refill.tracks.map(\.id), ["safe"])
        XCTAssertEqual(refill.spokenIntro, "")
        XCTAssertTrue(refill.isShort)
    }
}

extension RoundThreeTests {
    func testCountryOrLanguageButSungRequiresLanguage() throws {
        let local = Track.fixture(id: "local", title: "Dancing Queen", artist: "ABBA")
        let foreign = Track.fixture(id: "other", title: "A", artist: "Other")
        let vocals = SongFacts.Label(name: "vocals", weight: 1, source: .catalogue)
        let rows = ["local": SongFacts(sounds: [vocals], language: "en"),
                    "other": SongFacts(sounds: [vocals], language: "sv")]
        let regional = try XCTUnwrap(MoodShelf.request("Swedish pop"))
        let sung = try XCTUnwrap(MoodShelf.request("pop sung in Swedish"))
        XCTAssertFalse(regional.direction.isSung)
        XCTAssertTrue(sung.direction.isSung)
        XCTAssertEqual(Set(mix([local, foreign], in: context(regional.direction, rows: rows))), ["local", "other"])
        XCTAssertEqual(mix([local, foreign], in: context(sung.direction, rows: rows)), ["other"])
        XCTAssertNotNil(regional.candidate(local, from: -1, position: 0, context: context(regional.direction, rows: rows)))
        XCTAssertNil(sung.candidate(local, from: -1, position: 0, context: context(sung.direction, rows: rows)))
    }

    func testFiveArtistOpeningWhilePlaylistsAreStillTravelling() async throws {
        var direction = Direction(style: "rock")
        direction.exclusions = [.live]
        let shelf = try XCTUnwrap(MoodShelf(direction))
        let tools = DJTools(searchCatalog: { artist, _ in
            try await Task.sleep(for: .milliseconds(900))
            return (0..<3).map { .fixture(id: artist + String($0), title: artist + String($0), artist: artist) }
        }, fetchRelated: { _, _ in XCTFail("No radio"); return [] }, searchPlaylists: { _, _ in
            try await Task.sleep(for: .milliseconds(2500))
            return []
        }, saveTasteNote: { _, _ in })
        let start = ContinuousClock.now
        let plan = await shelf.plan(in: context(direction), tools: tools, reason: .autonomous, line: "", queue: false)
        XCTAssertLessThan(start.duration(to: .now), .milliseconds(1600))
        XCTAssertEqual(plan.tracks.count, 8)
        XCTAssertGreaterThanOrEqual(Set(plan.tracks.map(\.primaryArtistNormalized)).count, 5)
        XCTAssertFalse(plan.isShort)
        XCTAssertEqual(plan.spokenIntro, "")
    }

    func testWaitForTheOnlySourceThatCanVouchForTheRecording() async throws {
        var direction = Direction(style: "metal")
        direction.exclusions = [.screaming]
        let shelf = try XCTUnwrap(MoodShelf(direction))
        let choices = (0..<8).map { Track.fixture(id: String($0), title: "Song \($0)", artist: "Band \($0)") }
        let tools = DJTools(searchCatalog: { _, _ in
            try await Task.sleep(for: .milliseconds(900))
            return []
        }, fetchRelated: { _, _ in XCTFail("No radio"); return [] }, searchPlaylists: { _, _ in
            try await Task.sleep(for: .milliseconds(2500))
            return choices
        }, saveTasteNote: { _, _ in })
        let start = ContinuousClock.now
        let plan = await shelf.plan(in: context(direction), tools: tools, reason: .autonomous, line: "Intro", queue: false)
        XCTAssertLessThan(start.duration(to: .now), .seconds(4))
        XCTAssertEqual(plan.tracks.count, 8)
        XCTAssertEqual(Set(plan.tracks.map(\.primaryArtistNormalized)).count, 8)
        XCTAssertEqual(plan.spokenIntro, "Intro")
        XCTAssertFalse(plan.isShort)
    }

    func testExhaustionIsNotAnOutageAndNeverWritesSpeech() async throws {
        let direction = Direction(style: "jazz")
        let shelf = try XCTUnwrap(MoodShelf(direction))
        func tools(_ wait: Bool, fails: Bool) -> DJTools {
            DJTools(searchCatalog: { _, _ in [] }, fetchRelated: { _, _ in XCTFail("No radio"); return [] },
                    searchPlaylists: { _, _ in
                if wait { try await Task.sleep(for: .seconds(4)) }
                if fails { throw URLError(.notConnectedToInternet) }
                return []
            }, saveTasteNote: { _, _ in })
        }
        let start = ContinuousClock.now
        let waiting = await shelf.plan(in: context(direction), tools: tools(true, fails: false), reason: .refill, line: "", queue: false)
        XCTAssertLessThan(start.duration(to: .now), .seconds(2))
        XCTAssertTrue(waiting.tracks.isEmpty)
        XCTAssertFalse(waiting.isShort)
        XCTAssertTrue(waiting.isLate)
        XCTAssertEqual(waiting.spokenIntro, "")
        for fails in [false, true] {
            let plan = await shelf.plan(in: context(direction), tools: tools(false, fails: fails), reason: .refill, line: "", queue: false)
            XCTAssertTrue(plan.tracks.isEmpty)
            XCTAssertEqual(plan.isShort, !fails)
            XCTAssertEqual(plan.isLate, fails)
            XCTAssertEqual(plan.spokenIntro, "")
        }
    }
}

extension RoundThreeTests {
    func testFastPlaylistDoesNotStealTheOpenerFromAnEquallySuitableFavourite() async throws {
        let direction = Direction(style: "jazz")
        let shelf = try XCTUnwrap(MoodShelf(direction))
        let favourite = try XCTUnwrap(shelf.seeds.dropFirst(5).first)
        var scene = context(direction)
        scene.taste.artistLoveAffinities = [favourite.lowercased(): 1.5]
        let list = (0..<8).map { Track.fixture(id: String($0), title: "Song \($0)", artist: "Group \($0)") }
        let tools = DJTools(searchCatalog: { artist, _ in
            guard artist == favourite else { return [] }
            try await Task.sleep(for: .milliseconds(100))
            return [.fixture(id: "mine", title: "Favourite song", artist: favourite)]
        }, fetchRelated: { _, _ in XCTFail("No radio"); return [] }, searchPlaylists: { _, _ in list },
        saveTasteNote: { _, _ in })
        let plan = await shelf.plan(in: scene, tools: tools, reason: .autonomous, line: "", queue: false)
        XCTAssertEqual(plan.tracks.first?.id, "mine")
        XCTAssertEqual(plan.tracks.count, 8)
    }
}

extension RoundThreeTests {
    func testJapaneseLyricsRequireJapaneseEvenOnAPlaylist() throws {
        let local = Track.fixture(id: "j", title: "Daybreak", artist: "A")
        let foreign = Track.fixture(id: "e", title: "Sunrise", artist: "B")
        var direction = Direction(style: "pop")
        direction.origin = "Japanese"
        direction.isSung = true
        let wordless = Track.fixture(id: "i", title: "Twilight (Instrumental)", artist: "C")
        let rows = ["j": SongFacts(language: "ja"), "e": SongFacts(language: "en"), "i": SongFacts(language: "ja")]
        XCTAssertEqual(mix([foreign, wordless, local], in: context(direction, rows: rows)), ["j"])
        direction.origin = "Belgian"
        direction.isSung = false
        XCTAssertTrue(mix([foreign], in: context(direction, rows: rows)).isEmpty)
    }

    func testSessionRuleCanWaitForAUsefulLatePlaylist() async throws {
        var direction = Direction()
        direction.limits.rules = [.distinctArtists]
        let list = (0..<8).map { Track.fixture(id: String($0), title: "Song \($0)", artist: "Group \($0)") }
        let tools = DJTools(searchCatalog: { _, _ in
            try await Task.sleep(for: .milliseconds(900))
            return []
        }, fetchRelated: { _, _ in XCTFail("No radio"); return [] }, searchPlaylists: { _, _ in
            try await Task.sleep(for: .milliseconds(2500))
            return list
        }, saveTasteNote: { _, _ in })
        let plan = await direction.limits.plan(in: context(direction), tools: tools, reason: .autonomous)
        XCTAssertEqual(plan.tracks.count, 8)
        XCTAssertFalse(plan.isShort)
        XCTAssertNil(plan.spokenIntro)
    }
}

extension RoundThreeTests {
    func testOneSongAtTheOpeningDeadlineDoesNotProveAShortage() async throws {
        var direction = Direction(style: "jazz")
        direction.exclusions = [.live]
        let shelf = try XCTUnwrap(MoodShelf(direction))
        let only = try XCTUnwrap(shelf.seeds.first)
        let tools = DJTools(searchCatalog: { artist, _ in
            artist == only ? [.fixture(id: "one", title: "Solitude", artist: only)] : []
        }, fetchRelated: { _, _ in XCTFail("No radio"); return [] }, searchPlaylists: { _, _ in
            try await Task.sleep(for: .seconds(6))
            return []
        }, saveTasteNote: { _, _ in })
        let start = ContinuousClock.now
        let plan = await shelf.plan(in: context(direction), tools: tools, reason: .autonomous, line: "", queue: false)
        XCTAssertLessThan(start.duration(to: .now), .seconds(5))
        XCTAssertEqual(plan.tracks.map(\.id), ["one"])
        XCTAssertFalse(plan.isShort)
        XCTAssertEqual(plan.spokenIntro, "")
    }
}

extension RoundThreeTests {
    func testCountryDirectoryContributesArtistsFromTheRequestedStyle() throws {
        let shelf = try XCTUnwrap(MoodShelf.request("Norwegian rock"))
        let style = try XCTUnwrap(shelf.styles.first)
        let local = ArtistHomes.artists(from: "Norwegian", style: style)
        XCTAssertFalse(local.isEmpty)
        XCTAssertTrue(Set(local.prefix(5)).isSubset(of: shelf.seeds))
        XCTAssertTrue(ArtistHomes.origins(of: "ABBA").contains("Swedish"))
    }
}

extension RoundThreeTests {
    func testOneDatedArtistMissingDoesNotCostASecondWave() async throws {
        var direction = Direction(style: "jazz")
        direction.era = "50s"
        direction.qualities = [.instrumental]
        let shelf = try XCTUnwrap(MoodShelf(direction))
        let missing = try XCTUnwrap(shelf.seeds.first)
        let tools = DJTools(searchCatalog: { artist, _ in
            try await Task.sleep(for: .milliseconds(900))
            if artist == missing { return [] }
            return (0..<3).map { n in
                Track(id: artist + String(n), uri: "", title: artist + String(n), artist: artist,
                      album: nil, durationSeconds: 240, provider: .youtubeMusic, releaseYear: 1956)
            }
        }, fetchRelated: { _, _ in XCTFail("No radio"); return [] }, searchPlaylists: { _, _ in
            try await Task.sleep(for: .milliseconds(2500))
            return []
        }, saveTasteNote: { _, _ in })
        let start = ContinuousClock.now
        let plan = await shelf.plan(in: context(direction), tools: tools, reason: .autonomous, line: "", queue: false)
        XCTAssertLessThan(start.duration(to: .now), .milliseconds(1600))
        XCTAssertEqual(plan.tracks.count, 8)
        XCTAssertGreaterThanOrEqual(Set(plan.tracks.map(\.primaryArtistNormalized)).count, 5)
    }
}
