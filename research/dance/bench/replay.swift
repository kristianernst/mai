// Replay the numbered frames exported by group.swift or vision.swift.
// Compile alongside the app's motion readers. Put DanceMotion.mlmodelc beside the binary.
import Foundation
import simd

enum AgentState: Equatable, Sendable { case idle, playing, paused, listening, thinking, speaking }

@main
struct Replay {
    struct Frame: Decodable {
        let i: Int, aspect: Float?, bodies: [[[Float]]]
        var sample: MotionSample {
            MotionSample(time: Double(i) / 30, bodies: bodies.map { joints in
                var pose = BodyPose()
                for (j, p) in zip(BodyPose.Joint.allCases, joints) { pose[j] = SIMD3(p[0], p[1], p[2]) }
                pose.restoreCentre()
                return pose
            }, aspect: aspect ?? 0.75)
        }
    }

    static func main() throws {
        guard let model = MotionClassifier.bundled else { fatalError("Missing compiled DanceMotion.mlmodelc") }
        for file in CommandLine.arguments.dropFirst() {
            let frames = try JSONDecoder().decode([Frame].self, from: Data(contentsOf: URL(fileURLWithPath: file)))
            print(URL(fileURLWithPath: file).lastPathComponent)
            guard !frames.isEmpty else { print("Empty recording"); continue }
            for network in [nil, model] {
                var group = DanceGroup(model: network), counts = [Int: Int](), times = [Double]()
                var events = [Int: [String]](), leads = [Int: DanceLead.Kind](), predictions = [Int: [String: Int]]()
                var floor = DanceFloor(), answers = [String](), moves = [String](), overlaps = 0
                floor.isOn = true
                for frame in frames {
                    let sample = frame.sample, start = CFAbsoluteTimeGetCurrent()
                    let members = group.read(sample)
                    times.append((CFAbsoluteTimeGetCurrent() - start) * 1_000)
                    if frame.i >= 15 { counts[members.count, default: 0] += 1 }
                    let t = String(format: "%.2f", sample.time)
                    for person in members {
                        let id = person.id
                        for cue in person.cues { events[id, default: []].append("\(t) \(cue.move)") }
                        if let lead = person.lead, lead.kind != leads[id] { events[id, default: []].append("\(t) \(lead.kind)") }
                        leads[id] = person.lead?.kind
                        if let action = person.action { predictions[id, default: [:]]["\(action)", default: 0] += 1 }
                    }
                    let before = floor.partner
                    floor.frame = DanceFrame(picture: sample.aspect, view: 0.5)
                    floor.see(sample, members: members)
                    floor.advance(to: sample.time + 0.045, levels: nil)
                    if floor.people.contains(where: floor.standing.covers) { overlaps += 1 }
                    if let cue = floor.partner.cue, cue.id != before.cue?.id { answers.append("\(t) \(cue.reply)") }
                    if let move = floor.partner.freestyle, move != before.freestyle { moves.append("\(t) \(move)") }
                }
                times.sort()
                print(network == nil ? "Joints only" : "Joints + network", counts, String(format: "p95 %.3f ms", times[times.count * 95 / 100]))
                for id in Set(events.keys).union(predictions.keys).sorted() {
                    print("  \(id):", events[id, default: []].joined(separator: ", "))
                    if let seen = predictions[id] { print("    ", seen) }
                }
                print("  Answers", answers.joined(separator: ", "))
                print("  Freestyle", moves.joined(separator: ", "))
                print("  Frames overlapping a face", overlaps)
            }
        }
    }
}
