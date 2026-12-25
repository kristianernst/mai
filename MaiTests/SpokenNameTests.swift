@preconcurrency import AVFoundation
import Foundation
import Speech
import XCTest
@testable import Mai

final class SpokenNameTests: XCTestCase {
    private let names = SpokenName(hints: [
        "Juju", "Kavinsky", "Nightcall", "Beach House", "Bon Iver", "Björk", "Röyksopp",
        "CHVRCHES", "Nik & Jay", "deadmau5", "The Weeknd", "Rasmus Seebach"
    ])

    func testArtistAndSongSpellingOnlyWithinTheRequest() {
        for (spoken, shown) in [
            ("Play Night Call", "Play Nightcall"),
            ("Juju, play Royksopp!", "Juju, play Röyksopp!"),
            ("No, I said Bjork.", "No, I said Björk."),
            ("Spil noget med Nik and Jay", "Spil noget med Nik & Jay"),
            ("More by churches", "More by CHVRCHES"),
            ("Noget med dead mouse", "Noget med deadmau5"),
            ("play the weekend", "play The Weeknd"),
            ("play Nightcall by Kovinsky", "play Nightcall by Kavinsky")
        ] {
            let result = names.resolve(.init(text: spoken, confidence: 0.3))
            XCTAssertEqual(result.text, shown)
            XCTAssertNotNil(result.correction, spoken)
        }
    }

    func testAlternativeMustAgreeOnTheRequestAndBeUnambiguous() {
        let alternative = "Put on Bon Iver."
        let guess = SpeechGuess(text: "Put on believer", alternatives: [alternative], confidence: 0.4)
        XCTAssertEqual(names.resolve(guess).text, "Put on Bon Iver")
        for uncertain in [
            SpeechGuess(text: guess.text, alternatives: [alternative], confidence: 0.96),
            SpeechGuess(text: guess.text, alternatives: [alternative]),
            SpeechGuess(text: guess.text, alternatives: ["more by Bon Iver"], confidence: 0.4),
            SpeechGuess(text: "Put on Bon Iver", alternatives: ["Put on believer"], confidence: 0.2)
        ] {
            XCTAssertEqual(names.resolve(uncertain).text, uncertain.text)
        }
        let ambiguous = SpokenName(hints: ["Kavinsky", "Kavinski"])
        let input = SpeechGuess(text: "Play Kovinsky", alternatives: ["Play Kavinsky", "Play Kavinski"], confidence: 0.2)
        XCTAssertEqual(ambiguous.resolve(input).text, input.text)
        XCTAssertEqual(ambiguous.resolve(.init(text: input.text, confidence: 0.2)).text, input.text)
    }

    func testNoISaidCanRejectTheLastCorrection() throws {
        let first = names.resolve(.init(text: "Play Kovinsky", confidence: 0.3))
        let previous = try XCTUnwrap(first.correction)
        XCTAssertEqual(previous.heard, "Kovinsky")
        XCTAssertEqual(previous.shown, "Kavinsky")
        let retry = SpeechGuess(text: "No, I said Kovinsky", confidence: 0.3)
        XCTAssertEqual(names.resolve(retry, previous: previous).text, retry.text)
        XCTAssertEqual(names.resolve(.init(text: "Nej jeg sagde Bjork"), previous: previous).text, "Nej jeg sagde Björk")
        XCTAssertEqual(names.resolve(.init(text: "Play Kovinsky", confidence: 0.3), previous: previous).text, first.text)
    }

    func testNoNameInsertionEvenWhenAnAlternativeContainsAFavourite() {
        for text in [
            "something for the beach", "Play the beach", "Play some house", "make it slower", "Play my mix",
            "play something by the same band", "play something for the weekend", "No, I said slower",
            "play a bit of piano", "I like churches", "Who sings churches?", "Who sings this?",
            "play it in the kitchen", "play something like that but faster", "turn it down",
            "play something for my mum", "spil noget pop", "noget med guitar", "spil den igen",
            "I don't want to live anymore", "don't play Kovinsky", "play Kovinsky and then stop"
        ] {
            let result = names.resolve(.init(text: text, alternatives: ["Play Beach House", "Spil noget med Nik & Jay"], confidence: 0.1))
            XCTAssertEqual(result.text, text)
            XCTAssertNil(result.correction)
        }
    }

