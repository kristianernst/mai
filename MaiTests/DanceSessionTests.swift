import AVFoundation
import Synchronization
import XCTest
@testable import Mai

@MainActor
private final class FakeSource: MotionSource {
    let picture = UIView()
    var film: FrameTap?
    var space: SpaceFeed?
    var hears = false { didSet { order.append(hears ? "microphone on" : "microphone off") } }
    var order = [String]()
    var isBroken = false
    /// How long the camera takes to wake up.
    var waking = Duration.zero
    private(set) var starts = 0, stops = 0
    private var samples: AsyncStream<MotionSample>.Continuation?
    var isRunning: Bool { samples != nil }

    func start() async throws -> AsyncStream<MotionSample> {
        if isBroken { throw CameraMotionSource.Failure.noCamera }
        starts += 1
        if waking > .zero { try await Task.sleep(for: waking) }
        let (stream, continuation) = AsyncStream.makeStream(of: MotionSample.self)
        samples = continuation
        return stream
    }

    func stop() {
        stops += 1
        samples?.finish()
        (samples, film) = (nil, nil)
    }
}

@MainActor
final class DanceSessionTests: XCTestCase {
    private var defaults: UserDefaults!
    private let source = FakeSource()
    private var clock = 100.0, said = [String](), times = [Double]()

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "DanceSessionTests")
        defaults.removePersistentDomain(forName: "DanceSessionTests")
    }

    private func session(_ access: CameraAccess, answer: Bool = true, introduced: Bool = false, isGentle: Bool = false, microphone: @escaping @Sendable () async -> Bool = { true }) -> DanceSession {
        defaults.set(introduced, forKey: DanceSession.introduced)
        let permission = CameraPermission(current: { access }, ask: { answer })
        let session = DanceSession(source: source, isGentle: isGentle, permission: permission, microphone: MicrophonePermission(ask: microphone), defaults: defaults, now: { [unowned self] in clock })
        session.tune = { [source] isOn in source.order.append(isOn ? "room for it" : "back to the music") }
        session.announce = { [unowned self] in said.append($0); times.append(clock) }
        return session
    }

    /// Someone who is simply standing there.
    private func watch(_ session: DanceSession, _ act: ScriptedDancer.Act = .stand, for seconds: Double, distance: Float = 2.6) {
        var dancer = ScriptedDancer(parts: [.init(act: act, seconds: seconds)]), noise = SteadyNoise(1)
        dancer.distance = distance
        for i in 0..<Int(seconds * 30) {
            clock += 1.0 / 30
            session.see(MotionSample(time: clock, bodies: dancer.pose(at: Double(i) / 30, noise: &noise).map { [$0] } ?? []))
            _ = session.tick(levels: nil)
        }
    }

    // MARK: - Permission

    func testTheCameraIsExplainedOnceBeforeItIsUsed() async {
        let first = session(.unasked)
        await first.open()
        XCTAssertEqual(first.step, .intro)
        XCTAssertEqual(source.starts, 0)
        await first.begin()
        XCTAssertEqual(first.step, .finding)
        XCTAssertEqual(source.starts, 1)
        first.leave()

        let second = DanceSession(source: source, permission: CameraPermission(current: { .allowed }, ask: { XCTFail("Asked again"); return false }), defaults: defaults)
        await second.open()
        XCTAssertEqual(second.step, .finding)
        second.leave()
    }

    func testEveryPermissionState() async {
        for (access, answer, expected) in [
            (CameraAccess.unasked, true, DanceSession.Step.finding), (.unasked, false, .blocked(.denied)), (.allowed, true, .finding),
            (.denied, true, .blocked(.denied)), (.restricted, true, .blocked(.restricted)), (.missing, true, .blocked(.missing))
        ] {
            defaults.set(false, forKey: DanceSession.introduced)
            let permission = CameraPermission(current: { access }, ask: { answer })
            let session = DanceSession(source: source, permission: permission, defaults: defaults), starts = source.starts
            await session.open()
            await session.begin()
            XCTAssertEqual(session.step, expected, "\(access)")
            XCTAssertEqual(source.starts - starts, expected == .finding ? 1 : 0, "\(access)")
            session.leave()
        }
        XCTAssertEqual(CameraAccess(.authorized, hasCamera: true), .allowed)
        XCTAssertEqual(CameraAccess(.authorized, hasCamera: false), .missing)
        XCTAssertEqual(CameraAccess(.notDetermined, hasCamera: true), .unasked)
        XCTAssertEqual(CameraAccess(.denied, hasCamera: true), .denied)
        XCTAssertEqual(CameraAccess(.restricted, hasCamera: true), .restricted)
    }

    func testACameraThatWontStartIsExplained() async {
        source.isBroken = true
        let session = session(.allowed, introduced: true)
        await session.open()
        XCTAssertEqual(session.step, .blocked(.missing))
    }

    // MARK: - The dance

    func testMaiCountsDownOnceItSeesSomeone() async throws {
        let session = session(.allowed, introduced: true)
        await session.open()
        XCTAssertEqual(session.hint, .come)
        watch(session, for: 1.6, distance: 0.7)
        XCTAssertEqual(session.step, .finding)
        XCTAssertEqual(session.hint, .back)
        watch(session, for: 2)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(session.step, .counting(3))
        XCTAssertTrue(said.contains("Juju sees you"))
        XCTAssertFalse(session.floor.isOn)
        try await Task.sleep(for: .seconds(2.8))
        XCTAssertEqual(session.step, .dancing)
        XCTAssertTrue(session.floor.isOn)
        // Nobody asked for a film.
        XCTAssertFalse(session.isFilming)
        XCTAssertNil(source.film)

        watch(session, .party, for: 4)
        XCTAssertGreaterThan(session.floor.partner.energy, 0.8)
        // Moves of its own reach people who can't see them, and so does following.
        watch(session, .groove, for: 14)
        XCTAssertTrue(said.contains { $0.hasPrefix("Juju’s move: ") }, "\(said)")
        watch(session, .circle, for: 6)
        XCTAssertTrue(said.contains("Juju follows you: helicopter"), "\(said)")
        watch(session, .stand, for: 2)
        watch(session, .hops, for: 3.6)
        XCTAssertTrue(said.contains("Juju jumps with you"), "\(said)")
        // The song matters more than Juju's comments, however often somebody jumps.
        let comments = zip(said, times).filter { $0.0 != "Juju sees you" }.map(\.1)
        XCTAssertTrue(zip(comments, comments.dropFirst()).allSatisfy { $1 - $0 > 4 }, "\(zip(said, times).map { "\($1) \($0)" })")
        await session.stop()
        XCTAssertEqual(session.step, .over)
        XCTAssertFalse(source.isRunning)
    }

    func testJujuSaysWhatIsWrong() async {
        let session = session(.allowed, introduced: true)
        await session.open()
        func look(_ light: Float, _ from: Int) { for i in from..<(from + 90) { session.see(MotionSample(time: clock + Double(i) / 30, bodies: [], light: light)) } }
        look(0.02, 0)
        XCTAssertEqual(session.hint, .dark)
        look(0.5, 90)
        XCTAssertEqual(session.hint, .come)
        session.leave()
    }

    // MARK: - The film

    /// Counts down, with a film for whoever wants one, and feeds it as many seconds of the room.
    private func dance(_ session: DanceSession, filming seconds: Double, maxDuration: Double = DanceFilm.maxDuration) async throws {
        let renderer = await CompanionBody.renderer
        session.makeFilm = { try? DanceFilm(view: 0.5, renderer: renderer!, maxDuration: maxDuration) }
        session.wantFilm(true)
        watch(session, for: 2)
        try await Task.sleep(for: .seconds(2.9))
        XCTAssertEqual(session.step, .dancing)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 540, 720, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        let room = try XCTUnwrap(buffer), film = try XCTUnwrap(source.film as? DanceFilm, "The camera has to know the film")
        for i in 0..<Int(seconds * 10) {
            film.show(.init(scene: CompanionScene(), spot: DanceSpot()))
            film.take(room, at: 500 + Double(i) / 10)
            try await Task.sleep(for: .milliseconds(12))
        }
    }

    func testADanceEndsWithItsFilmAndTheNextOneIsAskedAnew() async throws {
        let session = session(.allowed, introduced: true, isGentle: true)
        await session.open()
        try await dance(session, filming: 4)
        XCTAssertTrue(session.isFilming)
        await session.stop()
        guard case .finished(let film) = session.step else { return XCTFail("\(session.step)") }
        XCTAssertTrue(FileManager.default.fileExists(atPath: film.path))
        XCTAssertFalse(source.isRunning)
        await session.again()
        XCTAssertEqual(session.step, .finding)
        XCTAssertFalse(session.wantsFilm, "Nobody is filmed twice for one yes")
        XCTAssertFalse(FileManager.default.fileExists(atPath: film.path))
        XCTAssertTrue(session.floor.partner.isGentle, "Reduce Motion is still on")
        session.leave()
    }

    func testClosingInTheMiddleKeepsNoFilm() async throws {
        let session = session(.allowed, introduced: true)
        await session.open()
        try await dance(session, filming: 3)
        session.leave()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(FileManager.default.fileExists(atPath: DanceFilm.folder.path))
    }

    /// The film stops by itself, here because it's long enough. The red sign goes, the dance doesn't, and what's there is kept.
    func testTheSignGoesWhenTheFilmHasEnded() async throws {
        let session = session(.allowed, introduced: true)
        await session.open()
        try await dance(session, filming: 4, maxDuration: 3)
        watch(session, for: 0.2)
        XCTAssertFalse(session.isFilming)
        XCTAssertEqual(session.step, .dancing)
        await session.stop()
        guard case .finished = session.step else { return XCTFail("\(session.step)") }
        session.leave()
    }

    // MARK: - The microphone

    /// Some services don’t allow their songs in a video, so nothing may listen while they play.
    func testTheMicrophoneStaysOffForMusicThatMayNotBeInAVideo() async throws {
        let session = session(.allowed, introduced: true)
        session.mayHear = { false }
        await session.open()
        session.wantFilm(true)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(session.wantsFilm)
        XCTAssertFalse(session.hears || source.hears)
        XCTAssertEqual(source.order, [])
        session.leave()
    }

    func testTheMicrophoneIsOnlyOnForAFilm() async throws {
        let session = session(.allowed, introduced: true)
        await session.open()
        watch(session, for: 0.2)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(source.order, [])
        session.wantFilm(true)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(session.hears)
        session.wantFilm(false)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(session.hears)
        session.wantFilm(true)
        try await Task.sleep(for: .milliseconds(100))
        session.leave()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(session.hears)
        // The music makes room before the microphone comes, and gets it back after it has gone.
        XCTAssertEqual(source.order, Array(repeating: ["room for it", "microphone on", "microphone off", "back to the music"], count: 2).flatMap(\.self))
    }

    func testWithoutTheMicrophoneItsAFilmWithoutSound() async throws {
        let session = session(.allowed, introduced: true, microphone: { false })
        await session.open()
        session.wantFilm(true)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(session.wantsFilm)
        XCTAssertFalse(session.hears)
        XCTAssertEqual(source.order, [])
        session.leave()
    }

    /// Half an hour is over, or the phone is full. The dance goes on, and nobody listens any more.
    func testTheMicrophoneGoesOffWithTheFilm() async throws {
        let session = session(.allowed, introduced: true), renderer = await CompanionBody.renderer
        let film = try DanceFilm(view: 0.5, renderer: XCTUnwrap(renderer), hears: true, maxDuration: 1)
        session.makeFilm = { film }
        await session.open()
        session.wantFilm(true)
        watch(session, for: 2)
        try await Task.sleep(for: .seconds(2.9))
        XCTAssertEqual(session.step, .dancing)
        XCTAssertTrue(session.isFilming && session.hears)
        clock += FilmLimit.longest
        watch(session, for: 0.2)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(session.isFilming || session.hears)
        XCTAssertEqual(session.step, .dancing)
        XCTAssertEqual(source.order.suffix(2), ["microphone off", "back to the music"])
        session.leave()
    }

    /// The phone asks, and they walk away or change their mind before they answer.
    func testAnAnswerThatComesTooLateTurnsNothingOn() async throws {
        let session = session(.allowed, introduced: true, microphone: { try? await Task.sleep(for: .milliseconds(200)); return true })
        await session.open()
        session.wantFilm(true)
        try await Task.sleep(for: .milliseconds(50))
        session.leave()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(session.hears)
        XCTAssertEqual(source.order, [])
    }

    func testTheMicrophoneStaysOnThroughEverySong() async {
        let director = AudioDirector(), session = AVAudioSession.sharedInstance()
        await director.hearRoom(true)
        XCTAssertEqual(session.category, .playAndRecord)
        XCTAssertEqual(session.mode, .videoRecording)
        // The next song, and Juju saying something in between.
        for others in [false, true] {
            await withCheckedContinuation { done in director.configureSessionForPlayback(duckOthers: others, mixWithOthers: others) { done.resume() } }
            XCTAssertEqual(session.category, .playAndRecord)
        }
        director.player = .elsewhere
        director.setDucking(false)
        director.player = .juju
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(session.category, .playAndRecord)
        await director.hearRoom(false)
        XCTAssertEqual(session.category, .playback)
        XCTAssertEqual(session.mode, .default)
    }

    func testClosingLetsGoOfTheCameraAtAnyMoment() async throws {
        for wait in [0.0, 0.4, 1.2] {
            let session = session(.allowed, introduced: true)
            await session.open()
            if wait > 0 { watch(session, for: 2) }
            try await Task.sleep(for: .seconds(wait))
            session.leave()
            XCTAssertFalse(source.isRunning)
            XCTAssertEqual(session.step, .over)
            // A countdown that was on its way must not start a dance after all.
            try await Task.sleep(for: .seconds(1))
            XCTAssertEqual(session.step, .over)
        }
    }

    func testClosingWhileTheCameraWakesUpSwitchesItOffAgain() async throws {
        source.waking = .milliseconds(200)
        let session = session(.allowed, introduced: true), opening = Task { await session.open() }
        try await Task.sleep(for: .milliseconds(50))
        session.leave()
        await opening.value
        XCTAssertEqual(source.starts, 1)
        XCTAssertFalse(source.isRunning)
        XCTAssertEqual(session.step, .over)
    }

    func testTheCameraGoesOffWhenNobodyEverComes() async throws {
        let session = session(.allowed, introduced: true)
        await session.open()
        for (seconds, isOn) in [(3 * DanceSession.patience - 5, true), (10, false)] {
            clock += seconds
            _ = session.tick(levels: nil)
            try await Task.sleep(for: .milliseconds(50))
            XCTAssertEqual(source.isRunning, isOn)
        }
        XCTAssertEqual(session.step, .over)
    }

    func testTheCameraGoesOffWhenNobodyComesBack() async throws {
        let session = session(.allowed, introduced: true)
        await session.open()
        watch(session, for: 2)
        // It counts down from three first, and a busy Mac counts slowly.
        for _ in 0..<80 where session.step != .dancing { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(session.step, .dancing)
        clock += DanceSession.patience - 5
        _ = session.tick(levels: nil)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(session.step, .dancing)
        clock += 10
        _ = session.tick(levels: nil)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(session.step, .over)
        XCTAssertFalse(source.isRunning)
    }

    func testMaiStandsInTheLightOfTheRoom() async {
        let session = session(.allowed, introduced: true)
        await session.open()
        for i in 0..<120 { session.see(MotionSample(time: Double(i) / 30, bodies: [], light: 0.05)) }
        XCTAssertTrue(session.isDark)
        for i in 120..<240 { session.see(MotionSample(time: Double(i) / 30, bodies: [], light: 0.24)) }
        XCTAssertTrue(session.isDark, "The room has to be clearly brighter, or Juju would flicker")
        for i in 240..<360 { session.see(MotionSample(time: Double(i) / 30, bodies: [], light: 0.5)) }
        XCTAssertFalse(session.isDark)
        session.leave()
    }
}

