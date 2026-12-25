#if DEBUG
import AVFoundation
import UIKit

/// The scripted dancer in place of a camera, for the simulator and for tests. With `MAI_DANCE_FOOTAGE`
/// it plays a rendered film of the same routine, otherwise it draws a stick figure. A film called `x-matte.mp4`
/// next to `x.mp4` is its cut-out, because the simulator has no Neural Engine to make one. `MAI_DANCE` picks
/// the routine: show, lead, seated, child, two, three or the name of one act.
@MainActor
final class ScriptedMotionSource: MotionSource {
    let picture: UIView
    var film: FrameTap?
    var hears = false
    /// Up to when the film has heard something.
    private var heard = 0.0
    var space: SpaceFeed? {
        didSet {
            if space != nil, line == nil { line = CutLine() }
            line?.feed = space
        }
    }
    private var line: CutLine?, mattes: MatteFilm?, cutAt = -1
    private let sketch = Sketch()
    private let troupe: ScriptedTroupe, footage: URL?
    private let canvas: Canvas
    private var player: AVPlayer?, output: AVPlayerItemVideoOutput?, link: CADisplayLink?
    private var samples: AsyncStream<MotionSample>.Continuation?
    private var began = 0.0, index = -1, noise = SteadyNoise(7)
    /// What a phone takes from light to joints.
    private static let delay = 0.045

    static var footage: URL? {
        ProcessInfo.processInfo.environment["MAI_DANCE_FOOTAGE"].map { URL(fileURLWithPath: $0) }
            ?? UserDefaults.standard.string(forKey: "MAI_DANCE_FOOTAGE").map { URL(fileURLWithPath: $0) }
    }

    private static var name: String { ProcessInfo.processInfo.environment["MAI_DANCE"] ?? UserDefaults.standard.string(forKey: "MAI_DANCE") ?? "show" }
    static var routine: ScriptedDancer { .named(name) }

    convenience init(dancer: ScriptedDancer, footage: URL? = ScriptedMotionSource.footage) {
        self.init(troupe: ScriptedTroupe(members: [.init(dancer: dancer)]), footage: footage)
    }

    init(troupe: ScriptedTroupe = .named(ScriptedMotionSource.name), footage: URL? = ScriptedMotionSource.footage) {
        self.troupe = troupe
        self.footage = footage
        canvas = Canvas()
        picture = canvas
    }

    func start() async throws -> AsyncStream<MotionSample> {
        let (stream, continuation) = AsyncStream.makeStream(of: MotionSample.self, bufferingPolicy: .bufferingNewest(4))
        samples = continuation
        if let footage {
            let item = AVPlayerItem(url: footage)
            let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            item.add(output)
            let player = AVPlayer(playerItem: item)
            player.isMuted = true
            canvas.play(player)
            (self.player, self.output) = (player, output)
            mattes = await MatteFilm(besides: footage)
            for _ in 0..<100 where item.status != .readyToPlay { try await Task.sleep(for: .milliseconds(20)) }
            player.play()
        }
        began = CACurrentMediaTime()
        (index, cutAt) = (-1, -1)
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        self.link = link
        return stream
    }

    func stop() {
        link?.invalidate()
        link = nil
        player?.pause()
        film = nil
        space = nil
        samples?.finish()
        samples = nil
    }

    private var clock: Double { player.map { $0.currentTime().seconds } ?? CACurrentMediaTime() - began }

    @objc private func step() {
        let time = clock, host = CACurrentMediaTime()
        if footage == nil { canvas.draw(troupe, at: time) }
        while index < Int((time - Self.delay) * 30) {
            index += 1
            let t = Double(index) / 30
            samples?.yield(MotionSample(time: host - (time - t), bodies: bodies(at: index), aspect: troupe.aspect))
        }
        click(until: host)
        guard film != nil || space != nil else { return }
        guard let output else { return cut(nil, Int(time * 30), host: host - time) }
        let moment = output.itemTime(forHostTime: host)
        var shown = CMTime.zero
        guard output.hasNewPixelBuffer(forItemTime: moment), let buffer = output.copyPixelBuffer(forItemTime: moment, itemTimeForDisplay: &shown) else { return }
        film?.take(buffer, at: host)
        cut(buffer, Int((shown.seconds * 30).rounded()), host: host - time)
    }

    /// The cut-out can be a couple of frames ahead of the stream. Give both the same
    /// group observations, even if a frame was skipped, without storing a whole dance.
    private func bodies(at index: Int) -> [BodyPose] {
        let time = Double(index) / 30
        if troupe.members.count == 1 { return troupe.bodies(at: time, noise: &noise) }
        var noise = SteadyNoise(UInt64(clamping: index) &+ 7)
        return troupe.bodies(at: time, noise: &noise)
    }

