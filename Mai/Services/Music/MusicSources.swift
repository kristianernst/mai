import Foundation

/// Somebody's account with a service, as far as the rest of the app needs to know it.
@MainActor
protocol MusicAccount: AnyObject {
    var status: AccountStatus { get }
    /// Whether a song could start now. Only looks where it has to.
    func isReady(onScreen: Bool) async -> Bool
    /// Asks whoever has to be asked. True once it can be used.
    func connect() async -> Bool
    /// Has a look how it's doing.
    func refresh() async
    /// Forgets the account.
    func leave()
}

/// How an account is doing, and the one thing to do about it. The screens show this and know no more.
struct AccountStatus: Equatable {
    enum Health { case ready, open, trouble }
    enum Step: Equatable {
        /// Ask, sign in or allow it.
        case connect(String)
        /// Open another app, or something else if it isn't there.
        case visit(String, URL, otherwise: URL? = nil)
        /// It takes a closer look, on the service's own page.
        case page(String)

        var title: String { switch self { case .connect(let title), .visit(let title, _, _), .page(let title): title } }
    }
    var health: Health
    /// One line, on its card.
    var text: String
    /// Said large when nothing can play, and what helps.
    var headline = "", advice = ""
    var step: Step?
    var isBusy = false

    var isReady: Bool { health == .ready }
}

/// Every place music can come from, with its catalogue, its player and its account.
@MainActor
final class MusicSources {
    private let providers: [MusicProviderKind: any MusicProvider]
    private let accounts: [MusicProviderKind: any MusicAccount]

    init(_ providers: [MusicProviderKind: any MusicProvider], accounts: [MusicProviderKind: any MusicAccount] = [:]) {
        self.providers = providers
        self.accounts = accounts
    }

    /// One stands in for all of them, for tests.
    convenience init(_ provider: any MusicProvider) {
        self.init(Dictionary(uniqueKeysWithValues: MusicProviderKind.allCases.map { ($0, provider) }))
    }

    nonisolated func supports(_ kind: MusicProviderKind) -> Bool {
        providers[kind] != nil && kind.service.isOpen()
    }

    subscript(_ kind: MusicProviderKind) -> any MusicProvider { providers[kind] ?? NoMusic() }
    func account(for kind: MusicProviderKind) -> (any MusicAccount)? { accounts[kind] }
    func account<Account: MusicAccount>(_ type: Account.Type) -> Account? { accounts.values.lazy.compactMap { $0 as? Account }.first }

    func status(of kind: MusicProviderKind) -> AccountStatus {
        guard supports(kind) else { return AccountStatus(health: .trouble, text: "Unavailable") }
        return accounts[kind]?.status ?? AccountStatus(health: .ready, text: kind.service.needs)
    }
}

extension MusicSources {
    /// The real ones.
    static func live(settings: AppSettings, audioDirector: AudioDirector) -> MusicSources {
        let apple = AppleMusicProvider()
        var providers: [MusicProviderKind: any MusicProvider] = [.appleMusic: apple]
        var accounts: [MusicProviderKind: any MusicAccount] = [.appleMusic: AppleMusicAccount(onLeave: apple.forgetLibrary)]
        #if PERSONAL
        if MusicProviderKind.choices.contains(.spotify) {
            let auth = SpotifyAuthManager()
            let spotify = SpotifyMusicProvider(
                auth: auth,
                clientIDProvider: { await MainActor.run { settings.spotifyAppID } },
                chosenDevice: { await MainActor.run { settings.spotifyDeviceID } },
                wake: { uri in await SpotifyVisit.wake(clientID: await MainActor.run { settings.spotifyAppID }, playing: uri) }
            )
            providers[.spotify] = spotify
            accounts[.spotify] = SpotifyAccount(auth: auth, api: spotify, settings: settings)
        }
        let youTube = YouTubeMusicProvider(
            baseURLProvider: { settings.ytmBridgeURL },
            tokenProvider: { settings.ytmBridgeToken },
            audioDirector: audioDirector
        )
        providers[.youtubeMusic] = youTube
        accounts[.youtubeMusic] = BridgeAccount(api: youTube, settings: settings)
        #if DEBUG
        providers[.ambient] = AmbientSynthProvider(audioDirector: audioDirector)
        #endif
        #endif
        return MusicSources(providers, accounts: accounts)
    }
}

/// A service this copy of the app doesn't have.
private struct NoMusic: MusicProvider {
    var isConnected: Bool { false }
    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) { ([], []) }
    func searchTracks(query: String, limit: Int) async throws -> [Track] { [] }
    func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { [] }
    func playSet(tracks: [Track]) async throws { throw MaiError.providerUnavailable("This copy of Juju can’t play from there.") }
    func enqueue(track: Track) async throws {}
    func pause() async throws {}
    func resume() async throws {}
    func stop() async {}
    func seek(to seconds: Double) async throws {}
    func currentPlayback() async throws -> PlaybackSnapshot { .empty }
}
