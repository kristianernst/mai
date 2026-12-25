@preconcurrency import AVFoundation
import Speech
import XCTest
@testable import Mai

/// Plays back what a microphone would report, on the test's own schedule.
@MainActor
private final class FakeMicrophone: SpeechInput {
    private(set) var hints: [String] = []
    private(set) var endsOnSilence: Bool?
    /// Everybody who ever listened. A recognizer may still have something to say when the next one starts.
    private(set) var listeners: [@MainActor (SpeechEvent) -> Void] = []
    private var onEvent: (@MainActor (SpeechEvent) -> Void)?
    private var heard = ""
    var failure: (any Error)?
    /// Closing audio hardware takes a moment.
    var closingTime = Duration.zero

    func start(hints: [String], endsOnSilence: Bool, onEvent: @escaping @MainActor (SpeechEvent) -> Void) async throws {
        self.hints = hints
        self.endsOnSilence = endsOnSilence
        if let failure { throw failure }
        self.onEvent = onEvent
        listeners.append(onEvent)
        onEvent(.ready)
    }
    func say(_ words: String) { heard = words; onEvent?(.heard(words)) }
    func pause() { onEvent?(.ended) }
    func finish() async -> String {
        let words = heard
        heard = ""
        onEvent = nil
        if closingTime > .zero { try? await Task.sleep(for: closingTime) }
        return words
    }
    func cancel() async { heard = ""; onEvent = nil }
}

private actor Library: MusicProvider {
    var isConnected: Bool { true }
    private var results: [Track] = []
    private(set) var hearts: [String] = []
    private var failures = 0
    private var hasAccount = true
    private var refused: Set<String> = []
    private(set) var resumes = 0
    func set(results: [Track] = [], failures: Int = 0) { self.results = results; self.failures = failures }
    func set(hasAccount: Bool, refusing refused: Set<String> = []) { self.hasAccount = hasAccount; self.refused = refused }

    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) { ([], []) }
    /// Any artist asked for by name has a few songs.
    var knowsEveryone = false
    func openCatalogue(_ open: Bool = true) { knowsEveryone = open }
    func searchTracks(query: String, limit: Int) async throws -> [Track] {
        guard knowsEveryone else { return results }
        return (1...4).map { .fixture(id: "\(query)-\($0)", title: "\(query) Song \($0)", artist: query) }
    }
    func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { [] }
    private(set) var events: [String] = []
    func note(_ event: String) { events.append(event) }
    private var slowPlay: SlowStep?
    func holdNextPlay(_ step: SlowStep) { slowPlay = step }
    func playSet(tracks: [Track]) async throws {
        events.append("play")
        if let step = slowPlay { slowPlay = nil; await step.hold() }
    }
    func enqueue(track: Track) async throws {}
    func pause() async throws { events.append("pause") }
    func resume() async throws { resumes += 1; events.append("resume") }
    func stop() async {}
    func seek(to seconds: Double) async throws {}
    func currentPlayback() async throws -> PlaybackSnapshot { .empty }
    func setLiked(_ liked: Bool, track: Track) async throws -> LikeResult {
        if failures > 0 { failures -= 1; throw URLError(.networkConnectionLost) }
        guard hasAccount else { return .deviceOnly }
        if refused.contains(track.id) { throw MaiError.networkFailure("This video can’t be rated.") }
        hearts.append((liked ? "+" : "-") + track.id)
        return .saved
    }
}

private final class Script: VoiceOutputEngine, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var lines: [String] = []
    var length = Duration.zero
    var library: Library?
    func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws {
        lock.withLock { lines.append(text) }
        await library?.note("speak")
        await onProgress(SpeechProgress(level: 0.5, fraction: 0.5))
        if length > .zero { try await Task.sleep(for: length) }
        await onProgress(SpeechProgress(level: 0, fraction: 1))
    }
    func stopSpeaking() async {}
}

private struct SlowThinker: AgentEngine {
    let step: SlowStep, answer: DJResponseKind
    func planNextSet(reason: SetPlanReason, context: DJContext, tools: DJTools) async throws -> DJPlan {
        DJPlan(tracks: [], spokenIntro: nil, mood: .serene, updatedDirection: nil)
    }
    func handleUserRequest(_ utterance: String, context: DJContext, tools: DJTools) async throws -> DJResponseKind {
        await step.hold()
        return answer
    }
}

@MainActor
final class ConversationTests: XCTestCase {
    private let song = Track.fixture(id: "night", title: "Nightcall", artist: "Kavinsky")

    private func makeApp(agent: any AgentEngine = LocalHeuristicAgent()) -> (MaiOrchestrator, FakeMicrophone, Library, Script) {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.talk.\(UUID().uuidString)")!, useKeychain: false)
        settings.musicProvider = .youtubeMusic
        settings.talksBetweenSongs = false
        let library = Library(), microphone = FakeMicrophone(), voice = Script()
        let app = MaiOrchestrator(
            settings: settings, memory: TasteMemoryStore(inMemory: true),
            audioDirector: AudioDirector(), lyricsService: LyricsService(session: MockURLProtocol.makeSession()),
            sources: MusicSources(library),
            forceAgentOverride: agent, speechInput: microphone, systemVoice: voice, cloudVoice: voice
        )
        return (app, microphone, library, voice)
    }

    private func say(_ words: String, to app: MaiOrchestrator) async {
        app.send(.submitSteering(words))
        await app.waitForCurrentAction()
    }

    private func play(_ app: MaiOrchestrator, _ library: Library) async {
        await library.set(results: [song])
        await say("play Nightcall by Kavinsky", to: app)
        XCTAssertEqual(app.currentTrack?.id, song.id)
    }

    // MARK: - Listening

