import Foundation
import Observation
import SwiftUI
import UIKit

/// Single-authority autonomous DJ orchestrator for Mai.
/// Coordinates playback, background/lock-screen continuity, voice steering, synced lyrics,
/// taste memory, and serialized action execution through one `send(_:)` entry point.
@MainActor
@Observable
final class MaiOrchestrator {
    enum Action: Sendable {
        case togglePlayPause
        case next
        case previous
        case loveCurrentTrack
        case beginVoiceSteer
        case toggleKeyboardSteer
        case finishVoiceSteer
        case cancelVoiceSteer
        case submitSteering(String)
        case seek(Double)
        case playQueued(Track)
        case removeQueued(Track)
        case switchProvider(MusicProviderKind)
        case scenePhaseChanged(ScenePhase)
    }

    // Observable UI state
    private(set) var state: AgentState = .idle
    private(set) var vibe: VibePalette = .sereneSky
    private(set) var voiceAmplitude: Float = 0.0
    private(set) var lovePulseCount: Int = 0
    private(set) var attentionPulseCount: Int = 0
    private(set) var lastError: String?
    private(set) var isListeningKeyboardMode: Bool = false

    // Now Playing & Synced Lyrics state
    private(set) var currentTrack: Track?
    private(set) var upcomingQueue: [Track] = []
    private(set) var elapsedSeconds: Double = 0
    private(set) var durationSeconds: Double = 0
    private(set) var currentLyrics: TrackLyrics?
    private(set) var isLoadingLyrics: Bool = false
    private(set) var lovedTrackIDs: Set<String> = []
    private(set) var spotifyConnected: Bool = false

    var isCurrentTrackLoved: Bool {
        guard let id = currentTrack?.id else { return false }
        return lovedTrackIDs.contains(id)
    }

    let settings: AppSettings
    let memory: TasteMemoryStore
    let spotifyAuth: SpotifyAuthManager
    let audioDirector: AudioDirector
    let lyricsService: LyricsService
    let multimodalContext: MultimodalContextProvider

    // Internal session & concurrency state
    private var activeProviderKind: MusicProviderKind
    private var recentHistory: [Track] = []
    private var discoveryTrackIDs: Set<String> = []
    private var trackStartedAt: Date?
    private var activeDirection: String?
    private var tracksSinceLastSpoke: Int = 2
    private var preInterruptState: AgentState = .idle
    private var isSceneActive: Bool = true
    private var needsDeferredLyrics: Bool = false
    private var consecutiveRemotePausedPolls: Int = 0

    private var actionGeneration: UInt64 = 0
    private var activeActionTask: Task<Void, Never>?
    private var lyricsTask: Task<Void, Never>?
    private var monitorTask: Task<Void, Never>?
    private var refillTask: Task<Void, Never>?
    private var tailReplanTask: Task<Void, Never>?
    private var errorClearTask: Task<Void, Never>?
    private var isRefillingQueue = false
    private var lastFailedRefillAt: Date?
    private var maxElapsedForCurrentTrack: Double = 0

    private var pendingSetTransition: (firstTrackID: String, spokenIntro: String?, mood: MoodVibe, direction: String?)?
    private var lastNowPlayingSync: (trackID: String?, isPlaying: Bool, isAdvancing: Bool, elapsed: Double, duration: Double, syncedAt: Date)?
    private var cachedLibrary: (provider: MusicProviderKind, fetchedAt: Date, recent: [Track], liked: [Track])?

    // Providers & Engines
    private let spotifyProvider: any MusicProvider
    private let ytmProvider: any MusicProvider
    private let ytmBridgeProvider: YouTubeMusicProvider?
    #if DEBUG
    private let ambientProvider: any MusicProvider
    #endif

    private let onDeviceAgent: any AgentEngine
    private let cloudAgent: any AgentEngine
    private let heuristicAgent: any AgentEngine
    private let forceAgentOverride: (any AgentEngine)?

    private let speechInput = OnDeviceSpeechInput()
    private let systemVoice: any VoiceOutputEngine
    private let cloudVoice: any VoiceOutputEngine

    convenience init() {
        let settings = AppSettings()
        let memory = TasteMemoryStore()
        let spotifyAuth = SpotifyAuthManager()
        let audioDirector = AudioDirector()
        let lyricsService = LyricsService()
        let multimodalContext = MultimodalContextProvider()

        let spotifyProvider = SpotifyMusicProvider(
            auth: spotifyAuth,
            clientIDProvider: { await MainActor.run { settings.spotifyClientID } }
        )
        let ytmProvider = YouTubeMusicProvider(
            baseURLProvider: { await MainActor.run { settings.ytmBridgeURL } },
            tokenProvider: { await MainActor.run { settings.ytmBridgeToken } },
            audioDirector: audioDirector
        )
        #if DEBUG
        let ambientProvider = AmbientSynthProvider(audioDirector: audioDirector)
        #endif

        self.init(
            settings: settings,
            memory: memory,
            spotifyAuth: spotifyAuth,
            audioDirector: audioDirector,
            lyricsService: lyricsService,
            multimodalContext: multimodalContext,
            spotifyProvider: spotifyProvider,
            ytmProvider: ytmProvider,
            ytmBridgeProvider: ytmProvider,
            ambientProvider: {
                #if DEBUG
                return ambientProvider
                #else
                return nil
                #endif
            }(),
            onDeviceAgent: OnDeviceFoundationAgent(),
            cloudAgent: CloudAPIAgent(apiKeyProvider: { await MainActor.run { settings.cloudAPIKey } }),
            heuristicAgent: LocalHeuristicAgent(),
            forceAgentOverride: nil,
            systemVoice: OnDeviceSystemVoice(),
            cloudVoice: CloudOpenAIVoice(
                apiKeyProvider: { await MainActor.run { settings.cloudAPIKey } },
                audioDirector: audioDirector
            )
        )
    }

