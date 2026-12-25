import XCTest
@testable import Mai

final class SongIdentityTests: XCTestCase {
    private func song(_ title: String, _ id: String = "upload", artist: String = "Beyoncé",
                      seconds: Double? = 245, provider: MusicProviderKind = .youtubeMusic) -> Track {
        Track(id: id, uri: "", title: title, artist: artist, album: nil, durationSeconds: seconds, provider: provider)
    }

    func testTitleAndPurposeMatrix() {
        let studio = song("Halo", "original")
        for spelling in ["Hálo", "Halo (Official Audio)", "Halo [Official Video]", "Halo - Official Music Video"] {
            let other = song(spelling, artist: "Beyonce")
            XCTAssertEqual(SongIdentity.compare(studio, other), .likelySameRecording)
            XCTAssertEqual(SongIdentity.cooldownKey(for: studio), SongIdentity.cooldownKey(for: other))
            XCTAssertNotEqual(SongIdentity.heartKey(for: studio), SongIdentity.heartKey(for: other))
        }
        let versions = ["Live", "Live at Wembley", "Live at Roskilde", "Acoustic", "Club Remix", "Disco Remix",
                        "Sped Up", "Slowed + Reverb", "Radio Edit", "Clean", "Explicit", "Cover", "Instrumental",
                        "Karaoke", "Demo", "Nightcore", "Extended Mix", "Unplugged", "Reprise", "Mono", "Stereo"]
        for version in versions {
            let a = song("Halo (\(version))")
            let b = song("Halo – \(version)", "alternate")
            XCTAssertEqual(SongIdentity.compare(a, b), .likelySameRecording, version)
            XCTAssertEqual(SongIdentity.compare(studio, a), .anotherVersion, version)
            XCTAssertNotEqual(SongIdentity.cooldownKey(for: studio), SongIdentity.cooldownKey(for: a))
            XCTAssertFalse(SongIdentity.acceptsEdition(requested: "Halo", candidate: a))
            for other in versions where other != version {
                XCTAssertEqual(SongIdentity.compare(a, song("Halo [\(other)]", other)), .anotherVersion)
            }
        }
        XCTAssertEqual(SongIdentity.compare(studio, song("Halo (Part Two)")), .different)
        XCTAssertEqual(SongIdentity.compare(studio, song("Halo", artist: "Somebody Else")), .possibleCover)
    }

    func testReissueCooldownAndRequests() {
        let cut = song("Halo (2019 Remaster)")
        XCTAssertEqual(SongIdentity.compare(cut, song("Halo - Remastered 2019", "2")), .likelySameRecording)
        XCTAssertEqual(SongIdentity.compare(cut, song("Halo (2021 Remaster)", "2")), .anotherVersion)
        XCTAssertEqual(SongIdentity.cooldownKey(for: cut), SongIdentity.cooldownKey(for: song("Halo")))
        XCTAssertTrue(SongIdentity.acceptsEdition(requested: "Halo remastered", candidate: cut))
        XCTAssertFalse(SongIdentity.acceptsEdition(requested: "Halo 2021 Remaster", candidate: cut))
        let live = song("Halo (Live at Wembley) [Official Video]")
        XCTAssertTrue(SongIdentity.acceptsEdition(requested: "Halo live", candidate: live))
        XCTAssertFalse(SongIdentity.acceptsEdition(requested: "Halo live at Brixton", candidate: live))
        XCTAssertFalse(SongIdentity.acceptsEdition(requested: "Halo live", candidate: song("Halo (Live Remix)")))
        XCTAssertTrue(SongIdentity.acceptsEdition(requested: "Halo radio edit", candidate: song("Halo [Radio Edit]")))
        XCTAssertFalse(SongIdentity.acceptsEdition(requested: "Halo clean", candidate: song("Halo (Explicit)")))
        XCTAssertFalse(SongIdentity.acceptsEdition(requested: "Halo", candidate: song("Halo (Part Two)")))
        XCTAssertFalse(SongIdentity.acceptsEdition(requested: "Halo 2", candidate: song("Halo 3")))
        XCTAssertEqual(SongTitle("Live Forever").base, "live forever")
        XCTAssertEqual(SongTitle("Live").base, "live")
        XCTAssertNotEqual(SongTitle.fold("は"), SongTitle.fold("ば"))
        XCTAssertNotEqual(SongTitle.fold("Søren"), SongTitle.fold("Soren"))
    }

    func testOffersAndConflictingEvidence() {
        let track = song("Halo")
        XCTAssertEqual(SongIdentity.compare(track, track), .sameOffer)
        XCTAssertNotEqual(SongIdentity.heartKey(for: track), SongIdentity.heartKey(for: song("Halo", "UPLOAD")))
        XCTAssertEqual(SongIdentity.compare(track, song("Halo", "2", seconds: 248)), .unknown)
        XCTAssertEqual(SongIdentity.compare(track, song("Halo", "2", seconds: 247)), .likelySameRecording)
        XCTAssertEqual(SongIdentity.compare(song("Halo (feat. A)"), song("Halo", "2", artist: "Beyoncé, A")), .likelySameRecording)
        XCTAssertEqual(SongIdentity.compare(song("Halo (feat. A)"), song("Halo (feat. B)")), .unknown)
        XCTAssertEqual(SongIdentity.compare(song(""), song("")), .unknown)
        let spotify = song("Halo", provider: .spotify)
        XCTAssertEqual(SongIdentity.compare(track, spotify), .unknown)
        XCTAssertNil(SongIdentity.heartKey(for: spotify))
        XCTAssertNil(SongIdentity.cooldownKey(for: spotify))
        XCTAssertFalse(SongIdentity.acceptsEdition(requested: "Halo", candidate: spotify))
    }

    func testNamesWithCommasStayWhole() {
        for (artist, lead) in [("Earth, Wind & Fire, The Emotions", "Earth, Wind & Fire"), ("Tyler, The Creator", "Tyler, The Creator"), ("Sammy Davis, Jr.", "Sammy Davis, Jr."),
                               ("Daft Punk, Julian Casablancas", "Daft Punk"), ("Simon & Garfunkel", "Simon & Garfunkel")] {
            XCTAssertEqual(Track.fixture(id: "a", title: "Song", artist: artist).leadArtist, lead)
        }
    }
}
