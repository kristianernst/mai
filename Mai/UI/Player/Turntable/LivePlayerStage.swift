import SwiftUI

/// A `PlayerStage` with its own clock, for wherever a song is playing.
///
/// It asks for every frame the display offers while a part is on the move, for
/// sixty a second while a record simply turns, and for none at all once it is still.
/// Left paused, the arm goes home and the lid comes down.
struct LivePlayerStage: View {
    let look: PlayerLook
    let motion: PlayerMotion
    let artwork: UIImage?
    let tint: Color
    let isDark: Bool
    let isPlaying: Bool
    let song: String?
    /// Something is in front of it, so there is no reason to draw.
    var isCovered = false
    /// Where the song is, 0 to 1, and how loud it is right now, 0 to 1.
    let sound: () -> (progress: Double, level: Double)
    var onSeek: ((Double) -> Void)?
    var onScrub: ((Double?) -> Void)?
    var onPower: (() -> Void)?

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: motion.isSteady ? 1 / 60 : nil, paused: motion.isResting || isCovered || scenePhase != .active)) { tick in
            stage(at: tick.date)
        }
        .onChange(of: isPlaying) { motion.wake() }
        .onChange(of: song) { motion.wake() }
        .onChange(of: artwork) { motion.wake() }
        .onChange(of: tint) { motion.wake() }
        .task(id: isPlaying) {
            guard !isPlaying else { return }
            try? await Task.sleep(for: .seconds(45))
            if !Task.isCancelled { motion.sleep() }
        }
        .task(id: isPlaying && reduceMotion) {
            // Nothing turns, but the arm still shows how far the song has come.
            while isPlaying, reduceMotion, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                motion.wake()
            }
        }
    }

    private func stage(at date: Date) -> PlayerStage {
        let now = sound()
        motion.advance(to: date, isPlaying: isPlaying, progress: now.progress, level: now.level, song: song)
        var stage = PlayerStage(look: look, motion: motion, artwork: artwork, tint: tint, isDark: isDark)
        if let onSeek { stage = stage.onSeek(onSeek) }
        if let onScrub { stage = stage.onScrub(onScrub) }
        if let onPower { stage = stage.onPower(onPower) }
        return stage
    }
}
