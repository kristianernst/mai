@preconcurrency import AVFoundation
import CoreImage
import VideoToolbox

/// Puts the parts of a clip together, for the player and for the file.
enum ClipPress {
    enum Failure: Error { case noPicture, noFile }

    /// BT.709 the way video is read. `itur_709` has another curve, and the dark would turn milky.
    static let colours = CGColorSpace(name: CGColorSpace.coreMedia709)!
    /// One for all, because making one is slow.
    static let context = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!])

    /// Plays at once, straight from the film, with the words painted in on the fly.
    @concurrent static func preview(_ film: URL, _ cut: DanceReview.Cut, _ painter: ClipPainter) async throws -> (asset: AVComposition, video: AVVideoComposition) {
        let source = AVURLAsset(url: film)
        guard let track = try await source.loadTracks(withMediaType: .video).first else { throw Failure.noPicture }
        let whole = try await track.load(.timeRange), joined = AVMutableComposition()
        guard let line = joined.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw Failure.noPicture }
        for part in cut.parts {
            let range = CMTimeRange(start: CMTime(seconds: part.start, preferredTimescale: 600), duration: CMTime(seconds: part.length, preferredTimescale: 600)).intersection(whole)
            try line.insertTimeRange(range, of: track, at: joined.duration)
        }
        let asset = joined.copy() as! AVComposition
        let filtered = try await AVVideoComposition(applyingFiltersTo: asset) { request in
            let time = request.compositionTime.seconds
            return AVCIImageFilteringResult(resultImage: painter.paint(request.sourceImage, at: time, film: cut.film(time)), ciContext: context)
        }
        let how = AVVideoComposition.Configuration(
            colorPrimaries: AVVideoColorPrimaries_ITU_R_709_2, colorTransferFunction: AVVideoTransferFunction_ITU_R_709_2, colorYCbCrMatrix: AVVideoYCbCrMatrix_ITU_R_709_2,
            customVideoCompositorClass: filtered.customVideoCompositorClass, frameDuration: CMTime(value: 1, timescale: CMTimeScale(ClipSheet.rate)),
            instructions: filtered.instructions, renderSize: ClipSheet.size)
        return (asset, AVVideoComposition(configuration: how))
    }

    /// Writes an upright H.264 file the way TikTok, Reels and Shorts want it: a steady 30 pictures a second,
    /// no edit list, the index in front, and no sound track.
    @concurrent static func write(_ film: URL, _ cut: DanceReview.Cut, _ painter: ClipPainter, to file: URL, progress: @Sendable (Double) -> Void = { _ in }) async throws {
        let count = Int((cut.length * ClipSheet.rate).rounded()), writer = try ClipWriter(file)
        do {
            var index = 0, before = 0.0
            for part in cut.parts {
                let last = min(count, Int(((before + part.length) * ClipSheet.rate).rounded()))
                let reel = try await ClipReel(film, from: part.start, to: part.end)
                while index < last {
                    try Task.checkCancellation()
                    let time = Double(index) / ClipSheet.rate, moment = part.start + time - before
                    guard let picture = try reel.picture(at: moment) else { throw Failure.noPicture }
                    try await writer.add(painter.paint(CIImage(cvPixelBuffer: picture), at: time, film: moment))
                    index += 1
                    progress(Double(index) / Double(count))
                }
                before += part.length
            }
            try await writer.finish()
        } catch {
            writer.cancel()
            throw error
        }
    }
}

/// Goes through a film from front to back.
final class ClipReel {
    private let reader: AVAssetReader, output: AVAssetReaderTrackOutput
    private var now: CVPixelBuffer?, next: (picture: CVPixelBuffer, time: Double)?

    init(_ film: URL, from: Double, to: Double) async throws {
        let source = AVURLAsset(url: film)
        guard let track = try await source.loadTracks(withMediaType: .video).first else { throw ClipPress.Failure.noPicture }
        reader = try AVAssetReader(asset: source)
        output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            // Ten bits, so a dark sky keeps its steps until the grain is on it.
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, kCVPixelBufferMetalCompatibilityKey as String: true
        ])
        output.alwaysCopiesSampleData = false
        reader.timeRange = CMTimeRange(start: CMTime(seconds: max(0, from - 0.1), preferredTimescale: 600), end: CMTime(seconds: to + 0.1, preferredTimescale: 600))
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? ClipPress.Failure.noPicture }
    }

    /// The picture closest to this moment. Moments only ever go forwards.
    func picture(at time: Double) throws -> CVPixelBuffer? {
        while true {
            if next == nil {
                guard let sample = output.copyNextSampleBuffer() else {
                    if reader.status == .failed { throw reader.error ?? ClipPress.Failure.noPicture }
                    return now
                }
                guard let picture = CMSampleBufferGetImageBuffer(sample) else { continue }
                // Read the way it's written, or the dark would turn milky.
                if CVBufferCopyAttachment(picture, kCVImageBufferTransferFunctionKey, nil) == nil { picture.isBT709() }
                next = (picture, CMSampleBufferGetPresentationTimeStamp(sample).seconds)
            }
            guard let coming = next, coming.time <= time + 0.5 / ClipSheet.rate || now == nil else { return now }
            (now, next) = (coming.picture, nil)
        }
    }

    deinit { reader.cancelReading() }
}

