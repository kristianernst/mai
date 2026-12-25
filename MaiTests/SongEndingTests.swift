import AVFoundation
import XCTest
@testable import Mai

final class SongEndingTests: XCTestCase {
    /// With Apple's real player, because a fake one always ends on time.
    @MainActor
    func testTheNextSongStartsWhenASongIsOver() async throws {
        let song = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: song) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let silence = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 88_200))
        silence.frameLength = silence.frameCapacity
        try AVAudioFile(forWriting: song, settings: format.settings).write(from: silence)

        let audio = AudioDirector()
        defer { audio.stopAllLocalPlayback() }
        let next = expectation(description: "The second song starts"), done = expectation(description: "The queue is empty")
        audio.onStreamItemAutoAdvanced = { finished, playing in
            XCTAssertEqual(finished, "one")
            XCTAssertEqual(playing, "two")
            next.fulfill()
        }
        audio.onStreamQueueExhausted = { finished in
            XCTAssertEqual(finished, "two")
            done.fulfill()
        }
        audio.playStreamQueue(["one", "two"].map { QueuedStreamItem(trackID: $0, url: song, headers: [:]) })
        await fulfillment(of: [next, done], timeout: 10, enforceOrder: true)
    }
}
