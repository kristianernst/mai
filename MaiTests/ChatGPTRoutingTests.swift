import struct MusicKit.MusicAuthorization
import XCTest
@testable import Mai

private actor Shelf: MusicProvider {
    let kind: MusicProviderKind
    init(_ kind: MusicProviderKind) { self.kind = kind }
    private(set) var starts: [[String]] = []
    var plays: Int { starts.count }
    private(set) var saved: [String] = []
    func savePlaylist(_ name: String, of tracks: [Track]) async throws -> Bool {
        saved.append(name)
        return true
    }
    private var now: Track?
    private var playing = false
    private var credits = SongCredits()
    func set(_ credits: SongCredits) { self.credits = credits }
    func fetchCredits(for track: Track) async throws -> SongCredits? { credits }
    var isConnected: Bool { true }
    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) { ([], []) }
    private var onSearch: (@Sendable () async throws -> Void)?
    func holdSearch(_ body: @escaping @Sendable () async throws -> Void) { onSearch = body }
    func searchTracks(query: String, limit: Int) async throws -> [Track] {
        if query == "hold" { try await onSearch?() }
        return query.lowercased().contains("hurt") ? [.fixture(id: "hurt", title: "Hurt", artist: "Johnny Cash", provider: kind)] : (1...4).map { .fixture(id: "\(query)-\($0)", title: "Song \($0)", artist: query, provider: kind) }
    }
    func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { [] }
    func playSet(tracks: [Track]) async throws { starts.append(tracks.map(\.id)); now = tracks.first; playing = true }
    func enqueue(track: Track) async throws {}
    func pause() async throws { playing = false }
    func resume() async throws { playing = true }
    func stop() async { now = nil; playing = false }
    func seek(to seconds: Double) async throws {}
    func currentPlayback() async throws -> PlaybackSnapshot {
        PlaybackSnapshot(currentTrack: now, isPlaying: playing, elapsedSeconds: 30, durationSeconds: 210)
    }
}

private final class Voice: VoiceOutputEngine, @unchecked Sendable {
    private let lock = NSLock()
    private var spoken: [String] = []
    var lines: [String] { lock.withLock { spoken } }
    func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws { lock.withLock { spoken.append(text) } }
    func stopSpeaking() async {}
}

@MainActor
private final class AppleAccess {
    var permission = MusicAuthorization.Status.notDetermined
    private(set) var prompts = 0
    var canPlay = true

    func account() -> AppleMusicAccount {
        let gate = AppleMusicAccount.Gate(permission: { self.permission }, ask: {
            self.prompts += 1
            if self.permission == .notDetermined { self.permission = .denied }
            return self.permission
        }, subscription: { (self.canPlay, true) })
        return AppleMusicAccount(gate: gate, defaults: UserDefaults(suiteName: "mai.access.\(UUID().uuidString)")!)
    }
}

