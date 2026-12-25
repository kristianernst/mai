import simd

/// Steady when a joint rests, quick when it moves. After Casiez, Roussel and Vogel (CHI 2012).
struct OneEuroFilter: Sendable {
    /// Below this many hertz everything is noise, until speed raises it.
    var floor: Float = 1.6
    var gain: Float = 1.5
    private(set) var value: SIMD2<Float>?
    /// Quick enough for a take-off.
    private(set) var velocity = SIMD2<Float>.zero
    /// Calm enough to tell a small dance from a shaky camera.
    private(set) var pace = SIMD2<Float>.zero

    /// `scale` is what counts as one unit of speed, so that distance doesn't change the feel.
    mutating func smooth(_ next: SIMD2<Float>, scale: Float, dt: Float) -> SIMD2<Float> {
        guard let last = value, dt > 0 else {
            value = next
            (velocity, pace) = (.zero, .zero)
            return next
        }
        velocity += ((next - last) / dt - velocity) * Self.blend(5, dt)
        let cutoff = floor + gain * simd_length(velocity) / scale
        let smooth = last + (next - last) * Self.blend(cutoff, dt)
        pace += ((smooth - last) / dt - pace) * Self.blend(2.6, dt)
        value = smooth
        return smooth
    }

    mutating func reset() { self = OneEuroFilter(floor: floor, gain: gain) }

    private static func blend(_ cutoff: Float, _ dt: Float) -> Float {
        let step = 2 * .pi * cutoff * dt
        return step / (step + 1)
    }
}
