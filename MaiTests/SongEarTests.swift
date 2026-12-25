import Foundation
import Synchronization
import XCTest
@testable import Mai

final class SongEarTests: XCTestCase {
    private func song(_ artist: String, _ title: String, id: String = "fixture",
                      provider: MusicProviderKind = .youtubeMusic) -> Track {
        Track(id: id, uri: "", title: title, artist: artist, album: nil, durationSeconds: 160, provider: provider)
    }

    private func makeEar(search: CatalogueEar.Search? = nil) -> CatalogueEar {
        #if os(macOS)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return CatalogueEar(url: root.appendingPathComponent("SongEar.bin"),
                            library: SongLibrary(url: root.appendingPathComponent("SongLibrary.bin")), search: search)
        #else
        return CatalogueEar(search: search)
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

    func testLyricsRequireExactArtistTitleDurationAndConsensus() {
        let track = song("Tone", "Piece")
        func classify(_ items: [(String, String, Int, Bool, Bool)]) -> Bool? {
            let rows: [[String: Any]] = items.map {
                ["artistName": $0.0, "trackName": $0.1, "duration": $0.2,
                 "instrumental": $0.3, "hasPlainLyrics": $0.4, "hasSyncedLyrics": false]
            }
            return LyricMetadata.match(try! JSONSerialization.data(withJSONObject: rows), to: track)
        }
        let yes = ("Tone", "Piece", 161, false, true)
        let no = ("Tone", "Piece", 160, true, false)
        XCTAssertEqual(classify([yes]), true)
        XCTAssertEqual(classify([no]), false)
        XCTAssertNil(classify([yes, no]))
        XCTAssertNil(classify([("Tone", "Piece", 160, true, true)]))
        XCTAssertNil(classify([("Other", "Piece", 160, false, true), ("Tone", "Piece (Live)", 160, false, true),
                               ("Tone", "Piece", 165, false, true)]))
    }

    func testBoundedLearningAndSpotifyExclusion() async throws {
        let count = Mutex(0)
        let ear = makeEar { query in
            XCTAssertEqual(query, "hard rock")
            count.withLock { $0 += 1 }
            return ["fixture": 2, "stranger": 2, "bad": 9]
        }
        let style = try XCTUnwrap(StyleBook.style(named: "hard rock"))
        let other = try XCTUnwrap(StyleBook.style(named: "blues"))
        let spotify = song("AC/DC", "Thunderstruck", provider: .spotify)
        let track = song("Unknown 101", "New song")
        await ear.learn(about: [spotify], for: style, within: .seconds(1))
        await ear.learn(about: [track], for: style, within: .zero)
        XCTAssertEqual(count.withLock { $0 }, 0)
        await ear.learn(about: [spotify, track], for: style, within: .seconds(1))
        XCTAssertEqual(count.withLock { $0 }, 1)
        XCTAssertEqual(ear.fitEvidence(of: track, to: style)?.sources, [.publicLists(2)])
        XCTAssertNil(ear.fit(of: track, to: other))
        XCTAssertNil(ear.fit(of: song("Unknown 101", "New song", id: "stranger"), to: style))
        XCTAssertNil(ear.fit(of: spotify, to: style))
        XCTAssertNil(ear.vocals(in: spotify))
        XCTAssertNil(ear.energy(in: spotify))
    }

    func testSlowLookupCannotWriteAfterDeadline() async throws {
        let ear = makeEar { _ in
            try? await Task.sleep(for: .seconds(10))
            return ["fixture": 1]
        }
        let style = try XCTUnwrap(StyleBook.style(named: "hard rock"))
        let track = song("Unknown 101", "New song")
        let start = ContinuousClock.now
        await ear.learn(about: [track], for: style, within: .milliseconds(50))
        XCTAssertLessThan(start.duration(to: .now), .seconds(1))
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNil(ear.fit(of: track, to: style))
    }
}
