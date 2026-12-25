import CoreGraphics
import simd

/// The colours of a song's cover, and what a world makes of them. It keeps its own light and dark, and
/// its hues turn together, so its neighbours stay neighbours and its opposite stays one.
struct SpaceTint: Equatable, Sendable {
    /// In OKLab, the most striking one first, and how much of the cover each takes.
    struct Dot: Equatable, Sendable { var lab: SIMD3<Float>, share: Float }
    let dots: [Dot]

    init(dots: [Dot]) { self.dots = dots }

    /// No hue turns further towards a cover than this, or green northern light turns yellow. In radians.
    private static let most: Float = 0.42
    /// From here on a colour counts as one. Below it's a grey with a hint of something.
    private static let colourful: Float = 0.09
    /// How much of its own colours Stardust keeps under a black and white cover.
    private static let pearl: Float = 0.2

    /// Deep, body, accent, glow and spark in OKLab, in and out. `share` is how much a world takes.
    /// `wholly` is for Stardust, which has no colours of its own to lose.
    func dress(_ own: [SIMD3<Float>], share: Float = 1, wholly: Bool = false) -> [SIMD3<Float>] {
        guard own.count == 5, let first = dots.first else { return own }
        if wholly { return paint(own) }
        let size = Self.chroma(first.lab), colour = min(1, size / Self.colourful)
        // A second colour only counts when it really is another one.
        let second = dots.dropFirst().filter { $0.share > 0.06 && Self.chroma($0.lab) > max(0.05, 0.5 * size) && abs(Self.way($0.lab, first.lab)) > 0.6 }
            .max { $0.share * Self.chroma($0.lab) < $1.share * Self.chroma($1.lab) }

        // The cover's colour meets the one it's closest to, and the others come along.
        func closest(_ dot: Dot, without taken: Int? = nil) -> Int { [1, 2, 3].filter { $0 != taken }.min { abs(Self.way(own[$0], dot.lab)) < abs(Self.way(own[$1], dot.lab)) } ?? 1 }
        func turn(_ i: Int, _ dot: Dot) -> Float { let way = Self.way(own[i], dot.lab); return min(Self.most, abs(way) * 0.45) * (way < 0 ? -1 : 1) * share * colour }
        let one = closest(first), all = turn(one, first)
        var turns = [Float](repeating: all, count: 5)
        if let second {
            let other = closest(second, without: one)
            turns[other] = turn(other, second)
            // Two hues that were apart stay apart, or a world loses its picture.
            let isClear = [(1, 2), (1, 3), (2, 3)].allSatisfy { a, b in
                let before = abs(Self.way(own[a], own[b])), after = abs(Self.way(Self.turned(own[a], by: turns[a]), Self.turned(own[b], by: turns[b])))
                return after > before * 0.85
            }
            if !isClear { turns[other] = all }
        }
        // A black and white cover takes a little colour away, and never makes a world grey.
        return zip(own, turns).map { Self.turned($0, by: $1, chroma: 1 - 0.3 * share * (1 - colour)) }
    }

    /// The cover itself, in the light of Stardust. Up to three of its colours, each with a place of its own:
    /// the arms, the dust and the heart. The world adds their neighbours and one opposite by itself.
    private func paint(_ own: [SIMD3<Float>]) -> [SIMD3<Float>] {
        let colours = dots.filter { Self.chroma($0.lab) > 0.03 && $0.share > 0.03 }
        // Black and white stays black and white, with the shimmer of a pearl.
        guard let first = colours.first else { return own.map { Self.turned($0, by: 0, chroma: Self.pearl) } }
        let least = max(0.04, 0.4 * Self.chroma(first.lab))
        var hues = [first.lab]
        for dot in colours.dropFirst().sorted(by: { $0.share * Self.chroma($0.lab) > $1.share * Self.chroma($1.lab) }) where hues.count < 3 {
            if Self.chroma(dot.lab) > least, hues.allSatisfy({ abs(Self.way($0, dot.lab)) > 0.45 }) { hues.append(dot.lab) }
        }
        // The lighter one of the first two is the light in the arms. Dark yellow dust would be mud.
        if hues.count > 1, hues[1].x > hues[0].x { hues.swapAt(0, 1) }
        // What the cover doesn't have comes from right next to its colour. Yellow goes to orange, green to turquoise.
        let arms = hues[0], angle = atan2(arms.z, arms.y)
        let dust = hues.count > 1 ? hues[1] : Self.turned(arms, by: angle > 2.05 ? 0.55 : -0.55)
        let heart = hues.count > 2 ? hues[2] : Self.turned(arms, by: angle > 1.1 ? -0.45 : 0.45)
        func part(_ lab: SIMD3<Float>, _ light: ClosedRange<Float>, _ most: Float) -> SIMD3<Float> {
            let size = max(0.001, Self.chroma(lab)), new = min(light.upperBound, max(light.lowerBound, lab.x))
            // A dark colour in more light needs more colour as well, or dark red becomes a dusty pink.
            let lift = min(2.2, max(1, new / max(0.05, lab.x)))
            return Self.turned(SIMD3(new, lab.y, lab.z), by: 0, chroma: min(most, size * 1.1 * lift) / size)
        }
        return [part(dust, own[0].x ... own[0].x, 0.04), part(dust, 0.45 ... 0.58, 0.18), part(arms, 0.64 ... 0.82, 0.20), part(heart, 0.84 ... 0.90, 0.11), part(heart, own[4].x ... own[4].x, 0.03)]
    }

