@preconcurrency import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import Vision

/// One picture of the dance as a poster. The name of the aura stands in space, behind the dancer.
enum AuraCard {
    /// What Instagram and Snapchat leave free in a story.
    static let free = CGRect(x: 72, y: 270, width: 936, height: 1290)

    /// Looks at the best poses and takes the sharpest one.
    @concurrent static func pick(_ film: URL, _ review: DanceReview) async -> Int? {
        let poses = review.poses(), notes = review.take.notes
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: film))
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        var sharp = [(index: Int, value: Float)]()
        for index in poses {
            guard !Task.isCancelled else { return nil }
            guard let picture = try? await maker.image(at: CMTime(seconds: notes[index].time + 0.001, preferredTimescale: 6000)).image else { continue }
            sharp.append((index, sharpness(CIImage(cgImage: picture), notes[index], review.take)))
        }
        let top = max(0.0001, sharp.map(\.value).max() ?? 1)
        // The order they came in counts too: a slightly softer picture of a better pose wins.
        return sharp.enumerated().max { a, b in
            a.element.value / top - 0.06 * Float(a.offset) < b.element.value / top - 0.06 * Float(b.offset)
        }?.element.index ?? poses.first
    }

    /// How much fine detail there is in the face and around the hands.
    private static func sharpness(_ picture: CIImage, _ note: DanceTake.Note, _ take: DanceTake) -> Float {
        guard let body = note.body, let torso = body.torso else { return 0 }
        let high = picture.extent.height, side = CGFloat(torso / take.frame.height) * high * 0.7
        let detail = picture.applyingFilter("CIEdges", parameters: [kCIInputIntensityKey: 4])
        var sum: Float = 0
        for (joint, weight) in [(BodyPose.Joint.head, Float(2)), (.leftWrist, 1), (.rightWrist, 1)] where body.sees(joint) {
            let p = take.place(body.point(joint)), box = CGRect(x: CGFloat(p.x) * high - side / 2, y: CGFloat(p.y) * high - side / 2, width: side, height: side).intersection(picture.extent)
            guard !box.isEmpty else { continue }
            let mean = CIFilter.areaAverage()
            (mean.inputImage, mean.extent) = (detail, box)
            var pixel = SIMD4<Float>.zero
            ClipPress.context.render(mean.outputImage!, toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: nil)
            sum += weight * (pixel.x + pixel.y + pixel.z)
        }
        return sum
    }

    /// The dancer, white on nothing. The same cut-out people know from the lock screen. Only for this one
    /// picture, on the phone, and gone right after.
    private static func matte(_ picture: CIImage, at body: [CGPoint], near figure: CIImage) -> CIImage? {
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(ciImage: picture)
        try? handler.perform([request])
        guard let found = request.results?.first, !body.isEmpty else { return nil }
        // Whatever stands where their body is. A planet is a thing too.
        let map = found.instanceMask
        CVPixelBufferLockBaseAddress(map, .readOnly)
        let w = CVPixelBufferGetWidth(map), h = CVPixelBufferGetHeight(map), row = CVPixelBufferGetBytesPerRow(map)
        let labels = CVPixelBufferGetBaseAddress(map)!.assumingMemoryBound(to: UInt8.self)
        let hits = body.map { p in
            Int(labels[min(h - 1, max(0, Int(p.y / ClipSheet.size.height * CGFloat(h)))) * row + min(w - 1, max(0, Int(p.x / ClipSheet.size.width * CGFloat(w))))])
        }.filter { $0 > 0 }
        CVPixelBufferUnlockBaseAddress(map, .readOnly)
        guard hits.count * 2 > body.count, let mask = try? found.generateScaledMaskForImage(forInstances: IndexSet(hits), from: handler) else { return nil }
        // A planet right behind them may have come along. It stays in space.
        let close = figure.applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: 24]).applyingFilter("CIColorClamp").cropped(to: picture.extent)
        return CIImage(cvPixelBuffer: mask, options: [.colorSpace: NSNull()]).applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: close]).applyingFilter("CIMaskToAlpha").cropped(to: picture.extent)
    }

    @concurrent static func make(_ film: URL, _ take: DanceTake, at index: Int) async throws -> CIImage {
        let note = take.notes[index], maker = AVAssetImageGenerator(asset: AVURLAsset(url: film))
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        let still = CIImage(cgImage: try await maker.image(at: CMTime(seconds: note.time + 0.001, preferredTimescale: 6000)).image)
        let camera = ClipCamera(take, [DanceReview.Part(start: note.time, length: 0)]), sheet = CGRect(origin: .zero, size: ClipSheet.size)
        let picture = camera.frame(still, at: note.time).cropped(to: sheet)
            .applyingFilter("CISharpenLuminance", parameters: ["inputSharpness": 0.35, "inputRadius": 1.6]).cropped(to: sheet)
        let core = [BodyPose.Joint.head, .neck, .root, .leftShoulder, .rightShoulder].filter { note.body?.sees($0) == true }
        let person = matte(picture, at: core.map { camera.onSheet(note.body!.point($0), note, take) }, near: camera.frame(ClipSeam.figures([note], take, still.extent), at: note.time))

        // The name goes where their hands or head reach into it, but never so far that nobody can read it.
        var page = picture
        let top = crown(note, camera, take)
        if let (name, y) = await lettering(note.scene.aura ?? "").lazy.compactMap({ name in fit(name, top, person).map { (name, $0) } }).first {
            let letters = name.image.transformed(by: CGAffineTransform(translationX: 0, y: name.ink.minY - y))
            let glow = note.scene.light
            let halo = letters.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0, y: 0, z: 0, w: glow.red), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: glow.green), "inputBVector": CIVector(x: 0, y: 0, z: 0, w: glow.blue)
            ]).applyingGaussianBlur(sigma: 34).cropped(to: sheet)
            page = letters.composited(over: halo.faded(0.8).composited(over: page))
            if let person { page = picture.applyingFilter("CIBlendWithAlphaMask", parameters: [kCIInputBackgroundImageKey: page, kCIInputMaskImageKey: person]) }
        }
        let area = CGRect(x: free.minX, y: 1000, width: free.width, height: free.maxY - 1000)
        let size = CardWords.size, spot = camera.quietSpot(take, [DanceReview.Part(start: note.time, length: 0)], for: size, in: area)
        if let words = await ClipWords.draw(CardWords(scene: note.scene), in: spot, .bottomLeading) { page = words.composited(over: page) }
        return page.cropped(to: sheet)
    }

    private struct Name { var image: CIImage, ink: CGRect, lines: Int }

    /// Two words stand on two lines if that can be read, or else on one.
    @MainActor
    private static func lettering(_ text: String) -> [Name] {
        let words = text.split(separator: " ").map(String.init), box = CGRect(x: 56, y: free.minY, width: 968, height: 600)
        return (words.count == 2 ? [words, [text]] : [[text]]).filter { $0 != [""] }.compactMap { lines in
            ClipWords.draw(CardName(lines: lines), in: box, .top).map { Name(image: $0, ink: $0.inkedBox, lines: lines.count) }
        }
    }

    /// How far down the name can stand.
    private static func fit(_ name: Name, _ top: CGFloat, _ person: CIImage?) -> CGFloat? {
        guard !name.ink.isEmpty else { return nil }
        let height = name.ink.height, low = free.minY
        guard let person else { return name.lines == 1 ? max(low, top - height - 24) : top - height - 24 > low ? top - height - 24 : nil }
        var y = max(low, top - height * 0.72)
        while y > low, hidden(name, at: y, by: person) > 0.42 { y = max(low, y - 16) }
        return name.lines == 1 || hidden(name, at: y, by: person) <= 0.42 ? y : nil
    }

    /// The top of their head on the sheet, y down.
    private static func crown(_ note: DanceTake.Note, _ camera: ClipCamera, _ take: DanceTake) -> CGFloat {
        guard let body = note.body, let torso = body.torso else { return 560 }
        return camera.onSheet(body.point(.head) + SIMD2(0, torso * 0.42), note, take).y
    }

    /// How much of the worst letter somebody is in front of. One lost letter makes a name hard to read.
    private static func hidden(_ name: Name, at y: CGFloat, by person: CIImage) -> CGFloat {
        let letters = name.image.transformed(by: CGAffineTransform(translationX: 0, y: name.ink.minY - y))
        let covered = letters.applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: person])
        func columns(_ image: CIImage, _ box: CGRect) -> [Float] {
            let flat = image.cropped(to: box).transformed(by: CGAffineTransform(translationX: -box.minX, y: -box.minY)).applyingFilter("CIColumnAverage", parameters: [kCIInputExtentKey: CIVector(x: 0, y: 0, z: box.width, w: box.height)])
            var row = [SIMD4<Float>](repeating: .zero, count: Int(box.width))
            ClipPress.context.render(flat, toBitmap: &row, rowBytes: row.count * 16, bounds: CGRect(x: 0, y: 0, width: row.count, height: 1), format: .RGBAf, colorSpace: nil)
            // About the width of a letter each, overlapping.
            let wide = max(1, row.count / 9)
            return (0..<24).map { i in let a = i * (row.count - wide) / 23; return row[a..<a + wide].reduce(0) { $0 + $1.w } / Float(wide) }
        }
        let high = name.ink.height / CGFloat(name.lines)
        return CGFloat((0..<name.lines).flatMap { line -> [Float] in
            let box = CGRect(x: name.ink.minX, y: ClipSheet.size.height - y - high * CGFloat(line + 1), width: name.ink.width, height: high)
            return zip(columns(covered, box), columns(letters, box)).map { $1 > 0.05 ? $0 / $1 : 0 }
        }.max() ?? 0)
    }

    /// A JPEG that says what it is. No place, no phone, no date.
    static func save(_ card: CIImage, to file: URL) throws {
        guard let image = ClipPress.context.createCGImage(card, from: CGRect(origin: .zero, size: ClipSheet.size), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!),
              let target = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { throw ClipPress.Failure.noFile }
        CGImageDestinationAddImage(target, image, [
            kCGImageDestinationLossyCompressionQuality: 0.94,
            kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCaptionAbstract: ClipNote.text, kCGImagePropertyIPTCExtDigitalSourceType: "http://cv.iptc.org/newscodes/digitalsourcetype/composite"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFImageDescription: ClipNote.text]
        ] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw ClipPress.Failure.noFile }
    }
}

