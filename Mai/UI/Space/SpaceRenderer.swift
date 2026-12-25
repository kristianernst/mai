import Foundation
import Metal
import Synchronization
import simd

/// Draws space, pass by pass like research/space/bench. It holds pipelines and nothing that changes
/// from one picture to the next, so the screen, the film and the tests share one.
final class SpaceRenderer: @unchecked Sendable {
    enum Failure: Error { case metal, missing(String) }
    typealias Brush = any MTLRenderPipelineState
    private struct Brushes { let back, aura, front: Brush, frontNeedsOutline: Bool }

    let device: any MTLDevice, queue: any MTLCommandQueue
    static let format = MTLPixelFormat.bgra8Unorm, light = MTLPixelFormat.rgba16Float

    private let library: any MTLLibrary
    /// The last step, for one kind of page.
    private struct Endings { let plain, finish, spot: Brush }
    private let ordinary, glowing: Endings
    private let feed, matte, rough, lens, stamp, stretch, lay, cutout: Brush
    /// Left out while their files don't exist.
    private let ground, echo, change, touch, reveal: Brush?
    private let mend, seed, jump, end, refine, wide, lamp, bloomFirst, bloomDown, bloomUp: any MTLComputePipelineState
    private let noise: any MTLTexture
    /// Nothing to see, and nobody near.
    private let empty, far: any MTLTexture
    private let worlds = Mutex<[String: Brushes]>([:])

    /// Mirrors Finish in Stage.metal.
    private struct Finish { var size = SIMD4<Float>.zero, grade = SIMD4<Float>(1, 1.06, 0.20, 0.018) }
    private struct Limb { var ends, size: SIMD4<Float> }

