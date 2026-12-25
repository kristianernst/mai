import simd

/// Everything there is to draw in one frame. The screen and the film use the same one,
/// so the clip has every spark where it was.
struct EffectsPicture: Sendable {
    var genre = CompanionGenre.unmarked
    var traces = [DanceEffects.Trace](), heat = SIMD2<Float>.zero, trunk = TrunkTrail()
    var glow = DanceEffects.Glow()
    var clock = 0.0, beats = 0.0
    var juju = EffectsPlace(), face = SIMD4<Float>(-9, -9, 0.01, 0.01)
    /// Nobody else on the main stage.
    var person: Person?
    /// How dark the room is, 0 to 1.
    var night: Float = 0
    /// How many particles there may be, 0 to 1.
    var amount: Float = 1
    /// Everything fades with the dancer.
    var presence: Float = 1

    struct Person: Sendable {
        var place: EffectsPlace, face: SIMD4<Float>
        var limbs: [SIMD4<Float>], thickness: Float
        var hands: (HandTrail, HandTrail), size: Float
        /// When the picture on screen was taken, on the camera's clock.
        var time: Double
        /// How long the mirror takes to show what the camera sees.
        static let mirror = 0.05

        init(_ dancer: Dancer, _ light: DancerLight, time: Double, isGentle: Bool = false) {
            place = EffectsPlace(of: dancer)
            face = SIMD4(dancer.head.x, dancer.head.y, dancer.headSize * 0.64, dancer.headSize * 0.80)
            (limbs, thickness, hands, self.time) = (light.limbs, light.thickness, light.hands, time)
            size = isGentle ? 0 : 0.075 * place.unit
        }
    }

    init() {}

    init(_ effects: DanceEffects, genre: CompanionGenre, juju: EffectsPlace, scene: CompanionScene) {
        (self.genre, traces, heat, trunk, glow, clock) = (genre, effects.traces, effects.heat, effects.trunk, effects.glow, effects.clock)
        self.juju = juju
        // Eyes and cheeks, wherever the head is right now.
        let q = scene.transform * SIMD4(0, -0.02, 0.40, 1), at = juju.point(SIMD3(q.x, q.y, q.z))
        face = SIMD4(at.x, at.y, 0.36 * juju.unit, 0.24 * juju.unit)
    }

    var isEmpty: Bool { presence < 0.01 || (traces.isEmpty && heat.max() < 0.02 && trunk.isEmpty && !hasTrails) }
    private var hasTrails: Bool { person.map { !paths(of: $0, at: $0.time).isEmpty } ?? false }

    func paths(of person: Person, at time: Double) -> [[SIMD4<Float>]] {
        guard person.size > 0 else { return [] }
        return [person.hands.0, person.hands.1].compactMap { $0.path(at: time, size: person.size) }
    }
}

extension DanceEffects.Trace {
    /// Quads for the full programme.
    var pieces: Int {
        switch kind {
        case .takeOff: 12
        case .land: 40
        case .stomp: 32
        case .spin: 26
        case .helicopter: 48
        case .slide: 26
        case .drop: 64
        case .clap: 24
        case .wave: 14
        case .cheer: 68
        case .freeze: 56
        case .pose: 9
        case .rain: 140
        }
    }
    var marksTheFloor: Bool { [.takeOff, .land, .stomp, .drop, .helicopter, .slide, .spin].contains(kind) }
}

/// Keeps the light affordable. A warm phone gets fewer particles long before it stutters.
struct EffectsBudget: Equatable, Sendable {
    /// 1 for everything, less for fewer particles.
    private(set) var amount: Float = 1
    /// Most of the cost is in the pixels of the two layers. Light is soft enough to be drawn coarser.
    private(set) var isCoarse = false
    private var cost = 0.0

    enum Warmth: Sendable { case cool, fair, serious, critical }

    static func limit(_ warmth: Warmth, saver: Bool) -> Float {
        let limit: Float = switch warmth {
        case .cool: 1
        case .fair: 0.75
        case .serious: 0.45
        case .critical: 0.2
        }
        return saver ? min(limit, 0.5) : limit
    }

    /// `seconds` is what the last frame of it took on the GPU.
    mutating func adjust(after seconds: Double, warmth: Warmth, saver: Bool) {
        cost += (seconds - cost) * 0.08
        let limit = Self.limit(warmth, saver: saver)
        if cost > 0.0020 { amount = max(0.2, amount - 0.01) } else if cost < 0.0013 { amount = min(1, amount + 0.004) }
        amount = min(amount, limit)
        // Only go back once there's plenty of room, or it would change every second.
        if amount < 0.7 { isCoarse = true } else if amount == 1 { isCoarse = false }
    }
}
