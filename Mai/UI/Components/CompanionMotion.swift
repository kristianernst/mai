import SwiftUI

/// Where the companion is between poses. Every value chases a target, so a
/// change of mind halfway through bends the movement instead of restarting it.
@MainActor
final class CompanionMotion {
    struct Pose: Equatable {
        var state: AgentState = .idle
        var isPressed = false
        var isLoving = false
        var isUneasy = false
        /// Which trick someone asked for, counted so that a second one starts over.
        var trick: Int?
        var trickStep = CompanionStep.somersault
        var energy = 0.35
        var tint = Color.white
    }

    struct Spring {
        var value: Double
        private var velocity = 0.0

        init(_ value: Double) { self.value = value }

        /// `response` is the time to get there. A `damping` of 1 never overshoots.
        mutating func move(to target: Double, response: Double, damping: Double = 1, by seconds: Double) {
            let stiffness = pow(2 * .pi / response, 2), friction = 4 * .pi * damping / response
            // Small steps stay stable after a dropped frame.
            let count = max(1, Int((seconds * 240).rounded(.up)))
            let step = seconds / Double(count)
            for _ in 0..<count {
                velocity += (stiffness * (target - value) - friction * velocity) * step
                value += velocity * step
            }
        }

        mutating func snap(to target: Double) { value = target; velocity = 0 }
    }

    private(set) var eyes = Spring(1), dots = Spring(0), bars = Spring(0), hearts = Spring(0)
    private(set) var openness = Spring(1), tilt = Spring(0), lean = Spring(0), rise = Spring(0)
    private(set) var level = Spring(0), press = Spring(0), attention = Spring(0)
    private var red = Spring(1), green = Spring(1), blue = Spring(1)

    // Accumulated, not derived from the clock. A new tempo or mood then changes
    // the speed of the movement without jumping to another point in it.
    private(set) var swirl = 0.0
    private(set) var beat = 0.0
    private(set) var time = 0.0
    private var unease = 1.0
    private var wasUneasy = false
    static let trickLength = CompanionStep.somersault.seconds
    /// How far the trick has come, from 0 to 1.
    private(set) var trick = 1.0
    private(set) var trickStep = CompanionStep.somersault
    private var lastTrick: Int?
    private var last: Date?
    private var isPlaced = false

    var tint: Color { Color(.sRGBLinear, red: red.value, green: green.value, blue: blue.value) }
    var float: Double { sin(time * 1.4) }
    var pulse: Double { sin(beat) }
    /// A small shake of the head when something goes wrong.
    var shake: Double { unease < 1 ? sin(unease * .pi * 6) * (1 - unease) : 0 }

    /// Blink every few seconds, with an occasional double blink.
    var blink: Double {
        let cycle = time.truncatingRemainder(dividingBy: 9.4)
        return [2.7, 6.9, 7.2].map { min(1, abs(cycle - $0) / 0.095) }.min() ?? 1
    }

