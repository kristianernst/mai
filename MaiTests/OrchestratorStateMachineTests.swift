import Foundation
import XCTest
@testable import Mai

// MARK: - Deterministic Mocks for Orchestrator State Machine Tests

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

    var isConnected: Bool { true }

    func setRelated(_ tracks: [Track]) {
        relatedToReturn = tracks
    }

    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) {
        ([], [])
    }

    func searchTracks(query: String, limit: Int) async throws -> [Track] {
        []
    }

    func fetchRelated(to track: Track, limit: Int) async throws -> [Track] {
        Array(relatedToReturn.prefix(limit))
    }

    func playSet(tracks: [Track]) async throws {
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

    func like(track: Track) async throws {
        likedTrackIDs.append(track.id)
    }

    func currentPlayback() async throws -> PlaybackSnapshot {
        snapshotToReturn
    }
}

private final class MockAgentEngine: AgentEngine, @unchecked Sendable {
    private let lock = NSLock()
    var nextPlans: [DJPlan] = []
    var steeringResponse: DJResponseKind?
    private(set) var planReasons: [String] = []

    func planNextSet(reason: SetPlanReason, context: DJContext, tools: DJTools) async throws -> DJPlan {
        lock.withLock {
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

    func speak(_ text: String, onAmplitude: @escaping @Sendable (Float) -> Void) async throws {
        lock.withLock { spokenLines.append(text) }
        onAmplitude(0)
    }

    func stopSpeaking() async {}
}

// MARK: - Tests

@MainActor
final class OrchestratorStateMachineTests: XCTestCase {
    private func makeSuite(
        providerKind: MusicProviderKind = .youtubeMusic,
        talksBetweenSongs: Bool = true
    ) -> (MaiOrchestrator, MockMusicProvider, MockMusicProvider, MockAgentEngine, SilentMockVoice, TasteMemoryStore) {
        let suiteName = "mai.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let settings = AppSettings(defaults: defaults, useKeychain: false)
        settings.musicProvider = providerKind
        settings.talksBetweenSongs = talksBetweenSongs

        let memory = TasteMemoryStore(inMemory: true)
        let auth = SpotifyAuthManager(session: MockURLProtocol.makeSession(), secrets: InMemorySecretStore())
        let audio = AudioDirector()
        let lyrics = LyricsService(session: MockURLProtocol.makeSession())
        let ytm = MockMusicProvider()
        let spotify = MockMusicProvider()
        let agent = MockAgentEngine()
        let voice = SilentMockVoice()

        let orchestrator = MaiOrchestrator(
            settings: settings,
            memory: memory,
            spotifyAuth: auth,
            audioDirector: audio,
            lyricsService: lyrics,
            spotifyProvider: spotify,
            ytmProvider: ytm,
            ytmBridgeProvider: nil,
            ambientProvider: ytm,
            onDeviceAgent: agent,
            cloudAgent: agent,
            heuristicAgent: agent,
            forceAgentOverride: agent,
            systemVoice: voice,
            cloudVoice: voice
        )
        return (orchestrator, ytm, spotify, agent, voice, memory)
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
        XCTAssertEqual(voice.spokenLines, ["Easing in."])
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
        XCTAssertTrue(voice.spokenLines.contains("Lining up more in this lane."))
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
}
