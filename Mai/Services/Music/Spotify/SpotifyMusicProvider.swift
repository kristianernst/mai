import Foundation
import Synchronization

/// Official Spotify Web API MusicProvider (atomic set playback, 429 backoff, PKCE auto-refresh).
final class SpotifyMusicProvider: MusicProvider, @unchecked Sendable {
    private let auth: SpotifyAuthManager
    private let clientIDProvider: @Sendable () async -> String
    private let chosenDevice: @Sendable () async -> String
    /// Brings a sleeping Spotify back with a song.
    private let wake: @Sendable (_ uri: String) async -> SpotifyVisit.Outcome
    /// When it was last seen playing. A sleeping app can't be.
    private let lastHeard = Mutex(Date.distantPast)
    /// What Spotify has waiting. It can't give a song back, so it doesn't get one before its time.
    private let linedUp = Mutex(Set<String>())
    private let session: URLSession

    init(
        auth: SpotifyAuthManager,
        clientIDProvider: @escaping @Sendable () async -> String,
        chosenDevice: @escaping @Sendable () async -> String = { "" },
        wake: @escaping @Sendable (_ uri: String) async -> SpotifyVisit.Outcome = { _ in .notNow },
        session: URLSession = .maiMedia
    ) {
        self.auth = auth
        self.clientIDProvider = clientIDProvider
        self.chosenDevice = chosenDevice
        self.wake = wake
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

    func fetchTopSongs(by artist: String) async throws -> [Track] {
        try await searchTracks(query: "artist:\"\(artist)\"", limit: 10)
    }

    func fetchAlbum(_ query: String) async throws -> [Track] {
        let found = try await request(path: "/v1/search", queryItems: [
            URLQueryItem(name: "type", value: "album"), URLQueryItem(name: "limit", value: "1"), URLQueryItem(name: "q", value: query)
        ])
        guard let album = try JSONDecoder().decode(SpotifyAlbumSearchResponse.self, from: found).albums.items.first else { return [] }
        return try await songs(on: album)
    }

    func fetchLatest(by artist: String, _ kind: Release) async throws -> [Track] {
        let found = try await request(path: "/v1/search", queryItems: [
            URLQueryItem(name: "type", value: "artist"), URLQueryItem(name: "limit", value: "1"), URLQueryItem(name: "q", value: artist)
        ])
        guard let id = try JSONDecoder().decode(SpotifyArtistSearchResponse.self, from: found).artists.items.first?.id else { return [] }
        let groups = switch kind { case .any: "single,album"; case .song: "single"; case .album: "album" }
        let releases = try await request(path: "/v1/artists/\(id)/albums", queryItems: [
            URLQueryItem(name: "include_groups", value: groups), URLQueryItem(name: "limit", value: "10")
        ])
        let newest = try JSONDecoder().decode(SpotifyAlbumSearchResponse.Paging.self, from: releases).items
            .max { ($0.details.releaseDate ?? "") < ($1.details.releaseDate ?? "") }
        return if let newest { try await songs(on: newest) } else { [] }
    }

    private func songs(on album: SpotifyAlbumSearchResponse.Album) async throws -> [Track] {
        let songs = try await request(path: "/v1/albums/\(album.id)/tracks", queryItems: [URLQueryItem(name: "limit", value: "50")])
        return try JSONDecoder().decode(SpotifyAlbumTracksResponse.self, from: songs).items.map { song in
            var song = song
            song.album = album.details
            return song.toTrack()
        }
    }

    /// Sends the entire curated arc atomically in one Spotify Connect command.
    func playSet(tracks: [Track]) async throws {
        guard let first = tracks.first else { return }
        let known = try await devices()
        if let device = await reachable(in: known), try await play(tracks, on: device) { return }
        switch await wake(first.uri) {
        case .back: break
        case .notInstalled:
            if let other = known.first(where: { !$0.isPhone }), try await play(tracks, on: other) { return }
            throw SpotifyProblem.asleep
        case .notNow: throw SpotifyProblem.asleep
        }
        // Spotify needs a moment to report back after waking up.
        let limit = Date.now + 10
        while .now < limit {
            if let phone = try await devices().first(where: \.isPhone) {
                // It has begun the first song already. The others join without starting it over.
                let now = try? await currentPlayback()
                let place = now?.isPlaying == true && now?.currentTrack?.title == first.title ? now?.elapsedSeconds : nil
                if try await play(tracks, on: phone, from: place) { return }
            }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw SpotifyProblem.asleep
    }

    func playSet(tracks: [Track], from seconds: Double) async throws {
        guard seconds > 0, let device = await reachable(in: try await devices()), try await play(tracks, on: device, from: seconds) else { return try await playSet(tracks: tracks) }
    }

    func isLinedUp(_ track: Track) async -> Bool { linedUp.withLock { $0.contains(track.id) } }

    /// False when the phone took the order and stayed silent. iOS had it asleep.
    private func play(_ tracks: [Track], on device: SpotifyAccount.Device, from place: Double? = nil) async throws -> Bool {
        var order: [String: Any] = ["uris": tracks.map(\.uri)]
        if let place { order["position_ms"] = Int(place * 1000) }
        do {
            _ = try await request(path: "/v1/me/player/play", queryItems: [URLQueryItem(name: "device_id", value: device.id)], method: "PUT",
                                  body: try JSONSerialization.data(withJSONObject: order))
        } catch MaiError.playerAsleep { return false }
        linedUp.withLock { $0 = Set(tracks.map(\.id)) }
        return if device.isPhone { await isHeard() } else { true }
    }

    private func isHeard() async -> Bool {
        if lastHeard.withLock({ $0.timeIntervalSinceNow > -20 }) { return true }
        for wait in [250, 450, 700, 1000] {
            try? await Task.sleep(for: .milliseconds(wait))
            if Task.isCancelled { return true }
            if (try? await currentPlayback())?.isPlaying == true { return true }
        }
        return false
    }

    func enqueue(track: Track) async throws {
        _ = try await request(
            path: "/v1/me/player/queue",
            queryItems: [URLQueryItem(name: "uri", value: track.uri)],
            method: "POST"
        )
        linedUp.withLock { _ = $0.insert(track.id) }
    }

    func pause() async throws {
        lastHeard.withLock { $0 = .distantPast }
        _ = try await request(path: "/v1/me/player/pause", method: "PUT")
    }

    func resume() async throws {
        _ = try await request(path: "/v1/me/player/play", method: "PUT")
        guard await isHeard() else { throw SpotifyProblem.asleep }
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

    func repeatSong(_ isOn: Bool) async throws -> Bool {
        _ = try await request(path: "/v1/me/player/repeat", queryItems: [URLQueryItem(name: "state", value: isOn ? "track" : "off")], method: "PUT")
        return true
    }

    /// Spotify refuses writes to `/me/tracks` from apps like this one since March 2026.
    func setLiked(_ liked: Bool, track: Track) async throws -> LikeResult {
        _ = try await request(
            path: "/v1/me/library",
            queryItems: [URLQueryItem(name: "uris", value: track.uri)],
            method: liked ? "PUT" : "DELETE"
        )
        return .saved
    }

    func currentPlayback() async throws -> PlaybackSnapshot {
        let data = try await request(path: "/v1/me/player")
        guard !data.isEmpty else { return .empty }
        let decoded = try JSONDecoder().decode(SpotifyPlayerState.self, from: data)
        let track = decoded.item?.toTrack()
        lastHeard.withLock { $0 = decoded.isPlaying ? .now : .distantPast }
        return PlaybackSnapshot(
            currentTrack: track,
            isPlaying: decoded.isPlaying,
            elapsedSeconds: Double(decoded.progressMs ?? 0) / 1000.0,
            durationSeconds: track?.durationSeconds ?? 0
        )
    }

    // MARK: - Helpers

    func profile() async throws -> SpotifyAccount.Profile {
        struct Reply: Decodable {
            let display_name: String?
            let images: [SpotifyImageDTO]?
        }
        let reply = try JSONDecoder().decode(Reply.self, from: try await request(path: "/v1/me"))
        let picture = reply.images?.max { ($0.width ?? 0) < ($1.width ?? 0) }?.url
        return .init(name: reply.display_name.flatMap { $0.isEmpty ? nil : $0 } ?? "Spotify", picture: picture.flatMap(URL.init(string:)))
    }

    func devices() async throws -> [SpotifyAccount.Device] {
        try JSONDecoder().decode(SpotifyDevicesResponse.self, from: try await request(path: "/v1/me/player/devices")).devices
            .compactMap { device in
                // Some speakers can be seen but not controlled.
                guard let id = device.id, !(device.isRestricted ?? false) else { return nil }
                return .init(id: id, name: device.name ?? "Speaker", kind: device.type ?? "", isActive: device.isActive)
            }
    }

    func move(to deviceID: String) async throws {
        _ = try await request(path: "/v1/me/player", method: "PUT", body: try JSONSerialization.data(withJSONObject: ["device_ids": [deviceID]]))
    }

    /// The listener's own choice, then whatever is playing, then this phone. Never
    /// a computer at home that happens to be on.
    private func reachable(in devices: [SpotifyAccount.Device]) async -> SpotifyAccount.Device? {
        let chosen = await chosenDevice()
        return devices.first { $0.id == chosen } ?? devices.first(where: \.isActive) ?? devices.first(where: \.isPhone)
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
            throw SpotifyProblem.signedOut
        }
        // A used-up quota won't clear while anyone waits.
        if http.statusCode == 429, !retriedRateLimit, !String(decoding: data, as: UTF8.self).contains("QUOTA_EXCEEDED") {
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
                throw SpotifyProblem.asleep
            }
        }
        guard (200..<300).contains(http.statusCode) else { throw SpotifyProblem(status: http.statusCode, body: data) }
        return data
    }
}

private struct SpotifyTrackDTO: Decodable {
    let id: String
    let uri: String
    let name: String
    let durationMs: Int?
    let artists: [SpotifyArtistDTO]
    var album: SpotifyAlbumDTO?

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
private struct SpotifyAlbumSearchResponse: Decodable {
    struct Paging: Decodable { let items: [Album] }
    struct Album: Decodable {
        let id: String
        let details: SpotifyAlbumDTO

        private enum CodingKeys: String, CodingKey { case id }
        init(from decoder: any Decoder) throws {
            id = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .id)
            details = try SpotifyAlbumDTO(from: decoder)
        }
    }
    let albums: Paging
}
private struct SpotifyArtistSearchResponse: Decodable {
    struct Paging: Decodable { let items: [Artist] }
    struct Artist: Decodable { let id: String }
    let artists: Paging
}
private struct SpotifyAlbumTracksResponse: Decodable { let items: [SpotifyTrackDTO] }
private struct SpotifyTrackPaging: Decodable { let items: [SpotifyTrackDTO] }
private struct SpotifyDevicesResponse: Decodable { let devices: [SpotifyDeviceDTO] }
private struct SpotifyDeviceDTO: Decodable {
    let id: String?
    let isActive: Bool
    let name: String?
    let type: String?
    let isRestricted: Bool?
    enum CodingKeys: String, CodingKey {
        case id, name, type
        case isActive = "is_active"
        case isRestricted = "is_restricted"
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