    init(
        settings: AppSettings,
        memory: TasteMemoryStore,
        spotifyAuth: SpotifyAuthManager,
        audioDirector: AudioDirector,
        lyricsService: LyricsService,
        multimodalContext: MultimodalContextProvider? = nil,
        spotifyProvider: any MusicProvider,
        ytmProvider: any MusicProvider,
        ytmBridgeProvider: YouTubeMusicProvider? = nil,
        ambientProvider: (any MusicProvider)? = nil,
        onDeviceAgent: any AgentEngine = OnDeviceFoundationAgent(),
        cloudAgent: any AgentEngine? = nil,
        heuristicAgent: any AgentEngine = LocalHeuristicAgent(),
        forceAgentOverride: (any AgentEngine)? = nil,
        systemVoice: any VoiceOutputEngine = OnDeviceSystemVoice(),
        cloudVoice: (any VoiceOutputEngine)? = nil
    ) {
        self.settings = settings
        self.memory = memory
        self.spotifyAuth = spotifyAuth
        self.audioDirector = audioDirector
        self.lyricsService = lyricsService
        self.multimodalContext = multimodalContext ?? MultimodalContextProvider()
        self.activeProviderKind = settings.musicProvider
        self.spotifyProvider = spotifyProvider
        self.ytmProvider = ytmProvider
        self.ytmBridgeProvider = ytmBridgeProvider
        #if DEBUG
        self.ambientProvider = ambientProvider ?? AmbientSynthProvider(audioDirector: audioDirector)
        #endif
        self.onDeviceAgent = onDeviceAgent
        self.cloudAgent = cloudAgent ?? CloudAPIAgent(apiKeyProvider: { await MainActor.run { settings.cloudAPIKey } })
        self.heuristicAgent = heuristicAgent
        self.forceAgentOverride = forceAgentOverride
        self.systemVoice = systemVoice
        self.cloudVoice = cloudVoice ?? CloudOpenAIVoice(
            apiKeyProvider: { await MainActor.run { settings.cloudAPIKey } },
            audioDirector: audioDirector
        )
        self.spotifyConnected = spotifyAuth.isConnected

        bindAudioDirectorCallbacks()
    }

    /// Awaits the currently executing serialized action (used for deterministic testing).
    func waitForCurrentAction() async {
        await activeActionTask?.value
    }

    func waitForTailReplan() async {
        await tailReplanTask?.value
    }

    // MARK: - Single Public Action Entry Point

    func send(_ action: Action) {
        switch action {
        case .togglePlayPause:
            runSerialized { gen in await self.togglePlayPause(gen: gen) }
        case .next:
            runSerialized { gen in await self.skipAndPivot(gen: gen) }
        case .previous:
            runSerialized { gen in await self.playPreviousOrRestart(gen: gen) }
        case .loveCurrentTrack:
            markCurrentTrackLoved()
        case .beginVoiceSteer:
            runSerialized { gen in await self.beginVoiceSteer(gen: gen) }
        case .toggleKeyboardSteer:
            runSerialized { _ in await self.toggleKeyboardSteerMode() }
        case .finishVoiceSteer:
            runSerialized { gen in await self.finishVoiceSteer(gen: gen) }
        case .cancelVoiceSteer:
            runSerialized { _ in await self.cancelVoiceSteer() }
        case .submitSteering(let text):
            runSerialized { gen in await self.submitSteeringUtterance(text, gen: gen) }
        case .seek(let seconds):
            performSeek(to: seconds)
        case .playQueued(let track):
            runSerialized { gen in await self.playQueuedTrack(track, gen: gen) }
        case .removeQueued(let track):
            removeQueuedTrack(track)
        case .switchProvider(let newKind):
            performProviderSwitch(to: newKind)
        case .scenePhaseChanged(let phase):
            handleScenePhaseChange(phase)
        }
    }

    // MARK: - Settings Helpers

    func connectSpotify() async throws {
        try await spotifyAuth.authorize(clientID: settings.spotifyClientID)
        spotifyConnected = spotifyAuth.isConnected
        send(.switchProvider(.spotify))
    }

    func disconnectSpotify() {
        spotifyAuth.disconnect()
        spotifyConnected = false
        if settings.musicProvider == .spotify {
            send(.switchProvider(MusicProviderKind.defaultForBuild))
        }
    }

    func testYouTubeMusicBridge() async -> Bool {
        await ytmProvider.isConnected
    }

    func resetTasteMemory() {
        memory.resetAll()
        lovedTrackIDs.removeAll()
        discoveryTrackIDs.removeAll()
        activeDirection = nil
        cachedLibrary = nil
    }

    // MARK: - AudioDirector Callback Wiring

    private func bindAudioDirectorCallbacks() {
        audioDirector.shouldResumeAfterInterruption = { [weak self] in
            guard let self else { return false }
            return self.state == .playing || self.state == .speaking || self.state == .thinking
        }

        audioDirector.onStreamItemAutoAdvanced = { [weak self] finishedID, nowPlayingID in
            guard let self else { return }
            Task { @MainActor in
                await self.handleStreamAutoAdvance(finishedID: finishedID, nextID: nowPlayingID)
            }
        }

        audioDirector.onStreamQueueExhausted = { [weak self] finishedID in
            guard let self else { return }
            self.runSerialized { gen in
                if let prev = self.currentTrack, prev.id == finishedID {
                    self.memory.recordSignal(
                        track: prev,
                        kind: .completed,
                        wasDiscovery: self.discoveryTrackIDs.contains(prev.id)
                    )
                }
                // Join any in-flight proactive refill before starting a brand-new set from scratch
                if let pendingRefill = self.refillTask {
                    await pendingRefill.value
                    guard self.isCurrent(gen) else { return }
                    if !self.upcomingQueue.isEmpty {
                        await self.advanceAutonomously(manualSkip: false, gen: gen)
                        return
                    }
                }
                await self.startAutonomousFlow(gen: gen)
            }
        }

        audioDirector.onStreamTrackFailed = { [weak self] message in
            guard let self else { return }
            self.surfaceError(message)
            self.runSerialized { gen in await self.advanceAutonomously(manualSkip: true, gen: gen) }
        }

        audioDirector.onPlaybackRateOrStallChanged = { [weak self] in
            self?.syncNowPlayingCenter(force: true)
        }

        audioDirector.onArtworkImageLoaded = { [weak self] trackID, image in
            guard let self, self.currentTrack?.id == trackID else { return }
            if let extracted = ArtworkPaletteExtractor.extractPalette(from: image) {
                self.vibe = extracted
            }
        }

        audioDirector.onRemoteTogglePlayPause = { [weak self] in
            self?.send(.togglePlayPause)
        }
        audioDirector.onRemotePlay = { [weak self] in
            self?.runSerialized { gen in await self?.explicitPlay(gen: gen) }
        }
        audioDirector.onRemotePause = { [weak self] in
            self?.runSerialized { _ in await self?.explicitPause() }
        }
        audioDirector.onRemoteNext = { [weak self] in
            self?.send(.next)
        }
        audioDirector.onRemotePrevious = { [weak self] in
            self?.send(.previous)
        }
        audioDirector.onRemoteSeek = { [weak self] seconds in
            self?.send(.seek(seconds))
        }
    }

    // MARK: - Scene Phase & Background Lifecycle