    func testLanguageEvidenceAndSingleLanguageFallbacks() {
        let en = Locale(identifier: "en_US"), gb = Locale(identifier: "en_GB"), da = Locale(identifier: "da_DK")
        XCTAssertEqual(SpeechTranscription.locales(installed: [], current: en), [])
        XCTAssertEqual(SpeechTranscription.locales(installed: [da], current: en), [da])
        XCTAssertEqual(SpeechTranscription.locales(installed: [en], current: da), [en])
        XCTAssertEqual(SpeechTranscription.locales(installed: [da, en, gb], current: gb), [gb, da])
        XCTAssertEqual(SpeechTranscription.locales(installed: [en, da], current: da), [da, en])
        let dk = SpeechGuess(text: "Spil Radiohead", confidence: 0.88)
        XCTAssertEqual(names.resolve(.init(text: "Spell hit"), danish: dk).text, dk.text)
        let english = SpeechGuess(text: "Play my mix", confidence: 0.95)
        XCTAssertEqual(names.resolve(english, danish: dk).text, english.text)
        XCTAssertEqual(names.resolve(english, danish: .init(text: "Spil")).text, english.text)
        XCTAssertEqual(names.resolve(.init(text: "Spell hit"), danish: .init(text: "Bilerne")).text, "Spell hit")
    }

