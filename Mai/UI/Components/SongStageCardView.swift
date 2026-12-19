import SwiftUI

/// Unified Apple Music-style Now Playing surface:
/// Shows the spinning vinyl + album sleeve by default, and flips in-place to full-bleed
/// time-synced lyrics when the Lyrics Liquid Glass toggle is tapped.
struct SongStageCardView: View {
    @Bindable var orchestrator: MaiOrchestrator
    @Binding var showLyrics: Bool
    let onOpenQueue: () -> Void
    var onDismiss: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var isScrubbing = false
    @State private var scrubDraft: Double = 0

    private var isPlaying: Bool {
        orchestrator.state == .playing || orchestrator.state == .speaking
    }

    var body: some View {
        VStack(spacing: showLyrics ? 14 : 24) {
            if showLyrics {
                LyricsStageView(orchestrator: orchestrator)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
            } else {
                Spacer(minLength: 4)
                vinylSleeveHero
                Spacer(minLength: 4)
            }

            trackMetaAndActions
                .padding(.horizontal, 6)

            interactiveScrubber
                .padding(.horizontal, 6)
        }
        .padding(.horizontal, MaiTaste.Spacing.screenHorizontal)
        .animation(MaiTaste.Motion.morph, value: showLyrics)
    }

    // MARK: - Peeking Spinning Vinyl + Album Sleeve

