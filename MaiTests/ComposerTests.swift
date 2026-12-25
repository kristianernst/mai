import XCTest
@testable import Mai

@MainActor
final class ComposerTests: XCTestCase {
    func testReturnSendsWhatWasThereWhereverTheCursorIs() {
        XCTAssertEqual(ComposerEdit(from: "play jazz", to: "play jazz\n"), .init(text: "play jazz", sends: true))
        XCTAssertEqual(ComposerEdit(from: "play jazz", to: "play\n jazz"), .init(text: "play jazz", sends: true))
        XCTAssertEqual(ComposerEdit(from: "", to: "\n"), .init(text: "", sends: true))
    }

    func testTypingAndDeletingOnlyChangeTheText() {
        XCTAssertEqual(ComposerEdit(from: "play jaz", to: "play jazz"), .init(text: "play jazz", sends: false))
        XCTAssertEqual(ComposerEdit(from: "play jazz", to: ""), .init(text: "", sends: false))
    }

    func testPastedLinesBecomeOneRequestAndWaitForSend() {
        XCTAssertEqual(ComposerEdit(from: "", to: "Instant Crush\nDaft Punk\n"), .init(text: "Instant Crush Daft Punk", sends: false))
        XCTAssertEqual(ComposerEdit(from: "play ", to: "play Nightcall\n"), .init(text: "play Nightcall", sends: false))
        XCTAssertEqual(ComposerEdit(from: "", to: "a\r\nb"), .init(text: "a b", sends: false))
    }

    func testTimerNoteRoundsUpAndNeverReadsZero() {
        let now = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(PlaybackLimit.note(until: now.addingTimeInterval(1500), now: now), "25 min")
        XCTAssertEqual(PlaybackLimit.note(until: now.addingTimeInterval(1441), now: now), "25 min")
        XCTAssertEqual(PlaybackLimit.note(until: now.addingTimeInterval(20), now: now), "1 min")
        XCTAssertEqual(PlaybackLimit.note(until: now.addingTimeInterval(-3), now: now), "1 min")
        XCTAssertEqual(PlaybackLimit.note(until: nil, now: now), "Last song")
    }
}
