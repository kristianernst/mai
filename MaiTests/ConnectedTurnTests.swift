import struct MusicKit.MusicAuthorization
import XCTest
@testable import Mai

/// Takes as long as the test wants, and doesn't stop when it's cancelled. Networks and models do that, too.
@MainActor
final class SlowStep {
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var hasStarted = false, isOver = false

    func hold() async {
        hasStarted = true
        if !isOver { await withCheckedContinuation { waiting.append($0) } }
    }
    func start() async {
        for _ in 0..<600 where !hasStarted { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(hasStarted, "Nobody got this far")
    }
    /// Lets it go on, and gives whoever waited for it the time to do something wrong.
    func end() async {
        isOver = true
        waiting.forEach { $0.resume() }
        waiting = []
        try? await Task.sleep(for: .milliseconds(80))
    }
}

private actor Shelf: MusicProvider {
    let kind: MusicProviderKind
    init(_ kind: MusicProviderKind) { self.kind = kind }
    var isConnected: Bool { true }
    private var slow: [String: SlowStep] = [:]
    func hold(_ query: String, _ step: SlowStep) { slow[query] = step }
    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) { ([], []) }
    /// Knows everybody but Xyzzy.
    func searchTracks(query: String, limit: Int) async throws -> [Track] {
        await slow[query]?.hold()
        if query.localizedCaseInsensitiveContains("xyzzy") { return [] }
        if query.localizedCaseInsensitiveContains("hurt") { return [.fixture(id: "hurt", title: "Hurt", artist: "Johnny Cash", provider: kind)] }
        return (1...4).map { .fixture(id: "\(query)-\($0)", title: "Song \($0)", artist: query, provider: kind) }
    }
    func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { [] }
    func playSet(tracks: [Track]) async throws {}
    func enqueue(track: Track) async throws {}
    func pause() async throws {}
    func resume() async throws {}
    func stop() async {}
    func seek(to seconds: Double) async throws {}
    func currentPlayback() async throws -> PlaybackSnapshot { .empty }
}

private final class Voice: VoiceOutputEngine, @unchecked Sendable {
    private let lock = NSLock()
    private var spoken: [String] = []
    var lines: [String] { lock.withLock { spoken } }
    func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws { lock.withLock { spoken.append(text) } }
    func stopSpeaking() async {}
}

/// What a connected model proposes, and what the app makes of it.
@MainActor
final class ConnectedTurnTests: XCTestCase {
    private let retro = Track.fixture(id: "retro", title: "Retrograde", artist: "James Blake")

