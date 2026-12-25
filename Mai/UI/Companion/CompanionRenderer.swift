import Foundation
import Metal
import simd
import Synchronization

/// Both characters share pipelines, a queue and the camera.
final class CompanionRenderer: @unchecked Sendable {
    enum Failure: Error { case metal, invalidModel }

    let device: any MTLDevice, queue: any MTLCommandQueue
    static let format = MTLPixelFormat.bgra8Unorm, samples = 4
    private let stereo, chirp: Mesh
    private let deck: Turntable
    private let emblems: Emblems?
    var hasEmblems: Bool { emblems != nil }
    private let relief, sheet, strand, bloom, mote: any MTLRenderPipelineState
    private let shadow, console: any MTLRenderPipelineState
    private let coat: Coat
    /// Its shader also knows the C-walk, the worm, the limbo and the twerk. It's larger, so it's only drawn with while one of them is on.
    private let supple = Mutex<(isMade: Bool, coat: Coat?)>((false, nil))
    /// What it wears out there. Made when somebody is about to dance, because most people never do.
    private let library: any MTLLibrary
    private let suit = Mutex<(isMade: Bool, space: Space?)>((false, nil))
    /// Light, dust and confetti of the dance. Without the noise in the emblems there are none.
    let effects: EffectsRenderer?
    private let fields: [any MTLRenderPipelineState]
    /// The bar of the limbo, made the first time somebody asks for it.
    private let limbo = Mutex<(isMade: Bool, bar: Bar?)>((false, nil))
    private let depth, readDepth, noDepth: any MTLDepthStencilState

    /// What each aura is made of besides its field, in the order of CompanionGenre.
    /// `strands` are drawn as crisp ribbons, `glows` of them also shine in the field.
    private static let auras: [(field: String, strands: Int, glows: Int, motes: Int, inFront: Bool)] = [
        ("smoke", 0, 0, 34, true), ("shock", 4, 4, 0, true), ("voice", 0, 0, 72, false), ("stave", 5, 5, 11, true),
        ("storm", 0, 14, 22, true), ("fire", 0, 0, 84, true), ("mirror", 0, 0, 0, false), ("aurora", 0, 0, 60, false),
        ("wings", 0, 0, 64, false), ("meadow", 67, 67, 7, true), ("sun", 0, 0, 61, false)
    ]

    /// The same Juju in the light of a world, and what it only has out there.
    private struct Space: @unchecked Sendable {
        let shadow, console, glass, collar, puff, mote: any MTLRenderPipelineState
        let coat, supple: Coat
    }

    /// The body and its fur, also in the light of an aura or of a dance. There are no auras in space.
    private struct Coat: @unchecked Sendable {
        let solid, nap, warmSolid, warmNap: any MTLRenderPipelineState
        let litSolid, litNap: (any MTLRenderPipelineState)?

        init(_ library: any MTLLibrary, inSpace: Bool = false, poses: Bool = false) throws {
            let (surface, pile, colour) = inSpace ? ("spaceSurfaceVertex", "spacePileVertex", "spaceSurfaceColour") : ("surfaceVertex", "pileVertex", "surfaceColour")
            func body(lit: Bool = false, warmed: Bool = false) throws -> any MTLRenderPipelineState { try pipeline(library, surface, colour, lit: lit, warmed: warmed, poses: poses) }
            func fur(lit: Bool = false, warmed: Bool = false) throws -> any MTLRenderPipelineState { try pipeline(library, pile, colour, blends: true, lit: lit, warmed: warmed, poses: poses) }
            (solid, nap, warmSolid, warmNap) = try (body(), fur(), body(warmed: true), fur(warmed: true))
            (litSolid, litNap) = inSpace ? (nil, nil) : try (body(lit: true), fur(lit: true))
        }
    }

