import Foundation

/// Official Spotify Web API MusicProvider (atomic set playback, 429 backoff, PKCE auto-refresh).
final class SpotifyMusicProvider: MusicProvider, @unchecked Sendable {
    private let auth: SpotifyAuthManager
    private let clientIDProvider: @Sendable () async -> String
    private let session: URLSession

    init(
        auth: SpotifyAuthManager,
        clientIDProvider: @escaping @Sendable () async -> String,
        session: URLSession = .shared
    ) {
        self.auth = auth
        self.clientIDProvider = clientIDProvider
        self.session = session
    }

    var isConnected: Bool {
        get async { await auth.isConnected }
    }

    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) {
        async let recentData = request(
            path: "/v1/me/player/recently-played",
            queryItems: [URLQueryItem(name: "limit", value: "15")]
        )
        async let likedData = request(
            path: "/v1/me/tracks",
            queryItems: [URLQueryItem(name: "limit", value: "20")]
        )

        let recentDecoded = try? JSONDecoder().decode(SpotifyRecentlyPlayedResponse.self, from: try await recentData)
        let likedDecoded = try? JSONDecoder().decode(SpotifySavedTracksResponse.self, from: try await likedData)

        let recent = (recentDecoded?.items ?? []).map { $0.track.toTrack() }
        let liked = (likedDecoded?.items ?? []).map { $0.track.toTrack() }
        return (recent, liked)
    }

    func searchTracks(query: String, limit: Int = 6) async throws -> [Track] {
        let clamped = max(1, min(10, limit))
        let data = try await request(
            path: "/v1/search",
            queryItems: [
                URLQueryItem(name: "type", value: "track"),
                URLQueryItem(name: "limit", value: String(clamped)),
                URLQueryItem(name: "q", value: query)
            ]
        )
        let decoded = try JSONDecoder().decode(SpotifySearchResponse.self, from: data)
        return decoded.tracks.items.map { $0.toTrack() }
    }

    func fetchRelated(to track: Track, limit: Int = 5) async throws -> [Track] {
        let primaryArtist = track.artist.split(separator: ",").first.map(String.init) ?? track.artist
        let query = primaryArtist.isEmpty ? track.title : "artist:\(primaryArtist)"
        let results = try await searchTracks(query: query, limit: limit + 2)
        return results.filter { $0.id != track.id }.prefix(limit).map { $0 }
    }

    func fetchNewReleases(limit: Int = 10) async throws -> [Track] {
        let clamped = max(1, min(10, limit))
        let currentYear = Calendar.current.component(.year, from: Date())
        do {
            return try await searchTracks(query: "year:\(currentYear - 1)-\(currentYear)", limit: clamped)
        } catch {
            return []
        }
    }

    /// Sends the entire curated arc atomically in one Spotify Connect command.
    func playSet(tracks: [Track]) async throws {
        guard !tracks.isEmpty else { return }
        let deviceID = try await preferredDeviceID()
        let queryItems = deviceID.map { [URLQueryItem(name: "device_id", value: $0)] } ?? []
        let payload = try JSONSerialization.data(withJSONObject: ["uris": tracks.map(\.uri)])
        _ = try await request(path: "/v1/me/player/play", queryItems: queryItems, method: "PUT", body: payload)
    }

    func enqueue(track: Track) async throws {
        _ = try await request(
            path: "/v1/me/player/queue",
            queryItems: [URLQueryItem(name: "uri", value: track.uri)],
            method: "POST"
        )
    }

    func pause() async throws {
        _ = try await request(path: "/v1/me/player/pause", method: "PUT")
    }

    func resume() async throws {
        _ = try await request(path: "/v1/me/player/play", method: "PUT")
    }

    func stop() async {
        try? await pause()
    }

    func seek(to seconds: Double) async throws {
        let ms = max(0, Int((seconds * 1000).rounded()))
        _ = try await request(
            path: "/v1/me/player/seek",
            queryItems: [URLQueryItem(name: "position_ms", value: String(ms))],
            method: "PUT"
        )
    }

    func like(track: Track) async throws {
        _ = try await request(
            path: "/v1/me/tracks",
            queryItems: [URLQueryItem(name: "ids", value: track.id)],
            method: "PUT"
        )
    }

    func currentPlayback() async throws -> PlaybackSnapshot {
        let data = try await request(path: "/v1/me/player")
        guard !data.isEmpty else { return .empty }
        let decoded = try JSONDecoder().decode(SpotifyPlayerState.self, from: data)
        let track = decoded.item?.toTrack()
        return PlaybackSnapshot(
            currentTrack: track,
            isPlaying: decoded.isPlaying,
            elapsedSeconds: Double(decoded.progressMs ?? 0) / 1000.0,
            durationSeconds: track?.durationSeconds ?? 0
        )
    }

    // MARK: - Helpers

    private func preferredDeviceID() async throws -> String? {
        let data = try await request(path: "/v1/me/player/devices")
        let decoded = try JSONDecoder().decode(SpotifyDevicesResponse.self, from: data)
        if let active = decoded.devices.first(where: \.isActive) {
            return active.id
        }
        guard let first = decoded.devices.first else {
            throw MaiError.noActiveSpotifyDevice
        }
        return first.id
    }

    private func request(
        path: String,
        queryItems: [URLQueryItem] = [],
        method: String = "GET",
        body: Data? = nil,
        retriedAuth: Bool = false,
        retriedRateLimit: Bool = false
    ) async throws -> Data {
        let clientID = await clientIDProvider()
        let token = try await auth.validAccessToken(clientID: clientID, forceRefresh: retriedAuth)

        var comps = URLComponents(string: "https://api.spotify.com\(path)")
        if !queryItems.isEmpty {
            comps?.queryItems = queryItems
        }
        guard let url = comps?.url else {
            throw MaiError.networkFailure("Invalid Spotify endpoint.")
        }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 12
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw MaiError.networkFailure("No HTTP response from Spotify.")
        }
        if http.statusCode == 204 { return Data() }
        if http.statusCode == 401 {
            if !retriedAuth {
                return try await request(
                    path: path,
                    queryItems: queryItems,
                    method: method,
                    body: body,
                    retriedAuth: true,
                    retriedRateLimit: retriedRateLimit
                )
            }
            throw MaiError.notAuthenticated(.spotify)
        }
        if http.statusCode == 429 && !retriedRateLimit {
            let wait = min(15, max(0.05, http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 2))
            try await Task.sleep(for: .seconds(wait))
            return try await request(
                path: path,
                queryItems: queryItems,
                method: method,
                body: body,
                retriedAuth: retriedAuth,
                retriedRateLimit: true
            )
        }
        if http.statusCode == 404 {
            let text = String(data: data, encoding: .utf8) ?? ""
            if text.localizedCaseInsensitiveContains("NO_ACTIVE_DEVICE") || path.contains("/me/player") {
                throw MaiError.noActiveSpotifyDevice
            }
            throw MaiError.networkFailure("Spotify resource not found.")
        }
        guard (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw MaiError.networkFailure("Spotify error: \(text)")
        }
        return data
    }
}

