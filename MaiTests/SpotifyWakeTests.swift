import Foundation
import XCTest
@testable import Mai

extension URLRequest {
    /// What it says in its body, which reaches a `URLProtocol` as a stream.
    var sentJSON: [String: Any]? {
        guard let stream = httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        return try? JSONSerialization.jsonObject(with: stream) as? [String: Any]
    }

    func reply(_ status: Int = 200, _ json: String = "", headers: [String: String]? = nil) -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: url!, statusCode: status, httpVersion: nil, headerFields: headers)!, Data(json.utf8))
    }
}

extension InMemorySecretStore {
    /// Signed in to Spotify for this many seconds.
    static func spotify(for seconds: Double = 3600) -> InMemorySecretStore {
        let secrets = InMemorySecretStore()
        secrets.save("access", for: "spotify_access_token")
        secrets.save("refresh", for: "spotify_refresh_token")
        secrets.save(String(Date().timeIntervalSince1970 + seconds), for: "spotify_token_expiry")
        return secrets
    }
}

/// iOS puts Spotify to sleep as soon as nothing plays. Mai has to notice and wake it.
final class SpotifyWakeTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.handler = nil
        super.tearDown()
    }

    /// Spotify's side of the story: a phone that may be asleep, and whatever else is on.
    private final class House: @unchecked Sendable {
        private let lock = NSLock()
        private var isAwake: Bool, isListed: Bool, isPlaying = false, song = "", place = 0
        private let others: String
        private var orders: [(device: String, songs: [String], place: Int?)] = [], visits: [String] = []

        init(isAwake: Bool, isListed: Bool, others: String = "") { (self.isAwake, self.isListed, self.others) = (isAwake, isListed, others) }

        var played: [(device: String, songs: [String], place: Int?)] { lock.withLock { orders } }
        var woken: [String] { lock.withLock { visits } }

        /// iOS puts it to sleep.
        func sleep() { lock.withLock { (isAwake, isPlaying) = (false, false) } }

        /// Spotify comes to the front, starts the song and hands the screen back.
        func visit(_ uri: String) {
            lock.withLock {
                visits.append(uri)
                (isAwake, isListed, isPlaying, song, place) = (true, true, true, String(uri.dropFirst(14)), 1500)
            }
        }

        func answer(_ request: URLRequest) -> (HTTPURLResponse, Data) {
            return lock.withLock {
                switch request.url!.path {
                case "/v1/me/player/devices":
                    let phone = isListed ? #"{"id":"phone","name":"iPhone","type":"Smartphone","is_active":false}"# : ""
                    return request.reply(200, #"{"devices":[\#([phone, others].filter { !$0.isEmpty }.joined(separator: ","))]}"#)
                case "/v1/me/player/play":
                    let device = request.url!.query?.components(separatedBy: "=").last ?? ""
                    let order = request.sentJSON
                    let songs = (order?["uris"] as? [String] ?? []).map { String($0.dropFirst(14)) }
                    orders.append((device, songs, order?["position_ms"] as? Int))
                    // A sleeping phone takes the order and does nothing.
                    if isAwake || !["phone", ""].contains(device) { (isPlaying, song) = (true, songs.first ?? song) }
                    return request.reply(204)
                case "/v1/me/player":
                    guard !song.isEmpty else { return request.reply(204) }
                    return request.reply(200, #"{"is_playing":\#(isPlaying),"progress_ms":\#(place),"item":{"id":"\#(song)","uri":"spotify:track:\#(song)","name":"\#(song)","artists":[]}}"#)
                default: return request.reply(204)
                }
            }
        }
    }

    @MainActor
    private func provider(_ house: House, visit: SpotifyVisit.Outcome = .back) -> SpotifyMusicProvider {
        MockURLProtocol.handler = { house.answer($0) }
        let session = MockURLProtocol.makeSession()
        return SpotifyMusicProvider(auth: SpotifyAuthManager(session: session, secrets: InMemorySecretStore.spotify()), clientIDProvider: { "id" }, wake: { uri in
            if visit == .back { house.visit(uri) }
            return visit
        }, session: session)
    }

    private let songs = ["one", "two"].map { Track.fixture(id: $0, title: $0, provider: .spotify) }

    @MainActor
    func testASleepingSpotifyIsWokenAndTheSetJoinsTheSong() async throws {
        let house = House(isAwake: false, isListed: false)
        try await provider(house).playSet(tracks: songs)
        XCTAssertEqual(house.woken, ["spotify:track:one"])
        XCTAssertEqual(house.played.map(\.songs), [["one", "two"]])
        XCTAssertEqual(house.played.first?.device, "phone")
        XCTAssertEqual(house.played.first?.place, 1500, "The first song doesn't start over")
    }

    @MainActor
    func testAPhoneThatOnlyPretendsIsWokenToo() async throws {
        let house = House(isAwake: false, isListed: true)
        try await provider(house).playSet(tracks: songs)
        XCTAssertEqual(house.woken, ["spotify:track:one"])
        XCTAssertEqual(house.played.count, 2, "Once into the void, once for real")
    }

    @MainActor
    func testAnAwakeSpotifyIsLeftInTheBackground() async throws {
        let house = House(isAwake: true, isListed: true)
        try await provider(house).playSet(tracks: songs)
        XCTAssertEqual(house.woken, [])
        XCTAssertNil(house.played.first?.place)
    }

    @MainActor
    func testAComputerAtHomeNeverStartsByItself() async {
        let house = House(isAwake: false, isListed: false, others: #"{"id":"desk","name":"Mac","type":"Computer","is_active":false}"#)
        do {
            try await provider(house, visit: .notNow).playSet(tracks: songs)
            XCTFail("Nobody asked for the computer")
        } catch { XCTAssertEqual(error.localizedDescription, SpotifyProblem.asleep.localizedDescription) }
        XCTAssertTrue(house.played.isEmpty)
    }

    @MainActor
    func testWithoutSpotifyOnThePhoneASpeakerWillDo() async throws {
        let house = House(isAwake: false, isListed: false, others: #"{"id":"kitchen","name":"Kitchen","type":"Speaker","is_active":false}"#)
        try await provider(house, visit: .notInstalled).playSet(tracks: songs)
        XCTAssertEqual(house.played.first?.device, "kitchen")
    }

    @MainActor
    func testResumingAfterIOSPutItToSleepSaysSo() async {
        let house = House(isAwake: false, isListed: true)
        do {
            try await provider(house).resume()
            XCTFail("Nothing is playing")
        } catch { XCTAssertEqual(error.localizedDescription, SpotifyProblem.asleep.localizedDescription) }
    }

    /// It was heard a moment ago, but that was before the pause.
    @MainActor
    func testAPauseIsEnoughForSpotifyToFallAsleep() async throws {
        let house = House(isAwake: true, isListed: true), spotify = provider(house)
        try await spotify.playSet(tracks: songs)
        try await spotify.pause()
        house.sleep()
        do {
            try await spotify.resume()
            XCTFail("Nothing is playing")
        } catch { XCTAssertEqual(error.localizedDescription, SpotifyProblem.asleep.localizedDescription) }
    }

    @MainActor
    func testTheLinkNamesTheSongAndTheWayBack() throws {
        let link = try XCTUnwrap(SpotifyVisit.link(clientID: "abc", playing: "spotify:track:one"))
        let items = Dictionary(uniqueKeysWithValues: (URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(link.scheme, "spotify-action")
        XCTAssertEqual(link.host(), "authorize")
        XCTAssertEqual(items["client_id"], "abc")
        XCTAssertEqual(items["play_uri"], "spotify:track:one")
        XCTAssertEqual(items["redirect_uri"], "mai://spotify-callback")
        XCTAssertTrue(items["scope"]?.contains("app-remote-control") == true)
    }
}
