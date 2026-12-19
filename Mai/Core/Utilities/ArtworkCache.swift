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

    init(session: URLSession = .shared) {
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
            defer { self.inFlight.removeValue(forKey: url) }
            guard let (data, response) = try? await sessionRef.data(from: url),
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let decoded = UIImage(data: data) else {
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
        cache.removeAllObjects()
    }
}
