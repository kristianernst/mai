import simd

/// Something the dancer is doing that light, dust or confetti around it can answer.
/// The choreography says what happens, the effects decide what that looks like.
struct DanceMoment: Equatable, Sendable {
    enum Kind: UInt32, CaseIterable, Sendable {
        case takeOff, land, stomp, spin, helicopter, slide, drop, clap, wave, cheer, freeze, pose
    }
    /// A new number for every new moment, also when it's the same kind again.
    var id = 0
    var kind = Kind.land
    /// Seconds since it began, and how far along a longer one is, 0 to 1.
    var age: Float = 0, progress: Float = 0
    /// How big it is, 0 to 1, and which way it goes, -1 or 1.
    var strength: Float = 1, side: Float = 1
    /// Where it happens, in the space of `CompanionScene.transform`. The floor is at -0.52.
    var place = SIMD3<Float>(0, -0.52, 0)
}