    private var vinylSleeveHero: some View {
        TimelineView(.animation(paused: !isPlaying || scenePhase != .active)) { timeline in
            let spinAngle = (timeline.date.timeIntervalSinceReferenceDate * 24.0).truncatingRemainder(dividingBy: 360.0)

            ZStack {
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [
                                orchestrator.vibe.primaryColor.opacity(colorScheme == .dark ? 0.34 : 0.24),
                                .clear
                            ],
                            center: .center,
                            startRadius: 20,
                            endRadius: 170
                        )
                    )
                    .frame(width: 320, height: 140)
                    .offset(y: 118)
                    .blur(radius: 26)
                    .allowsHitTesting(false)

                vinylDisc(angle: spinAngle)
                    .offset(x: isPlaying ? 56 : 18)
                    .animation(.spring(duration: 0.62, bounce: 0.22), value: isPlaying)

                TrackArtworkView(
                    track: orchestrator.currentTrack,
                    vibe: orchestrator.vibe,
                    cornerRadius: MaiTaste.Radii.sleeve
                )
                .frame(width: 248, height: 248)
                .shadow(
                    color: .black.opacity(colorScheme == .dark ? 0.45 : 0.16),
                    radius: 28,
                    x: -6,
                    y: 16
                )
                .offset(x: isPlaying ? -26 : 0)
                .animation(.spring(duration: 0.62, bounce: 0.22), value: isPlaying)
            }
            .frame(height: 274)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.94)))
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    if value.translation.height > 70 && abs(value.translation.width) < 90 {
                        onDismiss?()
                    }
                }
        )
    }

    private func vinylDisc(angle: Double) -> some View {
        let isDark = colorScheme == .dark
        return ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: isDark
                            ? [Color(white: 0.18), Color(white: 0.08), Color(white: 0.14)]
                            : [Color(white: 0.22), Color(white: 0.10), Color(white: 0.16)],
                        center: .center,
                        startRadius: 34,
                        endRadius: 118
                    )
                )

            ForEach([52, 64, 76, 88, 100, 110], id: \.self) { radius in
                Circle()
                    .stroke(.white.opacity(0.08), lineWidth: 0.7)
                    .frame(width: CGFloat(radius * 2), height: CGFloat(radius * 2))
            }

            Circle()
                .fill(
                    AngularGradient(
                        colors: [
                            .clear,
                            .white.opacity(0.18),
                            orchestrator.vibe.primaryColor.opacity(0.24),
                            .clear,
                            .clear,
                            .white.opacity(0.15),
                            .clear
                        ],
                        center: .center
                    )
                )

            Circle()
                .fill(
                    LinearGradient(
                        colors: [orchestrator.vibe.primaryColor, orchestrator.vibe.secondaryColor],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 78, height: 78)
                .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 1))

            Circle()
                .fill(isDark ? Color(white: 0.08) : Color(white: 0.94))
                .frame(width: 14, height: 14)
        }
        .frame(width: 232, height: 232)
        .rotationEffect(.degrees(angle))
        .shadow(color: .black.opacity(isDark ? 0.5 : 0.18), radius: 18, y: 10)
    }

    // MARK: - Title, Artist & Liquid Glass Actions

    private var trackMetaAndActions: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(orchestrator.currentTrack?.title ?? "Ready to play")
                    .font(MaiTaste.Typography.trackTitle)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(orchestrator.currentTrack?.artist ?? "Tap play or talk to Mai")
                    .font(MaiTaste.Typography.trackArtist)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        orchestrator.send(.loveCurrentTrack)
                    } label: {
                        Image(systemName: orchestrator.isCurrentTrackLoved ? "heart.fill" : "heart")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(orchestrator.isCurrentTrackLoved ? Color(hue: 0.98, saturation: 0.72, brightness: 0.95) : .primary.opacity(0.82))
                            .frame(width: 40, height: 40)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel("Love track")

                    Button {
                        withAnimation(MaiTaste.Motion.morph) {
                            showLyrics.toggle()
                        }
                    } label: {
                        Image(systemName: showLyrics ? "quote.bubble.fill" : "quote.bubble")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.primary.opacity(showLyrics ? 1.0 : 0.82))
                            .frame(width: 40, height: 40)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        showLyrics
                            ? .regular.tint(orchestrator.vibe.primaryColor.opacity(0.32)).interactive()
                            : .regular.interactive(),
                        in: .circle
                    )
                    .accessibilityLabel(showLyrics ? "Hide lyrics" : "Show lyrics")

                    Button {
                        onOpenQueue()
                    } label: {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.82))
                            .frame(width: 40, height: 40)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel("Up Next")
                }
            }
        }
    }

    // MARK: - Interactive Scrubber

    private var interactiveScrubber: some View {
        let duration = max(1, orchestrator.durationSeconds)
        let shownElapsed = isScrubbing ? scrubDraft : orchestrator.elapsedSeconds
        let progress = max(0, min(1, shownElapsed / duration))

        return VStack(spacing: 8) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let fillWidth = width * progress

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.primary.opacity(colorScheme == .dark ? 0.16 : 0.10))
                        .frame(height: isScrubbing ? 8 : 5)

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [orchestrator.vibe.primaryColor, orchestrator.vibe.secondaryColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(6, fillWidth), height: isScrubbing ? 8 : 5)
                }
                .frame(height: 24)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !isScrubbing { isScrubbing = true }
                            scrubDraft = max(0, min(1, value.location.x / width)) * duration
                        }
                        .onEnded { value in
                            let target = max(0, min(1, value.location.x / width)) * duration
                            isScrubbing = false
                            orchestrator.send(.seek(target))
                        }
                )
            }
            .frame(height: 24)
            .animation(.spring(duration: 0.25), value: isScrubbing)

            HStack {
                Text(formatTime(shownElapsed))
                    .font(MaiTaste.Typography.timecode)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                Text("-\(formatTime(max(0, duration - shownElapsed)))")
                    .font(MaiTaste.Typography.timecode)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Clean Up Next sheet showing Mai's curated upcoming arc.
struct UpNextSheetView: View {
    @Bindable var orchestrator: MaiOrchestrator
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if orchestrator.upcomingQueue.isEmpty {
                    Text("Mai will curate the next tracks seamlessly as this one wraps.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    ForEach(orchestrator.upcomingQueue) { track in
                        Button {
                            orchestrator.send(.playQueued(track))
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                TrackArtworkView(track: track, vibe: orchestrator.vibe, cornerRadius: 9)
                                    .frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(MaiTaste.Typography.miniTitle)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(track.artist)
                                        .font(MaiTaste.Typography.miniArtist)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { offsets in
                        let snapshot = orchestrator.upcomingQueue
                        for index in offsets where snapshot.indices.contains(index) {
                            orchestrator.send(.removeQueued(snapshot[index]))
                        }
                    }
                }
            }
            .navigationTitle("Up Next")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                    }
                    .buttonStyle(.glassProminent)
                }
            }
        }
    }
}
