import AVFoundation
import MediaPlayer
import XCTest
@testable import Mai

/// What Juju's own player does with songs, voices and iOS, with Apple's real players.
@MainActor
final class AudioDirectorTests: XCTestCase {
    private var files: [URL] = []

    override func tearDown() async throws {
        for file in files { try? FileManager.default.removeItem(at: file) }
        files = []
    }

    private func silence(for seconds: Double) throws -> URL {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).caf")
        files.append(file)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let silence = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(44_100 * seconds)))
        silence.frameLength = silence.frameCapacity
        try AVAudioFile(forWriting: file, settings: format.settings).write(from: silence)
        return file
    }

    private func wait(until isTrue: () -> Bool) async throws { for _ in 0..<100 where !isTrue() { try await Task.sleep(for: .milliseconds(20)) } }

    // MARK: - Songs

    func testChangesToTheQueueLeaveTheRightSongNext() throws {
        let file = try silence(for: 5), audio = AudioDirector()
        defer { audio.stopAllLocalPlayback() }
        func songs(_ names: String) -> [QueuedStreamItem] { names.map { QueuedStreamItem(trackID: String($0), url: file, headers: [:]) } }
        audio.playStreamQueue(songs("ABC"))
        audio.removeQueuedItem(trackID: "B")
        XCTAssertFalse(audio.advanceToQueuedItemIfMatching(trackID: "B"), "It was taken out")
        XCTAssertEqual(audio.currentStreamID, "A")
        XCTAssertTrue(audio.advanceToQueuedItemIfMatching(trackID: "C"))
        XCTAssertEqual(audio.currentStreamID, "C")
        audio.enqueueStreamItem(songs("D")[0])
        audio.replaceUpcomingStreamItems(songs("EF"))
        XCTAssertEqual(audio.currentStreamID, "C", "The song that's on goes on")
        for next in ["E", "F"] {
            XCTAssertTrue(audio.advanceToQueuedItemIfMatching(trackID: next))
            XCTAssertEqual(audio.currentStreamID, next)
        }
    }

    // MARK: - Voices

    @MainActor private final class Line {
        private(set) var isDone = false
        /// Up to where it waits, all of it happens at once.
        func begin(_ sound: Data, with audio: AudioDirector) {
            Task.immediate {
                try await audio.playVoiceAudioData(sound) { _ in }
                isDone = true
            }
        }
    }

    /// The player says that a line is over a moment before Juju hears of it. A new line may begin in between.
    func testALineThatIsOverDoesNotEndTheNextOne() async throws {
        let audio = AudioDirector(), short = try Data(contentsOf: silence(for: 0.2)), long = try Data(contentsOf: silence(for: 3))
        let next = Line()
        var hasBegun = false
        let first = Task { try await audio.playVoiceAudioData(short) { _ in hasBegun = true } }
        try await wait { hasBegun }
        // The first line ends while the main thread is busy, and what waits there next is the new line.
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) {
            DispatchQueue.main.async {
                MainActor.assumeIsolated { next.begin(long, with: audio) }
            }
        }
        Self.keepBusy(for: 1)
        try await first.value
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(next.isDone, "It still has more than two seconds to say")
        audio.stopVoiceAudio()
        try await wait { next.isDone }
        XCTAssertTrue(next.isDone, "Whoever waits for it hears that it was stopped")
    }

    private nonisolated static func keepBusy(for seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    // MARK: - Calls and headphones

    /// A call, or Siri. Only what played before comes back, and only when iOS says that it may.
    func testAfterACallOnlyWhatPlayedBeforeComesBack() async throws {
        for (wasPlaying, mayResume) in [(true, true), (true, false), (false, true)] {
            let audio = AudioDirector()
            var heard: [String] = []
            audio.shouldResumeAfterInterruption = { wasPlaying }
            audio.onRemotePause = { heard.append("pause") }
            audio.onInterruptionEnded = { heard.append("play") }
            func post(_ type: AVAudioSession.InterruptionType, _ options: AVAudioSession.InterruptionOptions = []) {
                NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
                                                userInfo: [AVAudioSessionInterruptionTypeKey: type.rawValue, AVAudioSessionInterruptionOptionKey: options.rawValue])
            }
            post(.began)
            try await wait { heard == ["pause"] }
            XCTAssertEqual(heard, ["pause"])
            post(.ended, mayResume ? .shouldResume : [])
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertEqual(heard, wasPlaying && mayResume ? ["pause", "play"] : ["pause"], "played before: \(wasPlaying), may resume: \(mayResume)")
        }
    }

    func testPullingOutTheHeadphonesPausesAndPluggingThemInDoesNot() async throws {
        let audio = AudioDirector()
        var pauses = 0
        audio.onRemotePause = { pauses += 1 }
        for (reason, expected) in [(AVAudioSession.RouteChangeReason.newDeviceAvailable, 0), (.oldDeviceUnavailable, 1)] {
            NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance(),
                                            userInfo: [AVAudioSessionRouteChangeReasonKey: reason.rawValue])
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertEqual(pauses, expected)
        }
    }
}

/// Stands where iOS stands: whatever an app says should happen at a button is caught, so that a test can press it.
@MainActor
enum LockScreen {
    typealias Handler = @convention(block) (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus
    private static var handlers: [ObjectIdentifier: Handler] = [:]
    private final class Position: MPChangePlaybackPositionCommandEvent, @unchecked Sendable {
        nonisolated(unsafe) static var seconds = 0.0
        override var positionTime: TimeInterval { Self.seconds }
    }

    static func catching<Result>(_ work: () async throws -> Result) async throws -> Result {
        let method = try XCTUnwrap(class_getInstanceMethod(MPRemoteCommand.self, #selector(MPRemoteCommand.addTarget(handler:))))
        let fake: @convention(block) (MPRemoteCommand, @escaping Handler) -> NSObject = { command, handler in
            MainActor.assumeIsolated { handlers[ObjectIdentifier(command)] = handler }
            return NSObject()
        }
        let real = method_setImplementation(method, imp_implementationWithBlock(fake))
        defer { method_setImplementation(method, real) }
        return try await work()
    }

    /// Only iOS may initialize one, so this one is made without.
    private static func event(_ kind: MPRemoteCommandEvent.Type) -> MPRemoteCommandEvent { class_createInstance(kind, 0) as! MPRemoteCommandEvent }

    static func press(_ button: KeyPath<MPRemoteCommandCenter, MPRemoteCommand>) {
        XCTAssertEqual(handlers[ObjectIdentifier(MPRemoteCommandCenter.shared()[keyPath: button])]?(event(MPRemoteCommandEvent.self)), .success)
    }

    static func drag(to seconds: Double) {
        Position.seconds = seconds
        XCTAssertEqual(handlers[ObjectIdentifier(MPRemoteCommandCenter.shared().changePlaybackPositionCommand)]?(event(Position.self)), .success)
    }
}