    private struct Bar: @unchecked Sendable { let pole, fire, spark, pool, candle: any MTLRenderPipelineState }
    private var bar: Bar? {
        limbo.withLock { limbo in
            if !limbo.isMade {
                func pipeline(_ part: String, blends: Bool = true) throws -> any MTLRenderPipelineState {
                    try Self.pipeline(library, "limbo::\(part)Vertex", "limbo::\(part)Colour", blends: blends)
                }
                limbo = (true, try? Bar(pole: pipeline("pole", blends: false), fire: pipeline("fire"), spark: pipeline("spark"), pool: pipeline("pool"), candle: pipeline("candle")))
            }
            return limbo.bar
        }
    }

    private struct Mesh {
        let data: any MTLBuffer
        let firstRoot, roots, firstIndex, indices: Int

        init(_ url: URL, device: any MTLDevice) throws {
            let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
            guard bytes.count >= 16, bytes.starts(with: "MAI4".utf8) else { throw Failure.invalidModel }
            let vertices = bytes.word(at: 4)
            (indices, roots) = (bytes.word(at: 8), bytes.word(at: 12))
            firstRoot = 16 + 16 * vertices
            firstIndex = firstRoot + 16 * roots
            guard vertices > 0, vertices <= 65536, indices.isMultiple(of: 3), indices > 0,
                  firstIndex + indices * 2 == bytes.count else { throw Failure.invalidModel }
            let buffer = bytes.withUnsafeBytes { raw in
                device.makeBuffer(bytes: raw.baseAddress!, length: raw.count, options: .storageModeShared)
            }
            guard let buffer else { throw Failure.metal }
            data = buffer
        }

        /// The vertices around the nose, before anything has moved.
        var face: [SIMD4<Float>] {
            let halves = data.contents().advanced(by: 16).bindMemory(to: SIMD4<Float16>.self, capacity: (firstRoot - 16) / 8)
            return stride(from: 0, to: (firstRoot - 16) / 8, by: 2).map { SIMD4<Float>(halves[$0]) }
                .filter { $0.z > 0.16 && abs($0.x) < 0.14 && abs($0.y - 0.378) < 0.19 }
        }
    }

