import SwiftUI

/// Mai's expressive Headphone Companion:
/// - Tap = instant cute boop / love reaction (zero delay)
/// - Hold = lifts right headphone cup off its ear & listens until release
/// - Pauses both timeline & blink loop when backgrounded or covered by sheets
struct MaiCompanionView: View {
    let state: AgentState
    let vibe: VibePalette
    let voiceAmplitude: Float
    let lovePulseCount: Int
    var attentionPulseCount: Int = 0
    var compact: Bool = false
    var isCovered: Bool = false

    let onBoopLove: () -> Void
    let onHoldStart: () -> Void
    let onHoldEnd: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    @State private var isPressing = false
    @State private var isHoldingVoice = false
    @State private var isBlinking = false
    @State private var isBlushing = false
    @State private var isAttentionAmber = false
    @State private var hopOffset: CGFloat = 0
    @State private var shakeOffset: CGFloat = 0
    @State private var floatingNoteOpacity: Double = 0
    @State private var floatingNoteOffset: CGFloat = 0
    @State private var holdTimerTask: Task<Void, Never>?

    private var k: CGFloat { compact ? 0.78 : 1.0 }
    private var shouldPauseAnimations: Bool {
        scenePhase != .active || isCovered
    }

    var body: some View {
        TimelineView(.animation(paused: shouldPauseAnimations)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let motion = computeMotion(time: t)

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                vibe.primaryColor.opacity(colorScheme == .dark ? 0.30 : 0.22),
                                vibe.secondaryColor.opacity(colorScheme == .dark ? 0.14 : 0.08),
                                .clear
                            ],
                            center: .center,
                            startRadius: 20 * k,
                            endRadius: 175 * k
                        )
                    )
                    .frame(width: 340 * k, height: 340 * k)
                    .blur(radius: 28)
                    .allowsHitTesting(false)

                if (state == .playing || state == .speaking) && !compact {
                    soundWaves(time: t)
                        .allowsHitTesting(false)
                }

                Image(systemName: "music.note")
                    .font(.system(size: 22 * k, weight: .semibold))
                    .foregroundStyle(vibe.primaryColor)
                    .offset(x: 62 * k, y: (-102 + floatingNoteOffset) * k)
                    .opacity(floatingNoteOpacity)
                    .allowsHitTesting(false)

                Ellipse()
                    .fill(.black.opacity(colorScheme == .dark ? 0.34 : 0.09))
                    .frame(width: max(80, (132 - motion.floatY * 1.1) * k), height: 20 * k)
                    .blur(radius: 14)
                    .offset(y: 118 * k)
                    .allowsHitTesting(false)

                ZStack {
                    headphoneBand
                        .offset(y: -22 * k)

                    headphoneCup(isLeft: true)
                        .offset(x: -102 * k, y: 8 * k)

                    headphoneCup(isLeft: false)
                        .offset(
                            x: (state == .listening ? 116 : 102) * k,
                            y: (state == .listening ? -4 : 8) * k
                        )
                        .rotationEffect(
                            .degrees(state == .listening ? -26 : 0),
                            anchor: .top
                        )
                        .animation(.spring(duration: 0.44, bounce: 0.34), value: state == .listening)

                    companionBody

                    companionFace(time: t)
                        .offset(x: motion.gazeX * k, y: (6 + motion.gazeY) * k)
                }
                .rotationEffect(.degrees(motion.tiltDegrees))
                .offset(
                    x: shakeOffset,
                    y: (motion.floatY + hopOffset + (isPressing ? 4 : 0)) * k
                )
                .animation(.spring(duration: 0.34, bounce: 0.30), value: isPressing)
                .animation(.spring(duration: 0.44, bounce: 0.22), value: compact)
                .contentShape(Circle().scale(1.15))
                .gesture(unifiedTouchGesture)
            }
        }
        .task(id: shouldPauseAnimations) {
            guard !shouldPauseAnimations else {
                isBlinking = false
                return
            }
            await runNaturalBlinkLoop()
        }
        .onChange(of: lovePulseCount) { _, _ in
            triggerLoveReaction()
        }
        .onChange(of: attentionPulseCount) { _, _ in
            triggerAttentionShake()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mai")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            onBoopLove()
        }
    }

    // MARK: - Instant Tap (Boop/Love) + Hold-to-Talk Gesture

    private var unifiedTouchGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let dist = hypot(value.translation.width, value.translation.height)
                if !isPressing {
                    isPressing = true
                    isHoldingVoice = false
                    holdTimerTask?.cancel()
                    holdTimerTask = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(300))
                        guard !Task.isCancelled, isPressing else { return }
                        isHoldingVoice = true
                        onHoldStart()
                    }
                }
                if dist > 26 && !isHoldingVoice {
                    holdTimerTask?.cancel()
                }
            }
            .onEnded { value in
                holdTimerTask?.cancel()
                holdTimerTask = nil
                let wasHolding = isHoldingVoice
                isPressing = false
                isHoldingVoice = false

                if wasHolding {
                    onHoldEnd()
                } else if hypot(value.translation.width, value.translation.height) < 20 {
                    onBoopLove()
                }
            }
    }

    // MARK: - Body & Headphones

    private var companionBody: some View {
        let shape = RoundedRectangle(cornerRadius: MaiTaste.Radii.companionBody * k, style: .continuous)
        let isDark = colorScheme == .dark

        return ZStack {
            shape
                .fill(
                    LinearGradient(
                        colors: isDark
                            ? [
                                Color(hue: vibe.primaryHue, saturation: 0.26, brightness: 0.36),
                                Color(hue: vibe.secondaryHue, saturation: 0.32, brightness: 0.22)
                            ]
                            : [
                                Color(hue: vibe.primaryHue, saturation: 0.06, brightness: 0.995),
                                Color(hue: vibe.secondaryHue, saturation: 0.17, brightness: 0.94)
                            ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            shape
                .fill(
                    RadialGradient(
                        colors: [
                            vibe.primaryColor.opacity(isDark ? 0.44 : 0.26),
                            .clear
                        ],
                        center: UnitPoint(x: 0.5, y: 0.92),
                        startRadius: 10 * k,
                        endRadius: 132 * k
                    )
                )

            Ellipse()
                .fill(
                    LinearGradient(
                        colors: [.white.opacity(isDark ? 0.26 : 0.80), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 96 * k, height: 42 * k)
                .rotationEffect(.degrees(-18))
                .offset(x: -28 * k, y: -52 * k)
                .blur(radius: 3)

            shape
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            .white.opacity(isDark ? 0.38 : 0.92),
                            vibe.primaryColor.opacity(isDark ? 0.26 : 0.18),
                            .white.opacity(isDark ? 0.12 : 0.45)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.5
                )
        }
        .frame(width: 194 * k, height: 174 * k)
        .shadow(
            color: vibe.primaryColor.opacity(isDark ? 0.32 : 0.18),
            radius: 26,
            y: 12
        )
    }

    private var headphoneBand: some View {
        let isDark = colorScheme == .dark
        return ZStack {
            HeadbandArchShape()
                .stroke(
                    LinearGradient(
                        colors: isDark
                            ? [Color.white.opacity(0.42), Color.white.opacity(0.24), Color.white.opacity(0.42)]
                            : [Color(white: 0.88), Color(white: 0.76), Color(white: 0.86)],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: 14 * k, lineCap: .round)
                )
                .frame(width: 214 * k, height: 200 * k)

            HeadbandArchShape()
                .trim(from: 0.20, to: 0.80)
                .stroke(
                    .white.opacity(isDark ? 0.34 : 0.78),
                    style: StrokeStyle(lineWidth: 4.5 * k, lineCap: .round)
                )
                .frame(width: 214 * k, height: 200 * k)
                .offset(y: -2 * k)
        }
        .shadow(color: .black.opacity(isDark ? 0.32 : 0.08), radius: 8, y: 4)
    }

    private func headphoneCup(isLeft: Bool) -> some View {
        let isDark = colorScheme == .dark
        let cupShape = Capsule(style: .continuous)
        let dotColor: Color = isAttentionAmber
            ? Color.orange
            : vibe.primaryColor.opacity(state == .playing || state == .listening ? 0.95 : 0.45)

        return ZStack {
            Capsule(style: .continuous)
                .fill(isDark ? Color.white.opacity(0.18) : Color(white: 0.83))
                .frame(width: 20 * k, height: 64 * k)
                .offset(x: (isLeft ? 10 : -10) * k)

            cupShape
                .fill(
                    LinearGradient(
                        colors: isDark
                            ? [
                                Color(hue: vibe.primaryHue, saturation: 0.16, brightness: 0.46),
                                Color(hue: vibe.primaryHue, saturation: 0.22, brightness: 0.26)
                            ]
                            : [
                                Color.white,
                                Color(hue: vibe.primaryHue, saturation: 0.10, brightness: 0.90)
                            ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    cupShape
                        .strokeBorder(.white.opacity(isDark ? 0.36 : 0.90), lineWidth: 1.2)
                )
                .frame(width: 34 * k, height: 74 * k)
                .shadow(color: .black.opacity(isDark ? 0.32 : 0.12), radius: 10, y: 5)

            Circle()
                .fill(dotColor)
                .frame(width: 6 * k, height: 6 * k)
                .offset(x: (isLeft ? -4 : 4) * k, y: 14 * k)
        }
    }

    // MARK: - Expressive Minimal Face

    private func companionFace(time: TimeInterval) -> some View {
        let ink = colorScheme == .dark ? Color.white.opacity(0.92) : Color(white: 0.14)
        let cheekColor = Color(hue: 0.98, saturation: 0.56, brightness: 0.96)
        let cheekOpacity: Double = isBlushing ? 0.55 : (state == .playing ? 0.28 : 0.15)

        return ZStack {
            HStack(spacing: 86 * k) {
                Ellipse()
                    .fill(cheekColor.opacity(cheekOpacity))
                    .frame(width: 24 * k, height: 13 * k)
                    .blur(radius: 3)
                Ellipse()
                    .fill(cheekColor.opacity(cheekOpacity))
                    .frame(width: 24 * k, height: 13 * k)
                    .blur(radius: 3)
            }
            .offset(y: 16 * k)
            .animation(.easeInOut(duration: 0.35), value: isBlushing)
            .animation(.easeInOut(duration: 0.45), value: state)

            VStack(spacing: 12 * k) {
                HStack(spacing: 42 * k) {
                    eyeView(ink: ink)
                        .frame(width: 24 * k, height: 24 * k)
                    eyeView(ink: ink)
                        .frame(width: 24 * k, height: 24 * k)
                }

                mouthView(ink: ink, time: time)
                    .frame(width: 32 * k, height: 22 * k)
            }
        }
    }

    @ViewBuilder
    private func eyeView(ink: Color) -> some View {
        if isBlushing || (state == .playing && !isBlinking) {
            HappyEyeArc()
                .stroke(ink, style: StrokeStyle(lineWidth: 4.5 * k, lineCap: .round))
                .frame(width: 22 * k, height: 11 * k)
        } else if isBlinking {
            Capsule()
                .fill(ink)
                .frame(width: 20 * k, height: 3.5 * k)
        } else if state == .listening {
            ZStack(alignment: .topTrailing) {
                Capsule()
                    .fill(ink)
                    .frame(width: 17 * k, height: 24 * k)
                Circle()
                    .fill(.white.opacity(0.9))
                    .frame(width: 5.5 * k, height: 5.5 * k)
                    .offset(x: -3 * k, y: 4 * k)
            }
        } else if state == .thinking {
            ZStack(alignment: .topTrailing) {
                Capsule()
                    .fill(ink)
                    .frame(width: 16 * k, height: 20 * k)
                Circle()
                    .fill(.white.opacity(0.85))
                    .frame(width: 4.5 * k, height: 4.5 * k)
                    .offset(x: -3 * k, y: 3.5 * k)
            }
        } else {
            ZStack(alignment: .topTrailing) {
                Capsule()
                    .fill(ink)
                    .frame(width: 15 * k, height: 21 * k)
                Circle()
                    .fill(.white.opacity(0.85))
                    .frame(width: 4.5 * k, height: 4.5 * k)
                    .offset(x: -2.5 * k, y: 3.5 * k)
            }
        }
    }

    @ViewBuilder
    private func mouthView(ink: Color, time: TimeInterval) -> some View {
        switch state {
        case .speaking:
            let openHeight = (7 + CGFloat(voiceAmplitude) * 14) * k
            Capsule()
                .fill(ink)
                .frame(width: (18 + CGFloat(voiceAmplitude) * 6) * k, height: openHeight)
                .animation(.easeOut(duration: 0.08), value: voiceAmplitude)

        case .listening:
            let d = (8 + CGFloat(voiceAmplitude) * 5) * k
            Circle()
                .fill(ink.opacity(0.85))
                .frame(width: d, height: d)
                .animation(.easeOut(duration: 0.09), value: voiceAmplitude)

        case .thinking:
            Capsule()
                .fill(ink.opacity(0.75))
                .frame(width: 12 * k, height: 3.5 * k)
                .offset(x: CGFloat(sin(time * 2.4) * 2.5) * k)

        default:
            SmileArc()
                .stroke(ink, style: StrokeStyle(lineWidth: 3.8 * k, lineCap: .round))
                .frame(width: (isBlushing ? 24 : 18) * k, height: (isBlushing ? 10 : 8) * k)
        }
    }

    private func soundWaves(time: TimeInterval) -> some View {
        let pulse = 0.5 + 0.5 * sin(time * (state == .speaking ? 6.0 : 3.2))
        let levelBoost = state == .speaking ? Double(voiceAmplitude) * 0.28 : 0.14
        let alpha = (0.18 + levelBoost) * (0.65 + 0.35 * pulse)

        return HStack(spacing: 248) {
            SoundWaveArc(isLeft: true)
                .stroke(vibe.primaryColor.opacity(alpha), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .frame(width: 18, height: 46)
                .offset(x: -4 * pulse)

            SoundWaveArc(isLeft: false)
                .stroke(vibe.primaryColor.opacity(alpha), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .frame(width: 18, height: 46)
                .offset(x: 4 * pulse)
        }
        .offset(y: 6)
    }

    private struct CompanionMotion {
        var floatY: CGFloat
        var tiltDegrees: Double
        var gazeX: CGFloat
        var gazeY: CGFloat
    }

    private func computeMotion(time: TimeInterval) -> CompanionMotion {
        switch state {
        case .playing:
            let tempo = 2.6 + vibe.energy * 2.2
            let beat = sin(time * tempo)
            let sway = sin(time * (tempo * 0.5))
            return CompanionMotion(
                floatY: CGFloat(-abs(beat) * (6.5 + vibe.energy * 4.0)),
                tiltDegrees: sway * 4.5,
                gazeX: CGFloat(sway * 2.5),
                gazeY: -1
            )

        case .listening:
            return CompanionMotion(
                floatY: CGFloat(sin(time * 1.8) * 3.0) - 4,
                tiltDegrees: -6.5,
                gazeX: 4,
                gazeY: -2
            )

        case .thinking:
            let drift = sin(time * 2.1)
            return CompanionMotion(
                floatY: CGFloat(sin(time * 2.4) * 5.0),
                tiltDegrees: 4.5 + drift * 2.5,
                gazeX: CGFloat(5 + drift * 4),
                gazeY: -5
            )

        case .speaking:
            let nod = sin(time * 5.2) * Double(max(0.25, voiceAmplitude))
            return CompanionMotion(
                floatY: CGFloat(-voiceAmplitude * 6.0 + Float(sin(time * 2.5) * 2.5)),
                tiltDegrees: nod * 3.2,
                gazeX: 0,
                gazeY: 0
            )

        case .idle, .paused:
            let breathe = sin(time * 1.55)
            return CompanionMotion(
                floatY: CGFloat(breathe * 5.5),
                tiltDegrees: sin(time * 0.8) * 1.4,
                gazeX: 0,
                gazeY: 0
            )
        }
    }

    private func runNaturalBlinkLoop() async {
        while !Task.isCancelled {
            let wait = Double.random(in: 2.8...5.2)
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { break }
            withAnimation(.easeInOut(duration: 0.07)) { isBlinking = true }
            try? await Task.sleep(for: .milliseconds(130))
            withAnimation(.easeInOut(duration: 0.09)) { isBlinking = false }
        }
    }

    private func triggerLoveReaction() {
        withAnimation(.spring(duration: 0.24, bounce: 0.45)) {
            isBlushing = true
            hopOffset = -18
        }
        floatingNoteOffset = 10
        floatingNoteOpacity = 0.95
        withAnimation(.easeOut(duration: 0.95)) {
            floatingNoteOffset = -38
            floatingNoteOpacity = 0
        }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(220))
            withAnimation(.spring(duration: 0.36, bounce: 0.42)) {
                hopOffset = 0
            }
            try? await Task.sleep(for: .milliseconds(1300))
            withAnimation(.easeOut(duration: 0.4)) {
                isBlushing = false
            }
        }
    }

    private func triggerAttentionShake() {
        isAttentionAmber = true
        Task { @MainActor in
            for offset in [-10.0, 10.0, -6.0, 6.0, 0.0] {
                withAnimation(.easeInOut(duration: 0.07)) {
                    shakeOffset = CGFloat(offset)
                }
                try? await Task.sleep(for: .milliseconds(75))
            }
            try? await Task.sleep(for: .milliseconds(1400))
            withAnimation(.easeOut(duration: 0.35)) {
                isAttentionAmber = false
            }
        }
    }
}

private struct HeadbandArchShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let left = CGPoint(x: rect.minX + 6, y: rect.midY + 14)
        let right = CGPoint(x: rect.maxX - 6, y: rect.midY + 14)
        path.move(to: left)
        path.addCurve(
            to: right,
            control1: CGPoint(x: rect.minX + 6, y: rect.minY - 8),
            control2: CGPoint(x: rect.maxX - 6, y: rect.minY - 8)
        )
        return path
    }
}

private struct HappyEyeArc: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.midX, y: rect.minY - 2)
        )
        return path
    }
}

private struct SmileArc: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.midX, y: rect.maxY + 2)
        )
        return path
    }
}

private struct SoundWaveArc: Shape {
    let isLeft: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        if isLeft {
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addQuadCurve(
                to: CGPoint(x: rect.maxX, y: rect.maxY),
                control: CGPoint(x: rect.minX, y: rect.midY)
            )
        } else {
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addQuadCurve(
                to: CGPoint(x: rect.minX, y: rect.maxY),
                control: CGPoint(x: rect.maxX, y: rect.midY)
            )
        }
        return path
    }
}
