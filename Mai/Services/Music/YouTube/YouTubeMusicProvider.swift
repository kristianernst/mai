import Foundation

/// YouTube Music provider talking to the local Python bridge (`bridge/server.py`),
/// pre-loading entire sets into `AudioDirector`'s gapless `AVQueuePlayer` for background playback.
// Commit transport metadata and AVQueuePlayer mutations together. Catalog HTTP
// and decoding stay off the UI actor.
@MainActor
final class YouTubeMusicProvider: StreamingProvider {
    private let baseURLProvider: @MainActor @Sendable () -> String
    private let tokenProvider: @MainActor @Sendable () -> String
    private let audioDirector: AudioDirector
    private let session: URLSession

    private var currentTrack: Track?
    private var preloadedTracks: [String: Track] = [:]
    private var queuedTrackIDs: [String] = []
    private var prefetchTask: Task<Void, Never>?
    private var prefetchID: String?

    nonisolated init(
        baseURLProvider: @escaping @MainActor @Sendable () -> String,
        tokenProvider: @escaping @MainActor @Sendable () -> String,
        audioDirector: AudioDirector,
        session: URLSession = .maiMedia
    ) {
        self.baseURLProvider = baseURLProvider
        self.tokenProvider = tokenProvider
        self.audioDirector = audioDirector
        self.session = session
    }

    nonisolated var isConnected: Bool {
        get async {
            guard var req = await authorizedRequest(path: "/health") else { return false }
            req.timeoutInterval = 2.5
            guard let (_, response) = try? await session.data(for: req),
                  let http = response as? HTTPURLResponse else {
                return false
            }
            return http.statusCode == 200
        }
    }

