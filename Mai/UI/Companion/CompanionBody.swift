import Metal
import QuartzCore
import Synchronization
import SwiftUI

private extension EnvironmentValues {
    @Entry var companionGenre = CompanionGenre.unmarked
    @Entry var companionThemeSelected = false
    @Entry var companionTrack: Int? = nil
    @Entry var companionMeter: AudioDirector?
    @Entry var dancePartner: DancePartner?
    @Entry var danceGlow = DanceEffects.Glow()
    @Entry var danceSpace = CompanionSpace.room
}

extension View {
    /// Inferred artist styles can steer the dance, but only a choice earns a reveal.
    func companionMusic(style: String?, request: String? = nil, selected: Bool = true,
                        trackID: String? = nil, meter: AudioDirector? = nil) -> some View {
        environment(\.companionGenre, CompanionGenre(style: style, request: selected ? request : nil))
            .environment(\.companionThemeSelected, selected)
            .environment(\.companionTrack, trackID?.hashValue)
            .environment(\.companionMeter, meter)
    }

    /// Mai answers this person instead of dancing alone, in the light of a stage for two.
    func dancing(with partner: DancePartner?, glow: DanceEffects.Glow = .init()) -> some View {
        environment(\.dancePartner, partner).environment(\.danceGlow, glow)
    }

    /// The world Mai dances in. Its light falls on the coat and its gravity is weak.
    func inSpace(_ space: CompanionSpace) -> some View { environment(\.danceSpace, space) }
}

/// Mai, drawn for this moment. Call it from inside a TimelineView; it owns no clock.
struct CompanionBody: View {
    private let look: CompanionLook, moment: CompanionFrame, side: CGFloat
    @Environment(\.companionGenre) private var genre
    @Environment(\.companionTrack) private var track
    @Environment(\.companionMeter) private var meter
    @Environment(\.companionThemeSelected) private var themeSelected
    @Environment(\.dancePartner) private var partner
    @Environment(\.danceGlow) private var glow
    @Environment(\.danceSpace) private var space
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(look: CompanionLook, motion: CompanionMotion, side: CGFloat, isDark: Bool, pose: CompanionMotion.Pose, turn: Double = 0) {
        self.look = look
        self.side = side
        // Copied now. SwiftUI skips a view whose stored values look the same as last time.
        moment = CompanionFrame(motion, isDark: isDark, pose: pose, turn: turn)
    }

    var body: some View {
        var frame = moment
        frame.genre = genre
        frame.track = track
        frame.bands = frame.isPlaying && !reduceMotion ? meter?.visualizerLevels : nil
        frame.themeSelected = themeSelected
        frame.partner = partner
        // Someone who asks to dance gets a gentle dance with Reduce Motion, not a statue.
        // More room above and around, with the feet where they were.
        let wide = side * CGFloat(space.margin)
        return CompanionCanvas(look: look, moment: frame, still: reduceMotion && partner == nil, glow: glow, space: space)
            .frame(width: wide, height: wide)
            .offset(y: (side - wide) * 0.3)
            .frame(width: side, height: side)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Loads Mai ahead of the first appearance. Safe to call at launch: nothing here runs on the main thread.
    static func prepare() {
        _ = CompanionStore.renderer
    }

    /// Shared with the film of a dance, so the models are only loaded once.
    static var renderer: CompanionRenderer? { get async { await CompanionStore.renderer.value } }
}

private struct CompanionCanvas: UIViewRepresentable {
    let look: CompanionLook, moment: CompanionFrame, still: Bool, glow: DanceEffects.Glow, space: CompanionSpace

    func makeUIView(context: Context) -> CompanionSurface { CompanionSurface() }
    func updateUIView(_ view: CompanionSurface, context: Context) { view.show(moment, look: look, still: still, glow: glow, space: space) }
    static func dismantleUIView(_ view: CompanionSurface, coordinator: ()) { view.close() }
}

/// Requests for both models share a single background load and a single Metal queue.
@MainActor
private enum CompanionStore {
    static let renderer = Task { await load() }

