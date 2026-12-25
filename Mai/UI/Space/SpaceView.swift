import CoreVideo
import Metal
import os
import QuartzCore
import simd
import SwiftUI
import Synchronization

/// The room and the space it turns into. It takes over from the camera's preview as soon as there's
/// a picture with a cut-out, draws every world, and hands the same layers to the film.
@MainActor
final class SpaceStage {
    /// Everything behind Juju, and what flies past in front.
    let picture = EffectsSurface(isOpaque: true), front = EffectsSurface()
    private(set) var budget = SpaceBudget()
    /// What this picture does to Juju.
    private(set) var around = CompanionSpace.room
    /// When the picture on screen was taken, on the camera's clock. nil while the preview is on.
    private(set) var time: Double?

    #if DEBUG
    /// The picture on screen as numbers, for tests.
    private(set) var shown: SpaceShot?
    #endif

    /// What the rest of the dance has to say about this picture.
    struct Cue {
        /// The part of the camera's picture that's drawn. While filming it's as wide as the film.
        var frame = DanceFrame()
        var juju = SIMD3<Float>.zero
        var night: Float = 0.25
        /// From the countdown on.
        var isOn = false
        var isDancing = false, isFilming = false
        var isGentle = false
        var film: (film: DanceFilm, shot: DanceFilm.Shot)?
    }

    private var feed: SpaceFeed?
    private weak var source: (any MotionSource)?
    private var renderer: SpaceRenderer?, boards: SpaceBoards?, cache: CVMetalTextureCache?
    private var loading: Task<Void, Never>?, dressing: Task<Void, Never>?, line = SpaceLine()
    private var hasSuit = false
    private let returned = Mutex((waiting: 0, seconds: 0.0, generation: 0, lamp: CompanionSpace.Lamp?.none))
    private var eye = SpaceEye(), trust = SpaceTrust(), glow = SpaceGlow(), steps = SpaceSteps(), echoes = SpaceEchoes()
    private var now: SpaceDancer.Pose?, isRough = false, last = 0.0, stepped = 0.0, painted = 0.0
    private var dancingSince: Double?, isResting = true
    /// The last world that could be drawn, and how many pictures its layers have served.
    private var world: SpaceWorld?, kept = 0
    /// Since when the camera has nothing new, and whether the dancer has left the picture because of it.
    private var silentSince: Double?, isEmptied = false

    isolated deinit { loading?.cancel(); dressing?.cancel() }

    /// Sharp enough for a face on any phone. More would only cost battery, above all on the wide inner screen of a Duo.
    private static let tallest: CGFloat = 1920, largest: CGFloat = 2_600_000

