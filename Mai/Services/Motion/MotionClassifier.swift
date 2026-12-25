import CoreML
import Synchronization
import simd

/// One small temporal network for the whole room. The model never sees an image.
/// Read and infer on the stream consumer, off the UI and camera queues.
final class MotionClassifier: Sendable {
    private let network: Mutex<MLModel>
    private final class Resource: NSObject {}
    static let bundled: MotionClassifier? = {
        guard let url = Bundle(for: Resource.self).url(forResource: "DanceMotion", withExtension: "mlmodelc") else { return nil }
        return try? MotionClassifier(url: url)
    }()

    init(url: URL) throws {
        let options = MLModelConfiguration()
        // 336 floats per prediction. Leave Vision and the cut-out the Neural Engine.
        options.computeUnits = .cpuOnly
        network = try Mutex(MLModel(contentsOf: url, configuration: options))
    }

    func classify(_ values: [Float]) throws -> (action: MotionWindow.Action, confidence: Float)? {
        let n = MotionWindow.frames, c = MotionWindow.channels
        guard values.count == c * n else { return nil }
        let input = try MLMultiArray(shape: [1, NSNumber(value: c), NSNumber(value: n)], dataType: .float32)
        input.withUnsafeMutableBufferPointer(ofType: Float.self) { buffer, strides in
            for i in 0..<n {
                for j in 0..<c { buffer[j * strides[1] + i * strides[2]] = values[i * c + j] }
            }
        }
        return try network.withLock { model in
            let features = try MLDictionaryFeatureProvider(dictionary: ["poses": input])
            let result = try model.prediction(from: features)
            guard let scores = result.featureValue(for: "scores")?.multiArrayValue, scores.count == MotionWindow.Action.allCases.count,
                  let best = MotionWindow.Action.allCases.max(by: { scores[$0.rawValue].floatValue < scores[$1.rawValue].floatValue }) else { return nil }
            return (best, scores[best.rawValue].floatValue)
        }
    }
}

/// The quick reader still answers a jump or clap in the same frame. Only fill in
/// missed actions after consecutive confident windows and visible joint evidence.
struct DanceActivity: Sendable {
    private var window = MotionWindow()
    private var candidate: MotionWindow.Action?, repeats = 0, voted = -10.0, predicted = -10.0
    private var last = [DanceMove: Double]()
    private(set) var action: MotionWindow.Action?
    private(set) var lead: DanceLead?

    mutating func read(_ pose: BodyPose, reader: DancerReader, at time: Double, model: MotionClassifier?, cues: inout [DanceCue]) {
        // An early, less precise clap and the following contact are one event.
        // Clipped wrists in a fast groove also briefly look like raised arms.
        cues.removeAll { cue in
            (cue.move == .clap && time - (last[.clap] ?? -10) < 0.2)
                || (cue.move == .armsUp && action == .groove && reader.dancer.reach.min() < 0.78)
                || (cue.move == .wave && action == .circle)
        }
        for cue in cues { last[cue.move] = time }
        if time - predicted > 0.25 { (action, lead) = (nil, nil) }
        if time - voted > 0.23 { candidate = nil }
        guard let model, let values = window.append(pose, at: time) else { return }
        guard let result = try? model.classify(values), result.confidence >= 0.83 else {
            candidate = nil
            return
        }
        repeats = candidate == result.action ? repeats + 1 : 1
        (candidate, voted) = (result.action, time)
        guard repeats >= 2 else { return }
        (predicted, action, lead) = (time, result.action, nil)
        guard reader.dancer.isHere, reader.leads.lead == nil else { return }

        let hands = reader.dancer.reach, side: Float = hands.x > hands.y ? -1 : 1
        func cue(_ move: DanceMove, after pause: Double) {
            guard cues.isEmpty, time - (last[move] ?? -10) > pause else { return }
            last[move] = time
            cues.append(DanceCue(move: move, time: time, side: side))
        }
        switch result.action {
        case .wave where !reader.leads.isCircling && hands.max() > 0.08 && hands.min() < 0.15:
            if window.excursion(of: side < 0 ? .leftWrist : .rightWrist, along: \.x) > 0.25 { cue(.wave, after: 2.5) }
        case .clap:
            if pose.sees(.leftWrist, .rightWrist), let torso = pose.torso,
               simd_distance(pose.point(.leftWrist), pose.point(.rightWrist)) < 0.55 * torso,
               min(window.excursion(of: .leftWrist, along: \.x), window.excursion(of: .rightWrist, along: \.x)) > 0.28 { cue(.clap, after: 0.36) }
        case .armsUp where hands.min() > 0.42:
            if repeats == 2 { cue(.armsUp, after: 2) }
        case .pump where repeats >= 4 && min(window.excursion(of: .leftWrist, along: \.y), window.excursion(of: .rightWrist, along: \.y)) > 0.4:
            lead = DanceLead(kind: .point, side: side)
        case .armWave where max(window.excursion(of: .leftWrist, along: \.y), window.excursion(of: .rightWrist, along: \.y)) > 0.28:
            lead = DanceLead(kind: .armWave, side: side)
        case .circle where reader.leads.isCircling && hands.max() > 0.2:
            lead = DanceLead(kind: .circle, side: side)
        case .kicks:
            let left = window.excursion(of: .leftAnkle, along: \.y), right = window.excursion(of: .rightAnkle, along: \.y)
            if min(left, right) > 0.26 { lead = DanceLead(kind: .kicks, isBig: max(left, right) > 0.95) }
        default: break
        }
    }
}