    init(device: any MTLDevice, queue: any MTLCommandQueue, library: any MTLLibrary) throws {
        (self.device, self.queue, self.library) = (device, queue, library)
        enum Blend { case none, over, opens }
        func brush(_ name: String, _ format: MTLPixelFormat, _ blend: Blend = .none, vertex: String = "space::quad") throws -> Brush {
            try Self.brush(library, name, format, vertex: vertex) { colour in
                guard blend != .none else { return }
                colour.isBlendingEnabled = true
                let (from, to): (MTLBlendFactor, MTLBlendFactor) = switch blend {
                case .opens: (.blendAlpha, .oneMinusBlendAlpha)
                default: (.one, .oneMinusSourceAlpha)
                }
                (colour.sourceRGBBlendFactor, colour.sourceAlphaBlendFactor) = (from, from)
                (colour.destinationRGBBlendFactor, colour.destinationAlphaBlendFactor) = (to, to)
            }
        }
        func kernel(_ name: String) throws -> any MTLComputePipelineState {
            guard let f = library.makeFunction(name: "space::" + name) else { throw Failure.missing(name) }
            guard name == "light_lamp" else { return try device.makeComputePipelineState(function: f) }
            // The reduction samples a fixed 16 by 32 grid in one group.
            let descriptor = MTLComputePipelineDescriptor()
            descriptor.computeFunction = f
            descriptor.maxTotalThreadsPerThreadgroup = 512
            let pipeline = try device.makeComputePipelineState(descriptor: descriptor, options: [], reflection: nil)
            guard pipeline.maxTotalThreadsPerThreadgroup >= 512 else { throw Failure.metal }
            return pipeline
        }
        feed = try brush("space::engine::feed", .bgra8Unorm)
        matte = try brush("space::engine::feed_matte", .r8Unorm)
        rough = try brush("space::engine::rough", .r8Unorm)
        func endings(_ format: MTLPixelFormat) throws -> Endings {
            try Endings(plain: brush("space::engine::plain", format), finish: brush("space::finish", format, .opens), spot: brush("space::engine::spot", format, .opens))
        }
        (ordinary, glowing) = try (endings(Self.format), endings(Self.light))
        lens = try brush("space::engine::lens", Self.format, .over)
        stamp = try brush("space::engine::stamp", Self.format, .over, vertex: "space::engine::stamp_place")
        stretch = try brush("space::engine::stretch", Self.light)
        lay = try brush("space::engine::stretch", Self.light, .over)
        cutout = try (try? brush("space::echo_cutout", .rgba8Unorm_srgb)) ?? brush("space::cutout", .rgba8Unorm_srgb)
        ground = try? brush("space::ground_live", Self.light)
        echo = try? brush("space::echo", Self.light, .over)
        change = try? brush("space::change", Self.light)
        touch = try? brush("space::touch", Self.light, .over)
        reveal = try? brush("space::reveal", Self.light)
        (mend, seed, jump, end, refine) = try (kernel("mend"), kernel("outline_seed"), kernel("outline_jump"), kernel("outline_end"), kernel("refine"))
        (wide, lamp) = try (kernel("light_wide"), kernel("light_lamp"))
        (bloomFirst, bloomDown, bloomUp) = try (kernel("bloom_first"), kernel("bloom_down"), kernel("bloom_up"))

        let grain = try kernel("engine::grain")
        guard let noise = Self.texture(device, 512, 512, .rgba8Unorm, writes: true), let empty = Self.texture(device, 4, 4, Self.light),
              let far = Self.texture(device, 4, 4, Self.light), let commands = queue.makeCommandBuffer() else { throw Failure.metal }
        (self.noise, self.empty, self.far) = (noise, empty, far)
        for (texture, distance) in [(empty, 0.0), (far, 9.0)] {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (.clear, .store)
            pass.colorAttachments[0].clearColor = MTLClearColorMake(distance, 0, 0, 0)
            commands.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        }
        guard let e = commands.makeComputeCommandEncoder() else { throw Failure.metal }
        e.setComputePipelineState(grain)
        e.setTexture(noise, index: 0)
        e.dispatchThreads(MTLSize(width: 512, height: 512, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        e.endEncoding()
        commands.commit()
    }

    private static func brush(_ library: any MTLLibrary, _ name: String, _ format: MTLPixelFormat, vertex: String = "space::quad",
                              _ blend: (MTLRenderPipelineColorAttachmentDescriptor) -> Void = { _ in }) throws -> Brush {
        let p = MTLRenderPipelineDescriptor()
        p.vertexFunction = library.makeFunction(name: vertex)
        // Some files keep their functions outside the namespace.
        p.fragmentFunction = library.makeFunction(name: name) ?? library.makeFunction(name: name.replacingOccurrences(of: "space::", with: ""))
        guard p.fragmentFunction != nil else { throw Failure.missing(name) }
        p.colorAttachments[0].pixelFormat = format
        blend(p.colorAttachments[0])
        return try library.device.makeRenderPipelineState(descriptor: p)
    }

    static func texture(_ device: any MTLDevice, _ width: Int, _ height: Int, _ format: MTLPixelFormat, slices: Int = 1, writes: Bool = false, isShared: Bool = false) -> (any MTLTexture)? {
        let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: max(1, width), height: max(1, height), mipmapped: false)
        spec.usage = writes ? [.renderTarget, .shaderRead, .shaderWrite] : [.renderTarget, .shaderRead]
        spec.storageMode = isShared ? .shared : .private
        if slices > 1 { (spec.textureType, spec.arrayLength) = (.type2DArray, slices) }
        return device.makeTexture(descriptor: spec)
    }

    // MARK: - Worlds

    func has(_ world: SpaceWorld) -> Bool { worlds.withLock { $0[world.id] != nil } }

    /// Compiling takes a thread for a while, so it gets one of its own. Those of Swift are for finding the joints.
    func bring(_ world: SpaceWorld) async {
        await withCheckedContinuation { done in Self.shelf.async { self.compile(world); done.resume() } }
    }
    private static let shelf = DispatchQueue(label: "com.mai.space.worlds", qos: .userInitiated)

    /// Takes a while the first time. Never on the main thread.
    func load(_ world: SpaceWorld) { Self.shelf.sync { compile(world) } }

    private func compile(_ world: SpaceWorld) {
        guard !has(world) else { return }
        func brush(_ part: String) -> Brush? { try? Self.brush(library, "\(world.id)_\(part)", Self.light) }
        let frontOn = brush("front_on")
        guard let back = brush("back"), let aura = brush("aura"), let front = frontOn ?? brush("front") else { return }
        worlds.withLock { $0[world.id] = Brushes(back: back, aura: aura, front: front, frontNeedsOutline: frontOn != nil) }
    }

    // MARK: - From the camera

    /// The picture and its cut-out, mirrored and in our own textures, so the camera gets its buffers back.
    /// `f` knows where the hands are, which Vision likes to lose.
    func take(_ picture: [any MTLTexture], how: SIMD4<Float>, matte source: (any MTLTexture)?, limbs: [(SIMD4<Float>, Float)], _ f: SpaceFrame = SpaceFrame(), on boards: SpaceBoards, _ c: any MTLCommandBuffer) {
        guard let room = boards.room else { return }
        paint(c, room, feed, f, picture, extra: how)
        if let source {
            paint(c, boards.matte, matte, f, [source])
            outline(f, boards, c)
        } else {
            let wide = Float(room.width) / Float(room.height), list = limbs.prefix(60).map { Limb(ends: $0.0, size: SIMD4($0.1, 0, 0, 0)) }
            paint(c, boards.matte, rough, f, [], extra: SIMD4(Float(list.count), wide, 0, 0)) { e in
                // Never empty, or there's nothing to bind.
                let list = list.isEmpty ? [Limb(ends: .zero, size: .zero)] : list
                e.setFragmentBytes(list, length: MemoryLayout<Limb>.stride * list.count, index: 2)
            }
        }
    }

    /// Nobody is in the picture any more, whatever the camera saw last. The world stays.
    func empty(_ boards: SpaceBoards, _ f: SpaceFrame, _ c: any MTLCommandBuffer) {
        guard boards.room != nil else { return }
        paint(c, boards.matte, matte, f, [empty])
        outline(f, boards, c)
    }

    /// How far everything is from the dancer, and a finer edge than the cut-out itself has.
    private func outline(_ f: SpaceFrame, _ boards: SpaceBoards, _ c: any MTLCommandBuffer) {
        guard let room = boards.room, let e = c.makeComputeCommandEncoder() else { return }
        var shape = SIMD4(boards.aspect, boards.roomAspect, 0, 0), now = 0
        var frame = f, size = SIMD4(Float(boards.width), Float(boards.height), boards.roomAspect, 0)
        e.setBytes(&frame, length: MemoryLayout<SpaceFrame>.stride, index: 0)
        e.setBytes(&size, length: 16, index: 1)
        run(e, mend, [room, boards.matte, boards.mended], over: boards.mended)
        e.setBytes(&shape, length: 16, index: 0)
        func jump(_ stride: Int32) {
            var stride = stride
            e.setBytes(&stride, length: 4, index: 1)
            run(e, self.jump, [boards.floods[now], boards.floods[1 - now]], over: boards.outline)
            now = 1 - now
        }
        run(e, seed, [boards.mended, boards.floods[0]], over: boards.outline)
        for stride: Int32 in [128, 64, 32, 16, 8, 4, 2, 1] { jump(stride) }
        run(e, end, [boards.floods[now], boards.outline, boards.mended], over: boards.outline)
        run(e, refine, [room, boards.mended] + boards.edges, over: boards.edges[0])
        e.endEncoding()
    }

    /// Where the light of the world comes from, and what glows. Layers are back, aura and front.
    private func light(_ frame: SpaceFrame, isRough: Bool, at time: Double, on boards: SpaceBoards, _ c: any MTLCommandBuffer) {
        // What doesn't wait for anything runs side by side.
        guard let room = boards.room, let e = c.makeComputeCommandEncoder(dispatchType: .concurrent) else { return }
        var frame = frame, how = SIMD4<Float>(0.55, boards.roomAspect, 0, 0)
        e.setBytes(&frame, length: MemoryLayout<SpaceFrame>.stride, index: 0)
        e.setBytes(&how, length: 16, index: 1)
        let (downs, ups, layers) = (boards.downs, boards.ups, boards.layers)
        run(e, bloomFirst, [layers.back, layers.aura, isRough ? boards.matte : boards.mended, downs[0], layers.front], over: downs[0])
        run(e, wide, [layers.back, layers.aura, boards.wide], over: boards.wide)
        for i in 1..<downs.count { e.memoryBarrier(scope: .textures); run(e, bloomDown, [downs[i - 1], downs[i]], over: downs[i]) }
        for i in ups.indices.reversed() { e.memoryBarrier(scope: .textures); run(e, bloomUp, [downs[i], i == ups.count - 1 ? downs[i + 1] : ups[i + 1], ups[i]], over: ups[i]) }
        e.memoryBarrier(scope: .textures)
        // The lamps swing over from where they were in the picture before.
        how.z = boards.litAt.map { time - $0 > 0.5 ? 0 : Float(max(0, time - $0)) } ?? 0
        (boards.litAt, boards.lit) = (time, 1 - boards.lit)
        e.setBytes(&how, length: 16, index: 1)
        e.setComputePipelineState(lamp)
        for (i, texture) in [boards.wide, room, boards.lamps[boards.lit], isRough ? empty : boards.edges[1], ups[0], boards.lamps[1 - boards.lit]].enumerated() { e.setTexture(texture, index: i) }
        e.setThreadgroupMemoryLength(5120, index: 0)
        e.dispatchThreadgroups(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 32, depth: 1))
        e.endEncoding()
    }

