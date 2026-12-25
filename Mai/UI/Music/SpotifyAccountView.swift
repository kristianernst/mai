import SwiftUI

/// Spotify's page: an invitation, or the account that is connected.
struct SpotifyAccountView: View {
    let orchestrator: MaiOrchestrator
    let account: SpotifyAccount
    @State private var confirmsSignOut = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section { content } footer: {
            Text("Juju takes turns with Spotify instead of talking over a song, and doesn’t learn from what you play there."
                 + (MusicService.spotify.terms.closes.map { " Spotify’s rules allow it until \($0.formatted(.dateTime.day().month(.wide)))." } ?? ""))
        }
    }

    @ViewBuilder
    private var content: some View {
        switch account.stage {
        case .signedOut, .signingIn:
            invitation
        case .signedIn:
            connected
            device
            Link(destination: URL(string: "https://open.spotify.com")!) { Label("Open Spotify", systemImage: "arrow.up.forward.app") }
            Button("Disconnect", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { confirmsSignOut = true }
                .foregroundStyle(.red)
                .confirmationDialog("Disconnect Spotify?", isPresented: $confirmsSignOut, titleVisibility: .visible) {
                    Button("Disconnect", role: .destructive) { orchestrator.disconnect(.spotify) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Juju forgets this account and deletes the songs, likes and history that came from it. Your Spotify library stays as it is.")
                }
        }
        if let problem = account.problem { trouble(problem) }
    }

    private var invitation: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image("SpotifyLogo").resizable().scaledToFit().frame(height: 26).accessibilityLabel("Spotify")
            Text("Play from your own account, starting with the songs you like.")
                .fixedSize(horizontal: false, vertical: true)
            ConnectSpotify(orchestrator: orchestrator, account: account, offersOwnID: true)
            Text("Needs Spotify Premium. Juju can see your liked and recent songs, control playback and save the songs you like.")
                .font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 8)
        .fontDesign(.rounded)
    }

    private var connected: some View {
        HStack(spacing: 14) {
            AsyncImage(url: account.profile?.picture) { $0.resizable().scaledToFill() } placeholder: {
                Image(systemName: "person.fill").font(.title3).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(.quaternary)
            }
            .frame(width: 48, height: 48)
            .clipShape(Circle())
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(account.profile?.name ?? "Your account").font(.system(.headline, design: .rounded)).lineLimit(1)
                Label("Connected", systemImage: "checkmark.circle.fill")
                    .font(.subheadline).foregroundStyle(.secondary, .green).labelIconToTitleSpacing(4)
            }
            Spacer(minLength: 8)
            Image("SpotifyLogo").resizable().scaledToFit().frame(width: 74).accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var device: some View {
        if account.devices.isEmpty {
            Button { open() } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Wake Spotify", systemImage: "iphone.radiowaves.left.and.right")
                    Text("Spotify has to be open somewhere before Juju can play on it.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        } else {
            let current = account.devices.first { $0.id == orchestrator.settings.spotifyDeviceID } ?? account.devices.first(where: \.isActive) ?? account.devices[0]
            Menu {
                ForEach(account.devices) { device in
                    Button(device.name, systemImage: device.id == current.id ? "checkmark" : device.symbol) {
                        Task { await account.play(on: device) }
                    }
                }
            } label: {
                HStack {
                    Label("Plays on", systemImage: current.symbol)
                    Spacer()
                    Text(current.name).foregroundStyle(.secondary).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .tint(.primary)
            .accessibilityLabel("Plays on \(current.name)")
        }
    }

    private func trouble(_ problem: SpotifyProblem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(problem.errorDescription ?? "", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.primary, .orange)
                .fixedSize(horizontal: false, vertical: true)
            if problem == .notInvited {
                Link("Open User Management", destination: SpotifySetupView.dashboard)
            }
        }
        .font(.subheadline)
        .padding(.vertical, 4)
    }

    private func open() { openURL(URL(string: "spotify:")!) { if !$0 { openURL(URL(string: "https://apps.apple.com/app/id324684580")!) } } }
}

/// One tap to Spotify's own sign-in page, by way of the setup if this copy of Mai needs one.
struct ConnectSpotify: View {
    let orchestrator: MaiOrchestrator
    let account: SpotifyAccount
    /// Lets someone who brought their own app ID change it.
    var offersOwnID = false
    @State private var isSettingUp = false

    var body: some View {
        let isConnecting = account.stage == .signingIn
        VStack(alignment: .leading, spacing: 10) {
            Button { if account.needsSetup { isSettingUp = true } else { connect() } } label: {
                InkLabel(title: isConnecting ? "Connecting…" : "Connect Spotify", isBusy: isConnecting, fills: true)
            }
            .buttonStyle(PressStyle(depth: 0.97))
            .disabled(isConnecting)
            if offersOwnID, !orchestrator.settings.spotifyClientID.isEmpty {
                Button("Change the app ID") { isSettingUp = true }
                    .font(.footnote.weight(.semibold)).buttonStyle(.borderless)
            }
        }
        .sheet(isPresented: $isSettingUp) {
            SpotifySetupView(settings: orchestrator.settings) {
                isSettingUp = false
                connect()
            }
        }
    }

    private func connect() { Task { await orchestrator.connect(.spotify) } }
}

/// Spotify gives everyone who runs their own copy of an app a free ID. This
/// walks through it once, with everything that has to be typed ready to paste.
struct SpotifySetupView: View {
    let settings: AppSettings
    let onReady: () -> Void
    static let dashboard = URL(string: "https://developer.spotify.com/dashboard")!
    @State private var entry = ""
    @State private var hasCopied = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    private var appID: String { entry.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    private var isValid: Bool { SpotifyAccount.isAppID(appID) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    Text("Spotify asks for a free app ID before a personal app can connect. You only do this once.")
                        .foregroundStyle(.secondary)
                    step(1, "Create an app", "Sign in with your Premium account and choose Create app. Any name works. Under APIs, tick Web API.") {
                        Link(destination: Self.dashboard) { pill("Open Spotify’s dashboard", symbol: "arrow.up.forward") }
                    }
                    step(2, "Add this redirect URI", "It brings you back to Juju after signing in. It has to match exactly.") {
                        Button {
                            UIPasteboard.general.string = SpotifyAuthManager.redirectURI
                            withAnimation(.snappy) { hasCopied = true }
                        } label: {
                            HStack {
                                Text(SpotifyAuthManager.redirectURI).font(.callout.monospaced()).foregroundStyle(.primary)
                                    .lineLimit(1).minimumScaleFactor(0.6)
                                Spacer(minLength: 12)
                                Label(hasCopied ? "Copied" : "Copy", systemImage: hasCopied ? "checkmark" : "doc.on.doc")
                                    .font(.subheadline.weight(.semibold)).contentTransition(.symbolEffect(.replace)).fixedSize()
                            }
                            .padding(.horizontal, 16).frame(minHeight: 50)
                            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .sensoryFeedback(.success, trigger: hasCopied)
                        .accessibilityLabel("Copy \(SpotifyAuthManager.redirectURI)")
                    }
                    step(3, "Paste the Client ID", "You’ll find it at the top of your new app’s page. It isn’t a password.") {
                        HStack(spacing: 10) {
                            TextField("Client ID", text: $entry)
                                .font(.callout.monospaced())
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .submitLabel(.go).onSubmit(finish)
                            if isValid {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).transition(.scale.combined(with: .opacity))
                                    .accessibilityLabel("Looks right")
                            } else {
                                PasteButton(payloadType: String.self) { entry = $0.first ?? "" }
                                    .labelStyle(.titleOnly).buttonBorderShape(.capsule).tint(MaiTaste.ink(scheme))
                            }
                        }
                        .animation(.snappy, value: isValid)
                        .padding(.leading, 16).padding(.trailing, 8).frame(minHeight: 50)
                        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 14))
                        if !appID.isEmpty, !isValid {
                            Text("That doesn’t look like a Client ID. It has 32 characters, only a to f and numbers.")
                                .font(.footnote).foregroundStyle(.orange)
                        }
                    }
                    Text("Your ID stays on this iPhone. Up to five other people can use the same one if you add them under User Management.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(24)
                .fontDesign(.rounded)
            }
            .scrollDismissesKeyboard(.interactively)
            // Nothing to press until there is something to connect with.
            .safeAreaInset(edge: .bottom) {
                if isValid {
                    Button(action: finish) {
                        Text("Connect Spotify").fontWeight(.semibold)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .foregroundStyle(Color(uiColor: .systemBackground))
                            .background(MaiTaste.ink(scheme), in: Capsule())
                    }
                    .buttonStyle(PressStyle(depth: 0.97))
                    .fontDesign(.rounded)
                    .padding(.horizontal, 24).padding(.vertical, 10)
                    .background(.bar)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: isValid)
            .navigationTitle("Set up Spotify")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .onAppear { entry = settings.spotifyClientID }
    }

    private func finish() {
        guard isValid else { return }
        settings.spotifyClientID = appID
        onReady()
    }

    private func step(_ number: Int, _ title: LocalizedStringKey, _ detail: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)").font(.system(.subheadline, design: .rounded, weight: .bold))
                .frame(width: 28, height: 28).background(.quaternary, in: Circle())
                .accessibilityLabel("Step \(number)")
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(.headline, design: .rounded))
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.top, 3)
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func pill(_ title: LocalizedStringKey, symbol: String) -> some View {
        Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).labelStyle(.titleAndIcon)
            .padding(.horizontal, 16).frame(minHeight: 44)
            .background(.quaternary.opacity(0.6), in: Capsule())
    }
}
