import XCTest
@testable import Mai

final class ListeningLimitsTests: XCTestCase {
    private struct Language: SongKnowledge {
        var code: String?
        var year: Int?
        func facts(for track: Track) -> SongFacts? {
            XCTAssertTrue(track.provider.allowsLearning)
            return SongFacts(year: year, language: code)
        }
    }

    func testLanguageIsAboutTheSong() {
        var limits = ListeningLimits()
        limits.rules = [.danish]
        let song = Track.fixture(id: "a", title: "Winter Sunrise", artist: "Medina")
        XCTAssertFalse(limits.allows(song, knowledge: nil))
        XCTAssertFalse(limits.allows(song, knowledge: Language(code: "en")))
        XCTAssertTrue(limits.allows(song, knowledge: Language(code: "da")))
        XCTAssertFalse(limits.allows(.fixture(id: "s", title: "Jeg og dig", artist: "Medina", provider: .spotify),
                                     knowledge: Language(code: "da")))
    }

    func testARemasterIsAsOldAsTheSong() {
        let remaster = Track.sample("a", "Dreams (2004 Remaster)", by: "Fleetwood Mac", year: 2004)
        for (years, isAllowed) in [(1970...1979, true), (2000...2009, false)] {
            var limits = ListeningLimits()
            limits.years = years
            XCTAssertEqual(limits.allows(remaster, knowledge: Language(year: 1977)), isAllowed, "\(years)")
        }
    }

    func testAnythingGoesMeansAnything() {
        var limits = ListeningLimits()
        limits.rules = [.clean]
        limits.duration = 180
        limits.familiarity = .unheard
        limits.years = 1980...1989
        limits.omitted = ["a song"]
        XCTAssertNotNil(limits.hear("anything goes"))
        XCTAssertFalse(limits.active)
    }

    func testRefillDoesNotReplayAQueuedFavouriteOrAskForMore() async throws {
        var limits = ListeningLimits()
        let song = Track.fixture(id: "a", title: "North")
        limits.started(song)
        limits.familiarity = .familiar
        var taste = TasteSnapshot.newcomer
        taste.likedTracks = [song]
        var scene = DJContext.listening(taste: taste)
        scene.recentQueueHistory = [song]
        scene.direction = Direction()
        scene.direction?.limits = limits
        let tools = DJTools(searchCatalog: { _, _ in XCTFail("No network"); return [] },
                            fetchRelated: { _, _ in XCTFail("No radio"); return [] },
                            searchPlaylists: { _, _ in XCTFail("No playlists"); return [] })
        let plan = await limits.plan(in: scene, tools: tools, reason: .refill)
        XCTAssertTrue(plan.tracks.isEmpty)
        XCTAssertNil(plan.spokenIntro)
        XCTAssertTrue(plan.isShort)
    }
}
