import simd

/// One dancer, sampled at 10 Hz regardless of the camera's thermal budget.
/// This is also the feature extractor used to train the bundled network.
struct MotionWindow: Sendable {
    enum Action: Int, CaseIterable, Sendable {
        case other, still, walk, groove, wave, clap, armsUp, circle, armWave, kicks, pump
    }

    static let frames = 12, channels = 28
    private static let joints: [BodyPose.Joint] = [.leftWrist, .rightWrist, .leftElbow, .rightElbow, .leftAnkle, .rightAnkle, .leftKnee, .rightKnee]
    private var rows = [[Float]](), next: Double?, last: Double?, root: SIMD2<Float>?
    private var size: Float = 0

    /// Range in torsos, ignoring frames where a hand or foot was missing.
    func excursion(of joint: BodyPose.Joint, along axis: KeyPath<SIMD2<Float>, Float>) -> Float {
        guard let index = Self.joints.firstIndex(of: joint) else { return 0 }
        let start = 3 * index
        let places = rows.compactMap { row -> Float? in
            guard row[start + 2] == 1 else { return nil }
            return SIMD2(row[start], row[start + 1])[keyPath: axis]
        }
        guard places.count >= 6, let high = places.max(), let low = places.min() else { return 0 }
        return high - low
    }

    /// Limbs relative to the neck or hips, visibility, lean and travel. Missing
    /// joints never contribute a coordinate from outside the picture.
    mutating func append(_ pose: BodyPose, at time: Double) -> [Float]? {
        guard let length = pose.torso, length > 0.012, length.isFinite, time >= (next ?? time) - 0.001 else { return nil }
        if let last, time - last > 0.23 { self = MotionWindow() }
        next = max((next ?? time) + 0.1, time + 0.05)
        last = time
        size = max(length, size * 0.94)
        let hips = pose.point(.root), neck = pose.point(.neck)
        var row = [Float]()
        row.reserveCapacity(Self.channels)
        for (i, joint) in Self.joints.enumerated() {
            let at = (pose.point(joint) - (i < 4 ? neck : hips)) / size
            if pose.sees(joint), abs(at.x) < 3, abs(at.y) < 3 {
                row += [at.x, at.y, 1]
            } else {
                row += [0, 0, 0]
            }
        }
        let lean = (neck - hips) / size, travel = (hips - (root ?? hips)) / size
        row += [lean.x, lean.y, travel.x, travel.y]
        root = hips
        rows.append(row)
        if rows.count > Self.frames { rows.removeFirst() }
        guard rows.count == Self.frames else { return nil }
        return rows.flatMap { $0 }
    }
}
