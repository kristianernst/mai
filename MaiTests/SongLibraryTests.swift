import Foundation
import XCTest
@testable import Mai

final class SongLibraryTests: XCTestCase {
    private func song(_ artist: String, _ title: String, provider: MusicProviderKind = .youtubeMusic) -> Track {
        Track(id: "fixture", uri: "", title: title, artist: artist, album: nil, durationSeconds: nil, provider: provider)
    }

    private var library: SongLibrary {
        #if os(macOS)
        SongLibrary(url: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("SongLibrary.bin"))
        #else
        SongLibrary.shared
        #endif
    }

    func testBundleAndLabels() throws {
        let library = library
        XCTAssertGreaterThan(library.count, 25_000)
        let abba = try XCTUnwrap(library.facts(for: song("ABBA", "Dancing Queen [Official Video]")))
        XCTAssertEqual(abba.year, 1976)
        XCTAssertEqual(abba.language, "en")
        XCTAssertEqual(Set(abba.genres.map(\.name)), ["disco", "pop"])
        XCTAssertTrue(abba.feels.contains { $0.name == "bright" })
        XCTAssertTrue(abba.sounds.contains { $0.name == "piano" })
        let danish = try XCTUnwrap(library.facts(for: song("Kim Larsen", "Midt om natten")))
        XCTAssertEqual(danish.language, "da")
        let funk = try XCTUnwrap(library.facts(for: song("Stevie Wonder", "Superstition")))
        XCTAssertEqual(funk.pace?.source, .catalogue)
        XCTAssertEqual(funk.energy?.source, .catalogue)
        XCTAssertEqual(funk.paceWord, "midtempo")
        XCTAssertEqual(funk.feels.map(\.name), ["playful"])
        XCTAssertEqual(library.facts(for: song("Sabrina Carpenter", "Espresso"))?.year, 2024)
    }

    func testWorkDoesNotTransferTheOriginalRecordingFacts() throws {
        let original = song("ABBA", "Dancing Queen")
        let cover = song("Cher", "Dancing Queen")
        XCTAssertEqual(library.facts(for: cover)?.year, 2018)
        // This cover has its own assessment, independent of the ABBA entry.
        XCTAssertNotEqual(library.facts(for: cover)?.pace, library.facts(for: original)?.pace)
        XCTAssertEqual(library.facts(for: cover)?.sounds, [])
        XCTAssertEqual(library.facts(for: cover)?.genres, [])
        let unknown = song("Simons", "Dancing Queen")
        XCTAssertNil(library.facts(for: unknown)?.pace)
        XCTAssertNil(library.facts(for: unknown)?.energy)
        XCTAssertEqual(library.facts(for: unknown)?.feels, [])
    }

    /// “Who sang this first?” is about the one that plays.
    func testWhichRecordingWasTheFirst() throws {
        for (artist, isThis) in [("ABBA", true), ("Cher", false)] {
            let first = try XCTUnwrap(library.original(of: song(artist, "Dancing Queen")), artist)
            XCTAssertEqual(first.artist, "abba")
            XCTAssertEqual(first.year, 1976)
            XCTAssertEqual(first.isThis, isThis, artist)
        }
        XCTAssertNil(library.original(of: song("Unknown", "Dancing Queen")))
    }

    func testEditorialLevelsKeepMeasuredSoundProvenance() throws {
        let facts = try XCTUnwrap(library.facts(for: song("Green Day", "Basket Case")))
        XCTAssertEqual(facts.paceWord, "fast")
        XCTAssertEqual(facts.energyWord, "intense")
        XCTAssertEqual(facts.pace?.source, .catalogue)
        XCTAssertEqual(facts.energy?.source, .catalogue)
        XCTAssertEqual(facts.feels.first?.source, .catalogue)
        XCTAssertEqual(facts.sounds.first?.source, .measured)
        XCTAssertEqual(facts.sounds.first?.weight, 0.65)
        XCTAssertNil(library.facts(for: song("Green Day", "Basket Case (Live)")))
        XCTAssertNil(library.facts(for: song("Green Day", "Basket Case", provider: .spotify)))
    }

    func testNewDanishSongAndWithheldFeel() throws {
        let ballad = try XCTUnwrap(library.facts(for: song("Rasmus Seebach", "Under stjernerne på himlen")))
        XCTAssertEqual(ballad.language, "da")
        XCTAssertNil(ballad.year)
        XCTAssertEqual(ballad.paceWord, "slow")
        XCTAssertEqual(ballad.energyWord, "gentle")
        XCTAssertEqual(ballad.feels.first?.name, "warm")
        let groove = try XCTUnwrap(library.facts(for: song("Daft Punk", "Voyager")))
        XCTAssertEqual(groove.energyWord, "moderate")
        XCTAssertTrue(groove.feels.isEmpty)
        let disputed = try XCTUnwrap(library.facts(for: song("Sting", "Englishman in New York")))
        XCTAssertTrue(disputed.feels.isEmpty)
        let agreed = try XCTUnwrap(library.facts(for: song("Coldplay", "Midnight")))
        XCTAssertEqual(agreed.feels.map(\.name), ["calm"])
    }

    func testUnknownSourceCannotClaimAnAssessment() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let row = Data("a|b\t2000\ten\trock\t24\t24\tcalm\t\t\tx".utf8)
        var bytes = Data("SNG1".utf8)
        bytes += [1,0,0,0, 16,0,0,0, UInt8(16 + row.count),0,0,0]
        try (bytes + row).write(to: file)
        let invalid = SongLibrary(url: file)
        XCTAssertEqual(invalid.count, 1)
        XCTAssertNil(invalid.facts(for: song("A", "B")))
    }

    func testMissingAndDisallowed() {
        XCTAssertNil(library.facts(for: song("ABBA", "Dancing Queen (Live)")))
        XCTAssertNil(library.facts(for: song("ABBA", "Dancing Queen (Radio Edit)")))
        XCTAssertNil(library.facts(for: song("ABBA", "Dancing Queen", provider: .spotify)))
        XCTAssertNil(library.facts(for: song("Unknown", "Dancing Queen")))
        XCTAssertNil(library.facts(for: song("ABBA", "Unknown")))
        XCTAssertNil(SongLibrary(url: nil).facts(for: song("ABBA", "Dancing Queen")))
    }

    func testMalformedOffsetsFailClosed() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        var bytes = Data("SNG1".utf8)
        bytes += [2,0,0,0, 20,0,0,0, 255,255,255,255, 21,0,0,0, 9]
        try bytes.write(to: file)
        XCTAssertNil(SongLibrary(url: file).facts(for: song("ABBA", "Dancing Queen")))
        try Data(bytes.prefix(12)).write(to: file, options: .atomic)
        XCTAssertEqual(SongLibrary(url: file).count, 0)
    }
}