    private func run(_ e: any MTLComputeCommandEncoder, _ kernel: any MTLComputePipelineState, _ textures: [any MTLTexture], over size: any MTLTexture) {
        e.setComputePipelineState(kernel)
        for (i, texture) in textures.enumerated() { e.setTexture(texture, index: i) }
        e.dispatchThreads(MTLSize(width: size.width, height: size.height, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
    }

    /// One more copy of the dancer for the echoes.
    func keep(_ slice: Int, _ frame: SpaceFrame, on boards: SpaceBoards, _ c: any MTLCommandBuffer) {
        guard echo != nil, let room = boards.room else { return }
        paint(c, boards.past, cutout, frame, [room, boards.mended], extra: SIMD4(Float(boards.width), Float(boards.height), boards.roomAspect, 0), slice: slice)
    }

    // MARK: - The layers

    /// Everything but the last step, in the textures of `boards`. The screen and the film finish the same ones.
    /// `share` below 1 draws the worlds with fewer pixels.
    func draw(_ shot: SpaceShot, ages: [SIMD4<Float>], share: Float = 1, at time: Double = 0, on boards: SpaceBoards, _ c: any MTLCommandBuffer) {
        boards.isPainted = false
        guard let room = boards.room, !shot.scenes.isEmpty else { return }
        let brushes = shot.scenes.prefix(2).compactMap { scene in worlds.withLock { $0[scene.world.id] } }
        boards.isPainted = brushes.count == min(2, shot.scenes.count)
        guard boards.isPainted else { return }
        if boards.isNew { boards.isNew = false; clear(boards.wide, c) }
        let steps = shot.steps.isEmpty ? SpaceSteps().all : shot.steps
        let last = shot.frame, near = shot.isRough ? far : boards.outline
        let part = SIMD4(share, share, 1 / Float(boards.floor.width), 1 / Float(boards.floor.height))
        for (i, scene) in shot.scenes.prefix(2).enumerated() {
            let f = scene.frame
            func layer(_ target: any MTLTexture, _ brush: Brush, _ textures: [any MTLTexture]) {
                guard share < 1 else { return paint(c, target, brush, f, textures) }
                paint(c, boards.floor, brush, f, textures, share: share)
                paint(c, target, stretch, f, [boards.floor], extra: part)
            }
            layer(boards.backs[i], brushes[i].back, [noise])
            if !shot.isRough { layer(boards.auras[i], brushes[i].aura, [noise, near]) }
            paint(c, boards.fronts[i], brushes[i].front, f, brushes[i].frontNeedsOutline ? [noise, near] : [noise])
            if let ground, f.eye.w > 0, !shot.isRough {
                paint(c, boards.floor, ground, f, [noise, room, boards.mended, boards.backs[i], near, boards.auras[i], empty, boards.wide], share: share) { e in
                    e.setFragmentBytes(steps, length: 16 * steps.count, index: 1)
                }
                paint(c, boards.backs[i], lay, f, [boards.floor], clears: false, extra: part)
            }
        }
        boards.layers = (boards.backs[0], shot.isRough ? empty : boards.auras[0], boards.fronts[0])
        if let change, shot.scenes.count > 1 || shot.flight != .passage {
            let next = min(1, shot.scenes.count - 1)
            for (n, pair) in [boards.backs, boards.auras, boards.fronts].enumerated() where n != 1 || !shot.isRough {
                paint(c, boards.mixed[n], change, last, [pair[0], pair[next], noise, near], extra: SIMD4(shot.through, Float(n), Float(shot.flight.rawValue), shot.isGentle ? 1 : 0))
            }
            boards.layers = (boards.mixed[0], shot.isRough ? empty : boards.mixed[1], boards.mixed[2])
        }
        if let echo, shot.echoes > 0, ages.contains(where: { $0.w > 0 }) {
            paint(c, boards.layers.back, echo, last, [noise, near, boards.past], clears: false) { e in
                e.setFragmentBytes(ages, length: 16 * ages.count, index: 1)
            }
        }
        // Two people have met hands. Held ones glow on.
        if let touch, last.touch.z >= 0 { paint(c, boards.layers.front, touch, last, [noise, near], clears: false) }
        light(last, isRough: shot.isRough, at: time, on: boards, c)
        if let reveal, !shot.isRough, last.veil.x > 0, last.veil.x < 1 {
            var how = Finish()
            how.size = SIMD4(Float(boards.width), Float(boards.height), boards.roomAspect, 1)
            paint(c, boards.floor, reveal, last, [room, noise, boards.lamps[boards.lit]]) { e in
                e.setFragmentBytes(&how, length: MemoryLayout<Finish>.stride, index: 1)
            }
            boards.hasReveal = true
        } else {
            boards.hasReveal = false
        }
    }

    /// The floor mirrors the light of the picture before, and the first one has none.
    private func clear(_ target: any MTLTexture, _ c: any MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (.clear, .store)
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        c.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
    }

    // MARK: - Onto a page

    /// Everything behind Juju: the room, space and the dancer. Fills the page in height, and what's too wide falls off its sides.
    /// `headroom` is how many times brighter than white a light may get, on a page in `light` format. nil is an ordinary page.
    func finish(_ shot: SpaceShot, from boards: SpaceBoards, onto page: MTLSize, headroom: Float? = nil, _ e: any MTLRenderCommandEncoder) {
        guard let room = boards.room else { return }
        var frame = shot.frame
        frame.view.y = 1 / Float(page.height)
        fit(boards, page, e)
        let opening = boards.isPainted ? shot.opening : 0, endings = headroom == nil ? ordinary : glowing
        if opening < 1 { quad(e, endings.plain, frame, [room], SIMD4(boards.roomAspect, 0, 0, 0)) }
        guard opening > 0 else { return }
        let layers = boards.layers, bloom = boards.ups[0]
        e.setBlendColor(red: 0, green: 0, blue: 0, alpha: opening)
        guard !shot.isRough else { return quad(e, endings.spot, frame, [room, boards.matte, layers.back, bloom, noise], SIMD4(boards.roomAspect, 0, 0, 0)) }
        var how = Finish()
        how.size = SIMD4(Float(page.height) * boards.aspect, Float(page.height), boards.roomAspect, headroom ?? 1)
        e.setFragmentBytes(&how, length: MemoryLayout<Finish>.stride, index: 1)
        // Juju and what's in front have layers of their own.
        quad(e, endings.finish, frame, [room, boards.mended, layers.back, layers.aura, bloom, boards.outline, noise, empty, empty] + boards.edges + [boards.wide, boards.lamps[boards.lit], boards.hasReveal ? boards.floor : nil])
    }

    /// What flies past, over everything that's there already.
    func lens(_ shot: SpaceShot, from boards: SpaceBoards, onto page: MTLSize, _ e: any MTLRenderCommandEncoder) {
        guard boards.isPainted, shot.opening > 0, !shot.isRough else { return }
        fit(boards, page, e)
        quad(e, lens, shot.frame, [boards.layers.front], SIMD4(shot.opening, 0, 0, 0))
    }

    /// `place` is left, bottom, right and top from -1 to 1.
    func stamp(_ picture: any MTLTexture, at place: SIMD4<Float>, _ page: MTLSize, _ e: any MTLRenderCommandEncoder) {
        var place = place
        e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(page.width), height: Double(page.height), znear: 0, zfar: 1))
        e.setRenderPipelineState(stamp)
        e.setVertexBytes(&place, length: 16, index: 0)
        e.setFragmentTexture(picture, index: 0)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    private func fit(_ boards: SpaceBoards, _ page: MTLSize, _ e: any MTLRenderCommandEncoder) {
        let width = Double(page.height) * Double(boards.aspect)
        e.setViewport(MTLViewport(originX: (Double(page.width) - width) / 2, originY: 0, width: width, height: Double(page.height), znear: 0, zfar: 1))
    }

    private func quad(_ e: any MTLRenderCommandEncoder, _ brush: Brush, _ frame: SpaceFrame, _ textures: [(any MTLTexture)?], _ extra: SIMD4<Float>? = nil) {
        var frame = frame
        e.setRenderPipelineState(brush)
        e.setVertexBytes(&frame, length: MemoryLayout<SpaceFrame>.stride, index: 0)
        e.setFragmentBytes(&frame, length: MemoryLayout<SpaceFrame>.stride, index: 0)
        if var extra { e.setFragmentBytes(&extra, length: 16, index: 1) }
        for (i, texture) in textures.enumerated() { e.setFragmentTexture(texture, index: i) }
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    private func paint(_ c: any MTLCommandBuffer, _ target: any MTLTexture, _ brush: Brush, _ frame: SpaceFrame, _ textures: [any MTLTexture],
                       clears: Bool = true, extra: SIMD4<Float>? = nil, slice: Int = 0, share: Float = 1, more: (any MTLRenderCommandEncoder) -> Void = { _ in }) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].slice = slice
        // Every pass that starts afresh covers all of it.
        (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (share < 1 ? .clear : clears ? .dontCare : .load, .store)
        guard let e = c.makeRenderCommandEncoder(descriptor: pass) else { return }
        if share < 1 {
            e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(Float(target.width) * share), height: Double(Float(target.height) * share), znear: 0, zfar: 1))
        }
        more(e)
        quad(e, brush, frame, textures, extra)
        e.endEncoding()
    }
}

