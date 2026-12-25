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

/// One arm that's all in the picture, in torsos.
struct BodyArm: Sendable {
    /// -1 or 1 in the picture.
    let side: Float
    let shoulder, elbow, wrist: SIMD2<Float>

    init?(_ body: BodyPose, side: Float, torso: Float) {
        let (s, e, w): (BodyPose.Joint, BodyPose.Joint, BodyPose.Joint) = side < 0 ? (.leftShoulder, .leftElbow, .leftWrist) : (.rightShoulder, .rightElbow, .rightWrist)
        guard body.sees(s), body.sees(e), body.sees(w) else { return nil }
        self.side = side
        (shoulder, elbow, wrist) = (body.point(s) / torso, body.point(e) / torso, body.point(w) / torso)
    }

    /// Straight out to the side, with the hand no further than `height` from the shoulder's. `way` is -1 for somebody
    /// with their back to the camera, whose arms are swapped.
    func isOut(within height: Float, way: Float = 1) -> Bool {
        (elbow.x - shoulder.x) * side * way > 0.33 && (wrist.x - elbow.x) * side * way > 0.30 && abs(wrist.y - shoulder.y) < height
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