    private static func pipeline(_ library: any MTLLibrary, _ vertex: String, _ fragment: String, blends: Bool = false, lit: Bool = false, warmed: Bool = false, poses: Bool = false) throws -> any MTLRenderPipelineState {
        let p = MTLRenderPipelineDescriptor()
        let constants = MTLFunctionConstantValues()
        constants.setConstantValue([lit], type: .bool, index: 0)
        constants.setConstantValue([warmed], type: .bool, index: 1)
        constants.setConstantValue([poses], type: .bool, index: 2)
        p.vertexFunction = try library.makeFunction(name: "stereo::" + vertex, constantValues: constants)
        p.fragmentFunction = try library.makeFunction(name: "stereo::" + fragment, constantValues: constants)
        p.rasterSampleCount = samples
        p.depthAttachmentPixelFormat = .depth32Float
        let colour = p.colorAttachments[0]!
        colour.pixelFormat = format
        if blends {
            colour.isBlendingEnabled = true
            colour.destinationRGBBlendFactor = .oneMinusSourceAlpha
            colour.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
        return try library.device.makeRenderPipelineState(descriptor: p)
    }

    /// Takes a while the first time, so it's best called ahead. Without its suit Juju dances as it does at home.
    @concurrent func dress() async -> Bool { worn != nil }
    var hasSuit: Bool { suit.withLock { $0.space != nil } }

    /// Makes the larger shaders ahead, so that the first of those moves doesn't have to wait for them.
    @concurrent func warmUp() async { _ = stretched }
    private var stretched: Coat? {
        supple.withLock { supple in
            if !supple.isMade { supple = (true, try? Coat(library, poses: true)) }
            return supple.coat
        }
    }

    private var worn: Space? {
        suit.withLock { suit in
            if !suit.isMade { suit = (true, try? Self.tailor(library)) }
            return suit.space
        }
    }

    /// Entries of their own, so that the shaders of a room stay what they were, to the last bit.
    private static func tailor(_ library: any MTLLibrary) throws -> Space {
        func pipeline(_ vertex: String, _ fragment: String, blends: Bool = false, poses: Bool = false) throws -> any MTLRenderPipelineState {
            try Self.pipeline(library, vertex, fragment, blends: blends, poses: poses)
        }
        return try Space(shadow: pipeline("spaceShadowVertex", "spaceShadowColour", blends: true), console: pipeline("spaceDeckVertex", "spaceDeckColour"),
                         glass: pipeline("glassVertex", "glassColour", blends: true), collar: pipeline("collarVertex", "collarColour"),
                         puff: pipeline("puffVertex", "puffColour", blends: true), mote: pipeline("moteOnFur", "moteOnFurColour", blends: true, poses: true),
                         coat: Coat(library, inSpace: true), supple: Coat(library, inSpace: true, poses: true))
    }

    init(device: any MTLDevice, library: any MTLLibrary, stereoURL: URL, chirpURL: URL) throws {
        self.device = device
        guard let queue = device.makeCommandQueue() else { throw Failure.metal }
        self.queue = queue
        stereo = try Mesh(stereoURL, device: device)
        chirp = try Mesh(chirpURL, device: device)
        self.library = library
        func pipeline(_ vertex: String, _ fragment: String, blends: Bool = false) throws -> any MTLRenderPipelineState {
            try Self.pipeline(library, vertex, fragment, blends: blends)
        }
        deck = try Turntable(device: device)
        console = try pipeline("deckVertex", "deckColour")
        let url = stereoURL.deletingLastPathComponent().appendingPathComponent("emblems.pack")
        emblems = try? Emblems(url, device: device, queue: queue)
        relief = try pipeline("reliefVertex", "reliefColour")
        sheet = try pipeline("sheetVertex", "sheetColour", blends: true)
        strand = try pipeline("strandVertex", "strandColour", blends: true)
        mote = try pipeline("moteVertex", "moteColour", blends: true)
        func layer(_ vertex: String, _ fragment: String, blends: Bool = false) throws -> any MTLRenderPipelineState {
            let p = MTLRenderPipelineDescriptor()
            p.vertexFunction = library.makeFunction(name: "stereo::" + vertex)
            p.fragmentFunction = library.makeFunction(name: "stereo::" + fragment)
            for i in 0..<2 {
                let colour = p.colorAttachments[i]!
                colour.pixelFormat = Self.format
                colour.isBlendingEnabled = blends
                colour.rgbBlendOperation = .max
                colour.alphaBlendOperation = .max
            }
            return try device.makeRenderPipelineState(descriptor: p)
        }
        fields = try Self.auras.map { try layer("canvasVertex", $0.field + "Field") }
        bloom = try layer("bloomVertex", "bloomColour", blends: true)
        shadow = try pipeline("shadowVertex", "shadowColour", blends: true)
        coat = try Coat(library)
        let trunk = TrunkShape(points: stereo.face, device: device, queue: queue, library: library) ?? .none
        effects = emblems.flatMap { try? EffectsRenderer(device: device, library: library, noise: $0.noise, trunk: trunk) }
        // Every fibre blends over the coat. A transparent tip must not occlude
        // its neighbours, but the body and solid accents still hide the far side.
        guard let depth = device.makeDepthState(.less, writes: true), let readDepth = device.makeDepthState(.less, writes: false),
              let noDepth = device.makeDepthState(.always, writes: false) else { throw Failure.metal }
        (self.depth, self.readDepth, self.noDepth) = (depth, readDepth, noDepth)
    }

    /// Paint the aura at half size first. The coat then reads it as light.
    private func paint(_ field: AuraField, _ index: Int, _ s: inout CompanionScene, noise: any MTLTexture, commands: any MTLCommandBuffer) {
        guard let e = commands.makeRenderCommandEncoder(descriptor: field.pass) else { return }
        e.setRenderPipelineState(fields[index])
        e.setVertexBytes(&s, length: MemoryLayout<CompanionScene>.stride, index: 1)
        e.setFragmentBytes(&s, length: MemoryLayout<CompanionScene>.stride, index: 1)
        e.setFragmentTexture(noise, index: 0)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        if Self.auras[index].glows > 0 {
            e.setRenderPipelineState(bloom)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: Self.auras[index].glows * 30)
        }
        e.endEncoding()
        commands.makeMipmaps(of: Self.auras[index].inFront ? [field.back, field.front] : [field.back])
    }

