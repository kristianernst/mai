/// The few moves Mai knows how to answer.
enum DanceMove: String, CaseIterable, Sendable {
    case jump, spin, clap, wave, squat, armsUp, freeze
}

struct DanceCue: Equatable, Sendable {
    var move: DanceMove
    /// When Mai was sure of it, on the camera's clock.
    var time: Double
    /// 0 for a small one, 1 for all you've got.
    var strength: Float = 1
    /// The side of the picture it came from, -1 or 1.
    var side: Float = 1
}
