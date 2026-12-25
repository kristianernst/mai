import SwiftUI

/// Nothing can play until somebody does something about it. With nothing on, there's room to say what.
/// During a song, leave the transport and the queue in place and use one row above the controls.
struct MusicRecoveryView: View {
    let orchestrator: MaiOrchestrator
    let compact: Bool
    /// Opens every source, or the page of one.
    let showSources: (MusicProviderKind?) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL

    private var kind: MusicProviderKind { orchestrator.settings.musicProvider }
    private var status: AccountStatus { orchestrator.sources.status(of: kind) }
    private var isApple: Bool { kind == .appleMusic }
    private var hasChoice: Bool { MusicProviderKind.choices.count > 1 }

    /// The song somebody chose, or the first of what Juju found. It plays as soon as it can.
    private var waitingSong: Track? {
        switch orchestrator.bridgeRecovery {
        case .queued(let song), .recording(let song, _), .suggestion(let song, _): song
        case .selection(let selection): selection.song
        case .mix, .request, .resume, .next, .previous, nil: nil
        }
    }

    private var headline: String {
        if isApple, status.isReady { return "\(kind.displayName) is ready" }
        return status.headline.isEmpty ? "\(kind.displayName) isn’t ready" : status.headline
    }

    private var advice: String {
        if isApple, status.isReady { return "Your music can start now." }
        if !status.advice.isEmpty { return status.advice }
        return hasChoice ? "Try again, or play from somewhere else." : "Try again."
    }

    /// Trying again can't lift a restriction or bring a subscription. Then the advice stands alone.
    private var hasStep: Bool { !isApple || status.isReady || status.step != nil }

    var body: some View {
        Group {
            if compact {
                HStack(spacing: 6) {
                    Button(action: showAccount) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(isApple ? headline : "\(kind.displayName) isn’t ready")
                                if let waitingSong {
                                    Text("Waiting to play \(waitingSong.playerTitle)")
                                        .font(.caption)
                                        .foregroundStyle(.primary.opacity(0.8))
                                }
                            }
                        } icon: {
                            Image(systemName: isApple ? "music.note" : "wifi.slash")
                        }
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(isApple ? headline : "\(kind.displayName) isn’t ready")
                    .accessibilityValue(waiting ?? "")
                    .accessibilityHint("Shows the connection")
                    if isApple { step } else { retry }
                    close
                }
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(headline)
                                .font(.system(.title, design: .rounded, weight: .bold))
                                .minimumScaleFactor(0.8)
                                .accessibilityAddTraits(.isHeader)
                            Spacer(minLength: 0)
                            close
                        }
                        Text(advice)
                            .foregroundStyle(.primary.opacity(0.75))
                            .fixedSize(horizontal: false, vertical: true)
                        if let waiting {
                            Label(waiting, systemImage: "music.note")
                                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                .lineLimit(2)
                                .padding(.top, 6)
                        }
                    }
                    let row = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                    if hasStep || hasChoice {
                        row {
                            step
                            if hasChoice {
                                Button { showSources(nil) } label: {
                                    Text("Music sources").lineLimit(1).minimumScaleFactor(0.8)
                                        .frame(maxWidth: .infinity, minHeight: 50)
                                        .contentShape(Capsule())
                                }
                                .glassEffect(.regular.interactive(), in: .capsule)
                            }
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .font(.system(.body, design: .rounded, weight: .medium))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .onAppear { AccessibilityNotification.Announcement("\(headline). \(advice) \(waiting ?? "")").post() }
    }

    private var waiting: String? { waitingSong.map { "Waiting to play \($0.playerTitle) by \($0.artist)" } }

    /// With one source, the Music tab is its page.
    private func showAccount() { showSources(hasChoice ? kind : nil) }

    /// The one thing that helps now.
    @ViewBuilder
    private var step: some View {
        switch status.step {
        case .connect(let title)?: act(title, symbol: isApple && status.health == .trouble ? "arrow.clockwise" : "link")
        case .visit(let title, _, _)?: act(title, symbol: "arrow.up.forward")
        // Apple's offer opens from the account's page. Paying can make the app inactive, and coming
        // back retries, which takes this view away with whatever it shows. The compact row leads there already.
        case .page? where isApple: if !compact { act("Subscription options", symbol: "music.note") }
        case .page?: retry
        case nil: if hasStep { retry }
        }
    }

    private var close: some View {
        RoundAction(symbol: "xmark", label: "Dismiss connection message", size: 15) {
            orchestrator.send(.dismissBridge)
        }
        .foregroundStyle(.secondary)
    }

    private func act(_ title: String, symbol: String) -> some View {
        action(title, symbol: symbol) {
            if let step = status.step { orchestrator.take(step, at: kind, openURL: openURL, showPage: showAccount) }
        }
        .disabled(status.isBusy)
    }

    private var retry: some View {
        let isReady = isApple && status.isReady
        return action(isReady ? "Play" : "Retry", symbol: isReady ? "play.fill" : "arrow.clockwise") { orchestrator.send(.retryBridge) }
            .accessibilityValue(waiting ?? "")
    }

    private func action(_ title: String, symbol: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 7) {
                if status.isBusy {
                    ProgressView().tint(Color(uiColor: .systemBackground)).accessibilityHidden(true)
                } else if !compact {
                    Image(systemName: symbol).imageScale(.small)
                }
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.system(compact ? .subheadline : .body, design: .rounded, weight: .semibold))
            .padding(.horizontal, compact ? 14 : 4)
            .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? 44 : 50)
            .foregroundStyle(Color(uiColor: .systemBackground))
            .background(MaiTaste.ink(scheme), in: Capsule())
        }
        .accessibilityLabel(title)
    }
}
