import Foundation
import simd

/// A whole dance as it was filmed, and what happened in it. The film waits in a temporary folder,
/// the notes only ever live in memory.
struct DanceTake: Equatable, Sendable {
    /// What was going on in one picture of the film.
    struct Note: Equatable, Sendable {
        var time = 0.0
        /// Only runs forwards. A whole number is the first beat of a bar.
        var bars = 0.0
        /// Seconds into the song, if anybody knows.
        var at: Double?
        /// How hard they dance, 0 to 1.
        var energy: Float = 0
        /// Right after a drop, and the held breath before one.
        var drop: Float = 0, hush: Float = 0
        /// One world turning into the next, 0 when none does.
        var through: Float = 0
        var scene = Scene()
        /// Everybody in the picture. The first one is who Juju dances with.
        var bodies = [BodyPose]()
        /// Right after two of them touched hands, and how hard. 0 to 1.
        var touch: Float = 0
        /// How much they move as one, 0 to 1.
        var together: Float = 0
        var juju = DanceSpot()

        var body: BodyPose? { bodies.first }
    }

    /// Where they danced, and to what.
    struct Scene: Equatable, Sendable {
        /// "Supernova". Nothing while there's only the room.
        var aura: String?
        /// The colour of its light, linear.
        var glow = SIMD3<Float>(1, 1, 1)
        var song = "", artist = ""
    }

    var film: URL, size: CGSize
    /// The part of the camera's picture the film shows.
    var frame = DanceFrame()
    var notes = [Note]()

    var aspect: Float { Float(size.width / max(1, size.height)) }
    var length: Double { notes.last?.time ?? 0 }

    /// From the camera's picture to the film's. Both count in heights, with y up.
    func place(_ p: SIMD2<Float>) -> SIMD2<Float> { (p - SIMD2(frame.left, frame.bottom)) / frame.height }

    /// One note for every picture of a clip, however many the film has.
    var steady: DanceTake {
        guard length > 0 else { return self }
        var take = self, last = -1
        take.notes = (0...Int(length * ClipSheet.rate)).compactMap { k in
            let i = index(at: Double(k) / ClipSheet.rate - 0.004)
            defer { last = i }
            return i > last ? notes[i] : nil
        }
        return take
    }

    func index(at time: Double) -> Int {
        var low = 0, high = max(0, notes.count - 1)
        while low < high {
            let middle = (low + high) / 2
            if notes[middle].time < time { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