    func advance(to date: Date, pose: Pose, sound: Float) {
        // Ignore time spent hidden or in the background.
        let seconds = min(1.0 / 15, max(0, date.timeIntervalSince(last ?? date)))
        last = date
        guard isPlaced else { return place(pose) }
        guard seconds > 0 else { return }
        time += seconds

        let target = Target(pose)
        eyes.move(to: target.eyes, response: 0.34, damping: 0.82, by: seconds)
        dots.move(to: target.dots, response: 0.34, damping: 0.82, by: seconds)
        bars.move(to: target.bars, response: 0.34, damping: 0.82, by: seconds)
        hearts.move(to: target.hearts, response: target.hearts > 0 ? 0.36 : 0.26, damping: target.hearts > 0 ? 0.55 : 1, by: seconds)
        openness.move(to: target.openness, response: 0.42, damping: 0.72, by: seconds)
        tilt.move(to: target.tilt, response: 0.6, damping: 0.7, by: seconds)
        lean.move(to: target.lean, response: 0.6, damping: 0.8, by: seconds)
        rise.move(to: target.rise, response: 0.55, damping: 0.85, by: seconds)
        attention.move(to: target.attention, response: 0.5, by: seconds)
        press.move(to: pose.isPressed ? 1 : 0, response: pose.isPressed ? 0.18 : 0.38, damping: pose.isPressed ? 1 : 0.6, by: seconds)
        // Rise with a syllable and fall a little slower, as a mouth does.
        let heard = target.isVocal ? Double(sound) : 0
        level.move(to: heard, response: heard > level.value ? 0.07 : 0.2, by: seconds)
        red.move(to: target.tint.x, response: 0.7, by: seconds)
        green.move(to: target.tint.y, response: 0.7, by: seconds)
        blue.move(to: target.tint.z, response: 0.7, by: seconds)

        swirl = (swirl + seconds * (0.32 + 0.9 * dots.value + 0.35 * attention.value + 0.5 * level.value))
            .truncatingRemainder(dividingBy: 2 * .pi)
        beat = (beat + seconds * (3.4 + 2.4 * pose.energy)).truncatingRemainder(dividingBy: 2 * .pi)
        if pose.isUneasy, !wasUneasy { unease = 0 }
        wasUneasy = pose.isUneasy
        unease = min(1, unease + seconds / 0.7)
        if let asked = pose.trick, asked != lastTrick { (trick, lastTrick, trickStep) = (0, asked, pose.trickStep) }
        trick = min(1, trick + seconds / trickStep.seconds)
    }

    /// Take a pose without moving, on first appearance and for Reduce Motion.
    func place(_ pose: Pose) {
        let target = Target(pose)
        eyes.snap(to: target.eyes); dots.snap(to: target.dots); bars.snap(to: target.bars)
        hearts.snap(to: target.hearts); openness.snap(to: target.openness)
        tilt.snap(to: 0); lean.snap(to: 0); rise.snap(to: 0)
        attention.snap(to: target.attention); level.snap(to: target.bars * 0.4); press.snap(to: 0)
        red.snap(to: target.tint.x); green.snap(to: target.tint.y); blue.snap(to: target.tint.z)
        isPlaced = true
    }

    private struct Target {
        var eyes = 1.0, dots = 0.0, bars = 0.0, hearts = 0.0
        var openness = 1.0, tilt = 0.0, lean = 0.0, rise = 0.0, attention = 0.0
        var isVocal = false
        var tint: SIMD3<Double>

        init(_ pose: Pose) {
            var color = pose.tint
            switch pose.state {
            case .listening:
                openness = 1.28; tilt = -8; lean = 0.03; attention = 1; isVocal = true
            case .thinking:
                eyes = 0; dots = 1; tilt = 6; rise = -0.05; attention = 0.6
            case .speaking:
                eyes = 0; bars = 1; attention = 0.8; isVocal = true
            case .paused: openness = 0.62
            case .playing, .idle: break
            }
            if pose.isLoving { eyes = 1; dots = 0; bars = 0; hearts = 1; tilt = 5; color = .pink }
            if pose.isUneasy { eyes = 1; dots = 0; bars = 0; openness = 0.7; color = .orange }
            let c = color.resolve(in: EnvironmentValues())
            tint = [Double(c.linearRed), Double(c.linearGreen), Double(c.linearBlue)]
        }
    }
}

struct Heart: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        var path = Path()
        path.move(to: point(0.5, 0.94))
        path.addCurve(to: point(0.02, 0.36), control1: point(0.3, 0.8), control2: point(0.02, 0.6))
        path.addCurve(to: point(0.5, 0.25), control1: point(0.02, 0), control2: point(0.42, -0.02))
        path.addCurve(to: point(0.98, 0.36), control1: point(0.58, -0.02), control2: point(0.98, 0))
        path.addCurve(to: point(0.5, 0.94), control1: point(0.98, 0.6), control2: point(0.7, 0.8))
        path.closeSubpath()
        return path
    }
}
