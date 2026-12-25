import CoreVideo

/// Views of pictures that the graphics chip is still reading, together with the cache they came from.
/// A view that goes back while another thread clears away its cache crashes, so the cache always goes last.
final class PictureViews: @unchecked Sendable {
    private let cache: CVMetalTextureCache
    private var views = [CVMetalTexture]()

    init(_ cache: CVMetalTextureCache) { self.cache = cache }
    deinit { views.removeAll() }

    func keep(_ view: CVMetalTexture) { views.append(view) }
}