    nonisolated func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) {
        guard let req = await authorizedRequest(path: "/taste") else {
            throw MaiError.missingConfiguration("Add the address of your Mac in Profile, under Music.")
        }
        let (data, response) = try await session.data(for: req)
        try validate(response)
        let decoded = try JSONDecoder().decode(YTMTasteResponse.self, from: data)
        return (
            recent: decoded.recent.map { $0.toTrack() },
            liked: decoded.liked.map { $0.toTrack() }
        )
    }

    nonisolated func searchTracks(query: String, limit: Int = 6) async throws -> [Track] {
        let response = try await searchResponse(query: query, limit: limit)
        let prefix = "mai:playlist:"
        if query.hasPrefix(prefix), !response.exactCounts.isEmpty {
            let terms = String(query.dropFirst(prefix.count))
            let styles = StyleBook.find(in: terms.components(separatedBy: " "))
            if styles.count == 1 { CatalogueEar.shared.observe(response.exactCounts, for: styles[0].style) }
        }
        return response.tracks.map { $0.toTrack() }
    }

    /// Inject this instance for a separate, deadline-bound style lookup when needed.
    nonisolated func makeSongEar() -> CatalogueEar {
        CatalogueEar { [weak self] style in
            guard let self else { return [:] }
            let response = try? await self.searchResponse(query: "mai:playlist:" + style, limit: 15)
            return response?.exactCounts ?? [:]
        }
    }

    private nonisolated func searchResponse(query: String, limit: Int) async throws -> YTMTrackListResponse {
        guard let req = await authorizedRequest(
            path: "/search",
            queryItems: [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "limit", value: String(limit))
            ]
        ) else {
            throw MaiError.missingConfiguration("Invalid YouTube Music Bridge URL.")
        }
        let (data, response) = try await session.data(for: req)
        try validate(response)
        return try JSONDecoder().decode(YTMTrackListResponse.self, from: data)
    }

    nonisolated func fetchRelated(to track: Track, limit: Int = 6) async throws -> [Track] {
        guard let req = await authorizedRequest(
            path: "/related/\(track.id)",
            queryItems: [URLQueryItem(name: "limit", value: String(limit))]
        ) else {
            throw MaiError.missingConfiguration("Invalid YouTube Music Bridge URL.")
        }
        let (data, response) = try await session.data(for: req)
        try validate(response)
        let decoded = try JSONDecoder().decode(YTMTrackListResponse.self, from: data)
        return decoded.tracks.map { $0.toTrack() }
    }

    nonisolated func fetchNewReleases(limit: Int = 12) async throws -> [Track] {
        guard let req = await authorizedRequest(
            path: "/explore/new",
            queryItems: [URLQueryItem(name: "limit", value: String(limit))]
        ) else {
            throw MaiError.missingConfiguration("Invalid YouTube Music Bridge URL.")
        }
        let (data, response) = try await session.data(for: req)
        try validate(response)
        let decoded = try JSONDecoder().decode(YTMTrackListResponse.self, from: data)
        return decoded.tracks.map { $0.toTrack() }
    }

    nonisolated func searchPlaylists(_ query: String, limit: Int) async throws -> [Track] {
        try await searchTracks(query: "mai:playlist:" + query, limit: limit)
    }

    nonisolated func fetchAlbum(_ query: String) async throws -> [Track] { try await lookUp("/album", query) }
    nonisolated func fetchTopSongs(by artist: String) async throws -> [Track] { try await lookUp("/artist", artist) }
    nonisolated func fetchTopic(_ topic: String) async throws -> [Track] {
        try await lookUp("/topic", topic, [URLQueryItem(name: "limit", value: "60")])
    }

    nonisolated func fetchLatest(by artist: String, _ kind: Release) async throws -> [Track] {
        try await lookUp("/artist", artist, [URLQueryItem(name: "new", value: kind.rawValue)])
    }

    nonisolated func fetchCredits(for track: Track) async throws -> SongCredits? {
        let details = [URLQueryItem(name: "title", value: track.title), URLQueryItem(name: "artist", value: track.leadArtist)]
        guard track.provider == .youtubeMusic, let req = await authorizedRequest(path: "/about/\(track.id)", queryItems: details) else { return nil }
        let (data, response) = try await session.data(for: req)
        if (response as? HTTPURLResponse)?.statusCode == 404 { return nil }
        try validate(response)
        return try JSONDecoder().decode(SongCredits.self, from: data)
    }

    private nonisolated func lookUp(_ path: String, _ query: String, _ details: [URLQueryItem] = []) async throws -> [Track] {
        guard let req = await authorizedRequest(path: path, queryItems: [URLQueryItem(name: "q", value: query)] + details) else {
            throw MaiError.missingConfiguration("Invalid YouTube Music Bridge URL.")
        }
        let (data, response) = try await session.data(for: req)
        // An older bridge doesn't know the way.
        if (response as? HTTPURLResponse)?.statusCode == 404 { return [] }
        try validate(response)
        return try JSONDecoder().decode(YTMTrackListResponse.self, from: data).tracks.map { $0.toTrack() }
    }

    func playSet(tracks: [Track]) throws {
        guard let first = tracks.first else { return }
        let items = try tracks.map(makeQueuedItem)
        try Task.checkCancellation()
        preloadedTracks = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        queuedTrackIDs = Array(tracks.dropFirst().map(\.id))
        currentTrack = first
        audioDirector.playStreamQueue(items)
        warmNext()
    }

    func enqueue(track: Track) throws {
        let item = try makeQueuedItem(for: track)
        try Task.checkCancellation()
        preloadedTracks[track.id] = track
        queuedTrackIDs.append(track.id)
        audioDirector.enqueueStreamItem(item)
        warmNext()
    }

    func lineUp(_ tracks: [Track]) throws -> Bool {
        let items = try tracks.map(makeQueuedItem)
        try Task.checkCancellation()
        preloadedTracks = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if let currentTrack { preloadedTracks[currentTrack.id] = currentTrack }
        queuedTrackIDs = tracks.map(\.id)
        audioDirector.replaceUpcomingStreamItems(items)
        warmNext()
        return true
    }

    func reconcileAutoAdvance(toTrackID id: String) -> Track? {
        guard let matched = preloadedTracks[id], let index = queuedTrackIDs.firstIndex(of: id) else {
            return nil
        }
        let consumed = [currentTrack?.id].compactMap { $0 } + queuedTrackIDs.prefix(index)
        currentTrack = matched
        queuedTrackIDs.removeFirst(index + 1)
        for previous in consumed where previous != id && !queuedTrackIDs.contains(previous) {
            preloadedTracks.removeValue(forKey: previous)
        }
        warmNext()
        return matched
    }

    func advance(to track: Track) -> Bool {
        guard !Task.isCancelled, queuedTrackIDs.first == track.id,
              audioDirector.advanceToQueuedItemIfMatching(trackID: track.id) else { return false }
        return reconcileAutoAdvance(toTrackID: track.id) != nil
    }

    func takeOut(_ track: Track) {
        queuedTrackIDs.removeAll { $0 == track.id }
        if currentTrack?.id != track.id { preloadedTracks.removeValue(forKey: track.id) }
        audioDirector.removeQueuedItem(trackID: track.id)
        warmNext()
    }

    func pause() throws {
        try Task.checkCancellation()
        audioDirector.pauseStream()
    }

    func resume() throws {
        try Task.checkCancellation()
        audioDirector.resumeStream()
    }

    func stop() {
        currentTrack = nil
        preloadedTracks.removeAll()
        queuedTrackIDs.removeAll()
        warmNext()
        audioDirector.stopAllLocalPlayback()
    }

    func seek(to seconds: Double) {
        audioDirector.seekStream(to: seconds)
    }

    nonisolated func setLiked(_ liked: Bool, track: Track) async throws -> LikeResult {
        guard var req = await authorizedRequest(path: "/like/\(track.id)") else {
            throw MaiError.missingConfiguration("Invalid YouTube Music Bridge URL.")
        }
        req.httpMethod = liked ? "POST" : "DELETE"
        let (data, response) = try await session.data(for: req)
        try validate(response)
        let result = try JSONDecoder().decode(YTMLikeResponse.self, from: data)
        // A bridge from before hearts could be removed only sends `liked`.
        return (result.saved ?? result.liked) ? .saved : .deviceOnly
    }

    /// Nil when the bridge can't be reached.
    nonisolated func hasAccount() async -> Bool? {
        guard let req = await authorizedRequest(path: "/health"),
              let (data, _) = try? await session.data(for: req) else { return nil }
        return try? JSONDecoder().decode(YTMHealthResponse.self, from: data).authenticated
    }

    func currentPlayback() async throws -> PlaybackSnapshot {
        let isPlaying = audioDirector.isLocalPlaying
        let elapsed = audioDirector.streamCurrentTime
        let length = audioDirector.streamDuration
        return PlaybackSnapshot(
            currentTrack: currentTrack,
            isPlaying: isPlaying,
            elapsedSeconds: elapsed,
            durationSeconds: length > 0 ? length : currentTrack?.durationSeconds ?? 0
        )
    }

    // MARK: - Helpers

    private func warmNext() {
        let next = queuedTrackIDs.first
        guard next != prefetchID else { return }
        prefetchTask?.cancel()
        prefetchTask = nil
        prefetchID = next
        guard let next, var req = authorizedRequest(path: "/prefetch/\(next)") else { return }
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        prefetchTask = Task { [session] in
            guard !Task.isCancelled else { return }
            _ = try? await session.data(for: req)
        }
    }

    private func makeQueuedItem(for track: Track) throws -> QueuedStreamItem {
        guard let url = endpoint(path: "/stream/\(track.id)") else {
            throw MaiError.providerUnavailable("Unable to build YouTube Music stream URL.")
        }
        let token = tokenProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        let headers = token.isEmpty ? [:] : ["X-Mai-Token": token]
        return QueuedStreamItem(trackID: track.id, url: url, headers: headers)
    }

    private func endpoint(path: String, queryItems: [URLQueryItem] = []) -> URL? {
        guard let raw = BridgeLink.validAddress(baseURLProvider())?.absoluteString else { return nil }
        let base = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
        guard var comps = URLComponents(string: "\(base)\(path)") else { return nil }
        if !queryItems.isEmpty {
            comps.queryItems = queryItems
        }
        return comps.url
    }

    // Resolve destination and credentials in one MainActor turn. A settings
    // change between two awaits must never send a token to the previous host.
    private func authorizedRequest(path: String, queryItems: [URLQueryItem] = []) -> URLRequest? {
        guard let url = endpoint(path: path, queryItems: queryItems) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        let token = tokenProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty {
            req.setValue(token, forHTTPHeaderField: "X-Mai-Token")
        }
        return req
    }

    private nonisolated func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw MaiError.providerUnavailable("YouTube Music bridge isn't reachable.")
        }
        if http.statusCode == 401 {
            throw MaiError.missingConfiguration("Check the bridge token in Profile, under Music.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw MaiError.providerUnavailable("YouTube Music bridge isn't reachable. Start `bridge/server.py` on your Mac.")
        }
    }
}

