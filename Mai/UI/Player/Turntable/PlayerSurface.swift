import QuartzCore
import SwiftUI
import UIKit

/// Shows scenes. Clear wherever nothing is drawn, so shadows and light fall on
/// whatever the app has behind it.
struct PlayerSurface: UIViewRepresentable {
    let scene: PlayerScene
    var onFirstFrame: @MainActor () -> Void = {}

    func makeUIView(context: Context) -> PlayerSurfaceView { PlayerSurfaceView(onFirstFrame: onFirstFrame) }
    func updateUIView(_ view: PlayerSurfaceView, context: Context) { view.show(scene) }
    static func dismantleUIView(_ view: PlayerSurfaceView, coordinator: ()) { view.stop() }
}

final class PlayerSurfaceView: UIView {
    override static var layerClass: AnyClass { CAMetalLayer.self }

    private let onFirstFrame: @MainActor () -> Void
    private var feed: PlayerFeed?
    private var scene: PlayerScene?

    init(onFirstFrame: @escaping @MainActor () -> Void) {
        self.onFirstFrame = onFirstFrame
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        let layer = layer as! CAMetalLayer
        layer.pixelFormat = .bgra8Unorm
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.isOpaque = false
        layer.framebufferOnly = true
        // A resize animates the last frame until the next arrives.
        layer.contentsGravity = .resize
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Made in code") }

    func show(_ scene: PlayerScene) {
        guard scene != self.scene else { return }
        self.scene = scene
        post()
    }

    func stop() { feed?.close() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let layer = layer as! CAMetalLayer
        let scale = min(3, max(1, traitCollection.displayScale))
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        guard size.width >= 1, size.height >= 1, layer.drawableSize != size else { return }
        layer.drawableSize = size
        post()
    }

    private func post() {
        guard let scene, (layer as! CAMetalLayer).drawableSize.width >= 1, bounds.width > 0 else { return }
        if feed == nil, let renderer = PlayerLibrary.shared.renderer {
            let layer = layer as! CAMetalLayer
            layer.device = renderer.device
            feed = PlayerFeed(layer: layer, renderer: renderer) { [weak self] in self?.onFirstFrame() }
        }
        feed?.post(scene)
    }
}
