import SwiftUI

struct MaiCompanionView: View {
    let state: AgentState
    let vibe: VibePalette
    let voice: VoiceActivity
    let lovePulseCount: Int
    var attentionPulseCount: Int = 0
    /// Goes up when someone asks for a trick.
    var trickCount: Int = 0
    var trick = CompanionStep.somersault
    var isCovered: Bool = false

    let onTap: () -> Void
    let onHoldStart: () -> Void
    let onHoldEnd: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage("mai.companion") private var savedLook = Data()
    @State private var motion = CompanionMotion()
    @State private var isPressing = false
    @GestureState private var isTouching = false
    @State private var isHoldingVoice = false
    @State private var holdTimerTask: Task<Void, Never>?
    @State private var reaction: Reaction?
    @State private var isSettled = false

    private enum Reaction: Equatable {
        case love(Int), attention(Int), trick(Int)
    }

    private var pose: CompanionMotion.Pose {
        var pose = CompanionMotion.Pose(state: state, isPressed: isPressing, energy: vibe.energy, tint: vibe.primaryColor)
        switch reaction {
        case .love: pose.isLoving = true
        case .attention: pose.isUneasy = true
        case .trick(let count): (pose.trick, pose.trickStep) = (count, trick)
        case nil: break
        }
        return pose
    }

    private var isTalking: Bool { state == .listening || state == .thinking || state == .speaking }

    var body: some View {
        let pose = pose
        let look = (try? JSONDecoder().decode(CompanionLook.self, from: savedLook)) ?? CompanionLook()
        GeometryReader { geo in
            let side = max(1, min(geo.size.width, geo.size.height))
            // Draw every frame the display offers while something is changing,
            // then save power once Mai is only floating.
            TimelineView(.animation(minimumInterval: isTalking || state == .playing || reaction != nil || !isSettled ? nil : 1 / 30,
                                    paused: scenePhase != .active || isCovered || reduceMotion)) { tick in
                figure(side: side, date: tick.date, pose: pose, look: look)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 40).scale(0.76))
        .gesture(unifiedTouchGesture)
        // iOS can take a touch away, say for Notification Center. The gesture
        // never ends then, but it does reset.
        .onChange(of: isTouching) { if !isTouching, isPressing { release() } }
        .onDisappear(perform: release)
        .onChange(of: lovePulseCount) { reaction = .love(lovePulseCount) }
        .onChange(of: attentionPulseCount) { reaction = .attention(attentionPulseCount) }
        .onChange(of: trickCount) { reaction = .trick(trickCount) }
        .task(id: reaction) {
            guard reaction != nil else { return }
            var length = 1.25
            if case .trick = reaction { length = trick.seconds }
            try? await Task.sleep(for: .seconds(length))
            guard !Task.isCancelled else { return }
            reaction = nil
        }
        .task(id: pose) {
            isSettled = false
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { isSettled = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Juju")
        .accessibilityValue(status)
        .accessibilityHint(state == .listening ? "Tap to send" : "Tap to talk")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onTap() }
    }

    private var status: String {
        switch state {
        case .listening: "Listening"
        case .thinking: "Thinking"
        case .speaking: "Speaking"
        case .idle, .playing, .paused: ""
        }
    }

    private func figure(side: CGFloat, date: Date, pose: CompanionMotion.Pose, look: CompanionLook) -> some View {
        if reduceMotion { motion.place(pose) } else { motion.advance(to: date, pose: pose, sound: voice.level) }
        return CompanionBody(look: look, motion: motion, side: side, tint: motion.tint, isDark: scheme == .dark, pose: pose)
    }

    // One recognizer decides between a tap and a hold, so neither can also fire the other.
    private var unifiedTouchGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { value in
                if !isPressing {
                    isPressing = true
                    holdTimerTask = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(260))
                        guard !Task.isCancelled, isPressing, state != .listening else { return }
                        isHoldingVoice = true
                        onHoldStart()
                    }
                }
                if hypot(value.translation.width, value.translation.height) > 26 && !isHoldingVoice {
                    holdTimerTask?.cancel()
                }
            }
            .onEnded { value in
                let isTap = !isHoldingVoice && hypot(value.translation.width, value.translation.height) < 20
                release()
                if isTap { onTap() }
            }
    }

    private func release() {
        holdTimerTask?.cancel()
        holdTimerTask = nil
        isPressing = false
        guard isHoldingVoice else { return }
        isHoldingVoice = false
        onHoldEnd()
    }
}