private struct YTMTrackDTO: Decodable {
    let id: String
    let title: String
    let artist: String
    let album: String?
    let durationSeconds: Double?
    let artworkURL: String?
    let releaseYear: Int?
    let exactListCount: Int?
    let isExplicit: Bool?

    enum CodingKeys: String, CodingKey {
        case id, title, artist, album
        case durationSeconds = "duration_seconds"
        case artworkURL = "artwork_url"
        case releaseYear = "release_year"
        case exactListCount = "playlist_exact_count"
        case isExplicit = "explicit"
    }

    func toTrack() -> Track {
        Track(
            id: id,
            uri: "ytm:track:\(id)",
            title: title,
            artist: artist,
            album: album,
            durationSeconds: durationSeconds,
            provider: .youtubeMusic,
            artworkURL: artworkURL.flatMap(URL.init(string:)),
            releaseYear: releaseYear,
            isExplicit: isExplicit
        )
    }
}

private struct YTMLikeResponse: Decodable {
    let liked: Bool
    let saved: Bool?
}

private struct YTMHealthResponse: Decodable {
    let authenticated: Bool
}

private struct YTMTasteResponse: Decodable {
    let recent: [YTMTrackDTO]
    let liked: [YTMTrackDTO]
}

private struct YTMTrackListResponse: Decodable {
    let tracks: [YTMTrackDTO]

    var exactCounts: [String: Int] {
        var counts = [String: Int]()
        for track in tracks {
            if let count = track.exactListCount, (1...2).contains(count) {
                counts[track.id] = max(counts[track.id] ?? 0, count)
            }
        }
        return counts
    }
}
