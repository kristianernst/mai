import AVFoundation
import CoreImage
import Metal
import MetalKit
import Synchronization
import UIKit

/// Films the two of you, once somebody has asked for it: the whole dance as it was on screen, with the sound in the
/// room. It waits in a temporary folder until it's saved, shared or thrown away.
final class DanceFilm: FrameTap {
    /// Mai's side of a picture, the way it was on screen.
    struct Shot: Sendable {
        var scene: CompanionScene
        var spot: DanceSpot
        var light = EffectsPicture()

        /// Its square on the dance floor, and the fire of the limbo on every side of it.
        var square: (left: Float, low: Float, side: Float) {
            let own = spot.size / DanceSpot.share, side = own * scene.room
            return (spot.x - side / 2, spot.floor - own * DanceSpot.feet - (side - own) / 2, side)
        }
    }

    let size: CGSize
    /// Width over height of what the film shows.
    let view: Float
    /// The stage brings every picture itself, so the film is exactly what's on screen.
    private let isInSpace: Bool
    private let latest = Mutex<Shot?>(nil)
    private let reel: Mutex<Reel>
    private let artist: Artist

    private struct Reel: @unchecked Sendable {
        let writer: AVAssetWriter, input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor
        /// Nil without a microphone.
        let ear: AVAssetWriterInput?
        let maxDuration: Double
        let minFreeBytes: Int64
        let availableBytes: @Sendable () -> Int64?
        var began: Double?, last = 0.0, lastSpaceCheck = -Double.infinity
        var isDone = false
        /// `finish()` or `cancel()` has closed the writer.
        var isClosed = false
        /// It ended early: too long, a full phone, or the writer failed. What's there is kept.
        var isCapped = false
        /// The room as it was, until somebody knows where the hands were in it.
        var waiting = [(room: CVPixelBuffer, shot: Shot, time: Double)]()

        func page() -> CVPixelBuffer? {
            guard let pool = adaptor.pixelBufferPool else { return nil }
            var page: CVPixelBuffer?
            return CVPixelBufferPoolCreatePixelBuffer(nil, pool, &page) == kCVReturnSuccess ? page : nil
        }

        mutating func stopRecording() {
            isDone = true
            isCapped = true
            waiting.removeAll()
        }

        /// True once nothing more can be written.
        mutating func checkHealth(at time: Double) -> Bool {
            if isDone { return true }
            if writer.status != .writing {
                stopRecording()
                return true
            }
            if time - lastSpaceCheck >= DanceFilm.spaceCheckInterval {
                lastSpaceCheck = time
                if let free = availableBytes(), free < minFreeBytes {
                    stopRecording()
                    return true
                }
            }
            return false
        }

        /// Whether a picture of this moment comes next and the writer can take it. One past the end stops the film.
        mutating func wants(_ time: Double) -> Bool {
            let elapsed = time - (began ?? time)
            guard elapsed < maxDuration else {
                stopRecording()
                return false
            }
            return input.isReadyForMoreMediaData && (began == nil || elapsed > last)
        }

        mutating func write(_ page: CVPixelBuffer, at time: Double) {
            let began = began ?? time, elapsed = time - began
            guard adaptor.append(page, withPresentationTime: CMTime(seconds: elapsed, preferredTimescale: 600)) else { return stopRecording() }
            (self.began, last) = (began, elapsed)
        }
    }
    /// Joints arrive two or three pictures late. A film can wait for them, so the light sits right on the hands.
    private static let delay = 3
    static let maxDuration = FilmLimit.longest
    /// Leave room on the phone so finishing the file never fails.
    static let minFreeBytes: Int64 = 500_000_000
    private static let spaceCheckInterval: Double = 2

    var isCapped: Bool { reel.withLock(\.isCapped) }

