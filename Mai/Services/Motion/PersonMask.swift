import CoreVideo
import Vision

/// Vision's rough mask of everybody in a picture, on the device. It remembers the last one to stay calm.
///
/// This is Vision's older interface on purpose: the same mask in a third of the time. Two masks at once can crash
/// inside of Vision, so there is one queue for the whole app and everything that asks for one uses it.
final class PersonMask: @unchecked Sendable {
    static let queue = DispatchQueue(label: "com.mai.dance.mask", qos: .userInitiated)

    private let request = VNGeneratePersonSegmentationRequest(), handler = VNSequenceRequestHandler()

    init() {
        // Slightly closer to the truth than `accurate`, and six times as fast. `fast` is four times as far off.
        request.qualityLevel = .balanced
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
    }

    /// Only on `queue`. 384 by 512 for an upright picture, 0 room and 255 person.
    func find(in picture: CVPixelBuffer) throws -> CVPixelBuffer? {
        dispatchPrecondition(condition: .onQueue(Self.queue))
        try handler.perform([request], on: picture)
        return request.results?.first?.pixelBuffer
    }
}

/// Which parts of a mask belong to somebody. A lamp or a face on a poster can look like a person for a moment.
struct Islands {
    static let width = 96, height = 128
    /// 255 where the mask counts.
    private(set) var keep = [UInt8](repeating: 0, count: width * height)
    /// The share of the picture that's kept, 0 to 1.
    private(set) var share: Float = 0

    /// `places` are joints, from 0 to 1 in the picture's own space, v down.
    init(_ mask: CVPixelBuffer, places: [SIMD2<Float>]) {
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(mask)?.assumingMemoryBound(to: UInt8.self) else { return }
        let w = Self.width, h = Self.height, mw = CVPixelBufferGetWidth(mask), mh = CVPixelBufferGetHeight(mask), row = CVPixelBufferGetBytesPerRow(mask)
        var body = [Bool](repeating: false, count: w * h), label = [Int](repeating: -1, count: w * h)
        for y in 0..<h { for x in 0..<w {
            let u = (2 * x + 1) * mw / (2 * w), v = (2 * y + 1) * mh / (2 * h)
            body[y * w + x] = max(base[v * row + u], base[max(0, v - 1) * row + max(0, u - 1)]) > 26
        } }
        var sizes = [Int](), stack = [Int]()
        for start in body.indices where body[start] && label[start] < 0 {
            var size = 0
            label[start] = sizes.count
            stack = [start]
            while let i = stack.popLast() {
                size += 1
                let x = i % w, y = i / w
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1)] {
                    let a = x + dx, b = y + dy, j = b * w + a
                    guard a >= 0, a < w, b >= 0, b < h, body[j], label[j] < 0 else { continue }
                    label[j] = sizes.count
                    stack.append(j)
                }
            }
            sizes.append(size)
        }
        var isSomebody = sizes.map { $0 > w * h / 80 }
        // Joints can lie a little outside of the picture when somebody walks out of it.
        for place in places where place.x > -0.05 && place.x < 1.05 && place.y > -0.05 && place.y < 1.05 {
            let x = min(w - 1, max(0, Int(place.x * Float(w)))), y = min(h - 1, max(0, Int(place.y * Float(h))))
            for b in max(0, y - 2)...min(h - 1, y + 2) { for a in max(0, x - 2)...min(w - 1, x + 2) where label[b * w + a] >= 0 { isSomebody[label[b * w + a]] = true } }
        }
        var count = 0
        for y in 0..<h { for x in 0..<w where label[y * w + x] >= 0 && isSomebody[label[y * w + x]] {
            count += 1
            // With a little room around it, so that no edge is cut twice.
            for b in max(0, y - 2)...min(h - 1, y + 2) { for a in max(0, x - 2)...min(w - 1, x + 2) { keep[b * w + a] = 255 } }
        } }
        share = Float(count) / Float(w * h)
    }
}