    /// Two clicks a second in a quiet hum, because a simulator has no microphone.
    private func click(until host: Double) {
        guard hears, let film else { return heard = host }
        let rate = 48_000.0, count = Int((host - heard) * rate)
        guard count > 480 else { return }
        let samples = (0..<count).map { i in
            let t = heard + Double(i) / rate - began, isBeat = (t * 2).truncatingRemainder(dividingBy: 1) < 0.05
            return Int16(isBeat ? 9000 * sin(2 * .pi * 880 * t) : 400 * sin(2 * .pi * 220 * t))
        }
        let time = CMTime(seconds: heard, preferredTimescale: 1_000_000_000)
        if let sound = CMSampleBuffer.sound(samples, rate: rate, at: time) { film.hear(sound, at: time) }
        heard += Double(count) / rate
    }

    /// One picture with its joints and its mask, as the camera would deliver it.
    private func cut(_ picture: CVPixelBuffer?, _ index: Int, host: Double) {
        guard let line, line.feed != nil, index != cutAt else { return }
        cutAt = index
        let t = Double(index) / 30, poses = bodies(at: index)
        guard let picture = picture ?? sketch.picture(of: poses, aspect: troupe.aspect), let mask = mattes?.mask(at: index) ?? sketch.mask(of: poses, aspect: troupe.aspect) else { return }
        line.see(picture, at: host + t, light: 0.5, hasJoints: true, drawn: mask)
        line.know(poses, at: host + t)
    }

    private final class Canvas: UIView {
        private let figure = CAShapeLayer(), film = AVPlayerLayer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = UIColor(red: 0.88, green: 0.86, blue: 0.84, alpha: 1)
            clipsToBounds = true
            figure.strokeColor = UIColor(red: 0.2, green: 0.25, blue: 0.4, alpha: 1).cgColor
            (figure.fillColor, figure.lineCap, figure.lineJoin) = (nil, .round, .round)
            film.videoGravity = .resizeAspectFill
            film.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1))
            layer.addSublayer(figure)
            layer.addSublayer(film)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Made in code") }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            film.frame = bounds
            CATransaction.commit()
        }

        func play(_ player: AVPlayer) { film.player = player }

        func draw(_ troupe: ScriptedTroupe, at time: Double) {
            var exact = troupe, none = SteadyNoise(1)
            for i in exact.members.indices { (exact.members[i].dancer.jitter, exact.members[i].dancer.dropouts) = (0, 0) }
            let scale = max(bounds.height, bounds.width / CGFloat(troupe.aspect))
            let path = CGMutablePath()
            for pose in exact.bodies(at: time, noise: &none) {
                func spot(_ joint: BodyPose.Joint) -> CGPoint {
                    let p = pose.point(joint)
                    return CGPoint(x: bounds.midX + CGFloat(p.x - troupe.aspect / 2) * scale, y: bounds.midY - CGFloat(p.y - 0.5) * scale)
                }
                for line in [[BodyPose.Joint.leftWrist, .leftElbow, .leftShoulder, .rightShoulder, .rightElbow, .rightWrist], [.neck, .root],
                             [.leftAnkle, .leftKnee, .leftHip, .rightHip, .rightKnee, .rightAnkle]] {
                    path.addLines(between: line.map(spot))
                }
                path.addEllipse(in: CGRect(origin: spot(.head), size: .zero).insetBy(dx: -0.026 * scale, dy: -0.032 * scale))
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            figure.lineWidth = 0.02 * scale
            figure.path = path
            CATransaction.commit()
        }
    }
}

extension CMSampleBuffer {
    /// One channel, the way a microphone delivers it.
    static func sound(_ samples: [Int16], rate: Double, at time: CMTime) -> CMSampleBuffer? {
        var kind = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
                                               mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var format: CMAudioFormatDescription?, block: CMBlockBuffer?, sound: CMSampleBuffer?
        let size = samples.count * 2
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &kind, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: size, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: size, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        guard let format, let block, samples.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: size) }) == noErr else { return nil }
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: samples.count, presentationTimeStamp: time, packetDescriptions: nil, sampleBufferOut: &sound)
        return sound
    }
}

