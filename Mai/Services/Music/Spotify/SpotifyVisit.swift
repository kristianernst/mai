import CryptoKit
import UIKit

/// iOS puts Spotify to sleep as soon as nothing plays, and nothing on the web can wake
/// it. A short visit to the app can. Spotify starts the song and hands the screen back.
@MainActor
enum SpotifyVisit {
    /// Only an app on screen may open another one.
    enum Outcome: Sendable { case back, notNow, notInstalled }

    /// The link Spotify's own login code opens, with a song to begin with.
    static func link(clientID: String, playing uri: String) -> URL? {
        var link = URLComponents(string: "spotify-action://authorize")
        // Spotify answers with a code nobody needs, because Mai is signed in already.
        let challenge = Data(SHA256.hash(data: Data(UUID().uuidString.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        link?.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: SpotifyAuthManager.redirectURI),
            URLQueryItem(name: "scope", value: SpotifyAuthManager.scopes + " app-remote-control"),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "utm_source", value: Bundle.main.bundleIdentifier),
            URLQueryItem(name: "nosignup", value: "true"),
            URLQueryItem(name: "nolinks", value: "true"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "play_uri", value: uri)
        ]
        return link?.url
    }

    static func isReturn(_ url: URL) -> Bool { url.absoluteString.hasPrefix(SpotifyAuthManager.redirectURI) }

    static func wake(clientID: String, playing uri: String) async -> Outcome {
        guard UIApplication.shared.canOpenURL(URL(string: "spotify:")!) else { return .notInstalled }
        guard UIApplication.shared.applicationState == .active, let link = link(clientID: clientID, playing: uri) else { return .notNow }
        let back = AsyncStream<Void> { found in
            nonisolated(unsafe) let watch = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in found.finish() }
            found.onTermination = { _ in NotificationCenter.default.removeObserver(watch) }
        }
        guard await UIApplication.shared.open(link) else { return .notNow }
        // The first time, Spotify asks whether that's all right.
        for await _ in back {}
        return Task.isCancelled ? .notNow : .back
    }
}