    /// Without `aura`, a picture to paint in, the emblem stays hidden.
    /// `effects` are drawn right here on the main stage. In Dance with me they have layers of their own.
    /// `around` is how many pixels more the picture has on every side of Juju's square, for the fire of the limbo.
    func encode(_ scene: CompanionScene, pixels: Float, around: Float = 0, share: Float = 1, aura: AuraField? = nil,
                glow: DanceEffects.Glow = .init(), effects picture: EffectsPicture? = nil,
                into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) {
        let mesh = scene.move.x > 0 ? chirp : stereo
        var s = scene
        // Juju is as large as ever in a picture with more room.
        let space = s.space.isOn ? worn : nil, floats = space != nil, own = floats ? pixels / s.space.margin : pixels
        s.ground.w = 1.68 / own
        // Juju stays on the same pixels in a larger picture. See scale() in Companion.h.
        let more = around / pixels
        s.ahead.w = 2 * more
        let theme = Int(s.emblem.x) - 1
        let field = s.emblem.y > 0.006 && theme >= 0 && pixels >= 96 && !floats ? aura : nil
        if let field, let emblems {
            s.aura.w = Self.auras[theme].inFront ? 1 : 0
            paint(field, theme, &s, noise: emblems.noise, commands: commands)
        }
        guard let e = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        let length = MemoryLayout<CompanionScene>.stride
        e.setVertexBytes(&s, length: length, index: 1)
        e.setFragmentBytes(&s, length: length, index: 1)
        if floats {
            e.setVertexBytes(&s.space, length: MemoryLayout<SpaceLight>.stride, index: 4)
            e.setFragmentBytes(&s.space, length: MemoryLayout<SpaceLight>.stride, index: 4)
        }
        e.setRenderPipelineState(space?.shadow ?? shadow)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        func surroundings(_ layer: EffectsRenderer.Layer) {
            guard let picture, let effects, pixels >= 96 else { return }
            e.setDepthStencilState(layer == .back ? noDepth : readDepth)
            var frame = DanceFrame()
            (frame.left, frame.right, frame.bottom, frame.top) = (-more, 1 + more, -more, 1 + more)
            effects.draw(picture, layer, in: frame, lines: pixels + 2 * around, inScene: true, into: e)
            e.setVertexBytes(&s, length: length, index: 1)
            e.setFragmentBytes(&s, length: length, index: 1)
        }
        surroundings(.back)
        // The bar of the limbo costs nothing until there is one.
        let burns = s.barFrom.w > 0, bar = (burns || s.wick.w + s.bend.w > 0) && emblems != nil ? bar : nil
        var margin = floats ? s.space.margin : 1
        func burn(_ part: any MTLRenderPipelineState, _ depth: any MTLDepthStencilState, _ kind: MTLPrimitiveType, _ vertices: Int, _ count: Int = 1) {
            e.setRenderPipelineState(part)
            e.setDepthStencilState(depth)
            e.setVertexBytes(&margin, length: 4, index: 2)
            e.setFragmentTexture(emblems?.noise, index: 0)
            e.drawPrimitives(type: kind, vertexStart: 0, vertexCount: vertices, instanceCount: count)
        }
        if let bar, burns { burn(bar.pool, noDepth, .triangleStrip, 4) }
        let isWarm = field == nil && (glow.isOn || bar != nil)
        if isWarm {
            var warmth = Warmth(glow, in: s.space)
            e.setVertexBytes(&warmth, length: MemoryLayout<Warmth>.stride, index: 3)
        }
        e.setDepthStencilState(depth)
        if let field {
            e.setVertexTexture(field.back, index: 0)
            e.setVertexTexture(field.front, index: 1)
        }
        let ears = s.forms.z > 0.03
        let wings = s.gesture.w > 0.03 || s.move.x == 0 && s.leftHalf.w > 0.62
        let fan = s.rump.z > 0.03
        func pair(_ index: Int, vertices: Int) {
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertices, instanceCount: 2, baseInstance: index)
        }
        let coat = s.isReshaped ? space?.supple ?? stretched ?? coat : space?.coat ?? coat
        e.setRenderPipelineState(isWarm ? coat.warmSolid : field == nil ? coat.solid : coat.litSolid ?? coat.solid)
        e.setVertexBuffer(mesh.data, offset: 16, index: 0)
        e.drawIndexedPrimitives(type: .triangle, indexCount: mesh.indices, indexType: .uint16,
                                indexBuffer: mesh.data, indexBufferOffset: mesh.firstIndex)
        // Two hemispheres per part, sampled on the grid in spherePoint.
        let grid = 48 * 36 * 6
        if ears { pair(1, vertices: grid) }
        if wings { pair(3, vertices: grid) }
        if fan { e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: grid, instanceCount: 7, baseInstance: 11) }
        if s.voice.x * s.orbs.x > 0.50 { pair(5, vertices: grid) }
        let walks = s.sneakers.x > 0.02
        if walks { pair(9, vertices: grid) }
        if walks, s.move.x == 0 { pair(7, vertices: grid) }
        if let bar, burns { burn(bar.pole, depth, .triangle, 64 * 14 * 6) }

        let helmetPipelines = s.space.hasHelmet ? space : nil
        /// The wall of the bubble behind Mai, or the one in front.
        func helmet(_ space: Space, near: Bool) {
            var far: Float = near ? 0 : 1
            e.setRenderPipelineState(space.glass)
            e.setDepthStencilState(readDepth)
            e.setFrontFacing(.counterClockwise)
            e.setCullMode(near ? .back : .front)
            e.setFragmentBytes(&far, length: 4, index: 5)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 60 * 24 * 6)
            e.setCullMode(.none)
        }
        if let space = helmetPipelines {
            e.setRenderPipelineState(space.collar)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 84 * 18 * 6)
            helmet(space, near: false)
        }

        // Half of an aura hangs behind Mai, the other half passes in front.
        func surround(near: Bool) {
            guard let field else { return }
            let kind = Self.auras[theme]
            if !near || kind.inFront {
                e.setDepthStencilState(near ? noDepth : readDepth)
                e.setRenderPipelineState(sheet)
                e.setFragmentTexture(near ? field.front : field.back, index: 0)
                e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }
            e.setDepthStencilState(readDepth)
            var span = SIMD2<UInt32>(120, near ? 1 : 0)
            e.setVertexBytes(&span, length: 8, index: 2)
            if kind.strands > 0 {
                e.setRenderPipelineState(strand)
                e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: Int(span.x + 1) * 2, instanceCount: kind.strands)
            }
            if kind.motes > 0 {
                e.setRenderPipelineState(mote)
                e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: kind.motes)
            }
        }
        surround(near: false)
        if let emblems, let field {
            let item = emblems.pieces[theme]
            e.setDepthStencilState(depth)
            e.setRenderPipelineState(relief)
            e.setFragmentTexture(field.back, index: 0)
            e.setVertexBuffer(emblems.buffer, offset: item.vertices, index: 0)
            e.drawIndexedPrimitives(type: .triangle, indexCount: item.count, indexType: .uint16,
                                    indexBuffer: emblems.buffer, indexBufferOffset: item.indices)
        }
        if s.deck.x > 0.001 {
            e.setDepthStencilState(depth)
            e.setRenderPipelineState(space?.console ?? console)
            e.setVertexBuffer(deck.data, offset: 0, index: 0)
            e.drawIndexedPrimitives(type: .triangle, indexCount: deck.count, indexType: .uint16,
                                    indexBuffer: deck.data, indexBufferOffset: deck.indexOffset)
        }
        // Below 120 pixels the whole pile is less than one pixel long.
        let count = Int(Float(mesh.roots) * min(1, max(0, (own - 120) / 680)) * share * (floats ? 0.90 : 1))
        if count > 0 {
            e.setDepthStencilState(readDepth)
            e.setRenderPipelineState(isWarm ? coat.warmNap : field == nil ? coat.nap : coat.litNap ?? coat.nap)
            e.setVertexBuffer(mesh.data, offset: mesh.firstRoot, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: count * 3)
            if ears { pair(1, vertices: (count / 9) * 3) }
            if wings { pair(3, vertices: (count / 16) * 3) }
            if walks, s.move.x == 0 { pair(9, vertices: (count / 20) * 3) }
            if fan { e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: (count / 24) * 3, instanceCount: 7, baseInstance: 11) }
        }
        surround(near: true)
        if let bar, burns {
            burn(bar.fire, readDepth, .triangle, 12 * 10 * 6)
            // The waterfall only when it's on.
            burn(bar.spark, readDepth, .triangleStrip, 4, s.fire.x > 1 && s.fire.y == 1 ? 290 : 90)
        }
        if let bar, s.wick.w + s.bend.w > 0 { burn(bar.candle, readDepth, .triangleStrip, 4) }
        if let space, own >= 96 {
            e.setDepthStencilState(readDepth)
            var roots = UInt32(mesh.roots)
            e.setRenderPipelineState(space.mote)
            e.setVertexBuffer(mesh.data, offset: mesh.firstRoot, index: 0)
            e.setVertexBytes(&roots, length: 4, index: 5)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 22)
            e.setRenderPipelineState(space.puff)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 3 * 14 + 26)
        }
        if let space = helmetPipelines { helmet(space, near: true) }
        surroundings(.front)
        e.endEncoding()
    }
}

