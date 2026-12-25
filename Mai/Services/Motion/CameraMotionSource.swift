import AVFoundation
import Synchronization
import UIKit

/// The front camera and Vision. Pictures stay in memory for the few milliseconds it takes
/// to find the joints, and nobody's face is looked at.
@MainActor
final class CameraMotionSource: MotionSource {
    enum Failure: Error { case noCamera }

    let picture: UIView
    var film: FrameTap? {
        get { eye.film.withLock { $0 } }
        set { eye.film.withLock { $0 = newValue } }
    }

    /// The first one builds the shaders, away from the main thread.
    var space: SpaceFeed? {
        didSet {
            let (eye, feed) = (eye, space)
            Self.work.async { eye.cut(for: feed) }
        }
    }

    var hears = false {
        didSet {
            guard hears != oldValue else { return }
            let (camera, eye, ear, isOn) = (camera, eye, ear, hears)
            Self.work.async {
                camera.listen(isOn, with: ear)
                // With a microphone the session may keep another time, for pictures as well.
                eye.sync(clock: camera.session.synchronizationClock)
            }
        }
    }

    private let camera = Camera()
    private let eye = Eye()
    private lazy var ear = Ear(eye)
    private let preview: AVCaptureVideoPreviewLayer
    private var level: AVCaptureDevice.RotationCoordinator?
    private var isClosed = false
    private var watch: [NSKeyValueObservation] = [], notes: [any NSObjectProtocol] = []
    private var samples: AsyncStream<MotionSample>.Continuation?
    /// Starting and stopping blocks for a while, so it never happens on the main thread.
    private nonisolated static let work = DispatchQueue(label: "com.mai.dance.camera", qos: .userInitiated)

    init() {
        let view = PreviewView()
        preview = view.preview
        preview.session = camera.session
        preview.videoGravity = .resizeAspectFill
        picture = view
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            view.addInteraction(UIHingeInteraction { [weak self] _, update in
                guard let hinge = update.hinge, hinge.status != .unknown else { return }
                self?.turnOver(isClosed: hinge.status == .closed)
            })
        }
        #endif
    }

    /// The widest camera next to the screen in use. A Duo has one on either side of the fold.
    nonisolated static func device(isClosed: Bool = false) -> AVCaptureDevice? {
        var kinds: [AVCaptureDevice.DeviceType] = [.builtInUltraWideCamera, .builtInTrueDepthCamera, .builtInWideAngleCamera]
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            kinds = (isClosed ? [.builtInOuterUltraWideCamera, .builtInInnerUltraWideCamera] : [.builtInInnerUltraWideCamera, .builtInOuterUltraWideCamera]) + kinds
        }
        #endif
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: kinds, mediaType: .video, position: .front).devices.filter { !$0.isSuspended }
        return kinds.lazy.compactMap { kind in found.first { $0.deviceType == kind } }.first
    }

    /// Someone folded or opened the phone in the middle of a dance.
    private func turnOver(isClosed: Bool) {
        guard self.isClosed != isClosed else { return }
        self.isClosed = isClosed
        guard samples != nil, let found = Self.device(isClosed: isClosed), found.uniqueID != level?.device?.uniqueID else { return }
        nonisolated(unsafe) let device = found
        let camera = camera
        Task {
            await withCheckedContinuation { done in Self.work.async { try? camera.swap(to: device); done.resume() } }
            if samples != nil { follow(device) }
        }
    }

    func start() async throws -> AsyncStream<MotionSample> {
        // Set up on the camera's queue first, and only watched for rotation after that.
        guard let found = Self.device(isClosed: isClosed) else { throw Failure.noCamera }
        nonisolated(unsafe) let device = found
        let (stream, continuation) = AsyncStream.makeStream(of: MotionSample.self, bufferingPolicy: .bufferingNewest(1))
        samples = continuation
        eye.samples.withLock { $0 = continuation }
        let (camera, eye) = (camera, eye)
        do {
            try await withCheckedThrowingContinuation { done in
                Self.work.async { done.resume(with: Result { try camera.open(device, for: eye) }) }
            }
        } catch {
            stop()
            throw error
        }
        guard samples != nil else { return stream }
        follow(device)
        return stream
    }

    func stop() {
        eye.samples.withLock { $0 = nil }
        film = nil
        space = nil
        hears = false
        samples?.finish()
        samples = nil
        watch = []
        notes.forEach(NotificationCenter.default.removeObserver)
        notes = []
        level = nil
        let camera = camera
        Self.work.async { camera.close() }
    }

    /// Keeps the horizon level while the phone turns or folds.
    private func follow(_ device: AVCaptureDevice) {
        let level = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
        self.level = level
        watch = [
            level.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] level, _ in
                let angle = level.videoRotationAngleForHorizonLevelPreview
                MainActor.assumeIsolated { self?.turn(to: angle) }
            },
            // A camera that gets too hot is switched off by the system. Fewer pictures keep it going.
            device.observe(\.systemPressureState, options: [.initial, .new]) { [camera] device, _ in
                let isHot = [.critical, .shutdown].contains(device.systemPressureState.level)
                nonisolated(unsafe) let device = device
                Self.work.async { camera.pace(device, isHot ? 20 : 30) }
            }
        ]
        notes.forEach(NotificationCenter.default.removeObserver)
        notes = [NotificationCenter.default.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: camera.session, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.samples != nil else { return }
                let camera = self.camera
                Self.work.async { if !camera.session.isRunning { camera.session.startRunning() } }
            }
        }, NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: camera.session, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.samples != nil else { return }
                // Better a film without sound than no dance.
                self.hears = false
                let camera = self.camera
                Self.work.async { if !camera.session.isRunning { camera.session.startRunning() } }
            }
        }]
    }

    private func turn(to angle: CGFloat) {
        for connection in [preview.connection, camera.output.connection(with: .video)] {
            guard let connection, connection.isVideoRotationAngleSupported(angle) else { continue }
            connection.videoRotationAngle = angle
        }
    }

    private final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }  // Guaranteed by layerClass.
    }
}

