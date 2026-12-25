import Foundation
import XCTest
@testable import Mai

final class MusicProviderTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.handler = nil
        super.tearDown()
    }

    // MARK: - Connecting Spotify

    @MainActor
    private func makeAccount(signedIn: Bool = true) -> (SpotifyAccount, SpotifyMusicProvider, AppSettings, InMemorySecretStore) {
        let secrets = InMemorySecretStore()
        if signedIn {
            secrets.save("access", for: "spotify_access_token")
            secrets.save("refresh", for: "spotify_refresh_token")
            secrets.save(String(Date().timeIntervalSince1970 + 3600), for: "spotify_token_expiry")
        }
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.spotify.\(UUID().uuidString)")!, useKeychain: false)
        settings.spotifyClientID = "0123456789abcdef0123456789abcdef"
        let session = MockURLProtocol.makeSession()
        let auth = SpotifyAuthManager(session: session, secrets: secrets)
        let api = SpotifyMusicProvider(auth: auth, clientIDProvider: { "id" }, chosenDevice: { await settings.spotifyDeviceID }, session: session)
        return (SpotifyAccount(auth: auth, api: api, settings: settings), api, settings, secrets)
    }

    private static func reply(_ request: URLRequest, _ status: Int, _ json: String) -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
    }

    @MainActor
    func testConnectedAccountShowsWhoAndWhereAndRemembersTheChosenSpeaker() async throws {
        nonisolated(unsafe) var played: [String] = []
        MockURLProtocol.handler = { request in
            switch request.url!.path {
            case "/v1/me": Self.reply(request, 200, #"{"display_name":"Robin","images":[{"url":"https://i.scdn.co/small","width":64},{"url":"https://i.scdn.co/large","width":300}]}"#)
            case "/v1/me/player/devices":
                Self.reply(request, 200, #"{"devices":[{"id":"tv","name":"TV","type":"TV","is_active":true,"is_restricted":true},{"id":"desk","name":"Desk","type":"Computer","is_active":true},{"id":null,"name":"Ghost","type":"Speaker","is_active":false},{"id":"phone","name":"Duo","type":"Smartphone","is_active":false}]}"#)
            case "/v1/me/player/play":
                { played.append(request.url!.query ?? ""); return Self.reply(request, 204, "") }()
            case "/v1/me/player": Self.reply(request, 200, #"{"is_playing":true}"#)
            default: Self.reply(request, 204, "")
            }
        }
        let (account, api, settings, _) = makeAccount()
        await account.refresh()
        XCTAssertEqual(account.profile, .init(name: "Robin", picture: URL(string: "https://i.scdn.co/large")))
        XCTAssertEqual(account.devices.map(\.id), ["desk", "phone"], "Only devices that can be controlled")
        XCTAssertNil(account.problem)
        try await api.playSet(tracks: [.fixture(id: "a", title: "Song", artist: "Someone")])
        await account.play(on: account.devices[1])
        XCTAssertEqual(settings.spotifyDeviceID, "phone")
        try await api.playSet(tracks: [.fixture(id: "a", title: "Song", artist: "Someone")])
        XCTAssertEqual(played, ["device_id=desk", "device_id=phone"])
    }

    @MainActor
    func testSpotifyTroubleIsExplainedInPlainWords() async {
        for (status, body, expected) in [
            (403, #"{"error":{"status":403,"message":"Player command failed: Premium required","reason":"PREMIUM_REQUIRED"}}"#, SpotifyProblem.premiumNeeded),
            (403, "Check settings on developer.spotify.com/dashboard, the user may not be registered.", .notInvited),
            (429, #"{"error":{"status":429,"message":"Too many requests","reason":"QUOTA_EXCEEDED"}}"#, .limitReached),
            (500, "<html>oops</html>", .unexpected)
        ] {
            MockURLProtocol.handler = { Self.reply($0, status, body) }
            let (account, _, _, _) = makeAccount()
            await account.refresh()
            XCTAssertEqual(account.problem, expected)
            XCTAssertEqual(account.stage, .signedIn, "Trouble is no reason to sign anyone out")
            XCTAssertFalse(account.problem?.errorDescription?.contains("{") ?? true)
        }
        MockURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        let (offline, _, _, _) = makeAccount()
        await offline.refresh()
        XCTAssertEqual(offline.problem, .offline)
        XCTAssertEqual(offline.stage, .signedIn)
    }

    @MainActor
    func testWithdrawnAccessSignsOutAndForgetsTheTokens() async {
        MockURLProtocol.handler = { request in
            request.url!.host == "accounts.spotify.com" ? Self.reply(request, 400, #"{"error":"invalid_grant"}"#) : Self.reply(request, 401, "")
        }
        let (account, _, _, secrets) = makeAccount()
        await account.refresh()
        XCTAssertEqual(account.stage, .signedOut)
        XCTAssertEqual(account.problem, .signedOut)
        XCTAssertEqual(secrets.load(for: "spotify_refresh_token"), "")
    }

    @MainActor
    func testDisconnectingDeletesWhatCameFromSpotifyAndNothingElse() throws {
        let memory = TasteMemoryStore(inMemory: true)
        let mine = Track(id: "s1", uri: "spotify:track:s1", title: "Theirs", artist: "A", album: nil, durationSeconds: 200, provider: .spotify)
        let other = Track.fixture(id: "y1", title: "Ours", artist: "B")
        for track in [mine, other] {
            memory.recordPlayStart(track: track, wasDiscovery: false)
            memory.recordSignal(track: track, kind: .loved)
        }
        XCTAssertEqual(memory.lovedSongs().count, 2)
        try memory.forget(.spotify)
        XCTAssertEqual(memory.lovedSongs().map(\.id), ["y1"])
        XCTAssertEqual(memory.recentRecordingIDs().contains("s1"), false)
    }

    @MainActor
    func testSpotifyPlaysNeverTrainTheRanker() async {
        let memory = TasteMemoryStore(inMemory: true)
        let track = Track(id: "s1", uri: "spotify:track:s1", title: "Theirs", artist: "A", album: nil, durationSeconds: 200, provider: .spotify)
        memory.recordPlayStart(track: track, wasDiscovery: false)
        memory.recordSignal(track: track, kind: .completed)
        let model = await memory.fittedModel()
        XCTAssertEqual(model.updateCount, 0)
    }

    func testOnlyRealClientIDsAreAccepted() async {
        for (text, valid) in [("0123456789abcdef0123456789abcdef", true), ("0123456789abcdef", false), ("mai://spotify-callback", false), ("", false)] {
            let result = await SpotifyAccount.isAppID(text)
            XCTAssertEqual(result, valid, text)
        }
    }

    func testSpotifyAuthCoalescesConcurrentTokenRefreshesIntoSingleHTTPRequest() async throws {
        let secrets = InMemorySecretStore()
        secrets.save("old_access", for: "spotify_access_token")
        secrets.save("rotating_refresh_1", for: "spotify_refresh_token")
        secrets.save(String(Date().timeIntervalSince1970 - 10), for: "spotify_token_expiry")

        let lock = NSLock()
        nonisolated(unsafe) var tokenRequests = 0

        MockURLProtocol.handler = { req in
            lock.withLock { tokenRequests += 1 }
            let json = #"{"access_token":"fresh_access_2","refresh_token":"rotating_refresh_2","expires_in":3600}"#
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(json.utf8))
        }

        let auth = await MainActor.run {
            SpotifyAuthManager(session: MockURLProtocol.makeSession(), secrets: secrets)
        }

        async let t1 = auth.validAccessToken(clientID: "cid")
        async let t2 = auth.validAccessToken(clientID: "cid")
        async let t3 = auth.validAccessToken(clientID: "cid")

        let results = try await [t1, t2, t3]
        XCTAssertEqual(results, ["fresh_access_2", "fresh_access_2", "fresh_access_2"])
        XCTAssertEqual(lock.withLock { tokenRequests }, 1)
        XCTAssertEqual(secrets.load(for: "spotify_refresh_token"), "rotating_refresh_2")
    }

    func testSpotifyProviderHandles401Refresh429BackoffProperQueryEncodingAndAtomicPlaySet() async throws {
        let secrets = InMemorySecretStore()
        secrets.save("stale_token", for: "spotify_access_token")
        secrets.save("refresh_abc", for: "spotify_refresh_token")
        secrets.save(String(Date().timeIntervalSince1970 + 3600), for: "spotify_token_expiry")

        let lock = NSLock()
        nonisolated(unsafe) var searchCount = 0
        nonisolated(unsafe) var capturedPlayURIs: [String] = []
        nonisolated(unsafe) var capturedSearchQuery: String?

        MockURLProtocol.handler = { req in
            let url = req.url!
            if url.host == "accounts.spotify.com" {
                let json = #"{"access_token":"refreshed_token","expires_in":3600}"#
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
            }

            if url.path == "/v1/search" {
                let attempt = lock.withLock { () -> Int in
                    searchCount += 1
                    return searchCount
                }
                let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
                let q = comps?.queryItems?.first(where: { $0.name == "q" })?.value
                lock.withLock { capturedSearchQuery = q }

                // 1st attempt: 401 -> forces token refresh
                if attempt == 1 {
                    return (HTTPURLResponse(url: url, statusCode: 401, httpVersion: nil, headerFields: nil)!, Data())
                }
                // 2nd attempt: 429 -> honors Retry-After
                if attempt == 2 {
                    XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer refreshed_token")
                    let hdrs = ["Retry-After": "0.05"]
                    return (HTTPURLResponse(url: url, statusCode: 429, httpVersion: nil, headerFields: hdrs)!, Data())
                }
                // 3rd attempt: 200 with multi-res artwork
                let json = """
                {
                  "tracks": {
                    "items": [{
                      "id": "sp1",
                      "uri": "spotify:track:sp1",
                      "name": "R&B Midnight",
                      "duration_ms": 212000,
                      "artists": [{"name": "Kaytranada"}],
                      "album": {
                        "name": "Bubba",
                        "images": [
                          {"url": "https://img/small.jpg", "width": 64},
                          {"url": "https://img/large.jpg", "width": 640}
                        ]
                      }
                    }]
                  }
                }
                """
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
            }

            if url.path == "/v1/me/player/devices" {
                let json = #"{"devices":[{"id":"dev-iphone","is_active":true}]}"#
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
            }

            if url.path == "/v1/me/player/play" {
                let bodyData: Data?
                if let direct = req.httpBody {
                    bodyData = direct
                } else if let stream = req.httpBodyStream {
                    stream.open()
                    defer { stream.close() }
                    var buf = [UInt8](repeating: 0, count: 4096)
                    var collected = Data()
                    while stream.hasBytesAvailable {
                        let read = stream.read(&buf, maxLength: buf.count)
                        if read > 0 { collected.append(buf, count: read) } else { break }
                    }
                    bodyData = collected
                } else {
                    bodyData = nil
                }
                if let bodyData,
                   let obj = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any],
                   let uris = obj["uris"] as? [String] {
                    lock.withLock { capturedPlayURIs = uris }
                }
                return (HTTPURLResponse(url: url, statusCode: 204, httpVersion: nil, headerFields: nil)!, Data())
            }

            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        let session = MockURLProtocol.makeSession()
        let auth = await MainActor.run { SpotifyAuthManager(session: session, secrets: secrets) }
        let provider = SpotifyMusicProvider(auth: auth, clientIDProvider: { "cid" }, session: session)

        // Verify `&` and `+` survive intact via URLComponents encoding
        let tracks = try await provider.searchTracks(query: "R&B + chill", limit: 5)
        XCTAssertEqual(lock.withLock { capturedSearchQuery }, "R&B + chill")
        XCTAssertEqual(tracks.count, 1)
        XCTAssertEqual(tracks[0].artworkURL?.absoluteString, "https://img/large.jpg")

        let set = [
            Track.fixture(id: "sp1", provider: .spotify),
            Track.fixture(id: "sp2", provider: .spotify)
        ]
        try await provider.playSet(tracks: set)
        XCTAssertEqual(lock.withLock { capturedPlayURIs }, ["spotify:track:sp1", "spotify:track:sp2"])
    }

    func testYouTubeMusicProviderSendsTokenHeaderAndEncodesAmpersandQueries() async throws {
        let lock = NSLock()
        nonisolated(unsafe) var capturedToken: String?
        nonisolated(unsafe) var capturedQuery: String?

        MockURLProtocol.handler = { req in
            let url = req.url!
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            lock.withLock {
                capturedToken = req.value(forHTTPHeaderField: "X-Mai-Token")
                capturedQuery = comps?.queryItems?.first(where: { $0.name == "q" })?.value
            }
            let json = """
            {"tracks":[{"id":"khnokW3Mw24","title":"Instant Crush","artist":"Daft Punk","album":"RAM","duration_seconds":338,"artwork_url":"https://img/544.jpg"}]}
            """
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
        }

        let audioDirector = await MainActor.run { AudioDirector() }
        let provider = YouTubeMusicProvider(
            baseURLProvider: { "http://127.0.0.1:8765/" },
            tokenProvider: { "local-secret-99" },
            audioDirector: audioDirector,
            session: MockURLProtocol.makeSession()
        )

        let tracks = try await provider.searchTracks(query: "Florence + The Machine & Chill", limit: 4)
        XCTAssertEqual(lock.withLock { capturedToken }, "local-secret-99")
        XCTAssertEqual(lock.withLock { capturedQuery }, "Florence + The Machine & Chill")
        XCTAssertEqual(tracks.first?.id, "khnokW3Mw24")
        XCTAssertEqual(tracks.first?.artworkURL?.absoluteString, "https://img/544.jpg")
    }
}