private extension Data {
    func word(at offset: Int) -> Int { withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self))) } }
}

extension MTLDevice {
    func makeDepthState(_ compare: MTLCompareFunction, writes: Bool) -> (any MTLDepthStencilState)? {
        let d = MTLDepthStencilDescriptor()
        (d.depthCompareFunction, d.isDepthWriteEnabled) = (compare, writes)
        return makeDepthStencilState(descriptor: d)
    }
}

extension MTLCommandBuffer {
    func makeMipmaps(of textures: [any MTLTexture]) {
        guard let blit = makeBlitCommandEncoder() else { return }
        for texture in textures { blit.generateMipmaps(for: texture) }
        blit.endEncoding()
    }
}

/// Mirrors Warmth in Companion.h.
private struct Warmth {
    var dye, power: SIMD4<Float>
    /// In space the floor glows in the hue of the world, and less, because it isn't the only light any more.
    init(_ glow: DanceEffects.Glow, in space: SpaceLight) {
        let hue = SIMD3(space.hue.x, space.hue.y, space.hue.z), gone = space.shade.w
        let light = gone > 0 ? glow.genre.light + ((hue / max(0.001, hue.max())).squareRoot() - glow.genre.light) * gone : glow.genre.light
        dye = SIMD4(light, Float(glow.clock.truncatingRemainder(dividingBy: 1024)))
        power = SIMD4(glow.warmth * (1 - 0.45 * gone), glow.flash, glow.wind, 0)
    }
}

