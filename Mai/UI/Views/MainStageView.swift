import SwiftUI

/// Mai's two-surface Liquid Glass stage:
/// 1. Companion (Home): Mai headphone buddy + optional floating Now Playing pill when playing
/// 2. Now Playing: Vinyl sleeve + scrubber + in-place Apple Music synced lyrics toggle
struct MainStageView: View {
    @Bindable var orchestrator: MaiOrchestrator
    @Environment(\.scenePhase) private var scenePhase

    @State private var showNowPlaying = false
    @State private var showLyrics = false
    @State private var showSettings = false
    @State private var showQueue = false
    @State private var steerDraft = ""
    @FocusState private var isSteerFieldFocused: Bool
    @Namespace private var glassNamespace

    var body: some View {
        ZStack {
            AmbientAtmosphereView(vibe: orchestrator.vibe, state: orchestrator.state)

            if showNowPlaying {
                SongStageCardView(
                    orchestrator: orchestrator,
                    showLyrics: $showLyrics,
                    onOpenQueue: { showQueue = true },
                    onDismiss: {
                        withAnimation(MaiTaste.Motion.morph) {
                            showNowPlaying = false
                            showLyrics = false
                        }
                    }
                )
                .padding(.top, 64)
                .padding(.bottom, 16)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                companionSurface
                    .padding(.top, 64)
                    .padding(.bottom, 16)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .ignoresSafeArea(.keyboard)
        .overlay(alignment: .top) {
            topBar
                .padding(.top, MaiTaste.Spacing.topBarTop)
                .padding(.horizontal, MaiTaste.Spacing.screenHorizontal)
                .opacity(orchestrator.state == .listening ? 0 : 1)
                .allowsHitTesting(orchestrator.state != .listening)
                .animation(.easeOut(duration: 0.22), value: orchestrator.state == .listening)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 14) {
                if !showNowPlaying,
                   orchestrator.state != .listening,
                   let track = orchestrator.currentTrack {
                    floatingNowPlayingPill(track: track)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                morphingLiquidGlassDock
            }
            .padding(.bottom, orchestrator.isListeningKeyboardMode ? 12 : 22)
            .padding(.horizontal, MaiTaste.Spacing.screenHorizontal)
            .animation(MaiTaste.Motion.morph, value: showNowPlaying)
            .animation(MaiTaste.Motion.morph, value: orchestrator.currentTrack?.id)
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheetView(orchestrator: orchestrator)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showQueue) {
            UpNextSheetView(orchestrator: orchestrator)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .onChange(of: orchestrator.isListeningKeyboardMode) { _, keyboardMode in
            isSteerFieldFocused = keyboardMode
        }
        .onChange(of: orchestrator.state) { _, newState in
            if newState == .listening && showNowPlaying {
                withAnimation(MaiTaste.Motion.morph) { showNowPlaying = false }
            }
        }
    }

    // MARK: - Companion Surface (Home)

    private var companionSurface: some View {
        VStack(spacing: 18) {
            MaiCompanionView(
                state: orchestrator.state,
                vibe: orchestrator.vibe,
                voiceAmplitude: orchestrator.voiceAmplitude,
                lovePulseCount: orchestrator.lovePulseCount,
                attentionPulseCount: orchestrator.attentionPulseCount,
                compact: orchestrator.isListeningKeyboardMode,
                isCovered: showSettings || showQueue,
                onBoopLove: { orchestrator.send(.loveCurrentTrack) },
                onHoldStart: { orchestrator.send(.beginVoiceSteer) },
                onHoldEnd: { orchestrator.send(.finishVoiceSteer) }
            )

            if let error = orchestrator.lastError, orchestrator.state != .listening {
                Text(error)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                    .transition(.opacity)
            }
        }
        .offset(y: orchestrator.isListeningKeyboardMode ? -14 : -10)
        .animation(.easeInOut(duration: 0.25), value: orchestrator.lastError)
    }

    // MARK: - Minimal Top Bar

    private var topBar: some View {
        HStack {
            if showNowPlaying {
                Button {
                    withAnimation(MaiTaste.Motion.morph) {
                        showNowPlaying = false
                        showLyrics = false
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.82))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .transition(.scale(scale: 0.8).combined(with: .opacity))
                .accessibilityLabel("Back to Mai")
            }

            Spacer()

            Button {
                showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.80))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Settings")
        }
        .animation(MaiTaste.Motion.morph, value: showNowPlaying)
    }

    // MARK: - Floating Liquid Glass Now-Playing Pill (Door to Now Playing & Lyrics)

    private func floatingNowPlayingPill(track: Track) -> some View {
        let duration = max(1, orchestrator.durationSeconds)
        let progress = max(0, min(1, orchestrator.elapsedSeconds / duration))

        return HStack(spacing: 11) {
            Button {
                withAnimation(MaiTaste.Motion.morph) {
                    showLyrics = false
                    showNowPlaying = true
                }
            } label: {
                HStack(spacing: 11) {
                    TrackArtworkView(track: track, vibe: orchestrator.vibe, cornerRadius: MaiTaste.Radii.miniSleeve)
                        .frame(width: 38, height: 38)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(MaiTaste.Typography.miniTitle)
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Text(track.artist)
                            .font(MaiTaste.Typography.miniArtist)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.primary.opacity(0.10))
                                Capsule()
                                    .fill(orchestrator.vibe.primaryColor.opacity(0.85))
                                    .frame(width: max(4, geo.size.width * progress))
                            }
                        }
                        .frame(height: 2.5)
                        .padding(.top, 2)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(MaiTaste.Motion.morph) {
                    showLyrics = true
                    showNowPlaying = true
                }
            } label: {
                Image(systemName: "quote.bubble")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.75))
                    .frame(width: 34, height: 34)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Lyrics")
        }
        .padding(.leading, 9)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .glassEffect(.regular.interactive(), in: .capsule)
        .frame(maxWidth: 340)
    }

    // MARK: - Morphing Liquid Glass Dock

    private var morphingLiquidGlassDock: some View {
        GlassEffectContainer(spacing: 12) {
            Group {
                if orchestrator.state == .listening && orchestrator.isListeningKeyboardMode {
                    keyboardSteerDock
                } else if orchestrator.state == .listening {
                    activeListeningDock
                } else {
                    defaultControlDock
                }
            }
        }
        .animation(MaiTaste.Motion.morph, value: orchestrator.state)
        .animation(.spring(duration: 0.42, bounce: 0.22), value: orchestrator.isListeningKeyboardMode)
    }

    private var defaultControlDock: some View {
        let isAnimatingSymbol = scenePhase == .active && (orchestrator.state == .speaking || orchestrator.state == .thinking)

        return HStack(spacing: MaiTaste.Spacing.dockButtonGap) {
            Button {
                orchestrator.send(.togglePlayPause)
            } label: {
                Image(systemName: playPauseSymbol)
                    .font(.system(size: 19, weight: .medium))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(.primary.opacity(0.82))
                    .frame(width: 58, height: 58)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .glassEffectID("dock.left", in: glassNamespace)
            .glassEffectTransition(.matchedGeometry)
            .accessibilityLabel((orchestrator.state == .playing || orchestrator.state == .speaking) ? "Pause" : "Play")

            Button {
                orchestrator.send(.beginVoiceSteer)
            } label: {
                Image(systemName: centerActionSymbol)
                    .font(.system(size: 23, weight: .medium))
                    .symbolEffect(.variableColor.iterative, isActive: isAnimatingSymbol)
                    .foregroundStyle(.primary.opacity(0.92))
                    .frame(width: 72, height: 72)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(
                .regular.tint(orchestrator.vibe.primaryColor.opacity(0.22)).interactive(),
                in: .circle
            )
            .glassEffectID("dock.center", in: glassNamespace)
            .glassEffectTransition(.matchedGeometry)
            .accessibilityLabel("Speak to Mai")

            Button {
                orchestrator.send(.next)
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.82))
                    .frame(width: 58, height: 58)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .glassEffectID("dock.right", in: glassNamespace)
            .glassEffectTransition(.matchedGeometry)
            .accessibilityLabel("Next")
        }
    }

    private var activeListeningDock: some View {
        HStack(spacing: 16) {
            Button {
                orchestrator.send(.toggleKeyboardSteer)
            } label: {
                Image(systemName: "keyboard")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.82))
                    .frame(width: 54, height: 54)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .glassEffectID("dock.left", in: glassNamespace)
            .glassEffectTransition(.matchedGeometry)
            .accessibilityLabel("Type")

            Button {
                orchestrator.send(.finishVoiceSteer)
            } label: {
                Image(systemName: "waveform")
                    .font(.system(size: 22, weight: .semibold))
                    .symbolEffect(.variableColor.iterative, isActive: scenePhase == .active)
                    .foregroundStyle(.primary.opacity(0.92))
                    .frame(width: 112, height: 64)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassEffect(
                .regular.tint(orchestrator.vibe.primaryColor.opacity(0.32)).interactive(),
                in: .capsule
            )
            .glassEffectID("dock.center", in: glassNamespace)
            .glassEffectTransition(.matchedGeometry)
            .accessibilityLabel("Send speech")

            Button {
                orchestrator.send(.cancelVoiceSteer)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.82))
                    .frame(width: 54, height: 54)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .glassEffectID("dock.right", in: glassNamespace)
            .glassEffectTransition(.matchedGeometry)
            .accessibilityLabel("Cancel")
        }
    }

    private var keyboardSteerDock: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                TextField("Steer the vibe…", text: $steerDraft)
                    .textInputAutocapitalization(.sentences)
                    .submitLabel(.send)
                    .focused($isSteerFieldFocused)
                    .padding(.leading, 20)
                    .onSubmit {
                        submitSteerDraft()
                    }

                Button {
                    submitSteerDraft()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.88))
                        .frame(width: 38, height: 38)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(steerDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .padding(.trailing, 8)
            }
            .frame(height: 56)
            .glassEffect(.regular.interactive(), in: .capsule)
            .glassEffectID("dock.center", in: glassNamespace)
            .glassEffectTransition(.matchedGeometry)

            Button {
                steerDraft = ""
                isSteerFieldFocused = false
                orchestrator.send(.cancelVoiceSteer)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.82))
                    .frame(width: 54, height: 54)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .glassEffectID("dock.right", in: glassNamespace)
            .glassEffectTransition(.matchedGeometry)
            .accessibilityLabel("Close")
        }
    }

    private var playPauseSymbol: String {
        switch orchestrator.state {
        case .playing, .speaking: "pause.fill"
        default: "play.fill"
        }
    }

    private var centerActionSymbol: String {
        switch orchestrator.state {
        case .speaking, .thinking: "waveform"
        default: "mic.fill"
        }
    }

    private func submitSteerDraft() {
        let text = steerDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        steerDraft = ""
        isSteerFieldFocused = false
        orchestrator.send(.submitSteering(text))
    }
}
