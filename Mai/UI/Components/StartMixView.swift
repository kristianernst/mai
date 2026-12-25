import SwiftUI

/// Music or a dance, and above it the source, where there's a choice or something to do about it.
/// Anything else is a matter of asking.
struct StartMixView: View {
    let orchestrator: MaiOrchestrator
    let expanded: Bool
    let compact: Bool
    let chooseSource: () -> Void
    let dance: () -> Void
    @Environment(\.colorScheme) private var scheme
    /// Until the first song or the first answer Juju says what it is. The EU AI Act asks for that, and it's polite.
    @AppStorage("mai.hasMet") private var hasMet = false

    private var kind: MusicProviderKind { orchestrator.settings.musicProvider }
    private var status: AccountStatus { orchestrator.sources.status(of: kind) }
    private var hasChoice: Bool { MusicProviderKind.choices.count > 1 }

    /// The first play may have to ask for the account before it looks for a song.
    private var playHint: String {
        if status.health == .open, case .connect? = status.step { "Connects \(kind.displayName), then starts my mix" } else { "Start my mix" }
    }

    var body: some View {
        let busy = orchestrator.state == .thinking
        let connecting = busy && status.isBusy
        VStack(spacing: compact ? 14 : 24) {
            VStack(alignment: expanded ? .leading : .center, spacing: 0) {
                Text(connecting ? "Connecting…" : busy ? "Finding your sound…" : hasMet ? "What’s the mood?" : "I’m Juju, your AI DJ")
                    .font(.system(size: expanded ? 39 : 32, weight: .bold, design: .rounded))
                    .tracking(-1.2)
                    .minimumScaleFactor(0.65)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                if !compact, hasChoice || !status.isReady { source.disabled(busy) }
            }
            .frame(maxWidth: .infinity, alignment: expanded ? .leading : .center)

            if !busy, !compact, let news = orchestrator.dreams.morning { dream(news) }

            HStack(spacing: 10) {
                Button {
                    orchestrator.send(busy ? .cancelFirstPlay : .togglePlayPause)
                } label: {
                    HStack(spacing: 7) {
                        if busy {
                            ProgressView().tint(Color(uiColor: .systemBackground)).accessibilityHidden(true)
                        } else {
                            Image(systemName: "play.fill").imageScale(.small)
                        }
                        Text(busy ? "Cancel" : "Play my mix")
                    }
                    .frame(maxWidth: .infinity, minHeight: compact ? 48 : 56)
                    .foregroundStyle(Color(uiColor: .systemBackground))
                    .background(MaiTaste.ink(scheme), in: Capsule())
                }
                .accessibilityLabel(busy ? "Cancel" : "Play")
                .accessibilityHint(connecting ? "Stop connecting" : busy ? "Stop finding music" : playHint)
                if !busy {
                    Button(action: dance) {
                        HStack(spacing: 6) {
                            Image(systemName: "figure.dance")
                            Text("Dance with me")
                        }
                        .frame(maxWidth: .infinity, minHeight: compact ? 48 : 56)
                        .contentShape(Capsule())
                    }
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .transition(.opacity)
                }
            }
            .buttonStyle(PressStyle(depth: 0.97))
            .font(.system(.body, design: .rounded, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        .onDisappear { hasMet = true }
    }

    /// Once a week at most, on the morning after: what Juju noticed, and a mix of it.
    private func dream(_ news: DreamMemory) -> some View {
        Button { orchestrator.send(.playDream) } label: {
            HStack(spacing: 10) {
                Image(systemName: "moon.stars.fill").foregroundStyle(orchestrator.vibe.primaryColor)
                Text(news.sentence)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "play.fill").imageScale(.small)
            }
            .font(.system(.subheadline, design: .rounded, weight: .semibold))
            .padding(.horizontal, 18).padding(.vertical, 12)
            .frame(minHeight: 48)
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle(depth: 0.97))
        .glassEffect(.regular.interactive(), in: .capsule)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .frame(maxWidth: .infinity, alignment: expanded ? .leading : .center)
        .transition(.opacity)
        .accessibilityLabel("Juju noticed: \(news.sentence)")
        .accessibilityHint("Plays a mix of it")
    }

    /// Where the music comes from, one tap away from changing it.
    /// With one source there's nothing to choose, so it says what the account still needs.
    private var source: some View {
        Button(action: chooseSource) {
            HStack(spacing: 5) {
                Text(hasChoice ? "From \(kind.displayName)" : status.text).lineLimit(1).minimumScaleFactor(0.8)
                Image(systemName: hasChoice ? "chevron.down" : "chevron.right").imageScale(.small).fontWeight(.bold)
            }
            .font(.system(.subheadline, design: .rounded, weight: .medium))
            .foregroundStyle(.primary.opacity(0.7))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        // The tap area is taller than the words. Keep the buttons where they were.
        .padding(.bottom, -14)
        .accessibilityLabel(hasChoice ? "Music from \(kind.displayName)" : status.text)
        .accessibilityHint(hasChoice ? "Choose where your music comes from" : "Shows the connection")
    }

    /// What Siri asks for when someone names a mood.
    enum Mood: CaseIterable {
        case mellow, focus, energy

        var request: String {
            switch self {
            case .mellow: "Play mellow acoustic soul"
            case .focus: "Play instrumental electronic music for deep focus"
            case .energy: "Play upbeat disco house"
            }
        }
    }
}
