import SwiftUI
import UIKit
import simd

/// One of the collectible discs, seen from the front, for standing behind a cover.
///
/// Give it a square frame the size of the disc, and the angle to show in degrees,
/// clockwise. The angle is all that drives it: water and weather move exactly as far
/// as the disc has turned, so they slow, stop and start again with it. The same
/// angle twice costs nothing.
///
/// Until the disc is ready `placeholder` stands in, and the disc then fades in over it.
/// `PlayerLibrary.shared.preload(id)` ahead of time makes that a matter of one frame.
struct CollectibleDisc<Placeholder: View>: View {
    private let id: PlayerItem.ID
    private let label: UIImage?
    private let tint: Color
    private let angle: Double
    private let isLocked: Bool
    private let placeholder: Placeholder
    @State private var isShown = false

    /// - Parameters:
    ///   - id: A disc from `PlayerCatalog.discs`. An unknown one shows the black record.
    ///   - label: The song's cover, printed on the label. Without one the label is plain `tint`.
    ///   - angle: Degrees, clockwise. It may wrap round at 360.
    ///   - isLocked: Shows an uncoloured cast. Turning it off plays the colour in.
    init(id: PlayerItem.ID, label: UIImage?, tint: Color, angle: Double, isLocked: Bool = false, @ViewBuilder placeholder: () -> Placeholder) {
        self.id = id
        self.label = label
        self.tint = tint
        self.angle = angle
        self.isLocked = isLocked
        self.placeholder = placeholder()
    }

    var body: some View {
        let item = PlayerCatalog.item(id, .disc) ?? PlayerCatalog.defaultDisc
        ZStack {
            if !isShown { placeholder }
            DiscSurface(item: item, label: label, tint: tint, angle: angle, isLocked: isLocked) { isShown = true }
        }
        // Said here and not by the surface, so whoever places the disc can hide it.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isLocked ? "Locked. \(item.looks)" : item.looks)
        .accessibilityAddTraits(.isImage)
    }
}

extension CollectibleDisc where Placeholder == EmptyView {
    init(id: PlayerItem.ID, label: UIImage?, tint: Color, angle: Double, isLocked: Bool = false) {
        self.init(id: id, label: label, tint: tint, angle: angle, isLocked: isLocked) { EmptyView() }
    }
}

/// Kept to one platform view on purpose. A long chain of SwiftUI modifiers costs
/// tens of milliseconds the first time it is built, right when the player opens.
private struct DiscSurface: UIViewRepresentable {
    let item: PlayerItem
    let label: UIImage?
    let tint: Color
    let angle: Double
    let isLocked: Bool
    let onShown: @MainActor () -> Void

    func makeUIView(context: Context) -> DiscView { DiscView(onShown: onShown) }

    func updateUIView(_ view: DiscView, context: Context) {
        let color = tint.resolve(in: context.environment)
        view.show(item, label: label, tint: SIMD3(color.linearRed, color.linearGreen, color.linearBlue), angle: angle,
                  isLocked: isLocked, isDark: context.environment.colorScheme == .dark)
    }

    static func dismantleUIView(_ view: DiscView, coordinator: ()) { view.close() }
}

final class DiscView: UIView {
    /// Something on its way from one state to the next. 1 is there.
    private struct Fade {
        var value = 1.0
        mutating func step(_ amount: Double) { value = min(1, value + amount) }
        var eased: Float { let t = Float(value); return t * t * (3 - 2 * t) }
    }

    private struct Standing { let key: Int; let item: PlayerItem }

    private static var nextKey = 1
    /// Room round the disc, so a crust or a corner is never clipped.
    private static let bleed = 0.04

    private let picture = CAMetalLayer()
    private let onShown: @MainActor () -> Void
    private var feed: PlayerFeed?
    private var link: CADisplayLink?
    private var lastTick = 0.0

