import Foundation
import XCTest
@testable import Mai

// MARK: - Deterministic Mocks for Orchestrator State Machine Tests

/// Hold a single operation across cancellation, as a provider can do while
/// finishing an HTTP request. The test owns the release, even on timeout.
@MainActor
private final class PendingCall {
    private var resume: CheckedContinuation<Void, Never>?
    private var released = false
    private let entered = XCTestExpectation(description: "Provider request started")

    func hold() async {
        entered.fulfill()
        if !released { await withCheckedContinuation { resume = $0 } }
    }

    func waitForStart() async {
        let result = await XCTWaiter.fulfillment(of: [entered], timeout: 2)
        XCTAssertEqual(result, .completed)
    }

    func release() {
        released = true
        resume?.resume()
        resume = nil
    }
}

private actor DelayedLyrics: LyricsProviding {
    let first: PendingCall
    var requests: [String] = []

    init(first: PendingCall) { self.first = first }

    func lyrics(for track: Track) async -> TrackLyrics {
        requests.append(track.id)
        if track.id == "one" { await first.hold() }
        return TrackLyrics(syncedLines: [], plainLines: [track.title], isInstrumental: false)
    }
}

private actor MockMusicProvider: MusicProvider {
    var playedSets: [[Track]] = []
    var enqueuedTracks: [Track] = []
    var relatedToReturn: [Track] = []
    var pauseCount = 0
    var resumeCount = 0
    var stopCount = 0
    var likedTrackIDs: [String] = []
    var lastSeekSeconds: Double?
    var snapshotToReturn: PlaybackSnapshot = .empty

    private var online = true
    private var pendingCheck: PendingCall?
    private var results: [Track] = []
    private(set) var checks = 0
    private(set) var searches: [String] = []
    private(set) var libraryReads = 0
    private var failLibrary = false
    var isConnected: Bool {
        get async {
            checks += 1
            let result = online
            if let call = pendingCheck {
                pendingCheck = nil
                await call.hold()
            }
            return result
        }
    }

    func setOnline(_ value: Bool, results: [Track] = [], hold: PendingCall? = nil) {
        online = value
        self.results = results
        pendingCheck = hold
    }
    private var pendingPlay: PendingCall?
    func holdNextPlay(_ call: PendingCall) { pendingPlay = call }

    func setRelated(_ tracks: [Track]) {
        relatedToReturn = tracks
    }

    func failNextLibraryRead() { failLibrary = true }

    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) {
        libraryReads += 1
        if failLibrary {
            failLibrary = false
            throw URLError(.networkConnectionLost)
        }
        return ([], [])
    }

    func searchTracks(query: String, limit: Int) async throws -> [Track] {
        searches.append(query)
        if !online { throw URLError(.cannotConnectToHost) }
        return results
    }

    func fetchRelated(to track: Track, limit: Int) async throws -> [Track] {
        Array(relatedToReturn.prefix(limit))
    }

    func playSet(tracks: [Track]) async throws {
        if let call = pendingPlay {
            pendingPlay = nil
            await call.hold()
            throw URLError(.timedOut)
        }
        playedSets.append(tracks)
        if let first = tracks.first {
            snapshotToReturn = PlaybackSnapshot(
                currentTrack: first,
                isPlaying: true,
                elapsedSeconds: 0,
                durationSeconds: first.durationSeconds ?? 200
            )
        }
    }

    func enqueue(track: Track) async throws {
        enqueuedTracks.append(track)
    }

    func pause() async throws {
        pauseCount += 1
        snapshotToReturn.isPlaying = false
    }

    func resume() async throws {
        resumeCount += 1
        snapshotToReturn.isPlaying = true
    }

    func stop() async {
        stopCount += 1
        snapshotToReturn = .empty
    }

    func seek(to seconds: Double) async throws {
        lastSeekSeconds = seconds
        snapshotToReturn.elapsedSeconds = seconds
    }

    private(set) var removedLikes: [String] = []
    private var likeFailures = 0
    func failNextLike() { likeFailures += 1 }

    func setLiked(_ liked: Bool, track: Track) async throws -> LikeResult {
        if likeFailures > 0 { likeFailures -= 1; throw URLError(.networkConnectionLost) }
        if liked { likedTrackIDs.append(track.id) } else { removedLikes.append(track.id) }
        return .saved
    }

    func currentPlayback() async throws -> PlaybackSnapshot {
        snapshotToReturn
    }
}

private final class MockAgentEngine: AgentEngine, @unchecked Sendable {
    private let lock = NSLock()
    var nextPlans: [DJPlan] = []
    private var pendingPlan: PendingCall?
    func holdNextPlan(_ call: PendingCall) { lock.withLock { pendingPlan = call } }
    var steeringResponse: DJResponseKind?
    private(set) var planReasons: [String] = []

    func planNextSet(reason: SetPlanReason, context: DJContext, tools: DJTools) async throws -> DJPlan {
        let call = lock.withLock {
            defer { pendingPlan = nil }
            return pendingPlan
        }
        if let call {
            await call.hold()
            try Task.checkCancellation()
        }
        return lock.withLock {
            switch reason {
            case .autonomous: planReasons.append("autonomous")
            case .earlySkip: planReasons.append("earlySkip")
            case .refill: planReasons.append("refill")
            case .discoverFresh: planReasons.append("discoverFresh")
            }
            if !nextPlans.isEmpty {
                return nextPlans.removeFirst()
            }
            return DJPlan(tracks: [], spokenIntro: nil, mood: .serene, updatedDirection: nil)
        }
    }

    func handleUserRequest(_ utterance: String, context: DJContext, tools: DJTools) async throws -> DJResponseKind {
        lock.withLock {
            steeringResponse ?? .say("Acknowledged.")
        }
    }
}

private final class SilentMockVoice: VoiceOutputEngine, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var spokenLines: [String] = []

    func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws {
        lock.withLock { spokenLines.append(text) }
        await onProgress(SpeechProgress(level: 0, fraction: 1))
    }

    func stopSpeaking() async {}
}

// MARK: - Tests

@MainActor
final class OrchestratorStateMachineTests: XCTestCase {
    private func makeSuite(
        providerKind: MusicProviderKind = .youtubeMusic,
        talksBetweenSongs: Bool = true,
        lyricsService: (any LyricsProviding)? = nil,
        useLocalMix: Bool = false
    ) -> (MaiOrchestrator, MockMusicProvider, MockMusicProvider, MockAgentEngine, SilentMockVoice, TasteMemoryStore) {
        let suiteName = "mai.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let settings = AppSettings(defaults: defaults, useKeychain: false)
        settings.musicProvider = providerKind
        settings.talksBetweenSongs = talksBetweenSongs

        let memory = TasteMemoryStore(inMemory: true)
        let audio = AudioDirector()
        let lyrics = lyricsService ?? LyricsService(session: MockURLProtocol.makeSession())
        let ytm = MockMusicProvider()
        let spotify = MockMusicProvider()
        let agent = MockAgentEngine()
        let voice = SilentMockVoice()

        let orchestrator = MaiOrchestrator(
            settings: settings,
            memory: memory,
            audioDirector: audio,
            lyricsService: lyrics,
            sources: MusicSources([.spotify: spotify, .youtubeMusic: ytm, .ambient: ytm]),
            onDeviceAgent: agent,
            cloudAgent: agent,
            heuristicAgent: agent,
            forceAgentOverride: useLocalMix ? nil : agent,
            systemVoice: voice,
            cloudVoice: voice
        )
        return (orchestrator, ytm, spotify, agent, voice, memory)
    }

