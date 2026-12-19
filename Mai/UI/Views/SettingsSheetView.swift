import SwiftUI

/// Ultra-clean 4-section Settings sheet (cut from ~20 knobs down to 5 essential controls).
struct SettingsSheetView: View {
    @Bindable var orchestrator: MaiOrchestrator
    @Environment(\.dismiss) private var dismiss

    @State private var confirmResetMemory = false
    @State private var connectionNote: String?

    var body: some View {
        NavigationStack {
            Form {
                musicSection
                intelligenceSection
                presenceSection
                memorySection

                if let connectionNote {
                    Section {
                        Text(connectionNote)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Mai")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                    }
                    .buttonStyle(.glassProminent)
                }
            }
            .confirmationDialog(
                "Clear all saved taste preferences and listening signals?",
                isPresented: $confirmResetMemory,
                titleVisibility: .visible
            ) {
                Button("Reset Taste Memory", role: .destructive) {
                    orchestrator.resetTasteMemory()
                    connectionNote = "Taste memory cleared."
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    // MARK: - 1. Music Subscription

    private var musicSection: some View {
        @Bindable var settings = orchestrator.settings
        let providerBinding = Binding<MusicProviderKind>(
            get: { settings.musicProvider },
            set: { orchestrator.send(.switchProvider($0)) }
        )

        return Section("Music") {
            Picker("Source", selection: providerBinding) {
                ForEach(MusicProviderKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }
            .pickerStyle(.segmented)

            switch settings.musicProvider {
            case .spotify:
                TextField("Spotify Client ID", text: $settings.spotifyClientID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                HStack {
                    if orchestrator.spotifyConnected {
                        Label("Connected", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Spacer()
                        Button("Disconnect", role: .destructive) {
                            orchestrator.disconnectSpotify()
                            connectionNote = "Disconnected from Spotify."
                        }
                        .buttonStyle(.glass)
                    } else {
                        Button("Connect Spotify") {
                            Task {
                                do {
                                    try await orchestrator.connectSpotify()
                                    connectionNote = "Connected to Spotify."
                                } catch {
                                    connectionNote = error.localizedDescription
                                }
                            }
                        }
                        .buttonStyle(.glassProminent)
                    }
                }

                Text("Add `mai://spotify-callback` as a Redirect URI in your Spotify Developer Dashboard.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

            case .youtubeMusic:
                TextField("Local Bridge URL", text: $settings.ytmBridgeURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)

                SecureField("Bridge Token (optional)", text: $settings.ytmBridgeToken)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Button {
                    Task {
                        let online = await orchestrator.testYouTubeMusicBridge()
                        connectionNote = online
                            ? "YouTube Music bridge is online."
                            : "Bridge unreachable. Run `uvicorn server:app --host 0.0.0.0 --port 8765` in `bridge/`."
                    }
                } label: {
                    HStack {
                        Text("Test Connection")
                        Spacer()
                        Image(systemName: "waveform.path.ecg")
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }

            #if DEBUG
            case .ambient:
                Text("Debug-only preview synth for Simulator testing.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            #endif
            }
        }
    }

    // MARK: - 2. Optional Cloud Intelligence (One Key)

    private var intelligenceSection: some View {
        @Bindable var settings = orchestrator.settings

        return Section {
            SecureField("OpenAI API Key (optional)", text: $settings.cloudAPIKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        } header: {
            Text("Smarter Mai")
        } footer: {
            Text("By default Mai runs on-device with Apple Intelligence and local voice. Adding an API key upgrades curation and AI-generated voice using OpenAI (listening history and requests are sent to OpenAI when enabled; your microphone audio always stays on-device).")
        }
    }

    // MARK: - 3. DJ Voice Presence

    private var presenceSection: some View {
        @Bindable var settings = orchestrator.settings

        return Section {
            Toggle("Mai talks between songs", isOn: $settings.talksBetweenSongs)
        }
    }

    // MARK: - 4. Taste Memory Erasure

    private var memorySection: some View {
        Section {
            Button("Reset Taste Memory", role: .destructive) {
                confirmResetMemory = true
            }
        }
    }
}
