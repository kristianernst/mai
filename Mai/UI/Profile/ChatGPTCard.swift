import SwiftUI

/// Answers from the listener's own ChatGPT plan: an invitation, or the account that is in use.
struct ChatGPTCard: View {
    let account: ChatGPTAccount
    let hidesSongs: Bool
    @State private var confirmsSignOut = false

    static let requestPrivacy = "OpenAI gets the text of every request, even “pause”. Juju handles requests on this iPhone during private sessions or when it detects distress."

    var body: some View {
        @Bindable var account = account
        Group {
            if account.stage == .signedIn, account.problem?.needsPermission != true { connected } else { invitation }
        }
        .background(.primary.opacity(0.055), in: .rect(cornerRadius: 22))
        .animation(.snappy, value: account.stage)
        .animation(.snappy, value: account.problem)
        .sheet(isPresented: $account.showsWelcome) { ChatGPTWelcome() }
    }

    private var invitation: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Use your ChatGPT plan").font(.system(.headline, design: .rounded))
                Text("Ask Juju about anything. \(Self.requestPrivacy) Juju includes up to four earlier requests, playback status and queue size.\(hidesSongs ? "" : " OpenAI can also see its earlier replies and public music search results.") Requests count towards your plan.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let problem = account.problem { trouble(problem) }
            ContinueWithChatGPT(isBusy: account.stage == .signingIn) { Task { await account.signIn() } }
            switch account.stage {
            case .signedIn: small("Sign out") { await account.signOut() }
            case .signedOut where account.isKnown: small("Use another account") { await account.signIn(fresh: true) }
            default: EmptyView()
            }
        }
        .padding(16)
    }

    private var connected: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image("ChatGPTLogo").resizable().scaledToFit().frame(width: 26, height: 26).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Using ChatGPT plan").fontWeight(.medium).fontDesign(.rounded)
                    Text(account.name).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Menu {
                    Text(account.email)
                    Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { confirmsSignOut = true }
                } label: {
                    Image(systemName: "ellipsis").fontWeight(.semibold).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Account")
                .padding(.trailing, -10)
                .confirmationDialog("Sign out of ChatGPT?", isPresented: $confirmsSignOut, titleVisibility: .visible) {
                    Button("Sign out", role: .destructive) { Task { await account.signOut() } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Juju deletes your name, your email and this sign-in from your iPhone.")
                }
            }
            .frame(minHeight: 56)
            if let problem = account.problem { trouble(problem).padding(.bottom, 12) }
            Divider()
            Link(destination: ChatGPTAccount.usage) {
                HStack {
                    Text("Manage usage").fontWeight(.medium).fontDesign(.rounded)
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .frame(minHeight: 50).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(depth: 0.98))
        }
        .padding(.horizontal, 16)
    }

    private func small(_ title: String, action: @escaping () async -> Void) -> some View {
        Button { Task { await action() } } label: {
            Text(title).font(.footnote.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(depth: 0.98))
        .padding(.vertical, -8)
    }

    private func trouble(_ problem: ChatGPTProblem) -> some View {
        Label(problem.errorDescription ?? "", systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.primary, .orange)
            .font(.footnote)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// OpenAI's own button: its logo and words, white on black or black on white.
struct ContinueWithChatGPT: View {
    let isBusy: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isBusy {
                    ProgressView().tint(scheme == .dark ? .black : .white).accessibilityHidden(true)
                } else {
                    Image("ChatGPTLogo").resizable().scaledToFit().frame(width: 21, height: 21).accessibilityHidden(true)
                        // The button is the other way round from the room it's in.
                        .environment(\.colorScheme, scheme == .dark ? .light : .dark)
                }
                Text("Continue with ChatGPT")
            }
            .font(.body.weight(.semibold))
            .lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(scheme == .dark ? .black : .white)
            .background(scheme == .dark ? .white : .black, in: Capsule())
        }
        .buttonStyle(PressStyle(depth: 0.97))
        .disabled(isBusy)
    }
}

/// Shown once, after the first sign-in. OpenAI asks for it.
struct ChatGPTWelcome: View {
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 340

    var body: some View {
        VStack(spacing: 14) {
            Image("ChatGPTLogo").resizable().scaledToFit().frame(width: 44, height: 44).accessibilityHidden(true)
            Text("You’re using your ChatGPT plan").heading(.title2)
            Text("What you ask Juju now counts towards your plan. You can manage that in ChatGPT’s settings. The answers come from an AI, so they can be wrong.")
                .foregroundStyle(.secondary)
            Button { dismiss() } label: { InkLabel(title: "Got it", fills: true) }
                .buttonStyle(PressStyle(depth: 0.97))
                .padding(.top, 6)
            Link("Manage usage", destination: ChatGPTAccount.usage).font(.subheadline.weight(.semibold)).tint(.primary).frame(minHeight: 36)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 28).padding(.top, 34).padding(.bottom, 12)
        .frame(maxWidth: 440)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color(uiColor: .systemBackground))
    }
}

extension ChatGPTAccount {
    /// The answer these words are from. Juju may add the name of the song to what ChatGPT said.
    func credit(for reply: String?) -> Answer? { answer.flatMap { reply?.hasPrefix($0.text) == true ? $0 : nil } }
}

extension View {
    /// Adds the line that says when words came from ChatGPT, and the page they lean on.
    func chatGPTCredit(_ account: ChatGPTAccount?, for reply: String?, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 6) {
            self
            if let answer = account?.credit(for: reply) {
                ChatGPTCredit(answer: answer, alignment: alignment).transition(.opacity)
            }
        }
    }
}

private struct ChatGPTCredit: View {
    let answer: ChatGPTAccount.Answer
    let alignment: HorizontalAlignment
    @ScaledMetric(relativeTo: .footnote) private var mark = 15.0

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { plan; source }
            VStack(alignment: alignment, spacing: 0) { source; plan }
        }
        .font(.system(.footnote, design: .rounded, weight: .medium))
        .foregroundStyle(.secondary)
        .tint(.secondary)
        // The text lines up with the words, not the space around it.
        .padding(.horizontal, alignment == .leading ? -10 : 0)
    }

    private var plan: some View {
        Link(destination: ChatGPTAccount.usage) {
            HStack(spacing: 5) {
                Image("ChatGPTLogo").resizable().scaledToFit().frame(width: mark, height: mark)
                Text("Using ChatGPT plan")
            }
            .modifier(CreditLabel())
        }
        .accessibilityLabel("Using ChatGPT plan")
        .accessibilityHint("Opens your usage at ChatGPT")
    }

    @ViewBuilder
    private var source: some View {
        if let source = answer.sources.first {
            Link(destination: source.url) {
                HStack(spacing: 4) {
                    Image(systemName: "safari")
                    Text(source.site)
                }
                .modifier(CreditLabel())
            }
            .accessibilityLabel("Source: \(source.site)")
        }
    }
}

private struct CreditLabel: ViewModifier {
    func body(content: Content) -> some View {
        content.lineLimit(1).padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
    }
}