/// The picture of an aura at half size, with a layer behind Mai and one in front.
/// A surface keeps one only while an emblem is out.
final class AuraField {
    let back, front: any MTLTexture
    let pass = MTLRenderPassDescriptor()

    init?(_ device: any MTLDevice, pixels: Int) {
        // A small surface can afford full size, and needs it to keep a flame sharp.
        let side = min(720, max(min(pixels, 480), pixels / 2))
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: CompanionRenderer.format, width: side, height: side, mipmapped: true)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        guard let back = device.makeTexture(descriptor: d), let front = device.makeTexture(descriptor: d) else { return nil }
        (self.back, self.front) = (back, front)
        for (i, layer) in [back, front].enumerated() {
            pass.colorAttachments[i].texture = layer
            pass.colorAttachments[i].loadAction = .dontCare
            pass.colorAttachments[i].storeAction = .store
        }
    }
}

/// Baked by assets/companion/emblems/export.py. All offsets are bytes.
private struct Emblems {
    struct Piece {
        let vertices, indices, count: Int
    }
    let buffer: any MTLBuffer
    let noise: any MTLTexture
    let pieces: [Piece]

    init(_ url: URL, device: any MTLDevice, queue: any MTLCommandQueue) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let count = CompanionGenre.allCases.count - 1
        let header = 16 * (1 + count)
        guard data.count >= header, data.starts(with: "MIE2".utf8) else { throw CompanionRenderer.Failure.invalidModel }
        let side = data.word(at: 8), tile = data.word(at: 12)
        guard data.word(at: 4) == count, side == 256, tile >= header, tile + side * side * 8 == data.count else {
            throw CompanionRenderer.Failure.invalidModel
        }
        pieces = try (0..<count).map { i in
            let start = 16 * (i + 1)
            let v = data.word(at: start), indices = data.word(at: start + 4), n = data.word(at: start + 8)
            guard v >= header, v.isMultiple(of: 16), indices > v, indices.isMultiple(of: 16),
                  n > 0, n.isMultiple(of: 3), indices + 2 * n <= tile
            else { throw CompanionRenderer.Failure.invalidModel }
            return Piece(vertices: v, indices: indices, count: n)
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Unorm, width: side, height: side, mipmapped: true)
        d.storageMode = .shared
        d.usage = .shaderRead
        let mesh = data.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: tile, options: .storageModeShared) }
        guard let mesh, let noise = device.makeTexture(descriptor: d), let commands = queue.makeCommandBuffer() else { throw CompanionRenderer.Failure.metal }
        data.withUnsafeBytes {
            noise.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0,
                          withBytes: $0.baseAddress! + tile, bytesPerRow: side * 8)
        }
        commands.makeMipmaps(of: [noise])
        commands.commit()
        (buffer, self.noise) = (mesh, noise)
    }
}

