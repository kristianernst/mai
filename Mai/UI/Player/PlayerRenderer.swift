import Metal
import OSLog
import QuartzCore
import Synchronization
import UIKit
import simd

/// The discs in memory, and the one renderer every view shares. Everything slow
/// happens away from the main thread, so call `preload` early and forget about it.
@MainActor
final class PlayerLibrary {
    static let shared = PlayerLibrary()

    private(set) var renderer: PlayerRenderer?
    private var building: Task<PlayerRenderer?, Never>?
    private var loading: [String: Task<Void, Never>] = [:]
    private var users: [String: Int] = [:]
    private var chosen: PlayerItem.ID?

    /// Get a disc ready to appear without a wait, and keep it ready. Returns at once.
    /// Call it at launch with the chosen disc, and again when another is chosen.
    func preload(_ id: PlayerItem.ID) {
        let item = PlayerCatalog.item(id, .disc) ?? PlayerCatalog.defaultDisc
        chosen = item.id
        Task(priority: .utility) { await prepare([item]) }
    }

    func prepare(_ items: [PlayerItem]) async {
        if building == nil { building = Task(priority: .utility) { await Self.build() } }
        guard let gpu = await building?.value else { return }
        renderer = gpu
        for item in items where loading[item.id] == nil {
            loading[item.id] = Task(priority: .utility) {
                if await !Self.open(item, on: gpu) { self.loading[item.id] = nil }
            }
        }
        for item in items { await loading[item.id]?.value }
    }

    func isReady(_ item: PlayerItem) -> Bool { renderer?.model(item.id) != nil }

    @concurrent private static func build() async -> PlayerRenderer? { PlayerRenderer() }

    /// Read the file, hand it to the GPU and compile what draws it.
    @concurrent private static func open(_ item: PlayerItem, on gpu: PlayerRenderer) async -> Bool {
        do {
            let model = try PlayerPack(item).upload(to: gpu.device)
            gpu.warm(model)
            gpu.add(model)
            return true
        } catch {
            PlayerRenderer.log.error("\(item.file, privacy: .public): \(error, privacy: .public)")
            return false
        }
    }

    /// A cover ready to print on a label. Returns at once and prints in the background.
    func cover(_ image: UIImage) -> PlayerScene.CoverID? { renderer?.cover(image) }

    // MARK: Memory

    func use(_ id: PlayerItem.ID) { users[id, default: 0] += 1 }

    /// A view is done with a disc. A moment later, let go of whatever nobody shows,
    /// apart from the chosen one.
    func leave(_ id: PlayerItem.ID) {
        users[id, default: 1] -= 1
        Task {
            try? await Task.sleep(for: .seconds(2))
            for id in loading.keys where users[id, default: 0] <= 0 && id != chosen {
                loading[id] = nil
                renderer?.drop(id)
            }
        }
    }
}

// MARK: - What the shaders read. Matches PlayerCommon.h.

struct GPULight {
    var at = SIMD4<Float>.zero, u = SIMD4<Float>.zero, v = SIMD4<Float>.zero, n = SIMD4<Float>.zero, color = SIMD4<Float>.zero
}

struct GPUFrame {
    var view = matrix_identity_float4x4
    var eye = SIMD4<Float>.zero
    var lights = (GPULight(), GPULight(), GPULight(), GPULight())
    var sky = SIMD4<Float>.zero, paper = SIMD4<Float>.zero, pilot = SIMD4<Float>.zero
    var capsules = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero,
                    SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
    var covers = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
    var record = SIMD4<Float>.zero, sound = SIMD4<Float>.zero, needle = SIMD4<Float>.zero
    var place = SIMD4<Float>(0, 0, 0, 1)
    var tint = SIMD4<Float>.zero
}

struct GPUPiece {
    var model = matrix_identity_float4x4
    var low = SIMD4<Float>.zero, span = SIMD4<Float>.zero, uv = SIMD4<Float>.zero
    var a = SIMD4<Float>.zero, b = SIMD4<Float>.zero, c = SIMD4<Float>.zero, d = SIMD4<Float>.zero
}