/// The session belongs to one serial queue, so a new dance waits until the last one has let go.
private final class Camera: @unchecked Sendable {
    let session = AVCaptureSession()
    let output = AVCaptureVideoDataOutput()
    private let sound = AVCaptureAudioDataOutput()
    private var microphone: AVCaptureDeviceInput?

    func open(_ device: AVCaptureDevice, for eye: Eye) throws {
        session.beginConfiguration()
        // The song keeps playing. Whoever plays it makes room for the microphone as well.
        session.automaticallyConfiguresApplicationAudioSession = false
        session.sessionPreset = .inputPriority
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        output.setSampleBufferDelegate(eye, queue: eye.queue)
        if session.canAddOutput(output) { session.addOutput(output) }
        if session.isMultitaskingCameraAccessSupported { session.isMultitaskingCameraAccessEnabled = true }
        session.commitConfiguration()
        try swap(to: device)
        session.startRunning()
        eye.sync(clock: session.synchronizationClock)
    }

    func swap(to device: AVCaptureDevice) throws {
        let input = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        for old in session.inputs where old !== microphone { session.removeInput(old) }
        if session.canAddInput(input) { session.addInput(input) }
        session.commitConfiguration()
        try choose(device)
    }

    /// The phone's own microphone, in stereo where it can.
    func listen(_ isOn: Bool, with ear: Ear) {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if let microphone {
            sound.setSampleBufferDelegate(nil, queue: nil)
            session.removeOutput(sound)
            session.removeInput(microphone)
            self.microphone = nil
        }
        guard isOn, let device = AVCaptureDevice.default(for: .audio), let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input), session.canAddOutput(sound) else { return }
        session.addInput(input)
        if input.isMultichannelAudioModeSupported(.stereo) { input.multichannelAudioMode = .stereo }
        session.addOutput(sound)
        sound.setSampleBufferDelegate(ear, queue: ear.queue)
        microphone = input
    }

    func pace(_ device: AVCaptureDevice, _ rate: Int32) {
        let time = CMTime(value: 1, timescale: rate), ranges = device.activeFormat.videoSupportedFrameRateRanges
        guard session.isRunning, device.activeVideoMinFrameDuration != time, ranges.contains(where: { $0.minFrameRate <= Double(rate) && $0.maxFrameRate >= Double(rate) }),
              (try? device.lockForConfiguration()) != nil else { return }
        (device.activeVideoMinFrameDuration, device.activeVideoMaxFrameDuration) = (time, time)
        device.unlockForConfiguration()
    }

    func close() {
        session.stopRunning()
        output.setSampleBufferDelegate(nil, queue: nil)
        sound.setSampleBufferDelegate(nil, queue: nil)
        session.inputs.forEach(session.removeInput)
        session.outputs.forEach(session.removeOutput)
        microphone = nil
    }

    /// Pictures of about a thousand lines at 30 a second. More would only make heat.
    private func choose(_ device: AVCaptureDevice) throws {
        let formats = device.formats.filter { format in
            let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            return min(size.width, size.height) >= 720 && max(size.width, size.height) <= 1920
                && format.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }
                && CMFormatDescriptionGetMediaSubType(format.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        }
        func order(_ format: AVCaptureDevice.Format) -> (Float, Int32) {
            let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            // The more of the room it sees, the less far anyone has to step back.
            let tall = Float(size.height) / Float(size.width)
            return (format.videoFieldOfView * tall, -size.width)
        }
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        if let best = formats.max(by: { order($0) < order($1) }) { device.activeFormat = best }
        device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
        device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
        // A camera that pans along would hide every step to the side.
        if AVCaptureDevice.isCenterStageEnabled {
            AVCaptureDevice.centerStageControlMode = .cooperative
            AVCaptureDevice.isCenterStageEnabled = false
        }
    }
}