    private func handleScenePhaseChange(_ phase: ScenePhase) {
        let active = (phase == .active)
        guard active != isSceneActive else { return }
        isSceneActive = active
        audioDirector.setAppActive(active)

        if !active {
            // Leaving foreground or locking screen
            if state == .listening {
                if isListeningKeyboardMode {
                    send(.cancelVoiceSteer)
                } else {
                    send(.finishVoiceSteer)
                }
            }
            syncExternalKeepAlive()
        } else {
            // Returned to foreground
            if needsDeferredLyrics, let track = currentTrack {
                needsDeferredLyrics = false
                loadLyrics(for: track)
            }
            Task { @MainActor [weak self] in
                await self?.reconcileOnForeground()
            }
        }
    }

    private func reconcileOnForeground() async {
        guard activeProviderKind == .spotify || currentTrack != nil else { return }
        guard let snap = try? await activeProvider.currentPlayback() else { return }

        if snap.durationSeconds > 0 { durationSeconds = snap.durationSeconds }
        elapsedSeconds = snap.elapsedSeconds

        if activeProviderKind == .spotify {
            if let remote = snap.currentTrack, remote.id != currentTrack?.id {
                upcomingQueue.removeAll { $0.id == remote.id }
                setActiveTrack(remote)
                elapsedSeconds = snap.elapsedSeconds
            }
            if snap.isPlaying && state != .listening && state != .thinking && state != .speaking {
                state = .playing
                consecutiveRemotePausedPolls = 0
                syncExternalKeepAlive()
                startPlaybackMonitor()
            } else if !snap.isPlaying && state == .playing {
                state = .paused
                syncExternalKeepAlive()
            }
            syncNowPlayingCenter(force: true)
        }
    }

    // MARK: - Core Transport Handlers

    private func togglePlayPause(gen: UInt64) async {
        haptic(.medium)
        switch state {
        case .idle:
            await startAutonomousFlow(gen: gen)
        case .playing:
            await explicitPause()
        case .paused:
            await explicitPlay(gen: gen)
        case .speaking:
            await stopAllVoiceOutput()
            audioDirector.setDucking(false, forExternalApp: activeProviderKind == .spotify)
            state = currentTrack == nil ? .idle : .playing
            syncExternalKeepAlive()
            syncNowPlayingCenter(force: true)
        case .listening:
            await finishVoiceSteer(gen: gen)
        case .thinking:
            await explicitPause()
        }
    }

    private func explicitPlay(gen: UInt64) async {
        switch state {
        case .idle:
            await startAutonomousFlow(gen: gen)
        case .paused:
            do {
                if activeProviderKind == .spotify {
                    audioDirector.setExternalKeepAlive(active: true)
                }
                try await activeProvider.resume()
                guard isCurrent(gen) else { return }
                state = .playing
                consecutiveRemotePausedPolls = 0
                startPlaybackMonitor()
                syncNowPlayingCenter(force: true)
            } catch {
                surfaceError(error.localizedDescription)
            }
        default:
            break
        }
    }

    private func explicitPause() async {
        guard state == .playing || state == .speaking || state == .thinking else { return }
        await stopAllVoiceOutput()
        try? await activeProvider.pause()
        multimodalContext.stopMonitoring()
        state = currentTrack == nil ? .idle : .paused
        voiceAmplitude = 0
        syncExternalKeepAlive()
        syncNowPlayingCenter(force: true)
    }

    private func skipAndPivot(gen: UInt64) async {
        haptic(.light)
        let skipped = currentTrack
        let listened = elapsedSeconds > 0.5
            ? elapsedSeconds
            : (trackStartedAt.map { Date().timeIntervalSince($0) } ?? 0)

        if let skipped, listened < 28 {
            memory.recordSignal(
                track: skipped,
                kind: .earlySkip,
                wasDiscovery: discoveryTrackIDs.contains(skipped.id)
            )

            // Instant 0ms skip if a next track is already queued; replan the pivoted tail in background
            if !upcomingQueue.isEmpty {
                await advanceAutonomously(manualSkip: true, gen: gen)
                guard isCurrent(gen) else { return }
                startBackgroundTailReplan(afterSkipping: skipped, gen: gen)
                return
            }

            state = .thinking
            do {
                let plan = try await curatePlan(reason: .earlySkip(skipped))
                guard isCurrent(gen) else { return }
                await applyPlan(plan, gen: gen)
                return
            } catch {
                surfaceError(error.localizedDescription)
            }
        }

        await advanceAutonomously(manualSkip: true, gen: gen)
    }

