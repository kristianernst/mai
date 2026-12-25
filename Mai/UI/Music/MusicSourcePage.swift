import SwiftUI

/// Everything about one source.
struct MusicSourcePage: View {
    let orchestrator: MaiOrchestrator
    let kind: MusicProviderKind
    let play: (() -> Void) -> Void

    private var canPlay: Bool { kind != orchestrator.settings.musicProvider && orchestrator.sources.status(of: kind).isReady }

    var body: some View {
        Form {
            account
            if canPlay {
                Section {
                    Button { play { orchestrator.play(from: kind) } } label: { InkLabel(title: "Play from \(kind.displayName)", fills: true) }
                        .buttonStyle(PressStyle(depth: 0.97))
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                } footer: {
                    if orchestrator.currentTrack != nil {
                        Text("This ends the song that’s on now.").frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .animation(.snappy, value: canPlay)
        .task { await orchestrator.sources.account(for: kind)?.refresh() }
    }

    /// Each service shows its account its own way.
    @ViewBuilder
    private var account: some View {
        let sources = orchestrator.sources
        switch kind {
        case .appleMusic: if let account = sources.account(AppleMusicAccount.self) { AppleMusicView(orchestrator: orchestrator, account: account) }
        #if PERSONAL
        case .spotify: if let account = sources.account(SpotifyAccount.self) { SpotifyAccountView(orchestrator: orchestrator, account: account) }
        case .youtubeMusic: if let account = sources.account(BridgeAccount.self) { BridgeView(settings: orchestrator.settings, account: account) }
        #else
        case .spotify, .youtubeMusic: EmptyView()
        #endif
        #if DEBUG
        case .ambient: Section { Text("Play a preview without a music account.") }
        #endif
        }
    }
}
