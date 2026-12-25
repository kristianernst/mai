// Exports independent, labelled windows from the same skeleton and feature code as the app.
// Only synthetic joints are used. Training and validation use different seeds.
import Foundation
import simd

@main
struct Examples {
    typealias Act = ScriptedDancer.Act
    typealias Action = MotionWindow.Action
    static let acts: [[Act]] = [
        [.spin, .slide, .openTurn, .bow, .robot, .sprinkler, .chicken, .headbang, .hips, .scratch, .jump, .hops, .squat, .sitDown, .standUp, .point],
        [.stand, .freeze], [.walk, .leave, .back], [.groove, .party, .nod], [.wave], [.claps], [.armsUp],
        [.circle, .lasso], [.armWave], [.kicks, .highKicks], [.armsUp]
    ]

    static func main() throws {
        var noise = SteadyNoise(UInt64(CommandLine.arguments[1])!)
        let count = Int(CommandLine.arguments[2])!
        var buffer = [Float]()
        func random(_ a: Float, _ b: Float) -> Float { Float.random(in: a...b, using: &noise) }
        for action in Action.allCases {
            for _ in 0..<count {
                let act = acts[action.rawValue].randomElement(using: &noise)!
                var dancer = ScriptedDancer(parts: [.init(act: act, seconds: 6)])
                dancer.height = random(1.05, 2.0)
                dancer.distance = random(1.95, 4)
                dancer.isSeated = ![.walk, .kicks].contains(action) && random(0, 1) < 0.15
                dancer.beat = Double(random(1.25, 2.9))
                dancer.jitter = random(0, 0.0045)
                dancer.dropouts = 0
                dancer.aspect = 2
                let speed = Double(random(0.65, 1.4)), mirrored = Bool.random(using: &noise)
                let start = Double(random(0.12, [.jump, .spin, .leave, .back, .sitDown, .standUp].contains(act) ? 0.6 : 3.8))
                let horizontal = random(0.72, 1.12), vertical = random(0.7, 1.12), low = random(-0.4, 0.12)
                let drift = random(-0.15, 0.15), dropout = random(0, 0.13)
                let pump = random(1.1, 2.4), phase = random(0, 6.28), bent = random(0.25, 0.55)
                var window = MotionWindow()
                for i in 0..<MotionWindow.frames {
                    let t = Double(i) / 10
                    guard var pose = dancer.pose(at: start + (t + Double(random(-0.02, 0.02))) * speed, noise: &noise),
                          let torso = pose.torso, torso > 0.012 else { break }
                    let neck = pose.point(.neck)
                    for joint in BodyPose.Joint.allCases {
                        pose[joint].x += drift * Float(t) * torso
                        if joint != .neck, joint != .root, random(0, 1) < dropout { pose[joint].z = 0 }
                    }
                    // Vary reach, sideways angle and hand height, including lower waves,
                    // shallower claps and consecutive two-arm pumps to the beat.
                    for (left, right) in [(BodyPose.Joint.leftWrist, BodyPose.Joint.rightWrist), (.leftElbow, .rightElbow), (.leftAnkle, .rightAnkle), (.leftKnee, .rightKnee)] {
                        if mirrored {
                            let old = pose[left]
                            pose[left] = pose[right]
                            pose[right] = old
                        }
                        for joint in [left, right] {
                            pose[joint].x = neck.x + (pose[joint].x - neck.x) * horizontal * (mirrored ? -1 : 1)
                            guard left == .leftWrist || left == .leftElbow else { continue }
                            let up = (pose[joint].y - neck.y) * vertical
                            var adjust = low
                            if action == .pump {
                                adjust = -bent + 0.38 * sin(phase + 2 * .pi * pump * Float(t))
                            }
                            pose[joint].y = neck.y + up + torso * adjust * (left == .leftWrist ? 1 : 0.6)
                        }
                    }
                    if let values = window.append(pose, at: t) {
                        buffer.append(Float(action.rawValue))
                        buffer += values
                    }
                }
            }
        }
        try buffer.withUnsafeBytes { try Data($0).write(to: URL(fileURLWithPath: CommandLine.arguments[3])) }
    }
}
