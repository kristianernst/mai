import AuthenticationServices
import Foundation
import Observation

/// What can go wrong with Spotify, in words that say what to do about it.
enum SpotifyProblem: LocalizedError, Equatable, Sendable {
    case noDevice, premiumNeeded, notInvited, limitReached, signedOut, refused, offline, unexpected

    var errorDescription: String? {
        switch self {
        case .noDevice: "Open Spotify once so Juju can find it."
        case .premiumNeeded: "Spotify only lets Premium accounts be played from other apps."
        case .notInvited: "This account isn’t on your Spotify app’s guest list. Add its email under User Management."
        case .limitReached: "Spotify’s limit for personal apps is used up for now. It resets by itself, so try again later."
        case .signedOut: "Spotify signed you out. Connect again to keep listening."
        case .refused: "Nothing was connected, because access was turned down at Spotify."
        case .offline: "Can’t reach Spotify. Check your connection and try again."
        case .unexpected: "Spotify didn’t answer as expected. Try again in a moment."
        }
    }

    static let asleep = MaiError.playerAsleep(SpotifyProblem.noDevice.errorDescription ?? "")

    /// Spotify explains itself in a status code and sometimes a reason.
    init(status: Int, body: Data) {
        struct Reply: Decodable {
            struct Problem: Decodable { let message: String?; let reason: String? }
            let error: Problem?
        }
        let problem = (try? JSONDecoder().decode(Reply.self, from: body))?.error
        let text = ((problem?.reason ?? "") + " " + (problem?.message ?? String(decoding: body, as: UTF8.self))).lowercased()
        self = switch status {
        case 401: .signedOut
        case 403 where text.contains("premium"): .premiumNeeded
        case 403 where text.contains("register") || text.contains("allowlist") || text.contains("user management"): .notInvited
        case 404 where text.contains("device"): .noDevice
        case 429: .limitReached
        default: .unexpected
        }
    }
}

/// The listener's Spotify account, from connecting it to forgetting it.
@MainActor
@Observable
final class SpotifyAccount: MusicAccount {
    struct Profile: Equatable, Sendable {
        let name: String
        let picture: URL?
    }

    struct Device: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let kind: String
        let isActive: Bool
        var isPhone: Bool { kind.lowercased() == "smartphone" }

        var symbol: String {
            switch kind.lowercased() {
            case "smartphone": "iphone"
            case "tablet": "ipad"
            case "computer": "laptopcomputer"
            case "tv", "castvideo", "stb": "tv"
            case "automobile": "car"
            default: "hifispeaker"
            }
        }
    }

    enum Stage: Equatable { case signedOut, signingIn, signedIn }

    private(set) var stage: Stage
    private(set) var profile: Profile?
    private(set) var devices: [Device] = []
    private(set) var problem: SpotifyProblem?

    private let auth: SpotifyAuthManager
    private let api: SpotifyMusicProvider
    private let settings: AppSettings

    init(auth: SpotifyAuthManager, api: SpotifyMusicProvider, settings: AppSettings) {
        self.auth = auth
        self.api = api
        self.settings = settings
        stage = auth.isConnected ? .signedIn : .signedOut
        #if DEBUG
        // See the connected screens without anyone's account.
        if UserDefaults.standard.bool(forKey: "MAI_SPOTIFY_STUB") {
            stage = .signedIn
            profile = Profile(name: "Robin", picture: nil)
            devices = [Device(id: "phone", name: "iPhone Duo", kind: "Smartphone", isActive: true),
                       Device(id: "desk", name: "Kitchen speaker", kind: "Speaker", isActive: false)]
            isStub = true
        }
        #endif
    }

    #if DEBUG
    private var isStub = false
    #endif

    /// Spotify identifies apps by an ID anyone can get for free. A copy of Mai
    /// built with one never has to ask.
    var needsSetup: Bool { settings.spotifyAppID.isEmpty }

    static func isAppID(_ text: String) -> Bool { text.wholeMatch(of: /[0-9a-f]{32}/) != nil }

    var status: AccountStatus {
        guard stage == .signedIn else {
            let isBusy = stage == .signingIn, title = isBusy ? "Connecting…" : "Connect Spotify"
            return AccountStatus(health: problem == nil ? .open : .trouble, text: problem?.errorDescription ?? MusicService.spotify.needs,
                                 headline: "Connect Spotify", advice: "Sign in to play from your own account.",
                                 step: needsSetup ? .page(title) : .connect(title), isBusy: isBusy)
        }
        return AccountStatus(health: problem == nil ? .ready : .trouble, text: problem?.errorDescription ?? "Connected",
                             headline: "Wake up Spotify", advice: problem?.errorDescription ?? "Open it once, then come back. Juju starts your music by itself.",
                             step: .visit("Open Spotify", URL(string: "spotify:")!, otherwise: URL(string: "https://apps.apple.com/app/id324684580")))
    }

    /// Spotify has to be found first. On screen, Juju can wake it once the song is known.
    func isReady(onScreen: Bool) async -> Bool {
        await findDevices()
        return stage == .signedIn && (!devices.isEmpty || onScreen && problem == nil)
    }

    func connect() async -> Bool { await signIn() }
    func leave() { signOut() }

    /// True once the account can be used.
    func signIn() async -> Bool {
        guard stage != .signingIn else { return false }
        problem = nil
        stage = .signingIn
        do {
            try await auth.authorize(clientID: settings.spotifyAppID)
            // Signing in works for anyone. Only a real request shows whether
            // this account may use the app.
            profile = try await api.profile()
            stage = .signedIn
            await findDevices()
            return true
        } catch is CancellationError {
            // They closed the page. That needs no comment.
        } catch {
            problem = Self.problem(from: error)
        }
        auth.disconnect()
        stage = .signedOut
        return false
    }

    func refresh() async {
        #if DEBUG
        if isStub { return }
        #endif
        guard stage == .signedIn else { return }
        do {
            profile = try await api.profile()
            problem = nil
        } catch {
            report(error)
        }
        if stage == .signedIn { await findDevices() }
    }

    func findDevices() async {
        guard stage == .signedIn else { return }
        do {
            devices = try await api.devices()
            if problem == .noDevice || problem == .offline { problem = nil }
        } catch {
            report(error)
        }
    }

    func play(on device: Device) async {
        settings.spotifyDeviceID = device.id
        devices = devices.map { Device(id: $0.id, name: $0.name, kind: $0.kind, isActive: $0.id == device.id) }
        do { try await api.move(to: device.id) } catch { report(error) }
    }

    /// Notice trouble met while playing, so Settings can explain it.
    func report(_ error: any Error) {
        guard !(error is CancellationError) else { return }
        let found = Self.problem(from: error)
        problem = found
        if found == .signedOut {
            auth.disconnect()
            forget()
            problem = .signedOut
        }
    }

    func signOut() {
        auth.disconnect()
        forget()
    }

    private func forget() {
        stage = .signedOut
        profile = nil
        devices = []
        problem = nil
        settings.spotifyDeviceID = ""
    }

    private static func problem(from error: any Error) -> SpotifyProblem {
        switch error {
        case let problem as SpotifyProblem: problem
        case MaiError.playerAsleep: .noDevice
        case MaiError.notAuthenticated: .signedOut
        case is URLError: .offline
        default: .unexpected
        }
    }
}
