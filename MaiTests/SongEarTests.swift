import Foundation
import XCTest
@testable import Mai

final class SongEarTests: XCTestCase {
    private func song(_ artist: String, _ title: String, id: String = "fixture",
                      provider: MusicProviderKind = .youtubeMusic) -> Track {
        Track(id: id, uri: "", title: title, artist: artist, album: nil, durationSeconds: 160, provider: provider)
    }

    private func makeEar() -> CatalogueEar {
        #if os(macOS)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return CatalogueEar(url: root.appendingPathComponent("SongEar.bin"),
                            library: SongLibrary(url: root.appendingPathComponent("SongLibrary.bin")))
        #else
        return CatalogueEar()
        #endif
    }

    func testBookIsClosedAndHasExamples() throws {
        XCTAssertGreaterThan(StyleBook.all.count, 300)
        for style in StyleBook.all {
            XCTAssertEqual(StyleBook.style(named: style.name), style)
            XCTAssertFalse(StyleBook.artists(for: style).isEmpty, style.name)
            for name in style.near + style.parents {
                XCTAssertNotNil(StyleBook.style(named: name), name)
                XCTAssertNotEqual(name, style.name)
            }
        }
        let beats = try XCTUnwrap(StyleBook.style(named: "lofi"))
        XCTAssertTrue(beats.traits.contains { $0.kind == .instrumental && $0.strength == 1 })
        let rock = try XCTUnwrap(StyleBook.style(named: "hård rock"))
        XCTAssertTrue(StyleBook.artists(for: rock).contains("AC/DC"))
        XCTAssertEqual(rock.parents, ["rock"])
    }

    func testWholeWordsAndOriginalRanges() {
        let cases: [(String, String, Range<Int>)] = [
            ("spil lidt hård rock", "hard rock", 2..<4),
            ("play liquid drum and bass", "liquid drum and bass", 1..<5),
            ("lidt liquid D&B", "liquid drum and bass", 1..<3),
            ("lo-fi beats to study to", "lo-fi", 0..<2),
            ("lofi hip-hop", "lo-fi", 0..<2),
            ("noget melodisk techno", "melodic techno", 1..<3),
            ("KAN JEG FÅ DØDSMETAL", "death metal", 3..<4),
            ("r & b", "r&b", 0..<3),
            ("rock 'n' roll", "rock and roll", 0..<3),
            ("giv mig BOOM BAP", "boom bap", 2..<4),
            ("spil kun klaver", "solo piano", 1..<3),
            ("dub reggae", "dub", 0..<2),
            ("akustisk soul", "acoustic soul", 0..<2),
            ("jùjú music", "jùjú", 0..<2),
        ]
        for (request, name, range) in cases {
            let hits = StyleBook.find(in: request.components(separatedBy: " "))
            XCTAssertEqual(hits.map(\.style.name), [name], request)
            XCTAssertEqual(hits.first?.range, range, request)
        }
        XCTAssertEqual(StyleBook.find(in: ["rock", "and", "hard", "rock"]).map(\.style.name), ["hard rock", "rock"])
        XCTAssertTrue(StyleBook.find(in: ["Fast", "Car", "by", "Tracy", "Chapman"]).isEmpty)
        XCTAssertTrue(StyleBook.find(in: ["Hardrocker", "popping", "jazzy"]).isEmpty)
    }

    func testRecordingArtistAndAbstention() throws {
        let ear = makeEar()
        let rock = try XCTUnwrap(StyleBook.style(named: "hard rock"))
        let hit = try XCTUnwrap(ear.fitEvidence(of: song("AC/DC", "Back In Black"), to: rock))
        XCTAssertGreaterThan(hit.judgement.value, 0.5)
        XCTAssertTrue(hit.sources.contains(.recording) || hit.sources.contains(.release))
        let artist = try XCTUnwrap(ear.fitEvidence(of: song("AC/DC", "A new single"), to: rock))
        XCTAssertEqual(artist.sources, [.artist])
        XCTAssertGreaterThan(artist.judgement.value, 0.5)
        XCTAssertLessThan(try XCTUnwrap(ear.fit(of: song("B.B. King", "The Thrill Is Gone"), to: rock)).value, 0.5)
        XCTAssertNil(ear.fit(of: song("unknown 101", "New Song"), to: rock))
        XCTAssertNil(ear.vocals(in: song("unknown 101", "New Song")))
        XCTAssertNil(ear.pace(in: song("unknown 101", "New Song")))
        XCTAssertEqual(ear.energy(in: song("Green Day", "Basket Case"))?.sources, [.editorial])
        XCTAssertNil(ear.pace(in: song("Green Day", "Basket Case (Live)")))
    }

    func testInstrumentAloneDoesNotExcludeAGenreOrPromiseNoVoice() throws {
        let ear = makeEar()
        let pianist = song("George Winston", "A new single")
        let piano = try XCTUnwrap(StyleBook.style(named: "solo piano"))
        let genre = try XCTUnwrap(StyleBook.style(named: "jazz"))
        XCTAssertGreaterThan(try XCTUnwrap(ear.fit(of: pianist, to: piano)).value, 0.5)
        XCTAssertNil(ear.fit(of: pianist, to: genre))
        XCTAssertNil(ear.vocals(in: pianist))
    }

    func testCachedFactsRespectCreditEditionAndProvider() throws {
        let ear = makeEar()
        let hit = song("ABBA", "Dancing Queen")
        let style = try XCTUnwrap(StyleBook.style(named: "pop"))
        XCTAssertNotNil(ear.fit(of: hit, to: style))
        XCTAssertNil(ear.vocals(in: song(hit.artist, hit.title, provider: .spotify)))
        XCTAssertNil(ear.vocals(in: song("Unknown 101", hit.title)))
        XCTAssertEqual(ear.vocals(in: song(hit.artist, hit.title + " (Instrumental)"))?.value, 0)
        XCTAssertGreaterThan(try XCTUnwrap(ear.vocals(in: hit)).value, 0.5)
        let other = song("Unknown 101", "New Song", id: "other")
        XCTAssertNil(ear.fit(of: other, to: style))
        ear.observe([other.id: 1], for: style)
        XCTAssertEqual(ear.fitEvidence(of: other, to: style)?.sources, [.publicLists(1)])
        XCTAssertNil(ear.fit(of: song(other.artist, other.title, id: "different"), to: style))
    }

    func testVocalsAndEditions() throws {
        let ear = makeEar()
        XCTAssertGreaterThan(try XCTUnwrap(ear.vocals(in: song("ABBA", "Dancing Queen"))).value, 0.5)
        XCTAssertEqual(ear.vocals(in: song("ABBA", "Dancing Queen (Instrumental)"))?.value, 0)
        XCTAssertLessThan(try XCTUnwrap(ear.vocals(in: song("jinsang", "New Beat"))).value, 0.5)
        XCTAssertNil(ear.vocals(in: song("jinsang, Guest", "New Beat")))
        XCTAssertNil(ear.vocals(in: song("jinsang", "New Beat (feat. Guest)")))
        let vocal = try XCTUnwrap(ear.voiceEvidence(in: song("Nujabes", "Feather")))
        XCTAssertTrue(vocal.sources.contains(.credit))
        XCTAssertGreaterThan(vocal.judgement.value, 0.5)
        XCTAssertFalse(ear.voiceEvidence(in: song("Nujabes", "Feather (Live)"))?.sources.contains(.credit) ?? false)
    }

    /// Apple Music says itself whether a song has words, and what is Christmas music.
    func testWhatTheServiceSaysCounts() throws {
        let ear = makeEar()
        let beat = song("jinsang", "New Beat"), hymn = song("unknown 101", "Bells", id: "hymn")
        XCTAssertLessThan(try XCTUnwrap(ear.vocals(in: beat)).value, 0.5)
        ear.observe([(beat.id, [], true), (hymn.id, ["Christmas: Pop"], true)])
        XCTAssertGreaterThan(try XCTUnwrap(ear.vocals(in: beat)).value, 0.5, "A voice was sampled")
        XCTAssertTrue(ear.isChristmas(hymn.id))
        XCTAssertFalse(ear.isChristmas(beat.id))
    }

    /// “No jazz” takes out what Apple files under jazz. It calls Slayer pop, so what the phone knows counts as well,
    /// but one weak clue doesn't: Taylor Swift began with country, and “Blank Space” isn't.
    func testWhatGoesWhenAStyleHasToStayOut() throws {
        let ear = CatalogueEar.shared
        func goes(_ artist: String, _ title: String, as genres: [String]?, without style: String) throws -> Bool {
            let track = song(artist, title, id: UUID().uuidString)
            if let genres { ear.observe([(track.id, genres, true)]) }
            return ear.isKind(of: try XCTUnwrap(StyleBook.style(named: style)), track)
        }
        for (artist, title, genres, style) in [
            ("Unknown 101", "Quiet Street", ["Jazz", "Music"], "jazz"), ("Unknown 101", "Quiet Street", ["Hard Bop"], "jazz"), ("Unknown 101", "Quiet Street", ["Hip-Hop/Rap"], "hip hop"),
            ("Unknown 101", "Quiet Street", ["R&B/Soul"], "soul"), ("Unknown 101", "Quiet Street", ["R&B/Soul"], "r&b"), ("Unknown 101", "Bells", ["Christmas: Pop"], "christmas"),
            ("Slayer", "Angel of Death", ["Pop"], "metal"), ("Miles Davis", "Freddie Freeloader", nil, "jazz"), ("Unknown 101, Miles Davis", "Duet", ["Pop"], "jazz"), ("Unknown 101", "Duet (feat. Johnny Cash)", ["Pop"], "country")
        ] as [(String, String, [String]?, String)] {
            XCTAssertTrue(try goes(artist, title, as: genres, without: style), "\(artist) – \(title), \(genres ?? []), without \(style)")
        }
        for (artist, title, genres, style) in [
            ("Taylor Swift", "Blank Space", ["Pop"], "country"), ("Unknown 101", "Quiet Street", ["Pop"], "jazz"), ("Unknown 101", "Quiet Street", ["Jazz"], "bebop"), ("Unknown 101", "Country House", ["Alternative"], "country"),
            ("Metallica", "One", ["Metal", "Rock"], "country")
        ] {
            XCTAssertFalse(try goes(artist, title, as: genres, without: style), "\(artist) – \(title), \(genres), without \(style)")
        }
    }

    func testSpotifysSongsAreNeverJudged() throws {
        let ear = makeEar()
        let style = try XCTUnwrap(StyleBook.style(named: "hard rock"))
        let spotify = song("AC/DC", "Thunderstruck", provider: .spotify)
        ear.observe([spotify.id: 2], for: style)
        XCTAssertNil(ear.fit(of: spotify, to: style))
        XCTAssertNil(ear.vocals(in: spotify))
        XCTAssertNil(ear.energy(in: spotify))
    }
}