@MainActor
final class ChatGPTRoutingTests: XCTestCase {
    private static let questions = [
        "What’s in the news?", "What is 17 times 23?", "Any concerts nearby?",
        "Why is this song so sad?", "Who plays the drums here?", "What’s a good wine with the pasta?", "Who wrote this?", "What’s this song about?",
        "What does this song mean?", "Is this band still together?", "How old is the singer?", "What’s the capital of France?", "How tall is the Eiffel Tower?",
        "When did the Berlin Wall fall?", "Who won the World Cup in 1998?", "How long should I cook an egg?", "Why do sad songs feel good?", "What key is this in?",
        "Is he still alive?", "Where are they from?", "Tell me a joke", "What’s the weather like?", "Who sampled this?", "Was this in a movie?", "Did he write it himself?",
        "What’s jazz?", "Who invented hip hop?", "What’s the best Beatles album?", "Which instrument is that?", "How do you say cheers in Italian?",
        "Hvorfor er den her sang så trist?", "Hvem spiller trommer her?", "Hvad handler sangen om?", "Hvilken vin passer til pasta?", "Er han stadig i live?", "Hvad er hovedstaden i Peru?",
        "Why is it so slow?", "Is this jazz?", "Is this from the eighties?", "What makes this song so happy?", "Who is the guitarist?", "Who produced this?",
        "What instrument is playing the melody?", "Is this a cover?", "How many albums did he make?", "What’s the difference between house and techno?",
        "Why is jazz called jazz?", "Who’s the best rapper alive?", "When is the next Roskilde festival?", "Is Adele touring this year?", "What does lo-fi mean?",
        "Who is singing in the background?", "What tempo is this?", "Why did they break up?", "How do I make espresso?", "What time is it in Tokyo?",
        "Is this song about drugs?", "What chords are these?", "What’s a good book for the summer?", "How far is the moon?", "Who was Miles Davis?",
        "Tell me about Miles Davis", "Explain the lyrics", "What happened to the drummer?", "Does he play the guitar himself?", "Do you like this song?",
        "How was your day?", "What can you do?", "Are you a real person?", "Can you tell me who the bassist is?", "Hvorfor er den så langsom?", "Hvor kommer de fra?",
        "Hvem har skrevet den?", "Er det her jazz?", "Fortæl mig om Miles Davis", "Hvor gammel er sangeren?", "Hvad betyder lo-fi?", "Hvem er guitaristen?"
    ]

