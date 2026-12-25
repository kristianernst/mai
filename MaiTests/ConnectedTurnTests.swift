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
    /// Knows everybody but Xyzzy, and half of a mixed bag is by Coldplay.
    func searchTracks(query: String, limit: Int) async throws -> [Track] {
        await slow[query]?.hold()
        if query.localizedCaseInsensitiveContains("xyzzy") { return [] }
        if let (title, artist) = Care.holdingOn.first(where: { query.contains($0.0) }) { return [.fixture(id: title, title: title, artist: artist, provider: kind)] }
        if query.localizedCaseInsensitiveContains("hurt") { return [.fixture(id: "hurt", title: "Hurt", artist: "Johnny Cash", provider: kind)] }
        if query.localizedCaseInsensitiveContains("mixed bag") { return (1...4).map { .fixture(id: "bag\($0)", title: "Mixed Bag \($0)", artist: $0 % 2 == 0 ? "Coldplay" : "Band \($0)", provider: kind) } }
        return (1...4).map { .fixture(id: "\(query)-\($0)", title: "Song \($0)", artist: query, provider: kind) }
    }
    func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { track.id == "secret" ? (1...4).map { .fixture(id: "near\($0)", title: "Near \($0)", artist: "Neighbour \($0)", provider: kind) } : [] }
    /// There's a list of breakup songs, slow ones as well.
    func fetchTopic(_ topic: String) async throws -> [Track] { topic.contains("breakup") ? (1...24).map { .fixture(id: "\(topic)\($0)", title: "Goodbye \($0)", artist: "Singer \($0)", provider: kind) } : [] }
    /// What it plays, once somebody asks for a player that says so, and what the next set waits for.
    private var now: [Track]?, start: SlowStep?, isObedient = false
    /// An obedient one gives nothing to whoever is gone by the time the songs are there.
    func startsSlowly(_ step: SlowStep, isObedient: Bool = false) { (now, start, self.isObedient) = (isObedient ? nil : [], step, isObedient) }
    func playSet(tracks: [Track]) async throws {
        await start?.hold()
        if isObedient { try Task.checkCancellation() }
        if now != nil { now = tracks }
    }
    func enqueue(track: Track) async throws {}
    func pause() async throws {}
    func resume() async throws {}
    func stop() async {}
    func seek(to seconds: Double) async throws {}
    func currentPlayback() async throws -> PlaybackSnapshot {
        guard let now, let song = now.first else { return .empty }
        return PlaybackSnapshot(currentTrack: song, isPlaying: true, elapsedSeconds: 20, durationSeconds: 210, upcoming: Array(now.dropFirst()))
    }
}

private final class Voice: VoiceOutputEngine, @unchecked Sendable {
    private let lock = NSLock()
    private var spoken: [String] = [], slow: SlowStep?
    var lines: [String] { lock.withLock { spoken } }
    func talksSlowly(_ step: SlowStep) { lock.withLock { slow = step } }
    func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws {
        let slow = lock.withLock { spoken.append(text); return slow }
        await slow?.hold()
    }
    func stopSpeaking() async {}
}

/// What a connected model proposes, and what the app makes of it.
@MainActor
final class ConnectedTurnTests: XCTestCase {
    private let retro = Track.fixture(id: "retro", title: "Retrograde", artist: "James Blake")
    private var apple = Shelf(.appleMusic)

