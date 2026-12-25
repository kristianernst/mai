// Run the same on-device model API, gesture reader and data for every width.
// Only the reader is timed. There is no camera, Vision or rendering in those times.
import CoreML
import Foundation

private typealias Action = MotionWindow.Action

private struct Window {
    let label: Action
    let values: [Float]

    static func load(_ file: URL) throws -> [Window] {
        let data = try Data(contentsOf: file)
        let n = 1 + MotionWindow.frames * MotionWindow.channels
        guard !data.isEmpty, data.count.isMultiple(of: n * MemoryLayout<Float>.size) else { throw CocoaError(.fileReadCorruptFile) }
        return try data.withUnsafeBytes { bytes in
            let rows = bytes.bindMemory(to: Float.self)
            return try stride(from: 0, to: rows.count, by: n).map { offset in
                guard let label = Action.allCases.first(where: { Float($0.rawValue) == rows[offset] }),
                      rows[offset..<(offset + n)].allSatisfy(\.isFinite) else { throw CocoaError(.fileReadCorruptFile) }
                return Window(label: label, values: Array(rows[(offset + 1)..<(offset + n)]))
            }
        }
    }

    static func score(_ windows: [Window], with model: MotionClassifier, stress: Bool) throws -> [String: Any] {
        let n = Action.allCases.count
        var matrix = Array(repeating: Array(repeating: 0, count: n), count: n)
        var correct = 0, confident = 0, accepted = 0, angles = [0, 0, 0], byRate = [0, 0, 0, 0]
        for (i, row) in windows.enumerated() {
            guard let result = try autoreleasepool(invoking: { try model.classify(row.values) }), result.confidence.isFinite else {
                throw CocoaError(.fileReadCorruptFile)
            }
            matrix[row.label.rawValue][result.action.rawValue] += 1
            let hit = result.action == row.label
            if hit {
                correct += 1
                // stress.swift writes label, frame rate, angle, repeat in that order.
                if stress { angles[i / 24 % 3] += 1; byRate[i / 72 % 4] += 1 }
            }
            if result.confidence >= 0.83 {
                confident += 1
                if hit { accepted += 1 }
            }
        }
        var result: [String: Any] = ["total": windows.count, "correct": correct, "matrix": matrix,
                                     "confident": confident, "confidentCorrect": accepted]
        if stress {
            precondition(windows.count == n * 4 * 3 * 24)
            result["angleCorrect"] = angles
            result["fpsCorrect"] = byRate
        }
        return result
    }
}

private enum Timing {
    // At 10 Hz the reader runs all four predictions together on every measured frame.
    static func routine(_ count: Int) -> [MotionSample] {
        let acts = [ScriptedDancer.Act.groove, .armWave, .claps, .kicks]
        let cast = ScriptedTroupe(members: (0..<count).map { i in
            var dancer = ScriptedDancer(parts: [.init(act: acts[i], seconds: 40)], jitter: 0.0015, dropouts: 0)
            dancer.aspect = 1.65
            return .init(dancer: dancer, x: (Float(i) - Float(count - 1) / 2) * 0.38)
        })
        var rng = SteadyNoise(131)
        return (0..<260).map { i in
            let time = Double(i) / 10
            let people = cast.bodies(at: time, noise: &rng)
            return MotionSample(time: time, bodies: i.isMultiple(of: 2) ? people : people.reversed(), aspect: cast.aspect)
        }
    }

    static func measure(_ samples: [MotionSample], model: MotionClassifier?) -> [Double] {
        var group = DanceGroup(model: model), times = [Double]()
        for (index, sample) in samples.enumerated() {
            let time = autoreleasepool {
                let start = DispatchTime.now().uptimeNanoseconds
                let members = group.read(sample)
                let end = DispatchTime.now().uptimeNanoseconds
                if index >= 20 { precondition(members.count == sample.bodies.count && members.allSatisfy { $0.observed != nil }) }
                return Double(end - start) / 1e6
            }
            if index >= 20 { times.append(time) }
        }
        return times
    }

    static func summarize(_ times: [Double]) -> [String: Any] {
        let sorted = times.sorted()
        return ["frames": times.count, "p50ms": sorted[sorted.count / 2], "p95ms": sorted[(sorted.count * 95 - 1) / 100]]
    }
}

@main
struct Compare {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count >= 5 else { fatalError("Usage: compare work-directory output.json compiled-model-directory poses.json ...") }
        let work = URL(fileURLWithPath: args[1], isDirectory: true)
        let tests = try Window.load(work.appendingPathComponent("validation.bin"))
        let stress = try Window.load(work.appendingPathComponent("stress.bin"))
        let replay = try RenderedBenchmark(files: Array(args.dropFirst(4)))
        let files = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: args[3]), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "mlmodelc" }.sorted { $0.path < $1.path }
        guard !files.isEmpty else { throw CocoaError(.fileNoSuchFile) }
        var models: [String: MotionClassifier] = [:], rows: [String: [String: Any]] = [:]
        for file in files {
            let name = file.deletingPathExtension().lastPathComponent
            let model = try MotionClassifier(url: file)
            models[name] = model
            rows[name] = try autoreleasepool {
                try ["validation": Window.score(tests, with: model, stress: false),
                     "stress": Window.score(stress, with: model, stress: true),
                     "rendered": replay.score(model: model)]
            }
            print("Scored", name)
        }
        // Shuffle deterministically each round to avoid always timing the largest model last.
        var rng = SteadyNoise(712)
        rows["joints"] = [:]
        for count in [1, 4] {
            let samples = Timing.routine(count)
            var times = [String: [Double]]()
            for _ in 0..<3 {
                for name in rows.keys.sorted().shuffled(using: &rng) {
                    times[name, default: []] += Timing.measure(samples, model: models[name])
                }
            }
            for (name, measurements) in times { rows[name]?["reader\(count)"] = Timing.summarize(measurements) }
        }
        let report: [String: Any] = ["models": rows, "labels": Action.allCases.map { String(describing: $0) }]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            .write(to: URL(fileURLWithPath: args[2]), options: .atomic)
    }
}
