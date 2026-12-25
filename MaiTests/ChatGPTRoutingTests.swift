import struct MusicKit.MusicAuthorization
import XCTest
@testable import Mai

private actor Shelf: MusicProvider {
    let kind: MusicProviderKind
    init(_ kind: MusicProviderKind) { self.kind = kind }
    private(set) var starts: [[String]] = []
    var plays: Int { starts.count }
    private(set) var searches: [String] = []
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
        searches.append(query)
        if query.contains("hold") { try await onSearch?() }
        if query.lowercased().contains("xyzzy") { return [] }
        if query.lowercased().contains("christmas") { return [.fixture(id: "last", title: "Last Christmas", artist: "Wham!", provider: kind), .fixture(id: "home", title: "Driving Home for Christmas", artist: "Chris Rea", provider: kind)] }
        return query.lowercased().contains("hurt") ? [.fixture(id: "hurt", title: "Hurt", artist: "Johnny Cash", provider: kind)] : (1...4).map { .fixture(id: "\(query)-\($0)", title: "Song \($0)", artist: query, provider: kind) }
    }
    func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { [] }
    private var isBroken = false
    func breakDown() { isBroken = true }
    func playSet(tracks: [Track]) async throws {
        if isBroken { throw MaiError.networkFailure("The music didn’t start.") }
        starts.append(tracks.map(\.id)); now = tracks.first; playing = true
    }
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
    private var spoken: [String] = [], length = Duration.zero
    var lines: [String] { lock.withLock { spoken } }
    func pause(for time: Duration) { lock.withLock { length = time } }
    func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws {
        try await Task.sleep(for: lock.withLock { spoken.append(text); return length })
    }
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

    /// With the keyboard open there's a place on the screen for what Juju only writes.
    private func type(_ words: String, to app: MaiOrchestrator) async {
        app.send(.toggleKeyboardSteer)
        await app.waitForCurrentAction()
        await say(words, to: app)
    }

    private func inputs(_ server: FakeOpenAI) -> [String] { server.seen("/responses").map(\.said) }
    private func talk(_ server: FakeOpenAI) -> [String] { server.seen("/responses").map(\.talk) }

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
        XCTAssertEqual(server.seen("/responses").last?.results, ["Ready."], "Nobody has looked yet, so it isn't told how many there are")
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
        XCTAssertTrue(server.seen("/responses").last?.results.last?.hasPrefix("Those numbers aren’t in a list from this request.") == true)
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

    // MARK: - What Juju says

    /// The owner's own words, on 25 December 2026. The answer was “I’m not sure what to change.”
    func testWhatTheyToldJujuAMomentAgoIsStillThere() async {
        let (app, server, _, voice) = await makeApp([
            .says("Good to know."), .perform(.play, "Hurt by Johnny Cash"), .says("Here you go."),
            .calls([("perform", #"{"action":"remember","value":"i really like soul and 90s hip hop"}"#)]), .says("Noted, soul and 90s hip hop.")
        ])
        app.settings.talksBetweenSongs = true
        for words in ["i really like soul and 90s hip hop", "play Hurt by Johnny Cash", "add that to your memories"] { await say(words, to: app) }
        let last = talk(server).last ?? ""
        XCTAssertEqual(inputs(server).last, "add that to your memories")
        XCTAssertTrue(last.contains("i really like soul and 90s hip hop") && last.contains("Good to know."), last)
        XCTAssertEqual(voice.lines.last, "Noted, soul and 90s hip hop.")
    }

    func testTheModelsWordsStandInForTheAppsOwn() async {
        let (app, server, _, voice) = await makeApp([.perform(.likeSong), .says("That one’s a keeper."), .perform(.likeSong), .says(""), .perform(.player, "stop 1800"), .says("Half an hour it is.")])
        app.settings.talksBetweenSongs = true
        await startSong(app)
        let before = voice.lines.count
        await say("oh I love this", to: app)
        XCTAssertTrue(app.isCurrentTrackLoved)
        XCTAssertEqual(voice.lines.dropFirst(before), ["That one’s a keeper."])
        await type("really, I do", to: app)
        XCTAssertEqual(app.history.last?.reply, "Added to your liked songs.", "Without a word from the model the app has its own")
        await say("stop in half an hour", to: app)
        XCTAssertNotNil(app.stopsAt)
        XCTAssertEqual(voice.lines.last, "Half an hour it is.")
        XCTAssertFalse(talk(server).joined().contains("Added to your liked songs."), "What the app says stays here")
    }

    /// They hear it. Talking about it would only stop the music.
    func testNobodyTalksAboutASkip() async {
        for action in [DJAction.skip, .pause, .louder, .restart] {
            for words in ["", ".", "I did it."] {
                let (app, server, _, voice) = await makeApp([.perform(action), .says(words)])
                app.settings.talksBetweenSongs = true
                app.audioDirector.setVolume(0.5)
                await startSong(app)
                app.send(.play(.fixture(id: "after", title: "After", artist: "Somebody", provider: .youtubeMusic), next: true))
                await app.waitForCurrentAction()
                let before = voice.lines.count
                await type("\(action.rawValue)", to: app)
                XCTAssertEqual(app.currentTrack?.id, action == .skip ? "after" : "hurt")
                XCTAssertEqual(Array(voice.lines.dropFirst(before)), [], "\(action) “\(words)”")
                XCTAssertEqual(app.history.last?.reply, words == "I did it." ? words : nil, "\(action) “\(words)”")
                XCTAssertEqual(app.state, action == .pause ? .paused : .playing, "\(action) “\(words)”")
                XCTAssertTrue(server.seen("/responses").last?.results.last?.contains("answer only “.”") == true, "\(action)")
            }
        }
    }

    /// Whatever the model makes of it, the app knows better.
    func testLouderThanLoudestDidNotHappen() async {
        let (app, _, _, _) = await makeApp([.perform(.louder), .says("Cranked it up!")])
        app.audioDirector.setVolume(1)
        await startSong(app)
        await type("louder", to: app)
        XCTAssertEqual(app.conversation?.reply, "That’s my loudest. The buttons on the side do the rest.")
    }

    /// “Pause, and how long do I boil an egg?” still gets its answer.
    func testAnAnswerBesideAPauseIsStillThere() async {
        let (app, _, _, _) = await makeApp([.perform(.pause), .says("About eight minutes.")])
        await startSong(app)
        await type("pause, and how long do I boil an egg?", to: app)
        XCTAssertEqual(app.state, .paused)
        XCTAssertEqual(app.conversation?.reply, "About eight minutes.")
    }

    func testTheModelOpensAndTheAppSaysWhichSong() async {
        for (words, isSpoken) in [("Something slow, then.", true), ("Så er der noget roligt til regnvejret.", false)] {
            let (app, server, _, voice) = await makeApp([.perform(.play, "Hurt"), .says(words)])
            app.settings.talksBetweenSongs = true
            await type("something for the rain", to: app)
            XCTAssertEqual(app.currentTrack?.id, "hurt")
            let line = app.history.last?.reply ?? ""
            XCTAssertTrue(line.hasPrefix(words) && line.contains("Hurt") && line.contains("Johnny Cash"), line)
            XCTAssertEqual(voice.lines, isSpoken ? [line] : [], "The voice only speaks English")
            if !isSpoken { XCTAssertEqual(line, words + " Hurt, Johnny Cash.", "Never two languages in one breath") }
            XCTAssertFalse(talk(server).joined().contains("Johnny Cash"))
            XCTAssertNotNil(app.chatGPT?.credit(for: line), "It says whose words these are")
        }
    }

    func testOneSentenceIsEnoughForTwoWishes() async {
        let (app, _, _, voice) = await makeApp([.perform(.play, "Hurt by Johnny Cash"), .perform(.remember, "I love slow songs"), .says("Slow it is, and I’ll keep that in mind.")])
        app.settings.talksBetweenSongs = true
        await say("play Hurt by Johnny Cash, I love slow songs", to: app)
        XCTAssertEqual(app.currentTrack?.id, "hurt")
        XCTAssertEqual(app.memory.notes.map(\.text), ["I love slow songs"])
        XCTAssertEqual(voice.lines.count, 1, "\(voice.lines)")
        XCTAssertTrue(voice.lines.first?.hasPrefix("Slow it is") == true)
        XCTAssertNil(app.bridgeRecovery)
    }

    func testAStartThatFailsIsNotCoveredUpByTheModel() async {
        let (app, _, shelf, _) = await makeApp([.perform(.addNext, "Xyzzy by Xyzzy"), .says("It’s up next."), .perform(.play, "Hurt by Johnny Cash"), .says("Here’s your song.")])
        await startSong(app)
        await type("queue Xyzzy by Xyzzy", to: app)
        XCTAssertTrue(app.conversation?.reply?.hasPrefix("Couldn’t find “Xyzzy”") == true, app.conversation?.reply ?? "")
        await shelf.breakDown()
        await type("play Hurt by Johnny Cash", to: app)
        XCTAssertTrue(app.conversation?.reply?.contains("The music didn’t start.") == true, app.conversation?.reply ?? "")
    }

    /// The model can only help when it reads what was wrong. Nothing in it is about their music.
    func testARefusedCallSaysWhatWouldWork() async {
        let calls: [(DJAction, String, String)] = [
            (.pause, "in 10 minutes", "use player"), (.pause, "in ten minutes", "use player"), (.skip, "two songs", "use player"), (.adjust, "lidt roligere", "plain English"), (.player, "stop soon", "stop 1800"), (.previous, "", "No song has played before"), (.louder, "", "buttons on the side"),
            (.app, "confetti", "Use one from the list"), (.swap, "Retrograde", "target | replacement"), (.remove, "Retrograde", "Nothing waiting matches"), (.play, "", "use mix"),
            (.timed, "jazz", "jazz until 23:00"), (.schedule, "jazz", "play jazz in half an hour"), (.game, "chess", "chairs and freeze"), (.limits, "nothing sad", "no limit the app can keep"),
            (.playYears, "year I was born", "Ask them"), (.savePlaylist, "Dinner", "Ask them whether"), (.privateOff, "", "no private session")
        ]
        for (action, value, hint) in calls {
            let (app, server, shelf, _) = await makeApp([.perform(action, value), .says("Which one?")], source: .appleMusic)
            await startSong(app, source: .appleMusic)
            await type("go on then", to: app)
            let read = server.seen("/responses").last?.results.last ?? ""
            XCTAssertTrue(read.contains(hint), "\(action): \(read)")
            XCTAssertFalse(read.contains("Hurt") || read.contains("Johnny Cash"), read)
            XCTAssertEqual(app.history.last?.reply, "Which one?", "\(action)")
            let starts = await shelf.plays
            XCTAssertEqual(starts, 1, "\(action) changed something")
            XCTAssertEqual(app.state, .playing)
        }
        let (app, server, _, _) = await makeApp([.perform(.skip), .perform(.likeSong), .says("There’s nothing on.")])
        await say("skip", to: app)
        XCTAssertEqual(server.seen("/responses").last?.results.filter { $0.contains("Nothing is playing") }.count, 2)
        XCTAssertNil(app.currentTrack)
    }

    // MARK: - One after the other

    private func lookUp(_ words: String) -> FakeOpenAI.Reply { .calls([("search_catalog", #"{"query":"\#(words)"}"#)]) }
    private func put(_ songs: String..., place: String) -> FakeOpenAI.Reply { .calls([("put_songs", #"{"songs":["\#(songs.joined(separator: #"",""#))"],"place":"\#(place)"}"#)]) }
    private func addSong(_ id: String, to app: MaiOrchestrator, source: MusicProviderKind = .youtubeMusic) async {
        app.send(.play(.fixture(id: id, title: "Title \(id)", artist: "Artist \(id)", provider: source), next: true))
        await app.waitForCurrentAction()
    }

    /// “I love this, play more Blue Maps” once put the heart on Blue Maps, and “stop that” stopped the new music.
    func testWhatTheModelDoesBeforeTheMusicIsAboutTheSongThatWasOn() async {
        let hurt = Track.fixture(id: "hurt", title: "Hurt", artist: "Johnny Cash", provider: .youtubeMusic)
        for action in [DJAction.likeSong, .dislike, .pause, .skip] {
            let (app, _, shelf, voice) = await makeApp([.perform(action), .perform(.playArtist, "Blue Maps"), .says("Blue Maps, then.")])
            app.settings.talksBetweenSongs = true
            await startSong(app)
            await addSong("waits", to: app)
            if action == .dislike { app.send(.loveCurrentTrack) }
            let before = voice.lines.count
            await say("that one, hm, play Blue Maps", to: app)
            let starts = await shelf.starts
            XCTAssertEqual(starts.count, 2, "\(action): \(starts)")
            XCTAssertEqual(app.currentTrack?.id, starts.last?.first, "\(action)")
            XCTAssertEqual(app.state, .playing, "\(action)")
            XCTAssertEqual(app.memory.isLoved(hurt), action == .likeSong, "\(action)")
            XCTAssertFalse(app.isCurrentTrackLoved, "\(action)")
            XCTAssertEqual(voice.lines.count, before + 1, "\(action): \(voice.lines)")
        }
    }

    /// “No jazz, and something by Blue Maps”: neither starts a mix of its own first, and what comes next isn't lost with the old queue.
    func testWhatComesBeforeTheMusicStartsNothingItself() async {
        for (action, value, waits) in [(DJAction.exclude, "jazz", 3), (.player, "stopAfter 3", 3), (.addNext, "Hurt by Johnny Cash", 4)] {
            let (app, _, shelf, _) = await makeApp([.perform(action, value), .perform(.playArtist, "Blue Maps"), .says("Blue Maps.")])
            if action == .addNext { await addSong("on", to: app) }
            for name in ["One", "Two", "Three"] { app.addHeart(.fixture(id: name, title: name, artist: "Band \(name)", provider: .youtubeMusic)) }
            await say("no jazz, hm, three by Blue Maps, and Hurt by Johnny Cash next", to: app)
            let starts = await shelf.starts
            XCTAssertEqual(starts.last?.count, 4, "\(action): \(starts)")
            XCTAssertEqual(starts.count, action == .addNext ? 2 : 1, "\(action): \(starts)")
            XCTAssertEqual(app.upcomingQueue.count, waits, "\(action)")
            XCTAssertEqual(app.upcomingQueue.first?.id == "hurt", action == .addNext, "\(action)")
            XCTAssertEqual(app.memory.leftOut, action == .exclude ? ["jazz"] : [])
        }
    }

    /// Apple Music waits until Juju has announced the music, and a tap in that time cancels the rest.
    func testATapWhileJujuTalksLosesNothingTheyWantedKeptOrForgotten() async {
        for (words, action) in [("Slow it is.", DJAction.remember), ("", .remember), ("Forgotten, and here’s something else.", .forget)] {
            let (app, _, _, voice) = await makeApp([.perform(.play, "Hurt by Johnny Cash"), .perform(action, "I love slow songs"), .says(words)], source: .appleMusic)
            app.settings.talksBetweenSongs = true
            if action == .forget { app.memory.addPreference("I love slow songs") }
            voice.pause(for: .seconds(5))
            app.send(.submitSteering("I love slow songs, play Hurt by Johnny Cash"))
            for _ in 0..<400 where voice.lines.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
            app.send(.next)
            XCTAssertEqual(app.memory.notes.map(\.text), action == .forget ? [] : ["I love slow songs"], words)
            XCTAssertEqual(voice.lines.count, 1, "\(voice.lines)")
            XCTAssertTrue(voice.lines.first?.hasPrefix(words.isEmpty ? "I’ll remember that. " : words) == true && voice.lines.first?.contains("Hurt") == true, "\(voice.lines)")
            app.setPrivate(true)
        }
    }

    /// In December every search brings up Christmas. What counts is what they say now, not what they said before.
    func testChristmasComesWhenTheyAskForItAndGoesWhenTheyHaveHadEnough() async {
        for place in ["now", "instead"] {
            let (app, server, _, _) = await makeApp([lookUp("christmas"), put("1", "2", place: "now"), .says("Ho ho ho."), lookUp("Blue Maps"), put("2", "3", place: place), .says("Blue Maps.")])
            await say("play some Christmas songs", to: app)
            XCTAssertEqual(([app.currentTrack].compactMap(\.self) + app.upcomingQueue).map(\.id), ["last", "home"], "\(server.seen("/responses").last?.results ?? [])")
            await say("enough of that, Blue Maps from here", to: app)
            XCTAssertEqual(([app.currentTrack].compactMap(\.self) + app.upcomingQueue).map(\.id), (place == "now" ? [] : ["last"]) + ["Blue Maps-1", "Blue Maps-2"])
        }
    }

    /// “Only women, then”, said Juju. “This one’s Hurt, by Johnny Cash.”
    func testALimitCountsForTheMusicOfTheSameTurn() async {
        for (song, place, starts) in [("hurt", "now", 2), ("hurt", "instead", 2), ("Adele", "instead", 1)] {
            let (app, server, shelf, _) = await makeApp([.perform(.limits, "only women"), lookUp("Adele"), put("Hurt by Johnny Cash", "2", "3", place: place), .says("Only women, then."), .perform(.limits, "any singer"), .breaks(nil)])
            app.send(.play(.fixture(id: song, title: "Title", artist: song == "hurt" ? "Johnny Cash" : song, provider: .youtubeMusic), next: false))
            await app.waitForCurrentAction()
            await say("only women from now on, some big songs", to: app)
            XCTAssertTrue(server.seen("/responses").last?.results.last?.hasPrefix("Ready, 2 ") == true, "\(server.seen("/responses").last?.results ?? [])")
            XCTAssertEqual(([app.currentTrack].compactMap(\.self) + app.upcomingQueue).map(\.id), (starts == 1 ? [song] : []) + ["Adele-2", "Adele-3"])
            let plays = await shelf.plays
            XCTAssertEqual(plays, starts, "It starts once, with what fits")
            await say("pause", to: app)
            XCTAssertEqual(app.limits.rules, [.women], "The connection broke, so nothing has changed")
        }
    }

    /// How many of its songs are left would tell the model what they have played.
    func testWhichSongsTheyKnowStaysOnThePhone() async {
        let (app, server, _, _) = await makeApp([.perform(.limits, "only songs i know"), lookUp("Blue Maps"), put("1", "2", "3", place: "now"), .says("Old friends, then.")])
        await say("only songs I know, for a foggy morning", to: app)
        XCTAssertTrue(server.seen("/responses").last?.results.last?.hasPrefix("Ready, 3 to play.") == true, "\(server.seen("/responses").last?.results ?? [])")
        XCTAssertEqual(app.limits.familiarity, .familiar)
        XCTAssertNil(app.currentTrack, "They know none of them")
    }

    /// What's said before new music goes into its line. What Juju says when the eggs are done doesn't.
    func testATimerSetBeforeTheMusicStillRings() async {
        let (app, _, _, voice) = await makeApp([.perform(.player, "timer 1"), .perform(.playArtist, "Blue Maps"), .says("Six minutes, with Blue Maps.")])
        app.settings.talksBetweenSongs = true
        await startSong(app)
        let before = voice.lines.count
        await say("a timer for the eggs, and play Blue Maps", to: app)
        XCTAssertEqual(voice.lines.count, before + 1)
        for _ in 0..<600 where voice.lines.count < before + 2 { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(voice.lines.count, before + 2, "\(voice.lines)")
    }

    /// One of the two was lost, and Juju had announced both.
    func testASongAndThenOthersGoIntoOneList() async {
        let (app, server, _, _) = await makeApp([.perform(.play, "Hurt by Johnny Cash"), lookUp("Blue Maps"), put("1", "2", place: "end"), put("Hurt by Johnny Cash", "1", "2", place: "now"), .says("Hurt first.")])
        await addSong("on", to: app)
        await say("play Hurt by Johnny Cash and then something by small bands", to: app)
        let read = server.seen("/responses").last?.results ?? []
        XCTAssertTrue(read.count == 4 && read[2].contains("one put_songs with “now”"), "\(read)")
        XCTAssertEqual(([app.currentTrack].compactMap(\.self) + app.upcomingQueue).map(\.id), ["hurt", "Blue Maps-1", "Blue Maps-2"])
    }

    func testABlockIsOneLineAndADislikeIsNone() async {
        for (action, words, spoken) in [(DJAction.block, "No more of them.", 1), (.block, "Dem spiller jeg ikke mere.", 0), (.dislike, "Okay, moving on.", 0)] {
            let (app, _, _, voice) = await makeApp([.perform(action), .says(words)], source: .appleMusic)
            app.settings.talksBetweenSongs = true
            await startSong(app, source: .appleMusic)
            await addSong("waits", to: app, source: .appleMusic)
            let before = voice.lines.count
            await type("never play this one again please", to: app)
            XCTAssertEqual(app.currentTrack?.id, "waits")
            XCTAssertEqual(app.state, .playing)
            XCTAssertEqual(voice.lines.count - before, spoken, "\(voice.lines)")
            XCTAssertTrue(app.history.last?.reply?.hasPrefix(words) == true, "\(app.history.last?.reply ?? "")")
        }
    }

    /// “Something” is a song by the Beatles, and “your mix” is one by somebody, too.
    func testNoWishInParticularIsAMix() async {
        for (action, value) in [(DJAction.play, "something"), (.play, "some music for two hours"), (.play, "anything"), (.add, "same"), (.add, "more music"), (.timed, "music until 23:00"), (.mix, "")] {
            let (app, server, shelf, _) = await makeApp([.perform(action, value), .says("Here we go.")])
            for name in ["One", "Two", "Three"] { app.addHeart(.fixture(id: name, title: name, artist: "Band \(name)", provider: .youtubeMusic)) }
            await type("put some music on", to: app)
            XCTAssertTrue(app.history.last?.reply?.hasPrefix("Here we go.") == true, "\(value): \(app.history.last?.reply ?? "")")
            let searches = await shelf.searches
            XCTAssertTrue(app.currentTrack?.artist.hasPrefix("Band ") == true, "\(value): \(app.currentTrack?.artist ?? "nothing")")
            XCTAssertTrue(Set(searches.map { $0.lowercased() }).isDisjoint(with: ["something", "music", "some music", "anything", "your mix", "same", "more music"]), "\(value): \(searches)")
            XCTAssertFalse(server.seen("/responses").last?.results.last?.contains("songs, ") == true, "How many there are comes from what they like")
        }
    }

    /// “Add some 50 Cent” went looking for Cent.
    func testANameMayStartWithANumber() async {
        for (value, name) in [("5 Seconds of Summer", "5 Seconds of Summer"), ("some 50 Cent", "50 Cent"), ("3 songs by 50 Cent", "50 Cent"), ("30 Seconds to Mars", "30 Seconds to Mars")] {
            let (app, _, _, _) = await makeApp([.perform(.add, value), .says("They’re in.")])
            await startSong(app)
            await say("add \(value)", to: app)
            XCTAssertEqual(app.upcomingQueue.count { $0.artist == name }, value.hasPrefix("3 songs") ? 3 : 4, value)
        }
    }

    func testNobodyClaimsWhatDidNotHappen() async {
        let (app, server, _, voice) = await makeApp([.perform(.schedule, "xyzzy now and in half an hour jazz"), .says("Xyzzy now, jazz later."), .perform(.add, "30 songs by Blue Maps"), .says("Four so far.")])
        app.settings.talksBetweenSongs = true
        await startSong(app)
        let before = voice.lines.count
        await type("xyzzy now and in half an hour jazz", to: app)
        XCTAssertEqual(voice.lines.count, before)
        XCTAssertTrue(app.conversation?.reply?.contains(/couldn’t find that.*in 30 minutes/) == true, "\(app.conversation?.reply ?? "")")
        await say("add 30 songs by Blue Maps", to: app)
        XCTAssertEqual(server.seen("/responses").last?.results.last, "Done, 4 songs added. The queue has 4 songs now. The rest is looked for while they play.")
    }

    // MARK: - What there is

    /// “Here you go”, said Juju, and nothing had been found.
    func testTheModelKnowsWhatWasFoundBeforeItSaysAnything() async {
        let (app, server, shelf, _) = await makeApp([
            .perform(.play, "Xyzzy by Xyzzy"), .perform(.playArtist, "Xyzzy"), .perform(.playArtist, "Blue Maps"), .says("No Xyzzy, so here’s Blue Maps.")
        ])
        await type("play Xyzzy, or else Blue Maps", to: app)
        let read = server.seen("/responses").last?.results ?? []
        XCTAssertEqual(read.count, 3)
        XCTAssertTrue(read.prefix(2).allSatisfy { $0.hasPrefix("Nothing found") }, "\(read)")
        XCTAssertTrue(read.last?.contains(#/^4 songs, \d+ minutes, ready\./#) == true, "\(read)")
        XCTAssertFalse(read.joined().contains("Song 1"), "Which songs, only the app says")
        let starts = await shelf.starts
        XCTAssertEqual(starts.count, 1, "It starts once, when the turn is over")
        XCTAssertEqual(app.currentTrack?.artist, "Blue Maps")
        XCTAssertEqual(app.history.exchanges.count, 1)
        XCTAssertTrue(app.history.last?.reply?.hasPrefix("No Xyzzy, so here’s Blue Maps.") == true)
    }

    /// Next time the model reads what it did. A call that was refused or found nothing isn't among it.
    func testOnlyWhatWasDoneIsRememberedAsDone() async {
        let (app, _, _, _) = await makeApp([
            .calls([("search_catalog", #"{"query":"Blue Maps"}"#), ("put_songs", #"{"songs":["99"],"place":"now"}"#)]), .perform(.play, "Xyzzy by Xyzzy"), .perform(.skip, "two songs"), .perform(.remove, "Retrograde"),
            .perform(.swap, "Hurt | Xyzzy"), .perform(.likeSong), .perform(.play, "Hurt by Johnny Cash"), .perform(.add, "more Blue Maps"), .says("There you go.")
        ])
        await startSong(app)
        await say("go on then", to: app)
        XCTAssertEqual(app.conversationStore.turns().map(\.done), [["likeSong", "play: Hurt by Johnny Cash", "add: more Blue Maps"]])
    }

    /// Whatever the search has decided on the way goes with the music, or not at all.
    func testMusicThatWasFoundNeverStartsWhenTheTurnBreaksOff() async {
        let (app, server, shelf, _) = await makeApp([.perform(.play, "Hurt by Johnny Cash, but no jazz"), .perform(.playYears, "80s"), .perform(.timed, "Hurt by Johnny Cash until 23:00"), .breaks(nil)])
        app.send(.play(.fixture(id: "first", title: "First", artist: "Somebody", provider: .youtubeMusic), next: false))
        await app.waitForCurrentAction()
        app.memory.leaveOut("techno")
        await type("pause", to: app)
        XCTAssertEqual(server.seen("/responses").count, 4)
        XCTAssertEqual(server.seen("/responses").last?.results.count, 3)
        let starts = await shelf.starts
        XCTAssertEqual(starts, [["first"]])
        XCTAssertEqual(app.state, .paused, "The phone took over")
        XCTAssertEqual(app.memory.leftOut, ["techno"])
        XCTAssertNil(app.stopsAt)
        XCTAssertFalse(app.limits.active)
        XCTAssertEqual(app.history.exchanges.map(\.said), ["pause"])
    }

    func testANewRequestLeavesNothingOfASearchThatWasUnderWay() async {
        let (app, _, shelf, _) = await makeApp([.perform(.play, "something like hold, but no jazz"), .says("Paris.")])
        await startSong(app)
        let running = expectation(description: "It looks")
        await shelf.holdSearch { running.fulfill(); try await Task.sleep(for: .seconds(10)) }
        app.send(.submitSteering("something like hold, but no jazz"))
        await fulfillment(of: [running], timeout: 5)
        await say("What’s the capital of France?", to: app)
        XCTAssertEqual(app.memory.leftOut, [])
        XCTAssertEqual(app.currentTrack?.id, "hurt")
        XCTAssertEqual(app.history.exchanges.map(\.said), ["What’s the capital of France?"])
    }

    func testMusicWithAnEndStillEnds() async {
        let (app, server, _, _) = await makeApp([.perform(.timed, "Hurt by Johnny Cash for 20 minutes"), .says("Twenty minutes, then.")])
        await say("Hurt for 20 minutes", to: app)
        XCTAssertEqual(app.currentTrack?.id, "hurt")
        XCTAssertNotNil(app.stopsAt)
        XCTAssertTrue(server.seen("/responses").last?.results.last?.contains("ready") == true)
        // The hint says that this works without any music, too.
        server.answer([.perform(.player, "keepGoing"), .says("."), .perform(.timed, "until 23:00"), .says("Until eleven.")])
        await say("no, keep going", to: app)
        XCTAssertNil(app.stopsAt)
        await say("stop at 11", to: app)
        XCTAssertNotNil(app.stopsAt)
        XCTAssertEqual(app.currentTrack?.id, "hurt")
    }

    /// They blocked it. That's between them and their phone.
    func testWhatTheyBlockedStaysOnThePhone() async {
        let (app, server, _, _) = await makeApp([.perform(.play, "Hurt by Johnny Cash"), .says("Enjoy!")], source: .appleMusic)
        app.memory.addPreference("Johnny Cash", isBan: true)
        app.memory.addPreference("Hurt by Johnny Cash", isBan: true)
        await type("play Hurt by Johnny Cash", to: app)
        XCTAssertNil(app.currentTrack)
        XCTAssertEqual(server.seen("/responses").last?.results, [CloudAPIAgent.toldHere])
        XCTAssertEqual(app.conversation?.reply, DJLine.isBlocked)
    }

    /// Whatever waits makes room, and the song that's on may finish.
    func testNewSongsInsteadOfWhatWaits() async {
        let (app, _, shelf, _) = await makeApp([
            .calls([("search_catalog", #"{"query":"Blue Maps"}"#)]), .calls([("put_songs", #"{"songs":["4","2"],"place":"instead"}"#)]), .says("Two by Blue Maps after this.")
        ])
        await startSong(app)
        app.send(.play(.fixture(id: "waits", title: "Waits", artist: "Somebody", provider: .youtubeMusic), next: true))
        await app.waitForCurrentAction()
        await say("something else after this one", to: app)
        XCTAssertEqual(app.currentTrack?.id, "hurt")
        XCTAssertEqual(app.upcomingQueue.map(\.id), ["Blue Maps-3", "Blue Maps-1"])
        XCTAssertEqual(app.state, .playing)
        let plays = await shelf.plays
        XCTAssertEqual(plays, 1)
    }

    /// It knows what they asked for, what plays and what goes.
    func testTheButtonForNewSongsAsksTheirOwnAI() async {
        let (app, server, _, voice) = await makeApp([
            .calls([("search_catalog", #"{"query":"Blue Maps"}"#)]), .calls([("put_songs", #"{"songs":["1","2"],"place":"now"}"#)]), .says("Foggy it is."),
            .perform(.skip), .calls([("search_catalog", #"{"query":"Red Maps"}"#)]), .calls([("put_songs", #"{"songs":["3","5"],"place":"instead"}"#)]), .says(".")
        ])
        await say("something for a foggy morning", to: app)
        XCTAssertEqual(app.currentTrack?.id, "Blue Maps-1")
        let asked = inputs(server).count, spoken = voice.lines
        app.send(.newSongs)
        XCTAssertTrue(app.isFindingOthers)
        await app.waitForOrders()
        XCTAssertEqual(app.currentTrack?.id, "Blue Maps-1", "It can only choose songs now, not skip one")
        XCTAssertEqual(app.upcomingQueue.prefix(2).map(\.id), ["Red Maps-2", "Red Maps-4"])
        XCTAssertFalse(app.upcomingQueue.contains { $0.id == "Blue Maps-2" })
        XCTAssertEqual(voice.lines, spoken, "Nobody needs to hear about it")
        XCTAssertEqual(app.conversationStore.turns().map(\.said), ["something for a foggy morning", "[New songs]"])
        for request in talk(server).dropFirst(asked) { XCTAssertTrue(request.contains("something for a foggy morning") && request.contains("New songs"), request) }
        for request in server.seen("/responses").dropFirst(asked) {
            let scene = request.body?["instructions"]?.text ?? ""
            XCTAssertTrue(scene.contains("Playing: Song 1 by Blue Maps") && scene.contains("\n1 Song 2 by Blue Maps"), String(scene.suffix(500)))
        }
    }

    /// Nobody has to have asked it for anything before.
    func testTheirOwnAIAlsoPicksNewSongsForMusicItDidNotChoose() async {
        let (app, _, _, _) = await makeApp([.calls([("search_catalog", #"{"query":"Red Maps"}"#)]), .calls([("put_songs", #"{"songs":["2"],"place":"instead"}"#)]), .says(".")])
        await startSong(app)
        app.send(.play(.fixture(id: "waits", title: "Waits", artist: "Somebody", provider: .youtubeMusic), next: true))
        await app.waitForCurrentAction()
        app.send(.newSongs)
        await app.waitForOrders()
        XCTAssertEqual(app.upcomingQueue.first?.id, "Red Maps-1")
        XCTAssertFalse(app.upcomingQueue.contains { $0.id == "waits" })
    }

    /// Juju writes down what they like all the time. That's not what they want to undo.
    func testUndoIsAboutTheLastRequestAndNotAboutANoteFromBefore() async {
        let (app, _, _, _) = await makeApp([
            .perform(.remember, "I love soul"), .calls([("search_catalog", #"{"query":"Blue Maps"}"#)]), .calls([("put_songs", #"{"songs":["1","2","3"],"place":"now"}"#)]), .says("Soul for you."),
            .perform(.remove, "last"), .says("It’s out."), .perform(.undo), .says("It’s back."),
            .perform(.remember, "I love funk"), .says("Noted."),
            .calls([("search_catalog", #"{"query":"Red Maps"}"#)]), .calls([("put_songs", #"{"songs":["2","4"],"place":"instead"}"#)]), .says("."), .perform(.undo), .says("They’re back.")
        ])
        await say("I love soul, play some", to: app)
        let queue = app.upcomingQueue.map(\.id)
        await say("take the last one out", to: app)
        XCTAssertLessThan(app.upcomingQueue.count, queue.count)
        await say("undo that", to: app)
        XCTAssertEqual(app.upcomingQueue.map(\.id), queue)
        await say("I love funk", to: app)
        app.send(.newSongs)
        await app.waitForOrders()
        XCTAssertNotEqual(app.upcomingQueue.map(\.id), queue)
        await say("undo that", to: app)
        XCTAssertEqual(app.upcomingQueue.map(\.id), queue, "The button is something to undo, too")
        XCTAssertEqual(app.memory.notes.map(\.text), ["I love funk", "I love soul"])
    }

    /// It doesn't know which of its songs they have heard, and chooses its favourites again.
    func testNewSongsAreNoneTheyHaveJustHeard() async {
        let (app, _, _, _) = await makeApp([lookUp("Blue Maps"), put("1", "2", "3", "4", place: "now"), .says("Foggy it is."), lookUp("Blue Maps"), lookUp("Red Maps"), put("1", "2", "4", "5", place: "instead"), .says(".")])
        await say("something for a foggy morning", to: app)
        for _ in 0..<2 { app.send(.next); await app.waitForCurrentAction() }
        XCTAssertEqual(app.currentTrack?.id, "Blue Maps-3")
        app.send(.newSongs)
        await app.waitForOrders()
        XCTAssertEqual(app.upcomingQueue.prefix(2).map(\.id), ["Red Maps-1", "Red Maps-2"])
        XCTAssertFalse(app.upcomingQueue.contains { $0.artist == "Blue Maps" })
    }

    func testWithoutAConnectionThePhonePicksNewSongs() async {
        let limit = FakeOpenAI.Reply.refuses(429, #"{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}"#)
        let (app, server, _, _) = await makeApp([.calls([("search_catalog", #"{"query":"Blue Maps"}"#)]), .calls([("put_songs", #"{"songs":["1","2"],"place":"now"}"#)]), .says("Foggy it is."), limit])
        await say("some jazz for a foggy morning", to: app)
        XCTAssertEqual(app.upcomingQueue.map(\.id), ["Blue Maps-2"])
        app.send(.newSongs)
        await app.waitForOrders()
        XCTAssertEqual(inputs(server).count, 4)
        XCTAssertFalse(app.isFindingOthers)
        XCTAssertFalse(app.upcomingQueue.isEmpty)
        XCTAssertFalse(app.upcomingQueue.contains { $0.id == "Blue Maps-2" }, "\(app.upcomingQueue.map(\.id))")
    }

    /// Luna sends “next” along with a skip, and says “next” for the next song.
    func testAWordTooManyStopsNothingAndNextIsAPlace() async {
        for (action, value, left) in [(DJAction.skip, "next", ["b", "c"]), (.remove, "next", ["b", "c"]), (.remove, "the last", ["a", "b"]), (.remove, "last 2", ["a"])] {
            let (app, _, _, _) = await makeApp([.perform(action, value), .says(".")])
            await startSong(app)
            for id in ["c", "b", "a"] {
                app.send(.play(.fixture(id: id, title: "Title \(id)", artist: "Artist \(id)", provider: .youtubeMusic), next: true))
                await app.waitForCurrentAction()
            }
            await say("go on then", to: app)
            XCTAssertEqual(app.currentTrack?.id, action == .skip ? "a" : "hurt")
            XCTAssertEqual(app.upcomingQueue.map(\.id), left, "\(action) “\(value)”")
        }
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
            XCTAssertEqual(app.conversationStore.turns().map(\.answer), [nil], name)
        }
    }

    func testAKeyAloneAlsoLetsTheModelDecide() async {
        let (app, server, _, _) = await makeApp([.says("I’ll let it play.")], signedIn: false, key: "sk-test", source: .spotify)
        await startSong(app, source: .spotify)
        await say("pause", to: app)
        XCTAssertEqual(server.seen("/responses").map(\.token), ["sk-test"])
        XCTAssertTrue(inputs(server).first?.hasSuffix("pause") == true)
        XCTAssertFalse(talk(server).joined().contains("Hurt"))
        XCTAssertEqual(app.state, .playing)
    }

    /// With a key from before, the app may also plan the music by itself. Not until they've said yes to the rest.
    func testAnOldKeyPlansNoMixBeforeTheyAgree() async {
        let (app, server, _, _) = await makeApp([], signedIn: false, key: "sk-old")
        app.settings.knowsWhatIsShared = false
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        XCTAssertTrue(app.asksToShare)
        XCTAssertTrue(server.seen("/responses").isEmpty)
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
        let sent = talk(server)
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
        let sent = talk(server).joined()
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
        XCTAssertFalse(talk(server).joined().contains("Johnny Cash"))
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
        let request = talk(server).last ?? ""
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

    /// It reads the facts and says them its own way. Where it may not know the song, the phone says them.
    func testTheModelLooksUpWhoMadeASong() async {
        for source in [MusicProviderKind.youtubeMusic, .spotify] {
            let (app, server, shelf, voice) = await makeApp([.perform(.about, "writer"), .says("That was Trent Reznor.")], source: source)
            app.settings.talksBetweenSongs = true
            await shelf.set(SongCredits(writers: ["Trent Reznor"]))
            await startSong(app, source: source)
            await say("Who wrote this?", to: app)
            let read = server.seen("/responses").last?.results
            XCTAssertEqual(read, [source == .spotify ? CloudAPIAgent.toldHere : "Trent Reznor wrote it."])
            XCTAssertEqual(voice.lines.last, source == .spotify ? "Trent Reznor wrote it." : "That was Trent Reznor.")
        }
    }

    func testWithSpotifyOnlyTheListenersWordsTravel() async {
        let questions = ["Who produced this?", "What’s this song about?", "What key is this in?", "What’s the capital of France?"]
        let (app, server, _, _) = await makeApp(Array(repeating: .says("An answer."), count: questions.count), source: .spotify)
        await startSong(app, source: .spotify)
        for question in questions { await say(question, to: app) }
        XCTAssertEqual(inputs(server).count, questions.count)
        XCTAssertEqual(inputs(server), questions)
        for input in talk(server) {
            XCTAssertFalse(input.contains("Hurt") || input.contains("Johnny Cash") || input.contains("An answer."))
        }
    }

    /// What they said themselves may be answered. What was found, or how much, may not.
    func testNoResultOfAHiddenSearchReachesTheModel() async {
        for (source, familiar) in [(MusicProviderKind.spotify, false), (.appleMusic, true)] {
            let limit: [FakeOpenAI.Reply] = familiar ? [.perform(.limits, "only songs I know"), .says("Only those, then.")] : []
            let (app, server, _, voice) = await makeApp(limit + [.perform(.remember, "I love Hurt"), .says("I’ll keep that in mind."), .perform(.play, "Hurt"), .perform(.remove, "Hurt"), .says("One song, just for you.")], source: source)
            app.settings.talksBetweenSongs = true
            if familiar { await say("only songs I know", to: app) }
            XCTAssertEqual(app.limits.familiarity, familiar ? .familiar : nil)
            await say("I love Hurt", to: app)
            XCTAssertEqual(server.seen("/responses").last?.results, ["Ready."])
            XCTAssertEqual(voice.lines.last, "I’ll keep that in mind.")
            await say("play Hurt", to: app)
            XCTAssertEqual(server.seen("/responses").last?.results, [CloudAPIAgent.toldHere, CloudAPIAgent.toldHere], "\(source)")
            XCTAssertFalse(voice.lines.contains { $0.hasPrefix("One song") }, "It can't know")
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
            XCTAssertFalse(talk(server).contains { $0.contains(words) })
            XCTAssertEqual(app.conversationStore.turns().map(\.said), ["Why is the sky blue?"])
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