@MainActor
final class DanceFilmTests: XCTestCase {
    private func picture(_ grey: Int32 = 0x80) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 540, 720, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        let picture = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(picture, [])
        memset(CVPixelBufferGetBaseAddress(picture), grey, CVPixelBufferGetDataSize(picture))
        CVPixelBufferUnlockBaseAddress(picture, [])
        return picture
    }

    /// Ten pictures a second. `sound` hears what comes with them, in the pieces a microphone makes.
    private func film(seconds: Double, view: Float = 0.5, hears: Bool = false, maxDuration: Double = DanceFilm.maxDuration, free: @escaping @Sendable () -> Int64? = DanceFilm.availableDiskBytes,
                      sound: ((Double) -> Int16)? = nil, flash: ClosedRange<Double>? = nil, each: (Double) -> Void = { _ in }) async throws -> DanceFilm {
        DanceFilm.sweep()
        let renderer = await CompanionBody.renderer
        let film = try DanceFilm(view: view, renderer: XCTUnwrap(renderer), hears: hears || sound != nil, maxDuration: maxDuration, availableBytes: free), dark = try picture(), light = try picture(0xFF)
        for i in 0..<Int(seconds * 10) {
            let time = Double(i) / 10
            each(time)
            film.show(.init(scene: CompanionScene(), spot: DanceSpot()))
            film.take(flash?.contains(time) == true ? light : dark, at: 500 + time)
            if let sound {
                for n in 0..<4 {
                    let from = time + Double(n) * 0.025, start = CMTime(value: CMTimeValue(((500 + from) * 48_000).rounded()), timescale: 48_000)
                    let samples = (0..<1200).map { sound(from + Double($0) / 48_000) }
                    try film.hear(XCTUnwrap(CMSampleBuffer.sound(samples, rate: 48_000, at: start)), at: start)
                }
            }
            // Writing keeps pace with a camera, not with a loop.
            try await Task.sleep(for: .milliseconds(12))
        }
        return film
    }

    func testAFilmIsWhatWasOnScreen() async throws {
        let made = try await film(seconds: 6).finish(), film = AVURLAsset(url: try XCTUnwrap(made))
        let sound = try await film.loadTracks(withMediaType: .audio), pictures = try await film.loadTracks(withMediaType: .video)
        XCTAssertTrue(sound.isEmpty, "Nobody let the microphone hear it")
        let size = try await XCTUnwrap(pictures.first).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 720, height: 1280))
        let notes = try await film.load(.metadata)
        var texts = [String]()
        for note in notes { if let text = try await note.load(.stringValue) { texts.append(text) } }
        XCTAssertTrue(texts.contains { $0.contains(DanceFilm.caption) }, "\(texts)")
        DanceFilm.sweep()
        // Nothing is cut off at the sides, on a closed Duo, an open one and a very wide window.
        for view: Float in [466.0 / 678, 951.0 / 669, 16.0 / 9] { XCTAssertEqual(DanceFilm.shape(for: view), view) }
        XCTAssertEqual(DanceFilm.shape(for: 9 / 19.5), 9.0 / 16, "A tall phone gets a little more of the room")
    }

    func testTheWholeDanceIsKept() async throws {
        let made = try await film(seconds: 40, view: 1.42, sound: { _ in 0 }).finish(), film = try XCTUnwrap(made)
        let length = try await AVURLAsset(url: film).load(.duration).seconds
        XCTAssertEqual(length, 40, accuracy: 0.5)
        XCTAssertEqual(film.lastPathComponent, "Danced with Juju.mp4")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(at: DanceFilm.folder, includingPropertiesForKeys: nil).map(\.lastPathComponent), [film.lastPathComponent])
        DanceFilm.sweep()
        XCTAssertFalse(FileManager.default.fileExists(atPath: film.path))
    }

    /// The dancer saw a mirror, so the film is one, too.
    func testTheFilmIsAsMirroredAsTheScreen() async throws {
        DanceFilm.sweep()
        let renderer = await CompanionBody.renderer
        let film = try DanceFilm(view: 0.75, renderer: XCTUnwrap(renderer)), room = try picture(0x20)
        CVPixelBufferLockBaseAddress(room, [])
        let row = CVPixelBufferGetBytesPerRow(room), base = try XCTUnwrap(CVPixelBufferGetBaseAddress(room))
        for y in 0..<720 { memset(base + y * row, 0xF0, 270 * 4) }
        CVPixelBufferUnlockBaseAddress(room, [])
        for i in 0..<30 {
            film.show(.init(scene: CompanionScene(), spot: DanceSpot()))
            film.take(room, at: 500 + Double(i) / 10)
            try await Task.sleep(for: .milliseconds(12))
        }
        let made = await film.finish(), maker = AVAssetImageGenerator(asset: AVURLAsset(url: try XCTUnwrap(made)))
        let image = try await maker.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image
        func brightness(_ x: Double) throws -> UInt8 {
            var pixel = [UInt8](repeating: 0, count: 4)
            let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: -x * Double(image.width), y: -0.6 * Double(image.height), width: Double(image.width), height: Double(image.height)))
            return pixel[0]
        }
        XCTAssertLessThan(try brightness(0.2), 80)
        XCTAssertGreaterThan(try brightness(0.8), 180, "What the camera has on the left is on the right")
        DanceFilm.sweep()
    }

    /// The last screen: it plays, says truly whether there's sound, and takes the film along when it closes.
    func testTheLastScreenPlaysTheFilmAndDeletesIt() async throws {
        for hasSound in [false, true] {
            let made = try await film(seconds: 3, sound: hasSound ? { _ in 0 } : nil).finish(), url = try XCTUnwrap(made), studio = ClipStudio(url)
            await studio.open()
            XCTAssertEqual(studio.player?.isMuted, true, "Nobody gets a fright")
            XCTAssertEqual(studio.isSilent, !hasSound)
            XCTAssertEqual(studio.size, CGSize(width: 720, height: 1280))
            studio.isLoud = true
            XCTAssertEqual(studio.player?.isMuted, false)
            studio.close()
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
            await studio.open()
            XCTAssertNil(studio.player)
        }
    }

    /// A clap and a flash at the same moment are still at the same moment in the file.
    func testTheSoundSitsOnThePicture() async throws {
        let made = try await film(seconds: 8, sound: { 5...5.3 ~= $0 ? Int16(16_000 * sin($0 * 2 * .pi * 1000)) : 0 }, flash: 5...5.3).finish(), film = AVURLAsset(url: try XCTUnwrap(made))
        let (audio, video) = try await (film.loadTracks(withMediaType: .audio), film.loadTracks(withMediaType: .video))
        let track = try XCTUnwrap(audio.first), reader = try AVAssetReader(asset: film)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
        reader.add(output)
        reader.startReading()
        var heard: Double?, end = 0.0, count = 0
        while let sample = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(sample) {
            let kind = try XCTUnwrap(CMAudioFormatDescriptionGetStreamBasicDescription(XCTUnwrap(CMSampleBufferGetFormatDescription(sample)))?.pointee), channels = Int(kind.mChannelsPerFrame)
            var values = [Int16](repeating: 0, count: CMBlockBufferGetDataLength(block) / 2)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: values.count * 2, destination: &values)
            let start = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            if heard == nil, let loud = values.firstIndex(where: { abs(Int($0)) > 4000 }) { heard = start + Double(loud / channels) / kind.mSampleRate }
            count += values.count / channels
            end = start + Double(values.count / channels) / kind.mSampleRate
        }
        XCTAssertEqual(end, 8, accuracy: 0.2)
        XCTAssertEqual(Double(count) / 48_000, 8, accuracy: 0.2, "No holes in it")
        // The flash, in the middle of the picture.
        let maker = AVAssetImageGenerator(asset: film)
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter, maker.maximumSize) = (.zero, .zero, CGSize(width: 40, height: 72))
        var seen: Double?
        for step in 0..<79 where seen == nil {
            let time = Double(step) / 10 + 0.01, image = try await maker.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
            var pixel = [UInt8](repeating: 0, count: 4)
            let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: -18, y: -10, width: 40, height: 72))
            if pixel[0] > 200 { seen = time - 0.01 }
        }
        XCTAssertEqual(try XCTUnwrap(heard), try XCTUnwrap(seen), accuracy: 0.03, "in step")
        let length = try await XCTUnwrap(video.first).load(.timeRange).duration.seconds
        XCTAssertEqual(length, 8, accuracy: 0.2)
        DanceFilm.sweep()
    }

    /// A phone call takes the microphone. The pictures go on.
    func testAMicrophoneThatSaysNothingStopsNothing() async throws {
        let made = try await film(seconds: 60, hears: true).finish(), tracks = try await AVURLAsset(url: XCTUnwrap(made)).loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first), length = try await track.load(.timeRange).duration.seconds
        XCTAssertEqual(length, 60, accuracy: 0.5)
        let rate = try await track.load(.nominalFrameRate)
        XCTAssertEqual(rate, 10, accuracy: 0.5, "Every picture is in it")
        DanceFilm.sweep()
    }

    func testAFilmLeavesRoomToSaveIt() {
        var free = 5_000_000_000
        var limit = FilmLimit { free }
        XCTAssertTrue(limit.hasRoom)
        limit.start(at: 0)
        XCTAssertFalse(limit.isReached(at: 600))
        free = 2_500_000_000
        XCTAssertFalse(limit.isReached(at: 610))
        XCTAssertTrue(limit.isReached(at: 900), "Another copy of a quarter of an hour wouldn't fit")
        free = 50_000_000_000
        XCTAssertFalse(limit.isReached(at: 1790))
        XCTAssertTrue(limit.isReached(at: 1800))
        free = 700_000_000
        XCTAssertFalse(limit.hasRoom)
    }

    func testAnUnwantedFilmLeavesNothingBehind() async throws {
        try await film(seconds: 3).cancel()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(at: DanceFilm.folder, includingPropertiesForKeys: nil), [])
    }

    func testSweepRemovesOrphanedFilmsFromTempFolder() throws {
        DanceFilm.sweep()
        try FileManager.default.createDirectory(at: DanceFilm.folder, withIntermediateDirectories: true)
        let orphan = DanceFilm.folder.appending(path: "killed-app.mp4")
        try Data("orphan".utf8).write(to: orphan)
        XCTAssertTrue(FileManager.default.fileExists(atPath: orphan.path))
        DanceFilm.sweep()
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: DanceFilm.folder.path))
        // Safe to call when already clean.
        DanceFilm.sweep()
    }

    // MARK: - Too long, or a full phone

    func testFilmStopsAtDurationCapAndKeepsRecordedClip() async throws {
        let film = try await film(seconds: 6.5, maxDuration: 3.5)
        XCTAssertTrue(film.isCapped)
        let finished = await film.finish()
        let kept = try XCTUnwrap(finished)
        let duration = try await AVURLAsset(url: kept).load(.duration).seconds
        XCTAssertGreaterThan(duration, 2.0)
        XCTAssertLessThanOrEqual(duration, 3.7)
        DanceFilm.sweep()
    }

    func testFilmStopsWhenDiskSpaceRunsLowAndKeepsRecordedClip() async throws {
        let free = Mutex<Int64>(1_000_000_000)
        let film = try await film(seconds: 6.5, free: { free.withLock { $0 } }, each: { time in if time >= 3 { free.withLock { $0 = 400_000_000 } } })
        XCTAssertTrue(film.isCapped)
        let finished = await film.finish()
        let kept = try XCTUnwrap(finished)
        let duration = try await AVURLAsset(url: kept).load(.duration).seconds
        XCTAssertGreaterThan(duration, 2.0)
        XCTAssertLessThan(duration, 5.2)
        DanceFilm.sweep()
    }

    func testFilmRefusesToStartWhenDiskSpaceIsAlreadyLow() async throws {
        DanceFilm.sweep()
        let renderer = await CompanionBody.renderer
        XCTAssertThrowsError(try DanceFilm(view: 0.5, renderer: XCTUnwrap(renderer), availableBytes: { 100_000_000 }))
        XCTAssertFalse(FileManager.default.fileExists(atPath: DanceFilm.folder.path))
    }

    func testCancelAfterCapCleansUpAndFinishReturnsNil() async throws {
        let film = try await film(seconds: 4, maxDuration: 2.5)
        XCTAssertTrue(film.isCapped)
        film.cancel()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(at: DanceFilm.folder, includingPropertiesForKeys: nil), [])
        let result = await film.finish()
        XCTAssertNil(result)
        DanceFilm.sweep()
    }
}
