import Foundation
import Observation
import UIKit

/// An external setup link is a proposal. Only the confirmation button applies it.
struct BridgeLink: Identifiable {
    let id = UUID()
    let address: URL
    let token: String?

    init?(_ link: URL) {
        guard link.scheme == "mai", link.host == "configure",
              let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems,
              items.filter({ $0.name == "url" }).count == 1,
              items.filter({ $0.name == "token" }).count <= 1,
              let value = items.first(where: { $0.name == "url" })?.value,
              let address = Self.validAddress(value) else { return nil }
        self.address = address
        token = items.first(where: { $0.name == "token" })?.value
    }

    static func validAddress(_ value: String) -> URL? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed, encodingInvalidCharacters: false),
              let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = url.host(), !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              (1...65535).contains(url.port ?? 80) else { return nil }
        return url
    }

    static func sameServer(_ first: String, _ second: String) -> Bool {
        guard let a = validAddress(first), let b = validAddress(second) else { return false }
        func prefix(_ url: URL) -> String {
            let path = url.path(percentEncoded: true)
            return path.hasSuffix("/") ? String(path.dropLast()) : path
        }
        return a.scheme?.lowercased() == b.scheme?.lowercased()
            && a.host()?.lowercased() == b.host()?.lowercased() && a.port == b.port
            && prefix(a) == prefix(b)
    }
}

/// Slim, opinionated Settings store.
/// Implicit intelligence rule: if an API key is provided, Mai uses Cloud LLM + Cloud TTS;
/// otherwise Mai runs 100% on-device via Apple FoundationModels + Apple Neural Voice.
@MainActor
@Observable
final class AppSettings {
    let defaults: UserDefaults
    private let useKeychain: Bool

    // MARK: - Music Source
    var musicProvider: MusicProviderKind {
        didSet { defaults.set(musicProvider.rawValue, forKey: "mai.musicProvider") }
    }
    var spotifyClientID: String {
        didSet { defaults.set(spotifyClientID, forKey: "mai.spotifyClientID") }
    }
    /// The listener's own Spotify app, or the one this copy of Mai was built with.
    var spotifyAppID: String {
        let own = spotifyClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        return own.isEmpty ? Self.builtInSpotifyAppID : own
    }
    static let builtInSpotifyAppID = (Bundle.main.object(forInfoDictionaryKey: "MaiSpotifyAppID") as? String ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    var spotifyDeviceID: String {
        didSet { defaults.set(spotifyDeviceID, forKey: "mai.spotifyDeviceID") }
    }
    var hasBridgeAddress: Bool {
        defaults.string(forKey: "mai.ytmBridgeURL") != nil && BridgeLink.validAddress(ytmBridgeURL) != nil
    }
    var ytmBridgeURL: String {
        didSet {
            guard ytmBridgeURL != oldValue else { return }
            if !BridgeLink.sameServer(oldValue, ytmBridgeURL) {
                // Clear before persisting a new destination, even if the app
                // exits inside the normal debounced keychain write window.
                if !ytmBridgeToken.isEmpty { ytmBridgeToken = "" }
                if useKeychain, let pending = keychainTasks.removeValue(forKey: "ytm_bridge_token") {
                    pending.cancel()
                    KeychainStore().delete(for: "ytm_bridge_token")
                }
            }
            defaults.set(ytmBridgeURL, forKey: "mai.ytmBridgeURL")
        }
    }
    var ytmBridgeToken: String {
        didSet { scheduleKeychainSave(ytmBridgeToken, key: "ytm_bridge_token") }
    }

    // MARK: - Optional Cloud Upgrade (One OpenAI-Compatible Key)
    var cloudAPIKey: String {
        didSet {
            scheduleKeychainSave(cloudAPIKey, key: "llm_api_key")
            if oldValue.isEmpty { knowsWhatIsShared = true }
        }
    }
    /// Whether they connected their AI where it says what OpenAI gets by now. When it gets more, this needs another name.
    var knowsWhatIsShared: Bool {
        get { defaults.bool(forKey: Self.sharing) }
        set { defaults.set(newValue, forKey: Self.sharing) }
    }
    static let sharing = "mai.knowsWhatIsShared"

    var hasCloudAPIKey: Bool {
        !cloudAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Voice Presence
    /// ChatGPT may read what Juju remembers. Only ever because the listener switched it on.
    var sharesMemory: Bool {
        didSet { defaults.set(sharesMemory, forKey: "mai.sharesMemory") }
    }
    var talksBetweenSongs: Bool {
        didSet { defaults.set(talksBetweenSongs, forKey: "mai.talksBetweenSongs") }
    }

    var djVoice: DJVoice {
        didSet { defaults.set(djVoice.rawValue, forKey: "mai.djVoice") }
    }

    /// Services that closed, once everything that came from there is gone.
    var closed: Set<MusicProviderKind> {
        get { Set((defaults.stringArray(forKey: "mai.closed") ?? []).compactMap(MusicProviderKind.init)) }
        set { defaults.set(newValue.map(\.rawValue).sorted(), forKey: "mai.closed") }
    }

    private var keychainTasks: [String: Task<Void, Never>] = [:]

    init(defaults: UserDefaults = .standard, useKeychain: Bool = true) {
        self.defaults = defaults
        self.useKeychain = useKeychain
        self.musicProvider = .chosen(in: defaults)
        #if PERSONAL
        self.spotifyClientID = defaults.string(forKey: "mai.spotifyClientID") ?? ""
        self.spotifyDeviceID = defaults.string(forKey: "mai.spotifyDeviceID") ?? ""
        self.ytmBridgeURL = defaults.string(forKey: "mai.ytmBridgeURL") ?? "http://127.0.0.1:8765"
        self.ytmBridgeToken = useKeychain ? KeychainStore().load(for: "ytm_bridge_token") : ""
        #else
        self.spotifyClientID = ""
        self.spotifyDeviceID = ""
        self.ytmBridgeURL = ""
        self.ytmBridgeToken = ""
        #endif
        self.cloudAPIKey = useKeychain ? KeychainStore().load(for: "llm_api_key") : ""
        self.sharesMemory = defaults.bool(forKey: "mai.sharesMemory")
        self.talksBetweenSongs = defaults.object(forKey: "mai.talksBetweenSongs") as? Bool ?? true
        self.djVoice = defaults.string(forKey: "mai.djVoice").flatMap(DJVoice.init) ?? .juniper
    }

    private func scheduleKeychainSave(_ value: String, key: String) {
        guard useKeychain else { return }
        keychainTasks[key]?.cancel()
        let ticket = BackgroundTaskGuard.Ticket(name: "mai.keychain.\(key)")
        keychainTasks[key] = Task { @MainActor in
            defer { ticket.end() }
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            KeychainStore().save(value, for: key)
        }
    }
}