    /// Once for every frame on screen.
    func show(_ cue: Cue, _ director: SpaceDirector, from source: any MotionSource, at clock: Double = CACurrentMediaTime()) {
        let since = min(0.1, max(0, clock - last))
        last = clock
        guard cue.isOn else { return close() }
        dancingSince = cue.isDancing ? dancingSince ?? clock : nil
        // In their own room the camera's preview is enough.
        if !cue.isFilming, director.isHome, director.veil == 0, clock - (dancingSince ?? clock) >= 2 { return rest() }
        load(director)
        guard let renderer else { return }
        if self.source !== source {
            rest()
            (self.source, feed) = (source, SpaceFeed())
            source.space = feed
        }

        let due = feed?.dancer(at: clock)
        // Another app has the camera, or the phone is too hot for it. The world goes on.
        silentSince = feed?.isSilent(at: clock) == true ? silentSince ?? clock : nil
        let new = due?.time == now?.time ? nil : due
        guard new != nil || now != nil else { return }
        let (waiting, seconds, generation) = returned.withLock { ($0.waiting, $0.seconds, $0.generation) }
        let saver = ProcessInfo.processInfo.isLowPowerModeEnabled
        budget.adjust(after: seconds * Self.slowness, warmth: .now, saver: saver, dt: since)
        guard waiting < 2, picture.window != nil, budget.shouldDraw(after: clock - painted, newPicture: new != nil) else { return }
        isResting = false
        guard fit(cue.frame, renderer), let boards, let commands = renderer.queue.makeCommandBuffer() else { return }
        if let new, new.matte != nil || isRough || clock - trust.matted > 0.3 { arrive(new, in: cue.frame, renderer, boards, commands) }
        guard let now else { return }
        // Better nobody than somebody who has frozen.
        if !isEmptied, let silentSince, clock - silentSince > 1 { leave(in: cue.frame, renderer, boards, commands) }
        let dt = Float(min(0.1, max(0, clock - painted)))
        painted = clock
        shine(dt, saver: saver)

        let shot = shot(cue, director, now, at: clock, dt)
        if shot.opening > 0 {
            if shot.echoes > 0, let slice = echoes.next(shot.frame, beats: director.score.beats, at: clock) { renderer.keep(slice, shot.frame, on: boards, commands) }
            kept += 1
            // Whatever is changing gets a drawing of its own for every picture.
            if kept >= budget.keeps || !boards.isPainted || shot.isChanging {
                kept = 0
                renderer.draw(shot, ages: echoes.ages(beats: director.score.beats, amount: shot.echoes, at: clock), share: budget.share, at: clock, on: boards, commands)
            }
        }
        let visible = present(shot, renderer, boards, commands)
        if new?.time == now.time, let film = cue.film {
            film.film.take(film.shot, in: cue.frame, shot, from: boards, renderer, at: now.time, commands)
        }
        returned.withLock { $0.waiting += 1 }
        let lit = shot.opening > 0 ? boards.lamp : nil
        commands.addCompletedHandler { [weak self] buffer in
            let seconds = buffer.gpuEndTime - buffer.gpuStartTime
            let lamp = buffer.status == .completed ? lit.flatMap { CompanionSpace.Lamp(pixels: $0.pixels) } : nil
            self?.returned.withLock {
                $0.waiting -= 1
                if $0.generation == generation { ($0.seconds, $0.lamp) = (seconds, lamp) }
            }
            CompanionMeter.record(gpu: seconds)
        }
        commands.commit()
        if visible {
            time = now.time
            if picture.isHidden || front.isHidden { appear() }
        }
        note()
        #if DEBUG
        report(clock)
        #endif
    }

    private let log = Logger(subsystem: "com.mai.agent", category: "Space")
    private struct State: Equatable { let warmth: EffectsBudget.Warmth, isHalved: Bool, keeps: Int, isEmptied: Bool }
    private var noted: State?

    /// How much there is of it, whenever that changes, for finding out later what a hot phone did.
    private func note() {
        let state = State(warmth: .now, isHalved: budget.isHalved, keeps: budget.keeps, isEmptied: isEmptied)
        guard state != noted else { return }
        noted = state
        log.notice("\(String(describing: state.warmth), privacy: .public), \(state.isHalved ? 30 : 60) a second, a drawing for \(state.keeps)\(state.isEmptied ? ", no camera" : "", privacy: .public)")
    }

    #if DEBUG
    private var told = 0.0, drawn = 0

    /// What it costs, every other second.
    private func report(_ clock: Double) {
        drawn += 1
        guard clock - told >= 2 else { return }
        let rate = Double(drawn) / (clock - told), cost = returned.withLock { $0.seconds } * 1000
        if told > 0 { log.notice("\(String(format: "%.0f a second, %.1f ms, level %.2f, share %.2f, delay %.0f ms", rate, cost, self.budget.level, self.budget.share, (self.last - (self.time ?? 0)) * 1000), privacy: .public)") }
        (told, drawn) = (clock, 0)
    }
    #endif

    /// How many times slower than this Mac a phone is, for the simulator.
    private static var slowness: Double {
        #if DEBUG
        max(1, UserDefaults.standard.double(forKey: "MAI_SLOW"))
        #else
        1
        #endif
    }

    // MARK: - Coming and going

