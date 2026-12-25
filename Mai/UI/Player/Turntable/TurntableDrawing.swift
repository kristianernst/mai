import Metal
import simd

extension TurntableSet {
    /// Drawn over what is there without hiding what comes after.
    private static let airy: Set = ["Shadow", "BoardShadow", "Print", "Glass"]

    /// The studio the player was modelled in, and the arm that shades what it passes over.
    func light(_ frame: inout GPUFrame, scene: PlayerScene, models: [String: PlayerModel]) {
        let night = scene.night
        let rig = models.values.lazy.compactMap(\.info.rig).first ?? [:]
        func lamp(_ name: String) -> GPULight {
            // The board lies right under the side lamp, so turn it down there.
            rig[name].map { GPULight($0, night: night, gain: name == "side" && board != nil ? 0.25 : 1) } ?? GPULight()
        }
        frame.lights = (lamp("key"), lamp("sheen"), lamp("fill"), lamp("side"))
        frame.pilot = SIMD4(SIMD3<Float>(0.82, 0.92, 1.0) * pilot * (3.4 + 1.2 * night), pilot)
        frame.record = SIMD4(0.012, 0.012, 0.014, Float(PlayerDeck.mat))
        if let p = player {
            frame.place = p.place
            frame.needle = p.stylus
            let arm = Self.arm(p)
            func ends(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ r: Float) -> (SIMD4<Float>, SIMD4<Float>) {
                let s = p.place.w
                return (SIMD4((arm * SIMD4(a, 1)).xyz, r * s), SIMD4((arm * SIMD4(b, 1)).xyz, 0))
            }
            let pipe = ends([0, 0.20, 0], [0, -1.02, 0], 0.0225), head = ends([0, -1.05, -0.02], [0, -1.24, -0.03], 0.046)
            let weight = ends([0, 0.20, 0], [0, 0.31, 0], 0.085), tip = ends([0, -1.16, -0.060], [0, -1.25, -0.103], 0.016)
            frame.capsules = (pipe.0, pipe.1, head.0, head.1, weight.0, weight.1, tip.0, tip.1)
        }
        var covers = [SIMD4<Float>](repeating: .zero, count: 3)
        for (k, disc) in scene.discs.filter({ $0.opacity > 0.02 }).prefix(3).enumerated() {
            covers[k] = SIMD4(disc.place.columns.3.xyz, length(disc.place.columns.0.xyz) * min(1, disc.opacity * 1.5))
        }
        frame.covers = (covers[0], covers[1], covers[2])
        for disc in scene.discs where disc.age > 0 {
            let at = disc.place.columns.3.xyz, info = models[disc.item]?.info
            guard abs(at.x - frame.place.x) < 0.3, abs(at.y - frame.place.y) < 0.3 else { continue }
            frame.record = SIMD4(info?.average ?? SIMD3(repeating: 0.02), at.z + (info?.thickness ?? 0.02) * length(disc.place.columns.0.xyz))
        }
    }

    func draw(inFront: Bool, scene: PlayerScene, models: [String: PlayerModel], renderer gpu: PlayerRenderer, encoder: any MTLRenderCommandEncoder) {
        if !inFront {
            if let sleeve { draw(sleeve, scene, gpu, encoder) }
            if let board, let model = models["shelf"] { draw(board, model, gpu, encoder) }
        }
        if let player, let model = models[player.item] { draw(player, model, gpu, encoder, glass: inFront, pilot: pilot) }
        if inFront { glow(scene, gpu, encoder) }
    }

    static func arm(_ p: PlayerScene.Player) -> simd_float4x4 {
        base(p) * .shift(SIMD3<Float>(PlayerDeck.pivot)) * .turn(-p.swing, [0, 0, 1]) * .turn(p.pitch, [1, 0, 0])
    }

    static func base(_ p: PlayerScene.Player) -> simd_float4x4 { .shift(p.place.xyz) * .size(p.place.w) }

