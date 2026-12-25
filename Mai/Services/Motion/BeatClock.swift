import Foundation
import simd

/// One beat for both dancers. The song leads while Mai can hear it, and the person
/// leads when it can't. Beats only ever run forwards, faster or slower to catch up.
struct BeatClock: Sendable {
    enum Leader: Equatable, Sendable { case song, dancer, nobody }

    private(set) var leader = Leader.nobody
    private(set) var beats = 0.0
    /// Beats per second.
    private(set) var tempo = 1.8
    private var song = PulseFinder(), body = PulseFinder()
    private var last: Double?, heard = 0.0
    /// How loud each band has been, and how much it usually rises.
    private var hush = SIMD3<Float>.zero, usual = SIMD3<Float>(repeating: 0.05)

    /// Bass, mids and treble as they sound right now.
    mutating func hear(_ bands: SIMD3<Float>, at time: Double) {
        // Every band has a say of its own. Often only the hi-hat gives the beat away.
        let rise = simd_max(.zero, bands - hush), dt = Float(min(0.1, max(0, time - heard)))
        song.hear((rise / (usual + 0.01)).sum(), at: time)
        hush += (bands - hush) * (1 - exp(-dt * 9))
        usual += (rise - usual) * (1 - exp(-dt * 0.4))
        heard = time
    }

    /// `drop` peaks when the dancer's weight is at its lowest, on the beat.
    mutating func feel(_ drop: Float, at time: Double) { body.hear(drop, at: time) }

    @discardableResult
    mutating func advance(to time: Double) -> Double {
        let dt = min(0.1, max(0, time - (last ?? time)))
        last = time
        if time - heard < 0.6, song.confidence > (leader == .song ? 0.18 : 0.32) { leader = .song }
        else if body.confidence > (leader == .dancer ? 0.2 : 0.4) { leader = .dancer }
        else { leader = .nobody }

        var error = 0.0
        if leader != .nobody, let goal = leader == .song ? song.tempo : body.tempo,
           let phase = (leader == .song ? song : body).phase(at: time) {
            tempo += (goal - tempo) * (1 - exp(-dt * 5))
            error = phase - beats
            error -= error.rounded()
        } else {
            tempo += (1.8 - tempo) * (1 - exp(-dt * 0.4))
        }
        beats += dt * tempo * (1 + min(0.4, max(-0.4, error * 2.4)))
        return beats
    }
}