    /// Whatever the director wants next goes first.
    private func load(_ director: SpaceDirector) {
        line.hurry(director.goal)
        if let next = director.next?.world { line.hurry(next) }
        line.hurry(director.world)
        guard loading == nil else { return }
        loading = Task { [weak self, weak director] in
            guard let ready = await SpaceStore.renderer.value, !Task.isCancelled else { return }
            self?.renderer = ready
            director?.isReady = { ready.has($0) }
            while !Task.isCancelled, let world = self?.line.next() {
                await ready.bring(world)
                if !ready.has(world) { self?.line.again(world) }
            }
        }
    }

    /// The preview shows the same room, so a short fade hides what little is different.
    private func appear() {
        if picture.isHidden { picture.alpha = 0 }
        (picture.isHidden, front.isHidden) = (false, false)
        UIView.animate(withDuration: 0.25, delay: 0.05, options: [.curveLinear, .allowUserInteraction, .beginFromCurrentState]) { self.picture.alpha = 1 }
    }

    func close() {
        guard loading != nil else { return }
        loading?.cancel()
        dressing?.cancel()
        (loading, dressing, line, dancingSince) = (nil, nil, SpaceLine(), nil)
        rest()
    }

    private func rest() {
        if source?.space === feed { source?.space = nil }
        (source, feed) = (nil, nil)
        guard !isResting else { return }
        isResting = true
        (now, time, boards, cache, around) = (nil, nil, nil, nil, .room)
        (world, kept, silentSince, isEmptied) = (nil, 0, nil, false)
        (trust, echoes, steps, eye) = (SpaceTrust(), SpaceEchoes(), SpaceSteps(), SpaceEye())
        (isRough, painted, stepped) = (false, 0, 0)
        returned.withLock { $0.generation += 1; $0.lamp = nil; $0.seconds = 0 }
        guard !picture.isHidden else { return }
        front.isHidden = true
        UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState]) {
            self.picture.alpha = 0
        } completion: { finished in
            if finished && self.isResting { self.picture.isHidden = true }
        }
    }

    /// Lights brighter than white, on a screen that can and a phone that's cool enough. What the surface is made of only
    /// changes while nobody sees it.
    private func shine(_ dt: Float, saver: Bool) {
        let screen = picture.window?.windowScene?.screen
        if picture.isHidden { picture.glows = !saver && budget.level > 0.6 && (screen?.potentialEDRHeadroom ?? 1) > 1.2 }
        guard picture.glows else { return }
        glow.advance(Float(screen?.currentEDRHeadroom ?? 1), isAllowed: !saver && budget.level > 0.5, dt)
    }

    // MARK: - One picture

    private func fit(_ frame: DanceFrame, _ renderer: SpaceRenderer) -> Bool {
        let aspect = CGFloat(frame.width / max(0.01, frame.height)), tall = picture.bounds.height * picture.traitCollection.displayScale
        let height = Int(min(tall, Self.tallest, (Self.largest / max(0.1, aspect)).squareRoot()).rounded()), width = Int((CGFloat(height) * aspect).rounded())
        guard height > 15, width > 15 else { return false }
        if boards?.width != width || boards?.height != height {
            boards = SpaceBoards(renderer.device, width: width, height: height)
            (echoes, now, time) = (SpaceEchoes(), nil, nil)
        }
        return boards != nil
    }

    private func arrive(_ dancer: SpaceDancer, in part: DanceFrame, _ renderer: SpaceRenderer, _ boards: SpaceBoards, _ commands: any MTLCommandBuffer) {
        if cache == nil { CVMetalTextureCacheCreate(nil, nil, renderer.device, nil, &cache) }
        guard let cache else { return }
        CVMetalTextureCacheFlush(cache, 0)
        guard let picture = SpaceBuffer(dancer.picture, cache) else { return }
        let matte = dancer.matte.flatMap { SpaceBuffer($0, cache) }
        boards.fit(CVPixelBufferGetWidth(dancer.picture), CVPixelBufferGetHeight(dancer.picture), renderer.device)
        guard boards.room != nil else { return }
        isRough = matte == nil
        var frame = SpaceFrame()
        frame.view.x = part.width / max(0.01, part.height)
        dancer.fill(&frame)
        renderer.take(picture.planes, how: picture.how, matte: matte?.planes.first, limbs: isRough ? dancer.bodies.flatMap(\.limbs) : [], frame, on: boards, commands)
        // The camera wants them back, but not before the GPU has read them.
        commands.addCompletedHandler { _ in withExtendedLifetime((picture, matte)) {} }
        trust.see(isCutOut: matte != nil, bodies: dancer.bodies.count, at: last)
        (now, isEmptied) = (dancer.pose, false)
    }

    /// The camera has gone quiet, so the dancer leaves and the world and Juju stay.
    private func leave(in part: DanceFrame, _ renderer: SpaceRenderer, _ boards: SpaceBoards, _ commands: any MTLCommandBuffer) {
        var frame = SpaceFrame()
        frame.view.x = part.width / max(0.01, part.height)
        renderer.empty(boards, frame, commands)
        trust.see(isCutOut: true, bodies: 0, at: last)
        (now, isEmptied, isRough) = (now?.empty, true, false)
    }

    private func shot(_ cue: Cue, _ director: SpaceDirector, _ dancer: SpaceDancer.Pose, at clock: Double, _ dt: Float) -> SpaceShot {
        var shot = SpaceShot()
        (shot.isRough, shot.isGentle) = (isRough, cue.isGentle)
        var frame = SpaceFrame()
        frame.view = SIMD4(cue.frame.width / max(0.01, cue.frame.height), 1 / Float(boards?.height ?? 1920), cue.night, budget.quality)
        dancer.fill(&frame)
        let middle = SIMD2(cue.frame.left + cue.frame.width / 2, cue.frame.bottom + cue.frame.height / 2), at = (SIMD2(cue.juju.x, cue.juju.y) - middle) / cue.frame.height
        frame.juju = SIMD4(at.x, at.y, cue.juju.z / cue.frame.height, 0)
        frame.eye = eye.look(at: dancer, view: frame.view.x, time: clock)
        // Until a world is there, the last one goes on.
        let isLoaded = renderer?.has(director.world) == true
        if isLoaded { world = director.world }
        let given = trust.advance(dt, isLoaded: world != nil)
        var worlds = [world ?? director.world]
        if isLoaded, let next = director.next, renderer?.has(next.world) == true {
            worlds.append(next.world)
            shot.through = min(1, max(0, next.through))
        }
        shot.scenes = worlds.enumerated().map { i, world in
            var own = frame
            director.fill(&own, next: i == 1, at: clock)
            own.veil = SIMD4(own.veil.x * given, shot.through, -0.10, own.veil.w)
            own.eye.w = world.floor
            if cue.isGentle { own.rest() }
            return (world, own)
        }
        if stepped != dancer.time { (stepped, _) = (dancer.time, steps.see(shot.frame, beats: director.score.beats, at: clock)) }
        shot.steps = steps.all
        if worlds.count == 1, !isRough, let flight = director.flight { (shot.flight, shot.through) = flight }
        surround(shot.frame)
        #if DEBUG
        shown = shot
        #endif
        return shot
    }

    /// Juju stands in the same light, with a helmet on.
    private func surround(_ frame: SpaceFrame) {
        func colour(_ i: Int) -> SIMD3<Float> { SIMD3(frame.colours[i].x, frame.colours[i].y, frame.colours[i].z) }
        if frame.veil.x > 0, dressing == nil {
            dressing = Task { [weak self] in
                guard let juju = await CompanionBody.renderer, !Task.isCancelled else { return }
                let ready = await juju.dress()
                if !Task.isCancelled { self?.hasSuit = ready }
            }
        }
        guard hasSuit else { return }
        around.fly(frame.veil.x)
        (around.deep, around.body, around.accent, around.glow, around.spark) = (colour(0), colour(1), colour(2), colour(3), colour(4))
        (around.margin, around.shadow) = (CompanionSpace.wide, 0.5)
        around.lamp = returned.withLock { $0.lamp }
        around.company = CompanionSpace.Company(heads: [frame.heads[0], frame.heads[1], frame.heads[2], frame.heads[3]],
                                                 people: frame.people, touch: frame.touch, juju: frame.juju)
    }

    private func present(_ shot: SpaceShot, _ renderer: SpaceRenderer, _ boards: SpaceBoards, _ commands: any MTLCommandBuffer) -> Bool {
        let scale = CGFloat(boards.height) / max(1, picture.bounds.height) * budget.sharpness
        func pass(_ surface: EffectsSurface, _ scale: CGFloat, _ draw: (MTLSize, any MTLRenderCommandEncoder) -> Void) -> Bool {
            guard let drawable = surface.next(scale: scale, device: renderer.device) else { return false }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = drawable.texture
            (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (.clear, .store)
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, surface.isOpaque ? 1 : 0)
            guard let e = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
            draw(MTLSize(width: drawable.texture.width, height: drawable.texture.height, depth: 1), e)
            e.endEncoding()
            commands.present(drawable)
            return true
        }
        let visible = pass(picture, scale) { renderer.finish(shot, from: boards, onto: $0, headroom: picture.glows ? glow.headroom : nil, $1) }
        // Out of focus anyway.
        _ = pass(front, scale * 0.6) { renderer.lens(shot, from: boards, onto: $0, $1) }
        return visible
    }
}