/// A single indexed mesh shared by both DJs. The platter, crossfader and
/// paws have separate local origins, so all moving parts use the same draw.
private struct Turntable {
    let data: any MTLBuffer
    let indexOffset: Int
    let count: Int

    private struct Vertex {
        var point: SIMD4<Float>
        var normal: SIMD4<Float>
    }

    private enum Finish: Int { case shell, rubber, steel, record, enamel, black }
    private enum Part: Int { case base, platter, fader, left, right }

    private struct Mesh {
        var vertices: [Vertex] = []
        var indices: [UInt16] = []

        // Sweep a closed, rounded perimeter, stitching adjacent rows.
        mutating func ring(first: Bool, count: Int, vertex: (Int) -> Vertex) {
            let start = vertices.count
            for i in 0..<count {
                vertices.append(vertex(i))
                if !first {
                    let a = UInt16(start + i), b = UInt16(start + (i + 1) % count)
                    let c = a - UInt16(count), d = b - UInt16(count)
                    indices.append(a); indices.append(b); indices.append(d)
                    indices.append(d); indices.append(c); indices.append(a)
                }
            }
        }

        // Local +y is up from the deck and +z is toward the crowd.
        mutating func block(_ center: SIMD3<Float>, _ size: SIMD3<Float>, _ corner: Float,
                            _ finish: Finish, part: Part = .base, turn: Float = 0, segments: Int = 6) {
            let half = size * 0.5
            let lip = min(0.014, min(half.y, corner) * 0.84)
            let radial = SIMD2(half.x - corner, half.z - corner)
            let x = SIMD3(cos(turn), 0, sin(turn)), z = SIMD3(-sin(turn), 0, cos(turn))
            let up = SIMD3<Float>(0, 1, 0)
            for row in 0...9 {
                let top = row >= 5
                let t = Float(min(3, max(-3, top ? row - 5 : row - 4))) * Float.pi / 6
                let height = (top ? 1 : -1) * (half.y - lip) + lip * sin(t)
                let cap = row == 0 || row == 9
                ring(first: row == 0, count: segments * 4) { i in
                    let q = i / segments
                    let a = (Float(q) + Float(i % segments) / Float(segments - 1)) * Float.pi / 2
                    let r = cos(a) * x + sin(a) * z
                    let offset = (q == 0 || q == 3 ? radial.x : -radial.x) * x + (q < 2 ? radial.y : -radial.y) * z
                    let p = center + height * up + (cap ? .zero : offset + (corner - lip + lip * cos(t)) * r)
                    let n = cap ? (top ? up : -up) : r * cos(t) + up * sin(t)
                    return Vertex(point: SIMD4(p, Float(finish.rawValue)), normal: SIMD4(n, Float(part.rawValue)))
                }
            }
        }