    @concurrent
    private nonisolated static func load() async -> CompanionRenderer? {
        guard let stereo = Bundle.main.url(forResource: "stereo", withExtension: "pack"),
              let chirp = Bundle.main.url(forResource: "chirp", withExtension: "pack"),
              let device = MTLCreateSystemDefaultDevice(), let library = device.makeDefaultLibrary() else { return nil }
        guard let renderer = try? CompanionRenderer(device: device, library: library, stereoURL: stereo, chirpURL: chirp) else { return nil }
        Task(priority: .utility) { await renderer.warmUp() }
        return renderer
    }
}

/// The view Mai is drawn into, with the springs that belong to it.
@MainActor
final class CompanionSurface: UIView {
    private final class Picture: UIView { override class var layerClass: AnyClass { CAMetalLayer.self } }
    /// As large as the view, and larger while something burns.
    private let picture = Picture()
    private var metal: CAMetalLayer { picture.layer as! CAMetalLayer }  // Guaranteed by layerClass.

    private var renderer: CompanionRenderer?, arrival: Task<Void, Never>?
    private var rig = CompanionRig()
    /// Light and dust for the rare big moves on the main stage.
    private var effects = DanceEffects(.alone), lit = 0.0
    private var glow = DanceEffects.Glow()
    private let renderPass = MTLRenderPassDescriptor()
    private var latest: (moment: CompanionFrame, look: CompanionLook, still: Bool, space: CompanionSpace)?
    private var drawn: (moment: CompanionFrame, look: CompanionLook, still: Bool, space: CompanionSpace)?
    private var color: (any MTLTexture)?, depth: (any MTLTexture)?
    private var aura: AuraField?

    /// What the GPU reports back, from its own thread: frames still on their way, and what the last one cost.
    private let returned = Mutex((waiting: 0, seconds: 0.0))
    /// Juju's square in pixels, and how many more the next picture has around it.
    private var side = 0, around = 0
    /// How much larger than that square the picture on screen is, and how much of that is for a world.
    private var room: CGFloat = 1, margin: Float = 1
    /// How much of the coat to draw. Drifts down when frames run long, on an older or hotter phone.
    private var share: Float = 1, cost = 0.0

    /// Enough for a sharp hair on any phone. Past this, more pixels only cost battery.
    private static let widest: CGFloat = 1500