    /// Nil if the phone won't say.
    static func availableDiskBytes() -> Int64? {
        let url = folder.deletingLastPathComponent()
        guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) else { return nil }
        if let available = values.volumeAvailableCapacity { return Int64(available) }
        return values.volumeAvailableCapacityForImportantUsage
    }

    /// Opening a file takes a moment, which would show in the first step of the dance.
    @concurrent static func make(view: Float, renderer: CompanionRenderer, isInSpace: Bool = false, hears: Bool = false) async -> DanceFilm? {
        try? DanceFilm(view: view, renderer: renderer, isInSpace: isInSpace, isLarge: isInSpace && isStrong, hears: hears)
    }

    /// Everything that's on screen. On a very tall phone a bit more, as wide as what people share.
    static func shape(for view: Float) -> Float { min(16.0 / 9, max(9.0 / 16, view)) }

    /// Space has more to show than a room, on a phone with something to spare.
    private static var isStrong: Bool {
        let info = ProcessInfo.processInfo
        return info.physicalMemory > 5_500_000_000 && !info.isLowPowerModeEnabled && [.nominal, .fair].contains(info.thermalState)
    }

    /// `view` is the width of the stage over its height. The film shows the same part of the room.
    init(view: Float, renderer: CompanionRenderer, isInSpace: Bool = false, isLarge: Bool = false, hears: Bool = false,
         maxDuration: Double = DanceFilm.maxDuration, minFreeBytes: Int64 = DanceFilm.minFreeBytes,
         availableBytes: @escaping @Sendable () -> Int64? = DanceFilm.availableDiskBytes) throws {
        if let free = availableBytes(), free < minFreeBytes { throw CocoaError(.fileWriteOutOfSpace) }
        let shape = Self.shape(for: view), short: CGFloat = isLarge ? 1080 : 720
        (self.view, self.isInSpace) = (shape, isInSpace)
        size = shape < 1 ? CGSize(width: short, height: (short / CGFloat(shape) / 2).rounded() * 2)
            : CGSize(width: (short * 4 / 3 * CGFloat(shape) / 2).rounded() * 2, height: short * 4 / 3)
        let folder = Self.folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let writer = try AVAssetWriter(outputURL: folder.appending(path: UUID().uuidString + ".mp4"), fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: isLarge ? 16_000_000 : isInSpace ? 9_000_000 : 7_000_000, AVVideoMaxKeyFrameIntervalDurationKey: 1, AVVideoAllowFrameReorderingKey: false]
        ])
        input.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: size.width,
            kCVPixelBufferHeightKey as String: size.height, kCVPixelBufferMetalCompatibilityKey as String: true
        ])
        writer.add(input)
        let ear = hears ? AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000
        ]) : nil
        if let ear {
            ear.expectsMediaDataInRealTime = true
            writer.add(ear)
        }
        writer.metadata = [Self.note]
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        reel = Mutex(Reel(writer: writer, input: input, adaptor: adaptor, ear: ear,
                          maxDuration: maxDuration, minFreeBytes: minFreeBytes, availableBytes: availableBytes))
        artist = Artist(renderer: renderer, size: size)
    }

    static let caption = "Juju is computer-generated"
    static let folder = FileManager.default.temporaryDirectory.appending(path: "Dance", directoryHint: .isDirectory)
    static let name = "Danced with Juju.mp4"

    /// Films of an earlier dance that nobody kept.
    static func sweep() { try? FileManager.default.removeItem(at: folder) }

    private static var note: AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = .commonIdentifierDescription
        item.value = "Danced with Juju. \(caption)." as NSString
        return item.copy() as! AVMetadataItem
    }

    func show(_ shot: Shot) { latest.withLock { $0 = shot } }

    func take(_ picture: CVPixelBuffer, at time: Double) {
        guard !isInSpace, let shot = latest.withLock({ $0 }) else { return }
        reel.withLock { reel in
            guard !reel.checkHealth(at: time) else { return }
            if let began = reel.began, time - began >= reel.maxDuration {
                while let next = reel.waiting.first, next.time - began < reel.maxDuration, !reel.isDone {
                    develop(&reel, person: shot.light.person)
                }
                reel.stopRecording()
                return
            }
            guard let room = reel.page() else { return }
            artist.copy(picture, view: view, onto: room)
            reel.waiting.append((room, shot, time))
            if reel.waiting.count > Self.delay { develop(&reel, person: shot.light.person) }
        }
    }

    /// The picture on screen once more, at the size of the film. It's written down as soon as the GPU is done.
    func take(_ shot: Shot, in frame: DanceFrame, _ space: SpaceShot, from boards: SpaceBoards, _ painter: SpaceRenderer, at time: Double, _ commands: any MTLCommandBuffer) {
        let page = reel.withLock { reel -> CVPixelBuffer? in
            guard !reel.checkHealth(at: time), reel.wants(time) else { return nil }
            return reel.page()
        }
        guard let page, let kept = artist.draw(shot, in: frame, space, from: boards, painter, at: time, onto: page, commands) else { return }
        let sheet = Sheet(page: page, views: kept)
        commands.addCompletedHandler { [self] _ in
            reel.withLock { reel in
                if !reel.checkHealth(at: time), reel.wants(time) { reel.write(sheet.page, at: time) }
            }
        }
    }
    private struct Sheet: @unchecked Sendable { let page: CVPixelBuffer, views: PictureViews }

    /// The sound begins with the first picture and keeps the microphone's own time, so steps land where they're heard.
    func hear(_ sound: CMSampleBuffer, at time: CMTime) {
        reel.withLock { reel in
            guard !reel.isDone, let ear = reel.ear, let began = reel.began, reel.writer.status == .writing, ear.isReadyForMoreMediaData else { return }
            let start = time - CMTime(seconds: began, preferredTimescale: 1_000_000_000)
            guard start >= .zero, var timing = try? sound.sampleTimingInfo(at: 0) else { return }
            timing.presentationTimeStamp = start
            if let moved = try? CMSampleBuffer(copying: sound, withNewTiming: [timing]) { ear.append(moved) }
        }
    }

    /// The oldest picture that's waiting, with the person as they're known by now.
    private func develop(_ reel: inout Reel, person: EffectsPicture.Person?) {
        var (room, shot, time) = reel.waiting.removeFirst()
        shot.light.person = person
        guard reel.writer.status == .writing else { return reel.stopRecording() }
        guard reel.wants(time), let page = reel.page() else { return }
        artist.draw(room, shot, at: time, view: view, onto: page)
        reel.write(page, at: time)
    }

    /// Ends the film and keeps all of it.
    func finish() async -> URL? {
        let state = reel.withLock { reel -> (url: URL, last: Double, shouldFinish: Bool)? in
            guard !reel.isClosed else { return nil }
            reel.isDone = true
            reel.isClosed = true
            while let last = reel.waiting.last, !reel.isCapped { develop(&reel, person: last.shot.light.person) }
            reel.waiting.removeAll()
            let shouldFinish = reel.writer.status == .writing
            if shouldFinish {
                reel.input.markAsFinished()
                reel.ear?.markAsFinished()
                // The last picture stays for as long as any other, and no sound goes on without one.
                reel.writer.endSession(atSourceTime: CMTime(seconds: reel.last + 1.0 / 30, preferredTimescale: 600))
            }
            return (reel.writer.outputURL, reel.last, shouldFinish)
        }
        guard let state else { return nil }
        if state.shouldFinish {
            await withCheckedContinuation { done in reel.withLock { $0.writer.finishWriting { done.resume() } } }
        }
        guard state.last > 2, reel.withLock({ $0.writer.status }) == .completed else {
            try? FileManager.default.removeItem(at: state.url)
            return nil
        }
        // The name goes along when they share it.
        let film = Self.folder.appending(path: Self.name)
        try? FileManager.default.removeItem(at: film)
        return (try? FileManager.default.moveItem(at: state.url, to: film)) == nil ? state.url : film
    }

    func cancel() {
        let url = reel.withLock { reel -> URL? in
            guard !reel.isClosed else { return nil }
            reel.isDone = true
            reel.isClosed = true
            reel.waiting.removeAll()
            if reel.writer.status == .writing { reel.writer.cancelWriting() }
            return reel.writer.outputURL
        }
        if let url { try? FileManager.default.removeItem(at: url) }
    }
}