    private func makeApp(_ replies: [FakeOpenAI.Reply] = [], from source: MusicProviderKind = .youtubeMusic,
                         accounts: [MusicProviderKind: any MusicAccount] = [:]) async -> (MaiOrchestrator, FakeOpenAI, Shelf, Voice) {
        let defaults = UserDefaults(suiteName: "mai.connected.\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults, useKeychain: false)
        settings.musicProvider = source
        let youtube = Shelf(.youtubeMusic), voice = Voice(), server = FakeOpenAI.start(replies)
        let account = ChatGPTAccount.fake(server, defaults: defaults)
        await account.signIn()
        XCTAssertEqual(account.stage, .signedIn)
        let app = MaiOrchestrator(
            settings: settings, memory: TasteMemoryStore(inMemory: true),
            audioDirector: AudioDirector(), lyricsService: LyricsService(session: MockURLProtocol.makeSession()),
            sources: MusicSources([.youtubeMusic: youtube, .spotify: Shelf(.spotify), .appleMusic: Shelf(.appleMusic)], accounts: accounts),
            onDeviceAgent: LocalHeuristicAgent(), chatGPT: account,
            cloudAgent: CloudAPIAgent(apiKeyProvider: { "" }, chatGPT: account, terms: { await MainActor.run { settings.musicProvider.service.terms } },
                                      responses: OpenAIResponses(session: server.session)),
            systemVoice: voice, cloudVoice: voice
        )
        return (app, server, youtube, voice)
    }

    private func say(_ words: String, to app: MaiOrchestrator) async {
        app.send(.submitSteering(words))
        await app.waitForCurrentAction()
    }

    private func play(_ song: Track, next: Bool = false, in app: MaiOrchestrator) async {
        app.send(.play(song, next: next))
        await app.waitForCurrentAction()
    }

    private func hurt(on kind: MusicProviderKind = .youtubeMusic) -> Track { .fixture(id: "hurt", title: "Hurt", artist: "Johnny Cash", provider: kind) }

    // MARK: - What it may do

    func testNothingFromASentenceThatAsksForPrivacyIsWrittenDown() async {
        let (app, _, _, voice) = await makeApp([.perform(.remember, "blue shoes"), .perform(.privateOn)])
        await say("just between you and me, I love blue shoes", to: app)
        XCTAssertTrue(app.memory.isPrivate)
        XCTAssertTrue(app.memory.notes.isEmpty)
        XCTAssertEqual(voice.lines, ["Okay, this stays between us. I won’t remember any of it."])
    }

    /// A model that misunderstands can't take somebody's music away for good.
    func testNobodyIsBlockedUnlessTheListenerAskedForIt() async {
        for said in ["play something calm", "Coldplay"] {
            let (app, _, _, _) = await makeApp([.perform(.block, "Coldplay"), .says("Done.")])
            await say(said, to: app)
            XCTAssertEqual(app.memory.bannedArtists(), [], said)
        }
        let (app, _, _, _) = await makeApp([.perform(.block, "Coldplay"), .says("Done.")])
        await say("I never want to hear Coldplay again", to: app)
        XCTAssertEqual(app.memory.bannedArtists(), ["Coldplay"])
    }

    /// As a note it would sit in the profile, and Coldplay would play.
    func testHatingSomebodyIsMoreThanANote() async {
        let (app, _, _, _) = await makeApp([.perform(.remember, "I hate Coldplay"), .says("Done.")])
        await say("I hate Coldplay", to: app)
        XCTAssertEqual(app.memory.bannedArtists().map { $0.lowercased() }, ["coldplay"])
        XCTAssertEqual(app.memory.notes, [])
    }

    /// The model has one tool for “not tonight” and one for “never”, and both know that jazz is a kind of music.
    func testAModelCanLeaveOutAStyle() async {
        for (action, said) in [(DJAction.exclude, "no jazz tonight"), (.block, "never play jazz")] {
            let (app, _, _, _) = await makeApp([.perform(action, "jazz"), .says("Done.")])
            await play(.fixture(id: "so", title: "So What", artist: "Miles Davis"), in: app)
            await say(said, to: app)
            XCTAssertEqual(app.memory.bannedArtists(), ["jazz"], said)
            XCTAssertEqual(app.memory.blocked, action == .block ? ["jazz"] : [], said)
            XCTAssertNotEqual(app.currentTrack?.artist, "Miles Davis", said)
        }
    }

    func testASongStaysWhenNothingIsFoundToReplaceIt() async {
        let (app, _, _, voice) = await makeApp([.perform(.swap, "Retrograde|Xyzzy"), .says("Done.")])
        await play(hurt(), in: app)
        await play(retro, next: true, in: app)
        await say("swap Retrograde for Xyzzy", to: app)
        XCTAssertEqual(app.upcomingQueue.first?.id, "retro")
        XCTAssertEqual(voice.lines.last, "I couldn’t find that, so Retrograde stays.")
    }

    func testTakingItBackIsAboutWhatWasJustWrittenDown() async {
        let (app, _, _, voice) = await makeApp([.perform(.remember, "I love techno"), .says("Done."), .perform(.undo), .says("Done.")])
        await play(hurt(), in: app)
        await say("I love techno", to: app)
        XCTAssertEqual(app.memory.notes.map(\.text), ["I love techno"])
        await say("oh, scrap that", to: app)
        XCTAssertTrue(app.memory.notes.isEmpty)
        XCTAssertEqual(voice.lines.last, "Okay, forgotten.")
        XCTAssertEqual(app.currentTrack?.id, "hurt")
    }

    func testTheSongBeforeIsTheOneBefore() async {
        let (app, _, _, voice) = await makeApp([.perform(.about, "previous"), .says("Done.")])
        await play(hurt(), in: app)
        await play(retro, in: app)
        await say("what was on just now?", to: app)
        XCTAssertEqual(voice.lines.last, "That was Hurt, by Johnny Cash.")
    }

    // MARK: - One after the other

    func testAnOldTurnThatEndsLateLeavesTheNewOneAlone() async {
        let (app, _, shelf, _) = await makeApp([
            .calls([("search_catalog", #"{"query":"old"}"#)]), .calls([("search_catalog", #"{"query":"new"}"#)]),
            .perform(.play, "Hurt by Johnny Cash"), .says("Done.")
        ])
        let old = SlowStep(), new = SlowStep()
        await shelf.hold("old", old)
        await shelf.hold("new", new)
        app.send(.submitSteering("Something for the drive home"))
        await old.start()
        app.send(.submitSteering("Pick a song for a rainy afternoon"))
        await new.start()
        await old.end()
        await new.end()
        await app.waitForCurrentAction()
        XCTAssertEqual(app.currentTrack?.id, "hurt", "What the model chose for the second request")
    }

    // MARK: - Languages and services

    func testAnAnswerInDanishIsOnlyWritten() async {
        let answer = "Den er skrevet i mol, og teksten handler om at miste nogen."
        let (app, _, _, voice) = await makeApp([.says(answer), .says("It is in a minor key.")])
        await play(hurt(), in: app)
        app.send(.toggleKeyboardSteer)
        await app.waitForCurrentAction()
        await say("Hvorfor er den her sang så trist?", to: app)
        XCTAssertEqual(voice.lines, [], "The voice only speaks English")
        XCTAssertEqual(app.conversation?.reply, answer)
        await say("Why is this song so sad?", to: app)
        XCTAssertEqual(voice.lines, ["It is in a minor key."])
    }

    /// Spotify's songs may not reach a model. What was said about them there doesn't either, once another service plays.
    func testWhatWasSaidAtOneServiceStaysThere() async {
        let (app, server, _, _) = await makeApp([.says("Hurt is about regret."), .says("Lima.")], from: .spotify)
        await play(hurt(on: .spotify), in: app)
        await say("What’s this one about?", to: app)
        app.send(.switchProvider(.youtubeMusic))
        await say("What’s the capital of Peru?", to: app)
        let sent = server.seen("/responses").compactMap { $0.body?["input"]?.list.first?["content"]?.text }
        XCTAssertEqual(sent.count, 2)
        XCTAssertFalse(sent.last?.contains("Hurt") == true || sent.last?.contains("this one about") == true, sent.last ?? "")
    }

    func testConnectingAnAccountLeavesASongFromElsewhereAlone() async {
        for isPlaying in [true, false] {
            let gate = AppleMusicAccount.Gate(permission: { .authorized }, ask: { .authorized }, subscription: { (true, true) })
            let account = AppleMusicAccount(gate: gate, defaults: UserDefaults(suiteName: "mai.connecting.\(UUID().uuidString)")!)
            let (app, _, _, _) = await makeApp(accounts: [.appleMusic: account])
            if isPlaying { await play(hurt(), in: app) }
            await app.connect(.appleMusic)
            await app.waitForCurrentAction()
            XCTAssertEqual(app.currentTrack?.id, isPlaying ? "hurt" : nil)
            XCTAssertEqual(app.settings.musicProvider, isPlaying ? .youtubeMusic : .appleMusic)
        }
    }
}