/// Only the turntable draws these two.
struct GPUStrand { var a = SIMD4<Float>.zero, b = SIMD4<Float>.zero, color = SIMD4<Float>.zero, shape = SIMD4<Float>.zero }
struct GPUGlow { var at = SIMD4<Float>.zero, color = SIMD4<Float>.zero, shape = SIMD4<Float>.zero }

extension GPULight {
    init(_ l: PlayerPack.Light, night: Float, gain: Float = 1) {
        let n = normalize(l.to - l.at)
        // Blender's own way of turning a lamp to face something.
        let u = normalize(cross(n, SIMD3(0, 0, 1))), v = cross(u, n)
        let area = Float.pi * l.size.x * l.size.y, day = l.light / area
        let mean = (l.color.x + l.color.y + l.color.z) / 3
        self.init(at: SIMD4(l.at, 0), u: SIMD4(u, l.size.x / 2), v: SIMD4(v, l.size.y / 2), n: SIMD4(n, 0),
                  color: SIMD4(l.color * (day + (l.dark / area - day) * night) * gain, 1 / max(day * mean, 1e-4)))
    }
}

// MARK: - Renderer

/// Two passes: the discs in linear light with four samples, then the film developed
/// onto the screen. State that changes is touched only on `queue`, apart from the
/// locked tables that loading writes into.
final class PlayerRenderer: @unchecked Sendable {
    static let log = Logger(subsystem: "com.mai.agent", category: "player")

    let device: any MTLDevice
    let queue = DispatchQueue(label: "mai.player.render", qos: .userInteractive)
    let solid, seeThrough, anywhere: any MTLDepthStencilState
    let blank: any MTLTexture
    let square: PlayerModel.Mesh

    private let commands: any MTLCommandQueue
    private let library: any MTLLibrary
    private let develop: any MTLRenderPipelineState
    private let pipelines = Mutex<[String: Made]>([:])
    private let models = Mutex<[String: PlayerModel]>([:])
    private let art = Mutex(Art())
    private var cuts: [UInt64: any MTLTexture] = [:]
    private var pools: [Int: Pool] = [:]
    private var canvases: [Canvas] = []

    /// A compiled shader, or the fact that it can't be. Never changes once made.
    private struct Made: @unchecked Sendable { var draws: (any MTLRenderPipelineState)?; var computes: (any MTLComputePipelineState)? }

    /// Water in one pool. It belongs to the disc, so a new record brings still water.
    private final class Pool {
        var now, next: any MTLTexture
        var time: Float
        init(now: any MTLTexture, next: any MTLTexture, time: Float) { self.now = now; self.next = next; self.time = time }
    }

    private struct WaterStep { var needle, duck, beat: SIMD4<Float> }

    /// A finished cover. Nothing writes to it again, so any thread may read it.
    private struct Print: @unchecked Sendable { let texture: any MTLTexture }

    private struct Art {
        var textures: [PlayerScene.CoverID: Print] = [:]
        var order: [PlayerScene.CoverID] = []
        var known: [ObjectIdentifier: (id: PlayerScene.CoverID, image: UIImage)] = [:]
        var next: PlayerScene.CoverID = 1
    }

    /// What a view renders through. Views take turns, so those of one size share it.
    private struct Canvas { let width, height: Int; let color, depth, film: any MTLTexture }

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let commands = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else { return nil }
        self.device = device
        self.commands = commands
        self.library = library
        commands.label = "Discs"