/// Puts the room, Mai and the small print together. Used by one thread at a time.
private final class Artist: @unchecked Sendable {
    private let renderer: CompanionRenderer, context: CIContext, size: CGSize
    private let mark: CIImage
    private static let side = 640
    private var cache: CVMetalTextureCache?, print: (any MTLTexture)?
    private var aspect: Float = 0.75
    private var color, depth, target: (any MTLTexture)?
    /// The light behind Mai and in front, as large as the film.
    private let back, front: (any MTLTexture)?

    init(renderer: CompanionRenderer, size: CGSize) {
        self.renderer = renderer
        self.size = size
        context = CIContext(mtlCommandQueue: renderer.queue, options: [.cacheIntermediates: false])
        back = Self.texture(renderer.device, EffectsRenderer.format, Int(size.width), Int(size.height))
        front = Self.texture(renderer.device, EffectsRenderer.format, Int(size.width), Int(size.height))
        let words = Self.print(size)
        mark = CIImage(cgImage: words)
        CVMetalTextureCacheCreate(nil, nil, renderer.device, nil, &cache)
        print = try? MTKTextureLoader(device: renderer.device).newTexture(cgImage: words.cropping(to: CGRect(x: 0, y: 0, width: size.width, height: Self.band(size)))!, options: [.SRGB: false])
    }

