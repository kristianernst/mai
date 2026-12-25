import SwiftUI

/// The panel can share the stage with the record or take its place on a smaller display.
struct LyricsStageView: View {
    let orchestrator: MaiOrchestrator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var browsing = false

    var body: some View {
        Group {
            if orchestrator.currentTrack == nil {
                emptyState(symbol: "quote.bubble", title: "Press play to follow along")
            } else if let song = orchestrator.currentTrack, !song.provider.service.terms.lyrics {
                VStack(spacing: 18) {
                    emptyState(symbol: "quote.bubble", title: "The words are in \(song.provider.displayName)").fixedSize(horizontal: false, vertical: true)
                    if let link = song.link {
                        Link(destination: link) { InkLabel(title: "Open the song", symbol: "arrow.up.forward") }.buttonStyle(PressStyle(depth: 0.97))
                    }
                }
            } else if orchestrator.isLoadingLyrics {
                ProgressView()
                    .tint(orchestrator.vibe.primaryColor)
                    .accessibilityLabel("Loading lyrics")
            } else if let lyrics = orchestrator.currentLyrics, !lyrics.isEmpty {
                GeometryReader { geometry in
                    lyricsScroll(lyrics, size: geometry.size)
                }
                .id(orchestrator.currentTrack?.id)
            } else if orchestrator.currentLyrics?.isInstrumental == true {
                emptyState(symbol: "music.quarternote.3", title: "Instrumental")
            } else {
                emptyState(symbol: "music.note.list", title: "Lyrics unavailable for this track")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func lyricsScroll(_ lyrics: TrackLyrics, size: CGSize) -> some View {
        let compact = size.width < 300 || size.height < 270
        let active = lyrics.activeLineIndex(at: orchestrator.elapsedSeconds)
        let anchor = typeSize.isAccessibilitySize ? UnitPoint.top : UnitPoint(x: 0.5, y: 0.34)

        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: compact ? 8 : 16) {
                    if let active {
                        ForEach(lyrics.syncedLines.indices, id: \.self) { index in
                            lyricButton(lyrics.syncedLines[index], distance: abs(index - active))
                                .id(index)
                        }
                    } else {
                        ForEach(lyrics.plainLines.indices, id: \.self) { index in
                            Text(lyrics.plainLines[index])
                                .foregroundStyle(.primary.opacity(0.9))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .font(.system(compact ? .title3 : .title2, design: .rounded, weight: .bold))
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 4)
                .padding(.top, lyrics.hasSynced ? size.height * anchor.y : 24)
                .padding(.bottom, lyrics.hasSynced ? max(0, size.height - 44) * (1 - anchor.y) : 24)
            }
            .mask(edgeFade(height: size.height))
            .onScrollPhaseChange { _, phase in
                browsing = phase == .interacting || phase == .decelerating
            }
            .onDisappear { browsing = false }
            .onChange(of: active, initial: true) { previous, current in
                guard let current, !browsing else { return }
                let animate = !reduceMotion && previous != current
                withAnimation(animate ? MaiTaste.Motion.lyricScroll : nil) {
                    proxy.scrollTo(current, anchor: anchor)
                }
            }
            // Folding and Dynamic Type both rewrap lines even with playback paused.
            .onChange(of: size) {
                if let active { proxy.scrollTo(active, anchor: anchor) }
            }
            .onChange(of: typeSize) {
                if let active { proxy.scrollTo(active, anchor: anchor) }
            }
        }
    }

    private func lyricButton(_ line: LyricLine, distance: Int) -> some View {
        let current = distance == 0
        let inactiveOpacity = contrast == .increased ? 0.8 : (distance == 1 ? 0.62 : 0.48)

        return Button {
            orchestrator.send(.seek(line.timeSeconds))
        } label: {
            // Reserve the marker gutter so changing the active line never reflows text.
            Text(line.text)
                .foregroundStyle(.primary.opacity(current ? 1 : inactiveOpacity))
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.leading, 14)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(orchestrator.vibe.primaryColor)
                        .frame(width: 4, height: 22)
                        .opacity(current ? 1 : 0)
                }
                .contentShape(Rectangle())
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: distance)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(current ? .isSelected : [])
        .accessibilityHint("Seek to this line")
    }

    @ViewBuilder
    private func edgeFade(height: CGFloat) -> some View {
        if typeSize.isAccessibilitySize || contrast == .increased {
            Rectangle()
        } else {
            let fade = min(0.08, 24 / max(height, 1))
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: fade),
                    .init(color: .black, location: 1 - fade),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private func emptyState(symbol: String, title: LocalizedStringKey) -> some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.title)
                    .accessibilityHidden(true)
                Text(title)
            }
            ScrollView { Text(title).frame(maxWidth: .infinity) }
        }
        .font(.system(.body, design: .rounded, weight: .medium))
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
    }
}
