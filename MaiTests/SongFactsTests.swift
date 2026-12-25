import XCTest
@testable import Mai

final class SongFactsTests: XCTestCase {
    func testEvidenceAndUnknownsSurviveCoding() throws {
        let genres: [SongFacts.Label] = [.init(name: "pop", weight: 0.8, source: .catalogue),
                                         .init(name: "soul", weight: 0.6, source: .artist)]
        let facts = SongFacts(genres: genres, pace: .init(value: 0, source: .measured))
        XCTAssertEqual(try JSONDecoder().decode(SongFacts.self, from: JSONEncoder().encode(facts)), facts)
        XCTAssertNil(facts.energy)
        XCTAssertEqual(facts.paceWord, "slow")
        XCTAssertNil(facts.energyWord)
        XCTAssertEqual(SongFacts(energy: .init(value: 0.7, source: .catalogue)).energyWord, "intense")
        XCTAssertLessThan(SongFacts.Source.artist, .catalogue)
        XCTAssertLessThan(SongFacts.Source.measured, .listener)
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
