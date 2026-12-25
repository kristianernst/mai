import Metal
import simd

/// Draws an EffectsPicture. Behind Juju lies the floor with everything beyond it, in front
/// is what flies past. Immutable after loading.
final class EffectsRenderer: @unchecked Sendable {
    enum Layer: Float { case back, front }

    /// The pipelines for one kind of surface.
    private struct Brushes { let bit, ground, rise, wind, trail, rotor: any MTLRenderPipelineState }
    private let alone, together: Brushes
    private let noise: any MTLTexture
    let trunk: TrunkShape
    static let format = CompanionRenderer.format

    /// Mirrors Stage and Trace in Effects.metal.
    private struct Stage {
        var view = SIMD4<Float>.zero, mood = SIMD4<Float>.zero, layer = SIMD4<Float>.zero
        var faces = InlineArray<2, SIMD4<Float>>(repeating: SIMD4(-9, -9, 0.01, 0.01))
        var limbs = InlineArray<6, SIMD4<Float>>(repeating: SIMD4(repeating: -9))
    }
    private struct Mark { var time, look, frame, from, to: SIMD4<Float> }
    private struct Path { var look = SIMD4<Float>.zero, points = InlineArray<28, SIMD4<Float>>(repeating: .zero) }

    init(device: any MTLDevice, library: any MTLLibrary, noise: any MTLTexture, trunk: TrunkShape) throws {
        (self.noise, self.trunk) = (noise, trunk)
        func brushes(inScene: Bool) throws -> Brushes {
            func brush(_ vertex: String, _ fragment: String) throws -> any MTLRenderPipelineState {
                let p = MTLRenderPipelineDescriptor()
                p.vertexFunction = library.makeFunction(name: "stereo::effects::\(vertex)Vertex")
                p.fragmentFunction = library.makeFunction(name: "stereo::effects::\(fragment)Colour")
                if inScene { (p.rasterSampleCount, p.depthAttachmentPixelFormat) = (CompanionRenderer.samples, .depth32Float) }
                let colour = p.colorAttachments[0]!
                (colour.pixelFormat, colour.isBlendingEnabled) = (Self.format, true)
                (colour.destinationRGBBlendFactor, colour.destinationAlphaBlendFactor) = (.oneMinusSourceAlpha, .oneMinusSourceAlpha)
                return try device.makeRenderPipelineState(descriptor: p)
            }
            return try Brushes(bit: brush("bit", "bit"), ground: brush("ground", "ground"), rise: brush("rise", "rise"),
                               wind: brush("wind", "wind"), trail: brush("trail", "silk"), rotor: brush("rotor", "rotor"))
        }
        alone = try brushes(inScene: true)
        together = try brushes(inScene: false)
    }

