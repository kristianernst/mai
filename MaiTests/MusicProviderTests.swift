import Foundation
import XCTest
@testable import Mai

final class MusicProviderTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.handler = nil
        super.tearDown()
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
