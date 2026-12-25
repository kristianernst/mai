import Foundation
import UIKit

/// Shared bounded in-memory album artwork cache with single-flight request coalescing.
/// Eliminates duplicate downloads between Lock Screen `AudioDirector`, dynamic palette extraction,
/// Companion pill, Now Playing vinyl sleeve, and Up Next rows—and prevents sleeve flicker.
@MainActor
final class ArtworkCache {
    static let shared = ArtworkCache()

    private let cache = NSCache<NSURL, UIImage>()
    private let session: URLSession
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]

    init(session: URLSession = .maiMedia) {
        self.session = session
        cache.countLimit = 48
        cache.totalCostLimit = 24 * 1024 * 1024 // 24 MB cap
    }

    func cachedImage(for url: URL) -> UIImage? {
        cache.object(forKey: url as NSURL)
    }

    func image(for url: URL) async -> UIImage? {
        if let hit = cache.object(forKey: url as NSURL) {
            return hit
        }
        if let existing = inFlight[url] {
            return await existing.value
        }

        let sessionRef = session
        let task = Task<UIImage?, Never> {
            defer {
                if !Task.isCancelled { self.inFlight.removeValue(forKey: url) }
            }
            guard let (data, response) = try? await sessionRef.data(from: url),
                  !Task.isCancelled,
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let decoded = UIImage(data: data)?.withoutBars() else {
                return nil
            }
            let cost = Int(decoded.size.width * decoded.size.height * decoded.scale * decoded.scale * 4)
            self.cache.setObject(decoded, forKey: url as NSURL, cost: max(1, cost))
            return decoded
        }
        inFlight[url] = task
        return await task.value
    }

    func removeAll() {
        for task in inFlight.values { task.cancel() }
        inFlight.removeAll()
        cache.removeAllObjects()
    }
}

extension UIImage {
    /// A still from a video often has black bars of its own. A square cover only loses broad
    /// ones that run from edge to edge. A frame, or a thin line, is somebody's design.
    func withoutBars() -> UIImage {
        guard let source = cgImage, source.width * 10 > source.height * 9 else { return self }
        let isWide = source.width * 5 > source.height * 6
        // A small grey copy is enough to find them.
        let columns = 48, rows = 90
        var dots = [UInt8](repeating: 0, count: columns * rows)
        let isDrawn = dots.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(source, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        guard isDrawn else { return self }
        func isBlack(_ row: Int) -> Bool { dots[(row * columns)..<((row + 1) * columns)].allSatisfy { $0 < 24 } }
        let top = (0..<rows).prefix(while: isBlack).count, bottom = (0..<rows).reversed().prefix(while: isBlack).count
        // Bars come in pairs of the same height. A dark sky doesn't.
        let least = isWide ? 3 : 8
        guard top >= least, bottom >= least, abs(top - bottom) <= 3, top + bottom < rows * 3 / 5 else { return self }
        if !isWide {
            let middle = top..<(rows - bottom)
            func isBlackColumn(_ column: Int) -> Bool { middle.allSatisfy { dots[$0 * columns + column] < 24 } }
            guard !isBlackColumn(0), !isBlackColumn(columns - 1) else { return self }
        }
        let height = CGFloat(source.height) / CGFloat(rows)
        let picture = CGRect(x: 0, y: CGFloat(top) * height, width: CGFloat(source.width), height: CGFloat(rows - top - bottom) * height).integral
        return source.cropping(to: picture).map { UIImage(cgImage: $0, scale: scale, orientation: imageOrientation) } ?? self
    }
}