        let film = MTLRenderPipelineDescriptor()
        film.colorAttachments[0].pixelFormat = .bgra8Unorm
        film.vertexFunction = library.makeFunction(name: "playerSheet")
        film.fragmentFunction = library.makeFunction(name: "playerDevelop")
        guard let develop = try? device.makeRenderPipelineState(descriptor: film) else { return nil }
        self.develop = develop

        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .greaterEqual
        depth.isDepthWriteEnabled = true
        guard let solid = device.makeDepthStencilState(descriptor: depth) else { return nil }
        depth.isDepthWriteEnabled = false
        guard let seeThrough = device.makeDepthStencilState(descriptor: depth) else { return nil }
        depth.depthCompareFunction = .always
        guard let anywhere = device.makeDepthStencilState(descriptor: depth) else { return nil }
        self.solid = solid
        self.seeThrough = seeThrough
        self.anywhere = anywhere

        let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        guard let blank = device.makeTexture(descriptor: spec) else { return nil }
        blank.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [255, 255, 255, 255] as [UInt8], bytesPerRow: 4)
        self.blank = blank

        let corners: [UInt16] = [0, 0, 0, 65535, 0, 0, 0, 0, 65535, 0, 0, 65535, 0, 0, 65535, 0, 0, 65535, 0, 65535, 0, 0, 0, 65535, 65535, 65535, 0, 65535, 0, 0, 65535, 65535]
        guard let points = device.makeBuffer(bytes: corners, length: 64), let order = device.makeBuffer(bytes: [0, 1, 2, 2, 1, 3] as [UInt16], length: 12) else { return nil }
        square = PlayerModel.Mesh(node: "", material: "", name: "square", vertices: points, indices: order, count: 6, type: .uint16, low: .zero, span: .zero, uv: .zero)
    }

    func model(_ id: String) -> PlayerModel? { models.withLock { $0[id] } }
    func add(_ model: PlayerModel) { models.withLock { $0[model.id] = model } }
    func drop(_ id: String) { models.withLock { $0[id] = nil } }

    // MARK: Shaders

    /// Compile what a disc needs before anyone looks at it.
    func warm(_ model: PlayerModel) {
        for shader in Set((model.info.finishes ?? [:]).values.map(\.shader)) { _ = pipeline(shader, blends: shader == "Cloud") }
        if model.id == "deep-end" { _ = ripples() }
    }

    /// Compiled once, on whichever thread asks first. That is never the main one.
    func pipeline(_ name: String, blends: Bool) -> (any MTLRenderPipelineState)? {
        let key = name + (blends ? "+" : "")
        if let known = pipelines.withLock({ $0[key] }) { return known.draws }
        let spec = MTLRenderPipelineDescriptor()
        let color = spec.colorAttachments[0]!
        color.pixelFormat = .rgba16Float
        spec.depthAttachmentPixelFormat = .depth32Float
        spec.rasterSampleCount = 4
        // Some shaders shape their mesh as well.
        let own = "player\(name)Vertex"
        spec.vertexFunction = library.makeFunction(name: library.functionNames.contains(own) ? own : "playerVertex")
        spec.fragmentFunction = library.makeFunction(name: "player" + name)
        color.isBlendingEnabled = blends
        // Colour is premultiplied, so light with no alpha simply adds.
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        let made: Made
        do { made = Made(draws: try device.makeRenderPipelineState(descriptor: spec)) } catch {
            Self.log.error("\(name, privacy: .public): \(error, privacy: .public)")
            made = Made()
        }
        pipelines.withLock { $0[key] = made }
        return made.draws
    }

    private func ripples() -> (any MTLComputePipelineState)? {
        if let known = pipelines.withLock({ $0["ripples"] }) { return known.computes }
        let made = Made(computes: library.makeFunction(name: "playerWaterStep").flatMap { try? device.makeComputePipelineState(function: $0) })
        pipelines.withLock { $0["ripples"] = made }
        return made.computes
    }

    /// A disc is gone for good, and so is its water.
    func drain(_ id: Int) { queue.async { self.pools[id] = nil } }

    // MARK: Covers

    func cover(_ image: UIImage) -> PlayerScene.CoverID {
        let key = ObjectIdentifier(image)
        let (id, isNew) = art.withLock { art in
            if let known = art.known[key] { return (known.id, false) }
            let id = art.next
            art.next += 1
            art.known[key] = (id, image)
            art.order.append(id)
            // The song that is playing, the one before it and a little slack.
            if art.order.count > 4 {
                let old = art.order.removeFirst()
                art.textures[old] = nil
                art.known = art.known.filter { $0.value.id != old }
            }
            return (id, true)
        }
        if isNew {
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                guard let made = print(image) else { return }
                art.withLock { if $0.order.contains(id) { $0.textures[id] = made } }
            }
        }
        return id
    }

    func hasCover(_ id: PlayerScene.CoverID) -> Bool { art.withLock { $0.textures[id] != nil } }
    func texture(_ id: PlayerScene.CoverID?) -> (any MTLTexture)? { id.flatMap { id in art.withLock { $0.textures[id] }?.texture } }

    /// Square, 512 across, with its smaller sizes, as labels are always seen small.
    private func print(_ image: UIImage) -> Print? {
        let side = 512
        guard let source = image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.interpolationQuality = .high
        let w = CGFloat(source.width), h = CGFloat(source.height), scale = CGFloat(side) / min(w, h)
        context.draw(source, in: CGRect(x: (CGFloat(side) - w * scale) / 2, y: (CGFloat(side) - h * scale) / 2, width: w * scale, height: h * scale))
        let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: side, height: side, mipmapped: true)
        spec.usage = .shaderRead
        spec.storageMode = .shared
        guard let data = context.data, let texture = device.makeTexture(descriptor: spec) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: data, bytesPerRow: side * 4)
        guard let buffer = commands.makeCommandBuffer(), let blit = buffer.makeBlitCommandEncoder() else { return nil }
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        return Print(texture: texture)
    }

    /// The groove a song cuts: how loud, and where it falls quiet. Made up from the
    /// song's own ID, so a record always looks the same and no two are alike.
    private func cut(_ song: UInt64) -> any MTLTexture {
        if let known = cuts[song] { return known }
        var state = song &+ 0x9E37_79B9_7F4A_7C15
        func random() -> Float {
            state = state &+ 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Float((z ^ (z >> 31)) >> 40) / Float(1 << 24)
        }
        let width = 1024
        var loud = [Float](repeating: 0.5, count: width), quiet = [Float](repeating: 0, count: width)
        for (cells, gain) in [(7, Float(0.42)), (19, 0.30), (61, 0.26), (211, 0.34), (640, 0.30)] {
            let knots = (0...cells + 1).map { _ in random() - 0.5 }
            for i in 0..<width {
                let x = Float(i) / Float(width) * Float(cells), k = Int(x), t = x - Float(k), s = t * t * (3 - 2 * t)
                loud[i] += (knots[k] * (1 - s) + knots[k + 1] * s) * gain * 1.5
            }
        }
        let gaps = [Float(0.0), 1.0] + (0..<3).map { (Float($0) + 0.3 + random() * 0.7) / 3.4 }
        for i in 0..<width {
            let x = Float(i) / Float(width)
            for (k, gap) in gaps.enumerated() {
                let half: Float = k < 2 ? 0.022 : 0.0045
                quiet[i] = max(quiet[i], min(1, max(0, (half - abs(x - gap)) / 0.003)))
            }
        }
        let bytes = (0..<width).flatMap { [UInt8(min(1, max(0, loud[$0])) * 255), UInt8(quiet[$0] * 255)] }
        let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg8Unorm, width: width, height: 1, mipmapped: false)
        spec.usage = .shaderRead
        let texture = device.makeTexture(descriptor: spec)!
        texture.replace(region: MTLRegionMake2D(0, 0, width, 1), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width * 2)
        if cuts.count > 12 { cuts.removeAll() }
        cuts[song] = texture
        return texture
    }

    // MARK: Drawing

    struct Timing: Sendable { var cpu = 0.0, gpu = 0.0 }

    /// Call on `queue`.
    func draw(_ scene: PlayerScene, into drawable: any CAMetalDrawable, finished: @escaping @Sendable (Timing) -> Void) {
        dispatchPrecondition(condition: .onQueue(queue))
        let start = CACurrentMediaTime(), target = drawable.texture
        guard let canvas = canvas(target.width, target.height), let buffer = commands.makeCommandBuffer() else { return finished(Timing()) }
        stir(scene, buffer)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = canvas.color
        pass.colorAttachments[0].resolveTexture = canvas.film
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = canvas.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 0
        pass.depthAttachment.storeAction = .dontCare
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return finished(Timing()) }
        encode(scene, encoder)
        encoder.endEncoding()

        let last = MTLRenderPassDescriptor()
        last.colorAttachments[0].texture = target
        last.colorAttachments[0].loadAction = .dontCare
        last.colorAttachments[0].storeAction = .store
        guard let sheet = buffer.makeRenderCommandEncoder(descriptor: last) else { return finished(Timing()) }
        var how = SIMD4(scene.night, scene.edge * Float(target.width) / max(scene.camera.size.x, 1), 0, 0)
        sheet.setRenderPipelineState(develop)
        sheet.setFragmentTexture(canvas.film, index: 0)
        sheet.setFragmentBytes(&how, length: 16, index: 0)
        sheet.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        sheet.endEncoding()
        buffer.present(drawable)
        let cpu = CACurrentMediaTime() - start
        buffer.addCompletedHandler { done in finished(Timing(cpu: cpu, gpu: done.gpuEndTime - done.gpuStartTime)) }
        buffer.commit()
    }

    /// The last two sizes are kept, one for the player and one for the shelf.
    private func canvas(_ width: Int, _ height: Int) -> Canvas? {
        if let known = canvases.first(where: { $0.width == width && $0.height == height }) { return known }
        let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
        spec.usage = [.renderTarget, .shaderRead]
        spec.storageMode = .private
        let film = device.makeTexture(descriptor: spec)
        spec.textureType = .type2DMultisample
        spec.sampleCount = 4
        spec.usage = .renderTarget
        #if !targetEnvironment(simulator)
        spec.storageMode = .memoryless  // Lives and dies in tile memory.
        #endif
        let color = device.makeTexture(descriptor: spec)
        spec.pixelFormat = .depth32Float
        guard let film, let color, let depth = device.makeTexture(descriptor: spec) else { return nil }
        let made = Canvas(width: width, height: height, color: color, depth: depth, film: film)
        canvases = canvases.suffix(1) + [made]
        return made
    }

    /// Move the water on to this frame.
    private func stir(_ scene: PlayerScene, _ buffer: any MTLCommandBuffer) {
        let wet = scene.discs.filter { $0.item == "deep-end" }
        guard !wet.isEmpty, let encoder = buffer.makeComputeCommandEncoder() else { return }
        guard let ripple = ripples() else { return encoder.endEncoding() }
        encoder.setComputePipelineState(ripple)
        let side = 160
        for disc in wet {
            if pools[disc.id] == nil {
                let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: side, height: side, mipmapped: false)
                spec.usage = [.shaderRead, .shaderWrite]
                spec.storageMode = .shared
                guard let a = device.makeTexture(descriptor: spec), let b = device.makeTexture(descriptor: spec) else { continue }
                let still = [UInt8](repeating: 0, count: side * side * 8)
                a.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: still, bytesPerRow: side * 8)
                pools[disc.id] = Pool(now: a, next: b, time: scene.time)
            }
            guard let pool = pools[disc.id] else { continue }
            let seconds = min(1 / 15, max(0, scene.time - pool.time))
            pool.time = scene.time
            let count = Int((seconds * 240).rounded(.up))
            guard count > 0 else { continue }
            let drop = disc.needle.w * (disc.sound.z < 0.07 ? 210 : 46)
            var step = WaterStep(needle: SIMD4(disc.needle.x, disc.needle.y, drop, 0.026),
                                 duck: SIMD4(disc.riderAt.x, disc.riderAt.y, 5 + 9 * abs(disc.wobble), 0.085),
                                 beat: SIMD4(disc.sound.y * disc.needle.w, disc.age < 0.12 ? 1 : 0, seconds / Float(count), scene.time))
            for _ in 0..<count {
                encoder.setTexture(pool.now, index: 0)
                encoder.setTexture(pool.next, index: 1)
                encoder.setBytes(&step, length: MemoryLayout<WaterStep>.stride, index: 0)
                encoder.dispatchThreadgroups(MTLSize(width: side / 8, height: side / 8, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
                swap(&pool.now, &pool.next)
            }
        }
        encoder.endEncoding()
    }

    private func encode(_ scene: PlayerScene, _ encoder: any MTLRenderCommandEncoder) {
        let models = models.withLock { $0 }
        var frame = light(scene)
        scene.set?.set.light(&frame, scene: scene, models: models)
        encoder.setFrontFacing(.counterClockwise)
        encoder.setVertexBytes(&frame, length: MemoryLayout<GPUFrame>.stride, index: 2)
        encoder.setFragmentBytes(&frame, length: MemoryLayout<GPUFrame>.stride, index: 2)

        scene.set?.set.draw(inFront: false, scene: scene, models: models, renderer: self, encoder: encoder)
        // What lies lowest goes first, so a disc fading out shows what is under it.
        for disc in scene.discs.sorted(by: { $0.place.columns.3.z < $1.place.columns.3.z }) {
            if let model = models[disc.item] { draw(disc, model, scene, encoder) }
        }
        scene.set?.set.draw(inFront: true, scene: scene, models: models, renderer: self, encoder: encoder)
    }

    /// Lamps for a disc that faces you. They stand to the left, where the cover is,
    /// so the light in the grooves falls on the side that shows.
    private static let lamps: [PlayerPack.Light] = [
        .init(at: [-3.7, 4.0, 8.0], to: .zero, size: [3.4, 3.4], light: 1000, dark: 640, color: [1.0, 0.955, 0.90]),
        .init(at: [1.6, 5.4, 7.0], to: .zero, size: [5.0, 1.0], light: 300, dark: 420, color: [0.80, 0.89, 1.0]),
        .init(at: [5.2, -5.0, 4.6], to: .zero, size: [4.0, 3.0], light: 150, dark: 90, color: [0.90, 0.94, 1.0]),
        .init(at: [-4.3, -1.2, 8.2], to: .zero, size: [0.9, 3.4], light: 300, dark: 420, color: [1.0, 0.94, 0.88]),
    ]

    private func light(_ scene: PlayerScene) -> GPUFrame {
        var frame = GPUFrame()
        frame.view = scene.camera.matrix
        frame.eye = SIMD4(scene.camera.eye, scene.camera.scale)
        let night = scene.night, lamps = Self.lamps.map { GPULight($0, night: night) }
        frame.lights = (lamps[0], lamps[1], lamps[2], lamps[3])
        // The app's own colour, bounced off the walls.
        let tint = scene.tint / max(scene.tint.max(), 0.05)
        let day = SIMD3<Float>(0.965, 0.940, 0.871) * 0.42, dusk = SIMD3<Float>(0.0212, 0.0319, 0.0685) * 0.55
        let sky = mix(day, dusk, t: night), paper = mix(SIMD3<Float>(0.965, 0.940, 0.871) * 0.92, SIMD3<Float>(0.010, 0.013, 0.022), t: night)
        let wash: Float = 0.07 + 0.13 * night
        frame.sky = SIMD4(mix(sky, tint * luma(sky) * 1.6, t: wash), 0)
        frame.paper = SIMD4(mix(paper, tint * luma(paper) * 1.2, t: wash), 0)
        frame.tint = SIMD4(scene.tint, 0)
        frame.sound = SIMD4(scene.time, scene.loud, scene.kick, night)
        frame.record = SIMD4(0.02, 0.02, 0.022, 0)
        return frame
    }

    private func draw(_ disc: PlayerScene.Disc, _ model: PlayerModel, _ scene: PlayerScene, _ encoder: any MTLRenderCommandEncoder) {
        guard disc.opacity > 0.003 else { return }
        let blends = disc.opacity < 0.997
        let covers = (texture(disc.cover), texture(disc.oldCover))
        encoder.setFragmentTexture(covers.0 ?? blank, index: 5)
        encoder.setFragmentTexture(covers.1 ?? blank, index: 6)
        for mesh in model.meshes {
            guard let finish = model.info.finishes?[mesh.material] else { continue }
            var piece = GPUPiece(low: mesh.low, span: mesh.span, uv: mesh.uv)
            let isRider = mesh.node == "rider"
            piece.model = isRider ? disc.rider : disc.place * .turn(-disc.angle, [0, 0, 1])
            piece.a = SIMD4(disc.angle, disc.wobble, disc.age, disc.opacity)
            piece.b = disc.needle
            piece.c = SIMD4(disc.progress, disc.coda, disc.reveal, disc.sound.x)
            if finish.shader == "Label" {
                piece.a = SIMD4(scene.tint, disc.speed / 100)
                piece.b = SIMD4(covers.0 == nil ? 0 : disc.coverMix, covers.1 == nil ? 0 : 1, disc.reveal, 0)
                piece.c = SIMD4(0.395, 0, 0, disc.opacity)
                encoder.setFragmentTexture(covers.0 ?? blank, index: 0)
                encoder.setFragmentTexture(covers.1 ?? blank, index: 1)
            } else if isRider {
                piece.a = finish.color
                piece.b = SIMD4(0.045, disc.opacity, disc.reveal, 0)
            } else {
                piece.d = switch disc.item {
                case "southerly": SIMD4(disc.beat, disc.flash.x, disc.flash.y, 0)
                case "raked": SIMD4(disc.groove, 0, 0, 0)
                case "brilliant": SIMD4(covers.0 == nil ? 0 : disc.coverMix, covers.1 == nil ? 0 : 1, 0, 0)
                default: SIMD4(disc.pull, disc.speed / 100, disc.riderAt.x, disc.riderAt.y)
                }
                if let stones = model.info.stones { encoder.setFragmentBytes(stones, length: 16 * stones.count, index: 3) }
                if finish.shader == "Vinyl" { encoder.setFragmentTexture(cut(disc.song), index: 1) }
                if let pool = pools[disc.id] {
                    encoder.setVertexTexture(pool.now, index: 4)
                    encoder.setFragmentTexture(pool.now, index: 4)
                }
                encoder.setFragmentTexture(model.textures["color"] ?? model.textures["caustics"] ?? blank, index: 2)
                encoder.setFragmentTexture(model.textures["shape"] ?? blank, index: 3)
            }
            let isAir = finish.shader == "Cloud"
            draw(mesh, &piece, finish.shader, blends: blends || isAir, isAiry: isAir, encoder)
        }
    }

    func draw(_ mesh: PlayerModel.Mesh, _ piece: inout GPUPiece, _ shader: String, blends: Bool, isAiry: Bool, _ encoder: any MTLRenderCommandEncoder) {
        guard let pipeline = pipeline(shader, blends: blends) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(isAiry ? seeThrough : solid)
        encoder.setVertexBuffer(mesh.vertices, offset: 0, index: 0)
        encoder.setVertexBytes(&piece, length: MemoryLayout<GPUPiece>.stride, index: 1)
        encoder.setFragmentBytes(&piece, length: MemoryLayout<GPUPiece>.stride, index: 1)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.count, indexType: mesh.type, indexBuffer: mesh.indices, indexBufferOffset: 0)
    }
}

extension SIMD4<Float> { var xyz: SIMD3<Float> { SIMD3(x, y, z) } }

private func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, t: Float) -> SIMD3<Float> { a + (b - a) * t }
private func luma(_ c: SIMD3<Float>) -> Float { dot(c, SIMD3(0.2126, 0.7152, 0.0722)) }
