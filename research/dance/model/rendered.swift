import Foundation
import simd

/// Replay 30 fps Vision output through the actual group reader. The scripts are
/// proxy labels for these fixed-lane mannequin clips, not observations of people.
struct RenderedBenchmark {
    private typealias Action = MotionWindow.Action
    private struct Frame: Decodable {
        let i: Int, aspect: Float?, bodies: [[[Float]]]

        func sample() throws -> MotionSample {
            let poses = try bodies.map { joints in
                guard joints.count == BodyPose.Joint.allCases.count, joints.allSatisfy({ $0.count == 3 }) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                var pose = BodyPose()
                for (j, p) in zip(BodyPose.Joint.allCases, joints) { pose[j] = SIMD3(p[0], p[1], p[2]) }
                pose.restoreCentre()
                return pose
            }
            return MotionSample(time: Double(i) / 30, bodies: poses, aspect: aspect ?? 0.75)
        }
    }

    private struct Clip {
        let name: String, lanes: [ScriptedTroupe.Member], scale: Float, frames: [MotionSample]
    }
    private let clips: [Clip]

    init(files: [String]) throws {
        clips = try files.map { file in
            let url = URL(fileURLWithPath: file)
            let name = url.deletingPathExtension().lastPathComponent
            let script: String, scale: Float
            switch name {
            case "three-small", "small": (script, scale) = ("three", 0.67)
            case "show-poses", "show": (script, scale) = ("show", 1)
            case "lead-poses", "lead": (script, scale) = ("lead", 1)
            case "two", "three": (script, scale) = (name, 1)
            default: throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: file])
            }
            let frames = try JSONDecoder().decode([Frame].self, from: Data(contentsOf: url))
            guard !frames.isEmpty, frames.enumerated().allSatisfy({ $0.offset == $0.element.i }) else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: file])
            }
            return Clip(name: name, lanes: ScriptedTroupe.named(script).members, scale: scale, frames: try frames.map { try $0.sample() })
        }
        guard Set(clips.map(\.name)).count == clips.count else { throw CocoaError(.fileReadCorruptFile) }
    }

    private static func label(_ act: ScriptedDancer.Act) -> Action? {
        switch act {
        case .stand, .freeze: .still
        case .nod, .party, .groove: .groove
        case .walk: .walk
        case .leave, .away, .back: nil  // The actor is partly or wholly out of shot.
        case .wave: .wave
        case .claps: .clap
        case .armsUp: .armsUp
        case .lasso, .circle: .circle
        case .armWave: .armWave
        case .kicks, .highKicks: .kicks
        default: .other
        }
    }

    private struct Results {
        var decisions = [(expected: Action, actual: Action?)]()
        var ordinaryFrames = 0, falseCues = [DanceMove]()
        var events = [(move: DanceMove, errorMs: Double?)]()
    }

    private func replay(_ clip: Clip, model: MotionClassifier) -> Results {
        var group = DanceGroup(model: model), results = Results()
        // Vision changes order. Assign by the rendered lanes, independent of
        // predicted classes and of which dancer currently has Juju's attention.
        let tracks = clip.frames.map { sample -> [DanceMember?] in
            let members = group.read(sample)
            let byLane = Dictionary(grouping: members) { person in
                let x = ((person.observed ?? person.body).point(.root).x - sample.aspect / 2) / clip.scale
                return clip.lanes.indices.min { abs(clip.lanes[$0].x - x) < abs(clip.lanes[$1].x - x) }!
            }
            return clip.lanes.indices.map { byLane[$0]?.max { $0.seen < $1.seen } }
        }
        for (i, actor) in clip.lanes.enumerated() {
            // Part boundaries fall on exact 30 fps frames. Accumulate in
            // frames to avoid rounding a boundary by a frame in longer clips.
            var start = -Int((actor.from * 30).rounded())
            for part in actor.dancer.parts {
                let end = start + Int((part.seconds * 30).rounded())
                defer { start = end }
                guard let label = Self.label(part.act), end > 0 else { continue }
                let first = max(0, start), last = min(tracks.count, end)
                guard first < last else { continue }
                for index in first..<last {
                    let person = tracks[index][i]
                    // Skip 1.8 s for the blend-in, a full 1.1 s window, the
                    // second vote and short holds. Omit the last 0.35 s of motion.
                    if index - first >= 54, end - index > 10 {
                        results.decisions.append((label, person?.action))
                    }
                    // Judge cue onsets after the 0.3 s blend, even during warm-up.
                    if label == .groove || label == .walk, index - start >= 9 {
                        results.ordinaryFrames += 1
                        results.falseCues += person?.cues.map(\.move) ?? []
                    }
                }
            }

            // Compare only explicit scripted impulses. One match per dancer
            // and event, with disjoint ±200 ms windows even for 2 Hz claps.
            let cues = tracks.flatMap { $0[i]?.cues ?? [] }
            for event in actor.dancer.truth where [.clap, .spin, .jump].contains(event.move) {
                let t = event.time - actor.from
                guard t >= 0.2, t + 0.2 < Double(tracks.count) / 30 else { continue }
                let nearest = cues.filter { $0.move == event.move }.map { abs($0.time - t) }.min()
                results.events.append((event.move, nearest.flatMap { $0 <= 0.2 ? $0 * 1000 : nil }))
            }
        }
        return results
    }

    private func summary(_ clips: [Results]) -> [String: Any] {
        let decisions = clips.flatMap(\.decisions)
        let classes = Dictionary(grouping: decisions) { String(describing: $0.expected) }.mapValues { rows in
            ["total": rows.count, "correct": rows.count { $0.expected == $0.actual }, "abstained": rows.count { $0.actual == nil }]
        }
        let recall = classes.values.map { Double($0["correct"]!) / Double($0["total"]!) }
        let correct = decisions.count { $0.expected == $0.actual }
        let falseCues = clips.flatMap(\.falseCues)
        let events = Dictionary(grouping: clips.flatMap(\.events)) { $0.move.rawValue }.mapValues { rows -> [String: Any] in
            let deltas = rows.compactMap(\.errorMs)
            var scores = [String: Any]()
            scores["matched"] = deltas.count
            scores["expected"] = rows.count
            if !deltas.isEmpty { scores["meanAbsoluteMs"] = deltas.reduce(0, +) / Double(deltas.count) }
            return scores
        }
        return [
            "total": decisions.count, "correct": correct, "abstained": decisions.count { $0.actual == nil },
            "accuracy": Double(correct) / Double(max(1, decisions.count)),
            "macroRecall": recall.reduce(0, +) / Double(max(1, recall.count)), "classes": classes,
            "ordinarySeconds": Double(clips.map(\.ordinaryFrames).reduce(0, +)) / 30,
            "falseCues": falseCues.count, "falseCuesByMove": Dictionary(grouping: falseCues, by: \.rawValue).mapValues(\.count),
            "events": events
        ]
    }

    func score(model: MotionClassifier) -> [String: Any] {
        let results = clips.map { replay($0, model: model) }
        var report = summary(results)
        report["files"] = Dictionary(uniqueKeysWithValues: zip(clips, results).map { ($0.name, summary([$1])) })
        return report
    }
}
