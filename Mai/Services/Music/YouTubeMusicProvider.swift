import Foundation

/// YouTube Music provider talking to the local Python bridge (`bridge/server.py`),
/// pre-loading entire sets into `AudioDirector`'s gapless `AVQueuePlayer` for background playback.
actor YouTubeMusicProvider: MusicProvider {
    private let baseURLProvider: @Sendable () async -> String
    private let tokenProvider: @Sendable () async -> String
    private let audioDirector: AudioDirector
    private let session: URLSession

    private var currentTrack: Track?
    private var preloadedTracks: [String: Track] = [:]
    private var queuedTrackIDs: [String] = []

    init(
        baseURLProvider: @escaping @Sendable () async -> String,
        tokenProvider: @escaping @Sendable () async -> String,
        audioDirector: AudioDirector,
        session: URLSession = .shared
    ) {
        self.baseURLProvider = baseURLProvider
        self.tokenProvider = tokenProvider
        self.audioDirector = audioDirector
        self.session = session
    }

    var isConnected: Bool {
        get async {
            guard let url = await endpoint(path: "/health") else { return false }
            var req = await authorizedRequest(url: url)
            req.timeoutInterval = 2.5
            guard let (_, response) = try? await session.data(for: req),
                  let http = response as? HTTPURLResponse else {
                return false
            }
            return http.statusCode == 200
        }
    }

    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) {
        guard let url = await endpoint(path: "/taste") else {
            throw MaiError.missingConfiguration("Set your YouTube Music Bridge URL in Settings.")
        }
        let req = await authorizedRequest(url: url)
        let (data, response) = try await session.data(for: req)
        try validate(response)
        let decoded = try JSONDecoder().decode(YTMTasteResponse.self, from: data)
        return (
            recent: decoded.recent.map { $0.toTrack() },
            liked: decoded.liked.map { $0.toTrack() }
        )
    }

    func searchTracks(query: String, limit: Int = 6) async throws -> [Track] {
        guard let url = await endpoint(
            path: "/search",
            queryItems: [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "limit", value: String(limit))
            ]
        ) else {
            throw MaiError.missingConfiguration("Invalid YouTube Music Bridge URL.")
        }
        let req = await authorizedRequest(url: url)
        let (data, response) = try await session.data(for: req)
        try validate(response)
        let decoded = try JSONDecoder().decode(YTMTrackListResponse.self, from: data)
        return decoded.tracks.map { $0.toTrack() }
    }

    func fetchRelated(to track: Track, limit: Int = 6) async throws -> [Track] {
        guard let url = await endpoint(
            path: "/related/\(track.id)",
            queryItems: [URLQueryItem(name: "limit", value: String(limit))]
        ) else {
            throw MaiError.missingConfiguration("Invalid YouTube Music Bridge URL.")
        }
        let req = await authorizedRequest(url: url)
        let (data, response) = try await session.data(for: req)
        try validate(response)
        let decoded = try JSONDecoder().decode(YTMTrackListResponse.self, from: data)
        return decoded.tracks.map { $0.toTrack() }
    }

    func fetchNewReleases(limit: Int = 12) async throws -> [Track] {
        guard let url = await endpoint(
            path: "/explore/new",
            queryItems: [URLQueryItem(name: "limit", value: String(limit))]
        ) else {
            throw MaiError.missingConfiguration("Invalid YouTube Music Bridge URL.")
        }
        let req = await authorizedRequest(url: url)
        let (data, response) = try await session.data(for: req)
        try validate(response)
        let decoded = try JSONDecoder().decode(YTMTrackListResponse.self, from: data)
        return decoded.tracks.map { $0.toTrack() }
    }

    func playSet(tracks: [Track]) async throws {
        guard let first = tracks.first else { return }
        let items = try await makeQueuedItems(for: tracks)
        preloadedTracks = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        queuedTrackIDs = Array(tracks.dropFirst().map(\.id))
        currentTrack = first
        await MainActor.run {
            audioDirector.playStreamQueue(items)
        }
        // Warm track #2 stream extraction on the bridge in the background for instant 0ms next-track skip
        if tracks.count > 1 {
            let nextTrackID = tracks[1].id
            Task { [weak self] in
                await self?.prefetchStream(trackID: nextTrackID)
            }
        }
    }

    func enqueue(track: Track) async throws {
        let item = try await makeQueuedItem(for: track)
        let shouldPrefetch = queuedTrackIDs.isEmpty || preloadedTracks.count <= 2
        preloadedTracks[track.id] = track
        queuedTrackIDs.append(track.id)
        await MainActor.run {
            audioDirector.enqueueStreamItem(item)
        }
        if shouldPrefetch {
            let trackID = track.id
            Task { [weak self] in
                await self?.prefetchStream(trackID: trackID)
            }
        }
    }

    /// Enqueues a refill set and warms the first newly queued track on the bridge for 0ms transitions.
    func enqueueRefillSet(_ tracks: [Track]) async throws {
        guard !tracks.isEmpty else { return }
        let items = try await makeQueuedItems(for: tracks)
        let wasEmpty = queuedTrackIDs.isEmpty
        for track in tracks {
            preloadedTracks[track.id] = track
            queuedTrackIDs.append(track.id)
        }
        await MainActor.run {
            for item in items {
                audioDirector.enqueueStreamItem(item)
            }
        }
        if wasEmpty || preloadedTracks.count <= tracks.count + 1, let firstID = tracks.first?.id {
            Task { [weak self] in
                await self?.prefetchStream(trackID: firstID)
            }
        }
    }

    /// Replaces only the upcoming items behind the currently playing track without interrupting audio.
    func replaceUpcomingQueue(with tracks: [Track]) async throws {
        let items = try await makeQueuedItems(for: tracks)
        var updated = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if let current = currentTrack {
            updated[current.id] = current
        }
        preloadedTracks = updated
        queuedTrackIDs = tracks.map(\.id)
        await MainActor.run {
            audioDirector.replaceUpcomingStreamItems(items)
        }
        if let firstID = tracks.first?.id {
            Task { [weak self] in
                await self?.prefetchStream(trackID: firstID)
            }
        }
    }

    /// Reconciles `currentTrack` when `AVQueuePlayer` auto-advances seamlessly in hardware.
    func reconcileAutoAdvance(toTrackID: String) -> Track? {
        guard let matched = preloadedTracks[toTrackID] else { return nil }
        let previousID = currentTrack?.id
        currentTrack = matched
        if let idx = queuedTrackIDs.firstIndex(of: toTrackID) {
            queuedTrackIDs.removeFirst(idx + 1)
        }
        if let previousID, previousID != toTrackID, !queuedTrackIDs.contains(previousID) {
            preloadedTracks.removeValue(forKey: previousID)
        }
        if let nextID = queuedTrackIDs.first {
            Task { [weak self] in
                await self?.prefetchStream(trackID: nextID)
            }
        }
        return matched
    }

    /// Attempts 0ms skip via already-buffered next item in `AVQueuePlayer`.
    func advanceInstantIfBuffered(track: Track) async -> Bool {
        let advanced = await MainActor.run {
            audioDirector.advanceToQueuedItemIfMatching(trackID: track.id)
        }
        if advanced {
            let previousID = currentTrack?.id
            currentTrack = track
            if let idx = queuedTrackIDs.firstIndex(of: track.id) {
                queuedTrackIDs.removeFirst(idx + 1)
            }
            if let previousID, previousID != track.id, !queuedTrackIDs.contains(previousID) {
                preloadedTracks.removeValue(forKey: previousID)
            }
            if let nextID = queuedTrackIDs.first {
                Task { [weak self] in
                    await self?.prefetchStream(trackID: nextID)
                }
            }
        }
        return advanced
    }

    func removeQueued(trackID: String) async {
        queuedTrackIDs.removeAll { $0 == trackID }
        if currentTrack?.id != trackID {
            preloadedTracks.removeValue(forKey: trackID)
        }
        await MainActor.run {
            audioDirector.removeQueuedItem(trackID: trackID)
        }
    }

    func pause() async throws {
        await MainActor.run { audioDirector.pauseStream() }
    }

    func resume() async throws {
        await MainActor.run { audioDirector.resumeStream() }
    }

    func stop() async {
        currentTrack = nil
        preloadedTracks.removeAll()
        queuedTrackIDs.removeAll()
        await MainActor.run { audioDirector.stopAllLocalPlayback() }
    }

    func seek(to seconds: Double) async throws {
        await MainActor.run { audioDirector.seekStream(to: seconds) }
    }

    func like(track: Track) async throws {
        guard let url = await endpoint(path: "/like/\(track.id)") else { return }
        var req = await authorizedRequest(url: url)
        req.httpMethod = "POST"
        _ = try? await session.data(for: req)
    }

    func currentPlayback() async throws -> PlaybackSnapshot {
        let (isPlaying, elapsed, streamDuration) = await MainActor.run {
            (audioDirector.isLocalPlaying, audioDirector.streamCurrentTime, audioDirector.streamDuration)
        }
        // Prefer YouTube Music catalog duration if AVPlayer's DASH/SBR M4A stream estimate drifts >15%
        let resolvedDuration: Double
        if let known = currentTrack?.durationSeconds, known > 5 {
            if streamDuration > 0 && abs(streamDuration - known) <= known * 0.15 {
                resolvedDuration = streamDuration
            } else {
                resolvedDuration = known
            }
        } else {
            resolvedDuration = streamDuration
        }
        return PlaybackSnapshot(
            currentTrack: currentTrack,
            isPlaying: isPlaying,
            elapsedSeconds: elapsed,
            durationSeconds: resolvedDuration
        )
    }

    // MARK: - Helpers

    private func prefetchStream(trackID: String) async {
        guard let url = await endpoint(path: "/prefetch/\(trackID)") else { return }
        var req = await authorizedRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        _ = try? await session.data(for: req)
    }

    private func makeQueuedItems(for tracks: [Track]) async throws -> [QueuedStreamItem] {
        var result: [QueuedStreamItem] = []
        for track in tracks {
            result.append(try await makeQueuedItem(for: track))
        }
        return result
    }

    private func makeQueuedItem(for track: Track) async throws -> QueuedStreamItem {
        guard let url = await endpoint(path: "/stream/\(track.id)") else {
            throw MaiError.providerUnavailable("Unable to build YouTube Music stream URL.")
        }
        let token = await tokenProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        let headers = token.isEmpty ? [:] : ["X-Mai-Token": token]
        return QueuedStreamItem(trackID: track.id, url: url, headers: headers)
    }

    private func endpoint(path: String, queryItems: [URLQueryItem] = []) async -> URL? {
        let raw = await baseURLProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        let base = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
        guard var comps = URLComponents(string: "\(base)\(path)") else { return nil }
        if !queryItems.isEmpty {
            comps.queryItems = queryItems
        }
        return comps.url
    }

    private func authorizedRequest(url: URL) async -> URLRequest {
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        let token = await tokenProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty {
            req.setValue(token, forHTTPHeaderField: "X-Mai-Token")
        }
        return req
    }

    private func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw MaiError.providerUnavailable("YouTube Music bridge isn't reachable.")
        }
        if http.statusCode == 401 {
            throw MaiError.missingConfiguration("Check your YouTube Music Bridge Token in Settings.")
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

    enum CodingKeys: String, CodingKey {
        case id, title, artist, album
        case durationSeconds = "duration_seconds"
        case artworkURL = "artwork_url"
        case releaseYear = "release_year"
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
            releaseYear: releaseYear
        )
    }
}

private struct YTMTasteResponse: Decodable {
    let recent: [YTMTrackDTO]
    let liked: [YTMTrackDTO]
}

private struct YTMTrackListResponse: Decodable {
    let tracks: [YTMTrackDTO]
}
