import XCTest
@testable import Mai

final class SongFactsTests: XCTestCase {
    func testWhatIsUnknownStaysUnsaid() {
        let slow = SongFacts(pace: .init(value: 0, source: .measured))
        XCTAssertEqual(slow.paceWord, "slow")
        XCTAssertNil(slow.energyWord)
        XCTAssertEqual(SongFacts(energy: .init(value: 0.7, source: .catalogue)).energyWord, "intense")
    }

    func testArtistFallbackIsExplicit() {
        func facts(_ provider: MusicProviderKind) -> SongFacts? {
            CrateKnowledge().facts(for: Track(id: "1", uri: "", title: "Unknown", artist: "Miles Davis",
                                              album: nil, durationSeconds: nil, provider: provider))
        }
        XCTAssertEqual(facts(.youtubeMusic)?.genres.first?.source, .artist)
        XCTAssertNil(facts(.youtubeMusic)?.pace)
        XCTAssertNil(facts(.spotify))
    }
}
