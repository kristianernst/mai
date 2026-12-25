import XCTest
import simd
@testable import Mai

/// The bar burns, so nothing of Juju may ever touch it. Measured on the real model, in every frame.
final class DanceLimboTests: XCTestCase {
    func testNothingOfJujuGoesThroughTheBar() throws {
        for character in CompanionLook.Character.allCases {
            let model = try Model(character)
            for (tempo, side, sways) in [(70.0, Float(1), false), (100, -1, true), (128, 1, true), (170, -1, false)] {
                let near = nearest(model, tempo: tempo / 60, side: side) { partner, time in
                    if sways { (partner.sway, partner.crouch, partner.twist) = (Float(sin(time * 2.7)), Float(max(0, sin(time * 1.9))), Float(sin(time * 1.1))) }
                }
                XCTAssertGreaterThan(near.gap, 0.008, "\(character) at \(tempo) BPM comes too close, \(near.count) of 16 counts in. Lean back further or hang the bar higher.")
                // And it's still a limbo, not a walk under a bridge.
                XCTAssertLessThan(near.gap, 0.05, "\(character) at \(tempo) BPM")
            }
        }
    }

    /// A jump, a spin or another move can come at any moment. Then the bar has to be gone before Juju gets up.
    func testTheBarGetsOutOfTheWayWhenSomethingElseComesUp() throws {
        for character in CompanionLook.Character.allCases {
            let model = try Model(character)
            for (i, reply) in [DancePartner.Reply.jump, .spin, .step(.cartwheel), .step(.limbo), .step(.worm), .step(.cWalk)].enumerated() {
                for cut in stride(from: 3.0 + Double(i) * 0.08, to: 13, by: 0.48) {
                    let near = nearest(model, tempo: 2, side: 1, from: cut, until: cut + 1.5) { partner, time in
                        if time >= cut / 16 * Self.length { partner.cue = .init(id: 2, reply: reply, side: -1) }
                    }
                    XCTAssertGreaterThan(near.gap, 0, "\(character), \(reply) after \(cut) of 16 counts")
                }
            }
        }
    }

    func testWithoutALimboThereIsNoBar() {
        for step in CompanionStep.allCases where step != .limbo {
            act(.step(step), .stereo, seconds: 2) { scene, _ in
                XCTAssertEqual(scene.barFrom.w + scene.wick.w, 0, "\(step)")
                XCTAssertEqual(scene.bend, .zero, "\(step)")
            }
        }
        // With Reduce Motion it only leans back.
        let calm = scenes({ partner, time in
            partner.isGentle = true
            if time >= 1 { partner.cue = .init(id: 1, reply: .follow(.limbo)) }
        })
        XCTAssertEqual(calm.map(\.barFrom.w).max(), 0)
        XCTAssertGreaterThan(calm.map(\.bend.x).max()!, 0.2)
        XCTAssertLessThan(calm.map(\.ground.y).max()!, 0.02)
    }

    // MARK: - Measuring

    /// How long the limbo takes at 120 beats a minute.
    private static let length = Double(CompanionStep.limbo.beats(at: 2)) / 2

    private func nearest(_ model: Model, tempo: Double, side: Float, from start: Double = 0, until end: Double = 16, _ change: (inout DancePartner, Double) -> Void) -> (gap: Float, count: Double) {
        var rig = CompanionRig(), partner = DancePartner(), near = (gap: Float(9), count: 0.0)
        let length = Double(CompanionStep.limbo.beats(at: Float(tempo))) / tempo
        for i in 0..<Int((1 + end / 16 * length) * 60) {
            let time = Double(i) / 60 - 1
            (partner.beats, partner.tempo, partner.energy) = (64 + time * tempo, Float(tempo), 0.5)
            if time >= 0 { partner.cue = .init(id: 1, reply: .step(.limbo), side: side) }
            change(&partner, time)
            var frame = CompanionFrame()
            (frame.time, frame.isPlaying, frame.partner) = (time + 1, true, partner)
            let scene = rig.step(frame, look: CompanionLook(character: model.isBird ? .chirp : .stereo))
            guard scene.barFrom.w > 0.02, time / length * 16 >= start else { continue }
            let gap = model.gap(to: scene)
            if gap < near.gap { near = (gap, time / length * 16) }
        }
        return near
    }