    private static func texture(_ device: any MTLDevice, _ format: MTLPixelFormat, _ width: Int, _ height: Int, samples: Int = 1) -> (any MTLTexture)? {
        let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        spec.usage = samples > 1 ? .renderTarget : [.renderTarget, .shaderRead]
        spec.storageMode = .private
        if samples > 1 {
            spec.textureType = .type2DMultisample
            spec.sampleCount = samples
            #if !targetEnvironment(simulator)
            spec.storageMode = .memoryless
            #endif
        }
        return device.makeTexture(descriptor: spec)
    }

    /// The top of the page, where the small print is.
    private static func band(_ size: CGSize) -> CGFloat { (size.height * 0.1).rounded() }

    private static func print(_ size: CGSize) -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (1, false)
        let unit = size.width < size.height ? size.width / 720 : size.height / 960
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let shade = NSShadow()
            (shade.shadowColor, shade.shadowBlurRadius) = (UIColor.black.withAlphaComponent(0.55), 6 * unit)
            func write(_ text: String, _ points: CGFloat, _ weight: UIFont.Weight, _ alpha: CGFloat, _ y: CGFloat) {
                let base = UIFont.systemFont(ofSize: points * unit, weight: weight)
                let font = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: points * unit) } ?? base
                (text as NSString).draw(at: CGPoint(x: 32 * unit, y: y * unit), withAttributes: [.font: font, .foregroundColor: UIColor.white.withAlphaComponent(alpha), .shadow: shade])
            }
            write("danced with Juju", 30, .bold, 0.96, 30)
            write(DanceFilm.caption, 19, .medium, 0.88, 68)
        }
        return image.cgImage!
    }

    private static let colors = CGColorSpace(name: CGColorSpace.itur_709)!

    /// What the film shows of the camera's picture, which goes back to the camera right away.
    func copy(_ picture: CVPixelBuffer, view: Float, onto room: CVPixelBuffer) {
        let image = CIImage(cvPixelBuffer: picture), w = image.extent.width, h = image.extent.height
        let frame = DanceFrame(picture: Float(w / h), view: view), scale = size.height / CGFloat(frame.height)
        // Mirrored, just as the dancer saw it.
        let place = CGAffineTransform(a: -scale / h, b: 0, c: 0, d: scale / h, tx: (w / h - CGFloat(frame.left)) * scale, ty: -CGFloat(frame.bottom) * scale)
        aspect = Float(w / h)
        context.render(image.transformed(by: place), to: room, bounds: CGRect(origin: .zero, size: size), colorSpace: Self.colors)
    }

    func draw(_ room: CVPixelBuffer, _ shot: DanceFilm.Shot, at time: Double, view: Float, onto page: CVPixelBuffer) {
        let frame = DanceFrame(picture: aspect, view: view), scale = size.height / CGFloat(frame.height)
        var image = CIImage(cvPixelBuffer: room, options: [.colorSpace: Self.colors])
        let light = lights(shot.light, frame, at: time)
        if let back = light?.back { image = back.composited(over: image) }
        if let mai = mai(shot.scene, glow: shot.light.glow) {
            let square = shot.square, edge = CGFloat(square.side) * scale, zoom = edge / mai.extent.width
            let x = CGFloat(square.left - frame.left) * scale, y = CGFloat(square.low - frame.bottom) * scale
            // Metal counts rows from the top.
            image = mai.transformed(by: CGAffineTransform(a: zoom, b: 0, c: 0, d: -zoom, tx: x, ty: y + edge)).composited(over: image)
        }
        if let front = light?.front { image = front.composited(over: image) }
        context.render(mark.composited(over: image), to: page, bounds: CGRect(origin: .zero, size: size), colorSpace: Self.colors)
    }

    /// The hands of the person are where they are in this very picture.
    private func lights(_ picture: EffectsPicture, _ frame: DanceFrame, at time: Double) -> (back: CIImage, front: CIImage)? {
        guard !picture.isEmpty, let effects = renderer.effects, let back, let front, let commands = renderer.queue.makeCommandBuffer() else { return nil }
        for (target, layer) in [(back, EffectsRenderer.Layer.back), (front, .front)] {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (.clear, .store)
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            guard let e = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
            effects.draw(picture, layer, in: frame, lines: Float(size.height), time: time, into: e)
            e.endEncoding()
        }
        commands.commit()
        func image(_ texture: any MTLTexture) -> CIImage? {
            CIImage(mtlTexture: texture, options: [.colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])?
                .transformed(by: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: size.height))
        }
        guard let behind = image(back), let before = image(front) else { return nil }
        return (behind, before)
    }

    /// Everything on one page, from the back to the front.
    func draw(_ shot: DanceFilm.Shot, in frame: DanceFrame, _ space: SpaceShot, from boards: SpaceBoards, _ painter: SpaceRenderer, at time: Double,
              onto page: CVPixelBuffer, _ commands: any MTLCommandBuffer) -> PictureViews? {
        var made: CVMetalTexture?
        guard let cache else { return nil }
        let kept = PictureViews(cache)
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, page, nil, SpaceRenderer.format, Int(size.width), Int(size.height), 0, &made)
        guard let made, let target = CVMetalTextureGetTexture(made) else { return nil }
        kept.keep(made)
        for (key, value) in [(kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2), (kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2),
                             (kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2)] { CVBufferSetAttachment(page, key, value, .shouldPropagate) }
        let juju = juju(shot.scene, glow: shot.light.glow, commands)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (.clear, .store)
        guard let e = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        let whole = MTLSize(width: Int(size.width), height: Int(size.height), depth: 1), lines = Float(size.height)
        painter.finish(space, from: boards, onto: whole, e)
        let view = MTLViewport(originX: 0, originY: 0, width: size.width, height: size.height, znear: 0, zfar: 1)
        e.setViewport(view)
        renderer.effects?.draw(shot.light, .back, in: frame, lines: lines, time: time, into: e)
        if let juju {
            let square = shot.square, left = square.left - frame.left, low = square.low - frame.bottom
            let place = SIMD4(left / frame.width, low / frame.height, (left + square.side) / frame.width, (low + square.side) / frame.height)
            painter.stamp(juju, at: place * 2 - 1, whole, e)
        }
        e.setViewport(view)
        renderer.effects?.draw(shot.light, .front, in: frame, lines: lines, time: time, into: e)
        painter.lens(space, from: boards, onto: whole, e)
        if let print { painter.stamp(print, at: SIMD4(-1, 1 - 2 * Float(Self.band(size) / size.height), 1, 1), whole, e) }
        e.endEncoding()
        return kept
    }

    private func mai(_ scene: CompanionScene, glow: DanceEffects.Glow) -> CIImage? {
        guard let commands = renderer.queue.makeCommandBuffer(), let target = juju(scene, glow: glow, commands) else { return nil }
        commands.commit()
        return CIImage(mtlTexture: target, options: [.colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
    }

    private func juju(_ scene: CompanionScene, glow: DanceEffects.Glow, _ commands: any MTLCommandBuffer) -> (any MTLTexture)? {
        // The fire of the limbo needs a larger picture. Juju keeps its pixels in it.
        let around = Int(Float(Self.side) * (scene.room - 1) / 2), side = Self.side + 2 * around
        if target?.width != side {
            color = Self.texture(renderer.device, CompanionRenderer.format, side, side, samples: CompanionRenderer.samples)
            depth = Self.texture(renderer.device, .depth32Float, side, side, samples: CompanionRenderer.samples)
            target = Self.texture(renderer.device, CompanionRenderer.format, side, side)
        }
        guard let color, let depth, let target else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].resolveTexture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1
        // A film is small. Half of the coat is plenty.
        renderer.encode(scene, pixels: Float(Self.side), around: Float(around), share: 0.5, glow: glow, into: pass, commands: commands)
        return target
    }
}
