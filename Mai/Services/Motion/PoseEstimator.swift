import CoreVideo
import Vision

/// Finds joints with Vision, on the device. The picture is dropped as soon as they're
/// known. Of the face it only keeps where the head is.
struct PoseEstimator: Sendable {
    private let request = DetectHumanBodyPoseRequest()

    func bodies(in picture: CVPixelBuffer) async throws -> [BodyPose] {
        let aspect = Float(CVPixelBufferGetWidth(picture)) / Float(CVPixelBufferGetHeight(picture))
        let people = try await request.perform(on: picture).map { BodyPose($0, aspect: aspect) }
        // Keep usable skeletons ahead of partial detections when the room is full.
        guard people.count > 4 else { return people }
        return Array(people.sorted { ($0.torso ?? 0) > ($1.torso ?? 0) }.prefix(4))
    }
}

extension BodyPose {
    init(_ person: HumanBodyPoseObservation, aspect: Float) {
        self.init()
        let found = person.allJoints()
        func place(_ joint: Joint, _ names: HumanBodyPoseObservation.JointName...) {
            let known = names.compactMap { found[$0] }.filter { $0.confidence >= 0.2 }
            guard !known.isEmpty else { return }
            let sum = known.reduce(SIMD3<Float>.zero) {
                $0 + SIMD3(Float(1 - $1.location.x) * aspect, Float($1.location.y), $1.confidence)
            }
            self[joint] = sum / Float(known.count)
        }
        place(.head, .nose, .leftEar, .rightEar)
        place(.neck, .neck)
        place(.root, .root)
        place(.leftShoulder, .leftShoulder)
        place(.leftElbow, .leftElbow)
        place(.leftWrist, .leftWrist)
        place(.leftHip, .leftHip)
        place(.leftKnee, .leftKnee)
        place(.leftAnkle, .leftAnkle)
        place(.rightShoulder, .rightShoulder)
        place(.rightElbow, .rightElbow)
        place(.rightWrist, .rightWrist)
        place(.rightHip, .rightHip)
        place(.rightKnee, .rightKnee)
        place(.rightAnkle, .rightAnkle)
        // The centre joint can disappear even when Vision still sees both sides.
        restoreCentre()
    }
}
