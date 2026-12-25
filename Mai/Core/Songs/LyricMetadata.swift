import Foundation

/// Optional, metadata-only LRCLIB v2 client. Enable only with a public, impersonal project URL.
/// Do not forward any user request, history, bridge credentials, account identifiers or cookies.
actor LyricMetadata {
    private let client: String
    private let session: URLSession
    private var next = ContinuousClock.now
    private var busy = false

    init(project: URL, session: URLSession? = nil) {
        client = "Juju/0.6 (\(project.absoluteString))"
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = false
            config.httpCookieStorage = nil
            config.urlCache = nil
            config.urlCredentialStorage = nil
            self.session = URLSession(configuration: config)
        }
    }

    private struct Result: Decodable {
        let trackName: String
        let artistName: String
        let duration: Double
        let instrumental: Bool
        let hasPlainLyrics: Bool
        let hasSyncedLyrics: Bool
    }

    static func match(_ data: Data, to track: Track) -> Bool? {
        guard track.provider.service.terms.lyrics, let length = track.durationSeconds, length > 0,
              let matches = try? JSONDecoder().decode([Result].self, from: data) else { return nil }
        let title = SongTitle.fold(track.title), artist = SongTitle.fold(track.artist)
        guard !artist.isEmpty, !title.isEmpty else { return nil }
        var signals = Set<Bool>()
        for hit in matches where abs(hit.duration - length) <= 2 &&
            SongTitle.fold(hit.trackName) == title && SongTitle.fold(hit.artistName) == artist {
            let words = hit.hasPlainLyrics || hit.hasSyncedLyrics
            guard hit.instrumental != words else { return nil }
            signals.insert(words)
        }
        return signals.count == 1 ? signals.first : nil
    }

    func hasWords(_ track: Track) async -> Bool? {
        guard track.provider.service.terms.lyrics, let length = track.durationSeconds, length > 0,
              !busy, .now >= next, !Task.isCancelled,
              var url = URLComponents(string: "https://lrclib.net/api/v2/search") else { return nil }
        url.queryItems = [URLQueryItem(name: "track_name", value: track.title),
                          URLQueryItem(name: "artist_name", value: track.artist)]
        guard let address = url.url else { return nil }
        var request = URLRequest(url: address, timeoutInterval: 0.9)
        request.setValue(client, forHTTPHeaderField: "User-Agent")
        busy = true
        next = .now.advanced(by: .milliseconds(750))
        defer {
            busy = false
            next = max(next, .now.advanced(by: .milliseconds(250)))
        }
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 429 {
            let delay = Int(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60
            next = .now.advanced(by: .seconds(max(delay, 1))).advanced(by: .milliseconds(Int.random(in: 100...300)))
        }
        guard http.statusCode == 200 else { return nil }
        return Self.match(data, to: track)
    }
}
