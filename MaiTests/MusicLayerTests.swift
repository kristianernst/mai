import MediaPlayer
import XCTest
@testable import Mai

/// What keeps the app independent of any one music service. A new service, or new terms at an old one,
/// has to pass here first.
@MainActor
final class MusicLayerTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    /// The rest of the app asks `MusicService` what a service can do and what it allows.
    func testOnlyTheMusicLayerKnowsServicesByName() throws {
        let app = Self.root.appending(path: "Mai")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" && !$0.path().contains("/Music/") }
        XCTAssertGreaterThan(files.count, 100, "The sources aren’t where this test looks for them")
        for file in files {
            for (index, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated() {
                guard line.range(of: #"\.(?:spotify|youtubeMusic|appleMusic)\b"#, options: .regularExpression) != nil else { continue }
                XCTFail("\(file.lastPathComponent):\(index + 1) asks for a service by name. Ask `provider.service` or `provider.service.terms` instead, and add the question to MusicService.swift if it’s missing.\n\(line)")
            }
        }
    }

    func testEveryServiceSaysWhereItsTermsAreWritten() {
        for kind in MusicProviderKind.allCases where kind != .ambient {
            let service = kind.service
            XCTAssertFalse(service.terms.written.isEmpty, service.name)
            XCTAssertNotNil(service.page(for: "123"), service.name)
            XCTAssertFalse(service.spokenNames.isEmpty, service.name)
            // Whatever may not teach Juju may not reach a model or OpenAI either.
            if !service.terms.learning { XCTAssertFalse(service.terms.models || service.terms.sharingTaste, service.name) }
        }
    }

    func testTheTermsDecideWhatCanBeChosen() throws {
        let newYear = try XCTUnwrap(DateComponents(calendar: .utc, year: 2027, month: 1, day: 1).date)
        let after = try XCTUnwrap(DateComponents(calendar: .utc, year: 2027, month: 1, day: 8).date)
        XCTAssertEqual(MusicProviderKind.defaultForBuild, .appleMusic)
        for day in [newYear, after] {
            XCTAssertEqual(MusicProviderKind.choices(on: day, isPersonal: false), [.appleMusic])
        }
        XCTAssertEqual(MusicProviderKind.choices(on: newYear, isPersonal: true), [.appleMusic, .spotify, .youtubeMusic, .ambient])
        XCTAssertEqual(MusicProviderKind.choices(on: after, isPersonal: true), [.appleMusic, .youtubeMusic, .ambient])
        let closing = try XCTUnwrap(DateComponents(calendar: Calendar(identifier: .gregorian), year: 2027, month: 1, day: 7).date)
        XCTAssertFalse(MusicService.spotify.isOpen(on: closing), "The new terms count from that day on, not from the day after")
        XCTAssertTrue(MusicService.spotify.isOpen(on: closing - 1))
    }

    func testTheLivePlayersAndAccountsMatchTheBuild() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "mai.live.\(UUID().uuidString)"))
        let settings = AppSettings(defaults: defaults, useKeychain: false)
        let sources = MusicSources.live(settings: settings, audioDirector: AudioDirector())
        let personal = MusicProviderKind.isPersonalBuild
        let spotify = personal && MusicService.spotify.isOpen()
        XCTAssertEqual(MusicProviderKind.allCases.filter { sources.supports($0) }, MusicProviderKind.choices)
        XCTAssertTrue(sources[.appleMusic] is AppleMusicProvider)
        XCTAssertNotNil(sources.account(AppleMusicAccount.self))
        XCTAssertEqual(sources[.youtubeMusic] is YouTubeMusicProvider, personal)
        XCTAssertEqual(sources.account(for: .youtubeMusic) != nil, personal)
        XCTAssertEqual(sources[.spotify] is SpotifyMusicProvider, spotify)
        XCTAssertEqual(sources.account(for: .spotify) != nil, spotify)
        XCTAssertEqual(sources.supports(.ambient), personal)
        for kind in MusicProviderKind.allCases where !sources.supports(kind) {
            XCTAssertFalse(sources.status(of: kind).isReady)
        }
    }

    func testOnlyThePersonalBuildRequestsAccessToOptionalServices() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)
        let personal = MusicProviderKind.isPersonalBuild
        XCTAssertNotNil(info["NSAppleMusicUsageDescription"])
        XCTAssertEqual(info["MaiSpotifyAppID"] != nil, personal)
        XCTAssertEqual(!AppSettings.builtInSpotifyAppID.isEmpty, personal)
        XCTAssertEqual((info["LSApplicationQueriesSchemes"] as? [String] ?? []).contains("spotify"), personal)
        XCTAssertEqual(info["NSLocalNetworkUsageDescription"] != nil, personal)
        let transport = info["NSAppTransportSecurity"] as? [String: Any]
        XCTAssertEqual(transport?["NSAllowsLocalNetworking"] as? Bool ?? false, personal)
    }

    func testAnAppleOnlyAppRejectsOtherServicesAndBridgeLinks() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "mai.links.\(UUID().uuidString)"))
        let settings = AppSettings(defaults: defaults, useKeychain: false)
        let sources = MusicSources([.appleMusic: try XCTUnwrap(decks().first).provider])
        let app = MaiOrchestrator(settings: settings, memory: TasteMemoryStore(inMemory: true), audioDirector: AudioDirector(),
                                  lyricsService: NoLyrics(), sources: sources, systemVoice: Silence(), cloudVoice: Silence())
        for kind in MusicProviderKind.allCases where kind != .appleMusic {
            app.send(.switchProvider(kind))
            XCTAssertEqual(settings.musicProvider, .appleMusic)
        }
        let address = settings.ytmBridgeURL
        let link = try XCTUnwrap(BridgeLink(URL(string: "mai://configure?url=https://another.example&token=example")!))
        app.connectBridge(link)
        XCTAssertEqual(settings.musicProvider, .appleMusic)
        XCTAssertEqual(settings.ytmBridgeURL, address)
        XCTAssertTrue(settings.ytmBridgeToken.isEmpty)
        XCTAssertNil(defaults.string(forKey: "mai.ytmBridgeURL"))
    }

    func testTheDayAServiceClosesItsMusicGoesAndAnotherTakesOver() async throws {
        let after = try XCTUnwrap(DateComponents(calendar: .utc, year: 2027, month: 1, day: 8).date), deck = try XCTUnwrap(decks().first)
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.layer.\(UUID().uuidString)")!, useKeychain: false), memory = TasteMemoryStore(inMemory: true)
        settings.musicProvider = .spotify
        let app = MaiOrchestrator(settings: settings, memory: memory, audioDirector: AudioDirector(), lyricsService: NoLyrics(), sources: MusicSources(deck.provider),
                                  forceAgentOverride: LocalHeuristicAgent(), systemVoice: Silence(), cloudVoice: Silence())
        app.addHeart(.fixture(id: "s", title: "One", provider: .spotify))
        app.addHeart(.fixture(id: "a", title: "Two", provider: .appleMusic))
        app.leaveClosedServices(on: try XCTUnwrap(DateComponents(calendar: .utc, year: 2027, month: 1, day: 5).date))
        XCTAssertEqual(settings.musicProvider, .spotify, "Not a day too early")
        app.leaveClosedServices(on: after)
        XCTAssertEqual(settings.musicProvider, .defaultForBuild)
        XCTAssertEqual(memory.lovedSongs().map(\.id), ["a"])
        XCTAssertTrue(app.lastError?.hasPrefix("Spotify doesn’t allow AI DJs any more.") == true)
    }

    func testPeopleCallServicesByTheirNames() {
        XCTAssertEqual(SettingCommand("switch to apple music"), .source(.appleMusic))
        let optional: MusicProviderKind? = MusicProviderKind.isPersonalBuild ? .youtubeMusic : nil
        XCTAssertEqual(SettingCommand("play from YouTube Music"), .source(optional))
        XCTAssertEqual(SettingCommand(value: "source youtube music"), .source(optional))
        XCTAssertEqual(SettingCommand(value: "source apple music"), .source(.appleMusic))
        XCTAssertEqual(SettingCommand("use tidal"), .source(nil))
    }

    // MARK: - One player like another

    /// A service's player, and the button on the lock screen that Juju doesn't press.
    private struct Deck {
        let kind: MusicProviderKind
        let provider: any MusicProvider
        let pressNext: () -> Void
        let pressPrevious: () -> Void
        let press: (_ playing: Bool) -> Void
        /// What the player itself has after the song that's on, whatever Juju believes.
        let reallyWaits: () -> [Track]
        let isPlaying: () -> Bool
        /// A slow connection.
        let slowDown: (Duration) -> Void
    }

    /// Every service that has a player of its own and an open queue. A new one goes in here.
    private func decks() -> [Deck] {
        let jukebox = SilentJukebox()
        return [Deck(kind: .appleMusic, provider: AppleMusicProvider(catalogue: AppleCatalogue { _, _, _ in throw URLError(.notConnectedToInternet) }, player: jukebox),
                     pressNext: { jukebox.go(to: jukebox.place + 1) }, pressPrevious: { jukebox.go(to: jukebox.place - 1) }, press: jukebox.press,
                     reallyWaits: { Array(jukebox.order.dropFirst(jukebox.place + 1)) }, isPlaying: { jukebox.isPlaying }, slowDown: { jukebox.delay = $0 })]
    }

    private func songs(_ names: String, _ kind: MusicProviderKind) -> [Track] {
        names.map { Track(id: "\(kind.rawValue)-\($0)", uri: kind.service.uri(for: String($0)), title: "Song \($0)", artist: "Artist \($0)", album: nil, durationSeconds: 200, provider: kind) }
    }

    private func names(_ tracks: [Track]?) -> String { (tracks ?? []).map { String($0.title.last ?? " ") }.joined() }
    /// The song that's on, and what waits.
    private func names(_ now: PlaybackSnapshot) -> String { names([now.currentTrack].compactMap(\.self)) + names(now.upcoming) }
    private func names(_ app: MaiOrchestrator) -> String { names([app.currentTrack].compactMap(\.self) + app.upcomingQueue) }

    func testEveryPlayerKeepsItsQueueInOrder() async throws {
        for deck in decks() {
            let player = deck.provider, name = deck.kind.displayName, all = songs("ABCDEFG", deck.kind)
            try await player.playSet(tracks: Array(all[0...2]), from: 30)
            var now = try await player.currentPlayback()
            XCTAssertEqual(names(now), "ABC", name)
            XCTAssertTrue(now.isPlaying, name)
            XCTAssertEqual(now.elapsedSeconds, 30, accuracy: 1, name)

            // Another order while it plays doesn't touch the song that's on.
            let isLinedUp = try await player.lineUp([all[3], all[1]])
            try await player.enqueue(track: all[4])
            now = try await player.currentPlayback()
            XCTAssertTrue(isLinedUp, name)
            XCTAssertEqual(names(now.upcoming), "DBE", name)
            XCTAssertGreaterThanOrEqual(now.elapsedSeconds, 30, name)

            let isWrong = await player.advance(to: all[4]), isRight = await player.advance(to: all[3])
            XCTAssertFalse(isWrong, "\(name): it isn't next")
            XCTAssertTrue(isRight, name)
            player.takeOut(all[1])
            for _ in 0..<50 where names(try await player.currentPlayback().upcoming) != "E" { try await Task.sleep(for: .milliseconds(10)) }
            now = try await player.currentPlayback()
            XCTAssertEqual(names(now), "DE", name)
        }
    }

    /// Getting songs takes a while. Whatever happens meanwhile, the player ends up with what was wanted last.
    func testChangesThatOverlapAllCount() async throws {
        for deck in decks() {
            let player = deck.provider, name = deck.kind.displayName, all = songs("ABCDEF", deck.kind)
            try await player.playSet(tracks: Array(all[0...3]))
            _ = try await player.currentPlayback()
            deck.slowDown(.milliseconds(120))
            player.takeOut(all[1])
            player.takeOut(all[2])
            try await Task.sleep(for: .milliseconds(500))
            XCTAssertEqual(names(deck.reallyWaits()), "D", "\(name): both are out")
            // The song ends while the next one is looked up, and nobody has looked yet.
            async let isDone = player.lineUp([all[4], all[3], all[5]])
            try await Task.sleep(for: .milliseconds(40))
            deck.pressNext()
            _ = try await isDone
            let now = try await player.currentPlayback()
            XCTAssertEqual(names(now), "DEF", name)
            XCTAssertEqual(names(deck.reallyWaits()), "EF", "\(name): D plays already, so it doesn't wait any more")
            // A new set wins over a change that's still on its way.
            player.takeOut(all[4])
            try await player.playSet(tracks: Array(all[0...1]))
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertEqual(names(deck.reallyWaits()), "B", name)
        }
    }

    func testItEndsWithTheSongEvenWhenNobodyLooks() async throws {
        for deck in decks() {
            let player = deck.provider, name = deck.kind.displayName, all = songs("ABC", deck.kind)
            try await player.playSet(tracks: all)
            await player.stopAfterSong(true)
            XCTAssertEqual(names(deck.reallyWaits()), "", name)
            let still = try await player.currentPlayback()
            XCTAssertEqual(names(still.upcoming), "BC", "\(name): they still wait for later")
            try await player.seek(to: 199)
            _ = try await player.currentPlayback()
            for _ in 0..<40 where deck.isPlaying() { try await Task.sleep(for: .milliseconds(50)) }
            let now = try await player.currentPlayback()
            XCTAssertTrue(now.hasEnded, name)
            XCTAssertEqual(now.currentTrack?.title, "Song A", name)
            await player.stopAfterSong(false)
            XCTAssertEqual(names(deck.reallyWaits()), "BC", name)
        }
    }

    func testTheLockScreenCountsAsMuchAsJuju() async throws {
        for deck in decks() {
            let player = deck.provider, name = deck.kind.displayName, all = songs("ABC", deck.kind)
            try await player.playSet(tracks: all)
            _ = try await player.currentPlayback()
            // It says so right away, and nobody has to wait for the next look.
            let start = Date.now
            async let change: Void = player.waitForChange(atMost: .seconds(20))
            try await Task.sleep(for: .milliseconds(50))
            deck.pressNext()
            await change
            XCTAssertLessThan(Date.now.timeIntervalSince(start), 5, name)
            var now = try await player.currentPlayback()
            XCTAssertEqual(names(now), "BC", name)
            deck.pressPrevious()
            now = try await player.currentPlayback()
            XCTAssertEqual(names(now), "ABC", "\(name): going back brings the old order back, too")
            deck.press(false)
            now = try await player.currentPlayback()
            XCTAssertFalse(now.isPlaying, name)
            XCTAssertFalse(now.hasEnded, name)
        }
    }

    /// A song may be asked for twice. Where the player is decides which of them it's at.
    func testTheSameSongTwiceDoesNotGoRoundInCircles() async throws {
        for deck in decks() {
            let player = deck.provider, name = deck.kind.displayName, all = songs("ABAC", deck.kind)
            try await player.playSet(tracks: all)
            _ = try await player.currentPlayback()
            for expected in ["BAC", "AC", "C"] {
                deck.pressNext()
                let now = try await player.currentPlayback()
                XCTAssertEqual(names(now), expected, name)
            }
        }
    }

    /// Juju orders the rest while it still believes in the song before.
    func testASongThatHasBegunDoesNotWaitAgain() async throws {
        for deck in decks() {
            let player = deck.provider, name = deck.kind.displayName, all = songs("ABCDE", deck.kind)
            try await player.playSet(tracks: Array(all[0...2]))
            _ = try await player.currentPlayback()
            deck.pressNext()
            try await player.enqueue(track: all[3])
            _ = try await player.lineUp([all[1], all[4]])
            XCTAssertEqual(names(deck.reallyWaits()), "E", name)
            let now = try await player.currentPlayback()
            XCTAssertEqual(names(now), "BE", name)
        }
    }

    func testTheEndOfTheLastSongIsNoPause() async throws {
        for deck in decks() {
            let player = deck.provider, name = deck.kind.displayName, all = songs("AB", deck.kind)
            try await player.playSet(tracks: all, from: 10)
            _ = await player.advance(to: all[1])
            try await player.seek(to: 199)
            _ = try await player.currentPlayback()
            deck.pressNext()
            let now = try await player.currentPlayback()
            XCTAssertTrue(now.hasEnded, name)
            XCTAssertEqual(now.currentTrack?.title, "Song B", name)
        }
    }

    // MARK: - The whole app beside such a player

    private struct Silence: VoiceOutputEngine {
        func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws {}
        func stopSpeaking() async {}
    }
    /// Talks for as long as it's told, and hears whether a song plays under it.
    @MainActor private final class Talker: VoiceOutputEngine {
        var length = Duration.zero
        private(set) var said: [String] = []
        private(set) var isTalking = false
        nonisolated func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws { try await talk(text) }
        nonisolated func stopSpeaking() async { await quiet() }
        private func quiet() { isTalking = false }
        private func talk(_ text: String) async throws {
            (said, isTalking) = (said + [text], true)
            defer { isTalking = false }
            let end = ContinuousClock.now + length
            while isTalking, .now < end { try await Task.sleep(for: .milliseconds(10)) }
        }
    }
    private struct NoLyrics: LyricsProviding {
        func lyrics(for track: Track) async -> TrackLyrics { XCTFail("Nobody may be asked for the words"); return TrackLyrics(syncedLines: [], plainLines: [], isInstrumental: false) }
    }

    /// Starts with these songs, and never has another idea.
    private struct Fan: AgentEngine {
        let songs: [Track]
        let thought: Thought
        func planNextSet(reason: SetPlanReason, context: DJContext, tools: DJTools) async throws -> DJPlan { DJPlan(tracks: context.currentTrack == nil ? songs : [], spokenIntro: nil, mood: .golden, updatedDirection: nil) }
        func handleUserRequest(_ utterance: String, context: DJContext, tools: DJTools) async throws -> DJResponseKind {
            while await !thought.isDone { try await Task.sleep(for: .milliseconds(20)) }
            return .say("I thought about it.")
        }
    }
    @MainActor private final class Thought { var isDone = false }

    private func app(with deck: Deck, playing songs: [Track], voice: any VoiceOutputEngine = Silence(), thought: Thought = Thought()) async -> MaiOrchestrator {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.layer.\(UUID().uuidString)")!, useKeychain: false)
        settings.musicProvider = deck.kind
        settings.talksBetweenSongs = false
        let app = MaiOrchestrator(settings: settings, memory: TasteMemoryStore(inMemory: true), audioDirector: AudioDirector(), lyricsService: NoLyrics(),
                                  sources: MusicSources(deck.provider), forceAgentOverride: Fan(songs: songs, thought: thought), systemVoice: voice, cloudVoice: voice)
        app.send(.scenePhaseChanged(.active))
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        return app
    }

    private func wait(until isTrue: () -> Bool) async throws { for _ in 0..<60 where !isTrue() { try await Task.sleep(for: .milliseconds(100)) } }

    func testJujuFollowsTheLockScreen() async throws {
        for deck in decks() {
            let all = songs("ABCDEF", deck.kind), app = await app(with: deck, playing: all), name = deck.kind.displayName
            XCTAssertEqual(names(app), "ABCDEF", name)
            deck.pressNext()
            try await wait { app.currentTrack?.title == "Song B" }
            XCTAssertEqual(names(app), "BCDEF", name)
            deck.press(false)
            try await wait { app.state == .paused }
            XCTAssertEqual(app.state, .paused, name)
            deck.press(true)
            try await wait { app.state == .playing }
            XCTAssertEqual(app.state, .playing, "\(name): play on the lock screen plays here, too")
            // Juju's own buttons go the same way.
            app.send(.next)
            await app.waitForCurrentAction()
            XCTAssertEqual(app.currentTrack?.title, "Song C", name)
            app.send(.removeQueued(all[3]))
            XCTAssertEqual(names(app.upcomingQueue), "EF", name)
            try await wait { names(deck.reallyWaits()) == "EF" }
            deck.pressNext()
            try await wait { app.currentTrack?.title == "Song E" }
            XCTAssertEqual(app.currentTrack?.title, "Song E", "\(name): what was taken out doesn't come")
            app.send(.togglePlayPause)
            await app.waitForCurrentAction()
            XCTAssertEqual(app.state, .paused, name)
            try await Task.sleep(for: .milliseconds(700))
            XCTAssertEqual(app.state, .paused, "\(name): and it stays that way")
        }
    }

    /// From the button iOS shows all the way to the song.
    func testEveryButtonOnTheLockScreenDoesWhatItShows() async throws {
        for deck in decks() {
            let name = deck.kind.displayName, app = try await LockScreen.catching { await app(with: deck, playing: songs("ABC", deck.kind)) }
            for (button, isPlaying) in [(\MPRemoteCommandCenter.pauseCommand, false), (\.playCommand, true), (\.togglePlayPauseCommand, false), (\.togglePlayPauseCommand, true),
                                        (\.pauseCommand, false), (\.pauseCommand, false), (\.playCommand, true), (\.playCommand, true)] {
                LockScreen.press(button)
                try await Task.sleep(for: .milliseconds(50))
                await app.waitForCurrentAction()
                XCTAssertEqual(app.state, isPlaying ? .playing : .paused, "\(name): \(button)")
                XCTAssertEqual(deck.isPlaying(), isPlaying, "\(name): \(button)")
            }
            LockScreen.press(\.nextTrackCommand)
            try await wait { app.currentTrack?.title == "Song B" }
            XCTAssertEqual(names(app), "BC", name)
            await app.waitForCurrentAction()
            LockScreen.press(\.previousTrackCommand)
            try await wait { app.currentTrack?.title == "Song A" }
            XCTAssertEqual(app.currentTrack?.title, "Song A", "\(name): one press goes one song back")
            await app.waitForCurrentAction()
            LockScreen.drag(to: 90)
            try await Task.sleep(for: .milliseconds(200))
            let now = try await deck.provider.currentPlayback()
            XCTAssertEqual(now.elapsedSeconds, 90, accuracy: 5, name)
        }
    }

    func testSiriStartsTheMusicAndHeartsTheRightWayRound() async throws {
        for deck in decks() {
            let app = await app(with: deck, playing: songs("AB", deck.kind)), siri = SiriSession(mai: app), name = deck.kind.displayName
            try await siri.playMix()
            XCTAssertTrue(deck.isPlaying(), "\(name): “play my mix” is no reason to stop it")
            app.send(.togglePlayPause)
            await app.waitForCurrentAction()
            XCTAssertFalse(deck.isPlaying(), name)
            try await siri.playMix()
            XCTAssertTrue(deck.isPlaying(), name)
            XCTAssertEqual(try siri.setLoved(true).title, "Song A")
            XCTAssertEqual(app.memory.lovedSongs().map(\.title), ["Song A"], name)
            _ = try siri.setLoved(false)
            XCTAssertEqual(app.memory.lovedSongs().map(\.title), [], name)
        }
    }

    /// Something only a model could answer.
    private let hard = "zorbulate the frandle for me"

    func testSongsGoOnWhileJujuThinks() async throws {
        for deck in decks() {
            let all = songs("ABCD", deck.kind), thought = Thought(), app = await app(with: deck, playing: all, thought: thought), name = deck.kind.displayName
            app.send(.submitSteering(hard))
            try await wait { app.state == .thinking }
            deck.pressNext()
            try await wait { app.currentTrack?.title == "Song B" }
            XCTAssertEqual(app.state, .thinking, "\(name): the song changes, and Juju goes on thinking")
            XCTAssertEqual(names(app), "BCD", name)
            // A pause in the middle of it is one, whatever the answer is.
            deck.press(false)
            try await Task.sleep(for: .milliseconds(700))
            thought.isDone = true
            await app.waitForCurrentAction()
            XCTAssertEqual(app.state, .paused, name)
            XCTAssertFalse(deck.isPlaying(), "\(name): it was paused on the lock screen, and nobody pressed play")
        }
    }

    func testJujuIsQuietAsSoonAsSomebodyPressesPlay() async throws {
        for deck in decks() where !deck.kind.service.terms.talkingOver {
            let voice = Talker(), app = await app(with: deck, playing: songs("ABCD", deck.kind), voice: voice), name = deck.kind.displayName
            app.settings.talksBetweenSongs = true
            voice.length = .seconds(20)
            app.send(.submitSteering("what song is this?"))
            try await wait { voice.isTalking }
            XCTAssertFalse(deck.isPlaying(), "\(name): they take turns")
            deck.press(true)
            try await wait { !voice.isTalking }
            XCTAssertFalse(voice.isTalking, name)
            await app.waitForCurrentAction()
            XCTAssertEqual(app.state, .playing, name)
            XCTAssertTrue(deck.isPlaying(), name)
            // A tap in the app does the same, and the music comes back.
            app.send(.submitSteering("what song is this?"))
            try await wait { voice.isTalking }
            app.send(.togglePlayPause)
            await app.waitForCurrentAction()
            XCTAssertEqual(app.state, .playing, name)
            XCTAssertTrue(deck.isPlaying(), name)
            XCTAssertEqual(voice.said.count, 2, "\(name): it doesn't start over: \(voice.said)")
        }
    }

    func testItStopsAfterAsManySongsAsAskedFor() async throws {
        for deck in decks() {
            let app = await app(with: deck, playing: songs("ABCDE", deck.kind)), name = deck.kind.displayName
            app.send(.submitSteering("play two more songs and then stop"))
            await app.waitForCurrentAction()
            // In a pocket, where Juju looks rarely.
            app.send(.scenePhaseChanged(.background))
            for title in ["Song B", "Song C"] {
                XCTAssertTrue(deck.isPlaying(), name)
                deck.pressNext()
                try await wait { app.currentTrack?.title == title }
                XCTAssertEqual(app.currentTrack?.title, title, name)
            }
            try await Task.sleep(for: .milliseconds(400))
            XCTAssertEqual(app.state, .playing, "\(name): the last one plays, too")
            XCTAssertTrue(deck.isPlaying(), name)
            XCTAssertEqual(names(deck.reallyWaits()), "", name)
            try await deck.provider.seek(to: 198)
            _ = try await deck.provider.currentPlayback()
            try await wait { app.state == .paused }
            XCTAssertEqual(app.state, .paused, name)
            XCTAssertEqual(app.currentTrack?.title, "Song C", name)
            XCTAssertFalse(app.stopsAfterSong, name)
        }
    }
}
