import Foundation

/// Keeps space affordable for as long as somebody dances. On a busy or a hot phone it gets simpler, and it never goes away.
/// First fewer pictures, because the camera has no more than 30 a second. Then fewer details. At the end one drawing of
/// a world serves for two or three pictures, while the dancer still moves in every one of them.
struct SpaceBudget: Equatable, Sendable {
    /// 1 for every detail, 0 for the fewest.
    private(set) var level: Float = 1
    /// As many pictures as the camera has, instead of twice as many.
    private(set) var isHalved = false
    /// How many pictures share one drawing of the world, 1 to 3.
    var keeps: Int { max(own, least) }
    private var own = 1, least = 1
    private var cost = 0.0, strain = 0.0

    func shouldDraw(after elapsed: Double, newPicture: Bool) -> Bool {
        newPicture || elapsed >= (isHalved ? 1.0 / 31 : 1.0 / 61)
    }

    /// `view.w` for the shaders.
    var quality: Float { 0.4 + 0.6 * min(1, max(0, (level - 0.35) / 0.55)) }
    /// How much of their usual width and height the worlds are drawn at. It moves in steps too small to see.
    var share: Float { 0.72 + 0.28 * min(1, max(0, (level - 0.25) / 0.5)) }
    /// The same for the page they end up on. Even the smallest is finer than what the camera sees.
    var sharpness: CGFloat { [1, 0.8, 0.66][keeps - 1] }
    /// Juju and the light around it need the rest of the frame.
    var limit: Double { isHalved ? 0.0160 : 0.0080 }

    static func cap(_ warmth: EffectsBudget.Warmth, saver: Bool) -> Float {
        let cap: Float = switch warmth {
        case .cool: 1
        case .fair: 0.8
        case .serious: 0.4
        case .critical: 0.1
        }
        return saver ? min(cap, 0.5) : cap
    }

    /// `seconds` is what the last picture took on the GPU, 0 before the first. `dt` is the time since the last call, so a
    /// screen with twice the frames changes nothing.
    mutating func adjust(after seconds: Double, warmth: EffectsBudget.Warmth, saver: Bool, dt: Double) {
        let dt = min(0.1, max(0, dt)), step = Float(dt)
        cost += (min(seconds, 0.05) - cost) * (1 - exp(-dt * 5))
        if cost > limit { level = max(0, level - 0.72 * step) } else if cost < limit * 0.55 { level = min(1, level + 0.12 * step) }
        level = min(level, Self.cap(warmth, saver: saver))
        // Half of the pictures is half of the heat. Back again only with plenty of room, or it would change every second.
        if warmth != .cool || saver || level < 0.25 { isHalved = true } else if level > 0.5 { isHalved = false }
        least = switch warmth {
        case .cool, .fair: 1
        case .serious: 2
        case .critical: 3
        }
        // Everything else is left out already. A second of that is enough, and ten good ones to go back.
        if level < 0.02, cost > limit { strain = max(0, strain) + dt } else if cost < limit * 0.4 { strain = min(0, strain) - dt / 10 } else { strain = 0 }
        if strain >= 1, own < 3 { (own, strain) = (own + 1, 0) } else if strain <= -1, own > 1 { (own, strain) = (own - 1, 0) }
        strain = min(1, max(-1, strain))
    }
}
