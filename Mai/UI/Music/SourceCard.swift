import SwiftUI

/// One place music can come from: how it's doing, and the one thing to do about it.
/// With one source, the account is right here. With several, each has its own page.
struct SourceCard: View {
    let orchestrator: MaiOrchestrator
    let kind: MusicProviderKind
    let open: (ProfilePage) -> Void
    let play: (() -> Void) -> Void

    private var isCurrent: Bool { kind == orchestrator.settings.musicProvider }

    var body: some View {
        let status = orchestrator.sources.status(of: kind)
        Group {
            if MusicProviderKind.choices.count == 1, kind == .appleMusic,
               let account = orchestrator.sources.account(AppleMusicAccount.self) {
                AppleMusicView(orchestrator: orchestrator, account: account, play: play)
            } else {
                source(status)
            }
        }
        .padding(18)
        .background(.primary.opacity(0.055), in: .rect(cornerRadius: 26))
        .animation(.snappy, value: status)
        .task { await orchestrator.sources.account(for: kind)?.refresh() }
    }

    private func source(_ status: AccountStatus) -> some View {
        let isOn = isCurrent && status.isReady
        return VStack(alignment: .leading, spacing: 14) {
            Button { open(.source(kind)) } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(kind.displayName).font(.system(.title3, design: .rounded, weight: .bold))
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            if isOn || status.health == .trouble {
                                Image(systemName: isOn ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(isOn ? .green : .orange)
                                    .imageScale(.small)
                                    .accessibilityHidden(true)
                            }
                            Text(isOn ? "Juju plays from here" : status.text).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                        }
                        .font(.subheadline)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(depth: 0.98))
            .accessibilityHint("Shows the connection")
            if !status.isReady {
                SourceStep(orchestrator: orchestrator, kind: kind, status: status) { open(.source(kind)) }
            } else if !isCurrent {
                Button { play { orchestrator.play(from: kind) } } label: { InkLabel(title: "Play from \(kind.displayName)", fills: true) }
                    .buttonStyle(PressStyle(depth: 0.97))
                if orchestrator.currentTrack != nil {
                    Text("This ends the song that’s on now.").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
        }
    }
}

/// The one thing to do about an account.
struct SourceStep: View {
    let orchestrator: MaiOrchestrator
    let kind: MusicProviderKind
    let status: AccountStatus
    /// Opens the service's own page.
    let showPage: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let step = status.step {
            Button { orchestrator.take(step, at: kind, openURL: openURL, showPage: showPage) } label: { InkLabel(title: step.title, isBusy: status.isBusy, fills: true) }
                .buttonStyle(PressStyle(depth: 0.97))
                .disabled(status.isBusy)
        }
    }
}

extension MaiOrchestrator {
    func take(_ step: AccountStatus.Step, at kind: MusicProviderKind, openURL: OpenURLAction, showPage: () -> Void) {
        switch step {
        case .connect: Task { await connect(kind) }
        case .visit(_, let app, let other): openURL(app) { if !$0, let other { openURL(other) } }
        case .page: showPage()
        }
    }
}

/// The sources Juju isn't playing from.
struct OtherSources: View {
    let orchestrator: MaiOrchestrator
    let open: (ProfilePage) -> Void
    let play: (() -> Void) -> Void

    var body: some View {
        VStack(spacing: 14) {
            ForEach(MusicProviderKind.choices.filter { $0 != orchestrator.settings.musicProvider }) {
                SourceCard(orchestrator: orchestrator, kind: $0, open: open, play: play)
            }
            let source = MusicProviderKind.choices.count == 1 ? orchestrator.settings.musicProvider.displayName : "Your source"
            PrivacyLine(text: "\(source) sees what you search and play.", open: open)
        }
        .padding(.top, 14)
    }
}
