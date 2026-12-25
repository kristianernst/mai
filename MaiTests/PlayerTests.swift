import XCTest
@testable import Mai

/// What plays while Juju looks for more, waits for a time, is talked to, or sleeps in somebody's pocket.
@MainActor
final class PlayerTests: XCTestCase {
    /// A player that is where the test says. Juju looks at it every few milliseconds, so nobody waits long.
    private actor Service: MusicProvider {
        var isConnected: Bool { true }
        private(set) var looks = 0
        private(set) var isPlaying = false
        private(set) var place = 0.0
        private(set) var current: Track?
        private var shelf: [Track] = [], top: [Track] = [], related: [Track] = [], quietLooks = 0
        func stock(_ songs: [Track] = [], top: [Track] = [], related: [Track] = []) { (shelf, self.top, self.related) = (songs, top, related) }
        /// The song that's on, however it came about, and how far it is.
        func go(to song: Track?, at seconds: Double) { if let song { current = song }; place = seconds }
        /// Between two songs a player says for a moment that nothing plays.
        func breathe(for looks: Int) { quietLooks = looks }

        func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) { ([], []) }
        func searchTracks(query: String, limit: Int) async throws -> [Track] { shelf }
        private var relatedTakes = Duration.zero
        func thinkAboutRelated(for time: Duration) { relatedTakes = time }
        func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { try? await Task.sleep(for: relatedTakes); return related }
        func fetchTopSongs(by artist: String) async throws -> [Track] { top.filter { $0.artist.lowercased() == artist.lowercased() } }
        func playSet(tracks: [Track]) async throws { (current, place, isPlaying) = (tracks.first, 0, true) }
        func enqueue(track: Track) async throws {}
        func pause() async throws { isPlaying = false }
        func resume() async throws { isPlaying = true }
        func stop() async { isPlaying = false }
        func seek(to seconds: Double) async throws { place = seconds }
        func waitForChange(atMost time: Duration) async { try? await Task.sleep(for: .milliseconds(20)) }
        func currentPlayback() async throws -> PlaybackSnapshot {
            looks += 1
            let isQuiet = quietLooks > 0
            if isQuiet { quietLooks -= 1 }
            return PlaybackSnapshot(currentTrack: current, isPlaying: isPlaying && !isQuiet, elapsedSeconds: place, durationSeconds: current?.durationSeconds ?? 0)
        }
    }

    /// Has one idea after the other, and thinks for as long as it's told.
    @MainActor private final class Planner: AgentEngine {
        var ideas: [[Track]]
        var isThinking = false
        private(set) var asked: [SetPlanReason] = []
        init(_ ideas: [[Track]]) { self.ideas = ideas }
        func planNextSet(reason: SetPlanReason, context: DJContext, tools: DJTools) async throws -> DJPlan {
            asked.append(reason)
            let idea = ideas.isEmpty ? [] : ideas.removeFirst()
            while isThinking { try await Task.sleep(for: .milliseconds(5)) }
            return DJPlan(tracks: idea, spokenIntro: nil, mood: .golden, updatedDirection: nil)
        }
        func handleUserRequest(_ utterance: String, context: DJContext, tools: DJTools) async throws -> DJResponseKind {
            while isThinking { try await Task.sleep(for: .milliseconds(5)) }
            return .say("I don’t know.")
        }
    }

    private actor Voice: VoiceOutputEngine {
        private(set) var said: [String] = []
        private var length = Duration.zero
        func pause(for length: Duration) { self.length = length }
        func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws {
            said.append(text)
            try await Task.sleep(for: length)
        }
        func stopSpeaking() async {}
    }

    /// Every song has its title for words.
    private struct Titles: LyricsProviding {
        func lyrics(for track: Track) async -> TrackLyrics { TrackLyrics(syncedLines: [], plainLines: [track.title], isInstrumental: false) }
    }

    private let songs = ["Dreams", "Yellow", "Nightcall", "Redbone", "Africa"].map { Track.fixture(id: $0, title: $0, artist: "Band \($0)") }
    private let named = Track.fixture(id: "named", title: "Fix You", artist: "Coldplay")

    private func makeApp(_ ideas: [[Track]], on kind: MusicProviderKind = .youtubeMusic) -> (MaiOrchestrator, Service, Planner, Voice) {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.player.\(UUID().uuidString)")!, useKeychain: false)
        settings.musicProvider = kind
        let service = Service(), planner = Planner(ideas), voice = Voice()
        let app = MaiOrchestrator(
            settings: settings, memory: TasteMemoryStore(inMemory: true),
            audioDirector: AudioDirector(), lyricsService: Titles(), sources: MusicSources([kind: service]),
            forceAgentOverride: planner, systemVoice: voice, cloudVoice: voice)
        return (app, service, planner, voice)
    }

    private func say(_ words: String, to app: MaiOrchestrator) async { await app.finish(.submitSteering(words)) }

    private func wait(_ seconds: Double = 8, until isTrue: () async -> Bool) async {
        let end = Date.now + seconds
        while .now < end, !(await isTrue()) { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// Long enough for Juju to do something wrong.
    private func look(at service: Service, _ times: Int = 15) async {
        let before = await service.looks
        await wait { await service.looks >= before + times }
    }

    // MARK: - More songs

    func testMoreIsLookedForJustBeforeTheLastSongEndsAndNotAgainAtOnceWhenThereIsNothing() async {
        let (app, service, planner, _) = makeApp([Array(songs[0...1])])
        await app.finish(.togglePlayPause)
        await service.go(to: nil, at: 100)
        await look(at: service)
        XCTAssertEqual(planner.asked, [.autonomous], "There's time")
        await service.go(to: nil, at: 185)
        await wait { planner.asked.count > 1 }
        XCTAssertEqual(planner.asked, [.autonomous, .refill])
        await look(at: service)
        XCTAssertEqual(planner.asked, [.autonomous, .refill], "Nobody is asked twice a second")
        XCTAssertEqual(app.upcomingQueue, [songs[1]])
    }

    func testNothingIsLookedForWhenTheMusicEndsSoon() async {
        let (app, service, planner, _) = makeApp([Array(songs[0...3]), [songs[4]]])
        await app.finish(.togglePlayPause)
        await say("play two more songs and then stop", to: app)
        XCTAssertEqual(app.upcomingQueue, Array(songs[1...2]))
        app.audioDirector.onStreamItemAutoAdvanced?(songs[0].id, songs[1].id)
        await wait { app.currentTrack == songs[1] }
        await service.go(to: songs[1], at: 185)
        await look(at: service)
        XCTAssertEqual(app.upcomingQueue, [songs[2]], "That's the last one, and nothing comes after it")
        XCTAssertEqual(planner.asked, [.autonomous])
    }

    func testAnOldSearchBringsNothingIntoTheMusicSomebodyAskedForMeanwhile() async {
        let (app, _, planner, _) = makeApp([Array(songs[0...1]), [songs[2]], [songs[3]]])
        await app.finish(.togglePlayPause)
        planner.isThinking = true
        app.startProactiveRefill()
        await wait { planner.asked.count == 2 }
        await app.finish(.play(songs[4], next: false))
        await wait { planner.asked.count == 3 }
        planner.isThinking = false
        await wait { !app.upcomingQueue.isEmpty }
        await app.waitForRefill()
        XCTAssertEqual(app.currentTrack, songs[4])
        XCTAssertEqual(app.upcomingQueue, [songs[3]], "What was looked for before belongs to other music")
    }

    /// Where nothing may sound over a song, Juju announces the new music before it's there. Nothing for the old one may come in between.
    func testWhatIsLookedForDuringAnAnnouncementStaysOutOfTheNewMusic() async {
        let (app, service, _, voice) = makeApp([], on: .appleMusic)
        func song(_ id: String, by artist: String) -> Track { .fixture(id: id, title: "Song \(id)", artist: artist, provider: .appleMusic) }
        let first = song("first", by: "Somebody"), near = (0..<30).map { song("near\($0)", by: "Near \($0)") }, hits = (0..<8).map { song("hit\($0)", by: "Queen") }
        await service.stock(hits, top: hits, related: near)
        await app.finish(.play(first, next: false))
        await wait { !app.upcomingQueue.isEmpty }
        await voice.pause(for: .milliseconds(300))
        await service.thinkAboutRelated(for: .milliseconds(600))
        app.settings.talksBetweenSongs = true
        app.send(.submitSteering("play queen"))
        await wait { app.state == .speaking }
        XCTAssertEqual(app.currentTrack, first)
        app.startProactiveRefill()
        await app.waitForCurrentAction()
        try? await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(Set(([app.currentTrack].compactMap(\.self) + app.upcomingQueue).map(\.artist)), ["Queen"])
    }

    /// “Add thirty more” is still being found when somebody wants something else.
    func testAnOldOrderBringsNothingIntoNewMusic() async {
        let (app, service, planner, _) = makeApp([Array(songs[0...1]), [songs[2]], [songs[3]]])
        await app.finish(.togglePlayPause)
        app.trustsQueueAgent = true
        app.queueAgent = { _, _, hands in
            _ = try await hands(.add("same", howMuch: "30 songs", .end))
            await MainActor.run { planner.isThinking = true }
        }
        await say("add 30 more songs", to: app)
        await wait { planner.asked.count == 3 }
        XCTAssertGreaterThan(app.songsToCome, 0)
        await app.finish(.play(songs[4], next: false))
        planner.isThinking = false
        await app.waitForOrders()
        await look(at: service)
        XCTAssertEqual(app.currentTrack, songs[4])
        XCTAssertFalse(app.upcomingQueue.contains(songs[3]))
        XCTAssertEqual(app.songsToCome, 0)
    }

    // MARK: - The button for new songs

    /// The old ones are still there, among them what they had asked for by name.
    func testNewSongsTakeThePlaceOfThoseThatWait() async {
        let (app, service, planner, _) = makeApp([Array(songs[0...2]), [songs[1], songs[3]], [songs[4]]])
        await app.finish(.togglePlayPause)
        await app.finish(.play(named, next: true))
        XCTAssertEqual(app.upcomingQueue, [named] + songs[1...2])
        app.send(.newSongs)
        await app.waitForOrders()
        XCTAssertEqual(app.currentTrack, songs[0], "The song that's on plays on")
        XCTAssertEqual(app.upcomingQueue, [named] + songs[3...4], "What waited before isn't new, and what they named stays")
        XCTAssertFalse(planner.asked.contains(.autonomous) && planner.asked.count == 1)
        await look(at: service)
        XCTAssertEqual(app.upcomingQueue, [named] + songs[3...4])
        await say("never mind", to: app)
        XCTAssertEqual(app.upcomingQueue, [named] + songs[1...2])
    }

    /// Pressed twice, it doesn't bring back what they didn't want the first time.
    func testNewSongsAreNewEveryTime() async {
        let (app, _, planner, _) = makeApp([Array(songs[0...1]), [songs[2]]])
        await app.finish(.togglePlayPause)
        app.send(.newSongs)
        await app.waitForOrders()
        XCTAssertEqual(app.upcomingQueue, [songs[2]])
        planner.ideas = [[songs[1], songs[3]]]
        app.send(.newSongs)
        await app.waitForOrders()
        XCTAssertEqual(app.upcomingQueue, [songs[3]])
        planner.ideas = [[songs[1], songs[2], songs[4]]]
        app.startProactiveRefill()
        await app.waitForRefill()
        XCTAssertEqual(app.upcomingQueue, Array(songs[3...4]), "Nor later, when more is needed")
    }

    func testNewSongsAreNoneThatJustPlayed() async {
        let (app, _, planner, _) = makeApp([Array(songs[0...2])])
        await app.finish(.togglePlayPause, .next)
        planner.ideas = [[songs[0], songs[3]], [songs[0], songs[4]]]
        app.send(.newSongs)
        await app.waitForOrders()
        XCTAssertEqual(app.upcomingQueue, Array(songs[3...4]))
    }

    /// With three more songs to go, nobody hears the fourth.
    func testNewSongsAreAsManyAsWillStillPlay() async {
        let (app, _, planner, _) = makeApp([Array(songs[0...3])])
        await app.finish(.togglePlayPause)
        await app.finish(.play(named, next: true))
        await say("play three more songs and then stop", to: app)
        XCTAssertEqual(app.upcomingQueue, [named] + songs[1...2])
        planner.ideas = [[songs[3], songs[4]] + (0..<5).map { .fixture(id: "more\($0)", title: "More \($0)", artist: "Else \($0)") }]
        app.send(.newSongs)
        await app.waitForOrders()
        XCTAssertEqual(app.upcomingQueue, [named] + songs[3...4])
    }

    /// The new ones still come, unless whoever talked meanwhile has chosen others.
    func testASentenceKeepsTheButtonsOrder() async {
        for place in [QueueTool.Place.next, .instead] {
            let (app, _, planner, _) = makeApp([Array(songs[0...1]), [songs[2]]])
            await app.finish(.togglePlayPause)
            planner.isThinking = true
            app.send(.newSongs)
            await wait { planner.asked.count == 2 }
            app.trustsQueueAgent = true
            app.queueAgent = { [named] _, _, hands in _ = try await hands(.put([.known(named)], place)) }
            planner.ideas = [[songs[2]]]
            await say("put fix you by coldplay in the queue, please", to: app)
            planner.isThinking = false
            await app.waitForOrders()
            XCTAssertEqual(app.upcomingQueue, place == .next ? [named, songs[2]] : [named], "\(place)")
        }
    }

    /// The button would take the conversation away from the request that's being answered.
    func testTheButtonWaitsWhileJujuThinks() async {
        let (app, _, planner, _) = makeApp([Array(songs[0...1])])
        await app.finish(.togglePlayPause)
        planner.isThinking = true
        app.send(.submitSteering("zorbulate the frandle for me"))
        await wait { app.state == .thinking }
        app.send(.newSongs)
        XCTAssertFalse(app.isFindingOthers)
        planner.isThinking = false
        await app.waitForCurrentAction()
        XCTAssertEqual(app.upcomingQueue, [songs[1]])
    }

    /// “Only calm jazz after this one” brought calm jazz, and then the hard rock again.
    func testWhatFollowsOtherSongsStaysCloseToThem() async {
        for place in [QueueTool.Place.instead, .now] {
            let (app, service, _, _) = makeApp([])
            let own = (0..<12).map { Track.fixture(id: "own\($0)", title: "Hit \($0)", artist: "Queen") }, near = (0..<8).map { Track.fixture(id: "near\($0)", title: "Tune \($0)", artist: "Near \($0)") }
            await service.stock(own, top: own, related: near)
            await say("play queen", to: app)
            app.trustsQueueAgent = true
            app.queueAgent = { [songs] _, _, hands in _ = try await hands(.put(songs[0...1].map { .known($0) }, place)) }
            await say("make the rest of the playlist feel like a snow globe", to: app)
            XCTAssertNil(app.direction?.artist, "\(place)")
            app.startProactiveRefill()
            await app.waitForRefill()
            XCTAssertEqual(app.upcomingQueue.suffix(8), near[...], "\(place): \(app.upcomingQueue.map(\.artist))")
        }
    }

    /// Nobody waits: whoever skips meanwhile hears the next one of the old songs, and the new ones still come.
    func testSkippingWhileNewSongsAreLookedFor() async {
        let (app, _, planner, _) = makeApp([Array(songs[0...2]), [songs[3]]])
        await app.finish(.togglePlayPause)
        planner.isThinking = true
        app.send(.newSongs)
        await wait { planner.asked.count == 2 }
        XCTAssertTrue(app.isFindingOthers)
        XCTAssertEqual(app.songsToCome, 0, "The list isn't growing")
        await app.finish(.next)
        XCTAssertEqual(app.currentTrack, songs[1])
        XCTAssertEqual(app.upcomingQueue, [songs[2]])
        planner.isThinking = false
        await app.waitForOrders()
        XCTAssertEqual(app.upcomingQueue, [songs[3]])
        XCTAssertFalse(app.isFindingOthers)
    }

    func testWithoutNewSongsTheOldOnesStay() async {
        let (app, _, _, _) = makeApp([Array(songs[0...2])])
        await app.finish(.togglePlayPause)
        app.send(.newSongs)
        await app.waitForOrders()
        XCTAssertEqual(app.upcomingQueue, Array(songs[1...2]))
        XCTAssertEqual(app.lastError, "I couldn’t find other songs for this.")
        XCTAssertFalse(app.isFindingOthers)
    }

    /// First the rest of theirs, then whoever sounds like them. Never just anybody.
    func testAnArtistGoesOnWithTheirOwnSongsAndThenWithTheirNeighbours() async {
        let (app, service, planner, _) = makeApp([])
        let own = (0..<12).map { Track.fixture(id: "own\($0)", title: "Hit \($0)", artist: "Queen") }
        let near = (0..<40).map { Track.fixture(id: "near\($0)", title: "Tune \($0)", artist: "Near \($0)") }
        await service.stock(own, top: own, related: near)
        await say("play queen", to: app)
        let first = [app.currentTrack].compactMap(\.self) + app.upcomingQueue
        XCTAssertEqual(first.count, 8)
        app.send(.newSongs)
        await app.waitForOrders()
        XCTAssertEqual(Set(app.upcomingQueue.prefix(4)), Set(own).subtracting(first), "The four that are left of theirs come first")
        XCTAssertTrue(app.upcomingQueue.count == 8 && app.upcomingQueue.dropFirst(4).allSatisfy(near.contains), "\(app.upcomingQueue.map(\.artist))")
        app.send(.newSongs)
        await app.waitForOrders()
        XCTAssertTrue(app.upcomingQueue.count == 8 && app.upcomingQueue.allSatisfy(near.contains), "\(app.upcomingQueue.map(\.artist))")
        XCTAssertEqual(planner.asked, [], "Nobody else is needed")
    }

    /// Somebody who wants one song by Queen hasn't asked for all of them.
    func testASongGoesOnWithWhoSoundsLikeIt() async {
        let (app, service, planner, _) = makeApp([])
        let own = (0..<12).map { Track.fixture(id: "own\($0)", title: "Hit \($0)", artist: "Queen") }
        let near = (0..<40).map { Track.fixture(id: "near\($0)", title: "Tune \($0)", artist: "Near \($0)") }
        await service.stock(own, top: own, related: Array(own[1...2]) + near)
        await app.finish(.play(own[0], next: false))
        app.startProactiveRefill()
        await app.waitForRefill()
        for _ in 0..<2 {
            XCTAssertGreaterThan(app.upcomingQueue.count { near.contains($0) }, 4, "\(app.upcomingQueue.map(\.artist))")
            await app.finish(.next)
            app.send(.newSongs)
            await app.waitForOrders()
        }
        XCTAssertEqual(planner.asked, [])
    }

    /// The phone has no words for such a wish, but it can stay close to the songs that were chosen for it.
    func testSongsAnAgentChoseGoOnWithOthersLikeThem() async {
        let (app, service, planner, _) = makeApp([])
        let near = (0..<8).map { Track.fixture(id: "near\($0)", title: "Tune \($0)", artist: "Near \($0)") }
        await service.stock(related: near)
        app.trustsQueueAgent = true
        app.queueAgent = { [songs] _, _, hands in _ = try await hands(.put(songs[0...1].map { .known($0) }, .now)) }
        await say("make me a playlist that feels like the inside of a snow globe", to: app)
        XCTAssertEqual([app.currentTrack].compactMap(\.self) + app.upcomingQueue, Array(songs[0...1]))
        app.startProactiveRefill()
        await app.waitForRefill()
        XCTAssertEqual(app.upcomingQueue, [songs[1]] + near)
        XCTAssertEqual(planner.asked, [])
    }

    /// “Add thirty more” still brings songs while somebody asks for one more thing.
    func testSongsThatComeInWhileAnAgentWorksStay() async {
        let (app, _, planner, _) = makeApp([Array(songs[0...1]), [songs[2]]])
        await app.finish(.togglePlayPause)
        planner.isThinking = true
        app.send(.newSongs)
        await wait { planner.asked.count == 2 }
        app.trustsQueueAgent = true
        app.queueAgent = { [named, songs] _, _, hands in
            await MainActor.run { planner.isThinking = false }
            while await !app.upcomingQueue.contains(songs[2]) { try await Task.sleep(for: .milliseconds(5)) }
            _ = try await hands(.put([.known(named)], .next))
        }
        await say("put fix you by coldplay in the queue after this one, please, and keep the rest", to: app)
        XCTAssertEqual(app.upcomingQueue, [named, songs[2]])
    }

    /// Otherwise everything that follows a mix would sound like its first song.
    func testAMixIsNotAboutWhoeverComesFirst() async {
        let (app, _, _, _) = makeApp([Array(songs[0...3])])
        await say("surprise me", to: app)
        XCTAssertEqual(app.currentTrack, songs[0])
        XCTAssertNil(app.direction)
    }

    /// Services put the song itself among its neighbours, or another upload of it.
    func testMoreLikeThisIsNotThisAgain() async {
        let (app, service, _, _) = makeApp([[songs[0]]])
        await service.stock(related: [songs[0], .fixture(id: "video", title: "Dreams (Official Video)", artist: "Band Dreams"), songs[1]])
        await app.finish(.togglePlayPause)
        await say("more like this", to: app)
        XCTAssertEqual(app.upcomingQueue, [songs[1]])
    }

    /// The next song would have cut into the answer, so it waits. Then it has to come.
    func testASongThatEndsWhileJujuThinksIsFollowedByTheNext() async {
        let (app, _, planner, _) = makeApp([Array(songs[0...1])])
        await app.finish(.togglePlayPause)
        planner.isThinking = true
        app.send(.submitSteering("zorbulate the frandle for me"))
        await wait { app.state == .thinking }
        app.audioDirector.onStreamQueueExhausted?(songs[0].id)
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(app.currentTrack, songs[0])
        planner.isThinking = false
        await wait { app.currentTrack == songs[1] && app.state == .playing }
        XCTAssertEqual(app.currentTrack, songs[1])
        XCTAssertEqual(app.state, .playing)
    }

    /// The player runs out while Juju is still at it.
    func testAQueueThatEndsWaitsForTheSongsBeingFound() async {
        let (app, _, planner, _) = makeApp([[songs[0]], [songs[1], songs[2]], [songs[3]]])
        await app.finish(.togglePlayPause)
        planner.isThinking = true
        app.startProactiveRefill()
        await wait { planner.asked.count == 2 }
        app.audioDirector.onStreamQueueExhausted?(songs[0].id)
        try? await Task.sleep(for: .milliseconds(50))
        planner.isThinking = false
        await wait { app.currentTrack != songs[0] }
        XCTAssertEqual(app.currentTrack, songs[1])
        XCTAssertEqual(app.upcomingQueue, [songs[2]])
        XCTAssertEqual(planner.asked, [.autonomous, .refill], "Nobody starts over")
    }

    func testTheSameSongBySomebodyElseIsNoNextSong() async {
        let cover = Track.fixture(id: "cover", title: "Dreams (Acoustic)", artist: "A Choir")
        let (app, _, _, _) = makeApp([[songs[0]], [cover, songs[1]]])
        await app.finish(.togglePlayPause)
        app.startProactiveRefill()
        await app.waitForRefill()
        XCTAssertEqual(app.upcomingQueue, [songs[1]])
    }

    /// iOS lets Juju sleep while another player goes on, so that player needs songs for longer.
    func testInAPocketMoreSongsWaitThanOnScreen() async {
        let (app, service, planner, _) = makeApp([Array(songs[0...3]), [songs[4]]], on: .appleMusic)
        await app.finish(.togglePlayPause)
        await look(at: service)
        XCTAssertEqual(planner.asked, [.autonomous], "On screen three are enough")
        app.send(.scenePhaseChanged(.background))
        await wait { app.upcomingQueue.count > 3 }
        XCTAssertEqual(app.upcomingQueue, Array(songs[1...4]))
    }

    // MARK: - Who may follow whom

    func testNoArtistComesTwiceWhoeverBringsTheSong() async {
        let again = Track.fixture(id: "again", title: "Clocks", artist: "Band Yellow"), third = Track.fixture(id: "third", title: "Fix You", artist: "Band Yellow")
        let (app, _, planner, _) = makeApp([Array(songs[0...2])])
        await app.finish(.togglePlayPause)
        await say("never the same artist twice", to: app)
        XCTAssertEqual(app.upcomingQueue, Array(songs[1...2]))
        planner.ideas = [[again, songs[3]]]
        app.startProactiveRefill()
        await app.waitForRefill()
        XCTAssertEqual(app.upcomingQueue, Array(songs[1...3]), "Yellow's band waits already")
        await app.finish(.play(third, next: true))
        XCTAssertEqual(app.upcomingQueue, [third, songs[2], songs[3]], "It was asked for, so the other one goes")
    }

    func testABlockedArtistStaysOutOfAListByName() async {
        let (app, service, _, _) = makeApp([])
        await service.stock(songs)
        app.memory.addPreference("Band Yellow", isBan: true)
        await say("play these: dreams, yellow, nightcall", to: app)
        XCTAssertEqual([app.currentTrack].compactMap(\.self) + app.upcomingQueue, [songs[0], songs[2]])
    }

    /// Without that the next songs would be picked to go with somebody who's blocked.
    func testABlockedArtistIsNoDirectionAnyMore() async {
        let (app, service, _, _) = makeApp([])
        let hits = (0..<6).map { Track.fixture(id: "c\($0)", title: "Hit \($0)", artist: "Coldplay") }
        await service.stock(hits, top: hits)
        await say("play coldplay", to: app)
        XCTAssertEqual(app.direction?.artist, "Coldplay")
        await say("no more coldplay", to: app)
        XCTAssertNil(app.direction)
        XCTAssertTrue(app.upcomingQueue.isEmpty)
        XCTAssertNotEqual(app.currentTrack?.artist, "Coldplay")
    }

    func testAsManyByAnArtistAsTheySay() async {
        let (app, service, _, _) = makeApp([])
        await service.stock(top: (0..<12).map { Track.fixture(id: "q\($0)", title: "Hit \($0)", artist: "Queen") })
        await say("play three songs by queen", to: app)
        XCTAssertEqual(app.upcomingQueue.count, 2)
    }

    func testEveryThirdOneIsTheOtherKind() async {
        let (app, service, _, _) = makeApp([])
        await service.stock(top: ["ABBA", "Queen"].flatMap { name in (0..<12).map { Track.fixture(id: "\(name)\($0)", title: "\(name) hit \($0)", artist: name) } })
        await app.finish(.shortcut(.playSequence, "ABBA songs, but every third one should be Queen"))
        XCTAssertEqual(([app.currentTrack].compactMap(\.self) + app.upcomingQueue).prefix(6).map(\.artist), ["ABBA", "ABBA", "Queen", "ABBA", "ABBA", "Queen"])
    }

    /// The song that plays by then was in the old queue, too.
    func testNeverMindBringsTheQueueBackWithoutWhatHasPlayedSince() async {
        let (app, _, _, _) = makeApp([Array(songs[0...3])])
        await app.finish(.togglePlayPause)
        app.trustsQueueAgent = true
        app.queueAgent = { _, _, hands in _ = try await hands(.remove([2, 3])) }
        await say("make the queue shorter", to: app)
        XCTAssertEqual(app.upcomingQueue, [songs[1]])
        app.audioDirector.onStreamItemAutoAdvanced?(songs[0].id, songs[1].id)
        await wait { app.currentTrack == songs[1] }
        await say("never mind", to: app)
        XCTAssertEqual(app.currentTrack, songs[1])
        XCTAssertEqual(app.upcomingQueue, Array(songs[2...3]))
    }

    func testASongOnRepeatRepeatsUntilSomebodyHasEnough() async {
        let (app, _, _, _) = makeApp([Array(songs[0...1])])
        await app.finish(.togglePlayPause)
        await say("put this on repeat", to: app)
        for round in 1...3 {
            app.send(.seek(100))
            app.audioDirector.onStreamItemAutoAdvanced?(songs[0].id, songs[0].id)
            await wait { app.elapsedSeconds < 100 }
            XCTAssertEqual(app.currentTrack, songs[0], "Round \(round)")
            XCTAssertEqual(app.upcomingQueue, Array(songs[0...1]), "Round \(round)")
        }
    }

    // MARK: - Stopping

    /// The next song has begun before anybody could stop the last one.
    func testStoppingAfterASongHappensOnce() async {
        let (app, service, _, _) = makeApp([Array(songs[0...3])])
        await app.finish(.togglePlayPause)
        await say("stop after this song", to: app)
        app.audioDirector.onStreamItemAutoAdvanced?(songs[0].id, songs[1].id)
        await wait { app.state == .paused }
        XCTAssertEqual(app.state, .paused)
        XCTAssertEqual(app.currentTrack, songs[1])
        await app.finish(.togglePlayPause)
        app.audioDirector.onStreamItemAutoAdvanced?(songs[1].id, songs[2].id)
        await wait { app.currentTrack == songs[2] }
        await look(at: service)
        XCTAssertEqual(app.state, .playing, "It was only about that one song")
    }

    func testANewTimeToStopReplacesTheOldOne() async throws {
        let (app, service, _, _) = makeApp([Array(songs[0...1])])
        await app.finish(.togglePlayPause)
        await say("stop in one second", to: app)
        await say("stop in an hour", to: app)
        try await Task.sleep(for: .seconds(1.8))
        XCTAssertEqual(app.state, .playing)
        XCTAssertEqual(try XCTUnwrap(app.stopsAt).timeIntervalSinceNow, 3600, accuracy: 10)
        let isPlaying = await service.isPlaying
        XCTAssertTrue(isPlaying)
    }

    func testSomebodyWhoSpeaksUpWhileItFadesKeepsTheMusic() async throws {
        let (app, service, _, _) = makeApp([Array(songs[0...1])])
        await app.finish(.togglePlayPause)
        await say("stop in 4 seconds", to: app)
        await wait { app.stopsAt == nil } // the fade begins, and takes a second
        await say("what song is this", to: app)
        try await Task.sleep(for: .seconds(1.6))
        XCTAssertEqual(app.state, .playing)
        let isPlaying = await service.isPlaying
        XCTAssertTrue(isPlaying)
    }

    // MARK: - A timer for the eggs

    func testANewTimerReplacesTheOldOne() async throws {
        let (app, _, _, voice) = makeApp([Array(songs[0...1])])
        await app.finish(.togglePlayPause)
        await say("set a timer for one second", to: app)
        await say("set a timer for ten minutes", to: app)
        try await Task.sleep(for: .seconds(1.6))
        let said = await voice.said
        XCTAssertFalse(said.contains { $0.contains("Time’s up") }, "\(said)")
        XCTAssertNotNil(app.timerEnds)
    }

    func testATimerNeitherStartsAPausedSongNorInterrupts() async throws {
        let (app, service, _, voice) = makeApp([Array(songs[0...1])])
        func hasRung() async -> Bool { await voice.said.contains { $0.contains("Time’s up") } }
        await app.finish(.togglePlayPause, .togglePlayPause)
        XCTAssertEqual(app.state, .paused)
        await say("set a timer for one second", to: app)
        await app.finish(.toggleKeyboardSteer)
        try await Task.sleep(for: .seconds(1.6))
        var rang = await hasRung()
        XCTAssertFalse(rang, "Somebody is typing")
        XCTAssertEqual(app.state, .listening)
        await app.finish(.cancelVoiceSteer)
        await wait { await hasRung() && app.state != .speaking }
        rang = await hasRung()
        XCTAssertTrue(rang)
        XCTAssertEqual(app.state, .paused)
        let isPlaying = await service.isPlaying
        XCTAssertFalse(isPlaying)
    }

    // MARK: - Away from the screen

    func testAQuietMomentBetweenTwoSongsIsNoPause() async {
        let (app, service, _, _) = makeApp([Array(songs[0...3])], on: .appleMusic)
        await app.finish(.togglePlayPause)
        await look(at: service, 3)
        await service.breathe(for: 1)
        var states = Set<String>()
        let before = await service.looks
        await wait { states.insert("\(app.state)"); return await service.looks >= before + 10 }
        XCTAssertEqual(states, ["playing"])
    }

    func testASkipOnTheLockScreenIsASkip() async {
        let (app, service, _, _) = makeApp([Array(songs[0...3])], on: .appleMusic)
        await app.finish(.togglePlayPause)
        await service.go(to: songs[1], at: 1)
        await wait { app.currentTrack == songs[1] }
        XCTAssertEqual(app.upcomingQueue, Array(songs[2...3]))
        let taste = app.memory.snapshot(recentFromProvider: [], likedFromProvider: [])
        XCTAssertEqual(taste.recentlySkipped, [songs[0].summaryLine])
        XCTAssertTrue(taste.recentlyCompleted.isEmpty)
    }

    func testTheWordsOfASongThatBeganInAPocketAreThereWhenSomebodyLooks() async {
        let (app, _, _, _) = makeApp([Array(songs[0...1])])
        await app.finish(.togglePlayPause)
        await app.waitForLyrics()
        XCTAssertEqual(app.currentLyrics?.plainLines, ["Dreams"])
        app.send(.scenePhaseChanged(.background))
        app.audioDirector.onStreamItemAutoAdvanced?(songs[0].id, songs[1].id)
        await wait { app.currentTrack == songs[1] }
        XCTAssertNil(app.currentLyrics, "Not the words of the last song")
        app.send(.scenePhaseChanged(.active))
        await app.waitForLyrics()
        XCTAssertEqual(app.currentLyrics?.plainLines, ["Yellow"])
    }
}