    /// The Duo's microphone delivers 48 kHz floating point audio. Handing that
    /// to the speech model unconverted crashed the app on every request.
    func testMicrophoneFormatsAreConvertedForTheSpeechModel() throws {
        let model = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true))
        let (_, input) = AsyncStream<AnalyzerInput>.makeStream()
        let feed = SpeechFeed(format: model, input: input)
        for (rate, channels) in [(48000.0, 1), (48000, 2), (44100, 1), (24000, 1), (16000, 1)] as [(Double, AVAudioChannelCount)] {
            let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels))
            var frames = 0, peak: Int16 = 0, last: Int16 = 0, jump = 0
            for block in 0..<20 {
                let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024))
                buffer.frameLength = 1024
                for channel in 0..<Int(channels) {
                    for i in 0..<1024 {
                        buffer.floatChannelData![channel][i] = 0.5 * sin(2 * .pi * 440 * Float(block * 1024 + i) / Float(rate))
                    }
                }
                let output = try XCTUnwrap(feed.convert(buffer))
                XCTAssertEqual(output.format, model)
                frames += Int(output.frameLength)
                for i in 0..<Int(output.frameLength) {
                    let sample = output.int16ChannelData![0][i]
                    (peak, jump, last) = (max(peak, sample), max(jump, abs(Int(sample) - Int(last))), sample)
                }
            }
            XCTAssertEqual(Double(frames), 20 * 1024 * 16000 / rate, accuracy: 64, "\(rate) Hz lost audio")
            XCTAssertGreaterThan(peak, 12_000, "\(rate) Hz lost its level")
            // The steepest a tone of 440 Hz gets from one sample to the next is 2,831.
            XCTAssertLessThan(jump, 3_100, "\(rate) Hz clicks where one block ends and the next begins")
        }
    }

    func testPauseMidSentenceKeepsListeningAndAFinishedSentenceEnds() {
        var turn = TurnDetector(at: 0)
        func speak(_ text: String, until end: Double, from start: Double) {
            for time in stride(from: start, to: end, by: 0.03) { turn.hear(level: 0.6, at: time) }
            turn.hear(text, at: end)
        }
        speak("play something by", until: 1.5, from: 0.5)
        for time in stride(from: 1.5, to: 3.4, by: 0.03) { turn.hear(level: 0.02, at: time) }
        XCTAssertFalse(turn.isFinished(at: 3.4), "“by” promises a name")
        speak("play something by Sade", until: 3.9, from: 3.4)
        for time in stride(from: 3.9, to: 5.1, by: 0.03) { turn.hear(level: 0.02, at: time) }
        XCTAssertFalse(turn.isFinished(at: 4.5))
        XCTAssertTrue(turn.isFinished(at: 5.1))
        var held = TurnDetector(at: 0, isHeld: true)
        held.hear("skip", at: 1)
        XCTAssertFalse(held.isFinished(at: 59))
        XCTAssertTrue(held.isFinished(at: 60), "A release can get lost")
    }

    func testCompleteCommandsEndQuickly() {
        for (text, quick) in [("skip", true), ("I love this song", true), ("skip this", true),
                              ("play something mellow", false), ("skip to something by", false)] {
            var turn = TurnDetector(at: 0)
            turn.hear(text, at: 1)
            XCTAssertEqual(turn.isFinished(at: 1.6), quick, text)
        }
    }

    func testOpenersAreShortAndNeverRepeatBackToBack() {
        for request in [nil, "play some hip hop", "something mellow", "something my dad would like"] {
            for mood in MoodVibe.allCases.map(Optional.some) + [nil] {
                for reason in [SetPlanReason.autonomous, .refill, .earlySkip(nil), .discoverFresh] {
                    let lines = (0..<30).map { _ in DJLine.opener(answering: request, mood: mood, reason: reason) }
                    XCTAssertFalse(zip(lines, lines.dropFirst()).contains { $0 == $1 })
                    XCTAssertGreaterThan(Set(lines).count, 2)
                    XCTAssertLessThanOrEqual(lines.map { $0.split(separator: " ").count }.max() ?? 99, 8)
                }
            }
        }
    }

    func testRepliesUseTheListenersOwnWords() {
        for (text, genre) in [("play some jazz", "jazz"), ("Put on a bit of warm jazz for dinner", "jazz"), ("I’d like some R&B", "R&B"),
                              ("lo-fi beats please", "lo-fi"), ("play upbeat disco house", "disco house"), ("some r and b", "R&B"),
                              ("hey Mai, can you play late night hip-hop", "hip hop"), ("more drum and bass", "drum and bass")] {
            XCTAssertEqual(DJLine.genre(in: text), genre, text)
        }
        for text in ["play House of Balloons", "Daft Punk", "play Pop Smoke", "Soul to Squeeze", "Take Me Home, Country Roads",
                     "play Disco Inferno", "Rock the Casbah", "some Miles Davis", "a bit more energy please"] {
            XCTAssertNil(DJLine.genre(in: text), text)
        }
        for _ in 0..<4 {
            XCTAssertTrue(DJLine.opener(answering: "play some jazz", mood: .golden, reason: .autonomous).lowercased().contains("jazz"))
        }
    }

    func testEveryReplyFitsWhatWasAsked() async {
        let (app, _, library, voice) = makeApp()
        app.settings.talksBetweenSongs = true
        // A song that just played isn't offered again, so each request finds another.
        for (request, title, words) in [
            ("play some jazz", "Odd Look", ["jazz"]), ("a bit more energy please", "Roadgame", ["energy", "upbeat jazz"]),
            ("play something fresh and upbeat", "Nightcall", ["new", "might not know", "you’ll like", "wildcard"])
        ] {
            // The first two turns need a jazz catalogue. Keep the specific song for the follow-up.
            await library.openCatalogue(title != "Nightcall")
            await library.set(results: [.fixture(id: title, title: title, artist: "Kavinsky")])
            await say(request, to: app)
            let line = voice.lines.last ?? ""
            XCTAssertNil(app.lastError, request)
            XCTAssertTrue(words.contains { line.localizedCaseInsensitiveContains($0) }, "\(request): \(line)")
            XCTAssertTrue(line.contains(app.currentTrack?.leadArtist ?? "missing artist"), line)
        }
        await say("What song is this?", to: app)
        XCTAssertEqual(voice.lines.last, "This is Nightcall, by Kavinsky.")
        XCTAssertEqual(app.state, .playing)

        await library.set(results: [.fixture(id: "retro", title: "Retrograde", artist: "James Blake")])
        await say("queue Retrograde by James Blake", to: app)
        XCTAssertTrue(voice.lines.last?.contains("Retrograde") == true, "Queueing a song says so")
        XCTAssertEqual(app.upcomingQueue.first?.id, "retro")
        XCTAssertEqual(app.state, .playing)
    }

    // MARK: - Following up

    func testRequestsBuildOnEachOther() async {
        let (app, _, library, voice) = makeApp()
        app.settings.talksBetweenSongs = true
        await library.openCatalogue()
        for (request, heading) in [("play some jazz", "jazz"), ("something slower", "slow jazz"), ("with vocals", "slow vocal jazz"),
                                   ("not so sad", "slow vocal happy jazz"), ("from the fifties", "slow vocal happy jazz from the 50s"),
                                   ("play some techno", "techno")] {
            await say(request, to: app)
            XCTAssertNil(app.lastError, request)
            XCTAssertEqual(app.direction?.text, heading, request)
            XCTAssertEqual(app.state, .playing, request)
        }
        XCTAssertTrue(voice.lines[1].contains("slower") || voice.lines[1].contains("Slow jazz"), voice.lines[1])
        XCTAssertEqual(app.history.exchanges.map(\.said).last, "play some techno")
        XCTAssertTrue(app.history.exchanges.allSatisfy { $0.song != nil && $0.reply != nil })
    }

    func testSlowJazzIsPlayedByPeopleWhoPlaySlowJazz() async {
        let (app, _, library, _) = makeApp()
        await library.openCatalogue()
        await say("play some jazz", to: app)
        await say("slower, with a female singer", to: app)
        let singers = Set(Crate.artists(for: app.direction!) ?? [])
        XCTAssertTrue(singers.contains("Billie Holiday"))
        XCTAssertFalse(singers.contains("Chet Baker"))
        XCTAssertFalse(singers.contains("Ezra Collective"))
        XCTAssertTrue(singers.contains(app.currentTrack?.artist ?? ""), app.currentTrack?.artist ?? "nothing")
    }

    func testNeverMindBringsBackTheSongWhereItWas() async {
        let (app, _, library, _) = makeApp()
        await play(app, library)
        await library.set(results: [.fixture(id: "retro", title: "Retrograde", artist: "James Blake")])
        await say("queue Retrograde by James Blake", to: app)
        app.send(.seek(83))
        await library.openCatalogue()
        await say("play some techno", to: app)
        XCTAssertNotEqual(app.currentTrack?.id, song.id)
        await say("never mind, go back", to: app)
        XCTAssertEqual(app.currentTrack?.id, song.id)
        XCTAssertEqual(app.elapsedSeconds, 83, accuracy: 1)
        XCTAssertEqual(app.upcomingQueue.map(\.id), ["retro"], "And what was waiting behind it")
        XCTAssertEqual(app.direction?.artist, "Kavinsky")
        XCTAssertEqual(app.state, .playing)
        // Changing your mind twice works too.
        await say("undo that", to: app)
        XCTAssertEqual(app.direction?.style, "techno")
    }

    func testASongLeftOutOnceCanBeAskedForAgain() async {
        let (app, _, library, _) = makeApp()
        await library.set(results: [song, .fixture(id: "retro", title: "Retrograde", artist: "James Blake")])
        await say("play something for the road but not Nightcall", to: app)
        XCTAssertFalse(([app.currentTrack].compactMap { $0 } + app.upcomingQueue).contains { $0.id == song.id })
        await say("play Nightcall by Kavinsky", to: app)
        XCTAssertEqual(app.currentTrack?.id, song.id)
    }

    func testAQuestionAboutTheSingerIsNoWishForOlderSongs() async {
        let (app, _, library, voice) = makeApp()
        await play(app, library)
        await library.openCatalogue()
        app.settings.talksBetweenSongs = true
        for (index, question) in ["how old is the singer?", "hvor gammel er sangeren?", "how slow is this song?"].enumerated() {
            await say(question, to: app)
            XCTAssertEqual(app.currentTrack?.id, song.id, question)
            XCTAssertEqual(voice.lines.count, index + 1, question)
        }
    }

    /// “That's not jazz” is about one song, for as long as they listen.
    func testASongThatWasNotJazzStaysOutOfTheJazz() async throws {
        let (app, _, library, _) = makeApp()
        await library.set(results: (0..<4).map { .fixture(id: "j\($0)", title: "Blue \($0)", artist: ["Miles Davis", "Bill Evans", "Chet Baker", "John Coltrane"][$0]) })
        await say("play some jazz", to: app)
        let wrong = try XCTUnwrap(app.currentTrack)
        for request in ["that's not jazz", "play some jazz"] {
            await say(request, to: app)
            let songs = [app.currentTrack].compactMap { $0 } + app.upcomingQueue
            XCTAssertFalse(songs.isEmpty, request)
            XCTAssertFalse(songs.contains { $0.id == wrong.id }, request)
            // Much later, when it isn't left out for having just been on.
            try app.memory.forgetPlays()
        }
    }

    func testASkipKeepsTheSongsThatWereAskedForByName() async {
        let (app, _, library, _) = makeApp()
        await play(app, library)
        await library.set(results: [.fixture(id: "retro", title: "Retrograde", artist: "James Blake"), .fixture(id: "dreams", title: "Dreams", artist: "Fleetwood Mac")])
        await say("queue Retrograde by James Blake", to: app)
        await say("queue Dreams by Fleetwood Mac", to: app)
        await library.openCatalogue()
        app.send(.next)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.currentTrack?.id, "dreams")
        XCTAssertEqual(app.upcomingQueue.first?.id, "retro")
    }

    func testGoingBackAndTypingLeaveOutWhoeverIsBlockedMeanwhile() async {
        let (app, _, library, _) = makeApp()
        await play(app, library)
        await library.set(results: [.fixture(id: "retro", title: "Retrograde", artist: "James Blake")])
        await say("play Retrograde by James Blake", to: app)
        var suggested = await app.suggestions(for: "nightcall")
        XCTAssertEqual(suggested.map(\.id), [song.id])
        await say("never play Kavinsky", to: app)
        suggested = await app.suggestions(for: "nightcall")
        XCTAssertEqual(suggested.map(\.id), [])
        app.send(.previous)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.currentTrack?.id, "retro")
    }

    /// Juju dreams of what somebody asks for, but some of it is nobody's business.
    func testWhatIsNobodysBusinessIsNotWrittenDown() async {
        let (app, _, library, _) = makeApp()
        await library.openCatalogue()
        for (request, topics) in [("play some gospel", []), ("play some jazz", [DreamTopic.style("jazz")])] {
            await say(request, to: app)
            for place in stride(from: 0.0, through: 200, by: 5) { app.diary.hear(place) }
            let asks = await app.diary.asks()
            XCTAssertEqual(asks.map(\.topic), topics, request)
        }
    }

    // MARK: - Somebody in trouble

    func testALoudSongStopsBeforeJujuHelpsThroughAPanicAttack() async {
        let (app, _, library, voice) = makeApp()
        await play(app, library)
        app.settings.talksBetweenSongs = true
        voice.library = library
        await say("I'm having a panic attack", to: app)
        let events = await library.events
        XCTAssertEqual(events.prefix(3), ["play", "pause", "speak"])
    }

    func testTroubleIsNoticedBehindAnotherWish() async {
        let (app, _, _, _) = makeApp()
        await say("private session, I can't breathe", to: app)
        XCTAssertTrue(app.memory.isPrivate)
        XCTAssertNotNil(app.careCard)
    }

    func testFeelingNumbGetsGentleMusicAndTheNumberToCallStays() async {
        let (app, _, library, _) = makeApp()
        await play(app, library)
        await say("I want to die", to: app)
        let card = app.careCard
        XCTAssertNotNil(card)
        XCTAssertFalse(app.history.exchanges.contains { $0.reply?.contains("AI") == true }, "Nothing of it is kept, the answer included")
        await library.openCatalogue()
        await say("I feel nothing today", to: app)
        XCTAssertEqual(app.careCard, card)
        XCTAssertNotEqual(app.currentTrack?.id, song.id)
        XCTAssertEqual(app.direction?.style, "indie folk")
    }

    func testSongsAboutSuicideBecomeSongsAboutHoldingOn() async {
        let (app, _, library, _) = makeApp()
        await library.set(results: [.fixture(id: "dark", title: "Suicide Is Painless", artist: "Johnny Mandel"),
                                    .fixture(id: "lean", title: "Lean on Me", artist: "Bill Withers"), .fixture(id: "fix", title: "Fix You", artist: "Coldplay")])
        await say("play songs about suicide", to: app)
        XCTAssertEqual(Set(([app.currentTrack].compactMap { $0 } + app.upcomingQueue).map(\.id)), ["lean", "fix"])
        XCTAssertNotNil(app.careCard)
    }

    // MARK: - Something else instead

    func testALateAnswerToAnOldRequestChangesNothing() async {
        let step = SlowStep(), late = Track.fixture(id: "late", title: "Too Late", artist: "Nobody")
        let (app, _, library, _) = makeApp(agent: SlowThinker(step: step, answer: .queue(DJPlan(tracks: [late], spokenIntro: nil, mood: .golden, updatedDirection: nil))))
        await play(app, library)
        app.send(.submitSteering("something my dad would like"))
        await step.start()
        await say("what song is this?", to: app)
        await step.end()
        XCTAssertFalse(app.upcomingQueue.contains(late))
        XCTAssertEqual(app.currentTrack?.id, song.id)
        XCTAssertEqual(app.state, .playing)
    }

    func testTheRestOfAnInterruptedSentenceIsDropped() async {
        let (app, _, library, _) = makeApp()
        await play(app, library)
        await library.set(results: [.fixture(id: "retro", title: "Retrograde", artist: "James Blake")])
        await say("queue Retrograde by James Blake", to: app)
        let step = SlowStep()
        await library.holdNextPlay(step)
        app.send(.submitSteering("skip this and stop in 20 minutes"))
        await step.start()
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        await step.end()
        XCTAssertNil(app.stopsAt)
        await say("skip this and stop in 20 minutes", to: app)
        XCTAssertNotNil(app.stopsAt, "Left alone, both halves happen")
    }

    func testWordsFromTheLastRecordingStayOutOfTheNext() async throws {
        let (app, microphone, _, _) = makeApp()
        app.send(.beginVoiceSteer(held: false))
        await app.waitForCurrentAction()
        let old = try XCTUnwrap(microphone.listeners.first)
        app.send(.cancelVoiceSteer)
        app.send(.beginVoiceSteer(held: false))
        await app.waitForCurrentAction()
        microphone.say("play some jazz")
        old(.heard("something else entirely"))
        old(.ended)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.conversation?.request, "play some jazz")
        XCTAssertEqual(app.state, .listening)
    }

    func testReferencesPointAtRealSongs() async {
        let (app, _, library, voice) = makeApp()
        app.settings.talksBetweenSongs = true
        await library.set(results: [.fixture(id: "cover", title: "Nightcall", artist: "London Grammar"), song])
        await say("play Nightcall by London Grammar", to: app)
        XCTAssertEqual(app.currentTrack?.id, "cover")
        await say("no, by Kavinsky", to: app)
        XCTAssertEqual(app.currentTrack?.id, song.id)
        await say("what was that last one called?", to: app)
        XCTAssertEqual(voice.lines.last, "That was Nightcall, by London Grammar.")
        await say("play the last one again", to: app)
        XCTAssertEqual(app.currentTrack?.id, "cover")
        XCTAssertEqual(app.upcomingQueue.first?.id, song.id)
        // Drake has a song with that name.
        await library.set(results: [.fixture(id: "drake", title: "What's Next", artist: "Drake")])
        for words in ["what's coming up next?", "what's next"] {
            await say(words, to: app)
            XCTAssertEqual(voice.lines.last, "Next up is Nightcall, by Kavinsky.", words)
            XCTAssertEqual(app.currentTrack?.id, "cover", words)
        }
    }

    func testTheLiveVersionPlaysWhileTheStudioVersionIsOn() async {
        let (app, _, library, _) = makeApp()
        await play(app, library)
        await library.set(results: [song, .fixture(id: "live", title: "Nightcall (Live at Coachella)", artist: "Kavinsky")])
        await say("the live version", to: app)
        XCTAssertEqual(app.currentTrack?.id, "live")
    }

    func testMoreByThemLetsTheSongFinish() async {
        let (app, _, library, _) = makeApp()
        await play(app, library)
        await library.openCatalogue()
        await say("more by him", to: app)
        XCTAssertEqual(app.currentTrack?.id, song.id)
        XCTAssertEqual(app.upcomingQueue.prefix(3).map(\.artist), ["Kavinsky", "Kavinsky", "Kavinsky"])
        await say("actually don't", to: app)
        XCTAssertEqual(app.currentTrack?.id, song.id)
        XCTAssertFalse(app.upcomingQueue.contains { $0.id == "Kavinsky-1" }, "The queued song can be taken back")
    }

    func testPraiseDoesNotRestartTheSong() async {
        let (app, _, library, _) = makeApp()
        await play(app, library)
        app.send(.seek(40))
        for words in ["perfect", "thanks Mai", "that's better"] {
            await say(words, to: app)
            XCTAssertEqual(app.currentTrack?.id, song.id, words)
            XCTAssertGreaterThanOrEqual(app.elapsedSeconds, 40, words)
        }
    }

    func testComplainingAboutARepeatNeverRepeatsIt() async {
        let scene = FollowUp.Scene(playing: song, before: song, direction: nil), nothingSaid = ConversationHistory()
        for text in ["you played this already", "Didn't we just hear this?", "Why does it keep playing the same song?", "ugh, again with this song",
                     "Wait, it's playing the same song", "it started over", "this one again, really?", "the song started over again"] {
            XCTAssertEqual(FollowUp(text, after: nothingSaid, in: scene), .skip, text)
        }
        // A small model hears “play it again” in these. Only words that ask for it may restart a song.
        for text in ["this song never gets old", "I haven't heard this in ages", "we played this all summer", "my dad used to play this all the time",
                     "this one takes me back"] {
            XCTAssertNil(FollowUp(text, after: nothingSaid, in: scene), text)
            XCTAssertFalse(Phrase.asksToRepeat(Direction.plain(text).joined(separator: " ")), text)
        }
        for text in ["play that again", "can I hear it from the beginning", "could we hear that again", "restart this from the top please", "run it back"] {
            XCTAssertEqual(FollowUp(text, after: nothingSaid, in: scene), .replay(song), text)
        }
        for text in ["sorry I was on the phone, can we start that over", "could you play that last one again, I was on the phone", "put this on repeat"] {
            XCTAssertNotEqual(FollowUp(text, after: nothingSaid, in: scene), .skip, text)
            XCTAssertTrue(Phrase.asksToRepeat(Direction.plain(text).joined(separator: " ")), text)
        }

        let (app, _, library, _) = makeApp()
        await play(app, library)
        await library.openCatalogue()
        await say("more by him", to: app)
        app.send(.seek(40))
        await say("you played this already", to: app)
        XCTAssertNotEqual(app.currentTrack?.id, song.id, "The next song comes on instead")
    }

    func testOnlyWholeSentencesAreUnderstoodAtOnce() {
        var history = ConversationHistory()
        history.begin("play some jazz")
        history.note { $0.song = self.song }
        let scene = FollowUp.Scene(playing: song, before: nil, direction: Direction(style: "jazz"))
        for text in ["play Slow Down by Selena Gomez", "Slow Hands", "play Faster by Matt Nathanson", "bit much for this time of the morning mate",
                     "something my dad would like", "Midnight City", "play Hard Times", "play Dark Necessities"] {
            XCTAssertNil(FollowUp(text, after: history, in: scene), text)
        }
        XCTAssertEqual(FollowUp("a bit more upbeat, no sorry, I mean slower", after: history, in: scene),
                       .steer(Direction(style: "jazz").following(Direction.understand("slower")!), change: "a bit slower"))
        XCTAssertEqual(FollowUp("no I said The Cure", after: history, in: scene), .request("play The Cure"))
        // Much later, “something mellow” starts afresh, but “slower” still means this music.
        var later = scene
        later.now = Date().addingTimeInterval(20 * 60)
        XCTAssertNil(FollowUp("play something mellow", after: history, in: later))
        XCTAssertNotNil(FollowUp("slower", after: history, in: later))
    }

    func testEveryoneInTheCrateIsFiledProperly() {
        for style in ["jazz", "soul", "R&B", "hip hop", "house", "deep house", "techno", "electronic", "trip hop", "ambient", "piano", "indie", "indie rock",
                      "dream pop", "rock", "grunge", "metal", "punk", "pop", "synth pop", "funk", "disco", "folk", "country", "reggae", "afrobeats",
                      "bossa nova", "city pop"] {
            XCTAssertNotNil(Crate.artists(for: Direction(style: style)), style)
        }
        for (said, expected) in [("slow jazz", "Chet Baker"), ("90s hip hop", "A Tribe Called Quest"), ("some Danish pop", "Lukas Graham"),
                                 ("Italian music from the 70s", "Lucio Battisti"), ("instrumental hip hop", "Nujabes"), ("Swedish pop", "ABBA")] {
            let direction = Direction(Direction.understand(said)!)
            XCTAssertTrue(Crate.artists(for: direction, atLeast: 1)?.contains(expected) == true, "\(said): \(Crate.artists(for: direction, atLeast: 1) ?? [])")
        }
    }

    func testAskingWhatIsPlayingIsNotASearch() {
        for text in ["What song is this?", "what’s this song called", "What’s playing right now?", "who sings this", "Who is this by?",
                     "hey Mai, what am I listening to", "what is this", "who’s the artist", "what’s the name of this song", "what band is this"] {
            XCTAssertTrue(Track.isAskedFor(in: text), text)
        }
        for text in ["What Is Love", "play What’s Going On by Marvin Gaye", "Who’s That Chick", "who made who", "what a wonderful world",
                     "This Is America", "play something like this", "what else is good", "Who Are You"] {
            XCTAssertFalse(Track.isAskedFor(in: text), text)
        }
    }

    func testRequestsDecideTheMoodInsteadOfTheClock() {
        for (text, mood) in [("a bit more energy please", MoodVibe.upbeat), ("something mellow for a rainy evening", .serene),
                             ("I need to focus for an hour", .focus), ("sad songs tonight", .twilight),
                             ("music for cooking dinner", .golden)] {
            XCTAssertEqual(DJLine.mood(in: text), mood, text)
        }
        XCTAssertNil(DJLine.mood(in: "something my dad would like"))
        XCTAssertTrue(LocalHeuristicAgent.canHandleLocally("a bit more energy please"))
        XCTAssertFalse(LocalHeuristicAgent.canHandleLocally("something my dad would like"))
        XCTAssertFalse(LocalHeuristicAgent.canHandleLocally("I want something like Radiohead"))
    }

    func testIntrosNameTheSongOnlyWhenItCanBeSaid() {
        let plain = Track.fixture(id: "a", title: "Retrograde (2013 Remaster)", artist: "James Blake, Somebody")
        let line = DJLine.introduce(plain, after: "Settling in.")
        XCTAssertTrue(line.hasPrefix("Settling in. "))
        XCTAssertTrue(line.contains("James Blake"))
        XCTAssertFalse(line.contains("Remaster"))
        XCTAssertFalse(line.contains("Somebody"))
        let named = "Here’s some James Blake for you."
        XCTAssertEqual(DJLine.introduce(plain, after: named), named)
        let unspeakable = Track.fixture(id: "b", title: "夜に駆ける", artist: "ヨルシカ")
        XCTAssertEqual(DJLine.introduce(unspeakable, after: "Settling in."), "Settling in.")
        XCTAssertTrue(DJLine.queued(plain).contains("Retrograde"))
        XCTAssertFalse(DJLine.queued(plain).contains("Remaster"))
        XCTAssertEqual(DJLine.queued(unspeakable), "Okay, that one’s next.")
    }

    func testTurnEndsOverSteadyMusicAndGivesUpOnSilence() {
        var noisy = TurnDetector(at: 0)
        noisy.hear("more energy please", at: 1)
        for time in stride(from: 1.0, to: 4, by: 0.03) { noisy.hear(level: 0.5, at: time) }
        XCTAssertTrue(noisy.isFinished(at: 4))
        // A beat is never steady, so it always sounds like somebody who goes on talking.
        var beat = TurnDetector(at: 0)
        beat.hear("more energy please", at: 1)
        for step in 0..<100 { beat.hear(level: step % 10 < 3 ? 0.6 : 0.1, at: 1 + Double(step) * 0.03) }
        XCTAssertTrue(beat.isFinished(at: 4))
        let silent = TurnDetector(at: 0)
        XCTAssertFalse(silent.isFinished(at: 6))
        XCTAssertTrue(silent.isFinished(at: 7.1))
    }

    func testTheWholeExchangeStaysOnStageFromFirstWordToReply() async {
        let (app, microphone, library, voice) = makeApp()
        app.settings.talksBetweenSongs = true
        await library.set(results: [song])
        app.send(.beginVoiceSteer(held: false))
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .listening)
        XCTAssertTrue(app.isMicrophoneLive)
        XCTAssertEqual(microphone.endsOnSilence, true)

        microphone.say("something mellow")
        XCTAssertEqual(app.conversation?.request, "something mellow")
        XCTAssertEqual(app.state, .listening, "Hearing words must not submit them")
        microphone.say("something mellow for a rainy evening")
        voice.length = .milliseconds(150)
        microphone.pause()
        for _ in 0..<600 where voice.lines.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(app.state, .speaking)
        XCTAssertEqual(app.conversation?.request, "something mellow for a rainy evening", "It's still there while Juju answers")
        XCTAssertEqual(app.conversation?.reply, voice.lines.last)
        await app.waitForCurrentAction()

        XCTAssertEqual(app.state, .playing)
        XCTAssertEqual(voice.lines.count, 1)
        XCTAssertNil(app.conversation)
        XCTAssertFalse(app.audioDirector.isDucking)
    }

    func testEndingARequestTwiceKeepsTheWords() async {
        let (app, microphone, library, _) = makeApp()
        await library.set(results: [song])
        microphone.closingTime = .milliseconds(80)
        app.send(.beginVoiceSteer(held: false))
        await app.waitForCurrentAction()
        microphone.say("play Nightcall by Kavinsky")
        microphone.pause() // The turn ends by itself…
        try? await Task.sleep(for: .milliseconds(20))
        app.send(.finishVoiceSteer) // …just as the listener taps send.
        await app.waitForCurrentAction()
        XCTAssertEqual(app.currentTrack?.id, song.id)
    }

    /// “Hey Siri, talk to Mai” pauses the song, then hands the audio back while
    /// the listener is already talking.
    func testSiriHandingBackTheAudioWaitsForTheListener() async {
        let (app, microphone, library, _) = makeApp()
        await play(app, library)
        app.audioDirector.onRemotePause?()
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .paused)
        app.send(.beginVoiceSteer(held: false))
        await app.waitForCurrentAction()
        app.audioDirector.onInterruptionEnded?()
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .listening)
        microphone.say("I love this song")
        app.send(.finishVoiceSteer)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .playing)
        let deadline = ContinuousClock.now + .seconds(1)
        while await library.resumes == 0, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
        let resumes = await library.resumes
        XCTAssertEqual(resumes, 1, "The song comes back once they've talked")
    }

    func testASongEndingLetsMaiFinishTheSentence() async {
        let (app, _, library, voice) = makeApp()
        app.settings.talksBetweenSongs = true
        await play(app, library)
        let next = Track.fixture(id: "retro", title: "Retrograde", artist: "James Blake")
        await library.set(results: [next])
        await say("queue Retrograde by James Blake", to: app)
        voice.length = .milliseconds(120)
        app.send(.submitSteering("what song is this?"))
        while app.state != .speaking { await Task.yield() }
        app.audioDirector.onStreamItemAutoAdvanced?(song.id, next.id)
        while app.currentTrack?.id != next.id { await Task.yield() }
        XCTAssertEqual(app.state, .speaking)
        XCTAssertTrue(app.audioDirector.isDucking)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .playing)
        XCTAssertFalse(app.audioDirector.isDucking)
    }

    func testSiriGetsItsAnswerWhenTheMusicStarts() async throws {
        let (app, _, library, voice) = makeApp()
        app.settings.talksBetweenSongs = true
        voice.length = .milliseconds(400)
        let song = Track.fixture(id: "sunset", title: "Sunset", artist: "The Midnight")
        await library.set(results: [song])
        let start = ContinuousClock.now
        try await SiriSession(mai: app).run(.submitSteering("play something by The Midnight"))
        XCTAssertLessThan(start.duration(to: .now), .milliseconds(400))
        XCTAssertEqual(app.currentTrack?.id, song.id)
        XCTAssertEqual(app.state, .speaking)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .playing)
        // Nothing to say this time, so the action itself is the answer.
        app.settings.talksBetweenSongs = false
        try await SiriSession(mai: app).run(.togglePlayPause)
        XCTAssertEqual(app.state, .paused)
    }

    func testMaiTakesTurnsWithSpotify() async {
        let (app, _, library, voice) = makeApp()
        app.settings.talksBetweenSongs = true
        app.send(.switchProvider(.spotify))
        await app.waitForCurrentAction()
        let track = Track(id: "s1", uri: "spotify:track:s1", title: "Sunset", artist: "The Midnight", album: nil, durationSeconds: 200, provider: .spotify)
        await library.set(results: [track])
        voice.library = library
        await say("play something by The Midnight", to: app)
        await say("what song is this?", to: app)
        let events = await library.events
        XCTAssertEqual(events, ["speak", "play", "pause", "speak", "resume"], "Never two sounds at once")
        XCTAssertEqual(app.state, .playing)

        var history = ConversationHistory()
        history.begin("play some jazz")
        history.note { $0.song = track }
        let prompt = Understanding.prompt("her older stuff", after: history, in: .init(playing: track, before: track, direction: Direction(artist: track.artist)))
        XCTAssertFalse(prompt.contains(track.artist) || prompt.contains(track.title), prompt)
    }

    func testAppleVoiceAlwaysEnds() async throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 22_050, channels: 1))
        func buffer(_ frames: AVAudioFrameCount) throws -> AVAudioPCMBuffer {
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: max(1, frames)))
            buffer.frameLength = frames
            return buffer
        }
        func length(of line: SystemLine) async throws -> Int {
            var samples = 0
            for try await chunk in line.speech { samples += chunk.samples.count }
            return samples
        }
        let interrupted = SystemLine()
        for frames: AVAudioFrameCount in [256, 0, 256] { interrupted.collect(try buffer(frames)) }
        interrupted.speechSynthesizer(AVSpeechSynthesizer(), didFinish: AVSpeechUtterance(string: ""))
        let whole = try await length(of: interrupted)
        XCTAssertEqual(whole, 512, "An empty buffer partway through isn't the end")

        let endless = SystemLine(gap: .milliseconds(60))
        endless.collect(try buffer(256))
        let heard = try await length(of: endless)
        XCTAssertEqual(heard, 256)
        let silent = try await length(of: SystemLine(patience: .milliseconds(60)))
        XCTAssertEqual(silent, 0)
    }

    func testHoldingEndsOnlyOnReleaseAndSilenceIsAnswered() async {
        let (app, microphone, _, _) = makeApp()
        app.send(.beginVoiceSteer(held: true))
        await app.waitForCurrentAction()
        XCTAssertEqual(microphone.endsOnSilence, false)
        app.send(.finishVoiceSteer)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .idle)
        XCTAssertEqual(app.conversation?.reply, "I didn’t catch that.")
        XCTAssertNil(app.lastError)
    }

    /// iOS shows its permission alert over the app, which makes it inactive.
    func testPermissionAlertDoesNotEndTheRequestButLeavingDoes() async {
        let (app, microphone, _, _) = makeApp()
        app.send(.beginVoiceSteer(held: false))
        await app.waitForCurrentAction()
        app.send(.scenePhaseChanged(.inactive))
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .listening)
        app.send(.scenePhaseChanged(.active))
        microphone.say("skip")
        XCTAssertEqual(app.conversation?.request, "skip")
        app.send(.scenePhaseChanged(.inactive))
        app.send(.scenePhaseChanged(.background))
        await app.waitForCurrentAction()
        XCTAssertNotEqual(app.state, .listening, "The microphone must not stay open in the background")
        XCTAssertFalse(app.isMicrophoneLive)
    }

    func testMissingMicrophoneExplainsItselfAndOffersTheKeyboard() async {
        let (app, microphone, library, _) = makeApp()
        await play(app, library)
        microphone.failure = MaiError.speechUnavailable("Allow the microphone for Mai in Settings to talk.")
        app.send(.beginVoiceSteer(held: false))
        await app.waitForCurrentAction()
        XCTAssertTrue(app.isListeningKeyboardMode)
        XCTAssertEqual(app.lastError, "Allow the microphone for Mai in Settings to talk.")
        app.send(.cancelVoiceSteer)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .playing)
        XCTAssertFalse(app.audioDirector.isDucking)
        XCTAssertNil(app.conversation)
    }

    func testRecognizerIsHintedWithTheListenersMusic() async {
        let (app, microphone, library, _) = makeApp()
        await play(app, library)
        app.memory.recordSignal(track: .fixture(id: "k", title: "Maria También", artist: "Khruangbin"), kind: .loved)
        app.send(.beginVoiceSteer(held: false))
        await app.waitForCurrentAction()
        XCTAssertEqual(microphone.hints.prefix(2), ["Juju", "Kavinsky"])
        XCTAssertTrue(microphone.hints.contains("Khruangbin"))
        XCTAssertTrue(microphone.hints.contains("Maria También"))
        XCTAssertLessThanOrEqual(microphone.hints.count, 100)
        XCTAssertEqual(Set(microphone.hints.map { $0.lowercased() }).count, microphone.hints.count)
        app.send(.cancelVoiceSteer)
        await app.waitForCurrentAction()
    }

    // MARK: - Hearts

    func testFeedbackPhrasesAreNotSongRequests() {
        for text in ["I love this song", "love this", "I like this one", "Like this song, please", "I really love this track!",
                     "favourite this", "Save this song", "add this to my likes", "Hey Mai, I love it"] {
            XCTAssertEqual(HeartCommand(text), .love, text)
        }
        for text in ["unlike this song", "remove the heart", "Remove this from my loved songs", "undo that like"] {
            XCTAssertEqual(HeartCommand(text), .remove, text)
        }
        for text in ["I don’t like this", "I don't love this song", "not feeling this one", "I hate this song"] {
            XCTAssertEqual(HeartCommand(text), .dislike, text)
        }
        for text in ["play Love This by Sade", "I love Daft Punk", "something like this", "more like this", "play I Like It by Cardi B",
                     "play this song by Air", "love songs", "I like jazz", "like Khruangbin but slower"] {
            XCTAssertNil(HeartCommand(text), text)
        }
    }

    func testLovingByVoiceKeepsTheSongAndCanBeUndone() async {
        let (app, _, library, _) = makeApp()
        await play(app, library)
        await library.set(results: [.fixture(id: "wrong", title: "This Song", artist: "Somebody")])
        await say("I like this song", to: app)
        await app.waitForHearts()
        XCTAssertEqual(app.currentTrack?.id, song.id, "It must not search for “This Song”")
        XCTAssertTrue(app.isCurrentTrackLoved)
        XCTAssertEqual(app.memory.lovedSongs().map(\.id), [song.id])
        app.send(.toggleLove)
        await app.waitForHearts()
        XCTAssertFalse(app.isCurrentTrackLoved)
        XCTAssertTrue(app.memory.lovedSongs().isEmpty)
        let model = await app.memory.fittedModel()
        XCTAssertEqual(model.updateCount, 0, "Taking back a heart also takes back its lesson")
        let hearts = await library.hearts
        XCTAssertEqual(hearts, ["+night", "-night"])
    }

    func testAHeartOutlivesListeningHistoryAndAnOutage() async {
        let (app, _, library, _) = makeApp()
        await play(app, library)
        await library.set(results: [song], failures: 1)
        app.send(.toggleLove)
        await app.waitForHearts()
        XCTAssertTrue(app.isCurrentTrackLoved)
        XCTAssertEqual(app.memory.unsentHearts(for: .youtubeMusic).map(\.track.id), [song.id])
        app.memory.pruneLedgerIfNeeded(now: Date().addingTimeInterval(60 * 86400), force: true)
        XCTAssertTrue(app.memory.isLoved(song))
        XCTAssertTrue(app.memory.isLoved(.fixture(id: "other-upload", title: "Nightcall", artist: "Kavinsky")))
        XCTAssertFalse(app.memory.isLoved(.fixture(id: "remix", title: "Nightcall (Remix)", artist: "Kavinsky")))
        app.send(.scenePhaseChanged(.background))
        app.send(.scenePhaseChanged(.active))
        await app.waitForHearts()
        let hearts = await library.hearts
        XCTAssertEqual(hearts, ["+night"])
        XCTAssertTrue(app.memory.unsentHearts(for: .youtubeMusic).isEmpty)
    }

    func testHeartsWaitForAnAccountAndOneRefusalDoesNotHoldUpTheRest() async {
        let (app, _, library, _) = makeApp()
        await play(app, library)
        await library.set(hasAccount: false)
        app.send(.toggleLove)
        app.addHeart(.fixture(id: "feather", title: "Feather", artist: "Nujabes"))
        await app.waitForHearts()
        XCTAssertEqual(Set(app.memory.unsentHearts(for: .youtubeMusic).map(\.track.id)), [song.id, "feather"])

        await library.set(hasAccount: true, refusing: [song.id])
        app.send(.scenePhaseChanged(.background))
        app.send(.scenePhaseChanged(.active))
        await app.waitForHearts()
        XCTAssertEqual(app.memory.unsentHearts(for: .youtubeMusic).map(\.track.id), [song.id])

        // This one was only ever loved in the account.
        app.removeHeart(.fixture(id: "account", title: "Midnight City", artist: "M83"))
        await app.waitForHearts()
        let hearts = await library.hearts
        XCTAssertEqual(hearts, ["+feather", "-account"])
        XCTAssertEqual(app.memory.lovedSongs().count, 2)
    }

    func testQuickTapsSettleOnTheLastChoice() async {
        let (app, _, library, _) = makeApp()
        await play(app, library)
        for _ in 0..<5 { app.send(.toggleLove) }
        await app.waitForHearts()
        XCTAssertTrue(app.isCurrentTrackLoved)
        let last = await library.hearts.last
        XCTAssertEqual(last, "+night")
        XCTAssertTrue(app.memory.unsentHearts(for: .youtubeMusic).isEmpty)
    }

    // MARK: - Names and speech

    func testMisheardNamesFindTheSongButOtherRecordingsDoNot() throws {
        let nightcall = Track.fixture(id: "1", title: "Nightcall", artist: "Kavinsky, Lovefoxxx")
        let feather = Track.fixture(id: "2", title: "Feather (feat. Cise Starr)", artist: "Nujabes")
        let remix = Track.fixture(id: "3", title: "Nightcall (Dustin N'Guyen Remix)", artist: "Kavinsky")
        let results = [remix, nightcall, feather]
        XCTAssertEqual(SongRequest("play Night Call by Kovinsky")?.closest(in: results)?.id, "1")
        XCTAssertEqual(SongRequest("play Feather by New Jabes")?.closest(in: results)?.id, "2")
        XCTAssertNil(SongRequest("play Midnight City by M83")?.closest(in: results))
        XCTAssertNil(SongRequest("play Nightcall by London Grammar")?.closest(in: [nightcall]))
        XCTAssertNil(SongRequest("play Nightcall by Kavinsky")?.closest(in: [remix]))
        let light = Track.fixture(id: "4", title: "Blinded by the Light", artist: "Manfred Mann's Earth Band")
        let man = Track.fixture(id: "5", title: "Stand By Your Man", artist: "Tammy Wynette")
        XCTAssertEqual(SongRequest("play Blinded by the Light")?.closest(in: [nightcall, light])?.id, "4")
        XCTAssertEqual(SongRequest("put on Stand by Your Man")?.closest(in: [light, man])?.id, "5")
    }

    func testJujuKnowsItsNameFromTheMusic() {
        for (said, meant) in [("Hey Juju, play some jazz", "play some jazz"), ("Juju, let’s dance!", "let’s dance!"), ("thanks Juju", "thanks"), ("play some jazz, Juju", "play some jazz"),
                              ("hej juju spil noget roligt", "spil noget roligt"), ("Hey Mai, put on some Khruangbin", "put on some Khruangbin"),
                              ("play some juju music", "play some juju music"), ("Juju by Siouxsie and the Banshees", "Juju by Siouxsie and the Banshees"), ("play JUJU", "play JUJU"), ("hey juju", "hey juju")] {
            XCTAssertEqual(Phrase.withoutName(said), meant)
        }
        XCTAssertEqual(Direction.understand("some juju music")?.style, "jùjú")
    }

    func testWhatSomeoneLikesIsAWish() {
        let playing = Track.fixture(id: "n", title: "Nightcall", artist: "Kavinsky")
        for (words, quality) in [("play this for my mom, she likes it calmer", Direction.Quality.calm), ("we want something faster", .fast), ("hun kan bedst lide det roligt", .calm)] {
            guard case .steer(let direction, _)? = FollowUp(words, after: ConversationHistory(), in: .init(playing: playing)) else { XCTFail(words); continue }
            XCTAssertTrue(direction.qualities.contains(quality), words)
        }
        for words in ["I love this band", "she likes it", "we had this at our wedding", "I want to break free"] {
            if case .steer? = FollowUp(words, after: ConversationHistory(), in: .init(playing: playing)) { XCTFail(words) }
        }
    }

    func testSongsAnswerToTheNamePeopleUse() {
        func find(_ request: String, _ songs: (String, String)...) -> String? {
            SongRequest(request)?.closest(in: songs.enumerated().map { .fixture(id: "\($0.offset)", title: $0.element.0, artist: $0.element.1) })?.title
        }
        let remaster = "Blackbird (Remastered 2009)"
        XCTAssertEqual(find("play blackbird by the beatles", ("Blackbird (Take 28)", "The Beatles"), ("Blackbird (2018 Mix)", "The Beatles"),
                            (remaster, "The Beatles")), remaster)
        for (request, title, artist) in [
            ("play blackbyrd by the beetles", "Blackbird - Remastered 2009", "The Beatles"),
            ("play sweet dreams by eurythmics", "Sweet Dreams (Are Made of This) - 2005 Remaster", "Eurythmics, Annie Lennox, Dave Stewart"),
            ("play satisfaction by the rolling stones", "(I Can't Get No) Satisfaction - Mono Version", "The Rolling Stones"),
            ("play i can't get no satisfaction by the rolling stones", "(I Can't Get No) Satisfaction (Mono)", "The Rolling Stones"),
            ("play dock of the bay by otis redding", "(Sittin' On) the Dock of the Bay", "Otis Redding"),
            ("play my heart will go on by celine dion", "My Heart Will Go On (Love Theme from \"Titanic\")", "Céline Dion"),
            ("play danger zone by kenny loggins", "Danger Zone - From \"Top Gun\" Original Soundtrack", "Kenny Loggins"),
            ("play rasputin by boney m", "Rasputin - 7\" Version", "Boney M."),
            ("play killing me softly by fugees", "Killing Me Softly With His Song", "Fugees, Ms. Lauryn Hill"),
            ("play my way by frank sinatra", "My Way - 2008 Remastered", "Frank Sinatra"),
        ] {
            XCTAssertEqual(find(request, ("Something Else", artist), (title, artist)), title, request)
        }
        XCTAssertEqual(find("play superstition by stevie wonder", ("Superstition", "Stevie Ray Vaughan"),
                            ("Superstition - Single Version", "Stevie Wonder")), "Superstition - Single Version")
        // Given the choice, the plain recording comes first.
        XCTAssertEqual(find("play halo by beyonce", ("Halo (Mono)", "Beyoncé"), ("Halo (For You)", "Beyoncé"), ("Halo", "Beyoncé")), "Halo")
        XCTAssertEqual(find("play halo remastered by beyonce", ("Halo", "Beyoncé"), ("Halo (2019 Remaster)", "Beyoncé")), "Halo (2019 Remaster)")
        XCTAssertEqual(find("play love me by elvis presley", ("Love Me Tender", "Elvis Presley"), ("Love Me", "Elvis Presley")), "Love Me")
        XCTAssertNil(find("play killing me softly by roberta flack", ("Killing Me Softly With His Song", "Fugees")))
        // A different performance still has to be named.
        for other in ["Live at Wembley", "Live / Remastered 2009", "Acoustic", "Dustin Remix", "Club Mix", "Demo", "Part Two", "Take 28",
                      "Interlude", "Taylor's Version", "Instrumental", "Sped Up"] {
            XCTAssertNil(find("play halo by beyonce", ("Halo (\(other))", "Beyoncé")), other)
            XCTAssertNil(find("play halo by beyonce", ("Halo - \(other)", "Beyoncé")), other)
        }
    }

    func testLinesAreWrittenForTheEar() {
        XCTAssertEqual(SpokenText.prepare("That’s “1999” by Prince & the Revolution — a classic"),
                       ["That's nineteen ninety nine by Prince and the Revolution, a classic."])
        XCTAssertEqual(SpokenText.prepare("some 80s soul at 9:30. Up next: Get Lucky (feat. Pharrell Williams)"),
                       ["Some eighties soul at nine thirty.", "Up next: Get Lucky."])
        XCTAssertEqual(SpokenText.prepare("  "), [])
        XCTAssertEqual(SpokenText.spellNumbers("in 2004, 100% of the 3rd set"), "in two thousand four, one hundred percent of the third set")
        XCTAssertEqual(SpokenText.spellNumbers("the 1st, 12th, 20th and 21st"), "the first, twelfth, twentieth and twenty first")
    }

    func testCaptionsFollowTheVoiceWordByWord() {
        let voice = VoiceActivity()
        voice.begin("Nice pick. Staying right there.")
        XCTAssertEqual(voice.spokenWords, 0)
        var counts: [Int] = []
        for step in 0...20 { voice.follow(SpeechProgress(level: 0.4, fraction: Double(step) / 20)); counts.append(voice.spokenWords) }
        XCTAssertEqual(counts.first, 1)
        XCTAssertEqual(counts.last, 5)
        XCTAssertEqual(counts, counts.sorted())
        voice.follow(SpeechProgress(level: 0, fraction: 0.2))
        XCTAssertEqual(voice.spokenWords, 5, "A caption never goes backwards")
    }

    func testMovementBendsInsteadOfRestarting() {
        let motion = CompanionMotion()
        var pose = CompanionMotion.Pose()
        var date = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func step(_ count: Int) -> [Double] {
            (0..<count).map { _ in
                date += 1.0 / 60
                motion.advance(to: date, pose: pose, sound: 0.8)
                return motion.bars.value
            }
        }
        _ = step(2)
        pose.state = .speaking
        let opening = step(8)
        pose.state = .listening
        let closing = step(60)
        pose.energy = 0.9 // A new mood changes the tempo, not the position.
        let before = motion.beat
        _ = step(1)
        XCTAssertLessThan(abs(motion.beat - before), 0.2)
        let path = opening + closing
        XCTAssertLessThan(zip(path, path.dropFirst()).map { abs($1 - $0) }.max() ?? 1, 0.16, "No single frame jumps")
        XCTAssertEqual(path.last ?? 1, 0, accuracy: 0.02)
        date += 30 // Returning from the background must not fast-forward.
        let time = motion.time
        _ = step(1)
        XCTAssertLessThan(abs(motion.time - time), 0.2)
    }

    func testSessionRuleAppliesWhenTheListenerNamesANewStyleAndSkips() async throws {
        let (app, _, library, _) = makeApp()
        await library.openCatalogue()
        for request in ["only women today", "play some jazz"] {
            await say(request, to: app)
            let song = try XCTUnwrap(app.currentTrack, request)
            for track in [song] + app.upcomingQueue {
                XCTAssertTrue(Crate.entry(for: track.leadArtist)?.has(.female) == true, track.artist)
            }
        }
        app.send(.next)
        await app.waitForCurrentAction()
        let next = try XCTUnwrap(app.currentTrack)
        XCTAssertTrue(([next] + app.upcomingQueue).allSatisfy { Crate.entry(for: $0.leadArtist)?.has(.female) == true })
    }

    func testARecordingCanBeLeftOutOfAnArtistRequest() async throws {
        let (app, _, library, _) = makeApp()
        await library.set(results: ["Dancing Queen", "Waterloo", "SOS"].map {
            .fixture(id: $0, title: $0, artist: "ABBA")
        })
        await say("play Abba but not Dancing Queen", to: app)
        let song = try XCTUnwrap(app.currentTrack)
        XCTAssertEqual(Set(([song] + app.upcomingQueue).map(\.title)), Set(["Waterloo", "SOS"]))
    }

    func testNoArtistTwiceSurvivesAChangeOfDirectionAndAClear() async throws {
        let (app, _, library, _) = makeApp()
        await library.openCatalogue()
        var heard = Set<String>()
        for request in ["play some jazz", "never the same artist twice", "play some jazz"] {
            await say(request, to: app)
            let song = try XCTUnwrap(app.currentTrack, request)
            let artists = ([song] + app.upcomingQueue).map(\.leadArtist)
            if request != "play some jazz" || !heard.isEmpty {
                XCTAssertEqual(artists.count, Set(artists).count)
                // The song that is on may finish. The rule is about what comes next.
                XCTAssertTrue(heard.isDisjoint(with: request.hasPrefix("never") ? Array(artists.dropFirst()) : artists))
            }
            heard.insert(song.leadArtist)
        }
        await say("clear the limits", to: app)
        await library.openCatalogue(false)
        await library.set(results: ["Waterloo", "SOS"].map { .fixture(id: $0, title: $0, artist: "ABBA") })
        await say("play ABBA", to: app)
        let first = try XCTUnwrap(app.currentTrack)
        XCTAssertEqual(Set(([first] + app.upcomingQueue).map(\.title)), Set(["Waterloo", "SOS"]))
    }

    func testCleanAndShortSurviveRefillsWithoutAssumingMissingBadgesAreSafe() async throws {
        let (app, _, library, _) = makeApp()
        func record(_ artist: String, _ id: String, _ label: Bool?, _ seconds: Double) -> Track {
            Track(id: id, uri: "", title: id, artist: artist, album: nil, durationSeconds: seconds,
                  provider: .youtubeMusic, isExplicit: label)
        }
        let songs = (0..<18).map { record("Band \($0)", "Short \($0)", false, 150) }
        await library.set(results: songs + [record("Other", "Long", false, 210),
                                           record("Other", "Marked", true, 120), record("Other", "Unknown", nil, 120)])
        await say("nothing with swearing, my kids are here", to: app)
        let current = try XCTUnwrap(app.currentTrack)
        XCTAssertTrue(([current] + app.upcomingQueue).allSatisfy { $0.isExplicit == false })
        await say("no song longer than three minutes", to: app)
        for _ in 0..<9 {
            let first = try XCTUnwrap(app.currentTrack)
            XCTAssertTrue(([first] + app.upcomingQueue).allSatisfy { $0.isExplicit == false && ($0.durationSeconds ?? 181) <= 180 })
            app.send(.next)
            await app.waitForCurrentAction()
        }
    }
}