    // MARK: - Turning colours

    static func chroma(_ lab: SIMD3<Float>) -> Float { simd_length(lab.yz) }

    /// The short way around the wheel from one hue to another, in radians.
    static func way(_ from: SIMD3<Float>, _ to: SIMD3<Float>) -> Float {
        let angle = atan2(to.z, to.y) - atan2(from.z, from.y)
        return angle - (angle / (2 * .pi)).rounded() * 2 * .pi
    }

    static func turned(_ lab: SIMD3<Float>, by angle: Float, chroma: Float = 1, light: Float = 1) -> SIMD3<Float> {
        let c = cos(angle) * chroma, s = sin(angle) * chroma
        return SIMD3(lab.x * light, lab.y * c - lab.z * s, lab.y * s + lab.z * c)
    }

    // MARK: - Reading a cover

    /// Nil when there's nothing to see in it.
    init?(_ image: CGImage) {
        let side = 32
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let isDrawn = bytes.withUnsafeMutableBytes { raw in
            guard let context = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard isDrawn else { return nil }
        func light(_ byte: UInt8) -> Float { let x = Float(byte) / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        self.init(pixels: stride(from: 0, to: bytes.count, by: 4).compactMap { i in
            bytes[i + 3] > 128 ? Self.lab(SIMD3(light(bytes[i]), light(bytes[i + 1]), light(bytes[i + 2]))) : nil
        })
    }

    /// Sorts them into five heaps. Colour weighs more than grey, so a red dress on a white wall counts.
    init?(pixels: [SIMD3<Float>]) {
        let weights = pixels.map { min(1, 0.06 + simd_length($0.yz) * 6) * (0.35 + 0.65 * min(1, $0.x / 0.35)) }
        guard pixels.count > 16, let strongest = weights.indices.max(by: { weights[$0] < weights[$1] }) else { return nil }
        var middles = [pixels[strongest]]
        // Each new heap starts as far from the others as it gets, so the same cover always gives the same colours.
        while middles.count < 5 {
            let far = pixels.indices.map { i in (middles.map { simd_distance_squared($0, pixels[i]) }.min() ?? 0) * weights[i] }
            middles.append(pixels[far.indices.max { far[$0] < far[$1] } ?? strongest])
        }
        var sizes = [Float](repeating: 0, count: 5)
        for _ in 0..<8 {
            var sums = [SIMD3<Float>](repeating: .zero, count: 5)
            sizes = [Float](repeating: 0, count: 5)
            for (pixel, weight) in zip(pixels, weights) {
                let i = middles.indices.min { simd_distance_squared(middles[$0], pixel) < simd_distance_squared(middles[$1], pixel) } ?? 0
                sums[i] += pixel * weight; sizes[i] += weight
            }
            for i in 0..<5 where sizes[i] > 0 { middles[i] = sums[i] / sizes[i] }
        }
        let all = max(1e-6, sizes.reduce(0, +))
        dots = zip(middles, sizes).map { Dot(lab: $0, share: $1 / all) }.filter { $0.share > 0.02 }
            .sorted { $0.share * (0.4 + min(1, simd_length($0.lab.yz) * 8)) > $1.share * (0.4 + min(1, simd_length($1.lab.yz) * 8)) }
    }

    // MARK: - OKLab, the same numbers as in Space.h

    static func lab(_ c: SIMD3<Float>) -> SIMD3<Float> {
        let lms = SIMD3(simd_dot(c, SIMD3(0.4122214708, 0.5363325363, 0.0514459929)), simd_dot(c, SIMD3(0.2119034982, 0.6806995451, 0.1073969566)), simd_dot(c, SIMD3(0.0883024619, 0.2817188376, 0.6299787005)))
        let r = SIMD3(cbrt(lms.x), cbrt(lms.y), cbrt(lms.z))
        return SIMD3(simd_dot(r, SIMD3(0.2104542553, 0.7936177850, -0.0040720468)), simd_dot(r, SIMD3(1.9779984951, -2.4285922050, 0.4505937099)), simd_dot(r, SIMD3(0.0259040371, 0.7827717662, -0.8086757660)))
    }

    private static func raw(_ c: SIMD3<Float>) -> SIMD3<Float> {
        var lms = SIMD3(c.x + 0.3963377774 * c.y + 0.2158037573 * c.z, c.x - 0.1055613458 * c.y - 0.0638541728 * c.z, c.x - 0.0894841775 * c.y - 1.2914855480 * c.z)
        lms = lms * lms * lms
        return SIMD3(simd_dot(lms, SIMD3(4.0767416621, -3.3077115913, 0.2309699292)), simd_dot(lms, SIMD3(-1.2684380046, 2.6097574011, -0.3413193965)), simd_dot(lms, SIMD3(-0.0041960863, -0.7034186147, 1.7076147010)))
    }

    /// Two linear colours that meet without turning grey on the way, as `blend` in Space.h.
    static func blend(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
        t <= 0 ? a : t >= 1 ? b : simd_max(raw(simd_mix(lab(a), lab(b), SIMD3(repeating: t))), .zero)
    }

    /// Too much colour for its light turns paler, never darker.
    static func linear(_ lab: SIMD3<Float>) -> SIMD3<Float> {
        func fits(_ c: SIMD3<Float>) -> Bool { c.min() >= -0.0005 && c.max() <= 1.001 }
        var colour = raw(lab)
        if !fits(colour) {
            var low: Float = 0, high: Float = 1
            for _ in 0..<12 { let k = (low + high) / 2; if fits(raw(SIMD3(lab.x, lab.y * k, lab.z * k))) { low = k } else { high = k } }
            colour = raw(SIMD3(lab.x, lab.y * low, lab.z * low))
        }
        return simd_clamp(colour, .zero, .one)
    }
}

/// The key the colours of a world are in. It moves on every eight bars, back and forth, and a drop
/// pushes it further and leaves it there. The world itself decides how much of it to take.
struct SpaceKey: Equatable, Sendable {
    /// How far everything has turned, in radians, never more than `most` to either side.
    private(set) var angle: Float = 0
    static let most: Float = 40 * .pi / 180

    private var from: Float = 0, to: Float = 0, start = 0.0, lasts = 4.0, next: Double?, side: Float, count = 0
    private let seed: Float

    init(seed: Float) { (self.seed, side) = (seed, seed < 0.5 ? 1 : -1) }

    mutating func advance(to beats: Double, isDrop: Bool) {
        let due = next ?? (beats / 4).rounded(.up) * 4 + 32
        next = due
        if isDrop {
            // Towards the side with more room, all of it within a beat.
            let push = angle > 0.02 ? -Self.most : angle < -0.02 ? Self.most : side * Self.most
            go(to: angle + push, at: beats, over: 1)
            next = (beats / 4).rounded(.up) * 4 + 32
        } else if beats >= due {
            count += 1
            let chance = (seed * 97 + Float(count) * 0.618).truncatingRemainder(dividingBy: 1), step = (15 + 10 * chance) * .pi / 180
            side = -side
            if abs(to + side * step) > Self.most { side = -side }
            go(to: to + side * step, at: due, over: 4)
            next = due + 32
        }
        let k = Float(min(1, max(0, (beats - start) / lasts)))
        angle = from + (to - from) * k * k * (3 - 2 * k)
    }

    private mutating func go(to goal: Float, at beat: Double, over beats: Double) {
        (from, to, start, lasts) = (angle, min(Self.most, max(-Self.most, goal)), beat, beats)
    }
}

private extension SIMD3<Float> {
    var yz: SIMD2<Float> { SIMD2(y, z) }
}
