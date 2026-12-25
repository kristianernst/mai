import SwiftUI

/// Songs from the past or from a search, each with the reason Mai thinks of it.
/// Nothing plays until one is tapped.
struct FoundSongs: View {
    let orchestrator: MaiOrchestrator
    let answer: RecallAnswer
    let limit: Int
    /// Older plays were written down without a cover. Mai's song index may still have it.
    @State private var covers: [UUID: Track] = [:]

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(answer.isHistory ? "From your history" : "Is it this one?").font(.system(.footnote, design: .rounded, weight: .semibold)).foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                RoundAction(symbol: "xmark", label: "Dismiss", size: 13) { orchestrator.send(.recall(.dismiss)) }
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 8)
            .frame(height: 34)
            ForEach(Array(answer.matches.prefix(limit).enumerated()), id: \.element.id) { index, match in
                row(match, at: index)
            }
        }
        .padding(6)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .task(id: answer.matches) {
            for match in answer.matches where match.track.artworkURL == nil && covers[match.id] == nil {
                covers[match.id] = await orchestrator.catalog.recording(id: match.track.id, provider: match.track.provider)
            }
        }
    }

    private func row(_ match: RecallMatch, at index: Int) -> some View {
        HStack(spacing: 0) {
            Button { orchestrator.send(.recall(.play(index))) } label: {
                HStack(spacing: 12) {
                    TrackArtworkView(track: covers[match.id] ?? match.track, vibe: orchestrator.vibe, cornerRadius: 10)
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(match.track.playerTitle).font(.system(.subheadline, design: .rounded, weight: .semibold))
                        Text(match.track.artist).font(.footnote).foregroundStyle(.secondary)
                        Text(match.reason).font(.caption).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 6)
                .frame(minHeight: 62)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(depth: 0.98))
            .accessibilityLabel("Play \(match.track.playerTitle) by \(match.track.artist)")
            .accessibilityValue(match.reason)
            if orchestrator.currentTrack != nil {
                RoundAction(symbol: "text.line.first.and.arrowtriangle.forward", label: "Play \(match.track.playerTitle) next", size: 15) {
                    orchestrator.send(.recall(.queue(index)))
                }
                .foregroundStyle(.secondary)
            }
        }
        // The one “play it” would pick.
        .background(.primary.opacity(index == answer.selectedIndex ? 0.07 : 0), in: .rect(cornerRadius: 18))
    }
}