    private func makeApp(_ replies: [FakeOpenAI.Reply] = [], from source: MusicProviderKind = .youtubeMusic,
                         accounts: [MusicProviderKind: any MusicAccount] = [:]) async -> (MaiOrchestrator, FakeOpenAI, Shelf, Voice) {
        let defaults = UserDefaults(suiteName: "mai.connected.\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults, useKeychain: false)
        settings.musicProvider = source
        let youtube = Shelf(.youtubeMusic), apple = Shelf(.appleMusic), voice = Voice(), server = FakeOpenAI.start(replies)
        let account = ChatGPTAccount.fake(server, defaults: defaults)
        await account.signIn()
        XCTAssertEqual(account.stage, .signedIn)
        let app = MaiOrchestrator(
            settings: settings, memory: TasteMemoryStore(inMemory: true),
            audioDirector: AudioDirector(), lyricsService: LyricsService(session: MockURLProtocol.makeSession()),
            sources: MusicSources([.youtubeMusic: youtube, .spotify: Shelf(.spotify), .appleMusic: apple], accounts: accounts),
            onDeviceAgent: LocalHeuristicAgent(), chatGPT: account,
            cloudAgent: CloudAPIAgent(apiKeyProvider: { "" }, chatGPT: account, terms: { await MainActor.run { settings.musicProvider.service.terms } },
                                      responses: OpenAIResponses(session: server.session)),
            systemVoice: voice, cloudVoice: voice
        )
        self.apple = apple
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

    private func skip(_ app: MaiOrchestrator, _ times: Int = 1) async {
        for _ in 0..<times {
            app.send(.next)
            await app.waitForCurrentAction()
            for place in [0.0, 5, 10] { app.diary.hear(place) }
        }
    }

    private func hurt(on kind: MusicProviderKind = .youtubeMusic) -> Track { .fixture(id: "hurt", title: "Hurt", artist: "Johnny Cash", provider: kind) }

    // MARK: - What it may do

    func testNothingFromASentenceThatAsksForPrivacyIsWrittenDown() async {
        let (app, _, _, voice) = await makeApp([.perform(.remember, "blue shoes"), .perform(.privateOn)])
        await say("just between you and me, I love blue shoes", to: app)
        XCTAssertTrue(app.memory.isPrivate)
        XCTAssertTrue(app.memory.notes.isEmpty)
        XCTAssertEqual(app.conversationStore.turns(), [])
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
        let (app, server, _, voice) = await makeApp([.perform(.swap, "Retrograde|Xyzzy"), .says("I don’t know Xyzzy. Who’s it by?")])
        await play(hurt(), in: app)
        await play(retro, next: true, in: app)
        await say("swap Retrograde for Xyzzy", to: app)
        XCTAssertEqual(app.upcomingQueue.first?.id, "retro")
        XCTAssertTrue(server.seen("/responses").last?.results.last?.contains("nothing was swapped") == true)
        XCTAssertEqual(voice.lines.last, "I don’t know Xyzzy. Who’s it by?")
    }

    func testTakingItBackIsAboutWhatWasJustWrittenDown() async {
        let (app, _, _, voice) = await makeApp([.perform(.remember, "I love techno"), .says("Done."), .perform(.undo), .says(".")])
        await play(hurt(), in: app)
        await say("I love techno", to: app)
        XCTAssertEqual(app.memory.notes.map(\.text), ["I love techno"])
        await say("oh, scrap that", to: app)
        XCTAssertTrue(app.memory.notes.isEmpty)
        XCTAssertEqual(voice.lines.last, "Okay, forgotten.")
        XCTAssertEqual(app.currentTrack?.id, "hurt")
    }

    func testTheSongBeforeIsTheOneBefore() async {
        let (app, server, _, _) = await makeApp([.perform(.about, "previous"), .says("Hurt.")])
        await play(hurt(), in: app)
        for place in [0.0, 5, 10] { app.diary.hear(place) }
        await play(retro, in: app)
        await say("what was on just now?", to: app)
        XCTAssertEqual(server.seen("/responses").last?.results, ["Hurt by Johnny Cash."])
    }

    func testAMoveIsDanced() async {
        let (app, server, _, voice) = await makeApp([.perform(.trick, "the hoovering dad"), .perform(.trick, "a backflip"), .says("Only the backflip, so here it is.")])
        await say("do the hoovering dad, or a backflip", to: app)
        XCTAssertTrue(server.seen("/responses").dropFirst().first?.results.first?.contains("moonwalk") == true, "It reads which moves there are")
        XCTAssertEqual(app.trick, .somersault)
        XCTAssertEqual(app.trickCount, 1)
        XCTAssertEqual(voice.lines, ["Only the backflip, so here it is."])
    }

    // MARK: - What it sees

    private func song(_ name: String) -> Track { .fixture(id: name, title: "Title \(name)", artist: "Artist \(name)") }

    /// Everything the model read for its first or last answer.
    private func read(_ server: FakeOpenAI, first: Bool = false) -> String {
        let bodies = server.seen("/responses").map(\.body)
        return (first ? bodies.first : bodies.last)??["instructions"]?.text ?? ""
    }

    private func listened(to song: Track, _ end: RecallPlay.End, in app: MaiOrchestrator) {
        app.diary.begin(song, requested: false)
        for place in [0.0, 5, 10] { app.diary.hear(place) }
        app.diary.finish(end)
    }

    func testItSeesWhatPlaysWhatWaitsAndWhatJustPlayed() async {
        let (app, server, _, _) = await makeApp([.says("Title two.")])
        listened(to: hurt(), .completed, in: app)
        listened(to: song("loud"), .skipped, in: app)
        await play(retro, in: app)
        for name in ["three", "two"] { await play(song(name), next: true, in: app) }
        await say("what's next?", to: app)
        let seen = read(server)
        for line in ["Playing: Retrograde by James Blake", "Just before, the latest first: Title loud by Artist loud (skipped); Hurt by Johnny Cash.\n", "\n1 Title two by Artist two", "\n2 Title three by Artist three"] {
            XCTAssertTrue(seen.contains(line), "\(line)\n\(seen.suffix(600))")
        }
        await app.diary.deleteAll()
        server.answer([.says("I don’t know.")])
        await say("and before that?", to: app)
        XCTAssertFalse(read(server).contains("Just before"), "What they deleted is gone here, too")
    }

    /// The numbers stay what they were when the request began, however much goes meanwhile.
    func testANumberIsASongInTheQueue() async {
        let steps: [([FakeOpenAI.Reply], [String])] = [
            ([.perform(.remove, "1, 3"), .perform(.remove, "2")], ["d"]), ([.perform(.remove, "2 and 4")], ["a", "c"]),
            ([.calls([("put_songs", #"{"songs":["4","2"],"place":"instead"}"#)])], ["d", "b"]), ([.perform(.swap, "2 | Hurt by Johnny Cash")], ["a", "hurt", "c", "d"])
        ]
        for (calls, left) in steps {
            let (app, _, _, _) = await makeApp(calls + [.says("Done.")])
            await play(retro, in: app)
            for name in ["d", "c", "b", "a"] { await play(song(name), next: true, in: app) }
            await say("go on then", to: app)
            XCTAssertEqual(app.upcomingQueue.map(\.id), left)
        }
    }

    func testMusicFromAPrivateSessionIsNeverSeen() async {
        let (app, server, _, voice) = await makeApp([.perform(.about, "title"), .says("No idea."), .perform(.play, "Hurt by Johnny Cash"), .says("Here."), .perform(.about, "previous"), .says("No idea."), .perform(.undo), .says("Okay."), .says("2002.")])
        app.setPrivate(true)
        for name in ["one", "two"] { await play(song(name), in: app) }
        await play(song("three"), next: true, in: app)
        app.setPrivate(false)
        await say("what's this?", to: app)
        XCTAssertEqual(voice.lines.last, "This is Title two, by Artist two.", "The phone still knows")
        await say("play Hurt by Johnny Cash", to: app)
        await say("what was on before?", to: app)
        await say("never mind", to: app)
        await say("nice, what year is it from?", to: app)
        XCTAssertEqual(app.currentTrack?.id, "hurt", "Nobody goes back to it either")
        XCTAssertTrue(read(server).contains("Playing: Hurt by Johnny Cash"), "They chose this one in the open")
        for body in server.seen("/responses").map({ "\($0.body ?? .null)" }) { for name in ["one", "two", "three"] { XCTAssertFalse(body.contains("Title \(name)"), body) } }
    }

    private func fill(_ app: MaiOrchestrator, _ names: [String], _ kind: MusicProviderKind = .youtubeMusic) async {
        await play(.fixture(id: "on", title: "Title on", artist: "Artist on", provider: kind), in: app)
        for name in names.reversed() { await play(.fixture(id: name, title: "Title \(name)", artist: "Artist \(name)", provider: kind), next: true, in: app) }
    }
    private func put(_ songs: String..., place: String) -> FakeOpenAI.Reply { .calls([("put_songs", #"{"songs":["\#(songs.joined(separator: #"",""#))"],"place":"\#(place)"}"#)]) }
    private func lookUp(_ words: String) -> FakeOpenAI.Reply { .calls([("search_catalog", #"{"query":"\#(words)"}"#)]) }
    private var today: String { Date.now.formatted(.iso8601.year().month().day().dateSeparator(.dash)) }

    /// While their likes play, the queue is the list of their likes. The phone knows it, and it stays there, also when they come back to it.
    func testNobodySeesWhichLikesPlay() async {
        let (app, server, _, voice) = await makeApp([.perform(.playLiked), .says("."), .perform(.about, "next"), .says("No idea."), .perform(.play, "Hurt by Johnny Cash"), .says("Here."), .says("1994."), .perform(.undo), .says("."), .says("A good one.")], from: .appleMusic)
        for name in ["c", "b", "a"] { app.addHeart(.fixture(id: name, title: "Title \(name)", artist: "Artist \(name)", provider: .appleMusic)) }
        await say("play my liked songs", to: app)
        await say("what's next?", to: app)
        XCTAssertEqual(voice.lines.last, "Next up is Title b, by Artist b.")
        await say("play Hurt by Johnny Cash", to: app)
        await say("what year is this from?", to: app)
        XCTAssertTrue(read(server).contains("Playing: Hurt by Johnny Cash"))
        await say("never mind, back to before", to: app)
        XCTAssertEqual(app.currentTrack?.id, "a")
        await say("who sings this?", to: app)
        for body in server.seen("/responses").map({ "\($0.body ?? .null)" }) { for name in ["a", "b", "c"] { XCTAssertFalse(body.contains("Title \(name)"), String(body.suffix(700))) } }
    }

    /// Nobody else hears which songs were on when somebody was having a hard time, and nobody writes it down.
    func testSongsForAHardMomentAreNobodysBusiness() async {
        for words in ["play songs about suicide", "I'm having a panic attack", "I feel so empty today"] {
            let (app, server, _, _) = await makeApp([.says("A song."), .perform(.play, "Hurt by Johnny Cash"), .says("Here."), .perform(.lookBack, today), .perform(.about, "previous"), .perform(.undo), .says("Okay.")])
            await say(words, to: app)
            let songs = ([app.currentTrack].compactMap(\.self) + app.upcomingQueue).map(\.title)
            XCTAssertFalse(songs.isEmpty, words)
            for place in [0.0, 5, 10] { app.diary.hear(place) }
            await say("what's next?", to: app)
            await say("play Hurt by Johnny Cash", to: app)
            await say("what did we play today, and right before this?", to: app)
            XCTAssertEqual(app.currentTrack?.id, "hurt", "Nobody goes back to it either")
            for body in server.seen("/responses").map({ "\($0.body ?? .null)" }) { for song in songs { XCTAssertFalse(body.contains(song), "\(words): \(song)") } }
            let plays = await app.diary.plays().map(\.track.title)
            XCTAssertTrue(Set(plays).isDisjoint(with: songs), "\(words): \(plays)")
            XCTAssertTrue(app.memory.snapshot(recentFromProvider: [], likedFromProvider: []).recentTracks.allSatisfy { !songs.contains($0.title) }, words)
        }
    }

    /// Whoever speaks up while the player is still starting gets the music all the same.
    func testMusicThatStartsLateIsKnownToNobodyElseEither() async {
        for (words, calls, first) in [("play my liked songs", [FakeOpenAI.Reply.perform(.playLiked), .says(".")], "Title b"), ("play songs about suicide", [], Care.holdingOn[0].0)] {
            let (app, server, _, _) = await makeApp(calls + [.says("No idea.")], from: .appleMusic), slow = SlowStep()
            for name in ["b", "a"] { app.addHeart(.fixture(id: name, title: "Title \(name)", artist: "Artist \(name)", provider: .appleMusic)) }
            await fill(app, ["x", "y"], .appleMusic)
            await apple.startsSlowly(slow)
            app.send(.submitSteering(words))
            await slow.start()
            app.send(.toggleKeyboardSteer)
            await slow.end()
            for _ in 0..<300 where app.currentTrack?.id == "on" { try? await Task.sleep(for: .milliseconds(20)) }
            XCTAssertNotEqual(app.currentTrack?.id, "on", words)
            await say("what's the capital of Peru?", to: app)
            for body in server.seen("/responses").map({ "\($0.body ?? .null)" }) { XCTAssertFalse(body.contains(first), "\(words): \(body.suffix(500))") }
        }
    }

    /// “Only songs I know” is a list of likes, also when anything goes again. So is “the songs I liked today”.
    func testLikesByAnotherNameAreStillLikes() async {
        for (words, calls) in [("only songs I know", [FakeOpenAI.Reply.perform(.limits, "only songs i know"), .says("Only those.")]), ("play the songs I liked today", [.breaks(nil)])] {
            let (app, server, _, _) = await makeApp(calls + [.perform(.limits, "anything goes"), .says("Okay."), .says("Lima.")], from: .appleMusic)
            let names = (0..<30).map { "l" + String(UnicodeScalar(97 + $0 / 26)!) + String(UnicodeScalar(97 + $0 % 26)!) }
            for name in names {
                let song = Track.fixture(id: name, title: "Title \(name)", artist: "Artist \(name)", provider: .appleMusic)
                app.addHeart(song)
                if words.contains("today"), names.prefix(3).contains(name) { await play(song, in: app); for place in [0.0, 5, 10] { app.diary.hear(place) } }
            }
            await say(words, to: app)
            await app.waitForOrders()
            let waits = app.upcomingQueue.map(\.title)
            XCTAssertFalse(waits.isEmpty, words)
            let asked = server.seen("/responses").count
            await say("anything goes", to: app)
            await say("what's the capital of Peru?", to: app)
            for body in server.seen("/responses").dropFirst(asked).map(\.instructions) { for title in waits { XCTAssertFalse(body.contains(title), "\(words): \(title)") } }
        }
    }

    /// Private is off again while the player still starts a song from it. Or it played hearts that everybody had heard tonight.
    func testWhatWasChosenInPrivateStaysThere() async {
        let (app, server, _, _) = await makeApp([.says("Lima.")], from: .appleMusic), slow = SlowStep()
        await fill(app, ["a", "b"], .appleMusic)
        app.setPrivate(true)
        await apple.startsSlowly(slow)
        app.send(.submitSteering("play Hurt by Johnny Cash"))
        await slow.start()
        app.setPrivate(false)
        await slow.end()
        for _ in 0..<300 where app.currentTrack?.id != "hurt" { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(app.currentTrack?.id, "hurt")
        for place in [0.0, 5, 10] { app.diary.hear(place) }
        let plays = await app.diary.plays().map(\.track.id)
        XCTAssertFalse(plays.contains("hurt"))
        await say("what's the capital of Peru?", to: app)
        XCTAssertFalse(read(server).contains("Hurt"), String(read(server).suffix(400)))

        let (hearts, other, _, _) = await makeApp([.says("Lima.")])
        for name in ["c", "b", "a"] {
            await play(song(name), in: hearts)
            hearts.addHeart(song(name))
        }
        hearts.setPrivate(true)
        await say("play my liked songs", to: hearts)
        hearts.setPrivate(false)
        XCTAssertEqual(hearts.upcomingQueue.map(\.id), ["b", "c"])
        await say("what's the capital of Peru?", to: hearts)
        XCTAssertTrue(read(other).contains("You can’t see which"), String(read(other).suffix(400)))
    }

    /// The wish comes back long after its first songs, and it still says what they asked for.
    func testWhatTheyAskedForInPrivateIsNeverSeenLater() async {
        for (words, isPrivate) in [("play some techno", true), ("I'm having a panic attack", false)] {
            let (app, server, _, _) = await makeApp([.perform(.add, "a mixed bag"), .says("Added."), .says("Lima.")])
            await fill(app, ["a", "b"])
            app.setPrivate(isPrivate)
            await say(words, to: app)
            let secret = Set(app.upcomingQueue.map(\.id))
            XCTAssertFalse(secret.isEmpty, words)
            app.setPrivate(false)
            await say("add a mixed bag at the end", to: app)
            await app.waitForOrders()
            // Their own songs play, and then it goes on with the wish.
            for _ in 0..<30 {
                if app.upcomingQueue.isEmpty {
                    app.startProactiveRefill()
                    await app.waitForRefill()
                }
                await skip(app)
            }
            let plays = Set(await app.diary.plays().map(\.track.id))
            XCTAssertTrue(plays.contains("bag1"), words)
            XCTAssertTrue(plays.isSubset(of: ["on", "a", "b", "bag1", "bag2", "bag3", "bag4"]), "\(words): \(plays)")
            await say("what's the capital of Peru?", to: app)
            XCTAssertTrue(read(server).contains("You can’t see which"), "\(words): \(read(server).suffix(300))")
        }
    }

    /// “A bit calmer”, “more like this” and “more by them” in the open are still about what they chose in private.
    func testSteeringAPrivateWishKeepsItPrivate() async {
        for (wish, words, call) in [
            ("play some techno", "a bit calmer please", .perform(.adjust, "calmer")), ("play breakup songs", "a bit slower", .perform(.adjust, "slower")),
            (nil, "more like this", .perform(.playSimilar)), (nil, "more by them", .perform(.addNext, "current artist")), (nil, "something calmer", .perform(.adjust, "calmer"))
        ] as [(String?, String, FakeOpenAI.Reply)] {
            let (app, server, _, _) = await makeApp([call, .says("."), .says("Lima.")])
            await fill(app, ["a", "b"])
            app.setPrivate(true)
            if let wish { await say(wish, to: app) } else { await play(song("secret"), in: app) }
            app.setPrivate(false)
            let before = app.upcomingQueue
            await say(words, to: app)
            XCTAssertNotEqual(app.upcomingQueue, before, words)
            for place in stride(from: 0.0, through: 205, by: 5) { app.diary.hear(place) }
            // All of it, until only the last one is on.
            await skip(app, app.upcomingQueue.count)
            let (asks, plays) = (await app.diary.asks(), await app.diary.plays())
            XCTAssertTrue(asks.isEmpty, "\(wish ?? words): \(asks)")
            XCTAssertTrue(plays.isEmpty, "\(wish ?? words): \(plays.map(\.track.id))")
            await say("what's the capital of Peru?", to: app)
            XCTAssertTrue(read(server).contains("You can’t see which"), wish ?? words)
        }
    }

    /// What they ask for in the open has nothing to do with it any more. The phone answers when the connection breaks.
    func testAnOpenWishIsSeenAgain() async {
        for words in ["something calm", "play some jazz", "play something happy", "play Hurt by Johnny Cash"] {
            let (app, server, _, _) = await makeApp([.breaks(nil), .says("Lima.")])
            await fill(app, ["a", "b"])
            app.setPrivate(true)
            await say("play some techno", to: app)
            app.setPrivate(false)
            await say(words, to: app)
            for place in [0.0, 5, 10] { app.diary.hear(place) }
            let plays = await app.diary.plays().map(\.track.id)
            XCTAssertEqual(plays, [app.currentTrack?.id].compactMap(\.self), words)
            await say("what's the capital of Peru?", to: app)
            XCTAssertTrue(read(server).contains("Playing: \(app.currentTrack?.plainTitle ?? "?") by"), "\(words): \(read(server).suffix(300))")
        }
    }

    /// It would say which song it was.
    func testAnotherVersionOfASecretSongIsSecret() async {
        let (app, server, _, _) = await makeApp([.says("Lima.")])
        app.setPrivate(true)
        await play(song("secret"), in: app)
        app.setPrivate(false)
        await play(.fixture(id: "cover", title: "Title secret (Live)", artist: "Somebody Else"), next: true, in: app)
        await skip(app)
        XCTAssertEqual(app.currentTrack?.id, "cover")
        let plays = await app.diary.plays()
        XCTAssertTrue(plays.isEmpty)
        await say("what's the capital of Peru?", to: app)
        XCTAssertTrue(read(server).contains("You can’t see which"))
    }

    /// While their likes play, looking back is the phone's business, too.
    func testNobodyLooksBackAtTheLikesThatPlay() async {
        let (app, server, _, _) = await makeApp([.perform(.playLiked), .says("."), .perform(.lookBack, today), .says("No idea.")])
        for name in ["c", "b", "a"] { app.addHeart(song(name)) }
        await say("play my liked songs", to: app)
        for place in [0.0, 5, 10] { app.diary.hear(place) }
        await skip(app)
        await say("what was that song before this one?", to: app)
        let told = server.seen("/responses").last?.results.last ?? ""
        XCTAssertFalse(told.contains("Title"), told)
        XCTAssertTrue(told.contains("You can’t see what played"), told)
    }

    /// The old music had one of their hearts in it. It's as open as it was, whether they come back to it or never left.
    func testAHeartInTheOldQueueHidesNothing() async {
        for comesBack in [true, false] {
            let undo: [FakeOpenAI.Reply] = comesBack ? [.perform(.undo), .says(".")] : []
            let (app, server, _, _) = await makeApp([.perform(.playLiked), .says(".")] + undo + [.says("Lima.")], from: .appleMusic), slow = SlowStep()
            for name in ["b", "l"] { app.addHeart(.fixture(id: name, title: "Title \(name)", artist: "Artist \(name)", provider: .appleMusic)) }
            await fill(app, ["a", "b", "c"], .appleMusic)
            if comesBack {
                await say("play my liked songs", to: app)
                XCTAssertEqual(app.currentTrack?.id, "l")
                await say("never mind, go back", to: app)
            } else {
                await apple.startsSlowly(slow, isObedient: true)
                app.send(.submitSteering("play my liked songs"))
                await slow.start()
                app.send(.toggleKeyboardSteer)
                await slow.end()
            }
            XCTAssertEqual(app.currentTrack?.id, "on")
            await say("what's the capital of Peru?", to: app)
            XCTAssertTrue(read(server).contains("\n2 Title b by Artist b"), "\(comesBack): \(read(server).suffix(300))")
        }
    }

    /// It was put next in private, and played when that was over. Or it was still on.
    func testNobodyGoesBackToAPrivateSong() async {
        let (app, _, _, _) = await makeApp([.perform(.previous), .says(".")])
        await fill(app, ["a", "b", "c"])
        app.setPrivate(true)
        await play(song("secret"), next: true, in: app)
        app.setPrivate(false)
        await skip(app)
        XCTAssertEqual(app.currentTrack?.id, "secret")
        await skip(app)
        await say("go back one song", to: app)
        XCTAssertEqual(app.currentTrack?.id, "on")

        let (other, _, _, _) = await makeApp([.perform(.previous), .says(".")])
        for name in ["one", "two"] { await play(song(name), in: other) }
        other.setPrivate(true)
        await play(song("secret"), in: other)
        other.setPrivate(false)
        await say("go back one song", to: other)
        XCTAssertEqual(other.currentTrack?.id, "two")
    }

    /// The phone was in a pocket, and the music went on by itself.
    func testAPrivateHourWithoutAWishHidesNothing() async {
        let (app, server, _, _) = await makeApp([.says("Lima.")])
        await fill(app, ["a"])
        app.setPrivate(true)
        app.send(.next)
        await app.waitForCurrentAction()
        app.startProactiveRefill()
        await app.waitForRefill()
        app.setPrivate(false)
        app.send(.next)
        await app.waitForCurrentAction()
        for place in [0.0, 5, 10] { app.diary.hear(place) }
        let plays = await app.diary.plays().map(\.track.id)
        XCTAssertEqual(plays, [app.currentTrack?.id].compactMap(\.self), "Only what came after it")
        XCTAssertNotEqual(plays, ["a"])
        await say("what's the capital of Peru?", to: app)
        XCTAssertTrue(read(server).contains("Playing: \(app.currentTrack?.plainTitle ?? "?") by"), String(read(server).suffix(400)))
    }

    /// They tapped before the songs were there. The old music goes on, and it was never a secret.
    func testMusicThatNeverStartsHidesNothing() async {
        for (words, calls) in [("play my liked songs", [FakeOpenAI.Reply.perform(.playLiked), .says(".")]), ("play songs about suicide", [])] {
            let (app, server, _, _) = await makeApp(calls + [.says("Lima.")], from: .appleMusic), slow = SlowStep()
            for name in ["m", "l"] { app.addHeart(.fixture(id: name, title: "Title \(name)", artist: "Artist \(name)", provider: .appleMusic)) }
            await fill(app, ["a", "b", "c"], .appleMusic)
            await apple.startsSlowly(slow, isObedient: true)
            app.send(.submitSteering(words))
            await slow.start()
            app.send(.toggleKeyboardSteer)
            await slow.end()
            app.send(.next)
            await app.waitForCurrentAction()
            for place in [0.0, 5, 10] { app.diary.hear(place) }
            let plays = await app.diary.plays().map(\.track.id)
            XCTAssertEqual(plays, ["a"], words)
            await say("what's the capital of Peru?", to: app)
            XCTAssertTrue(read(server).contains("\n1 Title b by Artist b"), "\(words): \(read(server).suffix(400))")
        }
    }

    /// What they know is still that when they go back to it later.
    func testGoingBackToSongsTheyKnowShowsNone() async {
        let (app, server, _, _) = await makeApp([.perform(.limits, "only songs i know"), .says("Only those."), .perform(.limits, "anything goes"), .says("Okay."), .perform(.undo), .says("Back."), .says("Lima.")])
        let known = (0..<20).map { "l" + String(UnicodeScalar(97 + $0)!) }
        for name in known { app.addHeart(song(name)) }
        await play(song("on"), in: app)
        await say("only songs I know", to: app)
        app.startProactiveRefill()
        await app.waitForRefill()
        let waits = app.upcomingQueue.map(\.title)
        XCTAssertFalse(waits.isEmpty)
        await play(song("lb"), in: app)
        await say("anything goes", to: app)
        await say("go back", to: app)
        XCTAssertEqual(app.upcomingQueue.map(\.title), waits)
        await say("what's the capital of Peru?", to: app)
        for title in waits { XCTAssertFalse(read(server).contains(title), title) }
    }

    /// A tap while Juju says where it goes doesn't leave half of it behind.
    func testATapWhileItGoesBackChangesNothing() async {
        let (app, _, _, voice) = await makeApp([.perform(.undo), .says("."), .perform(.undo), .says("Back.")]), slow = SlowStep()
        await fill(app, ["a"])
        await play(hurt(), in: app)
        voice.talksSlowly(slow)
        app.send(.submitSteering("go back"))
        await slow.start()
        XCTAssertEqual(app.currentTrack?.id, "on")
        app.send(.toggleKeyboardSteer)
        await slow.end()
        await say("go back", to: app)
        XCTAssertEqual(app.currentTrack?.id, "hurt")
    }

    /// Also from silence, next instead of last, without any likes, without any jazz, and without whom they take out in the same breath.
    func testWhatComesWithTheirLikesGoesWhereTheySay() async {
        let bag = ["bag1", "bag2", "bag3", "bag4"]
        for (likes, words, calls, expected) in [
            (["a", "b", "c"], "and a mixed bag", [.perform(.playLiked), .perform(.add, "a mixed bag")], ["a", "b", "c"] + bag),
            (["a", "b", "c"], "and Hurt next", [.perform(.playLiked), put("Hurt by Johnny Cash", place: "next")], ["a", "hurt", "b", "c"]),
            (["a", "b", "c"], "and xyzzy", [.perform(.playLiked), .perform(.add, "xyzzy")], ["a", "b", "c"]),
            ([], "and a mixed bag", [.perform(.playLiked), .perform(.add, "a mixed bag")], bag),
            (["a", "b"], "and a mixed bag, but take Coldplay out", [.perform(.playLiked), .perform(.add, "a mixed bag"), .perform(.remove, "Coldplay")], ["a", "b", "bag1", "bag3"]),
            (["a", "b"], "and a mixed bag, but no Coldplay tonight", [.perform(.playLiked), .perform(.add, "a mixed bag"), .perform(.exclude, "Coldplay")], ["a", "b", "bag1", "bag3"]),
            (["a", "b"], "and a mixed bag, and never play Coldplay again", [.perform(.block, "Coldplay"), .perform(.playLiked), .perform(.add, "a mixed bag")], ["a", "b", "bag1", "bag3"])
        ] as [([String], String, [FakeOpenAI.Reply], [String])] {
            let (app, _, _, _) = await makeApp(calls + [.says("There you go.")])
            for name in likes.reversed() { app.addHeart(song(name)) }
            await say("play my liked songs \(words)", to: app)
            await app.waitForOrders()
            let queue = [app.currentTrack].compactMap(\.self) + app.upcomingQueue
            XCTAssertEqual(Array(queue.map(\.id).prefix(expected.count)), expected, words)
            if words.contains("Coldplay") { XCTAssertFalse(queue.contains { $0.artist == "Coldplay" }, words) }
        }
    }

    func testJazzBehindTheirLikesIsNotLost() async {
        let (app, server, _, _) = await makeApp([.perform(.playLiked), .perform(.add, "a mixed bag"), .says("Your likes, and then a mixed bag.")])
        for name in ["c", "b", "a"] { app.addHeart(song(name)) }
        await fill(app, ["x", "y"])
        await say("play my liked songs and add a mixed bag at the end", to: app)
        await app.waitForOrders()
        XCTAssertEqual(app.currentTrack?.id, "a")
        XCTAssertEqual(app.upcomingQueue.map(\.id), ["b", "c", "bag1", "bag2", "bag3", "bag4"])
        XCTAssertEqual(server.seen("/responses").last?.results.last?.hasPrefix("Done, 4 songs added. They come after what starts now."), true)
    }

    func testWhatWasPlannedInPrivateArrivesInPrivate() async {
        let (app, server, _, _) = await makeApp([.perform(.play, "Hurt by Johnny Cash"), .says("Here."), .says("Lima.")])
        await play(song("on"), in: app)
        app.setPrivate(true)
        await say("play jazz in 2 seconds", to: app)
        app.setPrivate(false)
        await say("play Hurt by Johnny Cash", to: app)
        // Something close to Hurt may already wait.
        for _ in 0..<300 where app.upcomingQueue.allSatisfy({ $0.artist.contains("Johnny") }) { try? await Task.sleep(for: .milliseconds(20)) }
        let jazz = app.upcomingQueue.map(\.artist).filter { !$0.contains("Johnny") }
        XCTAssertFalse(jazz.isEmpty)
        await say("what's the capital of Peru?", to: app)
        for artist in jazz { XCTAssertFalse(read(server).contains(artist), String(read(server).suffix(400))) }
    }

    /// Nothing is on yet, so it starts by itself, and nobody promises more than an iPhone can do.
    func testPlannedMusicStartsWhenNothingPlays() async {
        let (secret, _, _, voice) = await makeApp(), (app, server, _, _) = await makeApp([.perform(.schedule, "play jazz in 2 seconds"), .says("Jazz in a moment, if I’m still open.")])
        secret.setPrivate(true)
        await say("play jazz in 2 seconds", to: secret)
        XCTAssertEqual(voice.lines.last, "Okay. Jazz in 2 seconds, if I’m still open then.")
        secret.setPrivate(false)
        await say("play jazz in 2 seconds", to: app)
        XCTAssertEqual(server.seen("/responses").last?.results, ["Ready. Nothing plays, so it only starts if the app is still open then. Say so."])
        XCTAssertNil(app.currentTrack)
        for _ in 0..<400 where app.currentTrack == nil { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(app.currentTrack)
        XCTAssertNil(secret.currentTrack, "The private session is over")
    }

    /// Switched on and off again. The evening goes on, and is remembered.
    func testPrivateByAccidentChangesNothing() async {
        let (app, server, _, _) = await makeApp([.says("Title b."), .says("Hm.")])
        await fill(app, ["a", "b", "c"])
        app.setPrivate(true)
        app.setPrivate(false)
        app.send(.next)
        await app.waitForCurrentAction()
        for place in [0.0, 5, 10] { app.diary.hear(place) }
        let plays = await app.diary.plays().map(\.track.id)
        XCTAssertEqual(plays, ["a"])
        await say("what's next?", to: app)
        XCTAssertTrue(read(server).contains("\n1 Title b by Artist b"))

        // Something was chosen in it, and then it was over again.
        app.setPrivate(true)
        await say("play Hurt by Johnny Cash", to: app)
        await say("never mind", to: app)
        app.setPrivate(false)
        XCTAssertEqual(app.currentTrack?.id, "a")
        for words in ["never mind", "go back"] { app.send(.recall(.dismiss)); await say(words, to: app) }
        XCTAssertFalse(server.seen("/responses").contains { "\($0.body ?? .null)".contains("Hurt") })
    }

    /// They deleted what they played. The phone may still say what was on a moment ago, and nobody else hears it.
    func testADeletedSongIsOnlyNamedHere() async {
        let (app, server, _, voice) = await makeApp([.perform(.about, "previous"), .says("Something.")])
        await play(song("secret"), in: app)
        for place in [0.0, 5, 10] { app.diary.hear(place) }
        await play(song("now"), in: app)
        try? await app.deleteHistory()
        await say("what was on before this?", to: app)
        XCTAssertEqual(server.seen("/responses").last?.results, [CloudAPIAgent.toldHere])
        XCTAssertEqual(voice.lines.last, "That was Title secret, by Artist secret.")
    }

    /// It isn't in the diary, so the model would name an older one.
    func testAQuickSkipIsStillTheSongBefore() async {
        let (app, server, _, voice) = await makeApp([.perform(.about, "previous"), .says("Something.")])
        await play(song("first"), in: app)
        for place in [0.0, 5, 10] { app.diary.hear(place) }
        for name in ["skipped", "now"] { await play(song(name), in: app) }
        await say("what was that one I just skipped?", to: app)
        XCTAssertEqual(server.seen("/responses").last?.results, [CloudAPIAgent.toldHere])
        XCTAssertEqual(voice.lines.last, "That was Title skipped, by Artist skipped.")
        XCTAssertTrue(read(server).contains("Title first by Artist first"))
        XCTAssertTrue(read(server).contains("What was on right before this isn’t listed here."))
    }

    /// “Only songs I know” makes the queue a list of what they've played, and so would looking back.
    func testWithOnlySongsTheyKnowNobodySeesWhatPlayed() async {
        let (app, server, _, _) = await makeApp([.perform(.limits, "only songs i know"), .says("Only those."), .perform(.lookBack, today), .says("Some songs.")])
        listened(to: song("loud"), .completed, in: app)
        await play(song("on"), in: app)
        await say("only songs I know from now on", to: app)
        await say("what have I played today?", to: app)
        let read = server.seen("/responses").last?.results.last ?? ""
        XCTAssertFalse(read.contains("Title loud"), read)
        XCTAssertTrue(read.contains("use history"), read)
    }

    // MARK: - One step after the other

    func testTheQueueGoesOnFromWhatTheStepBeforeLeft() async {
        let add = FakeOpenAI.Reply.perform(.add, "Hurt by Johnny Cash"), clear = FakeOpenAI.Reply.perform(.player, "clearQueue")
        let cases: [([FakeOpenAI.Reply], [String])] = [
            ([clear, add], ["hurt"]), ([clear, put("Hurt by Johnny Cash", place: "end")], ["hurt"]), ([clear, put("Hurt by Johnny Cash", place: "instead")], ["hurt"]), ([add, clear], []),
            ([.perform(.player, "lastFirst"), .perform(.player, "swapNext"), add], ["a", "c", "b", "hurt"])
        ]
        for (calls, left) in cases {
            let (app, _, _, _) = await makeApp(calls + [.says("Done.")])
            await fill(app, ["a", "b", "c"])
            await say("go on then", to: app)
            XCTAssertEqual(app.upcomingQueue.map(\.id), left)
        }
        let (app, _, _, _) = await makeApp([.perform(.player, "shuffle"), put("Hurt by Johnny Cash", place: "next"), .says("Shuffled, and Hurt is next.")])
        await fill(app, (1...14).map { "n\($0)" })
        await say("shuffle the queue and put Hurt next", to: app)
        XCTAssertEqual(app.upcomingQueue.first?.id, "hurt")
        XCTAssertNotEqual(app.upcomingQueue.dropFirst().map(\.id), (1...14).map { "n\($0)" })
    }

    /// The old queue has nothing to do with it, whether something waits in it or not.
    func testNewMusicIsShuffledWhenTheyAskForIt() async {
        let likes = FakeOpenAI.Reply.perform(.playLiked), shuffle = FakeOpenAI.Reply.perform(.player, "shuffle"), names = (1...20).map { "l\($0)" }
        for (calls, waiting) in [([likes, shuffle], nil), ([likes, shuffle], []), ([shuffle, likes], []), ([likes, shuffle], ["a", "b"]), ([shuffle, likes], ["a", "b"])] as [([FakeOpenAI.Reply], [String]?)] {
            let (app, _, _, _) = await makeApp(calls + [.says("Shuffled.")])
            for name in names.reversed() { app.addHeart(song(name)) }
            if let waiting { await fill(app, waiting) }
            await say("shuffle my liked songs", to: app)
            XCTAssertEqual(Set(app.upcomingQueue.map(\.id)), Set(names.dropFirst()), "\(calls) \(waiting ?? ["idle"])")
            XCTAssertNotEqual(app.upcomingQueue.map(\.id), Array(names.dropFirst()), "\(calls) \(waiting ?? ["idle"])")
        }
    }

    /// A number says nothing about a song, so it works where the model can't see them, too.
    func testTheirLikesCanBeChangedByNumber() async {
        for (call, left) in [(FakeOpenAI.Reply.perform(.remove, "2"), ["b", "d"]), (.perform(.swap, "2 | Hurt by Johnny Cash"), ["b", "hurt", "d"]), (.perform(.remove, "Nobody"), ["b", "c", "d"])] {
            let (app, server, _, _) = await makeApp([.perform(.playLiked), .says("."), call, .says("Done.")])
            for name in ["d", "c", "b", "a"] { app.addHeart(song(name)) }
            await say("play my liked songs", to: app)
            app.send(.toggleKeyboardSteer)
            await app.waitForCurrentAction()
            await say("go on then", to: app)
            XCTAssertEqual(app.upcomingQueue.map(\.id), left)
            XCTAssertEqual(server.seen("/responses").last?.results, [CloudAPIAgent.toldHere])
            if left.count == 3, !left.contains("hurt") { XCTAssertEqual(app.conversation?.reply, "I couldn’t find that.") }
        }
        // Another edition of the same song has a place of its own.
        let (app, _, _, _) = await makeApp([.perform(.playLiked), .says("."), .perform(.remove, "3"), .says("Done.")])
        for liked in [song("d"), song("c"), .fixture(id: "b2", title: "Title b (Remastered 2011)", artist: "Artist b"), song("b"), song("a")] { app.addHeart(liked) }
        await say("play my liked songs", to: app)
        await say("take out number three", to: app)
        XCTAssertEqual(app.upcomingQueue.map(\.id), ["b", "b2", "d"])
    }

    /// The fifth song that waits has nothing to do with it.
    func testAddingFiveIsAnAmount() async {
        let (app, _, _, _) = await makeApp([.perform(.add, "5"), .says("Five more.")])
        await fill(app, ["a", "b", "c", "d", "e", "f"])
        await say("add five more", to: app)
        await app.waitForOrders()
        XCTAssertGreaterThan(app.upcomingQueue.count, 6)
        XCTAssertFalse(app.upcomingQueue.contains { $0.artist.contains("Title e") }, "\(app.upcomingQueue.map(\.id))")
    }

    func testWhoeverTheyJustRuledOutDoesNotComeWithTheRest() async {
        for (first, said) in [(FakeOpenAI.Reply.perform(.remove, "Coldplay"), "take Coldplay out and add a mixed bag"), (.perform(.block, "Coldplay"), "never play Coldplay again and add a mixed bag"),
                              (.perform(.exclude, "Coldplay"), "no Coldplay tonight, and add a mixed bag")] {
            for add in [FakeOpenAI.Reply.perform(.add, "a mixed bag"), put("Mixed Bag 1 by Band 1", "Mixed Bag 2 by Coldplay", place: "end")] {
                let (app, _, _, _) = await makeApp([first, add, .says("Done.")])
                await fill(app, ["a"])
                await play(.fixture(id: "yellow", title: "Yellow", artist: "Coldplay"), next: true, in: app)
                await say(said, to: app)
                XCTAssertTrue(app.upcomingQueue.contains { $0.id == "bag1" }, "\(said): \(app.upcomingQueue.map(\.id))")
                XCTAssertFalse(app.upcomingQueue.contains { $0.artist == "Coldplay" }, "\(said): \(app.upcomingQueue.map(\.id))")
            }
        }
        let (app, _, _, _) = await makeApp([.perform(.remove, "Coldplay"), put("Mixed Bag 2 by Coldplay", place: "end"), .says("Done.")])
        await fill(app, ["a"])
        await play(.fixture(id: "yellow", title: "Yellow", artist: "Coldplay"), next: true, in: app)
        await say("take Coldplay out, only Mixed Bag 2 may stay", to: app)
        XCTAssertEqual(app.upcomingQueue.map(\.id), ["a", "bag2"], "They named this one")

        let (likes, _, _, _) = await makeApp([.perform(.remove, "Coldplay"), .perform(.playLiked), .says("Done.")])
        let yellow = Track.fixture(id: "yellow", title: "Yellow", artist: "Coldplay")
        for liked in [song("c"), yellow, song("b")] { likes.addHeart(liked) }
        await fill(likes, ["a"])
        await play(yellow, next: true, in: likes)
        await say("take Coldplay out and play my liked songs", to: likes)
        XCTAssertEqual(([likes.currentTrack].compactMap(\.self) + likes.upcomingQueue).map(\.id), ["b", "c"])
    }

    /// Also when another song goes first, or when the next one starts while the model thinks.
    func testNumberFourIsTheSongThatWasNumberFour() async {
        let (app, _, _, _) = await makeApp([.perform(.remove, "2"), .perform(.player, "playNumber 4"), .says("Done.")])
        await fill(app, ["n1", "n2", "n3", "n4", "n5"])
        await say("take out the second one and play number four", to: app)
        XCTAssertEqual(app.currentTrack?.id, "n4")
        XCTAssertEqual(app.upcomingQueue.map(\.id), ["n5"])

        let (later, _, shelf, _) = await makeApp([lookUp("slow"), .perform(.player, "playNumber 3"), .says("Done.")]), slow = SlowStep()
        await fill(later, ["n1", "n2", "n3", "n4"])
        await shelf.hold("slow", slow)
        later.send(.submitSteering("play number three"))
        await slow.start()
        later.audioDirector.onStreamItemAutoAdvanced?("on", "n1")
        for _ in 0..<100 where later.currentTrack?.id != "n1" { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(later.currentTrack?.id, "n1")
        await slow.end()
        await later.waitForCurrentAction()
        XCTAssertEqual(later.currentTrack?.id, "n3")
    }

    func testANumberCanAlsoSayWhatComesIn() async {
        let (app, _, _, _) = await makeApp([lookUp("Hurt"), .perform(.swap, "2 | 4"), .says("Swapped.")])
        await fill(app, ["a", "b", "c"])
        await say("swap the second one for Hurt", to: app)
        XCTAssertEqual(app.upcomingQueue.map(\.id), ["a", "hurt", "c"])
    }

    /// It sees the first forty. The others would be gone.
    func testAnotherOrderLosesNoneOfALongQueue() async {
        let names = (0..<49).map { "x" + String(UnicodeScalar(97 + $0 / 26)!) + String(UnicodeScalar(97 + $0 % 26)!) }
        let (app, _, _, _) = await makeApp([.calls([("put_songs", #"{"songs":[\#((1...40).reversed().map { "\"\($0)\"" }.joined(separator: ","))],"place":"instead"}"#)]), .says("Turned around.")])
        await fill(app, names)
        await say("turn the order around", to: app)
        XCTAssertEqual(app.upcomingQueue.map(\.id), names.prefix(40).reversed() + names.suffix(9))

        // It forgot one of them.
        let (odd, _, _, _) = await makeApp([.calls([("put_songs", #"{"songs":[\#((1...40).reversed().filter { $0 != 17 }.map { "\"\($0)\"" }.joined(separator: ","))],"place":"instead"}"#)]), .says("Turned around.")])
        await fill(odd, names)
        await say("turn the order around", to: odd)
        XCTAssertEqual(odd.upcomingQueue.count, 48)
        XCTAssertEqual(Array(odd.upcomingQueue.map(\.id).suffix(9)), names.suffix(9))

        let (few, _, _, _) = await makeApp([put("1", "2", "3", "4", "5", place: "instead"), .says("Only the first five.")])
        await fill(few, names)
        await say("keep only the first five", to: few)
        XCTAssertEqual(few.upcomingQueue.map(\.id), Array(names.prefix(5)))
    }

    /// Then it's the phone's turn, and nobody waits for a second and a third try.
    func testABrokenConnectionIsTriedOnceForNewSongs() async {
        let (app, server, _, _) = await makeApp([.breaks(nil), .breaks(nil), .breaks(nil)])
        await fill(app, ["a", "b", "c"])
        app.send(.newSongs)
        await app.waitForOrders()
        XCTAssertEqual(server.seen("/responses").count, 1)
    }

    /// The question used to end the search, and the phone found one song.
    func testNewSongsComeAlsoWhenTheyAskSomethingMeanwhile() async {
        let (app, _, shelf, voice) = await makeApp([lookUp("slow"), .says("It’s Title on."), put("Hurt by Johnny Cash", place: "instead"), .says(".")]), slow = SlowStep()
        await fill(app, ["a", "b", "c"])
        await shelf.hold("slow", slow)
        app.send(.newSongs)
        await slow.start()
        await say("what's this one called?", to: app)
        XCTAssertEqual(voice.lines.last, "It’s Title on.")
        await slow.end()
        await app.waitForOrders()
        XCTAssertEqual(app.upcomingQueue.first?.id, "hurt")
    }

    // MARK: - What it needs a yes for

    /// Whoever connected before OpenAI got all this agreed to less.
    func testNothingGoesOutBeforeTheyAgree() async {
        for agrees in [true, false] {
            let (app, server, _, _) = await makeApp([.perform(.resume), .says(".")])
            await play(retro, in: app)
            app.settings.knowsWhatIsShared = false
            XCTAssertTrue(app.asksToShare)
            await say("pause", to: app)
            XCTAssertEqual(app.state, .paused, "The phone does it")
            XCTAssertTrue(server.seen("/responses").isEmpty)
            await app.share(agrees)
            XCTAssertFalse(app.asksToShare)
            XCTAssertEqual(app.hasConnectedModel, agrees)
            await say("go on", to: app)
            XCTAssertEqual(app.state, .playing)
            XCTAssertEqual(server.seen("/responses").isEmpty, !agrees)
        }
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

    /// The conversation goes on with another service. Spotify's songs may not reach a model, so what played there was never in it.
    func testAnotherServiceKeepsTheConversationAndLearnsNoSongFromIt() async throws {
        let (app, server, _, _) = await makeApp([.says("It’s about regret."), .says("Lima.")], from: .spotify)
        await play(hurt(on: .spotify), in: app)
        await say("What’s this one about?", to: app)
        app.send(.switchProvider(.youtubeMusic))
        await say("What’s the capital of Peru?", to: app)
        XCTAssertEqual(app.conversationStore.turns().map(\.said), ["What’s this one about?", "What’s the capital of Peru?"])
        let sent = server.seen("/responses").map(\.talk)
        XCTAssertEqual(sent.count, 2)
        XCTAssertTrue(sent[1].contains("this one about"), sent[1])
        for body in sent { XCTAssertFalse(body.contains("Hurt") || body.contains("Johnny Cash"), body) }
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