        mutating func paw(_ part: Part) {
            for j in 0...16 {
                let a = Float.pi * (Float(j) / 16 - 0.5)
                ring(first: j == 0, count: 32) { i in
                    let t = Float.pi * Float(i) / 16
                    let axis = SIMD3(cos(a) * cos(t), sin(a), cos(a) * sin(t))
                    let size = SIMD3<Float>(0.092, 0.062, 0.105)
                    return Vertex(point: SIMD4(axis * size, Float(Finish.enamel.rawValue)),
                                  normal: SIMD4(simd_normalize(axis / size), Float(part.rawValue)))
                }
            }
        }
    }

    init(device: any MTLDevice) throws {
        var m = Mesh()
        m.vertices.reserveCapacity(7500)
        m.indices.reserveCapacity(39000)
        m.block([0,-0.064,0], [1.046,0.058,0.556], 0.085, .rubber)
        m.block([0,-0.026,0], [1.066,0.066,0.576], 0.09, .shell)
        m.block([-0.215,0.018,0], [0.525,0.033,0.525], 0.2625, .steel, segments: 18)
        m.block([-0.215,0.039,0], [0.50,0.015,0.50], 0.25, .record, part: .platter, segments: 24)
        m.block([-0.215,0.054,0], [0.032,0.023,0.032], 0.016, .steel)

        // Counterweight and bent tonearm with a tiny coloured cartridge.
        m.block([0.081,0.039,-0.181], [0.089,0.066,0.089], 0.0445, .black)
        m.block([0.081,0.081,-0.181], [0.062,0.028,0.062], 0.031, .steel)
        m.block([0.058,0.079,-0.049], [0.026,0.025,0.289], 0.013, .steel, turn: 0.18)
        m.block([0.001,0.079,0.113], [0.026,0.025,0.099], 0.013, .steel, turn: 0.932)
        m.block([-0.044,0.065,0.136], [0.071,0.044,0.042], 0.014, .enamel, turn: -0.5)

        for i in 0..<3 {
            let x = Float(i) * 0.102 + 0.198
            m.block([x,0.037,-0.162], [0.076,0.062,0.076], 0.038, .rubber)
            m.block([x,0.069,-0.162], [0.074,0.014,0.074], 0.037, .steel)
        }
        m.block([0.291,0.012,0.139], [0.33,0.014,0.036], 0.018, .black)
        m.block([0.291,0.036,0.139], [0.069,0.046,0.129], 0.017, .rubber, part: .fader)
        m.paw(.left)
        m.paw(.right)
        count = m.indices.count
        indexOffset = m.vertices.count * MemoryLayout<Vertex>.stride
        guard let buffer = device.makeBuffer(length: indexOffset + count * 2, options: .storageModeShared) else {
            throw CompanionRenderer.Failure.metal
        }
        m.vertices.withUnsafeBytes { bytes in buffer.contents().copyMemory(from: bytes.baseAddress!, byteCount: bytes.count) }
        let offset = indexOffset
        m.indices.withUnsafeBytes { bytes in buffer.contents().advanced(by: offset).copyMemory(from: bytes.baseAddress!, byteCount: bytes.count) }
        data = buffer
    }
}