/// The scripted dancer as a picture and as a mask, for a simulator without any footage.
@MainActor
private final class Sketch {
    private static let limbs: [([BodyPose.Joint], Float)] = [([.neck, .root], 0.105), ([.leftShoulder, .leftElbow, .leftWrist], 0.038), ([.rightShoulder, .rightElbow, .rightWrist], 0.038),
                                                            ([.leftShoulder, .rightShoulder], 0.05), ([.leftHip, .leftKnee, .leftAnkle], 0.055), ([.rightHip, .rightKnee, .rightAnkle], 0.055), ([.neck, .head], 0.045)]

    func picture(of bodies: [BodyPose], aspect: Float) -> CVPixelBuffer? {
        draw(bodies, aspect, 720, kCVPixelFormatType_32BGRA, CGColorSpace(name: CGColorSpace.sRGB)!, CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue,
             room: CGColor(red: 0.80, green: 0.76, blue: 0.72, alpha: 1), person: CGColor(red: 0.22, green: 0.28, blue: 0.46, alpha: 1))
    }

    func mask(of bodies: [BodyPose], aspect: Float) -> CVPixelBuffer? {
        draw(bodies, aspect, 512, kCVPixelFormatType_OneComponent8, CGColorSpaceCreateDeviceGray(), CGImageAlphaInfo.none.rawValue, room: CGColor(gray: 0, alpha: 1), person: CGColor(gray: 1, alpha: 1))
    }

    private func draw(_ bodies: [BodyPose], _ aspect: Float, _ height: Int, _ format: OSType, _ space: CGColorSpace, _ info: UInt32, room: CGColor, person: CGColor) -> CVPixelBuffer? {
        let width = Int((Float(height) * aspect / 2).rounded()) * 2, h = CGFloat(height)
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, format, [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &made)
        guard let made else { return nil }
        CVPixelBufferLockBaseAddress(made, [])
        defer { CVPixelBufferUnlockBaseAddress(made, []) }
        guard let c = CGContext(data: CVPixelBufferGetBaseAddress(made), width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(made), space: space, bitmapInfo: info) else { return nil }
        c.setFillColor(room)
        c.fill(CGRect(x: 0, y: 0, width: width, height: height))
        c.setStrokeColor(person)
        c.setFillColor(person)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        for body in bodies {
            // Unmirrored, the way a camera sees it.
            func spot(_ j: BodyPose.Joint) -> CGPoint { CGPoint(x: CGFloat(aspect - body[j].x) * h, y: CGFloat(body[j].y) * h) }
            for (joints, wide) in Self.limbs {
                c.setLineWidth(CGFloat(wide) * h)
                c.addLines(between: joints.map(spot))
                c.strokePath()
            }
            c.fillEllipse(in: CGRect(origin: spot(.head), size: .zero).insetBy(dx: -0.038 * h, dy: -0.050 * h))
        }
        return made
    }
}

/// Reads the film of a mask from front to back, always the picture that was asked for.
@MainActor
private final class MatteFilm {
    private let reader: AVAssetReader, output: AVAssetReaderTrackOutput
    private var index = -1, last: CVPixelBuffer?

    init?(besides footage: URL) async {
        let url = footage.deletingPathExtension().path + "-matte.mp4"
        guard FileManager.default.fileExists(atPath: url) else { return nil }
        let asset = AVURLAsset(url: URL(fileURLWithPath: url))
        guard let track = try? await asset.loadTracks(withMediaType: .video).first, let reader = try? AVAssetReader(asset: asset) else { return nil }
        output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange])
        self.reader = reader
        reader.add(output)
        reader.startReading()
    }

    func mask(at wanted: Int) -> CVPixelBuffer? {
        while index < wanted, let next = output.copyNextSampleBuffer() {
            index += 1
            if index == wanted, let picture = CMSampleBufferGetImageBuffer(next) { last = bright(picture) }
        }
        return index == wanted ? last : nil
    }

    /// The brightness alone, in a buffer of its own.
    private func bright(_ picture: CVPixelBuffer) -> CVPixelBuffer? {
        var made: CVPixelBuffer?
        let w = CVPixelBufferGetWidth(picture), h = CVPixelBufferGetHeight(picture)
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_OneComponent8, [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &made)
        guard let made else { return nil }
        CVPixelBufferLockBaseAddress(picture, .readOnly)
        CVPixelBufferLockBaseAddress(made, [])
        defer { CVPixelBufferUnlockBaseAddress(made, []); CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
        guard let from = CVPixelBufferGetBaseAddressOfPlane(picture, 0), let to = CVPixelBufferGetBaseAddress(made) else { return nil }
        for y in 0..<h { memcpy(to + y * CVPixelBufferGetBytesPerRow(made), from + y * CVPixelBufferGetBytesPerRowOfPlane(picture, 0), w) }
        return made
    }
}
#endif
