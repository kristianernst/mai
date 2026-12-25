import simd

/// One frame, as plain values. The main actor fills it in and the render queue
/// draws it, so neither waits for the other.
struct PlayerScene: Sendable {
    struct Disc: Sendable {
        var id = 0
        var item = PlayerCatalog.defaultDisc.id
        var place = matrix_identity_float4x4
        var angle: Float = 0
        var opacity: Float = 1
        var cover: CoverID?
        var oldCover: CoverID?
        var coverMix: Float = 1
        /// Whoever is on it and moves on their own, and where that is on the disc.
        var rider = matrix_identity_float4x4
        var riderAt = SIMD2<Float>(9, 9)
    }

    typealias CoverID = UInt64

    var discs: [Disc] = []
    var camera = PlayerCamera()
    var tint = SIMD3<Float>(1, 0.6, 0.3)    // Linear
    var night: Float = 0
    var time: Float = 0
}

/// A long lens, straight above the middle of the disc.
struct PlayerCamera: Sendable {
    var size = SIMD2<Float>(1, 1)       // Points, bleed included
    var scale: Float = 100              // Points per unit, which is the radius of a disc
    private static let distance: Float = 14, focus: Float = 0.06

    var eye: SIMD3<Float> { [0, 0, Self.focus + Self.distance] }

    var matrix: simd_float4x4 {
        // Reversed depth keeps precision where a label meets its disc.
        let near: Float = 4, far: Float = 60, zoom = 2 * Self.distance * scale / size
        let lens = simd_float4x4(rows: [SIMD4(zoom.x, 0, 0, 0), SIMD4(0, zoom.y, 0, 0), SIMD4(0, 0, near / (far - near), far * near / (far - near)), SIMD4(0, 0, -1, 0)])
        return lens * .shift(-eye)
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
}
