/// One world, as people know it. `all` is made by research/space/bench/ship.sh.
struct SpaceWorld: Identifiable, Hashable, Sendable {
    /// The name of its shaders.
    let id: String
    let name: String
    /// What it's for, in words.
    let music: String
    let ground: String
    /// How much it shows of the copies the dancer leaves behind, 0 to 1.
    let echoes: Float
    /// Deep, body, accent, glow and spark, linear.
    let colours: [SIMD3<Float>]

    static func named(_ id: String) -> SpaceWorld? { all.first { $0.id == id } }
    /// For music nobody knows yet.
    static let unknown = named("stardust") ?? all[0]

    /// Which one Ground.metal draws.
    var floor: Float { Float(["none", "glass", "water", "dust", "grid"].firstIndex(of: ground) ?? 1) }
}
