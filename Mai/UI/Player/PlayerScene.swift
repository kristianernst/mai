import CoreGraphics
import Metal
import simd

/// One frame, as plain values. The main actor fills it in and the render queue
/// draws it, so neither waits for the other. Equal frames are not drawn again.
struct PlayerScene: Equatable, Sendable {
    /// A disc anywhere in the picture.
    struct Disc: Equatable, Sendable {
        var id = 0
        var item = PlayerCatalog.defaultDisc.id
        var place = matrix_identity_float4x4
        var angle: Float = 0
        var speed: Float = 0
        var time: Float = 0
        var opacity: Float = 1
        var wobble: Float = 0
        var age: Float = 10
        var coda: Float = 0
        /// Song position on this disc, which the sand garden and the like draw.
        var progress: Float = 0
        /// Stylus in the disc's own space, and whether it touches.
        var needle = SIMD4<Float>(2, 0, 0, 0)
        var cover: CoverID?
        var oldCover: CoverID?
        var coverMix: Float = 1
        var song: UInt64 = 0
        /// 0 is an uncoloured cast, 1 the real thing. In between the colour is arriving.
        var reveal: Float = 1
        var sound = SIMD4<Float>.zero   // loud, kick, seconds since landing, seconds since lift
        /// How far it is being pulled apart on the way out.
        var pull: Float = 0
        /// Beats so far, which decides where lightning strikes, and how bright it and the strike at the needle are.
        var beat: Float = 0
        var flash = SIMD2<Float>.zero
        /// Radius the needle has reached, in the sand.
        var groove: Float = 1
        /// Whoever is on it and moves on their own, and where that is on the disc.
        var rider = matrix_identity_float4x4
        var riderAt = SIMD2<Float>(9, 9)
    }

    typealias CoverID = UInt64

    var discs: [Disc] = []
    /// Anything besides discs. The app has nothing here. See `PlayerSet`.
    var set: SetBox?
    var camera = PlayerCamera()
    var tint = SIMD3<Float>(1, 0.6, 0.3)    // Linear
    var night: Float = 0
    var time: Float = 0
    var loud: Float = 0
    var kick: Float = 0
    /// Points over which the picture lets go at the edge of the view.
    var edge: Float = 0
    /// Marks a frame that must be drawn although nothing in it moved, such as after loading.
    var revision = 0

    /// A stable number for a song, so its record always has the same grooves.
    /// FNV-1a, because Swift's own hash changes with every launch.
    static func seed(_ song: String?) -> UInt64 {
        (song ?? "").utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }
}

/// Things around the discs, with their own lamps. Only the turntable, which the app
/// doesn't use, has any. It lives in its own folder and nothing here depends on it.
protocol PlayerSet: Sendable {
    func isSame(as other: any PlayerSet) -> Bool
    func light(_ frame: inout GPUFrame, scene: PlayerScene, models: [String: PlayerModel])
    func draw(inFront: Bool, scene: PlayerScene, models: [String: PlayerModel], renderer: PlayerRenderer, encoder: any MTLRenderCommandEncoder)
}

struct SetBox: Equatable, Sendable {
    let set: any PlayerSet
    static func == (a: SetBox, b: SetBox) -> Bool { a.set.isSame(as: b.set) }
}

/// A long lens. Discs are looked at from straight above.
struct PlayerCamera: Equatable, Sendable {
    var size = SIMD2<Float>(1, 1)       // Points, bleed included
    var target = SIMD3<Float>(0, 0, 0)
    var elevation: Float = .pi / 2
    var yaw: Float = 0
    var scale: Float = 100              // Points per unit at the target
    var distance: Float = 14

    var direction: SIMD3<Float> {
        SIMD3(sin(yaw) * cos(elevation), -cos(yaw) * cos(elevation), sin(elevation))
    }

    var eye: SIMD3<Float> { target + direction * distance }

    private var axes: (right: SIMD3<Float>, up: SIMD3<Float>) {
        let right = SIMD3<Float>(cos(yaw), sin(yaw), 0)
        return (right, cross(direction, right))
    }

    var matrix: simd_float4x4 {
        let (right, up) = axes, back = direction, eye = eye
        let view = simd_float4x4(rows: [SIMD4(right, -dot(right, eye)), SIMD4(up, -dot(up, eye)), SIMD4(back, -dot(back, eye)), SIMD4(0, 0, 0, 1)])
        // Reversed depth keeps precision where a disc meets the mat.
        let near: Float = 4, far: Float = 60
        let x = 2 * distance * scale / size.x, y = 2 * distance * scale / size.y
        let lens = simd_float4x4(rows: [SIMD4(x, 0, 0, 0), SIMD4(0, y, 0, 0), SIMD4(0, 0, near / (far - near), far * near / (far - near)), SIMD4(0, 0, -1, 0)])
        return lens * view
    }

    /// Where a point in the room lands, in points from the top left of the view.
    func project(_ point: SIMD3<Float>) -> SIMD2<Float> {
        let p = matrix * SIMD4(point, 1)
        return SIMD2(p.x / p.w * 0.5 + 0.5, 0.5 - p.y / p.w * 0.5) * size
    }

    /// Move and scale so that these points just fill `frame`, given in points of the view.
    mutating func fit(_ points: [SIMD3<Float>], in frame: CGRect) {
        let (right, up) = axes
        let want = SIMD2(Float(frame.midX), Float(frame.midY)), room = SIMD2(Float(frame.width), Float(frame.height))
        for _ in 0..<5 {
            let seen = points.map(project)
            let low = seen.reduce(SIMD2(repeating: .infinity)) { simd_min($0, $1) }, high = seen.reduce(SIMD2(repeating: -.infinity)) { simd_max($0, $1) }
            let miss = (low + high) / 2 - want
            target += (right * miss.x - up * miss.y) / scale
            scale *= (room / simd_max(high - low, SIMD2(repeating: 1))).min()
        }
    }

    /// The point at a given height under a finger.
    func floor(at point: SIMD2<Float>, height: Float) -> SIMD3<Float> {
        let (right, up) = axes
        let d = (point - size / 2) / (scale * distance)
        let ray = -direction + right * d.x - up * d.y
        let t = (height - eye.z) / ray.z
        return eye + ray * t
    }
}

extension simd_float4x4 {
    static func shift(_ v: SIMD3<Float>) -> simd_float4x4 {
        var m = matrix_identity_float4x4
        m.columns.3 = SIMD4(v, 1)
        return m
    }

    static func turn(_ angle: Float, _ axis: SIMD3<Float>) -> simd_float4x4 {
        simd_float4x4(simd_quatf(angle: angle, axis: axis))
    }

    static func size(_ s: Float) -> simd_float4x4 { simd_float4x4(diagonal: SIMD4(s, s, s, 1)) }
}
