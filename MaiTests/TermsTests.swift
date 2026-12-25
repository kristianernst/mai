import XCTest
@testable import Mai

/// A music service with a few songs in it.
private actor Shelf: MusicProvider {
    let kind: MusicProviderKind
    init(_ kind: MusicProviderKind) { self.kind = kind }
    var isConnected: Bool { true }
    private var set: [Track] = [], place = 0.0
    private func song(_ id: String, _ title: String, _ artist: String) -> Track { .fixture(id: id, title: title, artist: artist, provider: kind) }
    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) { ([], []) }
    func searchTracks(query: String, limit: Int) async throws -> [Track] {
        let q = query.lowercased()
        if q.contains("hurt") { return [song("hurt", "Hurt", "Johnny Cash")] }
        if q.contains("hello") || q.contains("other side") { return [song("h", "Hello", "Adele"), song("o", "The Other Side", "Jason Derulo")] }
        return (1...8).map { song("\(q)-\($0)", "Song \($0)", "\(query) \($0)") }
    }
    func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { [] }
    func playSet(tracks: [Track]) async throws { set = tracks; place = 0 }
    func enqueue(track: Track) async throws { set.append(track) }
    func pause() async throws {}
    func resume() async throws {}
    func stop() async {}
    func seek(to seconds: Double) async throws { place = seconds }
    func currentPlayback() async throws -> PlaybackSnapshot {
        place += 1
        return PlaybackSnapshot(currentTrack: set.first, isPlaying: !set.isEmpty, elapsedSeconds: place, durationSeconds: 210)
    }
}

private final class Voice: VoiceOutputEngine, @unchecked Sendable {
    private let lock = NSLock()
    private var spoken: [String] = []
    var lines: [String] { lock.withLock { spoken } }
    func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws { lock.withLock { spoken.append(text) } }
    func stopSpeaking() async {}
}

private final class Seen: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String] = []
    var all: [String] { lock.withLock { values } }
    func add(_ v: String) { lock.withLock { values.append(v) } }
}

@MainActor
private final class Account: MusicAccount {
    var status: AccountStatus
    var left = 0
    init(_ health: AccountStatus.Health) { status = AccountStatus(health: health, text: "") }
    func isReady(onScreen: Bool) async -> Bool { status.isReady }
    func connect() async -> Bool { true }
    func refresh() async {}
    func leave() { left += 1; status.health = .open }
}

