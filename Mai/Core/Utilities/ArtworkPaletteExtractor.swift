import CoreGraphics
import UIKit

/// Pure-CPU album artwork palette extractor (zero GPU/Metal usage, safe in background).
/// Uses a 12-bucket dominant hue histogram on a 12x12 downscaled bitmap so multi-color covers
/// (e.g. silver-blue + warm gold) pick a true dominant color present in the artwork rather than
/// averaging through nonexistent midpoint hues.
enum ArtworkPaletteExtractor {
    static func extractPalette(from image: UIImage) -> VibePalette? {
        guard let cgImage = image.cgImage else { return nil }
        let width = 12
        let height = 12
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: width * height * bytesPerPixel)

        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else {
            return nil
        }

        context.interpolationQuality = .low
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let bucketCount = 12
        var bucketWeight = [Double](repeating: 0, count: bucketCount)
        var bucketHueSum = [Double](repeating: 0, count: bucketCount)
        var bucketSatSum = [Double](repeating: 0, count: bucketCount)
        var bucketBrightSum = [Double](repeating: 0, count: bucketCount)
        var totalWeight: Double = 0

        for idx in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[idx]) / 255.0
            let g = Double(pixels[idx + 1]) / 255.0
            let b = Double(pixels[idx + 2]) / 255.0
            let a = Double(pixels[idx + 3]) / 255.0
            guard a > 0.5 else { continue }

            let maxC = max(r, g, b)
            let minC = min(r, g, b)
            let delta = maxC - minC
            let brightness = maxC
            let saturation = maxC > 0 ? (delta / maxC) : 0

            // Ignore near-black, washed-out white, and colorless monochrome pixels
            guard saturation > 0.16, brightness > 0.16, brightness < 0.96 else { continue }

            var hue: Double = 0
            if delta > 0 {
                if maxC == r {
                    hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
                } else if maxC == g {
                    hue = ((b - r) / delta) + 2
                } else {
                    hue = ((r - g) / delta) + 4
                }
                hue /= 6.0
                if hue < 0 { hue += 1.0 }
            }

            let weight = saturation * (0.45 + 0.55 * brightness)
            let bin = min(bucketCount - 1, max(0, Int(hue * Double(bucketCount))))
            bucketWeight[bin] += weight
            bucketHueSum[bin] += hue * weight
            bucketSatSum[bin] += saturation * weight
            bucketBrightSum[bin] += brightness * weight
            totalWeight += weight
        }

        guard totalWeight > 0.35,
              let bestBin = bucketWeight.indices.max(by: { bucketWeight[$0] < bucketWeight[$1] }),
              bucketWeight[bestBin] > 0 else {
            return nil
        }

        let w = bucketWeight[bestBin]
        let primaryHue = bucketHueSum[bestBin] / w
        let secondaryHue = (primaryHue + 0.045).truncatingRemainder(dividingBy: 1.0)
        let avgSat = bucketSatSum[bestBin] / w
        let avgBright = bucketBrightSum[bestBin] / w

        let energy = min(0.74, max(0.24, avgSat * 0.70 + avgBright * 0.18))
        let isWarm = primaryHue <= 0.16 || primaryHue >= 0.88
        let warmth = isWarm ? min(0.84, max(0.55, avgSat)) : min(0.45, max(0.20, 0.35 * avgBright))

        return VibePalette(
            primaryHue: primaryHue,
            secondaryHue: secondaryHue,
            energy: energy,
            warmth: warmth
        )
    }
}