    private func startBackgroundTailReplan(afterSkipping skipped: Track, gen: UInt64) {
        tailReplanTask?.cancel()
        let expectedProvider = activeProviderKind
        tailReplanTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await BackgroundTaskGuard.run(named: "mai.dj.pivot") {
                guard let plan = try? await self.curatePlan(reason: .earlySkip(skipped)) else { return }
                guard self.activeProviderKind == expectedProvider, self.actionGeneration == gen else { return }
                let clean = self.sanitizeTracks(plan.tracks, allowTrackID: nil)
                guard !clean.isEmpty else { return }

                self.upcomingQueue = clean
                self.discoveryTrackIDs.formUnion(plan.discoveryTrackIDs)
                self.pruneDiscoveryIDs()
                if let dir = plan.updatedDirection { self.activeDirection = dir }
                if let first = clean.first {
                    self.pendingSetTransition = (first.id, plan.spokenIntro, plan.mood, plan.updatedDirection)
                }
                await self.syncUpcomingProviderQueue(clean, replacing: true)
            }
        }
    }

    private func playPreviousOrRestart(gen: UInt64) async {
        haptic(.light)
        if elapsedSeconds > 3.5 || recentHistory.count < 2 {
            performSeek(to: 0)
            return
        }
        let poppedCurrent = recentHistory.removeFirst()
        let previous = recentHistory.removeFirst()
        upcomingQueue.insert(poppedCurrent, at: 0)
        do {
            try await activeProvider.playSet(tracks: [previous] + upcomingQueue)
            guard isCurrent(gen) else { return }
            setActiveTrack(previous)
            state = .playing
            syncExternalKeepAlive()
            startPlaybackMonitor()
        } catch {
            recentHistory.insert(previous, at: 0)
            recentHistory.insert(poppedCurrent, at: 0)
            upcomingQueue.removeFirst()
            surfaceError(error.localizedDescription)
        }
    }

    private func performSeek(to seconds: Double) {
        let clamped = max(0, min(durationSeconds > 0 ? durationSeconds : seconds, seconds))
        elapsedSeconds = clamped
        syncNowPlayingCenter(force: true)
        let providerRef = activeProvider
        Task { @MainActor [weak self] in
            try? await providerRef.seek(to: clamped)
            self?.syncNowPlayingCenter(force: true)
        }
    }

    private func markCurrentTrackLoved() {
        haptic(.soft)
        lovePulseCount += 1
        guard let track = currentTrack else { return }
        // Idempotent: tapping heart repeatedly animates UI without inflating bandit temperature
        guard lovedTrackIDs.insert(track.id).inserted else { return }
        memory.recordSignal(
            track: track,
            kind: .loved,
            wasDiscovery: discoveryTrackIDs.contains(track.id)
        )
        let providerRef = activeProvider
        Task { @MainActor in
            await BackgroundTaskGuard.run(named: "mai.like") {
                try? await providerRef.like(track: track)
            }
        }
    }

    private func performProviderSwitch(to newKind: MusicProviderKind) {
        guard newKind != activeProviderKind else { return }
        let outgoing = provider(for: activeProviderKind)
        activeProviderKind = newKind
        settings.musicProvider = newKind
        cachedLibrary = nil
        pendingSetTransition = nil
        discoveryTrackIDs.removeAll()
        refillTask?.cancel()
        refillTask = nil
        tailReplanTask?.cancel()
        tailReplanTask = nil
        lastFailedRefillAt = nil
        multimodalContext.stopMonitoring()

        runSerialized { _ in
            await self.stopAllVoiceOutput()
            await outgoing.stop()
            self.audioDirector.setExternalKeepAlive(active: false)
            self.monitorTask?.cancel()
            self.monitorTask = nil
            self.currentTrack = nil
            self.upcomingQueue = []
            self.currentLyrics = nil
            self.elapsedSeconds = 0
            self.durationSeconds = 0
            self.state = .idle
            self.voiceAmplitude = 0
            self.syncNowPlayingCenter(force: true)
        }
    }

    // MARK: - Voice & Keyboard Steering

    private func beginVoiceSteer(gen: UInt64) async {
        haptic(.rigid)
        if state != .listening {
            preInterruptState = (state == .paused) ? .paused : (currentTrack == nil ? .idle : .playing)
        }
        isListeningKeyboardMode = false

        await stopAllVoiceOutput()
        await audioDirector.configureSessionForListening()
        guard isCurrent(gen) else { return }
        if activeProviderKind != .spotify {
            audioDirector.setDucking(true, forExternalApp: false)
        }
        state = .listening
        voiceAmplitude = 0.18

        do {
            try await speechInput.startListening(
                onLevel: { [weak self] rms in
                    Task { @MainActor [weak self] in
                        guard let self, self.state == .listening else { return }
                        self.voiceAmplitude = max(0.12, rms)
                    }
                },
                onFinalUtterance: { [weak self] transcript in
                    guard let self, self.state == .listening, !self.isListeningKeyboardMode else { return }
                    self.send(.submitSteering(transcript))
                }
            )
        } catch {
            guard isCurrent(gen) else { return }
            audioDirector.restoreSessionAfterListening(forExternalApp: activeProviderKind == .spotify)
            if activeProviderKind != .spotify {
                audioDirector.setDucking(true, forExternalApp: false)
            }
            isListeningKeyboardMode = true
            voiceAmplitude = 0.14
        }
    }

    private func toggleKeyboardSteerMode() async {
        if state != .listening {
            preInterruptState = (state == .paused) ? .paused : (currentTrack == nil ? .idle : .playing)
            if activeProviderKind != .spotify {
                audioDirector.setDucking(true, forExternalApp: false)
            }
            state = .listening
            isListeningKeyboardMode = true
        } else {
            await speechInput.cancelListening()
            audioDirector.restoreSessionAfterListening(forExternalApp: activeProviderKind == .spotify)
            isListeningKeyboardMode.toggle()
        }
    }

    private func finishVoiceSteer(gen: UInt64) async {
        guard state == .listening else { return }
        haptic(.light)
        let transcript = await speechInput.stopListening()
        isListeningKeyboardMode = false
        audioDirector.restoreSessionAfterListening(forExternalApp: activeProviderKind == .spotify)

        guard !transcript.isEmpty else {
            restorePreInterruptState()
            return
        }
        await submitSteeringUtterance(transcript, gen: gen)
    }

    private func cancelVoiceSteer() async {
        await speechInput.cancelListening()
        isListeningKeyboardMode = false
        audioDirector.restoreSessionAfterListening(forExternalApp: activeProviderKind == .spotify)
        restorePreInterruptState()
    }

    private func submitSteeringUtterance(_ utterance: String, gen: UInt64) async {
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            await cancelVoiceSteer()
            return
        }

        await speechInput.cancelListening()
        isListeningKeyboardMode = false
        audioDirector.restoreSessionAfterListening(forExternalApp: activeProviderKind == .spotify)
        voiceAmplitude = 0

        // Handle unmistakable transport / radio / ban commands instantaneously without an LLM round-trip
        if await tryFastPathSteering(trimmed, gen: gen) {
            return
        }

        state = .thinking

        do {
            let response = try await handleSteering(utterance: trimmed)
            guard isCurrent(gen) else { return }

            switch response {
            case .play(let plan):
                await applyPlan(plan, forceSpeak: true, gen: gen)
            case .queue(let plan):
                let cleanTracks = sanitizeTracks(plan.tracks, allowTrackID: nil)
                let insertedIDs = Set(cleanTracks.map(\.id))
                upcomingQueue.removeAll { insertedIDs.contains($0.id) }
                upcomingQueue.insert(contentsOf: cleanTracks, at: 0)
                discoveryTrackIDs.formUnion(plan.discoveryTrackIDs)
                pruneDiscoveryIDs()
                vibe = plan.mood.palette
                await syncUpcomingProviderQueue(cleanTracks, replacing: activeProviderKind == .youtubeMusic)
                if let spoken = plan.spokenIntro { await speakWithDucking(spoken, gen: gen) }
                guard isCurrent(gen) else { return }
                state = currentTrack == nil ? .idle : .playing
                syncExternalKeepAlive()
                startPlaybackMonitor()
            case .pause(let spoken):
                try? await activeProvider.pause()
                if let spoken { await speakWithDucking(spoken, gen: gen) }
                guard isCurrent(gen) else { return }
                state = .paused
                syncExternalKeepAlive()
                syncNowPlayingCenter(force: true)
            case .resume(let spoken):
                if let spoken { await speakWithDucking(spoken, gen: gen) }
                guard isCurrent(gen) else { return }
                if activeProviderKind == .spotify { audioDirector.setExternalKeepAlive(active: true) }
                try? await activeProvider.resume()
                state = .playing
                startPlaybackMonitor()
                syncNowPlayingCenter(force: true)
            case .say(let spoken):
                await speakWithDucking(spoken, gen: gen)
                guard isCurrent(gen) else { return }
                restorePreInterruptState()
            }
        } catch {
            guard isCurrent(gen) else { return }
            surfaceError(error.localizedDescription)
            restorePreInterruptState()
        }
    }

    // MARK: - Autonomous DJ Flow & Gapless Queue Transitions

    private func startAutonomousFlow(gen: UInt64) async {
        // Pre-activate audio session immediately so locked AirPods play starts cleanly
        if activeProviderKind == .spotify {
            audioDirector.setExternalKeepAlive(active: true)
        } else {
            audioDirector.configureSessionForPlayback(duckOthers: false, mixWithOthers: false)
        }

        state = .thinking
        lastError = nil

        do {
            let plan = try await curatePlan(reason: .autonomous)
            guard isCurrent(gen) else { return }
            await applyPlan(plan, gen: gen)
        } catch {
            guard isCurrent(gen) else { return }
            surfaceError(error.localizedDescription)
            state = currentTrack == nil ? .idle : .paused
            syncExternalKeepAlive()
        }
    }

    private func advanceAutonomously(manualSkip: Bool, gen: UInt64) async {
        if !manualSkip,
           let completed = currentTrack,
           let started = trackStartedAt,
           Date().timeIntervalSince(started) >= 25 {
            memory.recordSignal(
                track: completed,
                kind: .completed,
                wasDiscovery: discoveryTrackIDs.contains(completed.id)
            )
        }

        if !upcomingQueue.isEmpty {
            let next = upcomingQueue.removeFirst()

            // Zero-latency advance on YouTube Music if AVQueuePlayer already pre-buffered `next`
            if activeProviderKind == .youtubeMusic,
               let bridge = ytmBridgeProvider,
               await bridge.advanceInstantIfBuffered(track: next) {
                guard isCurrent(gen) else { return }
                setActiveTrack(next)
                tracksSinceLastSpoke += 1
                state = .playing
                await triggerPendingTransitionIfNeeded(trackID: next.id, gen: gen)
                return
            }

            let remaining = [next] + upcomingQueue
            do {
                try await activeProvider.playSet(tracks: remaining)
                guard isCurrent(gen) else { return }
                setActiveTrack(next)
                tracksSinceLastSpoke += 1
                state = .playing
                syncExternalKeepAlive()
                startPlaybackMonitor()
                await triggerPendingTransitionIfNeeded(trackID: next.id, gen: gen)
                return
            } catch {
                surfaceError(error.localizedDescription)
            }
        }

        await startAutonomousFlow(gen: gen)
    }

    private func handleStreamAutoAdvance(finishedID: String?, nextID: String) async {
        if let prev = currentTrack, prev.id == finishedID {
            memory.recordSignal(
                track: prev,
                kind: .completed,
                wasDiscovery: discoveryTrackIDs.contains(prev.id)
            )
        }
        let reconciled: Track?
        if let bridge = ytmBridgeProvider {
            reconciled = await bridge.reconcileAutoAdvance(toTrackID: nextID)
        } else {
            reconciled = nil
        }
        guard let nextTrack = reconciled ?? upcomingQueue.first(where: { $0.id == nextID }) else {
            return
        }
        upcomingQueue.removeAll { $0.id == nextTrack.id }
        setActiveTrack(nextTrack)
        tracksSinceLastSpoke += 1
        state = .playing

        let gen = actionGeneration
        await triggerPendingTransitionIfNeeded(trackID: nextTrack.id, gen: gen)
    }

    private func playQueuedTrack(_ track: Track, gen: UInt64) async {
        guard let idx = upcomingQueue.firstIndex(where: { $0.id == track.id }) else { return }
        let sliced = Array(upcomingQueue[idx...])
        upcomingQueue = Array(sliced.dropFirst())
        do {
            try await activeProvider.playSet(tracks: sliced)
            guard isCurrent(gen) else { return }
            setActiveTrack(track)
            state = .playing
            syncExternalKeepAlive()
            startPlaybackMonitor()
        } catch {
            surfaceError(error.localizedDescription)
        }
    }

    private func removeQueuedTrack(_ track: Track) {
        upcomingQueue.removeAll { $0.id == track.id }
        if activeProviderKind == .youtubeMusic, let bridge = ytmBridgeProvider {
            Task { await bridge.removeQueued(trackID: track.id) }
        }
    }

    /// Deterministic sub-second fast-path for transport, "more like this" radio expansion,
    /// and explicit artist bans so common AirPods commands never wait on an LLM turn.
    private func tryFastPathSteering(_ utterance: String, gen: UInt64) async -> Bool {
        let lower = utterance.lowercased().trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))

        if ["skip", "next", "next song", "next track"].contains(lower) {
            await skipAndPivot(gen: gen)
            return true
        }
        if ["previous", "go back", "last song", "restart"].contains(lower) {
            await playPreviousOrRestart(gen: gen)
            return true
        }
        if ["pause", "stop", "stop music", "pause music"].contains(lower) {
            try? await activeProvider.pause()
            guard isCurrent(gen) else { return true }
            state = currentTrack == nil ? .idle : .paused
            syncExternalKeepAlive()
            syncNowPlayingCenter(force: true)
            return true
        }
        if ["resume", "unpause", "continue", "keep playing"].contains(lower) {
            await explicitPlay(gen: gen)
            return true
        }

        // Instant "surprise me / play something new" exploration burst (boosts catalog newness & 2-hop discovery)
        if ["surprise me", "play something new", "something new", "new music", "fresh music", "discover", "explore", "new releases"].contains(lower) {
            state = .thinking
            do {
                let plan = try await curatePlan(reason: .discoverFresh)
                guard isCurrent(gen) else { return true }
                await applyPlan(plan, forceSpeak: true, gen: gen)
            } catch {
                guard isCurrent(gen) else { return true }
                surfaceError(error.localizedDescription)
                restorePreInterruptState()
            }
            return true
        }

        // Instant "more like this" radio expansion around the currently playing track
        if let cur = currentTrack,
           ["more like this", "play more like this", "similar", "more of this", "radio"].contains(lower) {
            state = .thinking
            let related = (try? await activeProvider.fetchRelated(to: cur, limit: 7)) ?? []
            guard isCurrent(gen) else { return true }
            let clean = sanitizeTracks(related, allowTrackID: nil)
            if !clean.isEmpty {
                let insertedIDs = Set(clean.map(\.id))
                upcomingQueue.removeAll { insertedIDs.contains($0.id) }
                upcomingQueue.insert(contentsOf: clean, at: 0)
                for t in clean where t.primaryArtistNormalized != cur.primaryArtistNormalized {
                    discoveryTrackIDs.insert(t.id)
                }
                pruneDiscoveryIDs()
                await syncUpcomingProviderQueue(clean, replacing: activeProviderKind == .youtubeMusic)
                activeDirection = "More like \(cur.artist)"
                if settings.talksBetweenSongs {
                    await speakWithDucking("Lining up more in this lane.", gen: gen)
                    guard isCurrent(gen) else { return true }
                }
            }
            state = .playing
            syncExternalKeepAlive()
            startPlaybackMonitor()
            return true
        }

        // Instant explicit artist/track ban: "never play <X>", "don't play <X>", "ban <X>"
        for prefix in ["never play ", "don't play ", "dont play ", "ban "] {
            if lower.hasPrefix(prefix) {
                let target = String(utterance.dropFirst(prefix.count))
                    .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
                guard target.count >= 2 else { break }
                memory.addPreference(target, isBan: true)

                let lowerTarget = target.lowercased()
                let removed = upcomingQueue.filter { "\($0.artist) \($0.title)".lowercased().contains(lowerTarget) }
                for r in removed { removeQueuedTrack(r) }

                let matchesCurrent = currentTrack.map { "\($0.artist) \($0.title)".lowercased().contains(lowerTarget) } ?? false
                if matchesCurrent {
                    await skipAndPivot(gen: gen)
                } else {
                    if settings.talksBetweenSongs {
                        await speakWithDucking("Got it, keeping \(target) out of the mix.", gen: gen)
                        guard isCurrent(gen) else { return true }
                    }
                    restorePreInterruptState()
                }
                return true
            }
        }

        return false
    }

    /// Single centralized choke point for ban filtering, anti-repeat dedup, playback start, and DJ speech decision.
    private func applyPlan(_ plan: DJPlan, forceSpeak: Bool = false, gen: UInt64) async {
        vibe = plan.mood.palette
        if let dir = plan.updatedDirection { activeDirection = dir }

        let cleanTracks = sanitizeTracks(plan.tracks, allowTrackID: plan.directRequestTrackID)
        guard let first = cleanTracks.first else {
            surfaceError("No matching tracks found on \(activeProviderKind.displayName).")
            state = currentTrack == nil ? .idle : .paused
            syncExternalKeepAlive()
            return
        }

        do {
            try await activeProvider.playSet(tracks: cleanTracks)
            guard isCurrent(gen) else { return }
            discoveryTrackIDs = plan.discoveryTrackIDs
            upcomingQueue = Array(cleanTracks.dropFirst())
            setActiveTrack(first)
            consecutiveRemotePausedPolls = 0
            lastFailedRefillAt = nil
        } catch {
            guard isCurrent(gen) else { return }
            surfaceError(error.localizedDescription)
            state = currentTrack == nil ? .idle : .paused
            syncExternalKeepAlive()
            return
        }

        let shouldSpeak = forceSpeak || (settings.talksBetweenSongs && tracksSinceLastSpoke >= 2)
        if shouldSpeak, let intro = plan.spokenIntro, !intro.isEmpty {
            tracksSinceLastSpoke = 0
            await speakWithDucking(intro, gen: gen)
            guard isCurrent(gen) else { return }
        } else {
            tracksSinceLastSpoke += 1
            audioDirector.setDucking(false, forExternalApp: activeProviderKind == .spotify)
        }

        state = .playing
        syncExternalKeepAlive()
        startPlaybackMonitor()
    }

    private func triggerPendingTransitionIfNeeded(trackID: String, gen: UInt64) async {
        guard let pending = pendingSetTransition, pending.firstTrackID == trackID else { return }
        pendingSetTransition = nil
        vibe = pending.mood.palette
        if let dir = pending.direction { activeDirection = dir }
        if settings.talksBetweenSongs, let intro = pending.spokenIntro, !intro.isEmpty {
            tracksSinceLastSpoke = 0
            await BackgroundTaskGuard.run(named: "mai.dj.transition") {
                await self.speakWithDucking(intro, gen: gen)
            }
            if isCurrent(gen) { state = .playing }
        }
    }

    // MARK: - Adaptive Background Playback Monitor

    private func startPlaybackMonitor() {
        multimodalContext.startMonitoring()
        monitorTask?.cancel()
        monitorTask = Task { @MainActor [weak self] in
            var tick = 0
            while !Task.isCancelled {
                guard let self else { break }

                let interval: Duration = self.monitorInterval()
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled else { break }
                guard self.state == .playing || self.state == .speaking else { continue }

                tick += 1
                let expectedProvider = self.activeProviderKind
                let expectedGen = self.actionGeneration
                let queryProviderNow = (expectedProvider != .spotify) || !self.isSceneActive || (tick % 6 == 0)

                if queryProviderNow, let snap = try? await self.activeProvider.currentPlayback() {
                    guard !Task.isCancelled,
                          self.activeProviderKind == expectedProvider,
                          self.actionGeneration == expectedGen else {
                        continue
                    }
                    if snap.durationSeconds > 0 { self.durationSeconds = snap.durationSeconds }
                    self.elapsedSeconds = snap.elapsedSeconds
                    self.maxElapsedForCurrentTrack = max(self.maxElapsedForCurrentTrack, snap.elapsedSeconds)

                    if expectedProvider == .spotify {
                        await self.reconcileSpotifySnapshot(snap)
                    }

                    #if DEBUG
                    if expectedProvider == .ambient,
                       self.durationSeconds > 5,
                       self.elapsedSeconds >= self.durationSeconds - 0.6 {
                        self.runSerialized { gen in await self.advanceAutonomously(manualSkip: false, gen: gen) }
                        continue
                    }
                    #endif

                    // Proactively refill when <= 1 upcoming track remains (full song runway + 30s failure backoff)
                    let refillWindow = self.durationSeconds > 35 ? 30.0 : 14.0
                    let backoffClear = self.lastFailedRefillAt.map { Date().timeIntervalSince($0) >= 30 } ?? true
                    let needsRefill = self.upcomingQueue.isEmpty ||
                        (self.upcomingQueue.count == 1 && snap.remainingSeconds > 0 && snap.remainingSeconds < refillWindow)
                    if self.durationSeconds > 15,
                       needsRefill,
                       backoffClear,
                       !self.isRefillingQueue {
                        self.startProactiveRefill()
                    }
                } else if self.activeProviderKind == .spotify && self.state == .playing {
                    // Smooth local interpolation between Spotify API polls for synced lyrics
                    let step = 0.5
                    self.elapsedSeconds = min(self.durationSeconds > 0 ? self.durationSeconds : self.elapsedSeconds + step, self.elapsedSeconds + step)
                }

                self.syncNowPlayingCenter(force: false)
            }
        }
    }

    private func monitorInterval() -> Duration {
        if isSceneActive { return .milliseconds(500) }
        switch activeProviderKind {
        case .youtubeMusic:
            return .seconds(3)
        case .spotify:
            let remaining = max(0, durationSeconds - elapsedSeconds)
            return (durationSeconds > 0 && remaining <= 42) ? .seconds(4) : .seconds(10)
        #if DEBUG
        case .ambient:
            return .seconds(2)
        #endif
        }
    }

    private func reconcileSpotifySnapshot(_ snap: PlaybackSnapshot) async {
        if let remote = snap.currentTrack, remote.id != currentTrack?.id {
            if let previous = currentTrack {
                let playedFor = trackStartedAt.map { Date().timeIntervalSince($0) } ?? 999
                memory.recordSignal(
                    track: previous,
                    kind: playedFor < 28 ? .earlySkip : .completed,
                    wasDiscovery: discoveryTrackIDs.contains(previous.id)
                )
            }
            upcomingQueue.removeAll { $0.id == remote.id }
            setActiveTrack(remote)
            elapsedSeconds = snap.elapsedSeconds
            tracksSinceLastSpoke += 1
            await triggerPendingTransitionIfNeeded(trackID: remote.id, gen: actionGeneration)
        }

        if !snap.isPlaying && state == .playing {
            consecutiveRemotePausedPolls += 1
            if consecutiveRemotePausedPolls >= 2 {
                // Safety net: if Spotify finished the last track (played >= 15s then snapped to 0s), auto-start next set
                if upcomingQueue.isEmpty && durationSeconds > 10 && snap.elapsedSeconds < 2 && maxElapsedForCurrentTrack >= 15 {
                    consecutiveRemotePausedPolls = 0
                    runSerialized { gen in await self.startAutonomousFlow(gen: gen) }
                } else {
                    state = .paused
                    syncExternalKeepAlive()
                    syncNowPlayingCenter(force: true)
                }
            }
        } else if snap.isPlaying {
            consecutiveRemotePausedPolls = 0
        }
    }

    private func startProactiveRefill() {
        isRefillingQueue = true
        let expectedProvider = activeProviderKind
        let refillGen = actionGeneration
        refillTask?.cancel()
        refillTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.isRefillingQueue = false
                self.refillTask = nil
            }
            await BackgroundTaskGuard.run(named: "mai.dj.refill") {
                guard let nextPlan = try? await self.curatePlan(reason: .refill) else {
                    self.lastFailedRefillAt = Date()
                    return
                }
                guard self.activeProviderKind == expectedProvider, self.actionGeneration == refillGen else { return }
                let existingIDs = Set(self.upcomingQueue.map(\.id))
                let clean = self.sanitizeTracks(nextPlan.tracks, allowTrackID: nil)
                    .filter { !existingIDs.contains($0.id) }
                guard let firstNew = clean.first else {
                    self.lastFailedRefillAt = Date()
                    return
                }

                self.lastFailedRefillAt = nil
                self.discoveryTrackIDs.formUnion(nextPlan.discoveryTrackIDs)
                self.upcomingQueue.append(contentsOf: clean)
                self.pruneDiscoveryIDs()
                self.pendingSetTransition = (firstNew.id, nextPlan.spokenIntro, nextPlan.mood, nextPlan.updatedDirection)
                for t in clean {
                    guard self.activeProviderKind == expectedProvider, self.actionGeneration == refillGen else { break }
                    try? await self.activeProvider.enqueue(track: t)
                }
            }
        }
    }

    // MARK: - Inline Implicit Intelligence Router & Fallback

    private func curatePlan(reason: SetPlanReason) async throws -> DJPlan {
        let context = await buildContext()
        let tools = makeTools()
        let primary = pickEngine()
        do {
            let plan = try await primary.planNextSet(reason: reason, context: context, tools: tools)
            if !plan.tracks.isEmpty || forceAgentOverride != nil {
                return plan
            }
        } catch {
            // If On-Device Apple Intelligence fails while locked, try Cloud if available before heuristic
            if settings.hasCloudAPIKey && primary is OnDeviceFoundationAgent {
                if let cloudPlan = try? await cloudAgent.planNextSet(reason: reason, context: context, tools: tools),
                   !cloudPlan.tracks.isEmpty {
                    return cloudPlan
                }
            }
        }
        return try await heuristicAgent.planNextSet(reason: reason, context: context, tools: tools)
    }

    private func handleSteering(utterance: String) async throws -> DJResponseKind {
        let context = await buildContext()
        let tools = makeTools()
        let primary = pickEngine()
        do {
            return try await primary.handleUserRequest(utterance, context: context, tools: tools)
        } catch {
            if settings.hasCloudAPIKey && primary is OnDeviceFoundationAgent {
                if let cloudResp = try? await cloudAgent.handleUserRequest(utterance, context: context, tools: tools) {
                    return cloudResp
                }
            }
            return try await heuristicAgent.handleUserRequest(utterance, context: context, tools: tools)
        }
    }

    /// Implicit intelligence rule: Cloud API when a key is set, else Apple FoundationModels, else local heuristic.
    private func pickEngine() -> any AgentEngine {
        if let forceAgentOverride { return forceAgentOverride }
        if settings.hasCloudAPIKey { return cloudAgent }
        if OnDeviceFoundationAgent.isSystemModelAvailable { return onDeviceAgent }
        return heuristicAgent
    }

    // MARK: - Voice & Ducking

    private func speakWithDucking(_ text: String, gen: UInt64) async {
        guard isCurrent(gen) else { return }
        state = .speaking
        let isExternal = activeProviderKind == .spotify
        audioDirector.setDucking(true, forExternalApp: isExternal)

        let voice: any VoiceOutputEngine = settings.hasCloudAPIKey ? cloudVoice : systemVoice
        do {
            try await voice.speak(text) { [weak self] amp in
                Task { @MainActor [weak self] in
                    guard let self, self.state == .speaking else { return }
                    self.voiceAmplitude = amp
                }
            }
        } catch {
            try? await systemVoice.speak(text) { [weak self] amp in
                Task { @MainActor [weak self] in
                    guard let self, self.state == .speaking else { return }
                    self.voiceAmplitude = amp
                }
            }
        }

        voiceAmplitude = 0
        audioDirector.setDucking(false, forExternalApp: isExternal)
    }

    private func stopAllVoiceOutput() async {
        await systemVoice.stopSpeaking()
        await cloudVoice.stopSpeaking()
        voiceAmplitude = 0
    }

    // MARK: - Helpers

    private func runSerialized(_ operation: @escaping @MainActor (UInt64) async -> Void) {
        actionGeneration &+= 1
        let gen = actionGeneration
        activeActionTask?.cancel()
        activeActionTask = Task { @MainActor [weak self] in
            guard self != nil else { return }
            await BackgroundTaskGuard.run(named: "mai.action.\(gen)") {
                await operation(gen)
            }
        }
    }

    private func isCurrent(_ gen: UInt64) -> Bool {
        !Task.isCancelled && actionGeneration == gen
    }

    private func setActiveTrack(_ track: Track) {
        currentTrack = track
        recentHistory.insert(track, at: 0)
        if recentHistory.count > 30 { recentHistory.removeLast(recentHistory.count - 30) }
        memory.recordPlayStart(track: track, wasDiscovery: discoveryTrackIDs.contains(track.id))
        trackStartedAt = Date()
        elapsedSeconds = 0
        maxElapsedForCurrentTrack = 0
        durationSeconds = track.durationSeconds ?? 0
        pruneDiscoveryIDs()
        syncNowPlayingCenter(force: true)
        loadLyrics(for: track)
    }

    private func pruneDiscoveryIDs() {
        var live = Set(upcomingQueue.map(\.id))
        if let cur = currentTrack { live.insert(cur.id) }
        discoveryTrackIDs.formIntersection(live)
    }

    private func syncUpcomingProviderQueue(_ inserted: [Track], replacing: Bool) async {
        if replacing, activeProviderKind == .youtubeMusic, let bridge = ytmBridgeProvider {
            try? await bridge.replaceUpcomingQueue(with: upcomingQueue)
            return
        }
        for t in inserted {
            try? await activeProvider.enqueue(track: t)
        }
    }

    private func loadLyrics(for track: Track) {
        lyricsTask?.cancel()
        guard isSceneActive else {
            needsDeferredLyrics = true
            currentLyrics = nil
            isLoadingLyrics = false
            return
        }
        needsDeferredLyrics = false
        currentLyrics = nil
        isLoadingLyrics = true
        let service = lyricsService
        lyricsTask = Task { @MainActor [weak self] in
            let fetched = await service.lyrics(for: track)
            guard !Task.isCancelled, let self, self.currentTrack?.id == track.id else { return }
            self.currentLyrics = fetched
            self.isLoadingLyrics = false
        }
    }

    private func sanitizeTracks(_ tracks: [Track], allowTrackID: String?) -> [Track] {
        let banned = memory.bannedArtists()
        var seenIDs = Set<String>()
        var seenKeys = Set<String>()
        if let cur = currentTrack, cur.id != allowTrackID {
            seenIDs.insert(cur.id)
            seenKeys.insert(cur.normalizedDedupKey)
        }

        var clean: [Track] = []
        for track in tracks {
            guard seenIDs.insert(track.id).inserted else { continue }
            guard seenKeys.insert(track.normalizedDedupKey).inserted else { continue }
            if DJCandidateRanker.isBanned(track, bannedTerms: banned) { continue }
            clean.append(track)
        }
        return clean
    }

    private func syncExternalKeepAlive() {
        let isActiveSession = (state == .playing || state == .thinking || state == .speaking)
        let activeForSpotify = activeProviderKind == .spotify && isActiveSession
        audioDirector.setExternalKeepAlive(active: activeForSpotify)
        if state == .playing || state == .speaking {
            multimodalContext.startMonitoring()
        } else {
            multimodalContext.stopMonitoring()
        }
    }

    private func syncNowPlayingCenter(force: Bool) {
        // When Spotify plays locally on the iPhone, let Spotify own Lock Screen controls
        // while keeping Now Playing updated cleanly for YouTube Music & local audio.
        if activeProviderKind == .spotify {
            if currentTrack == nil {
                audioDirector.updateNowPlaying(track: nil, vibe: vibe, elapsed: 0, duration: 0, isPlaying: false)
            }
            return
        }

        let isPlayingNow = (state == .playing || state == .speaking)
        let isAdvancing = isPlayingNow && audioDirector.isStreamActivelyRendering
        let now = Date()
        if !force, let last = lastNowPlayingSync {
            let projected = last.elapsed + (last.isAdvancing ? now.timeIntervalSince(last.syncedAt) : 0)
            let sameState = (last.trackID == currentTrack?.id && last.isPlaying == isPlayingNow && last.isAdvancing == isAdvancing)
            if sameState && abs(projected - elapsedSeconds) < 1.5 && abs(last.duration - durationSeconds) < 0.5 {
                return
            }
        }

        lastNowPlayingSync = (currentTrack?.id, isPlayingNow, isAdvancing, elapsedSeconds, durationSeconds, now)
        audioDirector.updateNowPlaying(
            track: currentTrack,
            vibe: vibe,
            elapsed: elapsedSeconds,
            duration: durationSeconds,
            isPlaying: isPlayingNow
        )
    }

    private func restorePreInterruptState() {
        switch preInterruptState {
        case .paused:
            state = .paused
        case .playing:
            state = currentTrack == nil ? .idle : .playing
        default:
            state = .idle
        }
        voiceAmplitude = 0
        syncExternalKeepAlive()
    }

    private func surfaceError(_ message: String) {
        lastError = message
        attentionPulseCount += 1
        errorClearTask?.cancel()
        errorClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4.5))
            guard !Task.isCancelled else { return }
            self?.lastError = nil
        }
    }

    private func provider(for kind: MusicProviderKind) -> any MusicProvider {
        switch kind {
        case .spotify: spotifyProvider
        case .youtubeMusic: ytmProvider
        #if DEBUG
        case .ambient: ambientProvider
        #endif
        }
    }

    private var activeProvider: any MusicProvider {
        provider(for: activeProviderKind)
    }

    private func buildContext() async -> DJContext {
        let expectedProvider = activeProviderKind
        let providerRef = activeProvider
        let library: (recent: [Track], liked: [Track])
        if let cached = cachedLibrary,
           cached.provider == expectedProvider,
           Date().timeIntervalSince(cached.fetchedAt) < 300 {
            library = (cached.recent, cached.liked)
        } else {
            let fetched = (try? await providerRef.fetchTasteLibrary()) ?? (recent: [], liked: [])
            if activeProviderKind == expectedProvider {
                cachedLibrary = (expectedProvider, Date(), fetched.recent, fetched.liked)
            }
            library = fetched
        }

        let taste = memory.snapshot(recentFromProvider: library.recent, likedFromProvider: library.liked)
        let multimodal = multimodalContext.currentSnapshot()
        return DJContext(
            currentTrack: currentTrack,
            recentQueueHistory: Array(recentHistory.prefix(12)),
            taste: taste,
            currentVibe: vibe,
            activeDirection: activeDirection,
            timeOfDayLabel: multimodal.timeOfDayLabel,
            multimodal: multimodal,
            lastTrackWasInstrumental: currentLyrics?.isInstrumental
        )
    }

    private func makeTools() -> DJTools {
        let providerRef = activeProvider
        let memoryRef = memory
        return DJTools(
            searchCatalog: { query, limit in
                try await providerRef.searchTracks(query: query, limit: limit)
            },
            fetchRelated: { track, limit in
                try await providerRef.fetchRelated(to: track, limit: limit)
            },
            fetchNewReleases: { limit in
                try await providerRef.fetchNewReleases(limit: limit)
            },
            saveTasteNote: { note, isBan in
                await MainActor.run {
                    memoryRef.addPreference(note, isBan: isBan)
                }
            }
        )
    }

    private func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard isSceneActive, UIApplication.shared.applicationState == .active else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}
