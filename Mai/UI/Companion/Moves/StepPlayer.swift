import Foundation
import simd

/// The part of a step that can go around for as long as somebody leads it.
struct StepLoop: Sendable {
    var from: Float, to: Float
    /// How often a person does their part of it in one round.
    var cycles: Float = 1
    /// The next round is the mirror image of this one.
    var flips = false
    /// In the air it can only leave after a whole turn of this length.
    var turn: Float = 0
    /// The feet are where they were a round ago, so only the body has to be eased over.
    var keepsFeet = false
    /// Once it's begun it goes on to its end. Nobody gets up halfway.
    var finishes = false
}

/// Takes a step from its beginning to its end, at the pace of the song or of whoever leads it.
struct StepPlayer: Sendable {
    let step: CompanionStep
    /// Somebody else started it, so it goes on until they stop.
    let isLed: Bool
    private(set) var at: Float = 0, mirror: Float
    private let length: Float
    private var beats: Double
    private var rate: Float = 1, entry: Float = 0, wasHeld = false
    private var before: (at: Float, mirror: Float)?, seam: Float = 0
    /// Dropped halfway because nobody leads it any more.
    private(set) var hasLeft = false

    init(_ step: CompanionStep, beats: Double, tempo: Float, side: Float, isLed: Bool) {
        (self.step, self.isLed, self.beats, mirror) = (step, isLed, beats, side)
        length = step.beats(at: tempo)
    }

    var isOver: Bool { at >= 1 || hasLeft }
    /// Up there or upside down. Whatever comes next has to wait for the floor.
    var isInTheAir: Bool { step.flight?.contains(at) == true }
    /// How much of the body belongs to the step.
    var amount: Float { entry * DancePose.ramp(at, 1, 0.92) }
    /// 1 with both feet on the floor, 0 in the air.
    var footing: Float {
        guard let flight = step.flight else { return 1 }
        return max(DancePose.ramp(at, flight.lowerBound, flight.lowerBound - 0.07), DancePose.ramp(at, flight.upperBound, flight.upperBound + 0.07))
    }

    /// Goes along with the beat, so a frame that never came doesn't put it behind. `pace` is how often
    /// a second somebody does it, 0 when it doesn't repeat and nil once nobody leads.
    mutating func advance(to beats: Double, tempo: Float, pace: Float?, slowed: Float = 1) {
        let passed = Float(min(2, max(0, beats - self.beats))) * slowed, dt = passed / tempo
        self.beats = beats
        let seconds = length / tempo, loop = step.loop
        var goal: Float = 1
        if let pace, pace > 0, let loop {
            goal = min(1.5, max(0.6, pace * (loop.to - loop.from) * seconds / loop.cycles))
            // Close to the beat is on the beat.
            if abs(goal - 1) < 0.15 { goal = 1 }
        }
        rate += (goal - rate) * (1 - exp(-dt * 5))
        var go = passed / length * rate
        if isLed, goal == 1 {
            var behind = Float(beats - beats.rounded(.down)) - (at * length - (at * length).rounded(.down))
            behind -= behind.rounded()
            go *= 1 + min(0.2, max(-0.2, behind * 0.8))
        }
        at += go
        // The bar lights up before Juju does anything, so it has to be there sooner.
        entry = max(entry, DancePose.ramp(at, 0, 0.07 * (step == .limbo ? 2.4 / step.cycles : 1)))
        if before != nil {
            before!.at += go
            seam -= dt / (loop?.flips == true && step == .moonwalk ? 0.30 : 0.16)
            if seam <= 0 { before = nil }
        }
        if let loop, pace != nil, at >= loop.to {
            join(at - (loop.to - loop.from), flips: loop.flips)
        } else if wasHeld, pace == nil, let loop, at < loop.to {
            // Up there it finishes the turn and lands. On the ground it slips back into the groove.
            if loop.turn > 0 { join(at + ((loop.to - at) / loop.turn).rounded(.down) * loop.turn, flips: false) }
            else if !loop.finishes, (1 - at) * seconds > 1.3 { hasLeft = true }
        }
        wasHeld = pace != nil
    }

    private mutating func join(_ next: Float, flips: Bool) {
        guard next != at else { return }
        (before, seam) = ((at, mirror), 1)
        at = next
        if flips { mirror = -mirror }
    }

    func pose(bird: Bool, style: CompanionGenre) -> DancePose {
        let style = isLed ? .unmarked : style
        var pose = step.pose(min(1, at), bird: bird, mirror: mirror, style: style)
        if let before {
            let doing = pose.doing, feet = (pose.left, pose.right)
            pose.blend(from: step.pose(min(1, before.at), bird: bird, mirror: before.mirror, style: style), amount: DancePose.ramp(seam, 0, 1))
            pose.doing = doing
            if step.loop?.keepsFeet == true { (pose.left, pose.right) = feet }
        }
        return pose
    }
}
