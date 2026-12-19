import Foundation
import Observation
import UIKit

/// Slim, opinionated Settings store (5 controls total).
/// Implicit intelligence rule: if an API key is provided, Mai uses Cloud LLM + Cloud TTS;
/// otherwise Mai runs 100% on-device via Apple FoundationModels + Apple Neural Voice.
@MainActor
@Observable
final class AppSettings {
    private let defaults: UserDefaults
    private let useKeychain: Bool

    // MARK: - Music Source
    var musicProvider: MusicProviderKind {
        didSet { defaults.set(musicProvider.rawValue, forKey: "mai.musicProvider") }
    }
    var spotifyClientID: String {
        didSet { defaults.set(spotifyClientID, forKey: "mai.spotifyClientID") }
    }
    var ytmBridgeURL: String {
        didSet { defaults.set(ytmBridgeURL, forKey: "mai.ytmBridgeURL") }
    }
    var ytmBridgeToken: String {
        didSet { scheduleKeychainSave(ytmBridgeToken, key: "ytm_bridge_token") }
    }

    // MARK: - Optional Cloud Upgrade (One OpenAI-Compatible Key)
    var cloudAPIKey: String {
        didSet { scheduleKeychainSave(cloudAPIKey, key: "llm_api_key") }
    }

    var hasCloudAPIKey: Bool {
        !cloudAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Voice Presence
    var talksBetweenSongs: Bool {
        didSet { defaults.set(talksBetweenSongs, forKey: "mai.talksBetweenSongs") }
    }

    private var keychainTasks: [String: Task<Void, Never>] = [:]

    init(defaults: UserDefaults = .standard, useKeychain: Bool = true) {
        self.defaults = defaults
        self.useKeychain = useKeychain
        self.musicProvider = defaults.string(forKey: "mai.musicProvider").flatMap(MusicProviderKind.init) ?? MusicProviderKind.defaultForBuild
        self.spotifyClientID = defaults.string(forKey: "mai.spotifyClientID") ?? ""
        self.ytmBridgeURL = defaults.string(forKey: "mai.ytmBridgeURL") ?? "http://127.0.0.1:8765"
        self.ytmBridgeToken = useKeychain ? KeychainStore.load(for: "ytm_bridge_token") : ""
        self.cloudAPIKey = useKeychain ? KeychainStore.load(for: "llm_api_key") : ""
        self.talksBetweenSongs = defaults.object(forKey: "mai.talksBetweenSongs") as? Bool ?? true
    }

    private func scheduleKeychainSave(_ value: String, key: String) {
        guard useKeychain else { return }
        keychainTasks[key]?.cancel()
        let ticket = BackgroundTaskGuard.Ticket(name: "mai.keychain.\(key)")
        keychainTasks[key] = Task { @MainActor in
            defer { ticket.end() }
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            KeychainStore.save(value, for: key)
        }
    }
}
