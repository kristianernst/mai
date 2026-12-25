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
    private func makeAccount() -> (SpotifyAccount, SpotifyMusicProvider, AppSettings, InMemorySecretStore) {
        let secrets = InMemorySecretStore.spotify()
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.spotify.\(UUID().uuidString)")!, useKeychain: false)
        settings.spotifyClientID = "0123456789abcdef0123456789abcdef"
        let session = MockURLProtocol.makeSession()
        let auth = SpotifyAuthManager(session: session, secrets: secrets)
        let api = SpotifyMusicProvider(auth: auth, clientIDProvider: { "id" }, chosenDevice: { await settings.spotifyDeviceID }, session: session)
        return (SpotifyAccount(auth: auth, api: api, settings: settings), api, settings, secrets)
    }

    @MainActor
    func testConnectedAccountShowsWhoAndWhereAndRemembersTheChosenSpeaker() async throws {
        nonisolated(unsafe) var played: [String] = []
        MockURLProtocol.handler = { request in
            switch request.url!.path {
            case "/v1/me": request.reply(200, #"{"display_name":"Robin","images":[{"url":"https://i.scdn.co/small","width":64},{"url":"https://i.scdn.co/large","width":300}]}"#)
            case "/v1/me/player/devices":
                request.reply(200, #"{"devices":[{"id":"tv","name":"TV","type":"TV","is_active":true,"is_restricted":true},{"id":"desk","name":"Desk","type":"Computer","is_active":true},{"id":null,"name":"Ghost","type":"Speaker","is_active":false},{"id":"phone","name":"Duo","type":"Smartphone","is_active":false}]}"#)
            case "/v1/me/player/play":
                { played.append(request.url!.query ?? ""); return request.reply(204) }()
            case "/v1/me/player": request.reply(200, #"{"is_playing":true}"#)
            default: request.reply(204)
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
            MockURLProtocol.handler = { $0.reply(status, body) }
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
            request.url!.host == "accounts.spotify.com" ? request.reply(400, #"{"error":"invalid_grant"}"#) : request.reply(401, "")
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
        let secrets = InMemorySecretStore.spotify(for: -10)
        let lock = NSLock()
        nonisolated(unsafe) var tokenRequests = 0
        MockURLProtocol.handler = { req in
            lock.withLock { tokenRequests += 1 }
            return req.reply(200, #"{"access_token":"fresh_access_2","refresh_token":"rotating_refresh_2","expires_in":3600}"#)
        }
        let auth = await MainActor.run { SpotifyAuthManager(session: MockURLProtocol.makeSession(), secrets: secrets) }

        async let t1 = auth.validAccessToken(clientID: "cid")
        async let t2 = auth.validAccessToken(clientID: "cid")
        async let t3 = auth.validAccessToken(clientID: "cid")

        let results = try await [t1, t2, t3]
        XCTAssertEqual(results, ["fresh_access_2", "fresh_access_2", "fresh_access_2"])
        XCTAssertEqual(lock.withLock { tokenRequests }, 1)
        XCTAssertEqual(secrets.load(for: "spotify_refresh_token"), "rotating_refresh_2")
    }

    func testSpotifyRefreshesATokenWaitsItsTurnAndKeepsTheWords() async throws {
        let lock = NSLock()
        nonisolated(unsafe) var searches: [URLRequest] = []
        MockURLProtocol.handler = { req in
            if req.url!.host == "accounts.spotify.com" { return req.reply(200, #"{"access_token":"refreshed_token","expires_in":3600}"#) }
            switch lock.withLock({ searches.append(req); return searches.count }) {
            case 1: return req.reply(401)
            case 2: return req.reply(429, headers: ["Retry-After": "0.05"])
            default:
                return req.reply(200, """
                {"tracks":{"items":[{"id":"sp1","uri":"spotify:track:sp1","name":"R&B Midnight","duration_ms":212000,"artists":[{"name":"Kaytranada"}],
                 "album":{"name":"Bubba","images":[{"url":"https://img/small.jpg","width":64},{"url":"https://img/large.jpg","width":640}]}}]}}
                """)
            }
        }
        let session = MockURLProtocol.makeSession()
        let auth = await MainActor.run { SpotifyAuthManager(session: session, secrets: InMemorySecretStore.spotify()) }
        let provider = SpotifyMusicProvider(auth: auth, clientIDProvider: { "cid" }, session: session)

        let tracks = try await provider.searchTracks(query: "R&B + chill", limit: 5)
        let seen = lock.withLock { searches }
        XCTAssertEqual(seen.map { $0.value(forHTTPHeaderField: "Authorization") }.prefix(2), ["Bearer access", "Bearer refreshed_token"])
        XCTAssertEqual(seen.count, 3)
        let words = URLComponents(url: try XCTUnwrap(seen.last?.url), resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value
        XCTAssertEqual(words, "R&B + chill")
        XCTAssertEqual(tracks.map(\.artworkURL?.absoluteString), ["https://img/large.jpg"])
    }

    /// An old token, and then too many requests. The set still goes over whole.
    @MainActor
    func testAnOrderKeepsItsSongsWhenItHasToBeSentAgain() async throws {
        let lock = NSLock()
        nonisolated(unsafe) var orders: [[String]] = []
        MockURLProtocol.handler = { req in
            switch req.url!.path {
            case "/api/token": return req.reply(200, #"{"access_token":"new","expires_in":3600}"#)
            case "/v1/me/player/devices": return req.reply(200, #"{"devices":[{"id":"desk","type":"Computer","is_active":true}]}"#)
            case "/v1/me/player/play":
                let songs = req.sentJSON?["uris"] as? [String] ?? []
                let count = lock.withLock { orders.append(songs); return orders.count }
                return count == 1 ? req.reply(401) : count == 2 ? req.reply(429, headers: ["Retry-After": "0.05"]) : req.reply(204)
            default: return req.reply(404)
            }
        }
        let (_, api, _, _) = makeAccount()
        try await api.playSet(tracks: ["a", "b"].map { .fixture(id: $0, provider: .spotify) })
        XCTAssertEqual(lock.withLock { orders }, Array(repeating: ["spotify:track:a", "spotify:track:b"], count: 3))
    }

    /// What the bridge's provider believes and what the player has go together.
    @MainActor
    func testYouTubeMusicPlaysOnInTheOrderSomebodyChose() async throws {
        MockURLProtocol.handler = { $0.reply(204) }
        let audio = AudioDirector()
        let provider: any MusicProvider = YouTubeMusicProvider(baseURLProvider: { "http://127.0.0.1:9" }, tokenProvider: { "" }, audioDirector: audio,
                                                               session: MockURLProtocol.makeSession())
        let songs = ["A", "B", "C", "D", "E"].map { Track.fixture(id: $0) }
        func check(_ index: Int, isNext: Bool = true, _ why: String = "") async {
            let playing = audio.currentStreamID, moved = await provider.advance(to: songs[index])
            XCTAssertEqual(moved, isNext, songs[index].id + why)
            XCTAssertEqual(audio.currentStreamID, isNext ? songs[index].id : playing)
        }
        try await provider.playSet(tracks: Array(songs[0...3]))
        provider.takeOut(songs[1])
        await check(1, isNext: false, " was taken out")
        await check(2)
        _ = try await provider.lineUp([songs[4], songs[3]])
        await check(3, isNext: false, " waits behind E")
        await check(4)
        try await provider.enqueue(track: songs[0])
        await check(3)
        await check(0)
        let now = try await provider.currentPlayback()
        XCTAssertEqual(now.currentTrack?.id, "A")
        await provider.stop()
    }

    /// A bridge from before albums has no page for them. A bridge that can't search is broken.
    func testAnOlderBridgeFindsNothingInsteadOfFailing() async throws {
        MockURLProtocol.handler = { $0.reply(404) }
        let audio = await AudioDirector()
        let provider = YouTubeMusicProvider(baseURLProvider: { "http://127.0.0.1:9" }, tokenProvider: { "" }, audioDirector: audio, session: MockURLProtocol.makeSession())
        let album = try await provider.fetchAlbum("Rumours")
        XCTAssertEqual(album, [])
        do {
            _ = try await provider.searchTracks(query: "Dreams", limit: 3)
            XCTFail("Somebody has to hear about it")
        } catch {}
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
            return req.reply(200, json)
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
