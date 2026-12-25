import simd

/// A body that bends, at sixteen places from the shoes to the top of the head, or for Chirp from the tail to the beak.
/// All zero is how it stands. Sizes are logarithms, so halfway between two poses is halfway in every way.
struct Spine: Equatable, Sendable {
    typealias Row = SIMD16<Float>
    /// Radians forwards, to the side and around itself.
    var pitch = Row.zero, heading = Row.zero, twist = Row.zero
    var long = Row.zero, wide = Row.zero, deep = Row.zero
    /// The headphones, the beak and the wings, how deep it settles into the floor, and how much it's lying there.
    var head: Float = 0, weight: Float = 0, down: Float = 0
    /// How far up and back Chirp's shoes go to get behind the end of it, and how far they turn.
    var shoes = SIMD3<Float>.zero

    func blended(with other: Spine, _ k: Float) -> Spine {
        var s = self
        for part in [\Spine.pitch, \.heading, \.twist, \.long, \.wide, \.deep] as [WritableKeyPath<Spine, Row>] { s[keyPath: part] += (other[keyPath: part] - self[keyPath: part]) * k }
        for part in [\Spine.head, \.weight, \.down] as [WritableKeyPath<Spine, Float>] { s[keyPath: part] += (other[keyPath: part] - self[keyPath: part]) * k }
        s.shoes += (other.shoes - shoes) * k
        return s
    }

    /// The body where it's cut across: its middle, which way it goes from there, and its size.
    struct Slice {
        var at = SIMD3<Float>.zero, x = SIMD3<Float>(1, 0, 0), t = SIMD3<Float>(0, 1, 0), n = SIMD3<Float>(0, 0, 1), wide: Float = 1, deep: Float = 1

        /// The lowest point on its outline.
        func lowest(_ girth: SIMD2<Float>) -> SIMD3<Float> {
            let a = x * (wide * girth.x), b = n * (deep * girth.y), down = (a.y * a.y + b.y * b.y).squareRoot()
            return down > 1e-6 ? at - (a * a.y + b * b.y) / down : at
        }
    }

    /// The two of them as they stand, measured on the models. Only the first part of a body bends, the rest is a head and keeps its shape.
    struct Build {
        let bird: Bool
        var bends: Float { bird ? 0.50 : 0.36 }
        var length: Float { bird ? 1.00 : 1.05 }
        /// Half its width and half its depth.
        func girth(_ place: Float) -> SIMD2<Float> {
            if bird { return SIMD2(repeating: 0.475 * max(0.02, 1 - pow((place - 0.53) / 0.475, 2)).squareRoot()) }
            let v = 1 - min(1, place / 0.42)
            return SIMD2(0.59 - 0.13 * v * v * v, 0.36 - 0.23 * v * v - 0.12 * DancePose.ramp(place, 0.85, 1.05))
        }
    }

    /// Follows the angles from one end to the other, puts the front half of it where it was, and the lowest part on the floor.
    /// Four steps from one place to the next, and ten for the head.
    func slices(_ build: Build) -> [(slice: Slice, low: SIMD3<Float>)] {
        var all = [(slice: Slice, low: SIMD3<Float>)](), at = SIMD3<Float>.zero, before = SIMD3<Float>.zero, middle = SIMD4<Float>.zero, last: Float = 0
        all.reserveCapacity(71)
        for k in 0...70 {
            let place = k <= 60 ? build.bends * Float(k) / 60 : build.bends + (build.length - build.bends) * Float(k - 60) / 10
            let i = min(14, k / 4), u = min(1, Float(k) / 4 - Float(i))
            func value(_ row: Row) -> Float {
                let b = row[i], c = row[i + 1], a = i > 0 ? row[i - 1] : 2 * b - c, e = i < 14 ? row[i + 2] : 2 * c - b
                return b + 0.5 * u * (c - a + u * (2 * a - 5 * b + 4 * c - e + u * (3 * (b - c) + e - a)))
            }
            let p = value(pitch) + (build.bird ? .pi / 2 : 0), h = value(heading), w = value(twist), up = SIMD3<Float>(0, 1, 0)
            let ahead = SIMD3(sin(h), 0, cos(h)), side = SIMD3(ahead.z, 0, -ahead.x), belly = ahead * cos(p) - up * sin(p)
            var s = Slice()
            s.t = up * cos(p) + ahead * sin(p)
            (s.x, s.n) = (side * cos(w) + belly * sin(w), belly * cos(w) - side * sin(w))
            (s.wide, s.deep) = (exp(value(wide)), exp(value(deep)))
            let go = s.t * exp(value(long)), way = (before + go) * ((place - last) / 2)
            if k > 0 { at += way }
            // Whatever the tail does, the chest and the head stay where they are.
            if k > 30 { middle += SIMD4(at - way / 2, 1) * simd_length(way) }
            (before, last, s.at) = (go, place, at)
            var low = s.lowest(build.girth(place))
            // The shoes hang on the end of it.
            if build.bird, k == 3 { low.y = min(low.y, s.at.y + 0.08 * s.n.y - 0.07 - 0.07 * abs(s.t.y)) }
            all.append((s, low))
        }
        // Chirp stands on its feet, and its belly is a bit above them.
        let low = all.map(\.low.y).min()!, home = build.bird ? SIMD3<Float>(0, 0.075 * (1 - min(1, down)), 0.085) : .zero
        let move = SIMD3(home.x - middle.x / middle.w, home.y - low - weight, home.z - middle.z / middle.w)
        for k in all.indices { all[k].slice.at += move; all[k].low += move }
        return all
    }
}

