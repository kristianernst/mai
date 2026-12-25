@preconcurrency import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Vision

/// Seven seconds that go round and round. The seam sits in the middle of the file, where the end of one round
/// flows into the start of the next, so the file itself begins and ends on two neighbouring pictures of the film.
enum ClipSeam {
    /// Pictures from one end to the other. Space takes its time, people change over in the few in the middle.
    static let length = 24, quick = 7

    /// Of the moments in which everybody stands the same way, the two that also look the same.
    @concurrent static func pick(_ film: URL, _ review: DanceReview) async -> DanceReview.Loop? {
        let loops = review.loops(), notes = review.take.notes
        guard loops.count > 1 else { return loops.first }
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: film))
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        maker.maximumSize = CGSize(width: 240, height: 240)
        func thumbs(_ index: Int) async -> [CIImage] {
            var all = [CIImage]()
            for step in [0, 3] {
                let time = CMTime(seconds: notes[min(notes.count - 1, index + step)].time + 0.001, preferredTimescale: 6000)
                if let image = try? await maker.image(at: time).image { all.append(CIImage(cgImage: image)) }
            }
            return all
        }
        var best = (loop: loops[0], cost: Float.infinity)
        for loop in loops {
            guard !Task.isCancelled else { return nil }
            let a = await thumbs(loop.from), b = await thumbs(loop.to)
            guard a.count == 2, b.count == 2 else { continue }
            let mask = figures([notes[loop.from], notes[loop.to]], review.take, a[0].extent)
            let cost = 0.35 * loop.cost + zip(a, b).reduce(Float(0)) { $0 + apart($1.0, $1.1, mask) }
            if cost < best.cost { best = (loop, cost) }
        }
        return best.loop
    }

    /// How different two pictures are. People count most.
    private static func apart(_ a: CIImage, _ b: CIImage, _ mask: CIImage) -> Float {
        func mean(_ image: CIImage) -> Float {
            let filter = CIFilter.areaAverage()
            (filter.inputImage, filter.extent) = (image, a.extent)
            var pixel = SIMD4<Float>.zero
            ClipPress.context.render(filter.outputImage!, toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: ClipPress.colours)
            return (pixel.x + pixel.y + pixel.z) / 3
        }
        let difference = a.applyingFilter("CIDifferenceBlendMode", parameters: [kCIInputBackgroundImageKey: b])
        let people = difference.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: mask])
        return 3 * mean(people) / max(0.02, mean(mask)) + mean(difference)
    }

    /// Roughly where the dancer and Juju are, white on black, with soft edges.
    static func figures(_ notes: [DanceTake.Note], _ take: DanceTake, _ box: CGRect) -> CIImage {
        let h = 240, w = max(1, Int(CGFloat(h) * box.width / box.height)), unit = CGFloat(h)
        guard let page = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return CIImage(color: .white).cropped(to: box) }
        page.setFillColor(gray: 1, alpha: 1)
        page.setStrokeColor(gray: 1, alpha: 1)
        page.setLineCap(.round)
        page.setLineJoin(.round)
        func spot(_ p: SIMD2<Float>) -> CGPoint { let q = take.place(p); return CGPoint(x: CGFloat(q.x) * unit, y: CGFloat(q.y) * unit) }
        for note in notes {
            let juju = spot(SIMD2(note.juju.x, note.juju.floor)), tall = CGFloat(note.juju.size / take.frame.height) * unit
            page.addPath(CGPath(roundedRect: CGRect(x: juju.x - 0.74 * tall, y: juju.y - 0.14 * tall, width: 1.48 * tall, height: 1.36 * tall), cornerWidth: 0.3 * tall, cornerHeight: 0.3 * tall, transform: nil))
            page.fillPath()
            guard let body = note.body, let torso = body.torso else { continue }
            let size = CGFloat(torso / take.frame.height) * unit, head = spot(body.point(.head))
            page.fillEllipse(in: CGRect(x: head.x - 0.36 * size, y: head.y - 0.42 * size, width: 0.72 * size, height: 0.92 * size))
            for (line, wide) in BodyPose.lines {
                let points = line.filter { body.sees($0) }.map { spot(body.point($0)) }
                guard points.count > 1 else { continue }
                page.setLineWidth(CGFloat(wide) * size)
                page.addLines(between: points)
                page.strokePath()
            }
        }
        let grow = CGAffineTransform(scaleX: box.width / CGFloat(w), y: box.height / CGFloat(h))
        return CIImage(cgImage: page.makeImage()!, options: [.colorSpace: NSNull()]).clampedToExtent().applyingGaussianBlur(sigma: 3).transformed(by: grow).cropped(to: box)
    }

    @concurrent static func write(_ film: URL, _ loop: DanceReview.Loop, _ take: DanceTake, _ painter: ClipPainter, to file: URL) async throws {
        let notes = take.notes, rate = ClipSheet.rate, half = Double(length / 2) / rate
        let from = notes[loop.from].time - half, to = notes[loop.to].time - half, opening = notes[loop.opening].time
        let count = Int(((to - from) * rate).rounded()), first = Int(((to - opening) * rate).rounded())
        // The start of the next round, to blend into.
        let next = try await ClipReel(film, from: from, to: from + 2 * half)
        var reel = try await ClipReel(film, from: opening, to: to + 2 * half)
        let writer = try ClipWriter(file), morph = Morph()
        do {
            for index in 0..<count {
                try Task.checkCancellation()
                let time = Double(index) / rate, k = index - first
                if k == length { reel = try await ClipReel(film, from: from + 2 * half, to: opening) }
                let moment = k < length ? opening + time : from + Double(k) / rate
                guard let picture = try reel.picture(at: moment) else { throw ClipPress.Failure.noPicture }
                var image = CIImage(cvPixelBuffer: picture)
                if (0..<length).contains(k) {
                    let other = from + Double(k) / rate
                    guard let coming = try next.picture(at: other) else { throw ClipPress.Failure.noPicture }
                    let mask = figures([notes[take.index(at: moment)], notes[take.index(at: other)]], take, image.extent)
                    image = morph.blend(image, CIImage(cvPixelBuffer: coming), people: Self.share(k, of: quick), space: Self.share(k, of: length), mask)
                }
                try await writer.add(painter.paint(image, at: time, film: moment))
            }
            try await writer.finish()
        } catch {
            writer.cancel()
            throw error
        }
    }

    /// How far a change is that takes this many pictures, right in the middle of the seam.
    private static func share(_ k: Int, of pictures: Int) -> Float {
        let t = min(1, max(0, (Float(k) + 0.5 - Float(length - pictures) / 2) / Float(pictures)))
        return t * t * (3 - 2 * t)
    }

    /// Moves people towards where they are in the other picture, so an arm glides across instead of fading.
    final class Morph {
        private static let kernel: CIKernel? = try? CIKernel.kernels(withMetalString: """
            #include <CoreImage/CoreImage.h>
            using namespace metal;
            [[stitchable]] float4 morph(coreimage::sampler a, coreimage::sampler b, coreimage::sampler ab, coreimage::sampler ba, coreimage::sampler mask,
                                        float people, float space, coreimage::destination d) {
                float2 p = d.coord();
                float m = saturate(mask.sample(mask.transform(p)).x);
                float2 f = ab.sample(ab.transform(p)).xy * m, g = ba.sample(ba.transform(p)).xy * m;
                float4 one = a.sample(a.transform(p - f * people)), two = b.sample(b.transform(p - g * (1 - people)));
                return mix(one, two, mix(space, people, m));
            }
            """).first

        func blend(_ a: CIImage, _ b: CIImage, people: Float, space: Float, _ mask: CIImage) -> CIImage {
            var there = CIImage(color: .black).cropped(to: a.extent), back = there
            // Finding out where everything went is slow. Only needed while people change over.
            if people > 0, people < 1, let one = try? Self.flow(from: a, to: b), let two = try? Self.flow(from: b, to: a) { (there, back) = (one, two) }
            let plain = a.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: b, kCIInputTimeKey: people])
            return Self.kernel?.apply(extent: a.extent, roiCallback: { _, box in box.insetBy(dx: -200, dy: -200) },
                                      arguments: [a.clampedToExtent(), b.clampedToExtent(), there, back, mask, people, space]) ?? plain
        }

        /// How far each pixel travels, in pixels with y up.
        static func flow(from a: CIImage, to b: CIImage) throws -> CIImage {
            // Vision wants two pictures of exactly the same size, and prepares itself for each new size for seconds.
            let wide = 288, high = 512
            func small(_ image: CIImage) throws -> CVPixelBuffer {
                var buffer: CVPixelBuffer?
                CVPixelBufferCreate(nil, wide, high, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &buffer)
                guard let buffer else { throw ClipPress.Failure.noPicture }
                let shrink = CGAffineTransform(scaleX: CGFloat(wide) / image.extent.width, y: CGFloat(high) / image.extent.height)
                ClipPress.context.render(image.clampedToExtent().transformed(by: shrink), to: buffer, bounds: CGRect(x: 0, y: 0, width: wide, height: high), colorSpace: ClipPress.colours)
                return buffer
            }
            let request = VNGenerateOpticalFlowRequest(targetedCVPixelBuffer: try small(b))
            (request.computationAccuracy, request.outputPixelFormat) = (accuracy, kCVPixelFormatType_TwoComponent32Float)
            try VNImageRequestHandler(cvPixelBuffer: try small(a)).perform([request])
            guard let field = request.results?.first?.pixelBuffer else { throw ClipPress.Failure.noPicture }
            let image = CIImage(cvPixelBuffer: field, options: [.colorSpace: NSNull()])
            let grow = CGAffineTransform(scaleX: a.extent.width / image.extent.width, y: a.extent.height / image.extent.height)
            return image.clampedToExtent().transformed(by: grow).applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: grow.a, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: -grow.d, z: 0, w: 0)
            ])
        }

        private static let accuracy = VNGenerateOpticalFlowRequest.ComputationAccuracy.high
    }
}

extension BodyPose {
    /// Limbs as lines, with how thick they are in torsos.
    static let lines: [([Joint], Float)] = [
        ([.neck, .root], 0.75), ([.leftShoulder, .rightShoulder], 0.5), ([.leftHip, .rightHip], 0.6),
        ([.leftShoulder, .leftElbow, .leftWrist], 0.44), ([.rightShoulder, .rightElbow, .rightWrist], 0.44),
        ([.leftHip, .leftKnee, .leftAnkle], 0.5), ([.rightHip, .rightKnee, .rightAnkle], 0.5)
    ]
}