    func draw(_ p: PlayerScene.Player, _ model: PlayerModel, _ gpu: PlayerRenderer, _ encoder: any MTLRenderCommandEncoder, glass: Bool, pilot: Float) {
        let base = Self.base(p)
        for mesh in model.meshes {
            guard let finish = model.info.finishes?[mesh.material] ?? Self.floor[mesh.material] else { continue }
            let isGlass = finish.shader == "Glass"
            let isLid = mesh.node == "cover" || mesh.node == "hinges"
            guard isGlass == glass, !isLid || p.lidOpacity > 0.01 else { continue }
            var piece = GPUPiece(low: mesh.low, span: mesh.span, uv: mesh.uv, a: finish.color, b: finish.more)
            let pivot = model.pivots[mesh.node] ?? .zero
            switch mesh.node {
            case "platter": piece.model = base * .shift(pivot) * .turn(-p.platter, [0, 0, 1])
            case "yoke": piece.model = base * .shift(pivot) * .turn(-p.swing, [0, 0, 1])
            case "arm": piece.model = Self.arm(p); piece.b.y = 1
            case "volume": piece.model = base * .shift(pivot) * .turn(-p.volume, [0, 0, 1])
            case "switch": piece.model = base * .shift(pivot + [0, -0.031 + 0.062 * p.fast, 0])
            case "start": piece.model = base * .shift(pivot + [0, 0, -0.013 * p.key])
            case "cover": piece.model = base * .shift(pivot) * .turn(-p.lid, [1, 0, 0])
            default: piece.model = base * .shift(pivot)
            }
            switch finish.shader {
            case "Paint":
                guard let deck = model.info.deck else { continue }
                piece.b = deck.lamps
                piece.c = SIMD4(deck.sky, deck.pilot / 10, Float(PlayerDeck.deck), 0)
                piece.d = deck.box
                encoder.setFragmentTexture(model.textures["deckLamps"] ?? gpu.blank, index: 0)
                encoder.setFragmentTexture(model.textures["deckSky"] ?? gpu.blank, index: 1)
            case "Shadow":
                guard let floor = model.info.floor else { continue }
                piece.b = floor.lamps
                piece.d = floor.box
                encoder.setFragmentTexture(model.textures["floorLamps"] ?? gpu.blank, index: 0)
                encoder.setFragmentTexture(model.textures["floorSky"] ?? gpu.blank, index: 1)
            case "Print":
                piece.a.w = 0.86
                encoder.setFragmentTexture(model.textures["print"] ?? gpu.blank, index: 0)
            case "Lamp":
                piece.a = SIMD4(Float(PlayerDeck.lamp), Float(PlayerDeck.row), 0, 0)
                piece.b = SIMD4(pilot, 0.0245, 0.062, 0)
            case "Glass":
                piece.a.w = p.lidOpacity
                piece.b = SIMD4(1, mesh.low.z, 0, 0)
            case "Plain": piece.b = SIMD4(0.04, 1, 1, 0)
            default: break
            }
            let blends = Self.airy.contains(finish.shader)
            if glass {
                // The far walls first, then the near ones over them.
                encoder.setCullMode(.front)
                gpu.draw(mesh, &piece, finish.shader, blends: true, isAiry: Self.airy.contains(finish.shader), encoder)
                encoder.setCullMode(.back)
            }
            gpu.draw(mesh, &piece, finish.shader, blends: blends, isAiry: Self.airy.contains(finish.shader), encoder)
        }
        encoder.setCullMode(.none)
    }

    func draw(_ sleeve: PlayerScene.Sleeve, _ scene: PlayerScene, _ gpu: PlayerRenderer, _ encoder: any MTLRenderCommandEncoder) {
        typealias S = PlayerScene.Sleeve
        let covers = (gpu.texture(sleeve.cover), gpu.texture(sleeve.oldCover))
        var piece = GPUPiece(model: S.place, low: SIMD4(-S.side / 2, 0, 0, 0), span: SIMD4(S.side, S.side, 0, 0))
        piece.a = SIMD4(scene.tint, S.side)
        piece.b = SIMD4(covers.0 == nil ? 0 : sleeve.coverMix, covers.1 == nil ? 0 : 1, 0, 0)
        encoder.setFragmentTexture(covers.0 ?? gpu.blank, index: 0)
        encoder.setFragmentTexture(covers.1 ?? gpu.blank, index: 1)
        gpu.draw(gpu.square, &piece, "Sleeve", blends: true, isAiry: false, encoder)
    }