/// The textures one stage draws on. Made once for its size, never while it runs.
final class SpaceBoards {
    let width, height: Int
    var aspect: Float { Float(width) / Float(height) }
    let backs, auras, fronts, mixed, floods: [any MTLTexture]
    /// For the finer edge, and the bloom on its way down and up.
    let edges, downs, ups: [any MTLTexture]
    /// `mended` is the cut-out with every hand back on.
    let floor, outline, past, matte, mended, wide: any MTLTexture
    /// The light on the body, for this picture and the one before.
    let lamps: [any MTLTexture]
    fileprivate(set) var lit = 0
    fileprivate var litAt: Double?
    /// As large as the camera's picture.
    private(set) var room: (any MTLTexture)?
    var roomAspect: Float { room.map { Float($0.width) / Float($0.height) } ?? 0.75 }
    /// What `draw` left behind for the last step.
    var layers: (back: any MTLTexture, aura: any MTLTexture, front: any MTLTexture)
    static let echoes = 12
    fileprivate var isNew = true
    /// Whether there's anything on the layers yet. Before that they hold whatever was in memory.
    fileprivate(set) var isPainted = false
    /// Whether `floor` holds the half-size soft reveal for this frame.
    fileprivate(set) var hasReveal = false

    /// The worlds are drawn at half the size of the page.
    init?(_ device: any MTLDevice, width: Int, height: Int) {
        (self.width, self.height) = (width, height)
        let w = width / 2, h = height / 2
        var isWhole = true
        func texture(_ w: Int, _ h: Int, _ format: MTLPixelFormat = SpaceRenderer.light, slices: Int = 1, writes: Bool = false, isShared: Bool = false) -> (any MTLTexture)? {
            let made = SpaceRenderer.texture(device, w, h, format, slices: slices, writes: writes, isShared: isShared)
            if made == nil { isWhole = false }
            return made
        }
        let lines = 360, columns = Int((360 * Float(width) / Float(height)).rounded())
        backs = [texture(w, h), texture(w, h)].compactMap(\.self)
        auras = [texture(w, h), texture(w, h)].compactMap(\.self)
        fronts = [texture(w, h), texture(w, h)].compactMap(\.self)
        mixed = [texture(w, h), texture(w, h), texture(w, h)].compactMap(\.self)
        lamps = (0..<2).compactMap { _ in texture(8, 1, writes: true, isShared: true) }
        edges = (0..<3).compactMap { _ in texture(192, 256, writes: true) }
        downs = (1...5).compactMap { texture(w >> $0, h >> $0, writes: true) }
        ups = (1...4).compactMap { texture(w >> $0, h >> $0, writes: true) }
        floods = [texture(columns, lines, .rg32Float, writes: true), texture(columns, lines, .rg32Float, writes: true)].compactMap(\.self)
        guard let floor = texture(w, h), let outline = texture(columns, lines, writes: true), let matte = texture(720, 960, .r8Unorm),
              let past = texture(width / 3, height / 3, .rgba8Unorm_srgb, slices: Self.echoes),
              let wide = texture(w / 16, h / 16, writes: true), let mended = texture(384, 512, .r8Unorm, writes: true), isWhole else { return nil }
        (self.floor, self.outline, self.matte, self.mended, self.past, self.wide) = (floor, outline, matte, mended, past, wide)
        layers = (backs[0], auras[0], fronts[0])
    }

    /// The lamps of this picture, to be read once the GPU is through with it.
    var lamp: Lamp { Lamp(texture: lamps[lit]) }
    struct Lamp: @unchecked Sendable {
        fileprivate let texture: any MTLTexture
        var pixels: [SIMD4<Float>] {
            var raw = [SIMD4<Float16>](repeating: .zero, count: texture.width)
            texture.getBytes(&raw, bytesPerRow: 8 * texture.width, from: MTLRegionMake2D(0, 0, texture.width, 1), mipmapLevel: 0)
            return raw.map(SIMD4<Float>.init)
        }
    }

    /// Only when the camera changes its format.
    func fit(_ width: Int, _ height: Int, _ device: any MTLDevice) {
        guard room?.width != width || room?.height != height else { return }
        room = SpaceRenderer.texture(device, width, height, .bgra8Unorm)
    }
}
