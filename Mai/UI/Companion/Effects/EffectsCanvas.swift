import QuartzCore
import Synchronization
import SwiftUI

/// Two layers of light over the whole picture, one behind Juju and one in front.
/// They're gone from the screen while there's nothing to see.
@MainActor
final class EffectsCanvas {
    let back = EffectsSurface(), front = EffectsSurface()
    private(set) var budget = EffectsBudget()
    private var renderer: CompanionRenderer?, arrival: Task<Void, Never>?
    var trunk: TrunkShape { renderer?.effects?.trunk ?? .none }
    private let returned = Mutex((waiting: 0, seconds: 0.0))
    /// Soft light doesn't need every pixel of a phone.
    private static let finest: CGFloat = 2

    func show(_ picture: EffectsPicture, in frame: DanceFrame) {
        guard let renderer, let effects = renderer.effects else {
            if arrival == nil { arrival = Task { [weak self] in self?.renderer = await CompanionBody.renderer } }
            return
        }
        let (waiting, seconds) = returned.withLock { ($0.waiting, $0.seconds) }, info = ProcessInfo.processInfo
        let isEmpty = picture.isEmpty
        if back.isHidden != isEmpty { (back.isHidden, front.isHidden) = (isEmpty, isEmpty) }
        guard !isEmpty, waiting < 2, back.window != nil, let commands = renderer.queue.makeCommandBuffer() else { return }
        if seconds > 0 { budget.adjust(after: seconds, warmth: .now, saver: info.isLowPowerModeEnabled) }
        var picture = picture
        picture.amount = budget.amount
        let scale = min(back.traitCollection.displayScale, Self.finest) * (budget.isCoarse ? 0.6 : 1)
        var drawn = false
        for (surface, layer) in [(back, EffectsRenderer.Layer.back), (front, .front)] {
            guard let drawable = surface.next(scale: scale, device: renderer.device) else { continue }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = drawable.texture
            (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (.clear, .store)
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            guard let e = commands.makeRenderCommandEncoder(descriptor: pass) else { continue }
            effects.draw(picture, layer, in: frame, lines: Float(drawable.texture.height), into: e)
            e.endEncoding()
            commands.present(drawable)
            drawn = true
        }
        guard drawn else { return }
        returned.withLock { $0.waiting += 1 }
        commands.addCompletedHandler { [weak self] buffer in
            let seconds = buffer.gpuEndTime - buffer.gpuStartTime
            self?.returned.withLock { $0 = ($0.waiting - 1, seconds) }
            CompanionMeter.record(gpu: seconds)
        }
        commands.commit()
    }
}

final class EffectsSurface: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    private var metal: CAMetalLayer { layer as! CAMetalLayer }  // Guaranteed by layerClass.

    init(isOpaque: Bool = false) {
        super.init(frame: .zero)
        (self.isOpaque, isUserInteractionEnabled, isHidden) = (isOpaque, false, true)
        (metal.isOpaque, metal.pixelFormat, metal.framebufferOnly) = (isOpaque, EffectsRenderer.format, true)
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        accessibilityElementsHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Made in code") }

    /// Room above white, for lights that shine on a screen that can.
    var glows = false {
        didSet {
            guard glows != oldValue else { return }
            metal.pixelFormat = glows ? .rgba16Float : EffectsRenderer.format
            metal.colorspace = CGColorSpace(name: glows ? CGColorSpace.extendedSRGB : CGColorSpace.sRGB)
            metal.wantsExtendedDynamicRangeContent = glows
        }
    }

    func next(scale: CGFloat, device: any MTLDevice) -> (any CAMetalDrawable)? {
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        guard size.width >= 1, size.height >= 1 else { return nil }
        if metal.device == nil { metal.device = device }
        if metal.drawableSize != size { (metal.contentsScale, metal.drawableSize) = (scale, size) }
        return metal.nextDrawable()
    }
}

/// Puts one of the layers on the stage. The front one brings the picture for both.
struct EffectsLayer: UIViewRepresentable {
    let surface: EffectsSurface
    var frame = DanceFrame(), picture: EffectsPicture?, canvas: EffectsCanvas?

    func makeUIView(context: Context) -> UIView { UIView() }

    /// In a box of its own, like the camera's picture.
    func updateUIView(_ box: UIView, context: Context) {
        if surface.superview !== box {
            surface.frame = box.bounds
            surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            box.isUserInteractionEnabled = false
            box.addSubview(surface)
        }
        if let picture { canvas?.show(picture, in: frame) }
    }
}

extension EffectsBudget.Warmth {
    /// How warm the phone is right now.
    static var now: Self {
        #if DEBUG
        // A simulator never gets warm by itself. 1 is fair, 2 serious, 3 critical.
        let heat = UserDefaults.standard.integer(forKey: "MAI_HEAT")
        if heat > 0, let state = ProcessInfo.ThermalState(rawValue: heat) { return .init(state) }
        #endif
        return .init(ProcessInfo.processInfo.thermalState)
    }

    init(_ state: ProcessInfo.ThermalState) {
        self = switch state {
        case .nominal: .cool
        case .fair: .fair
        case .serious: .serious
        default: .critical
        }
    }
}