private struct SpotifyTrackDTO: Decodable {
    let id: String
    let uri: String
    let name: String
    let durationMs: Int?
    let artists: [SpotifyArtistDTO]
    let album: SpotifyAlbumDTO?

    enum CodingKeys: String, CodingKey {
        case id, uri, name, artists, album
        case durationMs = "duration_ms"
    }

    func toTrack() -> Track {
        let bestImage = album?.images?
            .sorted { ($0.width ?? 0) > ($1.width ?? 0) }
            .first?
            .url
            .flatMap(URL.init(string:))

        return Track(
            id: id,
            uri: uri,
            title: name,
            artist: artists.map(\.name).joined(separator: ", "),
            album: album?.name,
            durationSeconds: durationMs.map { Double($0) / 1000.0 },
            provider: .spotify,
            artworkURL: bestImage,
            releaseYear: album?.parsedReleaseYear
        )
    }
}

private struct SpotifyArtistDTO: Decodable { let name: String }
private struct SpotifyImageDTO: Decodable { let url: String?; let width: Int? }
private struct SpotifyAlbumDTO: Decodable {
    let name: String
    let images: [SpotifyImageDTO]?
    let releaseDate: String?

    enum CodingKeys: String, CodingKey {
        case name, images
        case releaseDate = "release_date"
    }

    var parsedReleaseYear: Int? {
        guard let releaseDate, releaseDate.count >= 4 else { return nil }
        return Int(releaseDate.prefix(4))
    }
}
private struct SpotifyRecentlyPlayedResponse: Decodable { let items: [SpotifyPlayHistoryItem] }
private struct SpotifyPlayHistoryItem: Decodable { let track: SpotifyTrackDTO }
private struct SpotifySavedTracksResponse: Decodable { let items: [SpotifySavedItem] }
private struct SpotifySavedItem: Decodable { let track: SpotifyTrackDTO }
private struct SpotifySearchResponse: Decodable { let tracks: SpotifyTrackPaging }
private struct SpotifyTrackPaging: Decodable { let items: [SpotifyTrackDTO] }
private struct SpotifyDevicesResponse: Decodable { let devices: [SpotifyDeviceDTO] }
private struct SpotifyDeviceDTO: Decodable {
    let id: String
    let isActive: Bool
    enum CodingKeys: String, CodingKey {
        case id
        case isActive = "is_active"
    }
}
private struct SpotifyPlayerState: Decodable {
    let isPlaying: Bool
    let progressMs: Int?
    let item: SpotifyTrackDTO?

    enum CodingKeys: String, CodingKey {
        case item
        case isPlaying = "is_playing"
        case progressMs = "progress_ms"
    }
}