    /// `frame` is the part of the room that's visible, `lines` how many pixels high it is.
    /// `time` is when the camera's picture was taken, if it isn't the one on screen.
    func draw(_ picture: EffectsPicture, _ layer: Layer, in frame: DanceFrame, lines: Float, time: Double? = nil, inScene: Bool = false, into e: any MTLRenderCommandEncoder) {
        guard !picture.isEmpty else { return }
        let brushes = inScene ? alone : together, corner = SIMD2(frame.left, frame.bottom), high = frame.height
        /// From heights of the camera's picture to heights of the view.
        func seen(_ p: SIMD2<Float>) -> SIMD2<Float> { (p - corner) / high }
        func ellipse(_ e: SIMD4<Float>) -> SIMD4<Float> { SIMD4(lowHalf: seen(e.lowHalf), highHalf: e.highHalf / high) }
        var stage = Stage()
        stage.view = SIMD4(frame.width / high, 1 / lines, picture.night, Float(picture.clock.truncatingRemainder(dividingBy: 1024)))
        stage.mood = SIMD4(Float(picture.genre.rawValue), Float(picture.beats.truncatingRemainder(dividingBy: 1024)), picture.presence, 0.32)
        stage.layer = SIMD4(layer.rawValue, picture.person == nil ? 0 : 1, (picture.person?.thickness ?? 0) / high, inScene ? 1 : 0)
        stage.faces[0] = picture.person.map { ellipse($0.face) } ?? SIMD4(-9, -9, 0.01, 0.01)
        stage.faces[1] = ellipse(picture.face)
        for (i, limb) in (picture.person?.limbs ?? []).prefix(6).enumerated() {
            stage.limbs[i] = SIMD4(lowHalf: seen(limb.lowHalf), highHalf: seen(limb.highHalf))
        }
        e.setVertexBytes(&stage, length: MemoryLayout<Stage>.stride, index: 0)
        e.setFragmentBytes(&stage, length: MemoryLayout<Stage>.stride, index: 0)
        e.setFragmentTexture(noise, index: 0)

        func set(_ mark: Mark) {
            var mark = mark
            e.setVertexBytes(&mark, length: MemoryLayout<Mark>.stride, index: 1)
            e.setFragmentBytes(&mark, length: MemoryLayout<Mark>.stride, index: 1)
        }
        func quad(_ brush: any MTLRenderPipelineState, _ mark: Mark) {
            e.setRenderPipelineState(brush)
            set(mark)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        func bits(_ mark: Mark, _ count: Int) {
            var count = UInt32(max(3, Float(count) * picture.amount * (inScene ? 0.45 : 1)))
            e.setRenderPipelineState(brushes.bit)
            set(mark)
            e.setVertexBytes(&count, length: 4, index: 2)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: Int(count))
        }
        func placed(_ place: EffectsPlace, _ owner: UInt32) -> SIMD4<Float> { SIMD4(lowHalf: seen(place.origin), highHalf: SIMD2(place.unit / high, Float(owner))) }
        func mark(_ t: DanceEffects.Trace) -> Mark {
            Mark(time: SIMD4(Float(picture.clock - t.born), t.progress, t.ended.map { Float(max(0, picture.clock - $0)) } ?? 0, t.strength),
                 look: SIMD4(Float(t.kind.rawValue), Float(t.genre.rawValue), Float(t.seed), t.side),
                 frame: placed(t.place, t.owner.rawValue), from: SIMD4(t.from, t.light), to: SIMD4(t.to, 0))
        }

        // Warm ground first, everything else happens on top of it. The person stands further
        // away than Juju, so all of their light is in the back layer.
        for (i, warmth) in [picture.heat.x, picture.heat.y].enumerated() where warmth > 0.02 && (i == 0 || layer == .back) {
            guard let place = i == 0 ? picture.juju : picture.person?.place else { continue }
            func hearth(_ side: Float) -> Mark {
                Mark(time: SIMD4(0, 0, 0, warmth), look: SIMD4(13, Float(picture.genre.rawValue), Float(31 + i * 60), side), frame: placed(place, UInt32(i)), from: .zero, to: .zero)
            }
            if layer == .back { quad(brushes.ground, hearth(1)) }
            if warmth > 0.5, layer == .back { quad(brushes.rise, hearth(1)) }
            if warmth > 0.5, layer == .front || i == 1 { quad(brushes.rise, hearth(-1)) }
            if warmth > 0.3 { bits(hearth(1), 28) }
        }
        if layer == .back, let wheel = picture.trunk.wheel {
            let centre = seen(picture.juju.origin + SIMD2(0, 0.10 * picture.juju.unit)), reach = SIMD2<Float>(1.04, 0.92) * (inScene ? 0.80 : 1) * picture.juju.unit / high
            quad(brushes.rotor, Mark(time: SIMD4(0, wheel.width, 0, wheel.speed), look: SIMD4(4, Float(picture.genre.rawValue), 0, wheel.side),
                                     frame: .zero, from: SIMD4(lowHalf: centre, highHalf: reach), to: SIMD4(wheel.angle, 0, 0, 0)))
        }
        let traces = picture.traces.filter { layer == .back ? $0.owner != .everybody : $0.owner != .person }
        if layer == .back { for t in traces where t.marksTheFloor { quad(brushes.ground, mark(t)) } }
        for t in traces where t.kind == .spin {
            e.setRenderPipelineState(brushes.wind)
            set(mark(t))
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 194, instanceCount: 2)
        }
        for t in traces { bits(mark(t), t.pieces) }

        func trail(_ points: [SIMD4<Float>], seed: Float) {
            var path = Path()
            path.look = SIMD4(Float(picture.genre.rawValue), seed, 0, 0)
            for (i, p) in points.prefix(28).enumerated() { path.points[i] = SIMD4(lowHalf: seen(p.lowHalf), highHalf: SIMD2(p.z / high, p.w)) }
            e.setRenderPipelineState(brushes.trail)
            e.setVertexBytes(&path, length: MemoryLayout<Path>.stride, index: 1)
            e.setFragmentBytes(&path, length: MemoryLayout<Path>.stride, index: 1)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 194)
        }
        guard layer == .front else {
            for (i, points) in (picture.person.map { picture.paths(of: $0, at: time ?? $0.time) } ?? []).enumerated() { trail(points, seed: Float(i * 3 + 1)) }
            return
        }
        if let points = picture.trunk.path(clock: picture.clock, place: picture.juju) {
            trail(points, seed: 7)
        }
    }
}

extension TrunkTrail {
    /// The way of the tip, in heights of the picture.
    func path(clock: Double, place: EffectsPlace) -> [SIMD4<Float>]? {
        guard points.count > 3, let last = points.last else { return nil }
        let count = HandTrail.count
        var path = [SIMD4<Float>](), length: Float = 0
        for i in 0..<count {
            let u = Double(i) / Double(count - 1), time = last.time - u * Self.lasts
            let j = max(1, points.firstIndex { $0.time >= time } ?? 1), a = points[j - 1], b = points[j]
            let k = Float(min(1, max(0, (time - a.time) / max(0.0001, b.time - a.time))))
            let at = place.point(a.at + (b.at - a.at) * k)
            if let before = path.last { length += simd_distance(SIMD2(before.x, before.y), at) }
            path.append(SIMD4(at.x, at.y, 0.075 * place.unit * DancePose.ramp(Float(u), -0.1, 0.12) * pow(1 - Float(u), 0.6), 1))
        }
        let light = DancePose.ramp(length / place.unit, 0.12, 0.7) * Float(exp(-(clock - last.time) * 8))
        guard light > 0.01 else { return nil }
        for i in path.indices { path[i].w = light }
        return path
    }
}