    func testClosingBeforeTheFirstBufferDoesNotWaitForResults() throws {
        let model = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000,
                                                channels: 1, interleaved: true))
        let (_, input) = AsyncStream<AnalyzerInput>.makeStream()
        let feed = SpeechFeed(format: model, input: input)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: model, frameCapacity: 512))
        feed.append(buffer)
        XCTAssertFalse(feed.finish())
        buffer.frameLength = 512
        feed.append(buffer)
        XCTAssertFalse(feed.finish())
    }

    func testHintsGiveTitlesSpaceAndExcludeSpotify() {
        let near: [Track] = [
            .fixture(id: "1", title: "Nightcall", artist: "Kavinsky, Lovefoxxx"),
            .fixture(id: "2", title: "Private", artist: "Blocked", provider: .spotify)
        ]
        let loved: [Track] = [.fixture(id: "3", title: "Maria También", artist: "Khruangbin")]
        let recent = (0..<200).map { Track.fixture(id: "r\($0)", title: "Title \($0)", artist: "Artist \($0)") }
        let hints = SpokenHints.make(near: near, loved: loved, recent: near + recent, familiar: ["KAVINSKY"])
        XCTAssertEqual(Array(hints.prefix(5)), ["Juju", "Kavinsky", "Nightcall", "Khruangbin", "Maria También"])
        XCTAssertFalse(hints.contains("Private"))
        XCTAssertFalse(hints.contains("Blocked"))
        XCTAssertTrue(hints.contains("Title 0"))
        XCTAssertEqual(hints.count, 100)
        XCTAssertEqual(Set(hints.map { $0.lowercased() }).count, 100)
    }

    func testDanishVerbKeepsTheEnglishName() {
        let local = SpokenName(hints: [])
        let heard = SpeechGuess(text: "Spil Hot ni", confidence: 0.26)
        let english = SpeechGuess(text: "Spell Houdini", confidence: 0.58)
        let result = local.resolve(english, danish: heard)
        XCTAssertEqual(result.text, "Spil Houdini")
        XCTAssertEqual(result.correction?.heard, "Hot ni")
        XCTAssertEqual(local.resolve(english, danish: .init(text: "Spil Hot ni", confidence: 0.91)).text, "Spil Hot ni")
        XCTAssertEqual(local.resolve(.init(text: "Spell Adele", confidence: 0.92), danish: heard).text, heard.text)
        let romance = SpeechGuess(text: "Bad romance", confidence: 0.42)
        let fragment = SpeechGuess(text: "Spil Rance", alternatives: ["Spil romance"], confidence: 0.2)
        XCTAssertEqual(local.resolve(romance, danish: fragment).text, "Spil Bad romance")
        XCTAssertEqual(local.resolve(romance, danish: .init(text: fragment.text, confidence: 0.2)).text, fragment.text)
    }

    func testMissingNameNeedsAnIndependentConfidentReading() {
        let trigger = SpeechGuess(text: "Play", confidence: 0.65)
        XCTAssertEqual(names.resolve(trigger, danish: .init(text: "Spil noget", confidence: 0.95)).text, "Spil noget")
        XCTAssertEqual(names.resolve(trigger, danish: .init(text: "Danse i måneskin", confidence: 0.96)).text, "Play Danse i måneskin")
        for words in ["Don't play this", "Stop it", "Call Lele", "No, I said", "Turn it down"] {
            XCTAssertEqual(names.resolve(trigger, danish: .init(text: words, confidence: 0.95)).text, trigger.text)
        }
        XCTAssertEqual(names.resolve(trigger, danish: .init(text: "Danse i måneskin", confidence: 0.24)).text, trigger.text)
    }

    func testUnreliableNamesAskForAnotherTry() {
        let en = SpeechGuess(text: "Spell long", confidence: 0.11)
        let da = SpeechGuess(text: "Spil Morten", alternatives: ["Morten", "Spil Morten Dahl"], confidence: 0.40)
        XCTAssertEqual(names.resolve(en, danish: da).text, "")
        XCTAssertEqual(names.resolve(.init(text: "Spell lollipop", confidence: 0.52),
                                     danish: .init(text: da.text, alternatives: ["Spil", "Spil Morten pop"], confidence: 0.44)).text, "")
        XCTAssertEqual(names.resolve(.init(text: "Call Lele", alternatives: ["Thoughtless"], confidence: 0.11)).text, "")
        XCTAssertEqual(names.resolve(.init(text: "Call Me", confidence: 0.22)).text, "Call Me")
        XCTAssertEqual(names.resolve(.init(text: "Call Lele", confidence: 0.9)).text, "Call Lele")
        XCTAssertEqual(names.resolve(.init(text: "Spell Morten", confidence: 0.5), danish: da).text, da.text)
        XCTAssertEqual(SpokenName(hints: ["Morten"]).resolve(en, danish: da).text, da.text)
        XCTAssertEqual(names.resolve(en, danish: .init(text: da.text, confidence: 0.95)).text, da.text)
    }

    func testExistingSearchMustAgreeOnOneNameAndTheRightSlot() {
        func fix(_ text: String, _ query: String, artists: [String] = [], titles: [String] = []) -> String? {
            SpokenName.confirmed(text, query: query, artists: artists, titles: titles)?.text
        }
        let neil = ["Neil Young", "Neil Sedaka", "Neil Young"]
        XCTAssertEqual(fix("Noget med Neil Ong", "Neil Ong", artists: neil), "Noget med Neil Young")
        XCTAssertEqual(fix("Play Black Bird!", "Black Bird", titles: ["Blackbird (Remastered 2009)", "Blackbird"]), "Play Blackbird!")
        XCTAssertEqual(fix("Noget med Kraftværk", "Kraftværk", artists: ["Kraftwerk", "Kraftwerk"]), "Noget med Kraftwerk")
        XCTAssertNil(fix("Noget med Neil Ong", "Old query", artists: neil))
        XCTAssertNil(fix("Who sings Neil Ong", "Neil Ong", artists: neil))
        XCTAssertNil(fix("Noget med Neil Ong", "Neil Ong", titles: neil))
        XCTAssertNil(fix("Play Neil Ong", "Neil Ong", artists: ["Neil Young"]))
        XCTAssertNil(fix("Play Neil Ong", "Neil Ong", artists: ["Neil Young"], titles: ["Neil Young"]))
        XCTAssertNil(fix("Play the beach", "the beach", artists: ["Beach House", "Beach House"]))
        XCTAssertNil(fix("No, I said Neil Ong", "Neil Ong", artists: neil))
        XCTAssertNil(fix("Play Kovinsky", "Kovinsky", artists: ["Kavinsky", "Kavinsky", "Kovinski", "Kovinski"]))
    }

    #if os(iOS)
    @MainActor
    func testCatalogueConfirmationDoesNotReadSpotifyOrChangeTheWordsTwice() {
        let input = OnDeviceSpeechInput()
        let spotify = (0...1).map { Track.fixture(id: "s\($0)", artist: "Neil Young", provider: .spotify) }
        let songs = (0...1).map { Track.fixture(id: "y\($0)", artist: "Neil Young") }
        XCTAssertNil(input.confirm("Noget med Neil Ong", query: "Neil Ong", results: spotify))
        XCTAssertEqual(input.confirm("Noget med Neil Ong", query: "Neil Ong", results: songs), "Noget med Neil Young")
        XCTAssertNil(input.confirm("Noget med Neil Ong", query: "Neil Ong", results: songs))
    }
    #endif
}