/// Loaded once, in the background, on the queue Juju uses as well.
@MainActor
private enum SpaceStore {
    static let renderer = Task { await load() }

    @concurrent private nonisolated static func load() async -> SpaceRenderer? {
        guard let juju = await CompanionBody.renderer, let library = juju.device.makeDefaultLibrary() else { return nil }
        do { return try SpaceRenderer(device: juju.device, queue: juju.queue, library: library) } catch { print("Space: \(error)"); return nil }
    }
}

/// A picture of the camera as Metal sees it. Holds on to the buffer.
private struct SpaceBuffer: @unchecked Sendable {
    private(set) var planes = [any MTLTexture](), how = SIMD4<Float>.zero
    private let held: PictureViews

    init?(_ buffer: CVPixelBuffer, _ cache: CVMetalTextureCache) {
        held = PictureViews(cache)
        let kind = CVPixelBufferGetPixelFormatType(buffer), count = max(1, CVPixelBufferGetPlaneCount(buffer))
        for plane in 0..<count {
            let format: MTLPixelFormat = count == 2 ? (plane == 0 ? .r8Unorm : .rg8Unorm) : kind == kCVPixelFormatType_32BGRA ? .bgra8Unorm : .r8Unorm
            let width = count == 2 ? CVPixelBufferGetWidthOfPlane(buffer, plane) : CVPixelBufferGetWidth(buffer)
            let height = count == 2 ? CVPixelBufferGetHeightOfPlane(buffer, plane) : CVPixelBufferGetHeight(buffer)
            var made: CVMetalTexture?
            CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, format, width, height, plane, &made)
            guard let made, let texture = CVMetalTextureGetTexture(made) else { return nil }
            held.keep(made)
            planes.append(texture)
        }
        let matrix = CVBufferCopyAttachment(buffer, kCVImageBufferYCbCrMatrixKey, nil) as? String
        how = SIMD4(count == 2 ? 1 : 0, matrix == kCVImageBufferYCbCrMatrix_ITU_R_601_4 as String ? 1 : 0, kind == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange ? 1 : 0, 0)
    }
}

/// Puts one of the two surfaces on the stage. The one in front draws for both.
struct SpaceLayer: UIViewRepresentable {
    let surface: EffectsSurface
    var draw: (() -> Void)?

    func makeUIView(context: Context) -> UIView { UIView() }

    func updateUIView(_ box: UIView, context: Context) {
        if surface.superview !== box {
            surface.frame = box.bounds
            surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            box.isUserInteractionEnabled = false
            box.addSubview(surface)
        }
        draw?()
    }
}