/// Lives on the camera's queue. One picture at a time, and a new one only after the last is done.
private final class Eye: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, Sendable {
    let queue = DispatchQueue(label: "com.mai.dance.eye", qos: .userInteractive)
    let samples = Mutex<AsyncStream<MotionSample>.Continuation?>(nil)
    let film = Mutex<FrameTap?>(nil)
    private let pace = Mutex((pace: MotionPace(), isBusy: false))
    private let estimator = PoseEstimator()
    private let line = Mutex<CutLine?>(nil)
    private struct ClockBox: @unchecked Sendable { let clock: CMClock }
    private let timing = Mutex<(clock: ClockBox?, offset: Double?)>((nil, nil))

    func sync(clock: CMClock?) { timing.withLock { $0 = (clock.map(ClockBox.init), nil) } }

    /// Converts a camera timestamp onto the host clock (`CACurrentMediaTime`), so Space, Dance and the sound agree on time.
    func hostTime(for pts: CMTime) -> Double {
        let raw = pts.seconds, now = CACurrentMediaTime()
        return timing.withLock { state in
            if let clock = state.clock?.clock {
                let converted = CMSyncConvertTime(pts, from: clock, to: CMClockGetHostTimeClock()).seconds
                if converted.isFinite, abs(converted - now) < 2 { return converted }
            }
            let offset = state.offset ?? (now - raw)
            state.offset = offset
            return raw + offset
        }
    }

    func cut(for feed: SpaceFeed?) {
        // Its shaders take a moment, and the camera's queue needs the lock for every picture.
        let made = feed != nil && line.withLock({ $0 == nil }) ? CutLine() : nil
        let line = line.withLock { line in
            if let made { line = made }
            return line
        }
        line?.feed = feed
    }

