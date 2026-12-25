import SwiftUI

struct BridgeView: View {
    @Bindable var settings: AppSettings
    let account: BridgeAccount
    @Environment(\.openURL) private var openURL
    @State private var query = ""

    var body: some View {
        Section {
            TextField("Song, artist or style", text: $query)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit(openSearch)
            Button("Search YouTube Music", systemImage: "arrow.up.forward", action: openSearch)
                .disabled(YouTubeSearch.url(for: query) == nil)
        } header: {
            Text("On this iPhone")
        } footer: {
            Text("Your search opens in the YouTube Music app or a browser. You choose what plays there. Juju can’t control that queue.")
        }

        Section {
            TextField("Bridge address", text: $settings.ytmBridgeURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            SecureField("Bridge token (optional)", text: $settings.ytmBridgeToken)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button { Task { await account.checkConnection() } } label: {
                HStack {
                    Text("Test connection")
                    Spacer()
                    if account.isLooking {
                        ProgressView().controlSize(.small).accessibilityLabel("Connecting")
                    } else {
                        Image(systemName: "waveform.path.ecg").foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
            }
            .disabled(account.isLooking)
        } header: {
            Text("Play in Juju with a Mac")
        } footer: {
            if !account.isLooking, let answers = account.answers {
                VStack(alignment: .leading, spacing: 6) {
                    if answers {
                        Label("Your Mac answers.", systemImage: "checkmark.circle.fill").foregroundStyle(.primary, .green)
                    } else {
                        Label("Can’t reach your Mac. Check the address, and that the bridge is running there.", systemImage: "exclamationmark.triangle")
                    }
                    if account.isSignedIn == false {
                        Label("The bridge isn’t signed in, so likes stay in Juju. Sign in on your Mac to also save them to YouTube Music.", systemImage: "heart.slash")
                    }
                }
            }
        }
        .onChange(of: settings.ytmBridgeURL) { account.changed() }
        .onChange(of: settings.ytmBridgeToken) { account.changed() }
    }

    private func openSearch() {
        if let url = YouTubeSearch.url(for: query) { openURL(url) }
    }
}