extension CompanionScene {
    /// Mirrors slice() in Spine.h.
    private func slice(_ place: Float) -> Spine.Slice {
        let bird = move.x > 0, size = Spine.Build(bird: bird).bends, held = min(size, max(0, place)), f = held * 15 / size, i = min(14, Int(f)), k = f - Float(i)
        func value(_ v: InlineArray<16, SIMD4<Float>>) -> (SIMD4<Float>, SIMD4<Float>) {
            let b = v[i], c = v[i + 1], a = i > 0 ? v[i - 1] : 2 * b - c, e = i < 14 ? v[i + 2] : 2 * c - b
            let one = c - a, more = 2 * a - 5 * b, two = more + 4 * c - e, three = 3 * (b - c) + e - a
            return (b + 0.5 * k * (one + k * (two + k * three)), (0.5 * one + k * (two + 1.5 * k * three)) * (15 / size))
        }
        let (p, d) = value(spine), (q, _) = value(girth), up = SIMD3<Float>(0, 1, 0), ahead = SIMD3(sin(q.x), 0, cos(q.x)), side = SIMD3(ahead.z, 0, -ahead.x)
        let belly = ahead * cos(p.w) - up * sin(p.w)
        return Spine.Slice(at: SIMD3(p.x, p.y, p.z) + SIMD3(d.x, d.y, d.z) * (place - held), x: side * cos(q.y) + belly * sin(q.y), t: up * cos(p.w) + ahead * sin(p.w), n: belly * cos(q.y) - side * sin(q.y), wide: q.z, deep: q.w)
    }

    /// Where a place on somebody who stands is on somebody who's bent, and which way things point there. The floor is at 0.
    func bent(_ point: SIMD3<Float>, riding on: SIMD3<Float>? = nil) -> simd_float4x4 {
        let bird = move.x > 0, on = on ?? point, s = slice(bird ? on.z + 0.54 : on.y), deep = bird ? 0.55 - on.y : on.z
        let turn = simd_float3x3(s.x, bird ? -s.n : s.t, bird ? s.t : s.n), at = s.at + s.x * (on.x * s.wide) + s.n * (deep * s.deep) + turn * (point - on) * flex.z
        var m = simd_float4x4(SIMD4(turn.columns.0, 0), SIMD4(turn.columns.1, 0), SIMD4(turn.columns.2, 0), SIMD4(at, 1))
        m = root * m
        return m
    }

    /// Bends all of it, and says where that touches the floor. `place` is where the body is before that.
    mutating func bend(_ body: Spine, by amount: Float, place: simd_float4x4, bird: Bool) -> SIMD3<Float> {
        let body = Spine().blended(with: body, amount), slices = body.slices(.init(bird: bird))
        root = place
        flex = SIMD4(min(1, max(0.0001, body.down)), 0.05, exp(body.head), 0)
        for i in 0..<16 {
            let s = slices[i * 4].slice
            spine[i] = SIMD4(s.at, body.pitch[i] + (bird ? .pi / 2 : 0))
            girth[i] = SIMD4(body.heading[i], body.twist[i], s.wide, s.deep)
        }
        let face = bent(SIMD3(0, bird ? 0.6 : 0.48, 0.36))
        ahead = SIMD4(face.columns.2.x, face.columns.2.y, 0, 0)
        let low = slices.min { $0.low.y < $1.low.y }!.low, on = root * SIMD4(low, 1)
        return SIMD3(on.x, -0.52, on.z)
    }
}