/// What the terms of a music service and the privacy page promise, checked in the whole app.
@MainActor
final class TermsTests: XCTestCase {
    private func makeApp(_ source: MusicProviderKind, openAI: FakeOpenAI, talks: Bool = false, diary: ListeningDiary? = nil, spotify: Account? = nil) -> (MaiOrchestrator, cloud: Voice, phone: Voice) {
        let defaults = UserDefaults(suiteName: "mai.terms.\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults, useKeychain: false)
        settings.musicProvider = source
        settings.talksBetweenSongs = talks
        settings.cloudAPIKey = "sk-test"
        let cloud = Voice(), phone = Voice()
        let all: [MusicProviderKind: any MusicProvider] = [.appleMusic: Shelf(.appleMusic), .spotify: Shelf(.spotify), .youtubeMusic: Shelf(.youtubeMusic), .ambient: Shelf(.ambient)]
        let app = MaiOrchestrator(
            settings: settings, memory: TasteMemoryStore(inMemory: true), diary: diary, audioDirector: AudioDirector(),
            lyricsService: LyricsService(session: MockURLProtocol.makeSession()),
            sources: MusicSources(all, accounts: spotify.map { [.spotify: $0] } ?? [:]), onDeviceAgent: LocalHeuristicAgent(),
            chatGPT: ChatGPTAccount(secrets: InMemorySecretStore(), defaults: defaults, session: MockURLProtocol.makeSession()),
            cloudAgent: CloudAPIAgent(apiKeyProvider: { "sk-test" }, terms: { await MainActor.run { settings.musicProvider.service.terms } }, responses: OpenAIResponses(session: openAI.session)),
            systemVoice: phone, cloudVoice: cloud)
        return (app, cloud, phone)
    }
    private func action(_ action: DJAction, _ value: String = "") -> [FakeOpenAI.Reply] {
        [.perform(action, value), .says("Done.")]
    }

    private func say(_ words: String, to app: MaiOrchestrator) async {
        app.send(.submitSteering(words))
        await app.waitForCurrentAction()
    }
    private func bodies(_ openAI: FakeOpenAI) throws -> [String] {
        try openAI.seen("/responses").map { String(decoding: try JSONEncoder().encode(try XCTUnwrap($0.body)), as: UTF8.self) }
    }

    /// Hearts and plays from one service, then a mix from another that may share them.
    func testLikesStayOnThePhoneAfterSwitchingToAServiceThatSharesThem() async throws {
        for source in [MusicProviderKind.appleMusic, .spotify] {
            let openAI = FakeOpenAI.start(action(.play, "Hurt by Johnny Cash") + Array(repeating: .says(#"{"songs":[]}"#), count: 6))
            let (app, _, _) = makeApp(source, openAI: openAI)
            await say("play Hurt by Johnny Cash", to: app)
            XCTAssertEqual(app.currentTrack?.title, "Hurt")
            app.send(.loveCurrentTrack)
            let before = try bodies(openAI).count
            app.send(.switchProvider(.youtubeMusic))
            app.send(.togglePlayPause)
            await app.waitForCurrentAction()
            let sent = try bodies(openAI).dropFirst(before)
            XCTAssertFalse(sent.isEmpty, "OpenAI plans the mix")
            for body in sent { XCTAssertFalse(body.contains("Hurt") || body.localizedCaseInsensitiveContains("Johnny Cash"), "\(source) reached OpenAI: \(body.suffix(600))") }
        }
    }

    /// What Juju says about somebody's likes and history isn't told to a model with the next question.
    func testWhatJujuSaysAboutLikesStaysOnThePhone() async throws {
        let openAI = FakeOpenAI.start(action(.playLiked) + [.says("Lima."), .says("Santiago.")])
        let (app, cloud, phone) = makeApp(.appleMusic, openAI: openAI, talks: true, diary: ListeningDiary())
        app.addHeart(.fixture(id: "hurt", title: "Hurt", artist: "Johnny Cash", provider: .appleMusic))
        await say("play my liked songs", to: app)
        XCTAssertEqual(app.currentTrack?.title, "Hurt")
        XCTAssertTrue(phone.lines.contains { $0.contains("the songs you like") }, "\(phone.lines)")
        await say("What’s the capital of Peru?", to: app)
        await say("And of Chile?", to: app)
        let requests = try bodies(openAI)
        let last = try XCTUnwrap(openAI.seen("/responses").last?.body?["input"]?.list.first?["content"]?.text)
        for body in requests {
            XCTAssertFalse(body.contains("the songs you like"), body)
            XCTAssertFalse(body.contains("Johnny Cash") || body.contains("Hurt"), "Playing a heart must not reveal it in later turns")
        }
        XCTAssertTrue(last.contains("Lima."), "What the model said itself goes along: \(last.suffix(500))")
        XCTAssertEqual(cloud.lines, [], "OpenAI’s voice would hear it, too")
    }

    func testHiddenSongsAreNeverSpokenByOpenAI() async throws {
        let openAI = FakeOpenAI.start(action(.play, "Hurt") + action(.about, "title"))
        let (app, cloud, phone) = makeApp(.spotify, openAI: openAI, talks: true)
        await say("play Hurt", to: app)
        await say("what song is this?", to: app)
        XCTAssertEqual(cloud.lines, [])
        XCTAssertTrue(phone.lines.contains { $0.contains("Hurt") }, "\(phone.lines)")
        for body in try bodies(openAI) { XCTAssertFalse(body.contains("Johnny Cash")) }
    }

    /// Where words from elsewhere aren't allowed, nobody gets a song's name to look for them.
    func testALineOfASongIsOnlyLookedUpWhereThatIsAllowed() async throws {
        for source in MusicProviderKind.allCases where !source.service.terms.lyrics {
            let seen = Seen()
            MockURLProtocol.handler = { request in
                seen.add(request.url?.absoluteString ?? "")
                return (HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
            }
            defer { MockURLProtocol.handler = nil }
            let (app, _, phone) = makeApp(source, openAI: FakeOpenAI.start(action(.identify, "hello from the other side")), talks: true)
            await say("what's that song that goes hello from the other side", to: app)
            XCTAssertEqual(seen.all.filter { $0.contains("lrclib") }, [], source.displayName)
            XCTAssertEqual(phone.lines, ["That could be Hello, by Adele."], source.displayName)
        }
    }

    func testASkipIsNoReasonOpenAIHears() async throws {
        let openAI = FakeOpenAI.start(action(.play, "something calm") + Array(repeating: .says(#"{"songs":[]}"#), count: 9))
        let (app, _, _) = makeApp(.appleMusic, openAI: openAI)
        await say("play something calm", to: app)
        app.send(.next)
        await app.waitForCurrentAction()
        await app.waitForTailReplan()
        for body in try bodies(openAI) { XCTAssertFalse(body.contains("skipped"), String(body.suffix(400))) }
    }

    // MARK: - Leaving

    func testLeavingDeletesTheHistory() async throws {
        let diary = ListeningDiary(), (app, _, _) = makeApp(.appleMusic, openAI: FakeOpenAI.start(action(.play, "Hurt by Johnny Cash")), diary: diary)
        await say("play Hurt by Johnny Cash", to: app)
        try await Task.sleep(for: .seconds(2.5))
        let before = await diary.plays().map(\.track.title)
        XCTAssertEqual(before, ["Hurt"])
        app.disconnect(.appleMusic)
        for _ in 0..<40 where await !diary.plays().isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        let after = await diary.plays().map(\.track.title)
        XCTAssertEqual(after, [])
    }

    /// Whether its account works or not, and whether it's the one that's on or not.
    func testTheDayAServiceClosesNothingOfItStays() async throws {
        let after = try XCTUnwrap(DateComponents(calendar: .init(identifier: .gregorian), year: 2027, month: 1, day: 8).date)
        for health in [AccountStatus.Health.open, .trouble, .ready] {
            let account = Account(health), (app, _, _) = makeApp(.youtubeMusic, openAI: FakeOpenAI.start([]), spotify: account)
            app.addHeart(.fixture(id: "s", title: "Hurt", provider: .spotify))
            app.leaveClosedServices(on: after)
            app.leaveClosedServices(on: after)
            XCTAssertEqual(app.memory.lovedSongs().map(\.title), [], "\(health)")
            XCTAssertEqual(account.left, 1, "\(health): once is enough")
        }
    }

    /// Siri can start the app without a screen, and that can be the first time after a service closed.
    func testAClosedServiceDoesNotPlayForSiriEither() async throws {
        let today = ProcessInfo.processInfo.environment["MAI_TODAY"]
        setenv("MAI_TODAY", "2027-01-08", 1)
        defer { if let today { setenv("MAI_TODAY", today, 1) } else { unsetenv("MAI_TODAY") } }
        let (app, _, _) = makeApp(.spotify, openAI: FakeOpenAI.start([]), spotify: Account(.ready))
        app.send(.scenePhaseChanged(.background))
        await say("play Hurt by Johnny Cash", to: app)
        XCTAssertNotEqual(app.currentTrack?.provider, .spotify)
        XCTAssertNotEqual(app.settings.musicProvider, .spotify)
    }

    func testLegacyBridgeSettingsStayAvailableOnlyToPersonalCopies() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "mai.terms.\(UUID().uuidString)"))
        XCTAssertEqual(AppSettings(defaults: defaults, useKeychain: false).musicProvider, .appleMusic)
        let url = "https://music.example.com"
        defaults.set(url, forKey: "mai.ytmBridgeURL")
        defaults.set("own-client", forKey: "mai.spotifyClientID")
        defaults.set("own-device", forKey: "mai.spotifyDeviceID")
        XCTAssertEqual(MusicProviderKind.chosen(in: defaults, isPersonal: false), .appleMusic)
        XCTAssertEqual(MusicProviderKind.chosen(in: defaults, isPersonal: true), .youtubeMusic)

        let personal = MusicProviderKind.isPersonalBuild
        let settings = AppSettings(defaults: defaults, useKeychain: false)
        XCTAssertEqual(settings.musicProvider, personal ? .youtubeMusic : .appleMusic)
        XCTAssertEqual(settings.hasBridgeAddress, personal)
        XCTAssertEqual(settings.ytmBridgeURL, personal ? url : "")
        XCTAssertEqual(settings.spotifyClientID, personal ? "own-client" : "")
        XCTAssertEqual(settings.spotifyDeviceID, personal ? "own-device" : "")
        XCTAssertNil(defaults.string(forKey: "mai.musicProvider"))
        XCTAssertEqual(defaults.string(forKey: "mai.ytmBridgeURL"), url)
        XCTAssertEqual(defaults.string(forKey: "mai.spotifyClientID"), "own-client")
        XCTAssertEqual(defaults.string(forKey: "mai.spotifyDeviceID"), "own-device")
    }

    func testOpeningAStandardCopyPreservesThePersonalSelection() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "mai.selection.\(UUID().uuidString)"))
        let before = try XCTUnwrap(DateComponents(calendar: .utc, year: 2027, month: 1, day: 1).date)
        let after = try XCTUnwrap(DateComponents(calendar: .utc, year: 2027, month: 1, day: 8).date)
        defaults.set("https://music.example.com", forKey: "mai.ytmBridgeURL")
        for kind in MusicProviderKind.allCases {
            defaults.set(kind.rawValue, forKey: "mai.musicProvider")
            XCTAssertEqual(MusicProviderKind.chosen(in: defaults, isPersonal: false, on: before), .appleMusic)
            XCTAssertEqual(MusicProviderKind.chosen(in: defaults, isPersonal: true, on: before), kind)
            XCTAssertEqual(MusicProviderKind.chosen(in: defaults, isPersonal: true, on: after), kind == .spotify ? .appleMusic : kind)
            let settings = AppSettings(defaults: defaults, useKeychain: false)
            XCTAssertEqual(settings.musicProvider, MusicProviderKind.isPersonalBuild && kind.service.isOpen() ? kind : .appleMusic)
            XCTAssertEqual(defaults.string(forKey: "mai.musicProvider"), kind.rawValue)
        }
    }
}
