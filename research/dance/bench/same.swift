// Prints a fingerprint of every number the rig produces, over long and eventful runs.
// Built against the old and the new files, both have to print the same.
import Foundation
import simd

enum AgentState: Equatable, Sendable { case idle, playing, paused, listening, thinking, speaking }

var hash: UInt64 = 14695981039346656037, frames = 0, moves = 0
@MainActor func take(_ scene: CompanionScene) {
    withUnsafeBytes(of: scene) { bytes in for byte in bytes { hash = (hash ^ UInt64(byte)) &* 1099511628211 } }
    frames += 1
}
for character in CompanionLook.Character.allCases {
    for genre in CompanionGenre.allCases {
        for rate in [30, 60, 120] {
            for metered in [false, true] {
                var rig = CompanionRig(), f = CompanionFrame(), last: CompanionChoreography.Figure?
                f.genre = genre
                f.track = 31 * genre.rawValue + rate
                for i in 0..<(240 * rate) {
                    let t = Double(i) / Double(rate)
                    f.time = t
                    f.beat = (t * 4.72).truncatingRemainder(dividingBy: 2 * .pi)
                    let scene = Int(t) % 47
                    (f.isPlaying, f.isPaused, f.isListening, f.isSpeaking) = (scene < 40, scene == 40 || scene == 41, scene == 42, scene > 43)
                    f.dots = scene == 43 ? 1 : 0
                    f.bars = scene > 43 ? 1 : 0
                    f.level = scene > 41 ? Float(abs(sin(t * 9))) : 0
                    f.hearts = Int(t) % 97 == 20 ? 1 : 0
                    f.press = Int(t) % 61 == 7 ? 1 : 0
                    f.energy = Float(0.5 + 0.5 * sin(t / 9))
                    f.bands = metered ? SIMD3(repeating: Int(t) % 30 < 12 ? 0.15 : 0.92) : nil
                    take(rig.step(f, look: CompanionLook(character: character), still: Int(t) == 200))
                    if rig.choreography.figure != last { last = rig.choreography.figure; if last != nil { moves += 1 } }
                }
            }
        }
    }
}
print(String(hash, radix: 16), frames, "frames,", moves, "moves")