    private func makeApp(_ replies: [FakeOpenAI.Reply], signedIn: Bool = true, key: String = "",
                         source: MusicProviderKind = .youtubeMusic, apple: AppleMusicAccount? = nil) async -> (MaiOrchestrator, FakeOpenAI, Shelf, Voice) {
        let defaults = UserDefaults(suiteName: "mai.routing.\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults, useKeychain: false)
        settings.musicProvider = source
        settings.talksBetweenSongs = false
        settings.cloudAPIKey = key
        let shelf = Shelf(source), voice = Voice(), server = FakeOpenAI.start(replies)
        let sources = apple.map { MusicSources([source: shelf], accounts: [source: $0]) } ?? MusicSources(shelf)
        let account = ChatGPTAccount.fake(server, defaults: defaults)
        if signedIn { await account.signIn(); XCTAssertEqual(account.stage, .signedIn) }
        let cloud = CloudAPIAgent(apiKeyProvider: { await MainActor.run { settings.cloudAPIKey } }, chatGPT: account, terms: { source.service.terms },
                                  responses: OpenAIResponses(session: server.session))
        let app = MaiOrchestrator(
            settings: settings, memory: TasteMemoryStore(inMemory: true),
            audioDirector: AudioDirector(), lyricsService: LyricsService(session: MockURLProtocol.makeSession()),
            sources: sources, onDeviceAgent: LocalHeuristicAgent(), chatGPT: account,
            cloudAgent: cloud, systemVoice: voice, cloudVoice: voice
        )
        return (app, server, shelf, voice)
    }

    private func say(_ words: String, to app: MaiOrchestrator) async {
        app.send(.submitSteering(words))
        await app.waitForCurrentAction()
    }

    private func inputs(_ server: FakeOpenAI) -> [String] {
        server.seen("/responses").compactMap { $0.body?["input"]?.list.first?["content"]?.text }
    }

    private func startSong(_ app: MaiOrchestrator, source: MusicProviderKind = .youtubeMusic) async {
        app.send(.play(.fixture(id: "hurt", title: "Hurt", artist: "Johnny Cash", provider: source), next: false))
        await app.waitForCurrentAction()
        XCTAssertEqual(app.currentTrack?.id, "hurt")
    }

    func testConnectingAppleMusicResumesTheSongPiChoseOnce() async {
        let access = AppleAccess()
        let (app, server, shelf, _) = await makeApp([.perform(.play, "Hurt by Johnny Cash"), .says("Done.")],
                                                     source: .appleMusic, apple: access.account())
        let request = "Pick a song for a rainy afternoon"
        await say(request, to: app)
        XCTAssertEqual(access.prompts, 1)
        XCTAssertNotNil(app.bridgeRecovery)
        XCTAssertEqual(server.seen("/responses").count, 2)

        app.send(.scenePhaseChanged(.inactive))
        app.send(.scenePhaseChanged(.active))
        await app.waitForCurrentAction()
        let blocked = await shelf.starts
        XCTAssertTrue(blocked.isEmpty)
        XCTAssertEqual(access.prompts, 1)
        XCTAssertNotNil(app.bridgeRecovery)
        XCTAssertEqual(server.seen("/responses").count, 2)

        access.permission = .authorized
        await app.connect(.appleMusic)
        await app.waitForCurrentAction()
        let starts = await shelf.starts
        XCTAssertEqual(starts, [["hurt"]])
        XCTAssertEqual(app.currentTrack?.id, "hurt")
        XCTAssertNil(app.bridgeRecovery)
        XCTAssertEqual(app.history.exchanges.filter { $0.said == request }.count, 1)
        XCTAssertEqual(server.seen("/responses").count, 2)
    }

    func testRetryKeepsTheExactSetPiChose() async {
        let access = AppleAccess()
        let (app, server, shelf, voice) = await makeApp([
            .calls([("search_catalog", #"{"query":"Blue Maps"}"#)]),
            .calls([("put_songs", #"{"songs":["3","1","2"],"place":"now"}"#)]),
            .says("Done.")
        ], source: .appleMusic, apple: access.account())
        app.settings.talksBetweenSongs = true
        await say("Choose three songs by Blue Maps", to: app)
        let blocked = await shelf.starts
        XCTAssertTrue(blocked.isEmpty)
        XCTAssertTrue(voice.lines.isEmpty, "Save the introduction until the music can start")
        XCTAssertNotNil(app.bridgeRecovery)
        XCTAssertEqual(server.seen("/responses").count, 3)

        app.audioDirector.onRemotePause?()
        XCTAssertNotNil(app.bridgeRecovery, "Unplugging headphones while idle must keep the selection")
        access.permission = .authorized
        app.send(.retryBridge)
        app.send(.retryBridge)
        await app.waitForCurrentAction()
        let starts = await shelf.starts
        XCTAssertEqual(starts, [["Blue Maps-3", "Blue Maps-1", "Blue Maps-2"]])
        XCTAssertEqual(app.upcomingQueue.map(\.id), ["Blue Maps-1", "Blue Maps-2"])
        XCTAssertNil(app.bridgeRecovery)
        XCTAssertEqual(server.seen("/responses").count, 3)
    }

    func testLapsedSubscriptionKeepsThePausedSongAndTheNextRequest() async {
        let access = AppleAccess()
        access.permission = .authorized
        let account = access.account()
        let (app, server, shelf, _) = await makeApp([.perform(.play, "Hurt by Johnny Cash"), .says("Done.")],
                                                     source: .appleMusic, apple: account)
        app.send(.play(.fixture(id: "old", provider: .appleMusic), next: false))
        await app.waitForCurrentAction()
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .paused)
        access.canPlay = false
        await account.refresh()
        await say("Play something else", to: app)
        XCTAssertEqual(app.state, .paused)
        XCTAssertNotNil(app.bridgeRecovery)
        XCTAssertEqual(account.stage, .noSubscription(canSubscribe: true))
        let before = await shelf.starts
        XCTAssertEqual(before, [["old"]])
        access.canPlay = true
        app.send(.scenePhaseChanged(.inactive))
        app.send(.scenePhaseChanged(.active))
        await app.waitForCurrentAction()
        let after = await shelf.starts
        XCTAssertEqual(after, [["old"], ["hurt"]])
        XCTAssertNil(app.bridgeRecovery)
        XCTAssertEqual(server.seen("/responses").count, 2)
    }

    func testAnImmediateScheduledRequestDoesNotReturnToPiAfterSettings() async {
        let access = AppleAccess()
        let both = "something calm now and in half an hour something for the party"
        let (app, server, _, _) = await makeApp([.perform(.schedule, both), .says("Done.")],
                                                source: .appleMusic, apple: access.account())
        await say(both, to: app)
        XCTAssertNotNil(app.bridgeRecovery)
        access.permission = .authorized
        app.send(.scenePhaseChanged(.inactive))
        app.send(.scenePhaseChanged(.active))
        await app.waitForCurrentAction()
        XCTAssertNil(app.bridgeRecovery)
        XCTAssertEqual(access.prompts, 1)
        XCTAssertEqual(server.seen("/responses").count, 2)
    }

    func testPermissionDoesNotLoseTheLocalStopTime() async {
        let access = AppleAccess()
        let (app, server, _, _) = await makeApp([], signedIn: false, source: .appleMusic, apple: access.account())
        await say("play Hurt by Johnny Cash for 20 minutes", to: app)
        XCTAssertNotNil(app.bridgeRecovery)
        access.permission = .authorized
        await app.connect(.appleMusic)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.currentTrack?.id, "hurt")
        XCTAssertNotNil(app.stopsAt)
        XCTAssertTrue(server.seen("/responses").isEmpty)
    }

    func testAppleMusicCannotResumeADismissedOrReplacedRequest() async {
        for dismiss in [true, false] {
            let access = AppleAccess()
            let (app, server, shelf, _) = await makeApp([.perform(.play, "Hurt by Johnny Cash"), .says("Done."), .says("Paris.")],
                                                         source: .appleMusic, apple: access.account())
            await say("Pick one for tonight", to: app)
            XCTAssertNotNil(app.bridgeRecovery)
            if dismiss { app.send(.dismissBridge) }
            else { await say("What’s the capital of France?", to: app) }
            XCTAssertNil(app.bridgeRecovery)
            access.permission = .authorized
            await app.connect(.appleMusic)
            app.send(.retryBridge)
            await app.waitForCurrentAction()
            let starts = await shelf.starts
            XCTAssertTrue(starts.isEmpty)
            XCTAssertNil(app.currentTrack)
            XCTAssertEqual(server.seen("/responses").count, dismiss ? 2 : 3)
        }
    }

    func testSignedOutAnUncachedSongStillNeedsAppleMusicPermission() async {
        let access = AppleAccess()
        let (app, server, shelf, _) = await makeApp([], signedIn: false, source: .appleMusic, apple: access.account())
        await say("play Hurt by Johnny Cash", to: app)
        let blocked = await shelf.starts
        XCTAssertTrue(blocked.isEmpty)
        XCTAssertEqual(access.prompts, 1)
        XCTAssertNotNil(app.bridgeRecovery)
        access.permission = .authorized
        await app.connect(.appleMusic)
        await app.waitForCurrentAction()
        let starts = await shelf.starts
        XCTAssertEqual(starts, [["hurt"]])
        XCTAssertNil(app.bridgeRecovery)
        XCTAssertTrue(server.seen("/responses").isEmpty)
    }

    func testAQuestionIsAnsweredAndTheSongPlaysOn() async {
        let (app, server, shelf, voice) = await makeApp(Array(repeating: .says("An answer."), count: Self.questions.count))
        await startSong(app)
        for question in Self.questions {
            await say(question, to: app)
            XCTAssertTrue(inputs(server).last?.hasSuffix(question) == true, question)
            XCTAssertEqual(voice.lines.last, "An answer.", question)
            XCTAssertEqual(app.currentTrack?.id, "hurt", question)
        }
        let starts = await shelf.plays
        XCTAssertEqual(starts, 1)
        XCTAssertEqual(server.seen("/responses").count, Self.questions.count)
    }

    /// Reuse Pi’s scripted actions, but let the real app look up, validate and apply each one.
    func testPiReplayChecksTheQueueAfterEachTurn() async throws {
        struct Trace: Decodable {
            struct Step: Decodable { let name: String, args: JSON }
            struct Turn: Decodable { let listener: String, steps: [Step], expected: [String], reviewOnly: Bool }
            let source: String, model: String, version: Int, turns: [Turn]
        }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let trace = try JSONDecoder().decode(Trace.self, from: Data(contentsOf: root.appending(path: "research/agent/pi.json")))
        XCTAssertEqual(trace.version, 1)
        XCTAssertEqual(trace.source, "synthetic")
        XCTAssertEqual(trace.model, "faux")
        XCTAssertEqual(trace.turns.map(\.reviewOnly), [false, false, true])
        var replies: [FakeOpenAI.Reply] = []
        for turn in trace.turns {
            for step in turn.steps {
                let arguments = try JSONEncoder().encode(step.args)
                replies.append(.calls([(step.name, String(decoding: arguments, as: UTF8.self))]))
            }
            replies.append(.says("Finished."))
        }
        let (app, server, _, _) = await makeApp(replies)
        for turn in trace.turns {
            await say(turn.listener, to: app)
            await app.waitForOrders()
            XCTAssertEqual(([app.currentTrack].compactMap { $0 } + app.upcomingQueue).map(\.id), turn.expected, turn.listener)
            XCTAssertEqual(app.state, .playing)
        }
        XCTAssertEqual(inputs(server).count, replies.count)
        XCTAssertEqual(server.seen("/responses").last?.body?["input"]?.list.last?["output"], "That call needs other arguments.")
    }

    func testEvenASingleWordWaitsForTheModel() async {
        let requests = ["play Hurt by Johnny Cash", "what song is this?", "what album is this from?", "how long is this?", "what’s next?",
                        "something slower", "skip", "stop in 30 minutes", "play some jazz", "turn it down", "I love this song",
                        "what was that song I played yesterday?", "more like this", "næste", "pause", "🔥🎸", "don’t skip it"]
        let (app, server, shelf, _) = await makeApp(Array(repeating: .says("Did you mean the title?"), count: requests.count))
        await startSong(app)
        for words in requests { await say(words, to: app) }
        XCTAssertEqual(inputs(server).count, requests.count)
        for (input, words) in zip(inputs(server), requests) { XCTAssertTrue(input.hasSuffix(words), words) }
        let starts = await shelf.plays
        XCTAssertEqual(starts, 1)
        XCTAssertNil(app.stopsAt)
        XCTAssertFalse(app.isCurrentTrackLoved)
        XCTAssertEqual(app.state, .playing)
    }

    func testTheToolChoosesTheActionAndButtonsAndShortcutsStayDirect() async {
        let (app, server, _, _) = await makeApp([.perform(.pause), .says("Done.")])
        await startSong(app)
        app.send(.loveCurrentTrack)
        XCTAssertTrue(app.isCurrentTrackLoved)
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .paused)
        app.send(.shortcut(.resume, ""))
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .playing)
        XCTAssertTrue(inputs(server).isEmpty)
        await say("Could the room have a moment to breathe?", to: app)
        XCTAssertEqual(app.state, .paused)
        XCTAssertEqual(inputs(server).count, 2)
    }

    func testAnInterruptedCloudTurnHandsTheSameRequestToThePhoneWithoutApplyingItsDraft() async {
        let limit = FakeOpenAI.Reply.refuses(429, #"{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}"#)
        for (name, end) in [("a limit", limit), ("the connection", .breaks(nil)), ("half an answer", .breaks(#"{"type":"response.output_item.done","item":{"type":"message","content":[{"type":"output_text","text":"Do"}]}}"#))] {
            let (app, server, _, _) = await makeApp([.perform(.likeSong), end])
            await startSong(app)
            await say("pause", to: app)
            XCTAssertEqual(inputs(server).count, 2, name)
            XCTAssertTrue(inputs(server).allSatisfy { $0.hasSuffix("pause") }, name)
            XCTAssertFalse(app.isCurrentTrackLoved, name)
            XCTAssertEqual(app.state, .paused, name)
        }
    }

    func testAKeyAloneAlsoLetsTheModelDecide() async {
        let (app, server, _, _) = await makeApp([.says("I’ll let it play.")], signedIn: false, key: "sk-test", source: .spotify)
        await startSong(app, source: .spotify)
        await say("pause", to: app)
        XCTAssertEqual(server.seen("/responses").map(\.token), ["sk-test"])
        XCTAssertTrue(inputs(server).first?.hasSuffix("pause") == true)
        XCTAssertFalse(inputs(server).joined().contains("Hurt"))
        XCTAssertEqual(app.state, .playing)
    }

    func testAPrivateSessionSendsNothingToTheCloud() async {
        for (signedIn, key) in [(true, ""), (false, "sk-test"), (true, "sk-test")] {
            let (app, server, _, _) = await makeApp([], signedIn: signedIn, key: key)
            await say("private session", to: app)
            XCTAssertTrue(app.memory.isPrivate)
            for words in ["Why is the sky blue?", "something my dad would like"] { await say(words, to: app) }
            await say("play Hurt by Johnny Cash", to: app)
            XCTAssertEqual(app.currentTrack?.id, "hurt")
            XCTAssertTrue(server.seen("/responses").isEmpty)
        }
    }

    func testWhatWasSaidInPrivateStaysThereAfterwards() async {
        let (app, server, _, _) = await makeApp([.says("One."), .says("Two.")])
        await say("Why is the sky blue?", to: app)
        await say("private session", to: app)
        await say("Why is my secret plan so good?", to: app)
        await say("end private session", to: app)
        XCTAssertFalse(app.memory.isPrivate)
        await say("What is the moon made of?", to: app)
        let sent = inputs(server)
        XCTAssertEqual(sent.count, 2)
        XCTAssertTrue(sent.first?.contains("sky blue") == true && sent.last?.contains("the moon") == true)
        XCTAssertFalse(sent.contains { $0.contains("secret plan") })
    }

    func testARequestThatAsksForPrivacyStaysOnThePhone() async {
        let (app, server, _, _) = await makeApp([.says("Tomorrow.")])
        await say("play Hurt by Johnny Cash, but don’t remember it", to: app)
        XCTAssertTrue(app.memory.isPrivate)
        XCTAssertEqual(app.currentTrack?.id, "hurt")
        XCTAssertTrue(server.seen("/responses").isEmpty)
        await say("end private session", to: app)
        XCTAssertFalse(app.memory.isPrivate)
        await say("When is the next show?", to: app)
        XCTAssertEqual(inputs(server).count, 1)
        let sent = inputs(server).joined()
        XCTAssertFalse(sent.contains("Hurt") || sent.contains("Johnny Cash") || sent.contains("remember it"))
    }

    func testAPrivateControlNeverLeavesThePhone() async {
        let (app, server, _, _) = await makeApp([], signedIn: false, key: "sk-test")
        await startSong(app)
        await say("pause in private", to: app)
        XCTAssertEqual(app.state, .paused)
        XCTAssertTrue(app.memory.isPrivate)
        XCTAssertTrue(inputs(server).isEmpty)
    }

    func testPrivacyAppliesToTheWholeRequest() async {
        for words in ["Start a private session and play Hurt by Johnny Cash", "Play Hurt by Johnny Cash, but don’t remember it?"] {
            let (app, server, _, _) = await makeApp([])
            await say(words, to: app)
            XCTAssertTrue(app.memory.isPrivate, words)
            XCTAssertEqual(app.currentTrack?.id, "hurt", words)
            XCTAssertTrue(inputs(server).isEmpty)
        }
    }

    func testAnUnrequestedPlaylistCannotBeSaved() async {
        let (app, _, shelf, _) = await makeApp([
            .perform(.savePlaylist, "Invented"), .says("Done."),
            .perform(.savePlaylist, "Dinner"), .says("Done."),
            .perform(.savePlaylist, "Dinner"), .says("Done.")
        ], source: .appleMusic)
        await startSong(app, source: .appleMusic)
        await say("pause", to: app)
        await say("Don’t save this playlist as Dinner", to: app)
        await say("Save the queue as a playlist called Dinner", to: app)
        let names = await shelf.saved
        XCTAssertEqual(names, ["Dinner"])
    }

    func testOnlyConnectedListenerTurnsCanBecomeContext() async {
        let (app, server, _, _) = await makeApp([.says("Tomorrow.")], signedIn: false)
        await say("play Hurt by Johnny Cash", to: app)
        XCTAssertEqual(app.currentTrack?.id, "hurt")
        app.settings.cloudAPIKey = "sk-test"
        await say("When is the next show?", to: app)
        XCTAssertEqual(inputs(server).count, 1)
        XCTAssertFalse(inputs(server).joined().contains("Johnny Cash"))
    }

    func testARejectedToolDoesNotRunTheWordsAsALocalCommand() async {
        let (app, server, _, _) = await makeApp([.calls([("perform", #"{"action":"pause","value":42}"#)]), .says("Try again.")])
        await startSong(app)
        await say("pause", to: app)
        XCTAssertEqual(inputs(server).count, 2)
        XCTAssertEqual(server.seen("/responses").last?.body?["input"]?.list.last?["output"], "That call needs other arguments.")
        XCTAssertEqual(app.state, .playing)
    }

    func testADeviceReplyCannotReplaceACloudAnswerInTheNextPrompt() async {
        let (app, server, _, _) = await makeApp([.says("Lima."), .says("Santiago.")], source: .appleMusic)
        await startSong(app, source: .appleMusic)
        await say("The capital of Peru?", to: app)
        app.settings.talksBetweenSongs = true
        app.send(.recall(.dismiss))
        await app.waitForCurrentAction()
        await say("And Chile?", to: app)
        let request = inputs(server).last ?? ""
        XCTAssertTrue(request.contains("Lima."))
        XCTAssertFalse(request.contains("Johnny Cash"))
        XCTAssertFalse(request.contains("Hurt"))
    }

    func testChangingPrivacyCancelsAnUnfinishedTurn() async {
        let (app, server, shelf, _) = await makeApp([
            .perform(.remember, "blue shoes"), .calls([("search_catalog", #"{"query":"hold"}"#)]), .says("Done.")
        ])
        let running = expectation(description: "The agent is waiting on the catalogue")
        let cancelled = expectation(description: "The search was cancelled")
        await shelf.holdSearch {
            running.fulfill()
            do { try await Task.sleep(for: .seconds(10)) }
            catch is CancellationError { cancelled.fulfill(); throw CancellationError() }
        }
        app.send(.submitSteering("I like blue shoes"))
        await fulfillment(of: [running], timeout: 3)
        app.setPrivate(true)
        app.setPrivate(false)
        await fulfillment(of: [cancelled], timeout: 3)
        await app.waitForCurrentAction()
        XCTAssertEqual(inputs(server).count, 2)
        XCTAssertTrue(app.history.exchanges.isEmpty)
        XCTAssertFalse(app.memory.snapshot(recentFromProvider: [], likedFromProvider: []).preferenceNotes.contains("blue shoes"))
        XCTAssertEqual(app.state, .idle)
    }

    func testTheModelCanAskForCreditsAndThePhoneReportsTheFacts() async {
        let (app, server, shelf, voice) = await makeApp([.perform(.about, "writer"), .says("I wrote it."), .says("I don’t know."), .perform(.about, "producer"), .says("Me.")])
        app.settings.talksBetweenSongs = true
        await shelf.set(SongCredits(writers: ["Trent Reznor"]))
        await startSong(app)
        await say("Who wrote this?", to: app)
        XCTAssertTrue(inputs(server).first?.hasSuffix("Who wrote this?") == true)
        XCTAssertEqual(voice.lines.last, "Trent Reznor wrote it.")
        await say("Who produced this?", to: app)
        XCTAssertTrue(inputs(server).last?.hasSuffix("Who produced this?") == true)
        XCTAssertEqual(app.history.exchanges.filter { $0.said == "Who produced this?" }.count, 1)
        await shelf.set(SongCredits(writers: ["Trent Reznor"], producers: ["Rick Rubin"]))
        await startSong(app)
        await say("And who produced it?", to: app)
        XCTAssertEqual(voice.lines.last, "Rick Rubin produced it.")
    }

    func testWithSpotifyOnlyTheListenersWordsTravel() async {
        let questions = ["Who produced this?", "What’s this song about?", "What key is this in?", "What’s the capital of France?"]
        let (app, server, _, _) = await makeApp(Array(repeating: .says("An answer."), count: questions.count), source: .spotify)
        await startSong(app, source: .spotify)
        for question in questions { await say(question, to: app) }
        XCTAssertEqual(inputs(server).count, questions.count)
        for (input, words) in zip(inputs(server), questions) {
            XCTAssertTrue(input.hasSuffix(words), words)
            XCTAssertFalse(input.contains("Hurt") || input.contains("Johnny Cash") || input.contains("An answer."))
        }
    }

    func testAShortWishWithAQuestionMarkCanStillStartMusic() async {
        let (app, server, _, _) = await makeApp([.perform(.play, "Hurt by Johnny Cash"), .says("Done.")])
        await say("something as slow as Hurt?", to: app)
        XCTAssertEqual(app.currentTrack?.id, "hurt")
        XCTAssertTrue(inputs(server).first?.hasSuffix("something as slow as Hurt?") == true)
    }

    func testTroubleNeverReachesChatGPT() async {
        for words in ["I want to end my life", "jeg har ikke lyst til at leve"] {
            let (app, server, _, _) = await makeApp([.says("An answer.")])
            app.queueAgent = { _, _, _ in XCTFail("Care comes before the phone model too") }
            await say(words, to: app)
            XCTAssertTrue(server.seen("/responses").isEmpty)
            app.queueAgent = nil
            await say("Why is the sky blue?", to: app)
            XCTAssertEqual(inputs(server).count, 1)
            XCTAssertTrue(inputs(server).first?.hasSuffix("Why is the sky blue?") == true)
            XCTAssertFalse(inputs(server).contains { $0.contains(words) })
            XCTAssertFalse(app.history.exchanges.contains { $0.said == words })
        }
    }

    func testSignedOutNothingChanges() async {
        let (app, server, _, _) = await makeApp([], signedIn: false)
        await say("play Hurt by Johnny Cash", to: app)
        XCTAssertEqual(app.currentTrack?.id, "hurt")
        await say("Why is this song so sad?", to: app)
        await say("pause", to: app)
        XCTAssertEqual(app.state, .paused)
        XCTAssertTrue(server.seen("/responses").isEmpty)
    }

    func testSignedOutAShortWishWithAQuestionMarkIsStillAWish() async {
        let (app, server, shelf, _) = await makeApp([], signedIn: false)
        await say("play Hurt by Johnny Cash", to: app)
        let before = await shelf.plays
        await say("a bit slower?", to: app)
        let after = await shelf.plays
        XCTAssertGreaterThan(after, before)
        XCTAssertTrue(server.seen("/responses").isEmpty)
    }

    func testSignedOutThePhoneStillAnswersFromTheCredits() async {
        let (app, server, shelf, voice) = await makeApp([], signedIn: false)
        app.settings.talksBetweenSongs = true
        await shelf.set(SongCredits(writers: ["Trent Reznor"]))
        await say("play Hurt by Johnny Cash", to: app)
        await say("Who wrote this?", to: app)
        XCTAssertEqual(voice.lines.last, "Trent Reznor wrote it.")
        XCTAssertTrue(server.seen("/responses").isEmpty)
    }

    func testAQuestionNeedsNoMusicAtAll() async {
        let access = AppleAccess()
        let (app, server, shelf, voice) = await makeApp([.says("Paris.")], source: .appleMusic, apple: access.account())
        await say("What’s the capital of France?", to: app)
        let starts = await shelf.starts
        XCTAssertTrue(starts.isEmpty)
        XCTAssertEqual(access.prompts, 0)
        XCTAssertNil(app.bridgeRecovery)
        XCTAssertEqual(inputs(server).count, 1)
        XCTAssertTrue(inputs(server).first?.hasSuffix("What’s the capital of France?") == true)
        XCTAssertEqual(voice.lines, ["Paris."])
        XCTAssertEqual(app.state, .idle)
    }
}