    /// The same tile again and again, with an end turned to each side.
    func draw(_ board: PlayerScene.Board, _ model: PlayerModel, _ gpu: PlayerRenderer, _ encoder: any MTLRenderCommandEncoder) {
        typealias B = PlayerScene.Board
        let count = board.tiles.count, length = Float(count) * B.pitch / 2 + B.end
        let middle = board.at + SIMD3(Float(count - 1) * B.pitch / 2, 0, 0)
        var shade = GPUPiece(model: .shift(middle), low: SIMD4(-length - 0.4, -B.depth - 0.5, 0, 0), span: SIMD4(2 * length + 0.8, 2 * B.depth + 0.8, 0, 0))
        shade.a = SIMD4(0.13, 0.115, 0.12, 1)
        shade.d = SIMD4(length, B.depth, board.opacity, 0)
        gpu.draw(gpu.square, &shade, "BoardShadow", blends: true, isAiry: true, encoder)
        for i in -1...count {
            let isEnd = i < 0 || i == count
            let tile = min(max(i, 0), count - 1), at = board.at + SIMD3(Float(tile) * B.pitch, 0, 0)
            // Off to the side. Nobody would see it.
            for mesh in model.meshes where mesh.node == (isEnd ? "end" : "tile") {
                guard let finish = model.info.finishes?[mesh.material] else { continue }
                var piece = GPUPiece(low: mesh.low, span: mesh.span, uv: mesh.uv, a: finish.color, b: finish.more)
                piece.model = .shift(at) * (i < 0 ? .turn(.pi, [0, 0, 1]) : matrix_identity_float4x4)
                piece.c.x = 0.742
                piece.d = board.tiles[tile].above
                if finish.shader == "Lamp" {
                    piece.a = SIMD4(0.655, -0.700, 0, 0)
                    piece.b = SIMD4(board.tiles[tile].lamp, 0.0172, 0.0434, 0)
                }
                gpu.draw(mesh, &piece, finish.shader, blends: false, isAiry: Self.airy.contains(finish.shader), encoder)
            }
        }
    }

    /// The floor belongs to the app, so it has no finish of its own.
    static let floor = ["shadow": PlayerPack.Finish(shader: "Shadow", color: SIMD4(0.13, 0.115, 0.12, 0.72), more: .zero)]

    /// Things without a mesh of their own, drawn last because they add to what is there.
    func glow(_ scene: PlayerScene, _ gpu: PlayerRenderer, _ encoder: any MTLRenderCommandEncoder) {
        var strands = scene.strands.map { s in
            GPUStrand(a: SIMD4(s.from, s.thickness.x), b: SIMD4(s.to, s.thickness.y), color: s.color, shape: SIMD4(s.sag, s.waist, s.kind, s.seed))
        }
        if !strands.isEmpty, let pipeline = gpu.pipeline("Strand", blends: true) {
            encoder.setRenderPipelineState(pipeline)
            encoder.setDepthStencilState(gpu.seeThrough)
            encoder.setVertexBytes(&strands, length: MemoryLayout<GPUStrand>.stride * strands.count, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 48, instanceCount: strands.count)
        }

        var glows = scene.glows.map { g in
            GPUGlow(at: SIMD4(g.at, g.size), color: SIMD4(g.color, 0), shape: SIMD4(g.aspect, g.turn, g.kind, g.isFlat ? 1 : 0))
        }
        if let p = scene.player, scene.pilot > 0.01 {
            let at = p.place.xyz + SIMD3<Float>(Float(PlayerDeck.lamp), Float(PlayerDeck.row), Float(PlayerDeck.deck) + 0.02) * p.place.w
            let k = scene.pilot * (0.16 + 0.30 * scene.night)
            glows.append(GPUGlow(at: SIMD4(at, 0.24 * p.place.w), color: SIMD4(SIMD3<Float>(0.72, 0.88, 1.0) * k, 0), shape: SIMD4(0.8, 0, 0, 0)))
        }
        if let board = scene.board {
            for (i, tile) in board.tiles.enumerated() where tile.lamp > 0.01 {
                let at = board.at + SIMD3(Float(i) * PlayerScene.Board.pitch + 0.655, -0.700, 0.17)
                glows.append(GPUGlow(at: SIMD4(at, 0.17), color: SIMD4(SIMD3<Float>(0.72, 0.88, 1.0) * tile.lamp * (0.16 + 0.30 * scene.night), 0), shape: SIMD4(0.8, 0, 0, 0)))
            }
        }
        guard !glows.isEmpty, let pipeline = gpu.pipeline("Glow", blends: true) else { return }
        encoder.setRenderPipelineState(pipeline)
        // Clip units per room unit, so a glow keeps its size at any distance.
        var screen = SIMD4<Float>(2 * scene.camera.distance * scene.camera.scale / scene.camera.size.x,
                                  2 * scene.camera.distance * scene.camera.scale / scene.camera.size.y, 0, 0)
        encoder.setVertexBytes(&screen, length: 16, index: 3)
        // Light lying on something is hidden by what stands on it. A halo is in the eye.
        for (isFlat, depth) in [(true, gpu.seeThrough), (false, gpu.anywhere)] {
            let some = glows.filter { ($0.shape.w > 0.5) == isFlat }.prefix(60)
            guard !some.isEmpty else { continue }
            encoder.setDepthStencilState(depth)
            some.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 0) }
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: some.count)
        }
    }
}
