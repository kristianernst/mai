import Foundation
import XCTest
@testable import Mai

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

        /// Spotify comes to the front, starts the song and hands the screen back.
        func visit(_ uri: String) {
            lock.withLock {
                visits.append(uri)
                (isAwake, isListed, isPlaying, song, place) = (true, true, true, String(uri.dropFirst(14)), 1500)
            }
        }

        func answer(_ request: URLRequest) -> (HTTPURLResponse, Data) {
            func reply(_ status: Int, _ json: String = "") -> (HTTPURLResponse, Data) {
                (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
            }
            return lock.withLock {
                switch request.url!.path {
                case "/v1/me/player/devices":
                    let phone = isListed ? #"{"id":"phone","name":"iPhone","type":"Smartphone","is_active":false}"# : ""
                    return reply(200, #"{"devices":[\#([phone, others].filter { !$0.isEmpty }.joined(separator: ","))]}"#)
                case "/v1/me/player/play":
                    let device = request.url!.query?.components(separatedBy: "=").last ?? ""
                    var body = Data()
                    if let stream = request.httpBodyStream {
                        stream.open()
                        var bytes = [UInt8](repeating: 0, count: 4096)
                        while case let count = stream.read(&bytes, maxLength: bytes.count), count > 0 { body.append(contentsOf: bytes[..<count]) }
                        stream.close()
                    }
                    let order = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
                    let songs = (order?["uris"] as? [String] ?? []).map { String($0.dropFirst(14)) }
                    orders.append((device, songs, order?["position_ms"] as? Int))
                    // A sleeping phone takes the order and does nothing.
                    if device != "phone" || isAwake { (isPlaying, song) = (true, songs.first ?? song) }
                    return reply(204)
                case "/v1/me/player":
                    guard !song.isEmpty else { return reply(204) }
                    return reply(200, #"{"is_playing":\#(isPlaying),"progress_ms":\#(place),"item":{"id":"\#(song)","uri":"spotify:track:\#(song)","name":"\#(song)","artists":[]}}"#)
                default: return reply(204)
                }
            }
        }
    }

    @MainActor
    private func provider(_ house: House, visit: SpotifyVisit.Outcome = .back) -> SpotifyMusicProvider {
        let secrets = InMemorySecretStore()
        secrets.save("access", for: "spotify_access_token")
        secrets.save("refresh", for: "spotify_refresh_token")
        secrets.save(String(Date().timeIntervalSince1970 + 3600), for: "spotify_token_expiry")
        MockURLProtocol.handler = { house.answer($0) }
        let session = MockURLProtocol.makeSession()
        return SpotifyMusicProvider(auth: SpotifyAuthManager(session: session, secrets: secrets), clientIDProvider: { "id" }, wake: { uri in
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
        XCTAssertTrue(SpotifyVisit.isReturn(URL(string: "mai://spotify-callback?code=x")!))
        XCTAssertFalse(SpotifyVisit.isReturn(URL(string: "mai://bridge?url=x")!))
    }
}
