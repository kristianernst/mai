import Foundation
import Observation

enum YouTubeSearch {
    static func url(for query: String) -> URL? {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, var link = URLComponents(string: "https://music.youtube.com/search") else { return nil }
        link.queryItems = [URLQueryItem(name: "q", value: text)]
        // A literal plus in an artist’s name would otherwise arrive as a space.
        link.percentEncodedQuery = link.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return link.url
    }
}

/// The small program on the listener's own Mac that YouTube Music plays through.
@MainActor
@Observable
final class BridgeAccount: MusicAccount {
    /// Nil until somebody has asked.
    private(set) var answers: Bool?
    /// Whether it's signed in, so that hearts get to YouTube Music, too. Nil when it can't say.
    private(set) var isSignedIn: Bool?
    private(set) var isLooking = false

    private let api: YouTubeMusicProvider
    private let settings: AppSettings

    init(api: YouTubeMusicProvider, settings: AppSettings) {
        self.api = api
        self.settings = settings
    }

    var status: AccountStatus {
        if answers == nil, !settings.hasBridgeAddress {
            return AccountStatus(health: .open, text: MusicService.youtubeMusic.needs, headline: "YouTube Music",
                                 advice: "Search on this iPhone or connect a Mac to play in Juju.", step: .page("Search or connect"))
        }
        return answers == false
            ? AccountStatus(health: .trouble, text: "Your Mac doesn’t answer", headline: "Music is offline",
                            advice: "You can search YouTube Music on this iPhone. To play in Juju, start the bridge on your Mac.",
                            step: .page("Search or connect"))
            : AccountStatus(health: .ready, text: answers == true ? "Ready on your Mac" : MusicService.youtubeMusic.needs)
    }

    func isReady(onScreen: Bool) async -> Bool {
        let online = await api.isConnected
        answers = online
        return online
    }

    func refresh() async {
        // Opening the search page needs no connection to a bridge.
        guard settings.hasBridgeAddress else { return }
        await checkConnection()
    }

    func checkConnection() async {
        isLooking = true
        defer { isLooking = false }
        let online = await api.isConnected, account = online ? await api.hasAccount() : nil
        guard !Task.isCancelled else { return }
        (answers, isSignedIn) = (online, account)
    }

    /// Somebody is typing another address.
    func changed() { (answers, isSignedIn) = (nil, nil) }

    func connect() async -> Bool { await isReady(onScreen: true) }
    func leave() { changed() }
}

extension MaiOrchestrator {
    /// The address and the key of another Mac, from a link.
    func connectBridge(_ link: BridgeLink) {
        guard sources.supports(.youtubeMusic) else { return }
        let isElsewhere = !BridgeLink.sameServer(settings.ytmBridgeURL, link.address.absoluteString)
            || (link.token != nil && link.token != settings.ytmBridgeToken)
        if isElsewhere { endSession(with: .youtubeMusic) }
        send(.switchProvider(.youtubeMusic))
        settings.ytmBridgeURL = link.address.absoluteString
        if let token = link.token { settings.ytmBridgeToken = token }
    }
}