    /// Every fortieth point of the mesh, moved the way shape() and arch() in Companion.metal do it, and bend() in Spine.h.
    private struct Model {
        let isBird: Bool
        private var points = [(rest: SIMD3<Float>, material: Int)]()

        init(_ character: CompanionLook.Character) throws {
            isBird = character == .chirp
            let here = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Mai/Resources/Companion/\(character.rawValue).pack")
            let data = try Data(contentsOf: Bundle.main.url(forResource: character.rawValue, withExtension: "pack") ?? here)
            data.withUnsafeBytes { raw in
                for i in stride(from: 0, to: Int(raw.loadUnaligned(fromByteOffset: 4, as: UInt32.self)), by: 40) {
                    func half(_ k: Int) -> Float { Float(raw.loadUnaligned(fromByteOffset: 16 + 16 * i + 2 * k, as: Float16.self)) }
                    points.append((SIMD3(half(0), half(1), half(2)), Int(half(7).rounded())))
                }
            }
        }

        func gap(to scene: CompanionScene) -> Float {
            func xyz(_ v: SIMD4<Float>) -> SIMD3<Float> { SIMD3(v.x, v.y, v.z) }
            let from = xyz(scene.barFrom), way = xyz(scene.barTo) - from
            return points.reduce(9) { near, point in
                let q = place(point.rest, point.material, scene), u = min(1, max(0, simd_dot(q - from, way) / simd_length_squared(way)))
                return min(near, simd_distance(q, from + u * way) - LimboBar.radius)
            }
        }

        private func place(_ rest: SIMD3<Float>, _ material: Int, _ s: CompanionScene) -> SIMD3<Float> {
            func act(_ m: simd_float4x4, _ p: SIMD3<Float>) -> SIMD3<Float> { let q = m * SIMD4(p, 1); return SIMD3(q.x, q.y, q.z) }
            func smooth(_ x: Float) -> Float { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }
            let foot = rest.x < 0 ? s.left : s.right
            if material == 2 { return act(foot, rest) }
            let size = SIMD3<Float>(1 + 0.34 * s.body.x, 1 - s.body.x, 1 + 0.34 * s.body.x)
            var p = rest * size
            if s.bend.x > 0 {
                let on = material == 0 ? nil : material == 1 ? SIMD3<Float>(rest.x < 0 ? -0.56 : 0.56, 0.492, 0.035) : SIMD3(0, 0.529, 0.36)
                let c = (on ?? rest) * size * SIMD3(1 + 0.12 * s.bend.y, 1 + 0.10 * s.bend.y, 1 - s.bend.y), radius = 0.7 / s.bend.x
                let a = s.bend.x * min(1, max(0, (c.y - 0.2) / 0.7)), along = SIMD3(0, cos(a), -sin(a)), front = SIMD3(0, sin(a), cos(a))
                p = SIMD3(c.x, min(c.y, 0.2), 0) + radius * SIMD3(0, sin(a), cos(a) - 1) + max(0, c.y - 0.9) * along + c.z * front
                if let on {
                    let d = (rest - on) * size, fold = material == 3 ? 1.25 * smooth((s.bend.y - 0.10) / 0.40) : 0
                    p += SIMD3(d.x, 0, 0) + along * (d.y * cos(fold) - d.z * sin(fold)) + front * (d.y * sin(fold) + d.z * cos(fold))
                }
            }
            var q = act(s.transform, p - SIMD3(0, 0.52, 0))
            func bent() -> SIMD3<Float> {
                guard s.flex.x > 0 else { return q }
                let on = material == 0 ? nil : material == 1 ? SIMD3<Float>(rest.x < 0 ? -0.56 : 0.56, 0.492, 0.035) : SIMD3(0, 0.529, 0.40), at = s.bent(act(s.root.inverse, q), riding: on).columns.3
                return SIMD3(at.x, at.y, at.z)
            }
            guard !isBird, material == 0, rest.y < 0.56 else { return bent() }
            let a = smooth((abs(rest.x) - 0.073) / 0.196), b = smooth((rest.y - 0.032) / 0.528), inner = act(s.middle, rest), outer = act(foot, rest)
            // On legs all three lobes are tucked up.
            let base = inner + (outer + (inner - outer) * s.sneakers.x - inner) * a
            q = base + (q - base) * b
            return bent()
        }
    }
}