final class ClipWriter {
    private let writer: AVAssetWriter, input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor
    private var count = 0

    init(_ file: URL) throws {
        try? FileManager.default.removeItem(at: file)
        writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        writer.metadata = [ClipNote.item]
        let size = ClipSheet.size
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            // Sparkle and smoke suffer when an app compresses them again. Instagram takes 25 Mbit/s at most.
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 21_000_000, kVTCompressionPropertyKey_DataRateLimits as String: [24_500_000 / 8, 1], AVVideoMaxKeyFrameIntervalKey: 30, AVVideoAllowFrameReorderingKey: false,
                                              AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel, AVVideoExpectedSourceFrameRateKey: 30]
        ])
        input.expectsMediaDataInRealTime = false
        input.mediaTimeScale = 600
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelBufferWidthKey as String: size.width,
            kCVPixelBufferHeightKey as String: size.height, kCVPixelBufferMetalCompatibilityKey as String: true
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ClipPress.Failure.noFile }
        writer.startSession(atSourceTime: .zero)
    }

    func add(_ image: CIImage) async throws {
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw writer.error ?? ClipPress.Failure.noFile }
            try await Task.sleep(for: .milliseconds(2))
        }
        var page: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &page) == kCVReturnSuccess, let page else { throw writer.error ?? ClipPress.Failure.noFile }
        page.isBT709()
        ClipPress.context.render(image, to: page, bounds: CGRect(origin: .zero, size: ClipSheet.size), colorSpace: ClipPress.colours)
        guard adaptor.append(page, withPresentationTime: CMTime(value: CMTimeValue(count * 20), timescale: 600)) else { throw writer.error ?? ClipPress.Failure.noFile }
        count += 1
    }

    func finish() async throws {
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(count * 20), timescale: 600))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ClipPress.Failure.noFile }
        try Self.dropEditList(in: writer.outputURL)
    }

    /// Instagram wants none. Apple's writer always adds one that changes nothing, so it becomes empty space.
    static func dropEditList(in file: URL) throws {
        let handle = try FileHandle(forUpdating: file)
        defer { try? handle.close() }
        func search(_ start: UInt64, _ end: UInt64) throws {
            var at = start
            while at + 8 <= end {
                try handle.seek(toOffset: at)
                guard let head = try handle.read(upToCount: 16), head.count >= 8 else { return }
                func number(_ range: Range<Int>) -> UInt64 { head.dropFirst(range.lowerBound).prefix(range.count).reduce(0) { $0 << 8 | UInt64($1) } }
                let size = number(0..<4) == 1 && head.count == 16 ? number(8..<16) : number(0..<4), kind = String(decoding: head.dropFirst(4).prefix(4), as: UTF8.self)
                guard size >= 8 else { return }
                if kind == "moov" || kind == "trak" { try search(at + 8, at + size) }
                if kind == "edts" {
                    try handle.seek(toOffset: at + 4)
                    try handle.write(contentsOf: Data("free".utf8))
                }
                at += size
            }
        }
        try search(0, try handle.seekToEnd())
    }

    func cancel() {
        if writer.status == .writing { writer.cancelWriting() }
        try? FileManager.default.removeItem(at: writer.outputURL)
    }
}

/// What a file says about itself. Nothing about the person, the place or the phone.
enum ClipNote {
    static let text = "Danced with Juju. \(ClipWords.note)."

    static var item: AVMetadataItem {
        let item = AVMutableMetadataItem()
        (item.identifier, item.value) = (.commonIdentifierDescription, text as NSString)
        return item.copy() as! AVMetadataItem
    }
}

private extension CVPixelBuffer {
    func isBT709() {
        CVBufferSetAttachment(self, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(self, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(self, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
    }
}