    private struct Picture: @unchecked Sendable { let buffer: CVPixelBuffer }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
        let time = hostTime(for: CMSampleBufferGetPresentationTimeStamp(sample))
        // Mai looks first. Filming takes its turn while Vision is busy.
        defer { film.withLock { $0 }?.take(buffer, at: time) }
        let looks = pace.withLock { state in
            guard !state.isBusy, state.pace.wants(time) else { return false }
            state.isBusy = true
            return true
        }
        let samples = samples.withLock { looks ? $0 : nil }, line = line.withLock { $0 }, light = buffer.brightness
        line?.see(buffer, at: time, light: light, hasJoints: samples != nil)
        guard let samples else {
            if looks { pace.withLock { $0.isBusy = false } }
            return
        }
        let picture = Picture(buffer: buffer)
        Task(priority: .userInitiated) { [self] in
            let began = CACurrentMediaTime()
            let bodies = (try? await estimator.bodies(in: picture.buffer)) ?? []
            let aspect = Float(CVPixelBufferGetWidth(picture.buffer)) / Float(CVPixelBufferGetHeight(picture.buffer))
            samples.yield(MotionSample(time: time, bodies: bodies, aspect: aspect, light: light))
            line?.know(bodies, at: time)
            let done = CACurrentMediaTime(), info = ProcessInfo.processInfo
            DanceMeter.record(look: done - began, delay: began - time)
            pace.withLock {
                $0.isBusy = false
                $0.pace.adjust(after: done - began, heat: info.thermalState, saver: info.isLowPowerModeEnabled, at: done)
            }
        }
    }
}

/// The microphone has a queue of its own, so that a slow picture never leaves a hole in the sound.
private final class Ear: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, Sendable {
    let queue = DispatchQueue(label: "com.mai.dance.ear", qos: .userInitiated)
    private let eye: Eye
    init(_ eye: Eye) { self.eye = eye }

    func captureOutput(_ output: AVCaptureOutput, didOutput sound: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let film = eye.film.withLock({ $0 }) else { return }
        film.hear(sound, at: CMTime(seconds: eye.hostTime(for: CMSampleBufferGetPresentationTimeStamp(sound)), preferredTimescale: 1_000_000_000))
    }
}

extension CVPixelBuffer {
    /// The average of a few hundred pixels of the brightness plane, 0 to 1.
    var brightness: Float {
        guard CVPixelBufferIsPlanar(self) else { return 0.5 }
        CVPixelBufferLockBaseAddress(self, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(self, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(self, 0) else { return 0.5 }
        let width = CVPixelBufferGetWidthOfPlane(self, 0), height = CVPixelBufferGetHeightOfPlane(self, 0)
        let row = CVPixelBufferGetBytesPerRowOfPlane(self, 0), bytes = base.assumingMemoryBound(to: UInt8.self)
        var sum = 0
        for y in 0..<16 { for x in 0..<16 { sum += Int(bytes[(2 * y + 1) * height / 32 * row + (2 * x + 1) * width / 32]) } }
        return min(1, max(0, (Float(sum) / 256 - 16) / 219))
    }
}

/// Prints what watching costs on a real phone. Off unless asked for with `MAI_METER`, like FrameMeter.
enum DanceMeter {
    private static let isOn = ProcessInfo.processInfo.environment["MAI_METER"] != nil
    private static let log = Mutex((looks: [Double](), delays: [Double](), since: 0.0))

    static func record(look: Double, delay: Double) {
        guard isOn else { return }
        let line = log.withLock { log -> String? in
            log.looks.append(look * 1000)
            log.delays.append((look + delay) * 1000)
            let now = CACurrentMediaTime()
            guard now - log.since >= 1 else { return nil }
            defer { log = ([], [], now) }
            func middle(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
            return String(format: "MAI_METER looks=%d vision_ms=%.1f light_to_joints_ms=%.1f heat=%d", log.looks.count, middle(log.looks), middle(log.delays),
                          ProcessInfo.processInfo.thermalState.rawValue)
        }
        if let line { print(line) }
    }
}
