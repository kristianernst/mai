import MusicKit
import SwiftUI

/// Apple Music's page: an invitation, or how it's doing.
struct AppleMusicView: View {
    let orchestrator: MaiOrchestrator
    let account: AppleMusicAccount
    /// The Music tab can start a mix. The separate account page leaves that to its parent.
    var play: ((() -> Void) -> Void)?
    @State private var confirmsLeaving = false
    @State private var showsOffer = false

    var body: some View {
        let status = account.status
        Group {
            if play != nil {
                VStack(alignment: .leading, spacing: 12) {
                    Text(MusicService.appleMusic.name).font(.system(.title3, design: .rounded, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    if status.isReady { connected } else { invitation(status) }
                }
            } else {
                Section {
                    if status.isReady { connected } else { invitation(status).padding(.vertical, 8) }
                } footer: {
                    Text("Juju takes turns with Apple Music instead of talking over a song. For the words to a song, it opens Apple Music.")
                }
            }
        }
        .musicSubscriptionOffer(isPresented: $showsOffer)
        .onChange(of: showsOffer) { _, isPresented in
            guard !isPresented else { return }
            Task {
                // A subscription can unlock the mix already waiting for this account.
                if account.stage != .unasked, MusicAuthorization.currentStatus == .authorized {
                    await orchestrator.connect(.appleMusic)
                } else {
                    await account.refresh()
                }
            }
        }
    }

    private func invitation(_ status: AccountStatus) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(status.advice)
                .fixedSize(horizontal: false, vertical: true)
            if account.stage == .noSubscription(canSubscribe: false) {
                openMusic
            } else {
                SourceStep(orchestrator: orchestrator, kind: .appleMusic, status: status) { showsOffer = true }
            }
            Text("Juju uses recent plays and favourites to pick songs. They stay on this iPhone.")
                .font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .fontDesign(.rounded)
    }

    @ViewBuilder
    private var connected: some View {
        Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.primary, .green)
        if let play {
            if orchestrator.state == .idle || orchestrator.state == .paused {
                let retry = orchestrator.bridgeRecovery != nil
                let title = retry ? "Try again" : (orchestrator.state == .paused ? "Resume" : "Play my mix")
                Button { play { orchestrator.send(retry ? .retryBridge : .togglePlayPause) } } label: {
                    InkLabel(title: title, symbol: "play.fill", fills: true)
                }
                .buttonStyle(PressStyle(depth: 0.97))
            }
            Divider()
            HStack(spacing: 12) {
                openMusic
                Spacer(minLength: 0)
                disconnect
            }
            .font(.subheadline.weight(.medium))
            .buttonStyle(PressStyle(depth: 0.98))
        } else {
            openMusic
            disconnect
        }
    }

    private var openMusic: some View {
        Link(destination: URL(string: "music://")!) {
            Label(play == nil ? "Open Apple Music" : "Open Music", systemImage: "arrow.up.forward.app")
                .frame(minHeight: 44)
        }
    }

    private var disconnect: some View {
        Button(role: .destructive) { confirmsLeaving = true } label: {
            Text("Disconnect").frame(minHeight: 44)
        }
        .foregroundStyle(.red)
        .confirmationDialog("Disconnect Apple Music?", isPresented: $confirmsLeaving, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) { orchestrator.disconnect(.appleMusic) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Juju deletes the songs, likes and history that came from it. Your Apple Music library stays as it is.")
        }
    }
}
