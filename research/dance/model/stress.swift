// Held-out synthetic stress test for DanceMotion. Each row is one fresh performance
// of a single, sustained action, labelled before projection and measurement errors.
// The rig is shared with training. The camera, occlusions and noise process are new.
import Foundation
import simd

@main
struct Stress {
    typealias Action = MotionWindow.Action
    typealias Joint = BodyPose.Joint
    static let rates = [10, 15, 24, 30]
    static let angles: [ClosedRange<Float>] = [0...10, 15...30, 35...50]
    static let repeats = 24

    // Keep repeated gestures and steady poses. No entrances, exits, seating,
    // transitions or single jumps whose short event could fall outside the window.
    static func acts(_ label: Action) -> [ScriptedDancer.Act] {
        switch label {
        case .other: [.robot, .scratch, .hips, .point, .sprinkler, .chicken, .headbang, .slide]
        case .still: [.stand, .freeze]
        case .walk: [.walk]
        case .groove: [.nod, .groove, .party]
        case .wave: [.wave]
        case .clap: [.claps]
        case .armsUp, .pump: [.armsUp]
        case .circle: [.circle, .lasso]
        case .armWave: [.armWave]
        case .kicks: [.kicks, .highKicks]
        }
    }

    static func main() throws {
        guard CommandLine.arguments.count == 2 else { fatalError("Usage: stress output.bin") }
        var noise = SteadyNoise(0xD4CE_1024), output = [Float]()
        for label in Action.allCases {
            let parts = acts(label)
            for fps in rates {
                for angles in Self.angles {
                    for i in 0..<repeats {
                        let act = parts[i % parts.count]
                        let values = sample(label, act, fps, angles, noise: &noise)
                        precondition(values.count == MotionWindow.frames * MotionWindow.channels && values.allSatisfy(\.isFinite))
                        output.append(Float(label.rawValue))
                        output += values
                    }
                }
            }
        }
        try output.withUnsafeBytes { try Data($0).write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic) }
    }

    static func sample(_ label: Action, _ act: ScriptedDancer.Act, _ fps: Int, _ angles: ClosedRange<Float>,
                       noise: inout SteadyNoise) -> [Float] {
        func draw(_ range: ClosedRange<Float>) -> Float { Float.random(in: range, using: &noise) }
        var dancer = ScriptedDancer(parts: [.init(act: act, seconds: 8)])
        dancer.height = draw(1.15...1.95)
        dancer.beat = Double(draw(1.4...2.6))
        let start = Double(draw(0.6...3.5)), speed = Double(draw(0.8...1.24))
        let yaw = draw(angles) * .pi / 180 * (Bool.random(using: &noise) ? -1 : 1)
        let rotate = simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0))
        let distance = draw(2.95...4.15), cameraHeight = draw(0.72...1.14)
        let pumpRate = draw(1.4...2.25), phase = draw(0...2 * .pi)

        // Lose the distal half of a single arm or leg in one contiguous burst.
        // Keep all torso anchors, so this measures classification after tracking.
        let limbs: [[Joint]] = [[.leftWrist, .leftElbow], [.rightWrist, .rightElbow],
                                [.leftAnkle, .leftKnee], [.rightAnkle, .rightKnee]]
        let hidden = limbs.randomElement(using: &noise)!
        let onset = draw(0.17...0.52), burst = onset...(onset + draw(0.28...0.43))
        let skip = Int.random(in: 2..<fps, using: &noise)
        var errors = [SIMD2<Float>](repeating: .zero, count: Joint.allCases.count)
        var window = MotionWindow()
        for frame in 0..<(fps * 2) where frame != skip {
            let time = Double(frame) / Double(fps), t = Float(time)
            var joints = dancer.skeleton(at: start + speed * time)
            if label == .pump {
                // Repeated bilateral dips of the arms, with the elbows bending
                // towards the camera as the hands lower from overhead.
                let beat = 0.5 + 0.5 * cos(phase + 2 * .pi * pumpRate * t)
                let dip = (0.12 + 0.72 * beat * beat) * dancer.height * 0.29
                for wrist in [Joint.leftWrist, .rightWrist] { joints[wrist]! += SIMD3(0, -dip, dip * 0.4) }
                for elbow in [Joint.leftElbow, .rightElbow] { joints[elbow]! += SIMD3(0, -dip * 0.6, dip * 0.5) }
            }

            var pose = BodyPose()
            for joint in Joint.allCases {
                let point = rotate.act(joints[joint]!)
                let lens = 0.69 / (distance - point.z)
                let at = SIMD2(0.375 + lens * point.x, 0.5 + lens * (point.y - cameraHeight))
                let anchor = joint == .neck || joint == .root
                let confidence = anchor ? draw(0.74...0.95) : draw(0.30...0.89)
                // Correlated across frames. Less certain joints wander further.
                let error = errors[joint.rawValue] * 0.7
                    + SIMD2(draw(-1...1), draw(-1...1)) * (0.001 + 0.018 * (1 - confidence))
                errors[joint.rawValue] = error
                let missing = burst.contains(t) && hidden.contains(joint)
                pose[joint] = SIMD3(at + error, missing ? 0.1 : confidence)
            }
            if let values = window.append(pose, at: time) { return values }
        }
        preconditionFailure("Incomplete stress window")
    }
}
