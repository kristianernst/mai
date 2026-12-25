import SwiftUI

/// Mai as large as there is room for, in front of the chosen disc. Drag to turn, tap for a heart.
struct CompanionPortrait: View {
    let orchestrator: MaiOrchestrator
    /// A page lies on top. Nothing is drawn for nobody.
    let isCovered: Bool

    @AppStorage("mai.companion") private var savedLook = Data()
    @AppStorage("mai.player") private var savedDisc = Data()
    @State private var motion = CompanionMotion()
    @State private var turn = 0.0
    @State private var isLoving = false
    @State private var isPressed = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var look: CompanionLook { CompanionLook(saved: savedLook) }

    var body: some View {
        let tint = orchestrator.vibe.primaryColor
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height * 1.06, 520)
            ZStack {
                PushedDisc(id: PlayerLook(saved: savedDisc).discItem.id, label: orchestrator.currentTrack?.labelImage, tint: tint, side: side * 0.78)
                    .offset(y: -side * 0.02)
                TimelineView(.animation(paused: reduceMotion || phase != .active || isCovered)) { tick in
                    figure(side, tint, tick.date)
                        .id(look.character)
                        .transition(.opacity.combined(with: .scale(scale: 0.88)))
                        .animation(reduceMotion ? nil : MaiTaste.Motion.morph, value: look.character)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .contentShape(Rectangle())
        .onTapGesture { isLoving = true }
        .gesture(DragGesture(minimumDistance: 8)
            .onChanged { if !reduceMotion { turn = max(-2.8, min(2.8, $0.translation.width * 0.011)) } }
            .onEnded { _ in turn = 0 })
        .onChange(of: look) { isPressed = true }
        .task(id: isPressed) {
            guard isPressed else { return }
            try? await Task.sleep(for: .milliseconds(130))
            isPressed = false
        }
        .task(id: isLoving) {
            guard isLoving else { return }
            try? await Task.sleep(for: .seconds(1.05))
            if !Task.isCancelled { isLoving = false }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(look.character.name), \(look.pads.name)")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Shows heart eyes")
        .accessibilityAction { isLoving = true }
    }

    private func figure(_ side: CGFloat, _ tint: Color, _ date: Date) -> some View {
        let state: AgentState = orchestrator.state == .speaking ? .speaking : .playing
        let pose = CompanionMotion.Pose(state: state, isPressed: isPressed, isLoving: isLoving, energy: 0.6, tint: tint)
        if reduceMotion { motion.place(pose) } else { motion.advance(to: date, pose: pose, sound: orchestrator.voice.level) }
        return CompanionBody(look: look, motion: motion, side: side, tint: tint, isDark: scheme == .dark,
                             pose: pose, turn: reduceMotion ? 0 : turn)
    }
}

/// A new disc slips in behind Mai and gets a push by hand.
private struct PushedDisc: View {
    let id: PlayerItem.ID
    let label: UIImage?
    let tint: Color
    let side: CGFloat
    @State private var shown: PlayerItem.ID?
    @State private var isOut = true
    @State private var isTurning = false
    @State private var spin = Spin()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !isTurning)) { tick in
            CollectibleDisc(id: shown ?? id, label: label, tint: tint, angle: spin.turn(to: tick.date))
        }
        .frame(width: side, height: side)
        .shadow(color: .black.opacity(0.18), radius: side * 0.05, y: side * 0.03)
        .scaleEffect(isOut ? 1 : 0.5)
        .animation(reduceMotion ? nil : .spring(duration: 0.46, bounce: 0.2), value: isOut)
        .accessibilityHidden(true)
        .task(id: id) { await change() }
    }

    private func change() async {
        PlayerLibrary.shared.preload(id)
        guard let before = shown, before != id else { return shown = id }
        guard !reduceMotion else { return shown = id }
        isOut = false
        try? await Task.sleep(for: .milliseconds(190))
        // A quick second choice takes over from here and brings the disc back out.
        guard !Task.isCancelled else { return }
        shown = id
        isOut = true
        spin.push()
        isTurning = true
        try? await Task.sleep(for: .seconds(7))
        if !Task.isCancelled { isTurning = false }
    }

    @MainActor
    private final class Spin {
        private var angle = 0.0, speed = 0.0
        private var last: Date?

        func push() { speed = 130; last = nil }

        func turn(to date: Date) -> Double {
            let seconds = min(0.1, max(0, date.timeIntervalSince(last ?? date)))
            last = date
            speed *= exp(-seconds / 1.5)
            if speed < 0.6 { speed = 0 }
            angle = (angle + speed * seconds).truncatingRemainder(dividingBy: 360)
            return angle
        }
    }
}

extension CompanionLook {
    init(saved data: Data) { self = (try? JSONDecoder().decode(CompanionLook.self, from: data)) ?? CompanionLook() }
}

extension CompanionLook.Character {
    var name: String { self == .stereo ? "Stereo" : "Chirp" }
}