    init() {
        super.init(frame: .zero)
        isOpaque = false
        isUserInteractionEnabled = false
        alpha = 0
        metal.isOpaque = false
        metal.pixelFormat = CompanionRenderer.format
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.framebufferOnly = true
        metal.allowsNextDrawableTimeout = true
        // So it grows and shrinks along when the view does in an animation, as with the keyboard.
        picture.autoresizingMask = [.flexibleWidth, .flexibleHeight, .flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
        addSubview(picture)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Made in code") }

    func show(_ moment: CompanionFrame, look: CompanionLook, still: Bool, glow: DanceEffects.Glow = .init(), space: CompanionSpace = .room) {
        latest = (moment, look, still, space)
        self.glow = glow
        // Before the view has its new size for a world, Juju would be drawn too small.
        if renderer != nil { return space.margin == margin ? draw() : setNeedsLayout() }
        guard arrival == nil else { return }
        arrival = Task { [weak self] in
            guard let ready = await CompanionStore.renderer.value, !Task.isCancelled else { return }
            self?.arrive(ready)
        }
    }

    func close() {
        arrival?.cancel()
        arrival = nil
        latest = nil
        dropTextures()
    }

    private func dropTextures() {
        renderPass.colorAttachments[0].texture = nil
        renderPass.depthAttachment.texture = nil
        (color, depth, aura) = (nil, nil, nil)
    }

    private func arrive(_ ready: CompanionRenderer) {
        renderer = ready
        metal.device = ready.device
        draw()
        if latest?.still == true { alpha = 1; return }
        UIView.animate(withDuration: 0.18, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) { self.alpha = 1 }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { setNeedsLayout() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = min(traitCollection.displayScale, Self.widest / max(1, bounds.width)), size = Int((bounds.width * scale).rounded())
        guard size >= 1 else { return }
        centre()
        guard side != size else { draw(); return }
        side = size
        metal.contentsScale = scale
        resize()
        drawn = nil
        if renderer != nil { draw() }
    }

    private func resize() {
        metal.drawableSize = CGSize(width: side + 2 * around, height: side + 2 * around)
        dropTextures()
    }

    /// Around the middle of the view, which itself never changes for the fire.
    private func centre() {
        let edge = bounds.width * (1 - room) / 2
        picture.frame = bounds.insetBy(dx: edge, dy: edge)
    }

    private func draw() {
        guard let renderer, let latest, side >= 1, window != nil else { return }
        // The springs always keep up, even when a frame is skipped or nothing moved on screen.
        if let drawn, drawn == latest { return }
        var moment = latest.moment
        if !renderer.hasEmblems || side < 96 { moment.themeSelected = false }
        let scene = rig.step(moment, look: latest.look, still: latest.still, in: latest.space)
        let place = EffectsPlace.alone(bird: latest.look.character == .chirp)
        if moment.partner != nil || latest.still {
            if !effects.isIdle { effects = DanceEffects(.alone) }
        } else {
            effects.advance(rig.moment, heat: 0, genre: moment.genre, scene: scene, place: place, shape: renderer.effects?.trunk ?? .none, dt: min(1 / 15, max(0, moment.time - lit)))
            glow = effects.glow
        }
        lit = moment.time
        let edge = side < 96 ? 0 : Int((Float(side) * (scene.room - 1) / 2).rounded())
        if edge != around { around = edge; resize() }
        let room = CGFloat(side + 2 * around) / CGFloat(side), grows = room != self.room || latest.space.margin != margin
        metal.presentsWithTransaction = grows
        // Two frames are already on their way. Waiting for a third would hold up the main thread. Only a new size can't wait.
        guard govern() || grows, let commands = renderer.queue.makeCommandBuffer(), let pass = pass(renderer), let drawable = metal.nextDrawable() else { return }
        drawn = latest
        pass.colorAttachments[0].resolveTexture = drawable.texture
        if scene.emblem.y == 0 { aura = nil } else if aura == nil { aura = AuraField(renderer.device, pixels: side) }
        var picture = EffectsPicture(effects, genre: moment.genre, juju: place, scene: scene)
        (picture.night, picture.amount) = (moment.isDark ? 1 : 0, share)
        renderer.encode(scene, pixels: Float(side), around: Float(around), share: share, aura: aura, glow: glow, effects: picture, into: pass, commands: commands)
        pass.colorAttachments[0].resolveTexture = nil

        returned.withLock { $0.waiting += 1 }
        commands.addCompletedHandler { [weak self] buffer in
            let seconds = buffer.gpuEndTime - buffer.gpuStartTime
            self?.returned.withLock { $0.waiting -= 1; $0.seconds = seconds }
            CompanionMeter.record(gpu: seconds)
        }
        guard grows else {
            commands.present(drawable)
            commands.commit()
            return
        }
        // The picture and the place for it have to get on screen together, or Juju is small for a blink.
        (self.room, margin) = (room, latest.space.margin)
        UIView.performWithoutAnimation(centre)
        commands.commit()
        commands.waitUntilScheduled()
        drawable.present()
    }

    /// Keeps the GPU inside a 120 Hz frame with room for the rest of the app. The coat thins or
    /// fills in over a second or two, a few strands at a time. False while two frames are pending.
    private func govern() -> Bool {
        let (waiting, seconds) = returned.withLock { ($0.waiting, $0.seconds) }
        if seconds > 0 { cost += (seconds - cost) * 0.06 }
        // In Dance with me the light around both dancers takes its share, see EffectsBudget.
        let limit = ProcessInfo.processInfo.isLowPowerModeEnabled ? 0.0035 : latest?.moment.partner == nil ? 0.0060 : 0.0040
        if cost > limit { share = max(0.42, share - 0.006) } else if cost < limit * 0.62 { share = min(1, share + 0.003) }
        return waiting < 2
    }

    private func pass(_ renderer: CompanionRenderer) -> MTLRenderPassDescriptor? {
        let size = side + 2 * around
        if color == nil {
            func texture(_ format: MTLPixelFormat) -> (any MTLTexture)? {
                let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: size, height: size, mipmapped: false)
                spec.textureType = .type2DMultisample
                spec.sampleCount = CompanionRenderer.samples
                spec.usage = .renderTarget
                #if targetEnvironment(simulator)
                spec.storageMode = .private
                #else
                spec.storageMode = .memoryless  // Lives and dies in tile memory.
                #endif
                return renderer.device.makeTexture(descriptor: spec)
            }
            (color, depth) = (texture(CompanionRenderer.format), texture(.depth32Float))
        }
        guard let color, let depth else { return nil }
        let pass = renderPass
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1
        return pass
    }
}

/// What a frame costs the GPU, in seconds. Does nothing until something listens.
enum CompanionMeter {
    // Set once at launch, before the first frame.
    nonisolated(unsafe) static var onFrame: (@Sendable (Double) -> Void)?
    static func record(gpu seconds: Double) { onFrame?(seconds) }
}
