import XCTest
@testable import Mai

final class ListeningLimitsTests: XCTestCase {
    private struct Language: SongKnowledge {
        var code: String
        func facts(for track: Track) -> SongFacts? {
            XCTAssertTrue(track.provider.allowsLearning)
            return SongFacts(language: code)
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

    func testRefillDoesNotReplayAQueuedFavouriteOrAskForMore() async throws {
        var limits = ListeningLimits()
        let song = Track.fixture(id: "a", title: "North")
        limits.started(song)
        limits.familiarity = .familiar
        let taste = TasteSnapshot(recentTracks: [], likedTracks: [song], preferenceNotes: [], bannedArtists: [],
                                  recentlySkipped: [], recentlyLoved: [], recentlyCompleted: [])
        var scene = DJContext(currentTrack: nil, recentQueueHistory: [song], taste: taste, currentVibe: .sereneSky,
                              activeDirection: nil, timeOfDayLabel: "evening")
        scene.direction = Direction()
        scene.direction?.limits = limits
        let tools = DJTools(searchCatalog: { _, _ in XCTFail("No network"); return [] },
                            fetchRelated: { _, _ in XCTFail("No radio"); return [] },
                            searchPlaylists: { _, _ in XCTFail("No playlists"); return [] }, saveTasteNote: { _, _ in })
        let plan = await limits.plan(in: scene, tools: tools, reason: .refill)
        XCTAssertTrue(plan.tracks.isEmpty)
        XCTAssertNil(plan.spokenIntro)
        XCTAssertTrue(plan.isShort)
    }
}
