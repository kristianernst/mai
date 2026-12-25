import Foundation
import simd

/// What each disc does around itself: the strand of cheese, the splash, the bolt.
/// Its surface is its shader's business. This is everything that leaves the surface.
extension PlayerScene {
    /// Light added to the picture. Kinds: 0 halo, 1 glint, 2 a dash of spectrum, 3 a drop.
    struct Glow: Equatable, Sendable {
        var at = SIMD3<Float>.zero
        var size: Float = 0.1
        var color = SIMD3<Float>.zero
        var aspect: Float = 1
        var turn: Float = 0
        var kind: Float = 0
        var isFlat = false
    }

    /// Something thin between two points. Kinds: 0 soft matter, 1 lightning.
    struct Strand: Equatable, Sendable {
        var from = SIMD3<Float>.zero, to = SIMD3<Float>.zero
        var thickness = SIMD2<Float>(0.01, 0.01)
        var color = SIMD4<Float>.one
        var sag: Float = 0
        var waist: Float = 1
        var kind: Float = 0
        var seed: Float = 0
    }

    /// Places the duck. It paddles to stay where it is while the pool turns under
    /// it, so it always has the current in its face. When the music stops there is
    /// no current, and it drifts on and looks up at you.
    static func ride(_ disc: inout Disc, turning: Float) {
        guard disc.item == "deep-end" else { return }
        let calm = max(0, min(1, 1 - turning)), t = disc.time
        let around = -2.35 + 0.55 * calm + 0.05 * sin(t * 0.7), r: Float = 0.69 + 0.012 * sin(t * 1.1)
        let upstream = around + .pi / 2, toYou: Float = -1.35
        let heading = upstream + (toYou - upstream) * calm * 0.9 + 0.10 * sin(t * 1.7)
        let bob = 0.006 * sin(t * 2.3) + disc.wobble * 0.035
        let at = SIMD3<Float>(cos(around) * r, sin(around) * r, 0.080 - 0.012 + bob)
        disc.rider = disc.place * .shift(at) * .turn(heading, [0, 0, 1]) * .turn(0.05 * sin(t * 2.3 + 1) + disc.wobble * 0.35, [0, 1, 0]) * .turn(0.06 * sin(t * 1.9), [1, 0, 0])
        let a = disc.angle
        disc.riderAt = [cos(a) * at.x - sin(a) * at.y, sin(a) * at.x + cos(a) * at.y]
    }

    /// Drops thrown up when the needle breaks the surface, and a few that fall from it afterwards.
    private mutating func splash(_ disc: Disc, touch: PlayerMotion.Touch?) {
        guard let player else { return }
        let t = disc.sound.z, tip = player.stylus.xyz
        if t < 0.62, disc.age > 0.3 {
            for i in 0..<11 {
                let k = Float(i), a = k * 2.399, speed = 0.34 + 0.22 * abs(sin(k * 1.7)), up = 1.05 + 0.55 * abs(sin(k * 2.9))
                let z = up * t - 2.9 * t * t
                guard z > -0.005 else { continue }
                glows.append(Glow(at: tip + [cos(a) * speed * t, sin(a) * speed * t, z], size: 0.017 - 0.009 * abs(sin(k * 3.3)), color: SIMD3(0.75, 0.95, 1.0) * (0.55 + 0.45 * (1 - night)), kind: 3))
            }
        }
        let lift = disc.sound.w
        if lift > 0.10, lift < 0.95 {
            for i in 0..<3 {
                let s = lift - 0.12 - 0.20 * Float(i)
                guard s > 0 else { continue }
                let z = tip.z - 3.2 * s * s
                guard z > Float(PlayerDeck.mat) + 0.080 else { continue }
                glows.append(Glow(at: [tip.x, tip.y, z], size: 0.012, color: SIMD3(0.75, 0.95, 1.0) * 0.8, kind: 3))
            }
        }
    }

    /// Lightning flickers. It never fades like a lamp.
    static func strike(_ disc: inout Disc, beats: Int) {
        guard disc.item == "southerly" else { return }
        disc.beat = Float(beats % 997)
        let kick = disc.sound.y, land = disc.sound.z
        let flicker = 0.62 + 0.38 * sin(disc.time * 74) * sin(disc.time * 47)
        let bolt = land < 0.42 ? pow(max(0, 1 - land / 0.42), 1.6) * (0.6 + 0.4 * sin(land * 95)) : 0
        disc.flash = [disc.needle.w * kick * kick * flicker * 1.5, bolt * 2.2]
    }

    /// The sea finds the highest metal around.
    private mutating func bolt(_ disc: Disc) {
        guard let player, disc.sound.z < 0.20, disc.age > 0.3 else { return }
        let tip = player.stylus.xyz + [0, 0, 0.03], t = disc.sound.z, seed = Float(Int(t * 32)) + disc.beat
        let a = seed * 2.4, from = tip + [cos(a) * 0.30, sin(a) * 0.30, -0.045]
        let glow = pow(1 - t / 0.20, 0.7)
        strands.append(Strand(from: from, to: tip, thickness: [0.0035, 0.0055], color: SIMD4(0.62, 0.76, 1.0, glow), waist: 0.8, kind: 1, seed: seed))
        strands.append(Strand(from: tip + [-0.22 * cos(a + 1), 0.22 * sin(a), -0.05], to: tip, thickness: [0.002, 0.004], color: SIMD4(0.62, 0.76, 1.0, glow * 0.7), waist: 0.8, kind: 1, seed: seed + 5))
        glows.append(Glow(at: tip, size: 0.34, color: SIMD3(0.45, 0.62, 1.0) * glow * 0.9))
    }

