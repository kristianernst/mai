import simd

/// The joints of one person, as they'd see themselves in a mirror. The unit is the
/// height of the picture, x points right and y points up.
struct BodyPose: Equatable, Sendable {
    enum Joint: Int, CaseIterable, Sendable {
        case head, neck, root
        case leftShoulder, leftElbow, leftWrist, leftHip, leftKnee, leftAnkle
        case rightShoulder, rightElbow, rightWrist, rightHip, rightKnee, rightAnkle
    }

    /// Position and confidence.
    private var joints = [SIMD3<Float>](repeating: .zero, count: Joint.allCases.count)

    subscript(joint: Joint) -> SIMD3<Float> {
        get { joints[joint.rawValue] }
        set { joints[joint.rawValue] = newValue }
    }

    func point(_ joint: Joint) -> SIMD2<Float> { SIMD2(self[joint].x, self[joint].y) }
    func sees(_ joint: Joint) -> Bool { self[joint].z >= 0.3 }
    func sees(_ joints: Joint...) -> Bool { joints.allSatisfy(sees) }

    mutating func restoreCentre() {
        for (middle, left, right) in [(Joint.neck, Joint.leftShoulder, Joint.rightShoulder), (.root, .leftHip, .rightHip)] {
            if !sees(middle), sees(left, right) {
                self[middle] = SIMD3((point(left) + point(right)) / 2, min(self[left].z, self[right].z))
            }
        }
    }

    /// Neck to hips. Arms and legs scale with it, whatever someone's height or distance.
    var torso: Float? {
        sees(.neck, .root) ? simd_distance(point(.neck), point(.root)) : nil
    }
}

/// Everybody in one frame of the camera. Nothing of the picture itself is kept.
struct MotionSample: Sendable {
    /// When the light reached the camera, on the clock of `CACurrentMediaTime`.
    var time: Double
    var bodies: [BodyPose]
    /// Width of the picture over its height.
    var aspect: Float = 0.75
    /// How bright the room is, 0 to 1.
    var light: Float = 0.5
}
