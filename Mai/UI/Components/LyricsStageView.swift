import SwiftUI

/// Full-bleed Apple Music-style synced lyrics panel shown in-place inside Now Playing:
/// Crisp active line, progressive depth-of-field blur on surrounding lines, tap any line to seek.
struct LyricsStageView: View {
    @Bindable var orchestrator: MaiOrchestrator
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        lyricsBody
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .black, location: 0.09),
                        .init(color: .black, location: 0.85),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
    }

    @ViewBuilder
    private var lyricsBody: some View {
        if orchestrator.currentTrack == nil {
            emptyState(symbol: "quote.bubble", title: "Press play to follow along")
        } else if orchestrator.isLoadingLyrics {
            VStack {
                Spacer()
                ProgressView()
                    .tint(orchestrator.vibe.primaryColor)
                Spacer()
            }
        } else if let lyrics = orchestrator.currentLyrics, lyrics.hasSynced {
            syncedLyricsScroll(lines: lyrics.syncedLines)
        } else if let lyrics = orchestrator.currentLyrics, !lyrics.plainLines.isEmpty {
            plainLyricsScroll(lines: lyrics.plainLines)
        } else if orchestrator.currentLyrics?.isInstrumental == true {
            emptyState(symbol: "music.quarternote.3", title: "Instrumental")
        } else {
            emptyState(symbol: "music.note.list", title: "Lyrics unavailable for this track")
        }
    }

    private func syncedLyricsScroll(lines: [LyricLine]) -> some View {
        let activeIdx = orchestrator.currentLyrics?.activeLineIndex(at: orchestrator.elapsedSeconds) ?? 0

        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 22) {
                    Color.clear.frame(height: 28)

                    ForEach(Array(lines.enumerated()), id: \.element.id) { idx, line in
                        let distance = abs(idx - activeIdx)
                        let isActive = idx == activeIdx
                        let opacity: Double = isActive ? 1.0 : (distance == 1 ? 0.36 : 0.20)
                        let blurRadius: CGFloat = isActive ? 0 : (distance == 1 ? 0.7 : 1.7)

                        Button {
                            orchestrator.send(.seek(line.timeSeconds))
                        } label: {
                            Text(line.text)
                                .font(isActive ? MaiTaste.Typography.lyricActive : MaiTaste.Typography.lyricInactive)
                                .foregroundStyle(.primary.opacity(opacity))
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .scaleEffect(isActive ? 1.02 : 0.98, anchor: .leading)
                                .blur(radius: blurRadius)
                                .shadow(
                                    color: isActive ? orchestrator.vibe.primaryColor.opacity(colorScheme == .dark ? 0.32 : 0.16) : .clear,
                                    radius: 14
                                )
                                .animation(MaiTaste.Motion.lyricScroll, value: activeIdx)
                        }
                        .buttonStyle(.plain)
                        .id(line.id)
                    }

                    Color.clear.frame(height: 80)
                }
                .padding(.horizontal, 6)
            }
            .onChange(of: activeIdx) { _, newIdx in
                guard lines.indices.contains(newIdx) else { return }
                withAnimation(MaiTaste.Motion.lyricScroll) {
                    proxy.scrollTo(lines[newIdx].id, anchor: UnitPoint(x: 0.5, y: 0.30))
                }
            }
            .onChange(of: orchestrator.currentTrack?.id) { _, _ in
                guard let first = lines.first else { return }
                withAnimation(MaiTaste.Motion.lyricScroll) {
                    proxy.scrollTo(first.id, anchor: UnitPoint(x: 0.5, y: 0.30))
                }
            }
            .onAppear {
                guard lines.indices.contains(activeIdx) else { return }
                proxy.scrollTo(lines[activeIdx].id, anchor: UnitPoint(x: 0.5, y: 0.30))
            }
        }
    }

    private func plainLyricsScroll(lines: [String]) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 18) {
                Color.clear.frame(height: 20)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary.opacity(0.84))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Color.clear.frame(height: 70)
            }
            .padding(.horizontal, 6)
        }
    }

    private func emptyState(symbol: String, title: String) -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: symbol)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.secondary.opacity(0.75))
            Text(title)
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}
