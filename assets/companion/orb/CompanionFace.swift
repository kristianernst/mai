// The face of the first Mai, an orb. Not part of the app.
import SwiftUI

/// Five strokes make every expression. Two pairs overlap as eyes, gather into
/// three dots, then fan out into a waveform.
///
/// Copies the numbers it needs. A canvas that only holds the motion object looks
/// unchanged to SwiftUI, which then skips drawing it.
struct CompanionFace: Equatable {
    private let eyes, dots, bars, hearts, open, level, time, pulse: Double

    @MainActor
    init(_ motion: CompanionMotion) {
        eyes = max(0, motion.eyes.value)
        dots = max(0, motion.dots.value)
        bars = max(0, motion.bars.value)
        hearts = motion.hearts.value
        open = motion.openness.value * motion.blink * (1 + 0.1 * motion.level.value * motion.attention.value)
        level = motion.level.value
        time = motion.time
        pulse = motion.pulse
    }

    func draw(in context: inout GraphicsContext, side: CGFloat, center: CGPoint) {
        let total = max(0.001, eyes + dots + bars)

        for i in 0..<5 {
            let place = Double(i - 2), sign = place == 0 ? 0 : (place < 0 ? -1.0 : 1)
            let dot = sign + 1
            let hop = max(0, sin(time * 5.2 - dot * 0.9))
            let wave = 0.55 + 0.45 * sin(time * 9 + place * 1.9)
            // Middle strokes move the most, like the middle of a mouth.
            let voice = level * (1 - 0.2 * abs(place)) * wave

            func mix(_ eye: Double, _ dot: Double, _ bar: Double) -> Double { (eye * eyes + dot * dots + bar * bars) / total }
            let x = mix(sign * 0.0795, sign * 0.05, place * 0.047)
            let y = mix(0, -0.02 * hop, 0)
            let width = mix(i == 2 ? 0.012 : 0.042, 0.033, 0.03)
            let height = mix(i == 2 ? 0.012 : max(0.012, 0.112 * open), 0.033, 0.032 + 0.17 * voice)
            let opacity = mix(i == 2 ? 0 : 1, 0.55 + 0.45 * hop, 1) * max(0, 1 - hearts * 1.4)
            guard opacity > 0.01 else { continue }
            let rect = CGRect(x: center.x + side * (x - width / 2), y: center.y + side * (y - height / 2),
                              width: side * width, height: side * height)
            context.fill(Path(roundedRect: rect, cornerRadius: side * min(width, height) / 2), with: .color(.white.opacity(opacity)))
        }

        guard hearts > 0.01 else { return }
        for sign in [-1.0, 1] {
            let size = side * 0.108 * max(0, hearts) * (1 + 0.05 * pulse)
            let origin = CGPoint(x: center.x + side * sign * 0.0795 - size / 2, y: center.y - size / 2)
            context.fill(Heart().path(in: CGRect(origin: origin, size: CGSize(width: size, height: size))),
                         with: .color(.white.opacity(min(1, hearts * 1.6))))
        }
    }
}
