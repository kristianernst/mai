import Foundation

/// How often Mai looks. A phone that gets warm looks less often, long before the dance itself
/// would stutter, and the camera's own rate never changes in the middle of a song.
struct MotionPace: Equatable, Sendable {
    /// Outlines can skip pictures long before joints do, because the joints move them along.
    enum Kind { case joints, outline }
    let kind: Kind
    /// Looks per second.
    private(set) var rate = 30.0
    private var cost = 0.012, last = -1.0, calm = 0.0

    static let rates = [30.0, 24, 15, 10]

    init(_ kind: Kind = .joints) { self.kind = kind }

    static func limit(heat: ProcessInfo.ThermalState, saver: Bool, for kind: Kind = .joints) -> Double {
        switch (heat, kind) {
        case (.nominal, .joints): saver ? 24 : 30
        case (.nominal, .outline): saver ? 15 : 30
        case (.fair, .joints): 24
        case (.fair, .outline), (.serious, .joints): 15
        case (.serious, .outline), (.critical, _): 10
        @unknown default: kind == .joints ? 15 : 10
        }
    }

    /// Whether to look at the picture that just arrived.
    mutating func wants(_ time: Double) -> Bool {
        // Half a camera frame of slack, or 24 a second out of 30 becomes 15.
        guard time - last >= 1 / rate - 0.017 else { return false }
        // Stay on a steady grid, so that 24 really is 24.
        last = max(last + 1 / rate, time - 0.5 / rate)
        return true
    }

    /// `seconds` is what the last look took. More than half of the time between two looks is too much for joints.
    /// Outlines are made beside them and may take longer.
    mutating func adjust(after seconds: Double, heat: ProcessInfo.ThermalState, saver: Bool, at time: Double) {
        cost += (seconds - cost) * 0.1
        let limit = Self.limit(heat: heat, saver: saver, for: kind), share = kind == .joints ? 0.55 : 0.85
        let affordable = Self.rates.first { $0 <= limit && cost < share / $0 } ?? Self.rates.last!
        if affordable < rate {
            (rate, calm) = (affordable, time)
        } else if affordable > rate, time - calm > 8 {
            // Climb back one step at a time.
            rate = Self.rates.last { $0 > rate } ?? rate
            calm = time
        }
    }
}