    func testPersonalMixButtonWordsAndSurpriseNeverNeedAnAgent() async {
        for action: MaiOrchestrator.Action in [.togglePlayPause, .submitSteering("play my mix"), .submitSteering("play something"), .submitSteering("surprise me")] {
            let (orch, music, _, agent, _, memory) = makeSuite(talksBetweenSongs: false, useLocalMix: true)
            let heart = Track.fixture(id: "home", title: "Old Friend", artist: "The Palms")
            let neighbour = Track.fixture(id: "guest", title: "A Visitor", artist: "West Park")
            memory.recordSignal(track: heart, kind: .loved, at: Date().addingTimeInterval(-3 * 86400))
            await music.setRelated([neighbour])
            orch.send(action)
            await orch.waitForCurrentAction()
            XCTAssertEqual(Set([orch.currentTrack?.id].compactMap { $0 } + orch.upcomingQueue.map(\.id)), [heart.id, neighbour.id])
            XCTAssertTrue(agent.planReasons.isEmpty)
        }
    }

    func testPersonalMixContinuesAfterLastRequestedSongAndRespectsASkipInTheList() async {
        let (orch, music, _, agent, _, _) = makeSuite(talksBetweenSongs: false, useLocalMix: true)
        let songs = [Track.fixture(id: "1", title: "Dreams", artist: "Fleetwood Mac"),
                     Track.fixture(id: "2", title: "Yellow", artist: "Coldplay"),
                     Track.fixture(id: "3", title: "Nightcall", artist: "Kavinsky")]
        let next = Track.fixture(id: "4", title: "Ocean Drive", artist: "Duke Dumont")
        await music.setOnline(true, results: songs)
        await music.setRelated([next])
        orch.send(.submitSteering("play these: dreams, yellow, nightcall"))
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.currentTrack?.id, "1")
        orch.send(.next)
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.currentTrack?.id, "2")
        XCTAssertEqual(orch.upcomingQueue.first?.id, "3")
        orch.startProactiveRefill()
        await orch.waitForRefill()
        XCTAssertEqual(orch.upcomingQueue.prefix(2).map(\.id), ["3", "4"])
        XCTAssertTrue(agent.planReasons.isEmpty)
    }

    func testPlayFiltersBannedArtistsDeduplicatesAndSpeaksIntro() async {
        let (orch, ytm, _, agent, voice, memory) = makeSuite()
        memory.addPreference("BannedBand", isBan: true)

        let t1 = Track.fixture(id: "ok-1", title: "Good Song", artist: "Daft Punk")
        let tBan = Track.fixture(id: "ban-1", title: "Nope", artist: "BannedBand")
        let tDup = Track.fixture(id: "ok-1", title: "Good Song", artist: "Daft Punk")
        let t2 = Track.fixture(id: "ok-2", title: "Second Song", artist: "Air")

        agent.nextPlans = [
            DJPlan(tracks: [tBan, t1, tDup, t2], spokenIntro: "Easing in.", mood: .golden, updatedDirection: "French touch")
        ]

        orch.send(.togglePlayPause)
        await orch.waitForCurrentAction()

        XCTAssertEqual(orch.state, .playing)
        XCTAssertEqual(orch.currentTrack?.id, "ok-1")
        XCTAssertEqual(orch.upcomingQueue.map(\.id), ["ok-2"])
        XCTAssertEqual(orch.vibe, MoodVibe.golden.palette)
        XCTAssertEqual(voice.spokenLines.count, 1)
        XCTAssertTrue(voice.spokenLines[0].hasPrefix("Easing in. "))
        XCTAssertTrue(voice.spokenLines[0].contains("Daft Punk"), "The intro names what is playing")
        let played = await ytm.playedSets
        XCTAssertEqual(played.first?.map(\.id), ["ok-1", "ok-2"])
    }

    func testEarlySkipAdvancesInstantlyAndSplicesBackgroundPivotTail() async {
        let (orch, _, _, agent, _, memory) = makeSuite(talksBetweenSongs: false)
        let t1 = Track.fixture(id: "t1", title: "First", artist: "A")
        let t2 = Track.fixture(id: "t2", title: "Second", artist: "B")
        let pivot = Track.fixture(id: "p1", title: "Pivot", artist: "C")

        agent.nextPlans = [
            DJPlan(tracks: [t1, t2], spokenIntro: nil, mood: .serene, updatedDirection: nil),
            DJPlan(tracks: [pivot], spokenIntro: nil, mood: .upbeat, updatedDirection: "Higher energy", discoveryTrackIDs: ["p1"])
        ]

        orch.send(.togglePlayPause)
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.currentTrack?.id, "t1")

        // Skip immediately (<28s) -> advances instantly to pre-queued t2 with 0ms stall,
        // then splices the pivoted arc (p1) into upcomingQueue in the background!
        orch.send(.next)
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.currentTrack?.id, "t2")

        await orch.waitForTailReplan()
        XCTAssertEqual(orch.upcomingQueue.map(\.id), ["p1"])
        XCTAssertEqual(agent.planReasons, ["autonomous", "earlySkip"])
        let snap = memory.snapshot(recentFromProvider: [], likedFromProvider: [])
        XCTAssertTrue(snap.recentlySkipped.contains("First — A"))
    }

    func testPreviousStepsCleanlyBackThroughHistoryWithoutPingPonging() async {
        let (orch, _, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        let t1 = Track.fixture(id: "t1", title: "One", artist: "A")
        let t2 = Track.fixture(id: "t2", title: "Two", artist: "B")
        let t3 = Track.fixture(id: "t3", title: "Three", artist: "C")

        agent.nextPlans = [
            DJPlan(tracks: [t1, t2, t3], spokenIntro: nil, mood: .serene, updatedDirection: nil)
        ]

        orch.send(.togglePlayPause)
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.currentTrack?.id, "t1")

        orch.send(.playQueued(t2))
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.currentTrack?.id, "t2")

        orch.send(.playQueued(t3))
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.currentTrack?.id, "t3")

        // First Previous -> t2
        orch.send(.previous)
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.currentTrack?.id, "t2")

        // Second Previous -> t1 (previously ping-ponged back to t3!)
        orch.send(.previous)
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.currentTrack?.id, "t1")
    }

    func testSwitchProviderStopsOutgoingProviderAndResetsSession() async {
        let (orch, ytm, _, agent, _, _) = makeSuite(providerKind: .youtubeMusic, talksBetweenSongs: false)
        agent.nextPlans = [
            DJPlan(tracks: [Track.fixture(id: "t1")], spokenIntro: nil, mood: .serene, updatedDirection: nil)
        ]

        orch.send(.togglePlayPause)
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.state, .playing)

        orch.send(.switchProvider(.spotify))
        await orch.waitForCurrentAction()

        let stopCount = await ytm.stopCount
        XCTAssertEqual(stopCount, 1)
        XCTAssertEqual(orch.state, .idle)
        XCTAssertNil(orch.currentTrack)
        XCTAssertTrue(orch.upcomingQueue.isEmpty)
        XCTAssertEqual(orch.settings.musicProvider, .spotify)
    }

    func testVoiceSteerSayRestoresPausedStateRatherThanForcePlaying() async {
        let (orch, _, _, agent, voice, _) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [
            DJPlan(tracks: [Track.fixture(id: "t1")], spokenIntro: nil, mood: .serene, updatedDirection: nil)
        ]

        orch.send(.togglePlayPause)
        await orch.waitForCurrentAction()
        orch.send(.togglePlayPause) // pause
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.state, .paused)

        // Open keyboard steer while paused, then submit a `.say` response
        orch.send(.toggleKeyboardSteer)
        await orch.waitForCurrentAction()
        agent.steeringResponse = .say("Still paused here.")
        orch.send(.submitSteering("just checking in"))
        await orch.waitForCurrentAction()

        XCTAssertEqual(voice.spokenLines.last, "Still paused here.")
        XCTAssertEqual(orch.state, .paused)
    }

    func testBlankKeyboardSendRestoresTransportAndVolumeWithoutARequest() async {
        let (app, provider, _, agent, voice, _) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan(songs)]
        for expected in [AgentState.idle, .playing, .paused] {
            if expected != .idle {
                app.send(.togglePlayPause)
                await app.waitForCurrentAction()
            }
            let originalTrack = app.currentTrack
            let originalQueue = app.upcomingQueue
            let checks = await provider.checks
            for blank in ["", "  \n\t"] {
                app.send(.toggleKeyboardSteer)
                await app.waitForCurrentAction()
                XCTAssertTrue(app.isListeningKeyboardMode)
                XCTAssertTrue(app.audioDirector.isDucking)

                app.send(.submitSteering(blank))
                await app.waitForCurrentAction()
                XCTAssertEqual(app.state, expected)
                XCTAssertFalse(app.isListeningKeyboardMode)
                XCTAssertFalse(app.audioDirector.isDucking)
                XCTAssertEqual(app.currentTrack, originalTrack)
                XCTAssertEqual(app.upcomingQueue, originalQueue)
                XCTAssertNil(app.lastError)
                let updatedChecks = await provider.checks
                XCTAssertEqual(updatedChecks, checks)
            }
        }
        XCTAssertEqual(agent.planReasons, ["autonomous"])
        XCTAssertTrue(voice.spokenLines.isEmpty)
    }

    func testDirectMoodRequestRestoresTransportWithoutOpeningComposer() async {
        let (orch, provider, _, agent, voice, _) = makeSuite(talksBetweenSongs: false)
        let track = Track.fixture(id: "original")
        agent.nextPlans = [DJPlan(tracks: [track], spokenIntro: nil, mood: .serene, updatedDirection: nil)]
        agent.steeringResponse = .say("Nothing matched.")

        for expected in [AgentState.playing, .paused] {
            orch.send(.togglePlayPause)
            await orch.waitForCurrentAction()
            XCTAssertEqual(orch.state, expected)

            // Not a genre, so it takes the agent.
            orch.send(.submitSteering("Play whatever suits an empty beach"))
            await orch.waitForCurrentAction()

            XCTAssertEqual(voice.spokenLines.last, "Nothing matched.")
            XCTAssertEqual(orch.state, expected)
            XCTAssertEqual(orch.currentTrack?.id, track.id)
            let snapshot = await provider.snapshotToReturn
            XCTAssertEqual(snapshot.isPlaying, expected == .playing)
        }
    }

    func testEmptyDirectMixKeepsPlayingTheExistingSong() async {
        let (orch, provider, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        let track = Track.fixture(id: "original")
        agent.nextPlans = [
            DJPlan(tracks: [track], spokenIntro: nil, mood: .serene, updatedDirection: nil),
            DJPlan(tracks: [], spokenIntro: nil, mood: .upbeat, updatedDirection: nil)
        ]
        orch.send(.togglePlayPause)
        await orch.waitForCurrentAction()

        orch.send(.submitSteering("surprise me"))
        await orch.waitForCurrentAction()

        XCTAssertNotNil(orch.lastError)
        XCTAssertEqual(orch.currentTrack?.id, track.id)
        XCTAssertEqual(orch.state, .playing)
        XCTAssertEqual(orch.vibe, MoodVibe.serene.palette)
        let playedSets = await provider.playedSets
        XCTAssertEqual(playedSets, [[track]])
    }

    func testDirectQueryExtractorCleansNaturalVoiceCommands() {
        XCTAssertEqual(
            OnDeviceFoundationAgent.extractDirectQuery(from: "play instant crush by daft punk"),
            "instant crush daft punk"
        )
        XCTAssertEqual(
            OnDeviceFoundationAgent.extractDirectQuery(from: "Hey Mai, can you put on some Khruangbin?"),
            "some Khruangbin"
        )
        XCTAssertEqual(
            OnDeviceFoundationAgent.extractDirectQuery(from: "queue up Veridis Quo by Daft Punk"),
            "Veridis Quo Daft Punk"
        )
    }

    func testRemoveQueuedPrunesUpcomingTrack() async {
        let (orch, _, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        let t1 = Track.fixture(id: "t1", title: "One", artist: "Daft Punk")
        let t2 = Track.fixture(id: "t2", title: "Two", artist: "Parcels")
        let t3 = Track.fixture(id: "t3", title: "Three", artist: "Air")
        agent.nextPlans = [DJPlan(tracks: [t1, t2, t3], spokenIntro: nil, mood: .serene, updatedDirection: nil)]

        orch.send(.togglePlayPause)
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.upcomingQueue.map(\.id), ["t2", "t3"])

        orch.send(.removeQueued(t2))
        XCTAssertEqual(orch.upcomingQueue.map(\.id), ["t3"])
    }

    func testFastPathMoreLikeThisExpandsRelatedRadioWithoutCallingLLM() async {
        let (orch, ytm, _, agent, voice, _) = makeSuite(talksBetweenSongs: true)
        let t1 = Track.fixture(id: "t1", title: "Instant Crush", artist: "Daft Punk")
        let r1 = Track.fixture(id: "r1", title: "Get Lucky", artist: "Daft Punk")
        let r2 = Track.fixture(id: "r2", title: "On Melancholy Hill", artist: "Gorillaz")
        agent.nextPlans = [DJPlan(tracks: [t1], spokenIntro: nil, mood: .serene, updatedDirection: nil)]
        await ytm.setRelated([r1, r2])

        orch.send(.togglePlayPause)
        await orch.waitForCurrentAction()

        orch.send(.submitSteering("more like this"))
        await orch.waitForCurrentAction()

        XCTAssertEqual(orch.upcomingQueue.map(\.id), ["r1", "r2"])
        let enqueued = await ytm.enqueuedTracks
        XCTAssertEqual(enqueued.map(\.id), ["r1", "r2"])
        XCTAssertEqual(voice.spokenLines.last, "Okay, more like this.")
    }

    func testFastPathNeverPlayBansArtistPurgesQueueAndPivotsWhenMatchingCurrent() async {
        let (orch, _, _, agent, _, memory) = makeSuite(talksBetweenSongs: false)
        let bannedNow = Track.fixture(id: "b1", title: "Song A", artist: "Nickelback")
        let bannedQueued = Track.fixture(id: "b2", title: "Song B", artist: "Nickelback")
        let freshPivot = Track.fixture(id: "ok1", title: "Veridis Quo", artist: "Daft Punk")
        agent.nextPlans = [
            DJPlan(tracks: [bannedNow, bannedQueued], spokenIntro: nil, mood: .serene, updatedDirection: nil),
            DJPlan(tracks: [freshPivot], spokenIntro: nil, mood: .golden, updatedDirection: nil)
        ]

        orch.send(.togglePlayPause)
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.currentTrack?.artist, "Nickelback")

        orch.send(.submitSteering("never play Nickelback"))
        await orch.waitForCurrentAction()

        XCTAssertEqual(orch.currentTrack?.id, "ok1")
        XCTAssertTrue(orch.upcomingQueue.isEmpty)
        let snap = memory.snapshot(recentFromProvider: [], likedFromProvider: [])
        XCTAssertTrue(snap.bannedArtists.contains("Nickelback"))
    }

    func testFastPathSurpriseMeTriggersDiscoverFreshAndBanditUpdatesOnDiscoveryLove() async {
        let (orch, _, _, agent, _, memory) = makeSuite(talksBetweenSongs: false)
        let freshDrop = Track.fixture(id: "fresh-2026", title: "New Wave", artist: "L'Impératrice")
        agent.nextPlans = [
            DJPlan(
                tracks: [freshDrop],
                spokenIntro: nil,
                mood: .upbeat,
                updatedDirection: "Fresh discovery",
                discoveryTrackIDs: ["fresh-2026"]
            )
        ]

        let initialTemp = memory.snapshot(recentFromProvider: [], likedFromProvider: []).explorationTemperature

        orch.send(.submitSteering("surprise me"))
        await orch.waitForCurrentAction()

        XCTAssertEqual(agent.planReasons, ["discoverFresh"])
        XCTAssertEqual(orch.currentTrack?.id, "fresh-2026")

        // Loving a discovery track warms exploration temperature ONCE (idempotent across repeated taps)
        orch.send(.loveCurrentTrack)
        let afterFirstLove = memory.snapshot(recentFromProvider: [], likedFromProvider: [])
        XCTAssertGreaterThan(afterFirstLove.explorationTemperature, initialTemp)
        XCTAssertNotNil(afterFirstLove.recentPlayedTrackDates["fresh-2026"])

        orch.send(.loveCurrentTrack)
        orch.send(.loveCurrentTrack)
        let afterRepeatedLove = memory.snapshot(recentFromProvider: [], likedFromProvider: [])
        XCTAssertEqual(afterRepeatedLove.explorationTemperature, afterFirstLove.explorationTemperature, accuracy: 0.0001)
    }

    func testQueueDeduplicatesOverlappingUpcomingTracksAndAllowsDirectReplay() async {
        let (orch, ytm, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        let t1 = Track.fixture(id: "t1", title: "One", artist: "Daft Punk")
        let t2 = Track.fixture(id: "t2", title: "Two", artist: "Parcels")
        let t3 = Track.fixture(id: "t3", title: "Three", artist: "Air")

        agent.nextPlans = [
            DJPlan(tracks: [t1, t2, t3], spokenIntro: nil, mood: .serene, updatedDirection: nil)
        ]

        orch.send(.togglePlayPause)
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.upcomingQueue.map(\.id), ["t2", "t3"])

        // Queueing t2 again via "more like this" must NOT leave duplicate t2 IDs in upcomingQueue
        await ytm.setRelated([t2, Track.fixture(id: "t4", title: "Four", artist: "Phoenix")])
        orch.send(.submitSteering("more like this"))
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.upcomingQueue.map(\.id), ["t2", "t4", "t3"])

        await ytm.setRelated([.fixture(id: "alt", title: "Three (Official Audio)", artist: "Air")])
        orch.send(.submitSteering("more like this"))
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.upcomingQueue.map(\.id), ["alt", "t2", "t4"])

        // Explicit direct replay of current track t1 is permitted via directRequestTrackID
        agent.steeringResponse = .play(
            DJPlan(
                tracks: [t1, t3],
                spokenIntro: nil,
                mood: .golden,
                updatedDirection: "Replay One",
                directRequestTrackID: "t1"
            )
        )
        orch.send(.submitSteering("play One by Daft Punk"))
        await orch.waitForCurrentAction()
        XCTAssertEqual(orch.currentTrack?.id, "t1")
    }

    func testBanStopsPlaybackEvenIfTheNextPlanFailsAndDoesNotAlsoTrainASkip() async {
        let (app, source, _, agent, _, memory) = makeSuite(talksBetweenSongs: false)
        let blocked = Track.fixture(id: "blocked", title: "Rain", artist: "Air")
        agent.nextPlans = [DJPlan(tracks: [blocked], spokenIntro: nil, mood: .serene, updatedDirection: nil)]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        app.send(.submitSteering("never play this artist"))
        await app.waitForCurrentAction()
        let stops = await source.stopCount
        XCTAssertEqual(stops, 1)
        XCTAssertEqual(app.state, .idle)
        XCTAssertNil(app.currentTrack)
        let snapshot = memory.snapshot(recentFromProvider: [], likedFromProvider: [])
        XCTAssertTrue(snapshot.bannedArtists.contains("Air"))
        XCTAssertTrue(snapshot.recentlySkipped.isEmpty)
    }

    func testPausedSkipDoesNotTrainANegative() async {
        let (app, _, _, agent, _, memory) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [
            DJPlan(tracks: [.fixture(id: "a", title: "A"), .fixture(id: "b", title: "B")],
                   spokenIntro: nil, mood: .serene, updatedDirection: nil)
        ]
        for action in [MaiOrchestrator.Action.togglePlayPause, .togglePlayPause, .next] {
            app.send(action)
            await app.waitForCurrentAction()
        }
        await app.waitForTailReplan()
        XCTAssertTrue(memory.snapshot(recentFromProvider: [], likedFromProvider: []).recentlySkipped.isEmpty)
    }


    private let songs = ["one", "two", "three", "four"].map { Track.fixture(id: $0, title: $0, artist: "Band \($0)") }

    private func plan(_ tracks: [Track]) -> DJPlan {
        DJPlan(tracks: tracks, spokenIntro: nil, mood: .serene, updatedDirection: nil)
    }

    func testOfflineSongKeepsTheRequestAndRetriesExactlyOnce() async {
        let (app, provider, _, _, _, memory) = makeSuite(talksBetweenSongs: false)
        let request = "Play One by Band one"
        await provider.setOnline(false)
        app.send(.submitSteering(request))
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .idle)
        XCTAssertEqual(app.bridgeRecovery, .request(request))
        XCTAssertNil(app.lastError)
        XCTAssertNil(app.currentTrack)
        XCTAssertTrue(memory.snapshot(recentFromProvider: [], likedFromProvider: []).recentPlayedTrackDates.isEmpty)
        app.send(.scenePhaseChanged(.inactive))
        app.send(.scenePhaseChanged(.active))
        app.send(.retryBridge)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.bridgeRecovery, .request(request))

        await provider.setOnline(true, results: [songs[0]])
        app.send(.retryBridge)
        app.send(.retryBridge)
        await app.waitForCurrentAction()
        let plays = await provider.playedSets
        let queries = await provider.searches
        let checks = await provider.checks
        XCTAssertEqual(checks, 2, "A fresh successful search should not require an extra health request")
        XCTAssertEqual(queries, Array(repeating: "One Band one", count: 3))
        XCTAssertEqual(plays, [[songs[0]]])
        XCTAssertNil(app.bridgeRecovery)
        XCTAssertEqual(app.state, .playing)
    }

    func testCachedSuggestionCannotStartADeadPlayerOrIgnoreANewBlock() async {
        let (app, provider, _, _, _, memory) = makeSuite(talksBetweenSongs: false)
        await app.catalog.ingest(songs)
        await provider.setOnline(false)
        app.send(.playSuggestion(songs[0], query: "one"))
        await app.waitForCurrentAction()
        XCTAssertEqual(app.bridgeRecovery, .suggestion(songs[0], query: "one"))
        XCTAssertNil(app.currentTrack)
        XCTAssertTrue(memory.snapshot(recentFromProvider: [], likedFromProvider: []).recentPlayedTrackDates.isEmpty)
        memory.addPreference(songs[0].artist, isBan: true)
        await provider.setOnline(true)
        app.send(.retryBridge)
        await app.waitForCurrentAction()
        XCTAssertTrue(app.lastError?.contains("blocked") == true)
        XCTAssertNil(app.bridgeRecovery)
        let plays = await provider.playedSets
        XCTAssertTrue(plays.isEmpty)
    }

    func testMixOfflineRecoversWithoutDiscardingTheOriginalIntentOrFakingFeedback() async {
        let (app, provider, _, agent, _, memory) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan(songs)]
        await provider.setOnline(false)
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.bridgeRecovery, .mix)
        XCTAssertTrue(agent.planReasons.isEmpty)
        app.send(.loveCurrentTrack)
        XCTAssertEqual(app.lovePulseCount, 0)
        XCTAssertTrue(memory.snapshot(recentFromProvider: [], likedFromProvider: []).recentlyLoved.isEmpty)
        await provider.setOnline(true)
        app.send(.retryBridge)
        await app.waitForCurrentAction()
        XCTAssertEqual(agent.planReasons, ["autonomous"])
        XCTAssertEqual(app.currentTrack, songs[0])
        XCTAssertNil(app.bridgeRecovery)
        app.send(.loveCurrentTrack)
        XCTAssertTrue(app.isCurrentTrackLoved)
        XCTAssertEqual(app.lovePulseCount, 1)
    }

    func testQueueRequestLeavesPausedSongIntactAcrossOutageAndRetry() async {
        let (app, provider, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan([songs[0], songs[1]])]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        let request = "queue Three by Band three next"
        await app.catalog.ingest([songs[2]])
        await provider.setOnline(false)
        app.send(.submitSteering(request))
        await app.waitForCurrentAction()
        XCTAssertEqual(app.bridgeRecovery, .request(request))
        XCTAssertEqual(app.state, .paused)
        XCTAssertEqual(app.upcomingQueue, [songs[1]])
        await provider.setOnline(true)
        app.send(.retryBridge)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .paused)
        XCTAssertEqual(app.upcomingQueue, [songs[2], songs[1]])
        XCTAssertEqual(app.currentTrack, songs[0])
        XCTAssertNil(app.bridgeRecovery)
    }

    func testFailedLibraryFetchIsRetriedButAnEmptyLibraryIsCached() async {
        let (app, provider, _, _, _, _) = makeSuite(talksBetweenSongs: false)
        await provider.failNextLibraryRead()
        for expectedReads in [1, 2, 2] {
            app.send(.submitSteering("surprise me"))
            await app.waitForCurrentAction()
            let reads = await provider.libraryReads
            XCTAssertEqual(reads, expectedReads)
        }
    }

    func testStreamOutageKeepsQueueAndRestartsSamePlayWithoutAnotherExposure() async {
        let (app, provider, _, agent, _, memory) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan(songs)]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        app.send(.seek(31))
        let dates = memory.snapshot(recentFromProvider: [], likedFromProvider: []).recentPlayedTrackDates
        await provider.setOnline(false)
        app.audioDirector.onStreamTrackFailed?(songs[0].id)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .paused)
        XCTAssertEqual(app.bridgeRecovery, .resume)
        XCTAssertEqual(app.currentTrack, songs[0])
        XCTAssertEqual(app.upcomingQueue, Array(songs.dropFirst()))
        // The dead player loses its position while Mai is in the background.
        app.send(.scenePhaseChanged(.background))
        try? await provider.seek(to: 0)
        app.send(.scenePhaseChanged(.active))
        await Task.yield()
        XCTAssertEqual(app.elapsedSeconds, 31)
        app.send(.retryBridge)
        await app.waitForCurrentAction()
        let offlineSets = await provider.playedSets
        XCTAssertEqual(offlineSets, [songs])
        XCTAssertEqual(app.state, .paused)
        await provider.setOnline(true)
        app.send(.retryBridge)
        await app.waitForCurrentAction()
        let plays = await provider.playedSets
        let position = await provider.lastSeekSeconds
        XCTAssertEqual(plays, [songs, songs])
        XCTAssertEqual(position, 31)
        XCTAssertEqual(app.currentTrack, songs[0])
        XCTAssertEqual(app.state, .playing)
        XCTAssertNil(app.bridgeRecovery)
        let taste = memory.snapshot(recentFromProvider: [], likedFromProvider: [])
        XCTAssertEqual(taste.recentPlayedTrackDates, dates)
        XCTAssertTrue(taste.recentlySkipped.isEmpty)
    }

    func testTransportOrNewRequestCanInterruptAnOfflineRetry() async {
        let choices: [(MaiOrchestrator.Action, MaiOrchestrator.BridgeRecovery)] = [
            (.next, .next), (.playQueued(songs[2]), .queued(songs[2])),
            (.submitSteering("surprise me"), .request("surprise me"))
        ]
        for (choice, retry) in choices {
            let (app, provider, _, agent, _, memory) = makeSuite()
            agent.nextPlans = [DJPlan(tracks: songs, spokenIntro: "First song.", mood: .serene, updatedDirection: nil)]
            app.send(.togglePlayPause)
            await app.waitForCurrentAction()
            await provider.setOnline(false)
            app.audioDirector.onStreamTrackFailed?(songs[0].id)
            await app.waitForCurrentAction()
            XCTAssertEqual(app.bridgeRecovery, .resume)
            let held = PendingCall()
            await provider.setOnline(false, hold: held)
            app.send(.retryBridge)
            await held.waitForStart()
            app.send(choice)
            held.release()
            await app.waitForCurrentAction()
            XCTAssertEqual(app.bridgeRecovery, retry)
            XCTAssertEqual(app.state, .paused)
            XCTAssertEqual(app.currentTrack, songs[0])
            XCTAssertTrue(memory.snapshot(recentFromProvider: [], likedFromProvider: []).recentlySkipped.isEmpty)
        }
    }

    func testPreviousRebuildsFailedStreamFromZeroWithoutTrainingASecondPlay() async {
        let (app, provider, _, agent, _, memory) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan(songs)]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        let dates = memory.snapshot(recentFromProvider: [], likedFromProvider: []).recentPlayedTrackDates
        app.send(.seek(31))
        await provider.setOnline(false)
        app.audioDirector.onStreamTrackFailed?(songs[0].id)
        await app.waitForCurrentAction()
        app.send(.previous)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.bridgeRecovery, .previous)
        await provider.setOnline(true)
        app.send(.retryBridge)
        await app.waitForCurrentAction()
        let plays = await provider.playedSets
        XCTAssertEqual(plays, [songs, songs])
        XCTAssertEqual(app.state, .playing)
        XCTAssertEqual(app.elapsedSeconds, 0)
        XCTAssertNil(app.bridgeRecovery)
        XCTAssertEqual(memory.snapshot(recentFromProvider: [], likedFromProvider: []).recentPlayedTrackDates, dates)
    }

    func testPreviousDuringSongRequestRestoresBufferedPlayback() async {
        let (app, provider, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan(songs)]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        let held = PendingCall()
        await provider.setOnline(true, hold: held)
        app.send(.submitSteering("surprise me"))
        await held.waitForStart()
        app.send(.previous)
        held.release()
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .playing)
        XCTAssertEqual(app.currentTrack, songs[0])
        XCTAssertEqual(app.elapsedSeconds, 0)
    }

    func testSongChangeKeepsComposerUntilInterruptionPausesPlayback() async {
        let (app, provider, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan(songs)]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        app.send(.toggleKeyboardSteer)
        await app.waitForCurrentAction()
        app.audioDirector.onStreamItemAutoAdvanced?(songs[0].id, songs[1].id)
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while app.currentTrack == songs[0] && ContinuousClock.now < deadline { await Task.yield() }
        XCTAssertEqual(app.currentTrack, songs[1])
        XCTAssertEqual(app.state, .listening)
        XCTAssertTrue(app.isListeningKeyboardMode)
        app.audioDirector.onRemotePause?()
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .paused)
        XCTAssertFalse(app.isListeningKeyboardMode)
        let pauses = await provider.pauseCount
        XCTAssertEqual(pauses, 1)
    }

    func testEmptyPlayerQueueLoadsNextSongWithoutClosingDraft() async {
        let (app, provider, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan(songs)]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        app.send(.toggleKeyboardSteer)
        await app.waitForCurrentAction()
        app.requestDraft = "play glass by echo"
        app.audioDirector.onStreamQueueExhausted?(songs[0].id)
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while app.currentTrack == songs[0] && ContinuousClock.now < deadline { await Task.yield() }
        let played = await provider.playedSets
        XCTAssertEqual(played.last, Array(songs.dropFirst()))
        XCTAssertEqual(app.state, .listening)
        XCTAssertEqual(app.requestDraft, "play glass by echo")
        XCTAssertTrue(app.isListeningKeyboardMode)
        app.send(.cancelVoiceSteer)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .playing)
        XCTAssertEqual(app.currentTrack, songs[1])
        XCTAssertFalse(app.audioDirector.isDucking)
    }

    func testEndOfSongCannotDisplaceAnOfflineRequest() async {
        let (app, provider, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan(songs)]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        let held = PendingCall()
        await provider.setOnline(false, hold: held)
        app.send(.submitSteering("surprise me"))
        await held.waitForStart()
        app.audioDirector.onStreamQueueExhausted?(songs[0].id)
        held.release()
        await app.waitForCurrentAction()
        XCTAssertEqual(app.bridgeRecovery, .request("surprise me"))
        XCTAssertEqual(app.state, .paused)
        await provider.setOnline(true)
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.currentTrack, songs[1])
        XCTAssertEqual(app.state, .playing)
    }

    func testOfflineTransportPreservesTheSetAndRetriesTheLatestChoice() async {
        let (app, provider, _, agent, _, memory) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan(songs)]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        app.send(.playQueued(songs[1]))
        await app.waitForCurrentAction()
        await provider.setOnline(false)
        app.audioDirector.onStreamTrackFailed?(songs[1].id)
        await app.waitForCurrentAction()
        let dates = memory.snapshot(recentFromProvider: [], likedFromProvider: []).recentPlayedTrackDates
        let choices: [(MaiOrchestrator.Action, MaiOrchestrator.BridgeRecovery)] = [
            (.previous, .previous), (.next, .next), (.playQueued(songs[3]), .queued(songs[3]))
        ]
        for (action, retry) in choices {
            app.send(action)
            await app.waitForCurrentAction()
            XCTAssertEqual(app.currentTrack, songs[1])
            XCTAssertEqual(app.state, .paused)
            XCTAssertEqual(app.bridgeRecovery, retry)
            XCTAssertEqual(app.upcomingQueue, Array(songs.dropFirst(2)))
            XCTAssertEqual(memory.snapshot(recentFromProvider: [], likedFromProvider: []).recentPlayedTrackDates, dates)
        }
        await provider.setOnline(true)
        app.send(.retryBridge)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .playing)
        XCTAssertEqual(app.currentTrack, songs[3])
        XCTAssertNil(app.bridgeRecovery)
        let plays = await provider.playedSets
        XCTAssertEqual(plays, [songs, Array(songs.dropFirst()), [songs[3]]])
    }

    func testUnavailableQueueJumpLeavesBufferedPlaybackAloneAndHonorsRemoval() async {
        let (app, provider, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan(songs)]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        await provider.setOnline(false)
        app.send(.playQueued(songs[2]))
        await app.waitForCurrentAction()
        XCTAssertEqual(app.bridgeRecovery, .queued(songs[2]))
        XCTAssertEqual(app.state, .playing)
        XCTAssertEqual(app.upcomingQueue, Array(songs.dropFirst()))
        app.send(.removeQueued(songs[2]))
        XCTAssertNil(app.bridgeRecovery)
        await provider.setOnline(true)
        app.send(.retryBridge)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.currentTrack, songs[0])
        XCTAssertEqual(app.upcomingQueue, [songs[1], songs[3]])
    }

    func testOldStreamFailureCannotPauseANewlyAdvancedSong() async {
        let (app, provider, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan(songs)]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        let pending = PendingCall()
        await provider.setOnline(false, hold: pending)
        app.audioDirector.onStreamTrackFailed?(songs[0].id)
        await pending.waitForStart()
        app.audioDirector.onStreamItemAutoAdvanced?(songs[0].id, songs[1].id)
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while app.currentTrack == songs[0] && ContinuousClock.now < deadline { await Task.yield() }
        pending.release()
        await app.waitForCurrentAction()
        XCTAssertEqual(app.currentTrack, songs[1])
        XCTAssertEqual(app.state, .playing)
        XCTAssertNil(app.bridgeRecovery)
        let pauses = await provider.pauseCount
        XCTAssertEqual(pauses, 0)
    }

    func testRecentHeartIsVisibleOnReplayWithoutDuplicatingTheLove() async throws {
        let (app, provider, _, agent, _, memory) = makeSuite(talksBetweenSongs: false)
        let date = Date().addingTimeInterval(-3600)
        memory.recordSignal(track: songs[0], kind: .loved, at: date)
        memory.markHeartSent(songs[0], isLoved: true)
        XCTAssertFalse(memory.recentlyLoved(songs[0], now: date.addingTimeInterval(14 * 86400)))
        agent.nextPlans = [plan(songs)]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        XCTAssertTrue(app.isCurrentTrackLoved)
        app.send(.loveCurrentTrack)
        let likes = await provider.likedTrackIDs
        let model = await memory.fittedModel()
        XCTAssertTrue(likes.isEmpty)
        XCTAssertEqual(model.updateCount, 1)
        try await app.resetTasteMemory()
        XCTAssertFalse(memory.recentlyLoved(songs[0]))
    }

    func testNewSongSupersedesAnOfflineMixProbe() async {
        let (app, provider, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        let pending = PendingCall()
        await provider.setOnline(false, hold: pending)
        app.send(.togglePlayPause)
        let winner = Task { @MainActor in
            await pending.waitForStart()
            await provider.setOnline(true, results: [songs[1]])
            app.send(.submitSteering("Play Two by Band two"))
            await app.waitForCurrentAction()
            pending.release()
        }
        await app.waitForCurrentAction()
        await winner.value
        XCTAssertEqual(app.state, .playing)
        XCTAssertEqual(app.currentTrack, songs[1])
        XCTAssertTrue(agent.planReasons.isEmpty)
        XCTAssertNil(app.bridgeRecovery)
    }

    func testCancelledFirstMixCannotPublishAnOldConnectionResult() async {
        for online in [false, true] {
            let (app, provider, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
            agent.nextPlans = [plan(songs)]
            let pending = PendingCall()
            await provider.setOnline(online, hold: pending)
            app.send(.togglePlayPause)
            let cancel = Task { @MainActor in
                await pending.waitForStart()
                app.send(.cancelFirstPlay)
                pending.release()
            }
            await app.waitForCurrentAction()
            await cancel.value
            XCTAssertEqual(app.state, .idle)
            XCTAssertNil(app.currentTrack)
            XCTAssertNil(app.bridgeRecovery)
            XCTAssertTrue(agent.planReasons.isEmpty)
        }
    }

    func testProposedBridgeOnlyChangesServerOnConfirmationAndCannotInheritSecrets() async throws {
        let (app, provider, _, _, _, _) = makeSuite(talksBetweenSongs: false)
        app.settings.ytmBridgeURL = "https://first.example"
        app.settings.ytmBridgeToken = "synthetic-token"
        app.settings.ytmBridgeURL = "https://first.example/"
        XCTAssertEqual(app.settings.ytmBridgeToken, "synthetic-token")
        await provider.setOnline(false)
        app.send(.submitSteering("surprise me"))
        await app.waitForCurrentAction()
        let proposal = try XCTUnwrap(BridgeLink(URL(string: "mai://configure?url=https://second.example")!))
        XCTAssertEqual(app.settings.ytmBridgeURL, "https://first.example/")
        XCTAssertEqual(app.settings.ytmBridgeToken, "synthetic-token")
        XCTAssertNotNil(app.bridgeRecovery)
        app.connectBridge(proposal)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.settings.ytmBridgeURL, "https://second.example")
        XCTAssertTrue(app.settings.ytmBridgeToken.isEmpty)
        XCTAssertNil(app.bridgeRecovery)

        app.connectBridge(try XCTUnwrap(BridgeLink(URL(string: "mai://configure?url=https://third.example&token=new")!)))
        XCTAssertEqual(app.settings.ytmBridgeToken, "new")
        app.settings.ytmBridgeURL = "https://third.example:8443"
        XCTAssertTrue(app.settings.ytmBridgeToken.isEmpty)
        app.settings.ytmBridgeToken = "another"
        app.settings.ytmBridgeURL = "http://third.example:8443"
        XCTAssertTrue(app.settings.ytmBridgeToken.isEmpty)
        app.settings.ytmBridgeURL = "https://proxy.example/one"
        app.settings.ytmBridgeToken = "first-user"
        app.settings.ytmBridgeURL = "https://proxy.example/one/"
        XCTAssertEqual(app.settings.ytmBridgeToken, "first-user")
        app.connectBridge(try XCTUnwrap(BridgeLink(URL(string: "mai://configure?url=https://proxy.example/two")!)))
        XCTAssertTrue(app.settings.ytmBridgeToken.isEmpty)
        for query in ["token=only", "url=https://user@other.example", "url=ftp://example.org",
                      "url=https://a.example&url=https://b.example", "url=https://a.example%3Fkey%3Dvalue"] {
            XCTAssertNil(BridgeLink(URL(string: "mai://configure?\(query)")!))
        }
    }

    func testRemotePlayCanSupersedeRetryAndKeyboardSteering() async {
        let (app, provider, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan(songs)]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        await provider.setOnline(false)
        app.audioDirector.onStreamTrackFailed?(songs[0].id)
        await app.waitForCurrentAction()
        let held = PendingCall()
        await provider.setOnline(false, hold: held)
        app.send(.retryBridge)
        await held.waitForStart()
        app.audioDirector.onRemotePlay?()
        held.release()
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .paused)
        XCTAssertEqual(app.bridgeRecovery, .resume)
        app.send(.toggleKeyboardSteer)
        await app.waitForCurrentAction()
        await provider.setOnline(true)
        app.audioDirector.onRemotePlay?()
        await app.waitForCurrentAction()
        XCTAssertFalse(app.isListeningKeyboardMode)
        XCTAssertFalse(app.audioDirector.isDucking)
        XCTAssertEqual(app.state, .playing)
    }

    func testInterruptedStreamDuringTypingRestartsOnlyWhenRequested() async {
        let (app, provider, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan(songs)]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        app.send(.toggleKeyboardSteer)
        await app.waitForCurrentAction()
        app.audioDirector.onStreamTrackFailed?(songs[0].id)
        XCTAssertEqual(app.state, .listening)
        app.send(.cancelVoiceSteer)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .paused)
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        let plays = await provider.playedSets
        XCTAssertEqual(plays, [songs, songs])
        XCTAssertEqual(app.state, .playing)
    }

    func testDismissResetAndProviderSwitchForgetOfflineRequest() async throws {
        for reason in 0..<3 {
            let (app, provider, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
            await provider.setOnline(false)
            app.send(.submitSteering("surprise me"))
            await app.waitForCurrentAction()
            XCTAssertEqual(app.bridgeRecovery, .request("surprise me"))
            if reason != 0 { app.requestDraft = "my unsent edit" }
            switch reason {
            case 0: app.send(.dismissBridge)
            case 1: try await app.resetTasteMemory()
            default: app.send(.switchProvider(.spotify))
            }
            await app.waitForCurrentAction()
            app.send(.retryBridge)
            await app.waitForCurrentAction()
            XCTAssertNil(app.bridgeRecovery)
            XCTAssertTrue(app.requestDraft.isEmpty)
            XCTAssertTrue(agent.planReasons.isEmpty)
            XCTAssertEqual(app.state, .idle)
        }
    }

    func testLateNextFailureCannotInterruptNewerTransport() async {
        for jump in [false, true] {
            let (app, provider, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
            agent.nextPlans = [plan(songs)]
            app.send(.togglePlayPause)
            await app.waitForCurrentAction()
            let pending = PendingCall()
            await provider.holdNextPlay(pending)
            app.send(.next)
            let winner = Task { @MainActor in
                await pending.waitForStart()
                XCTAssertEqual(app.upcomingQueue.first?.id, "two")
                app.send(jump ? .playQueued(songs[2]) : .next)
                await app.waitForCurrentAction()
                await app.waitForTailReplan()
                pending.release()
            }
            await app.waitForCurrentAction() // joins the superseded action, including its catch
            await winner.value
            XCTAssertEqual(app.currentTrack?.id, jump ? "three" : "two")
            XCTAssertEqual(app.upcomingQueue.map(\.id), jump ? ["four"] : ["three", "four"])
            XCTAssertEqual(app.state, .playing)
            XCTAssertNil(app.lastError)
            XCTAssertEqual(app.attentionPulseCount, 0)
            XCTAssertEqual(agent.planReasons, jump ? ["autonomous"] : ["autonomous", "earlySkip"])
        }
    }

    func testResetWhileNextIsWaitingDiscardsTheOldPlan() async throws {
        let (app, provider, _, agent, _, memory) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan([songs[0]]), plan([songs[1]])]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        let pending = PendingCall()
        agent.holdNextPlan(pending)
        app.send(.next)
        let reset = Task { @MainActor in
            defer { pending.release() }
            await pending.waitForStart()
            try await app.resetTasteMemory()
        }
        await app.waitForCurrentAction()
        try await reset.value
        let stops = await provider.stopCount
        let sets = await provider.playedSets
        XCTAssertEqual(stops, 1)
        XCTAssertEqual(sets, [[songs[0]]])
        XCTAssertEqual(app.state, .idle)
        XCTAssertNil(app.currentTrack)
        XCTAssertNil(app.lastError)
        XCTAssertTrue(memory.snapshot(recentFromProvider: [], likedFromProvider: []).recentPlayedTrackDates.isEmpty)
    }

    func testCancelledSkipPlanCannotAdvanceNewQueue() async {
        let (app, _, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan([songs[0]])]
        agent.steeringResponse = .play(plan([songs[2], songs[3]]))
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        let pending = PendingCall()
        agent.holdNextPlan(pending)
        app.send(.next)
        let winner = Task { @MainActor in
            await pending.waitForStart()
            app.send(.submitSteering("something for a train window"))
            await app.waitForCurrentAction()
            pending.release()
        }
        await app.waitForCurrentAction()
        await winner.value
        XCTAssertEqual(app.currentTrack?.id, "three")
        XCTAssertEqual(app.upcomingQueue.map(\.id), ["four"])
        XCTAssertEqual(app.state, .playing)
        XCTAssertNil(app.lastError)
        XCTAssertEqual(app.attentionPulseCount, 0)
    }

    func testAutoAdvanceAndLateLyricsBelongToTheirOwnTrack() async {
        let held = PendingCall()
        let lyrics = DelayedLyrics(first: held)
        let (app, _, _, agent, _, _) = makeSuite(talksBetweenSongs: false, lyricsService: lyrics)
        agent.nextPlans = [plan(songs)]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        await held.waitForStart()
        let switchTrack = Task { @MainActor in
            app.audioDirector.onStreamItemAutoAdvanced?("stale", "three")
            app.audioDirector.onStreamItemAutoAdvanced?("one", "two")
            app.audioDirector.onStreamItemAutoAdvanced?("one", "two")
            app.audioDirector.onStreamItemAutoAdvanced?("one", "three")
            let deadline = ContinuousClock.now.advanced(by: .seconds(2))
            while app.currentTrack?.id == "one" && ContinuousClock.now < deadline { await Task.yield() }
            held.release()
            await app.waitForLyrics()
        }
        await app.waitForLyrics()
        await switchTrack.value
        XCTAssertEqual(app.currentTrack?.id, "two")
        XCTAssertEqual(app.currentLyrics?.plainLines, ["two"])
        XCTAssertFalse(app.isLoadingLyrics)
        let requests = await lyrics.requests
        XCTAssertEqual(requests, ["one", "two"])
    }

    func testProviderSwitchClearsPendingLyrics() async {
        let held = PendingCall()
        let (app, _, _, agent, _, _) = makeSuite(talksBetweenSongs: false, lyricsService: DelayedLyrics(first: held))
        agent.nextPlans = [plan(songs)]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        await held.waitForStart()
        app.send(.switchProvider(.spotify))
        await app.waitForCurrentAction()
        held.release()
        await app.waitForLyrics()
        XCTAssertNil(app.currentLyrics)
        XCTAssertFalse(app.isLoadingLyrics)
    }

    func testPlayImmediatelyAfterSwitchStopsOldProviderAndStartsNewSet() async {
        let (app, old, new, agent, _, _) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan([songs[0], songs[1]]), plan([songs[2], songs[3]])]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        app.play(from: .spotify)
        await app.waitForCurrentAction()
        let stops = await old.stopCount
        let played = await new.playedSets
        XCTAssertEqual(stops, 1)
        XCTAssertEqual(played.first?.first?.id, "three")
        XCTAssertEqual(app.state, .playing)
        XCTAssertEqual(app.currentTrack?.id, "three")
        XCTAssertEqual(app.upcomingQueue.map(\.id), ["four"])
    }

    func testDuplicateEndNotificationOnlyPlansOneSet() async {
        let (app, _, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan([songs[0]]), plan([songs[1]]), plan([songs[2]])]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        let pending = PendingCall()
        agent.holdNextPlan(pending)
        app.audioDirector.onStreamQueueExhausted?("one")
        await pending.waitForStart()
        app.audioDirector.onStreamQueueExhausted?("one")
        pending.release()
        await app.waitForCurrentAction()
        XCTAssertEqual(app.currentTrack?.id, "two")
        XCTAssertEqual(agent.planReasons, ["autonomous", "autonomous"])
    }

    func testUnavailableSongIsSkippedOnceAndPreviousReturnsToLastPlayableTrack() async {
        let (app, _, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan(songs)]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        app.send(.next)
        await app.waitForCurrentAction()
        app.audioDirector.onStreamTrackFailed?("two")
        await app.waitForCurrentAction()
        app.audioDirector.onStreamTrackFailed?("two")
        await app.waitForCurrentAction()
        XCTAssertEqual(app.lastError, "Skipped an unavailable song.")
        XCTAssertEqual(app.attentionPulseCount, 1)
        XCTAssertEqual(app.currentTrack?.id, "three")
        XCTAssertEqual(app.upcomingQueue.map(\.id), ["four"])
        app.send(.previous)
        await app.waitForCurrentAction()
        XCTAssertEqual(app.currentTrack?.id, "one")
    }

    func testStreamFailureHonorsPauseAndStopsWhenThereIsNoAlternative() async {
        let (app, _, _, agent, _, _) = makeSuite(talksBetweenSongs: false)
        agent.nextPlans = [plan([songs[0]])]
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        app.audioDirector.onStreamTrackFailed?("one")
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .paused)
        XCTAssertNil(app.lastError)
        app.send(.togglePlayPause)
        await app.waitForCurrentAction()
        app.audioDirector.onStreamTrackFailed?("one")
        await app.waitForCurrentAction()
        XCTAssertEqual(app.state, .idle)
        XCTAssertNil(app.currentTrack)
        XCTAssertNil(app.currentLyrics)
        XCTAssertNotNil(app.lastError)
        XCTAssertEqual(agent.planReasons, ["autonomous"])
    }
}