    mutating func perform(_ disc: Disc, touch: PlayerMotion.Touch?, sinceLift: Float) {
        switch disc.item {
        case "margherita": pullCheese(disc, touch: touch, sinceLift: sinceLift)
        case "deep-end": splash(disc, touch: touch)
        case "southerly": bolt(disc)
        case "brilliant": scatter(disc)
        default: break
        }
    }

    /// Slips of split light, thrown out over the deck and the room. They turn with
    /// the stone and flare on the beat. A sweep of them answers the needle.
    private mutating func scatter(_ disc: Disc) {
        guard let player else { return }
        let still = max(0.16, min(1, abs(disc.speed) / 3)), land = max(0, 1 - disc.sound.z / 0.7)
        let power = disc.opacity * (0.30 * still + 1.15 * disc.sound.y + 1.0 * land * land) * (1 - 0.75 * disc.coda)
        guard power > 0.02 else { return }
        let c = disc.place.columns.3.xyz
        for i in 0..<34 {
            let k = Float(i), h = fract(k * 0.7548), g = fract(k * 0.5698), j = fract(k * 0.3819)
            let a = k * 2.39996 - disc.angle, r = 1.12 + 1.05 * h * h + 0.12 * land
            // A facet has the lamp for a moment, then loses it.
            let on = pow(max(0, sin(a * 2 + g * 6.28 + 0.4 * disc.time)), 2.2)
            guard on > 0.03 else { continue }
            let at = SIMD3(c.x + cos(a) * r, c.y + sin(a) * r, 0)
            let local = at - player.place.xyz
            // On the deck where there is deck, on the floor where there isn't.
            let onDeck = local.x < 1.64 && local.x > 0 && abs(local.y) < 1.01
            let z = onDeck ? Float(PlayerDeck.deck) + 0.003 : 0.002
            glows.append(Glow(at: [at.x, at.y, z], size: 0.016 + 0.018 * g, color: SIMD3(repeating: power * on * (0.55 + 0.45 * j) * (onDeck ? 0.62 : 0.85)),
                              aspect: 3.0 + 3.6 * h, turn: a + 0.5 * (g - 0.5), kind: 2, isFlat: true))
        }
        // A few glints on the stone itself.
        for i in 0..<5 {
            let k = Float(i), a = k * 1.2566 + 0.9 - disc.angle * 0.5, r = 0.56 + 0.38 * fract(k * 0.618)
            let on = pow(max(0, sin(disc.angle * 3 + k * 2.1)), 14) * (0.5 + 1.3 * disc.sound.y)
            guard on > 0.05 else { continue }
            glows.append(Glow(at: c + [cos(a) * r, sin(a) * r, 0.16], size: 0.17, color: SIMD3(repeating: min(1.2, on)) * disc.opacity, turn: 0.25, kind: 1))
        }
    }

    /// The needle leaves the mozzarella, and the mozzarella minds.
    private mutating func pullCheese(_ disc: Disc, touch: PlayerMotion.Touch?, sinceLift t: Float) {
        guard let player, let touch, touch.disc == disc.id, t < 1.7 else { return }
        let a = Float(touch.angle) - disc.angle, r = Float(touch.radius)
        let foot = (disc.place * SIMD4(cos(a) * r, sin(a) * r, Float(touch.height) - 0.006, 1)).xyz
        let tip = player.stylus.xyz, length = simd_length(tip - foot), way = normalize(tip - foot)
        let color = SIMD4<Float>(0.92, 0.80, 0.56, 1)
        let side = normalize(cross(way, [0, 0, 1])) * 0.022
        for i in 0..<3 {
            // One good rope and two threads beside it that give up sooner.
            let k: Float = i == 0 ? 1 : 0.45, gives: Float = i == 0 ? 0 : 0.10 * Float(i)
            let offset = i == 0 ? .zero : side * (i == 1 ? 1 : -1.5)
            let from = foot + offset, isWhole = touch.snapped < 0 && length < 0.80 - gives * 2.4
            if isWhole {
                let thin = max(0.13, 1 - length * 1.5 - t * 0.35)
                strands.append(Strand(from: from, to: tip, thickness: [0.032 * k, 0.015 * k], color: color,
                                      sag: 0.045 * max(0, 1 - length * 2.6) + 0.03 * k * min(1, t * 1.6) * max(0, 1 - length * 2), waist: thin))
            } else {
                // Gone. Both ends spring back.
                let back = touch.snapped < 0 ? 1 : min(1, (t - Float(touch.snapped)) / 0.32)
                guard back < 1 else { continue }
                let left = pow(1 - back, 2)
                strands.append(Strand(from: from, to: from + (way * 0.24 + [0, 0, 0.03]) * left, thickness: [0.030 * k * (0.4 + 0.6 * left), 0.002], color: color, sag: 0.03 * back, waist: 0.8))
                strands.append(Strand(from: tip, to: tip + ([0, 0, -0.16] - way * 0.06) * left, thickness: [0.013 * k * left, 0.002], color: color, waist: 0.8))
            }
        }
    }
}

private func fract(_ x: Float) -> Float { x - x.rounded(.down) }
