import XCTest
@testable import Mai

/// Where artists come from, by Wikidata. A country is no language.
final class ArtistHomesTests: XCTestCase {
    func testKnownArtistsAreAtHome() {
        for (artist, home) in [("ABBA", "Swedish"), ("Robyn", "Swedish"), ("a-ha", "Norwegian"), ("Kygo, Selena Gomez", "Norwegian"), ("Björk", "Icelandic"), ("Kraftwerk", "German"), ("Daft Punk", "French"), ("Volbeat", "Danish"), ("MØ", "Danish"), ("U2", "Irish"), ("AC/DC", "Australian")] {
            XCTAssertTrue(ArtistHomes.origins(of: artist).contains(home), "\(artist): \(ArtistHomes.origins(of: artist))")
        }
        XCTAssertTrue(ArtistHomes.origins(of: "Nobody Has Ever Heard Of This").isEmpty)
        XCTAssertFalse(ArtistHomes.origins(of: "ABBA").contains("Danish"))
    }

    func testEveryCountryTheAppUnderstandsHasArtists() {
        for word in ["danish", "swedish", "norwegian", "finnish", "icelandic", "german", "french", "italian", "spanish", "portuguese", "brazilian", "cuban", "british", "irish", "american", "australian", "japanese", "korean", "nigerian", "jamaican", "belgian",
                     "greek", "turkish", "dutch", "canadian", "mexican", "colombian", "argentinian", "polish", "ukrainian", "indian", "south african", "ghanaian", "malian", "faroese", "austrian", "nordic", "scandinavian", "latin", "african"] {
            guard let origin = Direction.understand(word + " music")?.origin else { XCTFail("\(word) means nothing"); continue }
            XCTAssertGreaterThanOrEqual(ArtistHomes.artists(from: origin, style: nil).count, 20, origin)
        }
    }

    func testAStyleNarrowsACountryDown() throws {
        let house = ArtistHomes.artists(from: "Swedish", style: try XCTUnwrap(StyleBook.style(named: "house")))
        XCTAssertTrue(house.prefix(8).contains("Swedish House Mafia"), house.prefix(8).joined(separator: ", "))
        XCTAssertFalse(house.contains("ABBA"))
        XCTAssertTrue(ArtistHomes.artists(from: "Danish", style: try XCTUnwrap(StyleBook.style(named: "hip hop"))).count >= 8)
    }
}