    private var wanted: PlayerItem?
    private var now: Standing?, before: Standing?
    private var swap = Fade()
    private var image: UIImage?
    private var cover: PlayerScene.CoverID?, oldCover: PlayerScene.CoverID?
    private var print = Fade()
    private var isPrinting = false
    private var tint = SIMD3<Float>(repeating: 0.5)
    private var angle = 0.0, turned = 0.0, lastAngle: Double?
    private var isLocked = false, reveal = 1.0
    private var night = 0.0, isDark = false
    private var isPlaced = false, waited = 0.0

    init(onShown: @escaping @MainActor () -> Void) {
        self.onShown = onShown
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        picture.pixelFormat = .bgra8Unorm
        picture.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        picture.isOpaque = false
        picture.framebufferOnly = true
        picture.maximumDrawableCount = 2
        picture.opacity = 0
        layer.addSublayer(picture)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Made in code") }

    // MARK: What to show

    func show(_ item: PlayerItem, label: UIImage?, tint: SIMD3<Float>, angle: Double, isLocked: Bool, isDark: Bool) {
        #if PLAYER_LAB
        let began = CACurrentMediaTime()
        defer { PlayerProbe.shared.compose(CACurrentMediaTime() - began) }
        #endif
        if let lastAngle {
            // The shortest way from the last angle, so wrapping at 360 is not a jump.
            let step = (angle - lastAngle).remainder(dividingBy: 360)
            turned += max(0, step)
        }
        lastAngle = angle
        self.angle = angle
        self.tint = tint
        self.isDark = isDark
        if isLocked != self.isLocked || !isPlaced {
            if !isPlaced || isLocked { reveal = isLocked ? 0 : 1 }
            self.isLocked = isLocked
        }
        if !isPlaced { night = isDark ? 1 : 0 }
        isPlaced = true
        if item != wanted { want(item) }
        if label !== image {
            image = label
            isPrinting = label != nil
            if label == nil { cover = nil; oldCover = nil; print = Fade() }
        }
        settle()
        post()
    }

    private func want(_ item: PlayerItem) {
        let library = PlayerLibrary.shared
        if let wanted { library.leave(wanted.id) }
        library.use(item.id)
        wanted = item
        Task {
            await library.prepare([item])
            guard self.wanted == item, library.isReady(item) else { return }
            before = now
            now = Standing(key: Self.nextKey, item: item)
            Self.nextKey += 1
            // The first one fades in as a layer. Any later one fades in over the last.
            swap = Fade(value: before == nil ? 1 : 0)
            settle()
            post()
        }
    }

    func close() {
        link?.invalidate()
        link = nil
        feed?.close()
        if let wanted { PlayerLibrary.shared.leave(wanted.id) }
        for disc in [now, before] { if let disc { PlayerLibrary.shared.renderer?.drain(disc.key) } }
        wanted = nil
    }

    // MARK: Fades

    private var isFading: Bool {
        isPrinting || print.value < 1 || swap.value < 1 || (reveal < 1 && !isLocked) || night != (isDark ? 1 : 0) || (now != nil && feed == nil)
    }

    /// Fades run on their own link, because Mai stops asking for frames when the music stops.
    private func settle() {
        guard isFading, window != nil, link == nil else { return }
        lastTick = CACurrentMediaTime()
        link = CADisplayLink(target: Ticker(self), selector: #selector(Ticker.tick))
        link?.add(to: .main, forMode: .common)
    }

    /// A display link keeps its target alive, so it gets this instead of the view.
    private final class Ticker: NSObject {
        weak var view: DiscView?
        init(_ view: DiscView) { self.view = view }
        @MainActor @objc func tick(_ link: CADisplayLink) { if let view { view.tick() } else { link.invalidate() } }
    }

    private func tick() {
        let time = CACurrentMediaTime(), seconds = min(0.1, time - lastTick)
        lastTick = time
        waited += seconds
        if isPrinting, let image, let id = PlayerLibrary.shared.cover(image), PlayerLibrary.shared.renderer?.hasCover(id) == true {
            // Nothing has been shown yet, so there is nothing to fade from.
            print = Fade(value: feed == nil ? 1 : 0)
            oldCover = cover
            cover = id
            isPrinting = false
        }
        print.step(seconds / 0.28)
        swap.step(seconds / 0.18)
        if swap.value >= 1, let gone = before { PlayerLibrary.shared.renderer?.drain(gone.key); before = nil }
        if !isLocked { reveal = min(1, reveal + seconds / (UIAccessibility.isReduceMotionEnabled ? 0.3 : 1.7)) }
        let target = isDark ? 1.0 : 0
        night += max(-seconds / 0.35, min(seconds / 0.35, target - night))
        post()
        if !isFading { link?.invalidate(); link = nil }
    }

    // MARK: Drawing

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { link?.invalidate(); link = nil } else { settle(); post() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height) * (1 + 2 * Self.bleed)
        let scale = min(3, max(1, traitCollection.displayScale)), pixels = (side * scale).rounded()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.contentsScale = scale
        picture.frame = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        CATransaction.commit()
        guard pixels >= 1, picture.drawableSize.width != pixels else { return }
        picture.drawableSize = CGSize(width: pixels, height: pixels)
        post()
    }

    private func post() {
        guard let now, let renderer = PlayerLibrary.shared.renderer, picture.drawableSize.width > 1, bounds.width > 0 else { return }
        if feed == nil {
            // Wait a moment for the label, rather than show a blank one and change it.
            guard !isPrinting || waited > 0.25 else { return }
            picture.device = renderer.device
            feed = PlayerFeed(layer: picture, renderer: renderer) { [weak self] in self?.appear() }
        }
        feed?.post(scene(now))
    }

    private func appear() {
        picture.opacity = 1
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.duration = 0.22
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        picture.add(fade, forKey: "appear")
        // The stand-in can go once it is covered.
        Task { try? await Task.sleep(for: .seconds(0.24)); onShown() }
    }

    private func scene(_ now: Standing) -> PlayerScene {
        let side = Float(min(bounds.width, bounds.height))
        var scene = PlayerScene()
        scene.camera.size = SIMD2(repeating: side * Float(1 + 2 * Self.bleed))
        scene.camera.scale = side / 2
        scene.camera.target = [0, 0, 0.06]
        scene.tint = tint
        scene.night = Float(night)
        scene.time = Float((turned / 24).truncatingRemainder(dividingBy: 2400))
        if let before { scene.discs.append(disc(before, scene.time)) }
        var top = disc(now, scene.time)
        top.opacity = swap.eased
        top.place = .shift([0, 0, before == nil ? 0 : 0.001])
        scene.discs.append(top)
        return scene
    }

    private func disc(_ standing: Standing, _ time: Float) -> PlayerScene.Disc {
        var disc = PlayerScene.Disc()
        disc.id = standing.key
        disc.item = standing.item.id
        disc.angle = Float(angle * .pi / 180)
        disc.time = time
        disc.cover = cover
        disc.oldCover = oldCover
        disc.coverMix = print.eased
        disc.song = PlayerScene.seed(standing.item.id)
        disc.reveal = Float(reveal)
        disc.groove = 0.62      // The garden, raked all the way.
        disc.sound = SIMD4(0, 0, 100, 100)
        if standing.item.id == "deep-end" { Self.float(&disc) }
        return disc
    }

    /// The duck keeps to the side that shows, swimming against the current.
    private static func float(_ disc: inout PlayerScene.Disc) {
        let t = disc.time, around = -0.10 + 0.07 * sin(t * 0.9), r: Float = 0.755
        let at = SIMD3<Float>(cos(around) * r, sin(around) * r, 0.068 + 0.005 * sin(t * 2.3))
        disc.rider = .shift(at) * .turn(around + .pi / 2 + 0.12 * sin(t * 1.3), [0, 0, 1]) * .turn(0.06 * sin(t * 1.9), [1, 0, 0])
        let a = disc.angle
        disc.riderAt = [cos(a) * at.x - sin(a) * at.y, sin(a) * at.x + cos(a) * at.y]
    }
}