extension CIImage {
    /// The box around solid ink, y down on the sheet.
    var inkedBox: CGRect {
        let k: CGFloat = 0.125, small = transformed(by: CGAffineTransform(scaleX: k, y: k)), box = small.extent.integral, w = Int(box.width), h = Int(box.height)
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        ClipPress.context.render(small, toBitmap: &pixels, rowBytes: w * 4, bounds: box, format: .RGBA8, colorSpace: nil)
        var ink = CGRect.null
        for y in 0..<h { for x in 0..<w where pixels[(y * w + x) * 4] > 100 { ink = ink.union(CGRect(x: x, y: y, width: 1, height: 1)) } }
        return ink.isNull ? .zero : CGRect(x: ink.minX / k, y: ink.minY / k, width: ink.width / k, height: ink.height / k)
    }
}

/// As wide as the poster.
struct CardName: View {
    let lines: [String]
    var body: some View {
        VStack(spacing: -28) {
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .font(.system(size: 250, weight: .heavy).width(.expanded))
                    .tracking(-4)
                    .lineLimit(1)
                    .minimumScaleFactor(0.2)
            }
        }
        .foregroundStyle(.white)
    }
}

struct CardWords: View {
    let scene: DanceTake.Scene
    nonisolated static let size = CGSize(width: 420, height: 206)

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !scene.song.isEmpty {
                Text(scene.song).font(.system(size: 46, weight: .bold)).lineLimit(2)
                Text(scene.artist).font(.system(size: 38, weight: .medium)).lineLimit(1).opacity(0.88)
            }
            ClipCredit(isInSpace: scene.aura != nil).padding(.top, 20)
        }
        .minimumScaleFactor(0.7)
        .modifier(Legible())
    }
}
