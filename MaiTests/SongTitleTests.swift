import XCTest
@testable import Mai

final class SongTitleTests: XCTestCase {
    func testAnEditionIsTheSameHoweverItIsWritten() {
        for spelling in ["Halo", "Hálo", "Halo (Official Audio)", "Halo [Official Video]", "Halo - Official Music Video"] {
            XCTAssertEqual(SongTitle(spelling).base, "halo", spelling)
            XCTAssertEqual(SongTitle(spelling).editions, [], spelling)
        }
        let versions = ["Live", "Live at Wembley", "Live at Roskilde", "Acoustic", "Club Remix", "Disco Remix",
                        "Sped Up", "Slowed + Reverb", "Radio Edit", "Clean", "Explicit", "Cover", "Instrumental",
                        "Karaoke", "Demo", "Nightcore", "Extended Mix", "Unplugged", "Reprise", "Mono", "Stereo"]
        let written = versions.map { SongTitle("Halo (\($0))").editions }
        XCTAssertEqual(Set(written).count, versions.count, "Two versions are taken for the same")
        for (version, editions) in zip(versions, written) {
            XCTAssertEqual(editions.count, 1, version)
            for spelling in ["Halo – \(version)", "Halo [\(version)]"] {
                XCTAssertEqual(SongTitle(spelling).base, "halo", spelling)
                XCTAssertEqual(SongTitle(spelling).editions, editions, spelling)
            }
        }
        XCTAssertEqual(SongTitle("Halo (2019 Remaster)").editions, SongTitle("Halo - Remastered 2019").editions)
        XCTAssertEqual(SongTitle("Halo (2019 Remaster)").performance, [])
    }

    func testWhichEditionARequestAccepts() {
        for (wanted, found, accepts) in [
            ("Halo", "Halo (Live)", false), ("Halo", "Halo (Part Two)", false), ("Halo 2", "Halo 3", false),
            ("Halo remastered", "Halo (2019 Remaster)", true), ("Halo 2021 Remaster", "Halo (2019 Remaster)", false),
            ("Halo live", "Halo (Live at Wembley) [Official Video]", true), ("Halo live at Brixton", "Halo (Live at Wembley)", false),
            ("Halo live", "Halo (Live Remix)", false), ("Halo radio edit", "Halo [Radio Edit]", true), ("Halo clean", "Halo (Explicit)", false)
        ] {
            XCTAssertEqual(SongTitle(wanted).acceptsEdition(of: SongTitle(found)), accepts, "\(wanted) for \(found)")
        }
    }

    func testWordsThatOnlyLookAlikeStayApart() {
        XCTAssertEqual(SongTitle("Live Forever").base, "live forever")
        XCTAssertEqual(SongTitle("Live").base, "live")
        XCTAssertNotEqual(SongTitle.fold("は"), SongTitle.fold("ば"))
        XCTAssertNotEqual(SongTitle.fold("Søren"), SongTitle.fold("Soren"))
    }

    func testNamesWithCommasStayWhole() {
        for (artist, lead) in [("Earth, Wind & Fire, The Emotions", "Earth, Wind & Fire"), ("Tyler, The Creator", "Tyler, The Creator"), ("Sammy Davis, Jr.", "Sammy Davis, Jr."),
                               ("Daft Punk, Julian Casablancas", "Daft Punk"), ("Simon & Garfunkel", "Simon & Garfunkel")] {
            XCTAssertEqual(Track.fixture(id: "a", title: "Song", artist: artist).leadArtist, lead)
        }
        XCTAssertEqual(SongTitle.credits("Tyler, The Creator, Kali Uchis"), ["tyler the creator", "kali uchis"])
        XCTAssertEqual(SongTitle.credits("Earth, Wind & Fire feat. The Emotions"), ["earth wind fire", "the emotions"])
    }
}
