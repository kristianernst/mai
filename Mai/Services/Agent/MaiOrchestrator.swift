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
        case unloveCurrentTrack
        case toggleLove
        /// While `held`, only letting go ends the request. After a tap, a pause does.
        case beginVoiceSteer(held: Bool)
        case toggleKeyboardSteer
        case finishVoiceSteer
        case cancelVoiceSteer
        /// Stop thinking or talking and go back to the music.
        case endConversation
        case previewVoice
        case submitSteering(String)
        case shortcut(DJAction, String)
        case playSuggestion(Track, query: String)
        case play(Track, next: Bool)
        /// All liked songs, or from one of them onwards.
        case playLiked(from: Track?)
        case playDream
        /// Pick from the songs Mai found again.
        case recall(RecallIntent)
        case dismissCare
        case retryBridge
        case dismissBridge
        case cancelFirstPlay
        case seek(Double)
        case playQueued(Track)
        case removeQueued(Track)
        case switchProvider(MusicProviderKind)
        case scenePhaseChanged(ScenePhase)
    }

    /// Keep the finished selection in memory while iOS asks for access. Retrying never asks Pi twice.
    final class Selection: Equatable {
        let song: Track?
        let resume: @MainActor (MaiOrchestrator, UInt64) async -> Void

        init(_ song: Track?, resume: @escaping @MainActor (MaiOrchestrator, UInt64) async -> Void) {
            self.song = song
            self.resume = resume
        }

        static func == (lhs: Selection, rhs: Selection) -> Bool { lhs === rhs }
    }

    /// Keep a failed intent only for this session. A suggestion must still
    /// resolve to the same recording when retried, even after a fold.
    enum BridgeRecovery: Equatable {
        case mix
        case request(String)
        case suggestion(Track, query: String)
        case recording(Track, next: Bool)
        case selection(Selection)
        case resume
        case next
        case previous
        case queued(Track)

        var draft: String? {
            switch self {
            case .request(let text): text
            case .suggestion(_, let query): query
            case .mix, .resume, .next, .previous, .queued, .recording, .selection: nil
            }
        }
    }

    // Observable UI state
    private(set) var state: AgentState = .idle {
        didSet {
            // A second interruption can supersede an in-flight request or retry.
            // Keep the last actual transport state through all transient states.
            switch state {
            case .idle, .paused, .playing:
                preInterruptState = state
                resumesAfterTalking = false
                // Nothing can leave the music quiet once Mai is done.
                if audioDirector.isDucking {
                    audioDirector.setDucking(false)
                }
                endConversation()
            case .listening, .thinking, .speaking: break
            }
        }
    }
    private(set) var vibe: VibePalette = .sereneSky
    let voice = VoiceActivity()

    /// What the listener and Mai are saying, from the first word to the end of the reply.
    struct Conversation: Equatable {
        var request = ""
        var reply: String?
        /// False when Mai speaks up between songs. That earns less of the stage.
        var isInvited = true
        /// False for words that are nobody's business. They leave no trace.
        var isKept = true
        /// “Going back to 1984”, while an agent looks something up.
        var doing: String?
    }
    private(set) var conversation: Conversation?
    /// Don't invite anyone to talk before the microphone can hear them.
    private(set) var isMicrophoneLive = false
    private var lingers = false
    private var conversationEnd: Task<Void, Never>?
    /// The words of a request that is ending. Tapping send just as the turn ends
    /// by itself asks twice, and both have to get them.
    private var closingRequest: Task<String, Never>?
    private var answerWaiters: [UUID: CheckedContinuation<Void, Never>] = [:]
    /// Juju paused the music itself, to listen or to talk.
    private var resumesAfterTalking = false
    private var speech: Task<Void, any Error>?
    private var isHushed = false
    private(set) var lovePulseCount: Int = 0
    private(set) var attentionPulseCount: Int = 0
    private(set) var lastError: String?
    private(set) var bridgeRecovery: BridgeRecovery?
    private var needsStreamRestart = false
    private(set) var isListeningKeyboardMode: Bool = false
    // Keep unsent text through folds and interruptions within this session.
    var requestDraft = ""

    // Now Playing & Synced Lyrics state
    private(set) var currentTrack: Track?
    private(set) var upcomingQueue: [Track] = []
    private(set) var elapsedSeconds: Double = 0
    private(set) var durationSeconds: Double = 0
    private(set) var currentLyrics: TrackLyrics?
    private(set) var isLoadingLyrics: Bool = false
    private(set) var lovedTrackIDs: Set<String> = []

    /// Talking to Mai lowers the music without stopping it.
    var isMusicPlaying: Bool {
        switch state {
        case .playing, .speaking: currentTrack != nil
        case .listening, .thinking: preInterruptState == .playing
        case .idle, .paused: false
        }
    }
    private(set) var isFindingNext = false
    private var isTalking: Bool { state == .listening || state == .thinking || state == .speaking }

    var isCurrentTrackLoved: Bool {
        guard let id = currentTrack?.id else { return false }
        return lovedTrackIDs.contains(id)
    }

    let settings: AppSettings
    let memory: TasteMemoryStore
    let diary: ListeningDiary
    let dreams: DreamKeeper
    private let knowledge = RecordShop()
    /// Songs from the past that Mai is showing. They wait for a choice and never start by themselves.
    private(set) var found: RecallAnswer?
    /// Something someone asked to see. The stage opens it and sets this back.
    var wish: StageWish?
    /// A person to talk to, after something that a DJ can't help with.
    private(set) var careCard: CareCard?
    private(set) var trickCount = 0
    private(set) var trick = CompanionStep.somersault
    /// Between two wishes in one sentence the conversation goes on.
    private var isMidway = false
    /// When the music stops by itself, because someone asked.
    private(set) var stopsAt: Date?
    private(set) var stopsAfterSong = false {
        didSet {
            guard stopsAfterSong != oldValue else { return }
            Task { [provider = activeProvider, stopsAfterSong] in await provider.stopAfterSong(stopsAfterSong) }
        }
    }
    /// “Two more songs and then stop”: how many may still start.
    private var songsLeft: Int?
    /// “Three songs, that's all I have time for” begins with the first of them.
    private var wantedSongs: Int?
    private(set) var repeatsSong = false
    private var sleepTimer: Task<Void, Never>?
    /// “Jazz for half an hour” ends with the request it came with.
    private var wantedEnd: (date: Date, line: String)?
    /// “50 songs for a birthday” is a size for the set that's about to start.
    private var wantedSize: Amount?
    /// The queue as an agent is changing it, until it's done.
    private var draft: Draft?
    /// Songs that were ordered and are still being found.
    private var orderTask: Task<Void, Never>?
    private var orderedNow: [SetOrder] = []
    /// How many are still to come, while a long list fills up.
    var songsToCome: Int { orderedNow.reduce(0) { $0 + $1.missing } }
    /// The queue before an agent changed it, for “never mind”.
    private var queueBefore: (songs: [Track], at: Date)?
    private var isAfterAgent = false
    /// Never pass a private song to a later cloud plan or voice request.
    private var privatePlayback = false
    /// The queue was rearranged while the player was paused, and it doesn't know yet.
    private var owesOrder = false
    /// Tests work the tools themselves.
    var queueAgent: QueueAgent.Work?
    var trustsQueueAgent = false
    /// Left over from a set that has to end on time. They may fit after a skip.
    private var spareSongs: [Track] = []
    private var lastFit: (key: [String], timing: Timing)?
    private var asksInDanish = false
    /// Songs the listener named, until they have started.
    private var requestedIDs: Set<String> = []
    private var requestedEnd: String?
    private var mixTurn = Int.random(in: 0..<1_000_000)
    let catalog: LocalCatalog
    private(set) var catalogGeneration: UInt64 = 0
    let sources: MusicSources
    let chatGPT: ChatGPTAccount?
    let audioDirector: AudioDirector
    let lyricsService: any LyricsProviding
    let multimodalContext: MultimodalContextProvider
    let neuralVoice: NeuralVoice

    // Internal session & concurrency state
    private var activeProviderKind: MusicProviderKind
    private var recentHistory: [Track] = []
    private var discoveryTrackIDs: Set<String> = []
    private var trackStartedAt: Date?
    private var activeDirection: String?
    /// The conversation lives in memory only. It is gone when the app closes.
    private(set) var history = ConversationHistory()
    /// Local history also contains shortcuts, inferred requests and device replies. Only replay actual connected turns.
    private var connectedHistory = ConversationHistory()
    private(set) var direction: Direction?
    private(set) var limits = ListeningLimits()
    /// What's left of the lists for “James Bond themes”.
    private var topicShelf: (topic: String, songs: [Track])?
    private var toldAt = Date.distantPast
    /// Makes a whole request of the answer to a question of Juju's.
    private var asked: ((String) -> String?)?
    /// Rain goes on until someone stops it.
    private var endless: [Track] = []
    /// “In half an hour something for the party.”
    private var later: Task<Void, Never>?
    private var plannedAt: Date?
    /// What the last answer wrote down or forgot, for “forget that” and “no, keep it”.
    private var noted: (note: TasteNote, at: Date)?
    private var forgotten: (gone: Forgotten, at: Date)?
    /// Something to add to the next thing Juju says.
    private var promise: String?
    /// The answer to what they just said, instead of a line about the music.
    private var preface: String?
    /// The one song they don't want this time.
    private var exceptTitle: String?
    /// The style ran out of songs, and this is what Juju says when something close comes on.
    private var drySpell: (first: String, line: String, direction: String)?
    /// A wish nobody has more of: what they asked for, what plays instead, and how far it has given way.
    private var dry: (wish: Direction, now: Direction, used: Int)?
    /// What has played since they asked for it, newest first.
    private var heardForWish: [Track] = []
    private var isFromDream = false
    /// When the eggs are done.
    private(set) var timerEnds: Date?
    private var kitchenTimer: Task<Void, Never>?
    /// The music stops when nobody expects it.
    private(set) var game: PartyGame?
    private var gameTask: Task<Void, Never>?
    /// Asked for once today, and nobody has a list of it.
    private var topicsWithout: Set<String> = []
    private var styleCorrections: [String: Set<String>] = [:]
    /// The kind of music that's on: what they asked for, or else what the artist is known for.
    var style: String? {
        if let asked = direction?.style { return asked }
        return currentTrack.flatMap(knowledge.facts(for:))?.genres.first?.name
    }
    /// What was playing before the last request changed it.
    private var earlier: Moment?

    private struct Moment {
        let song: Track
        let queue: [Track]
        let position: Double
        let direction: Direction?
        let activeDirection: String?
        let vibe: VibePalette
    }
    private var tracksSinceLastSpoke: Int = 2
    private var preInterruptState: AgentState = .idle
    private var isSceneActive: Bool = true
    private var needsDeferredLyrics: Bool = false
    private var consecutiveRemotePausedPolls: Int = 0

    private var actionGeneration: UInt64 = 0
    private var activeActionTask: Task<Void, Never>?
    private var providerStop: Task<Void, Never>?
    private var lyricsTask: Task<Void, Never>?
    private var monitorTask: Task<Void, Never>?
    private var refillTask: Task<Void, Never>?
    private var tailReplanTask: Task<Void, Never>?
    private var errorClearTask: Task<Void, Never>?
    private var heartSync: Task<Void, Never>?
    private var haptics: [Int: UIImpactFeedbackGenerator] = [:]
    private(set) var isBuffering = false
    private var bufferingTask: Task<Void, Never>?
    private var handledQueueEnd = false
    /// A song the listener asked for by name, until it has had a second chance.
    private var requestedTrackID: String?
    private var lastFailedRefillAt: Date?
    private var maxElapsedForCurrentTrack: Double = 0

    private var pendingSetTransition: (firstTrackID: String, spokenIntro: String?, mood: MoodVibe, direction: String?)?
    private var lastNowPlayingSync: (trackID: String?, isPlaying: Bool, isAdvancing: Bool, elapsed: Double, duration: Double, syncedAt: Date)?
    private var cachedLibrary: (provider: MusicProviderKind, fetchedAt: Date, recent: [Track], liked: [Track])?

    // Providers & Engines
    private let onDeviceAgent: any AgentEngine
    private let cloudAgent: any SetPlanner
    private let heuristicAgent: any AgentEngine
    private let dj = LocalHeuristicAgent()
    private let forceAgentOverride: (any AgentEngine)?

    private let speechInput: any SpeechInput
    private let systemVoice: any VoiceOutputEngine
    private let cloudVoice: any VoiceOutputEngine

    convenience init() {
        let settings = AppSettings()
        let memory = TasteMemoryStore()
        let audioDirector = AudioDirector()
        let lyricsService = LyricsService()
        let multimodalContext = MultimodalContextProvider()
        let neuralVoice = NeuralVoice()
        let chatGPT = ChatGPTAccount()

        self.init(
            settings: settings,
            memory: memory,
            diary: ListeningDiary(inMemory: false),
            dreams: .onDisk(),
            catalog: LocalCatalog(fileURL: URL.cachesDirectory.appending(path: "Mai/SongIndex.json")),
            audioDirector: audioDirector,
            lyricsService: lyricsService,
            multimodalContext: multimodalContext,
            sources: .live(settings: settings, audioDirector: audioDirector),
            onDeviceAgent: OnDeviceFoundationAgent(),
            chatGPT: chatGPT,
            cloudAgent: CloudAPIAgent(apiKeyProvider: { await MainActor.run { settings.cloudAPIKey } }, chatGPT: chatGPT,
                                      terms: { await MainActor.run { settings.musicProvider.service.terms } }),
            heuristicAgent: LocalHeuristicAgent(),
            forceAgentOverride: nil,
            neuralVoice: neuralVoice,
            speechInput: Self.microphone(),
            cloudVoice: CloudOpenAIVoice(
                apiKeyProvider: { await MainActor.run { settings.cloudAPIKey } },
                audioDirector: audioDirector
            )
        )
    }

    private static func microphone() -> any SpeechInput {
        #if DEBUG
        if let script = ScriptedSpeechInput.fromEnvironment() { return script }
        #endif
        return OnDeviceSpeechInput()
    }

    init(
        settings: AppSettings,
        memory: TasteMemoryStore,
        diary: ListeningDiary? = nil,
        dreams: DreamKeeper? = nil,
        catalog: LocalCatalog = LocalCatalog(),
        audioDirector: AudioDirector,
        lyricsService: any LyricsProviding,
        multimodalContext: MultimodalContextProvider? = nil,
        sources: MusicSources,
        onDeviceAgent: any AgentEngine = OnDeviceFoundationAgent(),
        chatGPT: ChatGPTAccount? = nil,
        cloudAgent: any SetPlanner? = nil,
        heuristicAgent: any AgentEngine = LocalHeuristicAgent(),
        forceAgentOverride: (any AgentEngine)? = nil,
        neuralVoice: NeuralVoice? = nil,
        speechInput: (any SpeechInput)? = nil,
        systemVoice: (any VoiceOutputEngine)? = nil,
        cloudVoice: (any VoiceOutputEngine)? = nil
    ) {
        self.settings = settings
        self.memory = memory
        self.diary = diary ?? ListeningDiary()
        self.dreams = dreams ?? DreamKeeper()
        self.catalog = catalog
        self.sources = sources
        self.audioDirector = audioDirector
        self.lyricsService = lyricsService
        self.multimodalContext = multimodalContext ?? MultimodalContextProvider()
        self.activeProviderKind = settings.musicProvider
        audioDirector.player = settings.musicProvider.service.player
        self.onDeviceAgent = onDeviceAgent
        self.chatGPT = chatGPT
        self.cloudAgent = cloudAgent ?? CloudAPIAgent(apiKeyProvider: { await MainActor.run { settings.cloudAPIKey } }, chatGPT: chatGPT,
                                                      terms: { await MainActor.run { settings.musicProvider.service.terms } })
        self.heuristicAgent = heuristicAgent
        self.forceAgentOverride = forceAgentOverride
        let neuralVoice = neuralVoice ?? NeuralVoice(pack: nil)
        self.neuralVoice = neuralVoice
        self.speechInput = speechInput ?? OnDeviceSpeechInput()
        self.systemVoice = systemVoice ?? OnDeviceVoice(neural: neuralVoice) { settings.djVoice }
        self.cloudVoice = cloudVoice ?? CloudOpenAIVoice(
            apiKeyProvider: { await MainActor.run { settings.cloudAPIKey } },
            audioDirector: audioDirector
        )

        bindAudioDirectorCallbacks()
        self.diary.prepare(from: memory)
        self.dreams.sources = { [weak self] in await self?.dreamSources() }
        self.diary.onChange = { [dreams = self.dreams] isErased in if isErased { dreams.edited() } else { dreams.touch() } }
        memory.onEdit = { [dreams = self.dreams] in dreams.edited() }
        memory.knowledge = knowledge
        Task(priority: .utility) { [catalog] in await catalog.prepare() }
    }

    /// Awaits the currently executing serialized action (used for deterministic testing).
    func waitForCurrentAction() async {
        await (activeActionTask ?? providerStop)?.value
    }

    /// Returns once the current action is done, or once Mai starts talking about
    /// it. Siri needs an answer when the music starts, not after the introduction.
    func waitForAnswer() async {
        guard let action = activeActionTask else { return }
        let id = UUID()
        await withCheckedContinuation { waiter in
            answerWaiters[id] = waiter
            Task {
                await action.value
                answerWaiters.removeValue(forKey: id)?.resume()
            }
        }
    }

    private func releaseAnswerWaiters() {
        let waiting = answerWaiters.values
        answerWaiters = [:]
        waiting.forEach { $0.resume() }
    }

    func waitForTailReplan() async {
        await tailReplanTask?.value
    }

    func waitForLyrics() async {
        await lyricsTask?.value
    }

    // MARK: - Single Public Action Entry Point

    func send(_ action: Action) {
        // Siri can start the app without a screen, and that can be the day a service closes.
        leaveClosedServices()
        switch action {
        case .togglePlayPause:
            if state == .speaking { hush() } else { runSerialized { gen in await self.togglePlayPause(gen: gen) } }
        case .next:
            runSerialized { gen in await self.skipAndPivot(gen: gen) }
        case .previous:
            runSerialized { gen in await self.playPreviousOrRestart(gen: gen) }
        case .loveCurrentTrack:
            setCurrentTrackLoved(true)
        case .unloveCurrentTrack:
            setCurrentTrackLoved(false)
        case .toggleLove:
            setCurrentTrackLoved(!isCurrentTrackLoved)
        case .beginVoiceSteer(let held):
            runSerialized { gen in await self.beginVoiceSteer(held: held, gen: gen) }
        case .toggleKeyboardSteer:
            runSerialized { gen in await self.toggleKeyboardSteerMode(gen: gen) }
        case .finishVoiceSteer:
            runSerialized { gen in await self.finishVoiceSteer(gen: gen) }
        case .cancelVoiceSteer:
            runSerialized { _ in await self.cancelVoiceSteer() }
        case .endConversation:
            runSerialized { gen in await self.endSteeringForTransport(gen: gen) }
        case .previewVoice:
            runSerialized { gen in
                await self.endSteeringForTransport(gen: gen)
                await self.speakWithDucking("Hey, it’s Juju. Here’s how I sound between songs.", gen: gen)
                guard self.isCurrent(gen) else { return }
                self.restorePreInterruptState()
            }
        case .shortcut(let action, let value):
            runSerialized { gen in await self.perform(action, value, said: value, gen: gen) }
        case .submitSteering(let text):
            runSerialized { gen in await self.submitSteeringUtterance(text, gen: gen) }
        case .playSuggestion(let track, let query):
            guard sources.supports(track.provider) else { return }
            runSerialized { gen in
                await self.submitSteeringUtterance(query, suggestion: track, gen: gen)
            }
        case .play(let track, let next):
            guard sources.supports(track.provider) else { return }
            runSerialized { gen in
                self.lastError = nil
                self.state = .thinking
                await self.playRecording(track, queue: next, check: .recording(track, next: next), gen: gen)
            }
        case .playLiked(let first):
            runSerialized { gen in
                await self.endSteeringForTransport(gen: gen)
                guard self.isCurrent(gen) else { return }
                await self.playLiked(from: first, gen: gen)
            }
        case .playDream:
            runSerialized { gen in
                self.history.begin("play your dream mix")
                await self.playDream(gen: gen)
            }
        case .recall(let intent):
            runSerialized { gen in
                await self.endSteeringForTransport(gen: gen)
                guard self.isCurrent(gen) else { return }
                await self.recall(intent, gen: gen)
            }
        case .dismissCare:
            careCard = nil
        case .retryBridge:
            guard let retry = bridgeRecovery else { return }
            // Consume synchronously so a second tap cannot restart the request.
            bridgeRecovery = nil
            switch retry {
            case .mix: runSerialized { gen in await self.startAutonomousFlow(gen: gen) }
            case .request(let text): send(.submitSteering(text))
            case .suggestion(let song, let query): send(.playSuggestion(song, query: query))
            case .recording(let track, let next): send(.play(track, next: next))
            case .selection(let selection):
                runSerialized { gen in
                    self.state = .thinking
                    guard await self.bridgeReady(for: retry, gen: gen) else { return }
                    await selection.resume(self, gen)
                }
            case .resume: runSerialized { gen in await self.explicitPlay(gen: gen) }
            case .next: send(.next)
            case .previous: send(.previous)
            case .queued(let track): send(.playQueued(track))
            }
        case .dismissBridge:
            bridgeRecovery = nil
        case .cancelFirstPlay:
            guard currentTrack == nil, state == .thinking else { return }
            invalidateActions()
            state = .idle
            syncExternalKeepAlive()
        case .seek(let seconds):
            performSeek(to: seconds)
        case .playQueued(let track):
            guard sources.supports(track.provider) else { return }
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

    /// Start a mix from another source.
    func play(from kind: MusicProviderKind) {
        guard sources.supports(kind) else { return }
        performProviderSwitch(to: kind)
        if state == .idle { send(.togglePlayPause) }
    }

    func connect(_ kind: MusicProviderKind) async {
        let gen = actionGeneration
        guard sources.supports(kind), await sources.account(for: kind)?.connect() == true,
              isCurrent(gen), sources.supports(kind) else { return }
        // Connecting an account never ends a song from somewhere else.
        guard currentTrack == nil || activeProviderKind == kind else { return }
        cachedLibrary = nil
        send(.switchProvider(kind))
        syncHearts()
        if bridgeRecovery != nil { send(.retryBridge) }
    }

    /// Leaving takes everything that came from the account along.
    func disconnect(_ kind: MusicProviderKind) {
        sources.account(for: kind)?.leave()
        if activeProviderKind == kind {
            endPlaybackSession()
            lovedTrackIDs.removeAll()
        }
        try? memory.forget(kind)
        Task { [catalog, diary] in
            await catalog.forget(kind)
            await diary.forget(kind)
        }
        ArtworkCache.shared.removeAll()
    }

    /// Some services stop allowing an app like this from one day to the next. Then everything that came from there goes.
    func leaveClosedServices(on day: Date = MusicService.today) {
        for kind in MusicProviderKind.allCases where !kind.service.isOpen(on: day) && (kind == activeProviderKind || !settings.closed.contains(kind)) {
            let wasActive = kind == activeProviderKind
            disconnect(kind)
            settings.closed.insert(kind)
            guard wasActive else { continue }
            performProviderSwitch(to: .defaultForBuild)
            showNotice("\(kind.displayName) doesn’t allow AI DJs any more. I’ll play from \(service.name) now.")
        }
    }

    /// The service plays from somewhere else now, or with other keys.
    func endSession(with kind: MusicProviderKind) {
        if activeProviderKind == kind { endPlaybackSession() }
    }

    /// Keep a finished request across a permission sheet, including a change to an open session.
    private var needsAccess: Bool {
        service.hasOwnPlayer && (currentTrack == nil || service.player == .beside)
            && sources.account(for: activeProviderKind) != nil
    }

    private var canUseLibrary: Bool {
        service.player != .beside || sources.account(for: activeProviderKind)?.status.isReady != false
    }

    private func bridgeReady(for retry: BridgeRecovery, gen: UInt64) async -> Bool {
        guard isCurrent(gen) else { return false }
        if service.hasOwnPlayer {
            // A loaded track can outlive the permission or subscription for the next one.
            guard needsAccess, let account = sources.account(for: activeProviderKind) else { return true }
            let isReady = await account.isReady(onScreen: isSceneActive)
            guard isCurrent(gen) else { return false }
            if isReady { return true }
            lastError = nil
            bridgeRecovery = retry
            attentionPulseCount += 1
            if currentTrack == nil {
                state = .idle
                syncExternalKeepAlive()
            } else {
                restorePreInterruptState()
            }
            return false
        }
        let interruptedID = currentTrack?.id, provider = activeProvider
        let online = if let account = sources.account(for: activeProviderKind) { await account.isReady(onScreen: isSceneActive) } else { await provider.isConnected }
        guard isCurrent(gen) else { return false }
        // Gapless advance can change the song without a new user action.
        switch retry {
        case .resume, .next, .previous, .queued:
            guard currentTrack?.id == interruptedID else { return false }
            if case .queued(let song) = retry, !upcomingQueue.contains(where: { $0.id == song.id }) {
                return false
            }
        default: break
        }
        if online { syncHearts(); return true }
        cachedLibrary = nil
        lastError = nil
        bridgeRecovery = retry
        attentionPulseCount += 1
        switch retry {
        case .next, .previous, .queued:
            // The current track may still be playing from the buffer.
            break
        case .request, .suggestion, .recording, .selection:
            if handledQueueEnd {
                // The old recording ended while the new request was being
                // checked. An automatic refill would consume the listener's retry.
                preInterruptState = .paused
            }
            restorePreInterruptState()
        case .mix, .resume:
            state = currentTrack == nil ? .idle : .paused
            syncExternalKeepAlive()
            syncNowPlayingCenter(force: true)
            if retry == .resume, !needsStreamRestart {
                needsStreamRestart = true
                try? await activeProvider.pause()
            }
        }
        return false
    }

    func resetTasteMemory() async throws {
        try memory.resetAll()
        // A live queue (or even a pending refill) would immediately recreate
        // the erased history. End this session before the first suspension.
        endPlaybackSession()
        lovedTrackIDs.removeAll()
        vibe = .sereneSky
        ArtworkCache.shared.removeAll()
        let stop = providerStop
        await diary.deleteAll()
        dreams.clear()
        await lyricsService.clearCache()
        try await catalog.reset()
        await stop?.value
    }

    func suggestions(for draft: String) async -> [Track] {
        guard let query = SongRequest.suggestionQuery(draft) else { return [] }
        let version = catalogGeneration
        let hits = await catalog.search(query, provider: activeProviderKind, limit: 8,
                                        recentIDs: memory.recentRecordingIDs(), requireAllTerms: true)
        guard version == catalogGeneration, !Task.isCancelled else { return [] }
        let bans = DJCandidateRanker.BanFilter(memory.bannedArtists())
        return Array(hits.lazy.filter { !bans.matches($0) }.prefix(2))
    }

    // MARK: - AudioDirector Callback Wiring

    private func bindAudioDirectorCallbacks() {
        audioDirector.shouldResumeAfterInterruption = { [weak self] in
            guard let self else { return false }
            return self.preInterruptState == .playing && !self.needsStreamRestart
        }

        audioDirector.onStreamItemAutoAdvanced = { [weak self] finishedID, nowPlayingID in
            guard let self else { return }
            Task { @MainActor in
                await self.handleStreamAutoAdvance(finishedID: finishedID, nextID: nowPlayingID)
            }
        }

        audioDirector.onStreamQueueExhausted = { [weak self] finishedID in
            guard let self, !self.service.hasOwnPlayer,
                  let prev = self.currentTrack, prev.id == finishedID, !self.handledQueueEnd else { return }
            self.handledQueueEnd = true
            self.diary.finish(.completed, length: self.durationSeconds)
            let gen = self.actionGeneration
            self.memory.recordSignal(track: prev, kind: .completed, wasDiscovery: self.discoveryTrackIDs.contains(prev.id))
            if self.stopsAfterSong {
                Task { @MainActor in await self.stopIfLastSong() }
                return
            }
            // Let the current refill publish before invalidating its generation.
            let pending = self.refillTask
            Task { @MainActor in
                await pending?.value
                // Let Mai finish the sentence before the next song.
                if self.state == .speaking { await self.activeActionTask?.value }
                guard self.isCurrent(gen), self.currentTrack?.id == finishedID,
                      self.state != .paused, self.state != .idle else { return }
                // AVQueuePlayer can report an empty queue before its currentItem
                // changes. Reconcile an existing transition before rebuilding it.
                if let next = self.upcomingQueue.first, self.audioDirector.currentStreamID == next.id {
                    await self.handleStreamAutoAdvance(finishedID: finishedID, nextID: next.id)
                    return
                }
                if self.state == .listening || self.state == .thinking {
                    if self.state == .listening, self.isListeningKeyboardMode, !self.upcomingQueue.isEmpty {
                        await self.advanceAutonomously(manualSkip: true, gen: gen, duringRequest: true)
                    }
                    // A mic or a pending plan owns this turn. If it returns
                    // control to the finished song, resume the queue then.
                    return
                }
                self.runSerialized { nextGen in
                    await self.advanceAutonomously(manualSkip: true, gen: nextGen)
                }
            }
        }

        audioDirector.onStreamTrackFailed = { [weak self] id in
            guard let self, self.currentTrack?.id == id else { return }
            if self.state == .thinking || self.state == .listening {
                // Preserve the request. If it doesn't replace this item, Play
                // must rebuild the failed stream instead of resuming silence.
                self.needsStreamRestart = true
                self.preInterruptState = .paused
                return
            }
            guard self.state == .playing || self.state == .speaking else { return }
            self.recoverFailedStream(id: id)
        }

        audioDirector.onPlaybackRateOrStallChanged = { [weak self] in
            self?.updateBuffering()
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
            guard self?.state != .idle else { return }
            self?.runSerialized { _ in await self?.explicitPause() }
        }
        audioDirector.onInterruptionEnded = { [weak self] in
            guard let self else { return }
            guard self.isTalking else { return self.runSerialized { gen in await self.explicitPlay(gen: gen) } }
            // “Hey Siri, talk to Mai” pauses the song, then hands the audio back
            // while they're already talking. Resuming now would cut them off.
            guard self.currentTrack != nil else { return }
            self.preInterruptState = .playing
            self.resumesAfterTalking = true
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
        // An alert only makes the app inactive. Ending the request there would
        // stop Mai listening because iOS asked whether it may.
        if phase == .background, state == .listening {
            send(isListeningKeyboardMode ? .cancelVoiceSteer : .finishVoiceSteer)
        }
        let active = (phase == .active)
        guard active != isSceneActive else { return }
        isSceneActive = active
        audioDirector.setAppActive(active)

        if !active {
            found = nil
            diary.save()
            Task { [catalog] in await catalog.flush() }
            syncExternalKeepAlive()
        } else {
            // Returned to foreground
            diary.prune()
            if needsDeferredLyrics, let track = currentTrack {
                needsDeferredLyrics = false
                loadLyrics(for: track)
            }
            Task { @MainActor [weak self] in
                await self?.reconcileOnForeground()
            }
            syncHearts()
            Task(priority: .utility) { [dreams] in
                // The night may have passed without a charger. Let the first screen settle.
                try? await Task.sleep(for: .seconds(6))
                await dreams.dream()
            }
            if service.hasOwnPlayer, let account = sources.account(for: activeProviderKind) {
                if bridgeRecovery == nil { Task { await account.refresh() } }
                else if !account.status.isBusy { send(.retryBridge) }
            }
            Task.detached(priority: .utility) { await SpeechTranscription.prepare() }
            if settings.talksBetweenSongs {
                Task(priority: .utility) { [neuralVoice, settings] in
                    // Let the first screen settle before loading the voice.
                    try? await Task.sleep(for: .seconds(1.5))
                    neuralVoice.prepare(settings.djVoice)
                }
            }
        }
    }

    private func reconcileOnForeground() async {
        guard service.hasOwnPlayer || currentTrack != nil else { return }
        // Back from waking the player. The request that went there finishes the job.
        if service.hasOwnPlayer, state == .thinking { return }
        let gen = actionGeneration
        // A failed player item may report zero when the listener returns from Settings.
        guard providerStop == nil, !needsStreamRestart, let snap = try? await activeProvider.currentPlayback(),
              isCurrent(gen), !needsStreamRestart else { return }
        // A paused external player can still report the last song after reset.
        guard currentTrack != nil || snap.isPlaying else { return }

        if snap.durationSeconds > 0 { durationSeconds = snap.durationSeconds }
        elapsedSeconds = snap.elapsedSeconds

        if service.hasOwnPlayer {
            if let remote = snap.currentTrack, remote.id != currentTrack?.id {
                adoptQueue(of: snap, from: remote)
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

    private func recoverFailedStream(id: String) {
        guard !service.hasOwnPlayer, currentTrack?.id == id else { return }
        #if DEBUG
        let skipStart = audioDirector.pendingSkipStart
        #endif
        runSerialized { gen in
            await self.endSteeringForTransport(gen: gen)
            guard self.isCurrent(gen), self.currentTrack?.id == id else { return }
            // An outage affects the whole queue. Keep the current play and
            // its position instead of treating every item as unplayable.
            guard await self.bridgeReady(for: .resume, gen: gen) else { return }
            if self.requestedTrackID == id {
                self.requestedTrackID = nil
                await self.rebuildCurrentStream(at: self.elapsedSeconds, gen: gen)
                return
            }
            self.diary.finish(.failed)
            if self.maxElapsedForCurrentTrack == 0, self.recentHistory.first?.id == id {
                self.recentHistory.removeFirst()
            }
            if self.upcomingQueue.isEmpty {
                // Don't keep starting new mixes if the source is unavailable.
                await self.stopCurrentRecording(gen: gen, continuePlaying: false)
                if self.isCurrent(gen) { self.surfaceError("Couldn’t play that song. Try another one.") }
                return
            }
            #if DEBUG
            if let skipStart {
                self.audioDirector.beginPlaybackMeasurement(kind: "next-recovery", start: skipStart)
            }
            #endif
            self.surfaceError("Skipped an unavailable song.")
            await self.advanceAutonomously(manualSkip: true, gen: gen)
        }
    }

    private func togglePlayPause(gen: UInt64) async {
        haptic(.medium)
        switch state {
        case .idle:
            await startAutonomousFlow(gen: gen)
        case .playing:
            await explicitPause()
        case .paused:
            await explicitPlay(gen: gen)
        case .listening:
            await finishVoiceSteer(gen: gen)
        case .thinking, .speaking:
            await explicitPause()
        }
    }

    private func explicitPlay(gen: UInt64) async {
        await endSteeringForTransport(gen: gen)
        guard isCurrent(gen) else { return }
        switch state {
        case .idle:
            await startAutonomousFlow(gen: gen)
        case .paused:
            if handledQueueEnd {
                guard await bridgeReady(for: .resume, gen: gen) else { return }
                await advanceAutonomously(manualSkip: true, gen: gen)
                return
            }
            if needsStreamRestart || owesOrder {
                state = .thinking
                guard await bridgeReady(for: .resume, gen: gen) else { return }
                await rebuildCurrentStream(at: elapsedSeconds, gen: gen)
                return
            }
            if service.player == .beside, !(await bridgeReady(for: .resume, gen: gen)) { return }
            if !service.hasOwnPlayer, audioDirector.currentStreamFailed, let currentTrack {
                recoverFailedStream(id: currentTrack.id)
                return
            }
            do {
                if service.hasOwnPlayer { audioDirector.setExternalKeepAlive(active: true) }
                try await activeProvider.resume()
                guard isCurrent(gen) else { return }
                state = .playing
                consecutiveRemotePausedPolls = 0
                startPlaybackMonitor()
                syncNowPlayingCenter(force: true)
            } catch MaiError.playerAsleep where isSceneActive {
                // iOS put the player to sleep during the break.
                guard isCurrent(gen) else { return }
                state = .thinking
                await rebuildCurrentStream(at: elapsedSeconds, gen: gen)
            } catch {
                guard isCurrent(gen) else { return }
                surfaceError(error.localizedDescription)
            }
        default:
            break
        }
    }

    /// Reopen the current exposure in place, keeping its queue, lyrics and feedback.
    private func rebuildCurrentStream(at position: Double, gen: UInt64) async {
        guard let currentTrack else { return }
        do {
            owesOrder = false
            try await activeProvider.playSet(tracks: [currentTrack] + upcomingQueue, from: position)
            guard isCurrent(gen) else { return }
            elapsedSeconds = position
            needsStreamRestart = false
            state = .playing
            startPlaybackMonitor()
            syncNowPlayingCenter(force: true)
        } catch {
            guard isCurrent(gen) else { return }
            state = .paused
            surfaceError(error.localizedDescription)
        }
    }

    private func explicitPause() async {
        endGame()
        if state == .listening {
            await cancelVoiceSteer()
            guard !Task.isCancelled else { return }
        }
        guard state == .playing || state == .speaking || state == .thinking else { return }
        await stopAllVoiceOutput()
        guard !Task.isCancelled else { return }
        try? await activeProvider.pause()
        guard !Task.isCancelled else { return }
        multimodalContext.stopMonitoring()
        state = currentTrack == nil ? .idle : .paused
        voice.level = 0
        syncExternalKeepAlive()
        syncNowPlayingCenter(force: true)
    }

    private func skipAndPivot(gen: UInt64) async {
        await endSteeringForTransport(gen: gen)
        guard isCurrent(gen) else { return }
        await setRepeat(false)
        if needsStreamRestart, !(await bridgeReady(for: .next, gen: gen)) { return }
        #if DEBUG
        audioDirector.beginPlaybackMeasurement(kind: "next")
        #endif
        haptic(.light)
        diary.finish(.skipped)
        let skipped = currentTrack
        let listened = elapsedSeconds > 0.5
            ? elapsedSeconds
            : (trackStartedAt.map { Date().timeIntervalSince($0) } ?? 0)

        if let skipped, listened < 28 {
            // Moving on while paused or waiting on the stream is weak evidence.
            let wasPaused = state == .paused || (state == .listening && preInterruptState == .paused)
            let heardStream = streaming == nil ||
                audioDirector.isStreamActivelyRendering || maxElapsedForCurrentTrack > 0
            if !wasPaused, heardStream {
                memory.recordSignal(
                    track: skipped,
                    kind: .earlySkip,
                    wasDiscovery: discoveryTrackIDs.contains(skipped.id)
                )
            }

            // Advance the queue first. Replan the tail in the background.
            if !upcomingQueue.isEmpty {
                let inOrder = requestedEnd.map { end in upcomingQueue.contains { $0.id == end } } == true
                if localMix, !inOrder, !limits.active, !followsWish,
                   let next = upcomingQueue.firstIndex(where: { $0.leadKey != skipped.leadKey || requestedIDs.contains($0.id) }),
                   next > 0 {
                    upcomingQueue.removeFirst(next)
                }
                await advanceAutonomously(manualSkip: true, gen: gen)
                guard isCurrent(gen), !inOrder, !upcomingQueue.contains(where: { requestedIDs.contains($0.id) }) else { return }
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
                guard isCurrent(gen) else { return }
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
                guard self.activeProviderKind == expectedProvider, self.isCurrent(gen) else { return }
                let clean = self.sanitizeTracks(plan.tracks, allowTrackID: nil)
                guard !clean.isEmpty else { return }

                self.upcomingQueue = clean
                self.discoveryTrackIDs.formUnion(plan.discoveryTrackIDs)
                self.pruneDiscoveryIDs()
                if let dir = plan.updatedDirection { self.activeDirection = dir }
                if let first = clean.first {
                    let line = !self.localMix || first.id == plan.tracks.first?.id ? plan.spokenIntro : nil
                    self.pendingSetTransition = (first.id, line, plan.mood, plan.updatedDirection)
                }
                await self.syncUpcomingProviderQueue(clean, replacing: true)
            }
        }
    }

    private func playPreviousOrRestart(gen: UInt64, forceRestart: Bool = false) async {
        await endSteeringForTransport(gen: gen)
        guard isCurrent(gen) else { return }
        let retry: BridgeRecovery = forceRestart ? .request("restart") : .previous
        if needsStreamRestart, !(await bridgeReady(for: retry, gen: gen)) { return }
        haptic(.light)
        let bans = DJCandidateRanker.BanFilter(memory.bannedArtists())
        guard !forceRestart, elapsedSeconds <= 3.5, let index = recentHistory.indices.dropFirst().first(where: {
            let track = recentHistory[$0]
            return track.provider == activeProviderKind && !bans.matches(track) && limits.allows(track, knowledge: knowledge)
        }) else {
            if needsStreamRestart { await rebuildCurrentStream(at: 0, gen: gen) }
            else { performSeek(to: 0) }
            return
        }
        let previous = recentHistory[index]
        let tail = limits.filter([recentHistory[0]] + upcomingQueue, knowledge: knowledge, after: [previous])
        do {
            try await activeProvider.playSet(tracks: [previous] + tail)
            guard isCurrent(gen) else { return }
            recentHistory.removeFirst(index + 1)
            upcomingQueue = tail
            setActiveTrack(previous)
            state = .playing
            syncExternalKeepAlive()
            startPlaybackMonitor()
        } catch {
            guard isCurrent(gen) else { return }
            surfaceError(error.localizedDescription)
        }
    }

    private func performSeek(to seconds: Double) {
        let clamped = max(0, min(durationSeconds > 0 ? durationSeconds : seconds, seconds))
        elapsedSeconds = clamped
        diary.jump()
        syncNowPlayingCenter(force: true)
        let providerRef = activeProvider
        Task { @MainActor [weak self] in
            try? await providerRef.seek(to: clamped)
            self?.syncNowPlayingCenter(force: true)
        }
    }

    private func setCurrentTrackLoved(_ loved: Bool) {
        guard let track = currentTrack else { return }
        haptic(loved ? .soft : .light)
        if loved { lovePulseCount += 1 }
        // Loving the same song twice only repeats the animation.
        guard loved != lovedTrackIDs.contains(track.id) else { return }
        if loved {
            lovedTrackIDs.insert(track.id)
            memory.recordSignal(track: track, kind: .loved, wasDiscovery: discoveryTrackIDs.contains(track.id))
        } else {
            lovedTrackIDs.remove(track.id)
            cachedLibrary?.liked.removeAll { $0.id == track.id }
            memory.removeHeart(track)
        }
        diary.heart(track, isLoved: loved)
        syncHearts()
    }

    // MARK: - Siri

    var isReadyToListen: Bool { UIApplication.shared.applicationState == .active }

    func song(identifier: String) async -> Track? {
        let parts = identifier.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let kind = MusicProviderKind(rawValue: parts[0]), kind == activeProviderKind else { return nil }
        if let current = currentTrack, current.id == parts[1] { return current }
        if let indexed = await catalog.recording(id: parts[1], provider: kind) { return indexed }
        return memory.lovedSongs().first { $0.id == parts[1] && $0.provider == kind }
    }

    /// Official recordings first, without anything the listener has blocked.
    func findSongs(_ query: String) async throws -> [Track] {
        let results = try await makeTools().searchCatalog(query, 8)
        let bans = DJCandidateRanker.BanFilter(memory.bannedArtists())
        return Array(results.filter {
            !bans.matches($0) && !LocalHeuristicAgent.isHardUnofficialVariant($0) && !LocalHeuristicAgent.isLongFormOrMixSpam($0)
        }.prefix(5))
    }

    func addHeart(_ track: Track) {
        guard !memory.isLoved(track) else { return }
        memory.recordSignal(track: track, kind: .loved)
        diary.heart(track, isLoved: true)
        if currentTrack?.id == track.id { lovedTrackIDs.insert(track.id) }
        syncHearts()
    }

    func removeHeart(_ track: Track) {
        lovedTrackIDs.remove(track.id)
        cachedLibrary?.liked.removeAll { $0.id == track.id }
        memory.removeHeart(track)
        diary.heart(track, isLoved: false)
        syncHearts()
    }

    /// Send each song's latest choice to the music account, one at a time, so
    /// quick taps settle on the last one. Anything unsent waits for the next try.
    private func syncHearts() {
        guard heartSync == nil, canUseLibrary else { return }
        let kind = activeProviderKind, provider = activeProvider
        heartSync = Task { @MainActor [weak self] in
            await BackgroundTaskGuard.run(named: "mai.hearts") {
                var refused = Set<String>()
                while let self, !Task.isCancelled, self.activeProviderKind == kind,
                      let heart = self.memory.unsentHearts(for: kind).first(where: { !refused.contains($0.track.id) }) {
                    do {
                        // Without an account they stay in Mai, ready for when there is one.
                        guard try await provider.setLiked(heart.isLoved, track: heart.track) == .saved else { break }
                        self.memory.markHeartSent(heart.track, isLoved: heart.isLoved)
                    } catch is URLError {
                        break
                    } catch {
                        // One song the account won't take can't hold up the rest.
                        refused.insert(heart.track.id)
                    }
                }
            }
            self?.heartSync = nil
        }
    }

    func waitForHearts() async { await heartSync?.value }

    // MARK: - Conversation

    private func beginConversation() {
        conversationEnd?.cancel()
        lingers = false
        conversation = Conversation()
    }

    private func endConversation() {
        guard !isMidway else { return }
        conversationEnd?.cancel()
        guard conversation != nil else { return }
        guard lingers, let reply = conversation?.reply else { conversation = nil; return }
        lingers = false
        conversationEnd = Task { [weak self] in
            // Long enough to read at an easy pace.
            try? await Task.sleep(for: .seconds(1 + 0.22 * Double(VoiceActivity.words(reply).count)))
            if !Task.isCancelled { self?.conversation = nil }
        }
    }

    /// Answer on screen without talking over the song.
    private func answer(_ text: String) {
        let text = DJLine.tidy(text)
        if conversation?.isKept == true { history.note { $0.reply = text } }
        conversation?.reply = text
        voice.begin(text)
        voice.follow(SpeechProgress(level: 0, fraction: 1))
        lingers = true
    }

    private func acknowledge(_ text: String) {
        answer(text)
        restorePreInterruptState()
    }

    /// Say it, or only show it when Mai isn't meant to talk over the music.
    private func reply(_ text: String, gen: UInt64) async {
        let text = text.replacing(" christmas", with: " Christmas")
        guard settings.talksBetweenSongs, DJLine.isSpeakable(text) else { return acknowledge(text) }
        await speakWithDucking(text, gen: gen)
        if isCurrent(gen) { restorePreInterruptState() }
    }

    private func performProviderSwitch(to newKind: MusicProviderKind) {
        guard newKind != activeProviderKind, sources.supports(newKind) else { return }
        endPlaybackSession()
        activeProviderKind = newKind
        settings.musicProvider = newKind
        Task { [provider = activeProvider, isPrivate = memory.isPrivate] in await provider.setPrivate(isPrivate) }
    }

    private func endPlaybackSession() {
        cancelOrders()
        cancelStop()
        endGame()
        later?.cancel()
        kitchenTimer?.cancel()
        (timerEnds, plannedAt, promise, endless) = (nil, nil, nil, [])
        repeatsSong = false
        diary.finish(.stopped)
        requestedIDs.removeAll()
        requestedEnd = nil
        found = nil
        let outgoing = activeProvider
        invalidateActions()
        let wasListening = state == .listening
        let wasExternal = service.hasOwnPlayer
        let shouldStop = !wasExternal || currentTrack != nil || state != .idle
        catalogGeneration &+= 1
        requestDraft = ""
        recentHistory.removeAll()
        activeDirection = nil
        direction = nil
        styleCorrections.removeAll()
        limits = ListeningLimits()
        topicShelf = nil
        earlier = nil
        history.clear()
        connectedHistory.clear()
        privatePlayback = false
        cachedLibrary = nil
        pendingSetTransition = nil
        discoveryTrackIDs.removeAll()
        errorClearTask?.cancel()
        lastError = nil
        lyricsTask?.cancel()
        needsDeferredLyrics = false
        isLoadingLyrics = false
        currentLyrics = nil
        bufferingTask?.cancel()
        isBuffering = false
        lastFailedRefillAt = nil
        multimodalContext.stopMonitoring()
        monitorTask?.cancel()
        monitorTask = nil
        currentTrack = nil
        needsStreamRestart = false
        upcomingQueue = []
        trackStartedAt = nil
        maxElapsedForCurrentTrack = 0
        tracksSinceLastSpoke = 2
        consecutiveRemotePausedPolls = 0
        elapsedSeconds = 0
        durationSeconds = 0
        state = .idle
        isListeningKeyboardMode = false
        isMicrophoneLive = false
        conversation = nil
        heartSync?.cancel()
        voice.level = 0
        syncNowPlayingCenter(force: true)

        // A quick Play can supersede other actions, but it must never cancel
        // the outgoing provider's stop or let that stop run after a new start.
        let previous = providerStop
        let gen = actionGeneration
        providerStop = Task { @MainActor in
            await previous?.value
            if wasListening { await speechInput.cancel() }
            await stopAllVoiceOutput()
            if wasListening { audioDirector.restoreSessionAfterListening() }
            else if audioDirector.isDucking { audioDirector.setDucking(false) }
            if shouldStop { await outgoing.stop() }
            audioDirector.setExternalKeepAlive(active: false)
            audioDirector.player = service.player
            if actionGeneration == gen { providerStop = nil }
        }
    }

    // MARK: - Voice & Keyboard Steering

    private func beginVoiceSteer(held: Bool, gen: UInt64) async {
        // Answer the touch before the slower work of opening the microphone.
        haptic(.medium)
        closingRequest = nil
        isListeningKeyboardMode = false
        isMicrophoneLive = false
        voice.level = 0
        beginConversation()
        state = .listening
        Task.detached(priority: .userInitiated) { [onDeviceAgent] in onDeviceAgent.prewarm() }

        await speechInput.cancel()
        await stopAllVoiceOutput()
        guard isCurrent(gen) else { return }
        if !service.hasOwnPlayer {
            audioDirector.setDucking(true)
        } else if service.player == .beside, preInterruptState == .playing {
            // It can't get quieter, only quiet. Juju hears better that way, too.
            try? await activeProvider.pause()
            resumesAfterTalking = true
        }
        await audioDirector.configureSessionForListening()
        guard isCurrent(gen) else { return }

        do {
            try await speechInput.start(hints: speechHints(), endsOnSilence: !held) { [weak self] event in
                guard let self, self.actionGeneration == gen, self.state == .listening else { return }
                switch event {
                case .ready: self.isMicrophoneLive = true
                case .level(let level): self.voice.level = level
                case .heard(let words): self.conversation?.request = words
                case .ended: self.send(.finishVoiceSteer)
                }
            }
        } catch {
            guard isCurrent(gen) else { return }
            // Say why before offering the keyboard instead.
            audioDirector.restoreSessionAfterListening()
            showNotice((error as? MaiError)?.errorDescription ?? "The microphone isn’t available. You can type instead.")
            isListeningKeyboardMode = true
        }
    }

    /// Names this listener is likely to say. Most aren't in a dictionary.
    private func speechHints() -> [String] {
        let library = (cachedLibrary?.liked ?? []) + (cachedLibrary?.recent ?? [])
        let near = [currentTrack].compactMap { $0 } + upcomingQueue
        let loved = Array(likedSongs.prefix(30))
        return SpokenHints.make(near: near, loved: loved, recent: recentHistory + library,
                                familiar: LocalHeuristicAgent.familiarArtists)
    }

    private func toggleKeyboardSteerMode(gen: UInt64) async {
        if state == .listening, isListeningKeyboardMode {
            await beginVoiceSteer(held: false, gen: gen)
            return
        }
        let wasSpeaking = state == .speaking, wasRecording = state == .listening
        closingRequest = nil
        beginConversation()
        isListeningKeyboardMode = true
        isMicrophoneLive = false
        voice.level = 0
        state = .listening
        if wasSpeaking { await stopAllVoiceOutput() }
        if wasRecording { await speechInput.cancel() }
        guard isCurrent(gen) else { return }
        if wasRecording { audioDirector.restoreSessionAfterListening() }
        if resumesAfterTalking {
            resumesAfterTalking = false
            try? await activeProvider.resume()
        }
        if !service.hasOwnPlayer { audioDirector.setDucking(true) }
    }

    private func finishVoiceSteer(gen: UInt64) async {
        guard state == .listening else { return }
        if closingRequest == nil { haptic(.light) }
        isMicrophoneLive = false
        voice.level = 0
        let closing = closingRequest ?? Task { await speechInput.finish() }
        closingRequest = closing
        let transcript = await closing.value
        guard isCurrent(gen) else { return }
        closingRequest = nil
        isListeningKeyboardMode = false
        audioDirector.restoreSessionAfterListening()

        guard !transcript.isEmpty else {
            acknowledge("I didn’t catch that.")
            return
        }
        // Nobody sits in silence while Juju thinks for long.
        if resumesAfterTalking {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(2.5))
                guard let self, isCurrent(gen), state == .thinking, resumesAfterTalking else { return }
                resumesAfterTalking = false
                try? await activeProvider.resume()
            }
        }
        await submitSteeringUtterance(transcript, gen: gen)
    }

    private func cancelVoiceSteer() async {
        isMicrophoneLive = false
        await speechInput.cancel()
        guard !Task.isCancelled else { return }
        isListeningKeyboardMode = false
        audioDirector.restoreSessionAfterListening()
        restorePreInterruptState()
    }

    private func submitSteeringUtterance(_ utterance: String, suggestion: Track? = nil, gen: UInt64) async {
        guard isCurrent(gen) else { return }
        let said = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmed = Phrase.withoutName(said), isTyped = isListeningKeyboardMode
        guard !trimmed.isEmpty else {
            if state == .listening { await cancelVoiceSteer() }
            return
        }
        #if DEBUG
        audioDirector.beginPlaybackMeasurement()
        #endif
        if state == .speaking {
            await stopAllVoiceOutput()
            guard isCurrent(gen) else { return }
        }
        await speechInput.cancel()
        guard isCurrent(gen) else { return }
        isListeningKeyboardMode = false
        isMicrophoneLive = false
        audioDirector.restoreSessionAfterListening()
        voice.level = 0
        conversation?.request = said

        lastError = nil
        if let suggestion {
            state = .thinking
            let indexed = await catalog.recording(id: suggestion.id, provider: activeProviderKind)
            guard isCurrent(gen) else { return }
            if let indexed, indexed.provider == suggestion.provider, indexed.uri == suggestion.uri {
                await playRecording(indexed, queue: false, check: .suggestion(indexed, query: trimmed), gen: gen)
            } else {
                surfaceError("That suggestion is no longer available.")
                restorePreInterruptState()
            }
            return
        }

        (wantedEnd, wantedSongs, wantedSize, promise, preface) = (nil, nil, nil, nil, nil)
        if let care = Care(trimmed) { return await look(after: care, said: trimmed, isTyped: isTyped, gen: gen) }
        if let request = Phrase.privateRequest(trimmed) {
            changePrivacy(true)
            return await take(HeartCommand(request) == nil ? request : trimmed, isTyped: isTyped, gen: gen)
        }
        if Phrase.privacy(trimmed) == true { changePrivacy(true) }
        if asksCloud, let cloud = cloudAgent as? CloudAPIAgent {
            if await connectedRequest(trimmed, using: cloud, gen: gen) { return }
            guard isCurrent(gen) else { return }
            // Discard the whole draft on failure. Never submit the fallback to a second cloud model.
            return await Self.$localTurn.withValue(true) { await take(trimmed, isTyped: isTyped, gen: gen) }
        }
        await take(trimmed, isTyped: isTyped, gen: gen)
    }

    /// One Pi session per listener request. Buttons and locally resolved subrequests never re-enter it.
    private func connectedRequest(_ said: String, using cloud: CloudAPIAgent, gen: UInt64) async -> Bool {
        state = .thinking
        conversation?.doing = "Thinking"
        #if DEBUG
        agentSteps = []
        #endif
        let context = makeContext(library: ([], [])), tools = makeTools(), scene = connectedScene()
        draft = Draft(said: said, before: upcomingQueue, isTrusted: true, queue: upcomingQueue, connected: true)
        let complete = await withTaskGroup(of: Bool.self) { group in
            group.addTask { [weak self] in
                do {
                    try await cloud.work(on: said, scene: scene, context: context, tools: tools) { [weak self] tool in
                        guard let self, self.isCurrent(gen) else { throw CancellationError() }
                        return try await Filling.$isOn.withValue(true) { try await self.use(tool) }
                    }
                    return true
                } catch { return false }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(60))
                return false
            }
            defer { group.cancelAll() }
            return await group.next() == true
        }
        guard isCurrent(gen) else { return true }
        let result = draft
        draft = nil
        guard complete, let done = result else { return false }
        if done.actions.contains(where: { $0.action == .privateOff }) {
            acknowledge("Use the private session switch to change that.")
            return true
        }
        if done.actions.contains(where: { $0.action == .privateOn }) {
            changePrivacy(true)
            await reply("Okay, this stays between us. I won’t remember any of it.", gen: gen)
            return true
        }
        if needsAccess, done.startsMusic(with: limits) {
            let selection = Selection(done.first) { app, gen in await app.commit(done, gen: gen) }
            guard await bridgeReady(for: .selection(selection), gen: gen) else { return true }
        }
        await commit(done, gen: gen)
        return true
    }

    private func commit(_ done: Draft, gen: UInt64) async {
        let said = done.said
        connectedHistory.begin(said)
        if done.hasFound == false, let kept = done.gone.first {
            history.begin(said)
            await reply("I couldn’t find that, so \(done.gone.count == 1 ? kept.plainTitle + " stays" : "everything stays as it is").", gen: gen)
            return
        }
        guard done.isChanged else {
            // A completed cloud turn can have only rejected picks. Never play the request as a title.
            acknowledge(done.hasFound == false ? "I couldn’t find that." : "I’m not sure what to change.")
            return
        }
        if !done.lines.isEmpty || done.start != nil || done.first != nil || !done.commands.isEmpty {
            history.begin(said)
            for name in done.exclusions { memory.leaveOut(name, until: Date() + 3 * 3600) }
            await apply(done, gen: gen)
        }
        let actions = done.actions
        for (index, step) in actions.enumerated() {
            guard isCurrent(gen) else { return }
            isMidway = index < actions.count - 1
            await perform(step.action, step.value, said: said, gen: gen)
            if isCurrent(gen) { isMidway = false }
        }
        if let answer = done.answer, done.calls.count == 1, isCurrent(gen) {
            history.begin(said)
            await deliver(answer, gen: gen)
        }
    }

    private func connectedScene() -> String {
        var lines: [String] = []
        connectedHistory.trim()
        for turn in connectedHistory.exchanges.suffix(4) {
            lines.append("Earlier listener: \(turn.said)")
            if service.terms.models, let reply = turn.reply { lines.append("Your answer: \(reply)") }
        }
        if currentTrack != nil {
            lines.append(preInterruptState == .paused ? "Music is paused." : "Music is playing.")
            lines.append("Queue: \(upcomingQueue.count) songs.")
        }
        return lines.joined(separator: "\n")
    }

    /// Resolve queue operations against the draft. Everything else waits for the model to finish.
    private func stage(_ action: DJAction, _ value: String, in work: Draft) async throws -> String {
        guard value.count <= 320 else { return "Use a shorter value." }
        switch action {
        case .add, .addNext, .spread:
            if action == .addNext, SongRequest("queue " + value) != nil {
                draft?.actions.append(DJStep(action: action, value: value))
                return "Ready."
            }
            if value == "current artist", let artist = currentTrack?.leadArtist {
                draft?.actions.append(DJStep(action: .addNext, value: artist))
                return "Ready."
            }
            let name = Amount.cut(from: value).replacing(#/^(?i)(?:some |more |another |extra |of |by |songs? |sange |af |med |tilføj |\d+ )+/#, with: "")
            let place: QueueTool.Place = action == .addNext ? .next : action == .spread ? .spread : .end
            return try await carry(out: .add(name, howMuch: value, place))
        case .remove, .swap:
            let parts = value.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == (action == .swap ? 2 : 1), !parts.contains("") else { return "Specify a target and, for swap, its replacement." }
            let target = parts[0]
            let positions = QueueTool.places(in: target, among: work.queue) ?? []
            let named = QueueTool.named(in: target, among: work.queue)
            let current = [currentTrack].compactMap { $0 }
            let gone = named.isEmpty ? positions.compactMap { work.queue.indices.contains($0-1) ? work.queue[$0-1] : nil } : named
            let replaceCurrent = action == .swap && gone.isEmpty && !QueueTool.named(in: target, among: current).isEmpty
            guard !gone.isEmpty || replaceCurrent else { return "No match in the queue." }
            if !service.terms.models {
                let grounded = named.isEmpty && !replaceCurrent
                    ? QueueTool.places(in: work.said, among: work.queue) == positions
                    : SongTitle.fold(work.said).contains(SongTitle.fold(target))
                guard grounded else { return "That target wasn’t requested." }
                if action == .swap, !Self.isSaid(parts[1], in: work.said) { return "Use the replacement they named." }
            }
            let index = work.queue.firstIndex(where: gone.contains) ?? 0
            draft?.gone += replaceCurrent ? current : gone
            draft?.queue.removeAll(where: gone.contains)
            if action == .swap { draft?.gap = (index + 1, max(1, gone.count)) }
            if !gone.isEmpty { draft?.lines.append(DJLine.removed(gone)) }
            if let artist = QueueTool.artist(leavingIn: target, with: named) { draft?.exclusions.append(artist) }
            guard action == .swap, let next = draft else { return "Ready, \(gone.count) removed." }
            return await add(parts[1], .songs(max(1, gone.count)), at: .before(index + 1), to: next)
        case .play:
            guard !value.isEmpty else { return "Name the music to play." }
            return try await carry(out: .play(Amount.cut(from: value), howMuch: value))
        case .pause, .skip, .previous, .resume, .louder, .quieter, .restart:
            guard value.isEmpty else { return "Use player for a time or amount." }
        case .player:
            guard PlayerCommand(value: value) != nil else { return "Unknown player command." }
        case .savePlaylist:
            // A model proposal alone cannot authorize a write to the listener’s account.
            let words = Direction.plain(work.said)
            guard SmallTalk.savesQueue(work.said), Set(words).isDisjoint(with: ["dont", "never", "not", "ikke"]),
                  value.isEmpty || work.said.localizedCaseInsensitiveContains(value) else {
                return "Ask the listener to request saving this playlist and give its name."
            }
        case .remember, .forget, .unlearn, .block, .allow, .exclude:
            guard !value.isEmpty || [.forget, .block, .exclude].contains(action) else { return "Name what you mean." }
            let words = SongTitle.fold(work.said), target = SongTitle.fold(value)
            if !value.isEmpty, value != "song", target.isEmpty || !words.contains(target) {
                return "Use only the listener’s own words."
            }
            if action != .remember, !target.isEmpty, words == target {
                return "A name alone is not permission to change a preference."
            }
        default: break
        }
        draft?.actions.append(DJStep(action: action, value: value))
        return "Ready."
    }

    private func perform(_ action: DJAction, _ value: String, said: String, gen: UInt64) async {
        guard isCurrent(gen) else { return }
        let missing = "I couldn’t find that."
        switch action {
        case .skip, .previous, .restart, .pause, .resume, .louder, .quieter, .player:
            let command: PlayerCommand? = switch action {
            case .skip: .next
            case .previous: .back(1)
            case .restart: .jump(to: 0)
            case .pause: .pause
            case .resume: .resume
            case .louder: .volume(up: true)
            case .quieter: .volume(up: false)
            default: PlayerCommand(value: value)
            }
            guard let command else { return acknowledge("I can’t do that with the player.") }
            if currentTrack == nil {
                if case .stopAfter(let songs) = command { wantedSongs = songs }
                else if command != .resume { return acknowledge("Nothing’s playing yet.") }
                history.begin(said)
                return await startMix(gen: gen)
            }
            _ = await carryOut(command, said: said, gen: gen)
        case .privateOn, .privateOff:
            changePrivacy(action == .privateOn)
            await reply(memory.isPrivate ? "Okay, this stays between us. I won’t remember any of it." : "Okay, I’m taking notes again.", gen: gen)
        case .about:
            history.begin(said)
            if value == "next" {
                return await reply(upcomingQueue.first.map { "Next up is \($0.plainTitle), by \($0.artist)." } ?? "I haven’t picked the next one yet.", gen: gen)
            }
            if value == "previous", let songBefore { return await reply("That was \(songBefore.plainTitle), by \(songBefore.artist).", gen: gen) }
            guard let song = currentTrack else { return await reply("Nothing’s playing right now.", gen: gen) }
            if value == "title" { return await reply(DJLine.name(song), gen: gen) }
            if value == "reason" { return await reply(reason(for: song), gen: gen) }
            if let question = CreditQuestion(field: value) { return await answer(question, about: song, gen: gen) }
            guard let field = SongQuestion(rawValue: value) else { return await reply("I don’t know that one.", gen: gen) }
            let facts = knowledge.facts(for: song)
            var albumYear: Int?
            if field == .year || field == .story, facts?.year ?? song.releaseYear == nil, let album = song.album {
                let record = (try? await activeProvider.fetchAlbum("\(album) \(song.leadArtist)"))?.first
                guard isCurrent(gen) else { return }
                if let record, NamedMusic.isAlbum(record.album ?? "", by: record.artist, named: album, artist: song.leadArtist) { albumYear = record.releaseYear }
            }
            await reply(field.answer(about: song, facts: facts, albumYear: albumYear), gen: gen)
        case .chat: await chat(SmallTalk(rawValue: value) ?? .misheard, said: said, gen: gen)
        case .question:
            history.begin(said)
            await reply("I don’t know that one, and I won’t make it up.", gen: gen)
        case .app:
            guard let setting = SettingCommand(value: value) else { return acknowledge("I can’t change that setting.") }
            await carryOut(setting, said: said, gen: gen)
        case .likeSong, .unlikeSong, .dislike:
            guard currentTrack != nil else { return acknowledge("Play something first.") }
            history.begin(said)
            if value == "previous", action == .unlikeSong, let songBefore {
                removeHeart(songBefore)
                return acknowledge("Took \(songBefore.plainTitle) off your liked songs.")
            }
            if action != .dislike || isCurrentTrackLoved { setCurrentTrackLoved(action == .likeSong) }
            if action == .dislike { return await skipAndPivot(gen: gen) }
            acknowledge(action == .likeSong ? "Added to your liked songs." : "Taken off your liked songs.")
        case .block, .exclude:
            let target: Exclusion.Target = value == "song" ? .song : value.isEmpty ? .artist : .named(value)
            if !(await carryOut(Exclusion(target: target, isForNow: action == .exclude), said: said, gen: gen)) { acknowledge("Tell me which artist.") }
        case .remember:
            history.begin(said)
            let saved = memory.addPreference(value)
            noted = saved.map { ($0, Date()) }
            await reply(saved == nil ? "This is a private session, so I won’t write that down." : "I’ll remember that.", gen: gen)
        case .forget, .allow, .unlearn:
            if value.isEmpty {
                if !(await takeBack(said, requested: true, gen: gen)) { acknowledge("There’s nothing to take back.") }
                return
            }
            let command: MemoryCommand = action == .allow ? .allow(value) : action == .unlearn ? .unlearn(value) : .forget(value, .said)
            if !(await carryOut(command, said: said, gen: gen)) { acknowledge("I hadn’t written that down.") }
        case .undo:
            if await takeBack(said, requested: true, gen: gen) { return }
            history.begin(said)
            if let plannedAt, Date().timeIntervalSince(plannedAt) < 90 {
                later?.cancel()
                self.plannedAt = nil
                return await reply("Okay, forget I said it.", gen: gen)
            }
            await goBack(gen: gen)
        case .playLiked:
            let first = value.isEmpty ? nil : likedSongs.first { SongRequest.likeness($0.plainTitle, value) >= 0.75 }
            history.begin(said)
            guard value.isEmpty || first != nil else { return await reply("I can’t find that one among your liked songs.", gen: gen) }
            await playLiked(from: first, gen: gen)
        case .history:
            history.begin(said)
            guard let intent = RecallIntent.parse(value, showingResults: found != nil) ?? RecallIntent.parse("what was that " + value) else { return await reply("That’s not in what I’ve kept.", gen: gen) }
            await recall(intent, gen: gen)
        case .playHistory:
            guard let past = PastSongs("play what I listened to " + value) ?? PastSongs(value) else { return acknowledge(missing) }
            history.begin(said)
            await play(past, gen: gen)
        case .game:
            if value == "stop" {
                endGame()
                await reply("Good game.", gen: gen)
                if isCurrent(gen), state == .paused { await explicitPlay(gen: gen) }
            } else if let game = PartyGame(rawValue: value) { await start(game, said: said, gen: gen) }
            else { acknowledge("Which game?") }
        case .schedule:
            guard let wanted = Later(value) else { return acknowledge("I need a time and the music to play.") }
            let line = plan(wanted)
            guard let now = wanted.now else { return await reply("Okay. " + line, gen: gen) }
            promise = line
            await playMusic(now, said: said, gen: gen)
        case .timed:
            guard let timed = TimedRequest(value) ?? TimedRequest("play " + value) else { return acknowledge("When should I stop?") }
            let line = DJLine.ending(timed.end)
            if timed.music == nil, currentTrack != nil {
                stop(at: timed.date())
                await reply("Okay. " + line, gen: gen)
                if isCurrent(gen), state == .paused { await explicitPlay(gen: gen) }
                return
            }
            wantedEnd = (timed.date(), line)
            if let music = timed.music { await playMusic(music, said: said, gen: gen) }
            else { await startMix(gen: gen) }
        case .limits:
            guard let change = limits.hear(value) else { return acknowledge("I couldn’t set that limit.") }
            await setLimits(change, said: said, gen: gen)
        case .adjust:
            guard let steer = Direction.understand(value) ?? Direction.gist(of: value) else { return acknowledge("How should it change?") }
            history.begin(said)
            await self.steer(to: direction?.following(steer) ?? Direction(steer), change: steer.change, gen: gen)
        case .dreamMix:
            history.begin(said)
            await playDream(gen: gen)
        case .savePlaylist:
            guard let currentTrack else { return acknowledge("Play something first, and I’ll save it.") }
            let songs = [currentTrack] + upcomingQueue
            let name = SmallTalk.playlistName(in: said) ?? (value.isEmpty ? "Juju" : value)
            let saved = try? await activeProvider.savePlaylist(name, of: songs)
            guard isCurrent(gen) else { return }
            await reply(saved == true ? "It’s in \(service.name) as “\(name)”, \(songs.count == 1 ? "one song" : "\(songs.count) songs")." : "I couldn’t save that playlist.", gen: gen)
        case .mix:
            history.begin(said)
            await startMix(gen: gen)
        case .surprise:
            history.begin(said)
            guard await bridgeReady(for: .request(said), gen: gen) else { return }
            do {
                var plan = try await curatePlan(reason: .discoverFresh)
                plan.spokenIntro = DJLine.opener(mood: nil, reason: .discoverFresh)
                guard isCurrent(gen) else { return }
                await applyPlan(plan, userRequested: true, gen: gen)
            } catch { if isCurrent(gen) { surfaceError(error.localizedDescription); restorePreInterruptState() } }
        case .playSimilar:
            if value.isEmpty, let cur = currentTrack { return await similar(to: cur, said: said, gen: gen) }
            if !(await play(songsLike: value, said: said, gen: gen)) { acknowledge(missing) }
        case .playArtist:
            history.begin(said)
            if !(await play(byArtist: value, gen: gen)) { acknowledge(missing) }
        case .playAlbum:
            let parts = value.components(separatedBy: " by ")
            let title = value.isEmpty ? currentTrack?.album : parts.first
            let artist = value.isEmpty ? currentTrack?.leadArtist : parts.count > 1 ? parts.last : nil
            history.begin(said)
            guard let title, await playAlbum(title, by: artist, gen: gen) else { return acknowledge(missing) }
        case .latest:
            let latest = NamedMusic.latest(in: "play the latest " + value) ?? NamedMusic.Latest(artist: value, kind: .any, isCertain: true)
            history.begin(said)
            if !(await play(latest, gen: gen)) { acknowledge(missing) }
        case .identify, .playLyrics:
            let clue = SongClue(line: value, play: action == .playLyrics)
            if !(await solve(clue, utterance: said, gen: gen)) { await reply("I can’t place that one. Do you remember any of the words?", gen: gen) }
        case .playYears:
            if let year = Years.unsaid(in: "music from the " + value) {
                asked = year.request
                return await reply("Which year were you born?", gen: gen)
            }
            let words = asked?(value) ?? value
            asked = nil
            guard let years = Years(words) ?? Years("music from " + words), await play(years, said: said, gen: gen) else { return acknowledge(missing) }
        case .playSequence:
            if let list = SongList("play these songs: " + value), await play(list, said: said, gen: gen) { return }
            if let turns = TakingTurns(value), await play(turns, said: said, gen: gen) { return }
            if let parts = TwoParts(value), await play(parts, said: said, gen: gen) { return }
            if let decades = Decades(value), await play(decades, said: said, gen: gen) { return }
            if let set = await set(inParts: value), isCurrent(gen) {
                history.begin(said)
                return await applyPlan(set, userRequested: true, gen: gen)
            }
            acknowledge(missing)
        case .play: await playMusic(value, said: said, gen: gen)
        case .addNext:
            history.begin(said)
            if let named = SongRequest("queue " + value) { return await resolveRecording(named, utterance: said, gen: gen) }
            await queueMore(by: value, gen: gen)
        case .add, .spread, .remove, .swap: break // Applied to the draft.
        }
    }

    /// Resolve a music description, always within the model's choice to play.
    private func playMusic(_ query: String, said: String, gen: UInt64) async {
        state = .thinking
        exceptTitle = nil
        var name = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return acknowledge("What should I play?") }
        if let except = Except(name), leaveOut(except) { name = except.wish }
        let request = "play " + name
        if let edition = EditionRequest(request), await play(edition, said: said, gen: gen) { return }
        if let named = SongRequest(request) {
            return await resolveRecording(named, utterance: said, gen: gen)
        }
        guard await bridgeReady(for: .request(said), gen: gen) else { return }
        if let title = NamedMusic.doubleMeaning(in: name), await playKnown(title, utterance: said, gen: gen) { return }
        if let ceremony = Ceremony(name), await play(ceremony, said: said, gen: gen) { return }
        if let occasion = Occasion(name) ?? Occasion("music for " + name), await play(occasion, said: said, gen: gen) { return }
        guard isCurrent(gen) else { return }
        if let place = Places.wish(in: name) ?? Tempo.wish(in: name) { name = place }
        if let steer = Direction.understand(name) ?? Direction.understand(request), !steer.isEmpty {
            return await self.steer(to: Direction(steer), change: nil, gen: gen)
        }
        if NamedMusic.isArtist(name), await play(byArtist: name, gen: gen) { return }
        if SongLibrary.shared.isTitle(name), await playKnown(name, utterance: said, gen: gen) { return }
        guard isCurrent(gen) else { return }
        if let topic = Topic(name) ?? Topic(named: name), let songs = await songs(about: topic), isCurrent(gen) {
            return await play(songs, about: topic, gen: gen)
        }
        guard isCurrent(gen) else { return }
        if let gist = Direction.gist(of: name), !gist.isEmpty { return await steer(to: Direction(gist), change: nil, gen: gen) }
        if await playNamed(name, gen: gen) { return }
        if isCurrent(gen) { await reply("I couldn’t find that.", gen: gen) }
    }

    private func setLimits(_ change: ListeningLimits.Change, said: String, local: Bool? = nil, gen: UInt64) async {
        guard limits.active else { return await reply(change.reply, gen: gen) }
        history.begin(said)
        earlier = nil
        spareSongs = []
        let previous = direction
        // What's on may finish, unless it's the very thing they don't want to hear.
        if let song = currentTrack, change.music == nil, change.artist == nil, !limits.forbids(song) {
            upcomingQueue = limits.filter(upcomingQueue, knowledge: knowledge, after: [song])
            await rearranged(gen: gen)
            guard isCurrent(gen) else { return }
            return await reply(change.reply, gen: gen)
        }
        if currentTrack != nil {
            await setRepeat(false)
            guard isCurrent(gen) else { return }
            await stopCurrentRecording(gen: gen, continuePlaying: false)
            guard isCurrent(gen) else { return }
            preInterruptState = .idle
        }
        if let music = change.music {
            if let local { return await take(music, isTyped: local, gen: gen) }
            return await playMusic(music, said: said, gen: gen)
        }
        guard await bridgeReady(for: .request(said), gen: gen) else { return }
        if let name = change.artist {
            if !(await play(byArtist: name, gen: gen)), isCurrent(gen) { acknowledge("I couldn’t find another song by that artist.") }
            return
        }
        state = .thinking
        let scene = await buildContext()
        guard isCurrent(gen) else { return }
        let plan = try? await dj.planNextSet(reason: .autonomous, context: scene, tools: makeTools())
        guard isCurrent(gen) else { return }
        guard var selected = plan else { return acknowledge("I couldn’t find songs that fit your limits.") }
        selected.spokenIntro = change.reply
        await applyPlan(selected, userRequested: true, heading: previous ?? Direction(), gen: gen)
    }

    /// One wish at a time, from words with a single meaning to those that need a closer look.
    private func take(_ words: String, isTyped: Bool, gen: UInt64) async {
        var trimmed = words
        if let care = Care(trimmed) { return await look(after: care, said: trimmed, isTyped: isTyped, gen: gen) }
        if let pictured = Emoji.words(in: trimmed, isPlaying: currentTrack != nil) { trimmed = pictured }
        // “[inaudible]” is what dictation makes of a passing car.
        guard trimmed.replacing(#/\[[^\]]*\]|\([^)]*\)/#, with: "").contains(where: { $0.isLetter || $0.isNumber }) else { return acknowledge("I didn’t catch that.") }
        // “Some Billie Eilish, maybe?”
        trimmed = trimmed.replacing(#/(?i),? (?:maybe|perhaps|or something(?: like that)?|or whatever|måske|eller noget|eller sådan noget)\s*[?.!]*$/#, with: "")
        // “Which year were you born?” – “91.”
        if let complete = asked?(trimmed) { trimmed = complete }
        asked = nil
        if await takeBack(trimmed, gen: gen) { return }
        let isWhole = Years.isForSomebody(trimmed) || Occasion.isForChild(trimmed)
        if !isWhole, let point = Compound.point(of: trimmed) { trimmed = point }
        // “Why are you playing this, I asked for jazz.”
        if let match = trimmed.wholeMatch(of: /(?i)(?:why (?:are you playing|did you play|is this)|what(?:['’]s| is) this|hvorfor spiller du|hvad er det her)\b.*?[,.?!]? (?:but |men )?(?:i|we|jeg|vi) (?:asked for|asked you for|said|wanted|bad om|sagde|ville have) (.{2,60})/) { trimmed = "play " + String(match.1) }
        if let request = Phrase.unremembered(trimmed) {
            changePrivacy(true)
            trimmed = request
        }
        if let change = limits.hear(trimmed) {
            return await setLimits(change, said: trimmed, local: isTyped, gen: gen)
        }
        if !isWhole, let parts = Compound.parts(of: trimmed) {
            isMidway = true
            defer { isMidway = false }
            for part in parts.dropLast() {
                await take(part, isTyped: isTyped, gen: gen)
                guard isCurrent(gen) else { return }
            }
            isMidway = false
            return await take(parts[parts.count - 1], isTyped: isTyped, gen: gen)
        }
        let plain = Direction.plain(trimmed).joined(separator: " ")
        if Phrase.dance.matches(plain) { return await show(.dance, gen: gen) }
        if game != nil, PartyGame.over.matches(plain) {
            endGame()
            history.begin(trimmed)
            await reply("Good game.", gen: gen)
            if isCurrent(gen), state == .paused { await explicitPlay(gen: gen) }
            return
        }
        if let wanted = PartyGame(trimmed) { return await start(wanted, said: trimmed, gen: gen) }
        // Stop, seek and the like have one right answer.
        if let command = PlayerCommand(trimmed), !isAboutLength(command, said: plain) {
            if case .stopAfter(let songs) = command, currentTrack == nil {
                wantedSongs = songs
                trimmed = "play my mix"
            } else if currentTrack == nil, case .timer(let seconds) = command {
                // It can only ring while something plays.
                promise = setTimer(for: seconds, said: trimmed)
                trimmed = "play my mix"
            } else if currentTrack == nil, command == .resume || command == .next {
                trimmed = "play my mix"
            } else if currentTrack == nil {
                return acknowledge("Nothing’s playing yet.")
            } else if await carryOut(command, said: trimmed, gen: gen) { return }
        }
        if let command = MemoryCommand(trimmed), await carryOut(command, said: trimmed, gen: gen) { return }
        guard isCurrent(gen) else { return }
        if let setting = SettingCommand(trimmed) { return await carryOut(setting, said: trimmed, gen: gen) }
        if let exclusion = Exclusion(trimmed), await carryOut(exclusion, said: trimmed, gen: gen) { return }
        if let talk = SmallTalk(trimmed) {
            guard talk == .child else { return await chat(talk, said: trimmed, gen: gen) }
            trimmed = "play happy pop"
        }
        if currentTrack == nil, history.exchanges.isEmpty, plain.wholeMatch(of: /(?:play |give me |spil |giv mig )?(?:some |noget )?(?:more|songs|music|something|mere|musik|noget)? ?(?:like|som) (?:this|that|it|this one|that one|this song|det her|den her|den|det)/) != nil {
            history.begin(trimmed)
            return await reply("Nothing’s playing yet. Name a song or an artist, and I’ll take it from there.", gen: gen)
        }
        if currentTrack == nil, ["yes", "yeah", "yep", "sure", "ok", "okay", "ja", "jep", "jo", "jo tak", "ja tak"].contains(plain) { return await chat(.yes, said: trimmed, gen: gen) }
        exceptTitle = nil
        // “Thirty more, but nothing by Donna Summer”
        if QueueTool.concerns(trimmed), let except = Except(trimmed), leaveOut(except) { trimmed = except.wish }
        // “Start calm and end with dancing” has an order that a small model loses.
        if !isAfterAgent, QueueTool.concerns(trimmed) || QueueTool.wantsLess(trimmed, of: upcomingQueue), !SetPlan.hasParts(trimmed) || SetPlan.isEdit(trimmed), await letAgent(handle: trimmed, gen: gen) { return }
        guard isCurrent(gen) else { return }
        // “Something calm now, and in half an hour something for the party.”
        if let wanted = Later(trimmed) {
            let line = plan(wanted)
            guard let now = wanted.now else {
                history.begin(trimmed)
                await reply("Okay. " + line, gen: gen)
                return
            }
            (promise, trimmed) = (line, now)
        }
        // “Something Italian, eleven minutes for the pasta.”
        if let timed = TimedRequest(trimmed) {
            let line = DJLine.ending(timed.end)
            if timed.music == nil, currentTrack != nil {
                history.begin(trimmed)
                stop(at: timed.date())
                await reply("Okay. " + line, gen: gen)
                if isCurrent(gen), state == .paused { await explicitPlay(gen: gen) }
                return
            }
            // Retry the whole local request before taking the time limit out of it.
            if needsAccess {
                let request = trimmed
                let selection = Selection(nil) { app, gen in await app.take(request, isTyped: isTyped, gen: gen) }
                guard await bridgeReady(for: .selection(selection), gen: gen) else { return }
            }
            wantedEnd = (timed.date(), line)
            let hasKids = !Set(Direction.plain(trimmed)).isDisjoint(with: ["kids", "kid", "baby", "children", "daughter", "son", "børnene", "babyen", "datter", "søn", "barnet"])
            trimmed = timed.music ?? (timed.end == .asleep ? hasKids ? "lullabies" : "calm music" : "play my mix")
        }
        // “90s Danish pop, but nothing by Aqua”
        exceptTitle = nil
        // “A bit of everything but no rap, and end with Bowie” has more to it than the rap.
        if !SetPlan.hasParts(trimmed), let except = Except(trimmed), leaveOut(except) { trimmed = except.wish }
        let isForQueue = LocalHeuristicAgent.parseQueueIntent(from: trimmed).isQueue
        if let unsaid = Years.unsaid(in: trimmed) {
            history.begin(trimmed)
            await reply("Which year were you born?", gen: gen)
            if isCurrent(gen) { asked = unsaid.request }
            return
        }
        if !isForQueue, let years = Years(trimmed), await play(years, said: trimmed, gen: gen) { return }
        guard isCurrent(gen) else { return }
        if let ceremony = Ceremony(trimmed), await play(ceremony, said: trimmed, gen: gen) { return }
        guard isCurrent(gen) else { return }
        if !isForQueue, let occasion = Occasion(trimmed), await play(occasion, said: trimmed, gen: gen) { return }
        guard isCurrent(gen) else { return }
        if let place = Places.wish(in: trimmed) ?? Tempo.wish(in: trimmed) { trimmed = place }
        if Phrase.dreamMix.matches(Direction.plain(trimmed).joined(separator: " ")) {
            history.begin(trimmed)
            return await playDream(gen: gen)
        }
        if Phrase.anything.matches(Direction.plain(trimmed).joined(separator: " ")) {
            history.begin(trimmed)
            return await startMix(gen: gen)
        }
        if let song = currentTrack, let question = CreditQuestion(trimmed) {
            history.begin(trimmed)
            return await answer(question, about: song, gen: gen)
        }
        if let song = currentTrack, let question = SongQuestion(trimmed) {
            history.begin(trimmed)
            let facts = knowledge.facts(for: song)
            var albumYear: Int?
            // The album's page knows the year when nobody else does.
            if question == .year || question == .story, facts?.year ?? song.releaseYear == nil, let album = song.album {
                let artist = song.leadArtist
                let record = (try? await activeProvider.fetchAlbum("\(album) \(artist)"))?.first
                guard isCurrent(gen) else { return }
                if let record, NamedMusic.isAlbum(record.album ?? "", by: record.artist, named: album, artist: artist) { albumYear = record.releaseYear }
            }
            await reply(question.answer(about: song, facts: facts, albumYear: albumYear), gen: gen)
            return
        }
        // “Play my liked songs, starting at Dreams”
        if let match = trimmed.wholeMatch(of: /(?i)(?:please |can you |kan du )*(?:play|put on|spil|sæt|start) (?:my |all my |mine |de )?(?:liked|loved|saved|likede|gemte)?(?: ?songs| ?tracks| ?likes| ?favou?rites| ?favoritter| ?sange)?,? (?:starting|start|beginning|begin|startende|fra og med|og start) (?:at|with|from|on|med|ved|fra) (.{2,60})/) {
            let title = String(match.1)
            if let song = likedSongs.max(by: { SongRequest.likeness($0.plainTitle, title) < SongRequest.likeness($1.plainTitle, title) }), SongRequest.likeness(song.plainTitle, title) >= 0.75 {
                history.begin(trimmed)
                return await playLiked(from: song, gen: gen)
            }
            history.begin(trimmed)
            return await reply("I can’t find that one among your liked songs.", gen: gen)
        }
        if let past = PastSongs(trimmed) {
            history.begin(trimmed)
            await play(past, gen: gen)
            return
        }

        // “What was that soul song I kept playing last week?” Nothing starts by itself.
        if let intent = RecallIntent.parse(trimmed, showingResults: found?.matches.isEmpty == false) {
            await recall(intent, gen: gen)
            return
        }
        found = nil
        if songBefore == nil, Phrase.earlierName.matches(plain) { return await reply("There was nothing before this.", gen: gen) }
        if plain.wholeMatch(of: /(?:what|which songs?|hvad|hvilke sange) (?:did|have|har) (?:i|we|jeg|vi) (?:listen(?:ed)? to|play(?:ed)?|hear|heard|have on|had on|hørt|lyttet til) .+/) != nil {
            history.begin(trimmed)
            return await reply("That’s not in what I’ve kept. I only know what played here, for as long as you let me keep it.", gen: gen)
        }
        if Phrase.which.matches(plain), currentTrack == nil || !Set(Direction.plain(trimmed)).isDisjoint(with: ["second", "third", "fourth", "other", "both", "anden", "andet", "tredje", "fjerde", "begge", "2", "3", "4"]) {
            history.begin(trimmed)
            return await reply("Which one do you mean?", gen: gen)
        }
        if let clue = SongClue(trimmed) {
            // “The one that goes duh duh duh duuuh”
            if SmallTalk(clue.words) == .humming { return await chat(.humming, said: trimmed, gen: gen) }
            if await solve(clue, utterance: trimmed, gen: gen) { return }
        }
        if let list = SongList(trimmed), await play(list, said: trimmed, gen: gen) { return }
        guard isCurrent(gen) else { return }
        if let name = SongList.last(in: trimmed), currentTrack != nil, await line(up: name, said: trimmed, gen: gen) { return }
        if let turns = TakingTurns(trimmed), await play(turns, said: trimmed, gen: gen) { return }
        if let parts = TwoParts(trimmed), await play(parts, said: trimmed, gen: gen) { return }
        if let decades = Decades(trimmed), await play(decades, said: trimmed, gen: gen) { return }
        // “Like The Strokes, but Danish.”
        if let twist = Twist(trimmed) {
            history.begin(trimmed)
            return await steer(to: twist.direction, change: nil, gen: gen)
        }
        // “Half Christmas songs, half hip hop”: two things, and neither of them is all of it.
        // ChatGPT looks them up itself. Apple's model says what to look up.
        if !isForQueue, let few = SetPlan.counted(trimmed), await play(few.count, by: few.artist, said: trimmed, gen: gen) { return }
        guard isCurrent(gen) else { return }
        var isForAgent = SetPlan.hasParts(trimmed) && !isForQueue && forceAgentOverride == nil && !SongClue.isRiddle(trimmed)
        // What the app can split by itself is quicker than any agent.
        if isForAgent {
            state = .thinking
            guard await bridgeReady(for: .request(trimmed), gen: gen) else { return }
            let set = await set(inParts: trimmed)
            guard isCurrent(gen) else { return }
            if let set {
                history.begin(trimmed)
                return await applyPlan(set, userRequested: true, gen: gen)
            }
            isForAgent = false
        }
        if let model = NamedMusic.model(in: trimmed), await play(songsLike: model, said: trimmed, gen: gen) { return }
        guard isCurrent(gen) else { return }
        if let edition = EditionRequest(trimmed), await play(edition, said: trimmed, gen: gen) { return }
        if let way = Roundabout(trimmed), await play(way, said: trimmed, gen: gen) { return }
        guard isCurrent(gen) else { return }
        // “Is this jazz?” isn't a wish for jazz.
        if Question.asksToExplain(trimmed) || currentTrack != nil && Question.isAboutThis(trimmed) { return await answer(question: trimmed, gen: gen) }
        // “Fast Car” is a song before it is fast music for the car.
        if let name = NamedMusic.doubleMeaning(in: trimmed) {
            if NamedMusic.isCalled(trimmed) {
                history.begin(trimmed)
                state = .thinking
                guard await bridgeReady(for: .request(trimmed), gen: gen) else { return }
                if await playNamed(name, gen: gen) { return }
            } else if await playKnown(name, utterance: trimmed, gen: gen) { return }
        }
        guard isCurrent(gen) else { return }

        // “Dancing in the Dark” is a song before it is dark music for dancing, also without “play”.
        // So is “Hot Stuff”, though “stuff” is mostly a word for music.
        let isMood = Direction.understand(trimmed) != nil
        if Direction.plain(trimmed).count >= (isMood ? 3 : 2), isMood ? NamedMusic.doubleMeaning(in: trimmed) == nil : NamedMusic.bare(trimmed) == nil && NamedMusic.name(in: trimmed) == nil, !NamedMusic.isWishFirst(trimmed), SongLibrary.shared.isTitle(trimmed),
           await playKnown(trimmed, utterance: trimmed, gen: gen) { return }
        guard isCurrent(gen) else { return }
        if let song = currentTrack, let corrected = direction?.correcting(trimmed, song: song) {
            history.begin(trimmed)
            styleCorrections.merge(corrected.rejected) { $0.union($1) }
            direction = corrected
            await stopCurrentRecording(gen: gen, continuePlaying: false)
            guard isCurrent(gen) else { return }
            preInterruptState = .idle
            await steer(to: corrected, change: "let’s try another", gen: gen)
            return
        }
        if var heading = direction, heading.hasNamedStyle,
           let first = history.exchanges.first(where: { $0.direction?.style == heading.style })?.song,
           Phrase.first.firstMatch(Direction.plain(trimmed).joined(separator: " "))?.contains("like") == true {
            history.begin(trimmed)
            heading.reference = first.provider.allowsLearning ? knowledge.facts(for: first) : nil
            await steer(to: heading, change: "more like the first one", gen: gen)
            return
        }

        // “The one from the video where they walk on treadmills” isn't a version of this song.
        let isRiddle = SongClue.isRiddle(trimmed)
        if isRiddle {
            history.begin(trimmed)
            return await reply("I can’t place that one. Do you remember any of the words?", gen: gen)
        }
        // “Slower” or “no, the original” only make sense next to what came before.
        let scene = FollowUp.Scene(playing: currentTrack, before: songBefore, direction: direction)
        let standsAlone = LocalHeuristicAgent.isLocalDiscoveryRequest(trimmed)
            || StartMixView.Mood.allCases.contains { $0.request == trimmed }
        var followUp = standsAlone || isRiddle ? nil : FollowUp(trimmed, after: history, in: scene)
        // “How old is the singer?” is no wish for older songs, but “a bit slower?” is one.
        if case .steer = followUp, Question.wantsAnswer(Direction.plain(trimmed).joined(separator: " ")) { followUp = nil }
        history.begin(trimmed)
        var request = trimmed
        if case .request(let complete) = followUp {
            request = complete
        } else if let followUp {
            await carryOut(followUp, gen: gen)
            return
        }

        // Handle unmistakable transport / radio / ban commands instantaneously without an LLM round-trip
        if await tryFastPathSteering(request, gen: gen) {
            return
        }

        // “Some rock” needs no model to understand and no search for a song called that.
        if !isForAgent, !request.lowercased().contains(" by "), let steer = Direction.understand(request), steer.style != nil, !LocalHeuristicAgent.parseQueueIntent(from: request).isQueue,
           Direction(steer).hasNamedStyle || Crate.artists(for: Direction(steer)) != nil {
            await self.steer(to: Direction(steer), change: nil, gen: gen)
            return
        }

        // “Calm music” and “noget glad musik”: every word is clear, and none of them is a name.
        if !isForAgent, !standsAlone, !Question.wantsAnswer(request), !LocalHeuristicAgent.parseQueueIntent(from: request).isQueue, let steer = Direction.understand(request), steer.style == nil, steer.exclusions.isEmpty,
           !steer.qualities.isEmpty || steer.era != nil || steer.origin != nil || steer.occasion != nil {
            return await self.steer(to: Direction(steer), change: nil, gen: gen)
        }

        if Question.wantsAnswer(request) {
            // “What Is Love” is a song, all the same.
            if await playKnown(request, utterance: request, isQuestion: true, gen: gen) { return }
            guard isCurrent(gen) else { return }
            return await answer(question: request, gen: gen)
        }

        state = .thinking
        guard await bridgeReady(for: .request(conversation?.request ?? words), gen: gen) else { return }
        if let latest = NamedMusic.latest(in: request) {
            if await play(latest, gen: gen) { return }
        } else if let album = NamedMusic.album(in: request) {
            // “Rumours (Deluxe Edition)” is Rumours.
            let name = album.name ?? currentTrack?.album.map { SongTitle.shortName(of: $0) ?? $0 }, artist = album.name == nil ? currentTrack?.leadArtist : album.artist
            if let name, await playAlbum(name, by: artist, gen: gen) { return }
        } else if let artist = NamedMusic.favourites(in: request) {
            if await play(byArtist: artist, inOrder: true, gen: gen) { return }
        } else if let artist = NamedMusic.performer(in: request) {
            if await play(byArtist: artist, spoken: isTyped ? nil : words, gen: gen) { return }
        } else if let name = NamedMusic.name(in: request), await playNamed(name, spoken: isTyped ? nil : words, gen: gen) {
            return
        }
        // “Wonderwall” or “Shu-bi-dua”, and not a word about playing it.
        var sung: Track?
        if let title = NamedMusic.bare(request), let hits = try? await makeTools().searchCatalog(title, 10), isCurrent(gen) {
            let isTelling = Question.opensLikeOne(request)
            if !isTelling, case .artist(let theirs)? = NamedMusic.find(title, in: hits), theirs.count >= 3 || NamedMusic.isArtist(title), await play(byArtist: title, gen: gen) { return }
            let hit = NamedMusic.isSung(title, in: hits)
            if let hit, hit.isKnown { return await playRecording(hit.song, queue: false, check: nil, gen: gen) }
            sung = isTelling ? nil : hit?.song
        }
        guard isCurrent(gen) else { return }

        // “Bossa nova for people who hate bossa nova” says what it wants. The model would take seconds to say it worse.
        if !isForAgent, !Self.pointsAtSomeone(request), let gist = Direction.gist(of: request), Direction(gist).hasNamedStyle || gist.occasion != nil,
           !LocalHeuristicAgent.parseQueueIntent(from: request).isQueue {
            return await self.steer(to: Direction(gist), change: nil, gen: gen)
        }

        // People have made lists of nearly everything. The model starts thinking meanwhile, in case nobody has.
        let topic = isForAgent || LocalHeuristicAgent.parseQueueIntent(from: request).isQueue ? nil : Topic(request)
        let thinking = Task { try await handleSteering(utterance: request) }
        if let topic, let songs = await songs(about: topic), isCurrent(gen) {
            thinking.cancel()
            return await play(songs, about: topic, gen: gen)
        }
        // “Højt fra træets grønne top” has been sung by many.
        if let sung, isCurrent(gen) {
            thinking.cancel()
            return await playRecording(sung, queue: false, check: nil, gen: gen)
        }
        guard isCurrent(gen) else { return thinking.cancel() }

        do {
            let response = try await withTaskCancellationHandler { try await thinking.value } onCancel: { thinking.cancel() }
            guard isCurrent(gen) else { return }

            switch response {
            case .followUp(.request(let complete)):
                if let named = SongRequest(complete), let hits = try? await makeTools().searchCatalog("\(named.title) \(named.artist)", 8), let song = named.closest(in: hits), isCurrent(gen) {
                    return await playRecording(song, queue: false, check: nil, gen: gen)
                }
                if let name = NamedMusic.name(in: complete), await playNamed(name, gen: gen) { return }
                guard isCurrent(gen) else { return }
                if case .play(let plan) = try await heuristicAgent.handleUserRequest(complete, context: await buildContext(), tools: makeTools()),
                   isCurrent(gen) {
                    await applyPlan(plan, userRequested: true, gen: gen)
                } else if isCurrent(gen) {
                    restorePreInterruptState()
                }
            // A small model takes nearly anything for praise.
            case .followUp(.thanks) where !Phrase.isKind(plain), .followUp(.undo) where !Phrase.isAboutBefore(plain):
                await reply(SmallTalk.misheard.lines[0], gen: gen)
            case .followUp(let meaning):
                await carryOut(meaning, gen: gen)
            case .play(let plan):
                let heading = Direction.understand(request).map(Direction.init)
                await applyPlan(plan, userRequested: true, heading: heading, gen: gen)
            case .queue(let plan):
                if currentTrack == nil {
                    await applyPlan(plan, userRequested: true, gen: gen)
                    return
                }
                let cleanTracks = sanitizeTracks(plan.tracks, allowTrackID: nil)
                guard let first = cleanTracks.first else {
                    await reply("I couldn’t find anything to add.", gen: gen)
                    return
                }
                upcomingQueue = prepending(cleanTracks)
                discoveryTrackIDs.formUnion(plan.discoveryTrackIDs)
                pruneDiscoveryIDs()
                vibe = plan.mood.palette
                await syncUpcomingProviderQueue(cleanTracks, replacing: service.hasOpenQueue)
                guard isCurrent(gen) else { return }
                noteQueued(first)
                await reply(DJLine.queued(first), gen: gen)
            case .pause(let spoken):
                try? await activeProvider.pause()
                guard isCurrent(gen) else { return }
                preInterruptState = .paused
                if let spoken { await speakWithDucking(spoken, gen: gen) }
                guard isCurrent(gen) else { return }
                state = .paused
                syncExternalKeepAlive()
                syncNowPlayingCenter(force: true)
            case .resume(let spoken):
                if let spoken { await speakWithDucking(spoken, gen: gen) }
                guard isCurrent(gen) else { return }
                if service.hasOwnPlayer { audioDirector.setExternalKeepAlive(active: true) }
                try? await activeProvider.resume()
                state = .playing
                startPlaybackMonitor()
                syncNowPlayingCenter(force: true)
            case .say(let spoken):
                await deliver(spoken, gen: gen)
            }
        } catch {
            guard isCurrent(gen) else { return }
            surfaceError(error.localizedDescription)
            restorePreInterruptState()
        }
    }

    private func similar(to cur: Track, said: String, gen: UInt64) async {
        state = .thinking
        guard await bridgeReady(for: .request(said), gen: gen) else { return }
        let related = (try? await makeTools().fetchRelated(cur, 7)) ?? []
        guard isCurrent(gen) else { return }
        let clean = sanitizeTracks(related, allowTrackID: nil)
        if !clean.isEmpty {
            upcomingQueue = prepending(clean)
            for t in clean where t.primaryArtistNormalized != cur.primaryArtistNormalized {
                discoveryTrackIDs.insert(t.id)
            }
            pruneDiscoveryIDs()
            await syncUpcomingProviderQueue(clean, replacing: service.hasOpenQueue)
            guard isCurrent(gen) else { return }
            activeDirection = "More like \(cur.artist)"
        }
        guard isCurrent(gen) else { return }
        await reply(clean.isEmpty ? "I couldn’t find anything close to this." : "Okay, more like this.", gen: gen)
    }

    // MARK: - More Than Music

    /// Someone in trouble comes before any song. None of it is written down, learned
    /// from or sent anywhere, and the voice is never one from a server.
    private func look(after care: Care, said: String, isTyped: Bool, gen: UInt64) async {
        let isDanish = Care.isDanish(said), line = Helpline()
        let text = care.reply(inDanish: isDanish, from: line)
        if conversation == nil { beginConversation() }
        conversation?.isKept = false
        careCard = care.card(inDanish: isDanish, from: line) ?? careCard
        if care == .panic, preInterruptState == .playing {
            // Nobody catches their breath over a loud song.
            try? await activeProvider.pause()
            guard isCurrent(gen) else { return }
            preInterruptState = .paused
        }
        if care == .heavySongs { return await playHoldingOn(intro: text, isDanish: isDanish, gen: gen) }
        // Typed words may not be for the whole room, and the voice only speaks English.
        if isTyped || isDanish { acknowledge(text) } else { await reply(text, gen: gen) }
        if isCurrent(gen), care == .numb {
            var gentle = Direction(style: "indie folk")
            gentle.qualities = [.calm, .warm]
            return await steer(to: gentle, change: nil, isQuiet: true, gen: gen)
        }
        guard isCurrent(gen), care == .panic else { return }
        var calm = Direction(style: "ambient")
        calm.qualities = [.calm, .instrumental]
        await steer(to: calm, change: nil, isQuiet: true, gen: gen)
    }

    private func playHoldingOn(intro: String, isDanish: Bool, gen: UInt64) async {
        state = .thinking
        guard await bridgeReady(for: .request("Lean on Me by Bill Withers"), gen: gen) else { return }
        let songs = await find(Care.holdingOn.map { ($0.0, $0.1) })
        guard isCurrent(gen) else { return }
        guard !songs.isEmpty else { return acknowledge(intro) }
        if isDanish { acknowledge(intro) }
        await playList(songs, intro: isDanish ? nil : intro, gen: gen)
    }

    /// About Juju, about nothing much, or about something it can't do.
    private func chat(_ talk: SmallTalk, said: String, gen: UInt64) async {
        history.begin(said)
        var line = DJLine.pick(from: talk.lines)
        switch talk {
        case .time: line = SmallTalk.time(in: said)
        case .morning: line = SmallTalk.greeting()
        case .night where isMusicPlaying:
            cancelStop()
            stopsAfterSong = true
            line = "Good night. I’ll stop after this song."
        case .trick:
            // Up, around and down again first. Talking takes another shape.
            isMidway = true
            restorePreInterruptState()
            trick = CompanionStep(spoken: said) ?? .surprise(bird: false)
            trickCount += 1
            try? await Task.sleep(for: .seconds(trick.seconds + 0.1))
            isMidway = false
            guard isCurrent(gen) else { return }
        case .again: line = history.exchanges.dropLast().last { $0.reply != nil }?.reply ?? line
        case .trouble where stopsAt == nil && state != .playing && preInterruptState == .paused: line = "I’m only paused. Say “go on”, and I will."
        case .playlist where SmallTalk.savesQueue(said) && currentTrack == nil: line = "Play something first, and I’ll save it."
        case .playlist where SmallTalk.savesQueue(said):
            let songs = [currentTrack].compactMap(\.self) + upcomingQueue
            let name = SmallTalk.playlistName(in: said) ?? "Juju, " + Date.now.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "en_GB")))
            do {
                if try await activeProvider.savePlaylist(name, of: songs) { line = "It’s in \(service.name) as “\(name)”, \(songs.count == 1 ? "one song" : "\(songs.count) songs")." }
            } catch { line = "\(service.name) didn’t take it. Try again in a moment." }
        case .silent:
            if currentTrack == nil { line = "Nothing’s playing yet." }
            else if preInterruptState == .paused { line = "I’m only paused. Say “go on”, and I will." }
            else if !service.hasOwnPlayer, audioDirector.isTurnedDown {
                audioDirector.setVolume(1)
                line = "I was turned down. Is that better?"
            }
        case .badSound:
            guard currentTrack != nil, !service.hasOwnPlayer else { line = currentTrack == nil ? "Nothing’s playing yet." : "\(service.name) makes the sound. Its settings have the quality."; break }
            await reply(line, gen: gen)
            if isCurrent(gen) { await rebuildCurrentStream(at: elapsedSeconds, gen: gen) }
            return
        case .guessing, .quiz:
            // Songs everybody knows, and nobody looks.
            state = .thinking
            guard await bridgeReady(for: .request(said), gen: gen) else { return }
            let topic = Topic(list: "sing along songs")
            guard let songs = await songs(about: topic), isCurrent(gen) else { break }
            return await applyPlan(DJPlan(tracks: Array(songs.shuffled().prefix(12)), spokenIntro: line, mood: .upbeat, updatedDirection: topic.words), userRequested: true, heading: Direction(style: topic.words), isSecret: true, gen: gen)
        case .teach:
            await reply(line, gen: gen)
            if isCurrent(gen) { wish = .dance }
            return
        case .liked:
            let count = likedSongs.count
            line = count == 0 ? "None yet. Tap the heart when a song is good." : count == 1 ? "Just the one so far." : "\(count) so far."
        case .likesThis:
            guard currentTrack != nil else { line = "Nothing’s playing yet."; break }
            line = isCurrentTrackLoved ? "Yes, it’s one of your liked songs." : "Not yet. Tap the heart if you do."
        case .dreams:
            guard dreams.isOn else { line = "You’ve turned my dreams off. They’re in your profile, under Memory."; break }
            guard let dream = dreams.morning ?? dreams.mix.first else { break }
            await reply("I went through your week. \(dream.sentence) Want to hear some?", gen: gen)
            if isCurrent(gen) { asked = { Phrase.agreeing.matches(Direction.plain($0).joined(separator: " ")) ? "play your dream mix" : nil } }
            return
        case .memory:
            wish = .page(.learned)
            // Their own words first. The page has the rest.
            if let note = memory.notes.first { line = "You told me “\(note.line)”. \(line)" }
        case .microphone where asksChatGPT:
            line = "No. The microphone is only on while you talk to me. The sound stays here, and what you ask can go to ChatGPT, because you signed in."
        case .microphone where settings.hasCloudAPIKey:
            line = "No. The microphone is only on while you talk to me. The sound stays here, and your words go to OpenAI, because you added a key."
        case .uncount:
            // “This” is what's on. “The last one” is what was on before it.
            let isLast = !Set(Direction.plain(said)).isDisjoint(with: ["last", "previous", "sidste", "was", "var"]) && songBefore != nil && elapsedSeconds < 45
            guard let song = isLast ? songBefore : currentTrack ?? recentHistory.first else { line = "There’s nothing to take back."; break }
            await diary.forgetLatestPlay(of: song)
            memory.forgetLatestPlay(of: song)
            guard isCurrent(gen) else { return }
            line = "Okay, \(song.plainTitle) doesn’t count."
        case .reason: line = currentTrack.map(reason) ?? "Nothing’s playing yet."
        case .favourite:
            // “Play it” should work.
            if let song = talk.suggestion {
                history.note { $0.song = Track(named: song.title, by: song.artist, id: "suggestion"); $0.isQueued = true }
            }
        default: break
        }
        if talk == .danish { acknowledge(line) } else { await reply(line, gen: gen) }
    }

    /// Why this song, from what really led to it.
    private func reason(for song: Track) -> String {
        if let turn = history.exchanges.last(where: { $0.song?.id == song.id && !$0.isQueued }) { return "You said “\(turn.said)”, and I started here." }
        if isCurrentTrackLoved { return "It’s one of your liked songs." }
        if let direction, !direction.isVague { return "You wanted \(direction.text), and I think it fits." }
        if discoveryTrackIDs.contains(song.id) { return "It’s new to you, and close to what you play." }
        if let artist = direction?.artist, artist != song.leadArtist { return "It sits well next to \(artist)." }
        return SmallTalk.reason.lines[0]
    }

    /// Who wrote it, who sings, what it's about. The song goes on meanwhile.
    private func answer(_ question: CreditQuestion, about song: Track, gen: UInt64) async {
        let now = elapsedSeconds
        var credits: SongCredits?
        if question.needsCredits {
            state = .thinking
            let provider = activeProvider
            credits = await withTaskGroup(of: SongCredits?.self) { group in
                group.addTask { try? await provider.fetchCredits(for: song) }
                group.addTask { try? await Task.sleep(for: .seconds(6)); return nil }
                defer { group.cancelAll() }
                return await group.next() ?? nil
            }
            guard isCurrent(gen) else { return }
        }
        var told = question.answer(about: song, from: credits, lyrics: currentLyrics, at: now)
        // At some services, nobody else may know which song this is.
        if told == nil, question == .meaning, forceAgentOverride == nil {
            state = .thinking
            told = await SongMeaning.sentence(for: currentLyrics)
            guard isCurrent(gen) else { return }
        }
        if told == nil, question == .singer { told = DJLine.name(song) }
        if told == nil, question == .who { told = SongQuestion.story.answer(about: song, facts: knowledge.facts(for: song)) }
        await reply(told ?? question.shrug, gen: gen)
    }

    private func answer(question: String, gen: UInt64) async {
        history.begin(question)
        await reply(Question.shrug(at: question), gen: gen)
    }

    /// Says what a model answered.
    private func deliver(_ words: String, gen: UInt64) async {
        connectedHistory.note { $0.reply = words }
        let answer = chatGPT?.answer.flatMap { $0.text == words ? $0 : nil }
        if answer?.isEnglish == false { return acknowledge(words) }
        await speakWithDucking(words, gen: gen)
        guard isCurrent(gen) else { return }
        // Time to look at the source.
        lingers = answer?.sources.isEmpty == false
        restorePreInterruptState()
    }

    // MARK: - Following Up

    private var songBefore: Track? { recentHistory.first { $0.id != currentTrack?.id } }

    private var moment: Moment? {
        currentTrack.map {
            Moment(song: $0, queue: upcomingQueue, position: elapsedSeconds, direction: direction, activeDirection: activeDirection, vibe: vibe)
        }
    }

    private func recall(_ intent: RecallIntent, gen: UInt64) async {
        state = .thinking
        if case .find(let query) = intent { asksInDanish = query.danish }
        let picked = found.flatMap { $0.isHistory ? nil : $0.picking(intent) }
        let answer = if let picked { picked } else {
            await diary.answer(intent, shown: found, provider: activeProviderKind, bannedTerms: memory.bannedArtists())
        }
        guard isCurrent(gen) else { return }
        /// The song index knows the cover of songs that were written down without one.
        func complete(_ song: Track) async -> Track {
            guard song.artworkURL == nil else { return song }
            return await catalog.recording(id: song.id, provider: song.provider) ?? song
        }
        var action = answer?.action
        // They asked to play it and there is no doubt which one.
        if case .find(let query) = intent, query.isCommand, action == .show, let answer, let index = answer.selectedIndex {
            action = .play(answer.matches[index].track)
        }
        switch action {
        case .play(let song):
            found = nil
            let song = await complete(song)
            guard isCurrent(gen) else { return }
            await playRecording(song, queue: false, check: .recording(song, next: false), gen: gen)
        case .queue(let song) where currentTrack != nil:
            found = nil
            let song = await complete(song)
            guard isCurrent(gen) else { return }
            await playRecording(song, queue: true, check: .recording(song, next: true), gen: gen)
        case .queue:
            acknowledge("Nothing’s playing yet. Say “play it” to start.")
        case .dismiss:
            found = nil
            acknowledge("Okay.")
        case .show:
            guard let answer else { return }
            // A question that finds nothing leaves the last songs where they are.
            if !answer.matches.isEmpty { found = answer }
            // The voice only speaks English.
            if asksInDanish { acknowledge(answer.message) } else { await reply(answer.message, gen: gen) }
        case nil:
            acknowledge("I can’t open your history right now.")
        }
    }

    /// “Play my liked songs”, “play what I listened to last night”
    private func play(_ past: PastSongs, gen: UInt64) async {
        guard let when = past.when else { return await playLiked(from: nil, gen: gen) }
        state = .thinking
        let plays = await diary.plays()
        guard isCurrent(gen) else { return }
        let bans = DJCandidateRanker.BanFilter(memory.bannedArtists())
        var seen = Set<String>()
        let songs = plays.sorted { $0.startedAt < $1.startedAt }.filter { play in
            when.covers(play.startedAt) && play.track.provider == activeProviderKind && !bans.matches(play.track)
                && (!past.likedOnly || memory.isLoved(play.track)) && seen.insert(play.track.id).inserted
        }.map(\.track)
        guard !songs.isEmpty else { return acknowledge("I have no songs saved from then.") }
        guard await bridgeReady(for: .request(history.last?.said ?? ""), gen: gen) else { return }
        await playList(songs, intro: "Here’s what you had on.", gen: gen)
    }

    /// Everything with a heart, newest first.
    private func playLiked(from first: Track?, gen: UInt64) async {
        state = .thinking
        guard await bridgeReady(for: .request("play my liked songs"), gen: gen) else { return }
        let account = (try? await activeProvider.fetchTasteLibrary().liked) ?? []
        guard isCurrent(gen) else { return }
        let mine = likedSongs
        var songs = mine + excludingDuplicates(account.filter { !memory.isUnloved($0) }, of: mine)
        guard !songs.isEmpty else { return acknowledge("Nothing here yet. Tap the heart when a song is good.") }
        if let first, let index = songs.firstIndex(where: { $0.id == first.id }) {
            songs = Array(songs[index...] + songs[..<index])
        }
        await playList(songs, intro: first == nil ? "Here are the songs you like." : nil, gen: gen)
    }

    // MARK: - Dreams

    /// Everything on this iPhone that a dream may look at. Nothing in a private session.
    private func dreamSources() async -> DreamKeeper.Sources? {
        guard !memory.isPrivate, !memory.usingTemporaryStorage, let rows = await diary.dreamRows() else { return nil }
        return DreamKeeper.Sources(retention: rows.retention, plays: rows.plays, hearts: rows.hearts, asks: rows.asks, notes: memory.dreamNotes, banned: memory.bannedArtists(),
                                   corrections: memory.corrections, moments: memory.moments(of: rows.plays), knowledge: knowledge)
    }

    /// The kind of music they asked for. Never the words, nothing that's nobody's business, and nothing from a service that teaches nothing.
    private func noteAsk() {
        guard service.terms.learning, let topic = direction.flatMap({ DreamTopic($0) }), !topic.isOffLimits else { return }
        let now = TasteMoment(multimodalContext.currentSnapshot()).conditions
        diary.ask(for: topic, headphones: now.contains(.headphones), moving: now.contains { [.running, .walking, .cycling].contains($0) })
    }

    /// A little of everything it noticed, the strongest first.
    private func playDream(gen: UInt64) async {
        let threads = dreams.mix
        guard !threads.isEmpty else { return await reply("I haven’t dreamt of anything yet. Give me a few days of music first.", gen: gen) }
        state = .thinking
        guard await bridgeReady(for: .request("play your dream mix"), gen: gen) else { return }
        let songs = await songs(for: SetPlan(parts: threads.map { SetPlan.Part(words: $0.topic.name, count: 12 / threads.count) }, without: []), counted: true)
        guard isCurrent(gen) else { return }
        guard songs.count >= 3 else { return acknowledge("I couldn’t find the songs from my dream. Try again in a moment.") }
        dreams.takeMorning()
        var plan = DJPlan(tracks: songs, spokenIntro: "From my dream: \(threads.map(\.topic.name).joined(separator: ", then ")).", mood: .golden, updatedDirection: threads[threads.count - 1].topic.name)
        plan.isList = true
        isFromDream = true
        defer { isFromDream = false }
        await applyPlan(plan, userRequested: true, heading: Direction.understand(threads[threads.count - 1].topic.name).map { Direction($0) }, gen: gen)
    }

    private func playList(_ list: [Track], intro: String?, gen: UInt64) async {
        // Likes are written down without a cover. The song index often still has it.
        var songs = Array(list.prefix(60))
        for index in songs.indices where songs[index].artworkURL == nil {
            songs[index] = await catalog.recording(id: songs[index].id, provider: songs[index].provider) ?? songs[index]
        }
        guard isCurrent(gen) else { return }
        var plan = DJPlan(tracks: songs, spokenIntro: intro, mood: .serene, updatedDirection: nil, directRequestTrackID: songs[0].id)
        plan.isList = true
        await applyPlan(plan, userRequested: true, gen: gen)
    }

    // MARK: - Songs Without a Name

    /// “What’s that song that goes…” False when the catalogue has no idea either.
    private func solve(_ clue: SongClue, utterance: String, gen: UInt64) async -> Bool {
        state = .thinking
        guard await bridgeReady(for: .request(utterance), gen: gen) else { return true }
        let bans = DJCandidateRanker.BanFilter(memory.bannedArtists())
        func search(_ words: String) async -> [Track] {
            ((try? await makeTools().searchCatalog(words, 8)) ?? []).filter {
                !LocalHeuristicAgent.isHardUnofficialVariant($0) && !LocalHeuristicAgent.isLongFormOrMixSpam($0) && !bans.matches($0)
            }
        }
        // “Excuse me while I kiss this guy.”
        if clue.kind == .lyrics, let misheard = clue.misheard {
            let hits = await search(misheard.title + " " + misheard.artist)
            guard isCurrent(gen) else { return true }
            if let song = NamedMusic.known(misheard.title, in: hits, orFirst: true) {
                history.begin(utterance)
                let line = "It’s “\(misheard.sung)”, but I like yours better. "
                if clue.isQuestion {
                    let message = line + "That’s \(song.plainTitle), by \(song.leadArtist)."
                    found = .found([song], message: message, reason: "What’s really sung")
                    await reply(message, gen: gen)
                } else {
                    await applyPlan(DJPlan(tracks: [song], spokenIntro: line.trimmingCharacters(in: .whitespaces), mood: .golden, updatedDirection: nil, directRequestTrackID: song.id), userRequested: true, gen: gen)
                }
                return true
            }
        }
        var songs = await search(clue.words)
        guard isCurrent(gen) else { return true }
        guard var song = songs.first else { return false }
        var isSure = false
        switch clue.kind {
        case .description(let artist?):
            song = songs.first { song in song.artist.components(separatedBy: ", ").contains { SongRequest.likeness($0, artist) >= 0.8 } } ?? song
        case .description: break
        case .lyrics where service.knowsWords:
            let original = clue.original(in: songs)
            if let original { (song, isSure) = (original.song, original.isKnown || !clue.contains(title: original.song.title)) } else if let named = clue.namesake(in: songs) { song = named }
            // People remember how a line ends, and that's often the title.
            if original?.isKnown != true, let ending = clue.ending, let named = NamedMusic.known(ending, in: await search(ending)) { (song, isSure) = (named, true) }
            guard isCurrent(gen) else { return true }
        case .lyrics:
            if let match = await bestMatch(for: clue.words, in: Array(songs.prefix(4))) {
                (song, isSure) = (match, true)
            } else if let ending = clue.ending {
                // People remember how a line ends, and that's often the title.
                let more = await search(ending)
                if let match = await bestMatch(for: clue.words, in: Array(more.prefix(4)), atLeast: 0.8) { (song, isSure) = (match, true) }
                songs += excludingDuplicates(more, of: songs)
            }
            guard isCurrent(gen) else { return true }
            if !isSure, let named = clue.namesake(in: songs) { song = named }
        }
        history.begin(utterance)
        guard clue.isQuestion else {
            await playRecording(song, queue: false, check: nil, gen: gen)
            return true
        }
        let artist = song.leadArtist
        let message = "\(isSure ? "That’s" : "That could be") \(song.plainTitle), by \(artist)."
        let shown = isSure ? [song] : [song] + excludingDuplicates(songs, of: [song]).prefix(2)
        found = .found(shown, message: message, reason: isSure ? "The words match" : "Might be this one")
        await reply(message, gen: gen)
        return true
    }

    /// The song whose lyrics really have the line. Lyrics are looked at once and not kept.
    private func bestMatch(for line: String, in songs: [Track], atLeast enough: Double = 0.6) async -> Track? {
        guard songs.allSatisfy(\.provider.service.terms.lyrics) else { return nil }
        let service = lyricsService
        let shares = await withTaskGroup(of: (Int, Double)?.self) { group in
            for (index, song) in songs.enumerated() {
                group.addTask {
                    let words = await service.lyrics(for: song)
                    return (index, words.syncedLines.isEmpty && words.plainLines.isEmpty ? -1 : SongClue.share(of: line, in: words))
                }
            }
            group.addTask { try? await Task.sleep(for: .seconds(3)); return nil }
            var shares: [Int: Double] = [:]
            for await share in group {
                guard let share else { break }
                shares[share.0] = share.1
                // The first result is nearly always the famous recording.
                if shares.count == songs.count || (share.0 == 0 && share.1 >= 0.8) { break }
            }
            group.cancelAll()
            return shares
        }
        // While the words to the first one are missing, another has to fit entirely. “Hello”
        // comes first for a reason, and half of its best line is in “The Other Side”, too.
        let isFirstOpen = (shares[0] ?? -1) < 0, isFirstKnown = songs.first.map { NamedMusic.isWellKnown($0) } ?? false
        return shares.filter { $0.value >= (isFirstOpen ? isFirstKnown ? 0.95 : NamedMusic.isWellKnown(songs[$0.key]) ? enough : 0.8 : enough) }.min { ($1.value, $0.key) < ($0.value, $1.key) }.map { songs[$0.key] }
    }

    /// “Play Wonderwall.” False for an artist, and for anything the catalogue doesn't know by that name.
    private func playNamed(_ name: String, spoken: String? = nil, gen: UInt64) async -> Bool {
        guard let results = try? await makeTools().searchCatalog(name, 12), isCurrent(gen) else { return !isCurrent(gen) }
        // “Wonderwall now” is a song and a wish. “Don't Stop Me Now” is a song.
        let short = name.replacing(/(?i)\s(?:now|nu)$/, with: "")
        switch NamedMusic.find(name, in: results) ?? (short == name ? nil : NamedMusic.find(short, in: results)) {
        case .song(let song):
            if let spoken {
                let title = SongTitle(song.title).base
                let matches = results.prefix(5).filter { SongTitle($0.title).base == title }
                confirmSpelling(spoken, query: name, results: matches, gen: gen)
            }
            await playRecording(song, queue: false, check: nil, gen: gen)
        case .artist: return await play(byArtist: short, spoken: spoken, gen: gen)
        case .album: return await playAlbum(short, by: nil, gen: gen)
        case nil: return false
        }
        return true
    }

    /// Only a song well known enough to be in Mai's own table outweighs what the words mean.
    private func playKnown(_ name: String, utterance: String, isQuestion: Bool = false, gen: UInt64) async -> Bool {
        state = .thinking
        guard await bridgeReady(for: .request(utterance), gen: gen) else { return true }
        guard let results = try? await makeTools().searchCatalog(name, 5), isCurrent(gen) else { return !isCurrent(gen) }
        guard case .song(let song)? = NamedMusic.find(name, in: Array(results.prefix(2))), !isQuestion && NamedMusic.isPersonal(name) || NamedMusic.isWellKnown(song)
        else {
            guard !isQuestion, let song = NamedMusic.known(name, in: results, orFirst: NamedMusic.isSongFirst(name)) else { return false }
            history.begin(utterance)
            await playRecording(song, queue: false, check: nil, gen: gen)
            return true
        }
        history.begin(utterance)
        await playRecording(song, queue: false, check: nil, gen: gen)
        return true
    }

    private func confirmSpelling(_ spoken: String, query: String, results: [Track], gen: UInt64) {
        guard isCurrent(gen), service.terms.learning, conversation?.request == spoken,
              let input = speechInput as? OnDeviceSpeechInput,
              let display = input.confirm(spoken, query: query, results: results) else { return }
        conversation?.request = display
    }

    /// Something everyone knows first, then a few others. After that the mix takes over.
    private func play(byArtist name: String, inOrder: Bool = false, spoken: String? = nil, gen: UInt64) async -> Bool {
        var songs = (try? await activeProvider.fetchTopSongs(by: name)) ?? []
        guard isCurrent(gen) else { return true }
        if songs.isEmpty {
            songs = ((try? await makeTools().searchCatalog(name, 15)) ?? []).filter { song in
                song.artist.components(separatedBy: ", ").contains { SongRequest.likeness($0, name) >= 0.88 }
            }
            guard isCurrent(gen) else { return true }
        } else if !memory.isPrivate {
            await catalog.ingest(songs)
        }
        guard let artist = NamedMusic.leadArtist(of: songs) else { return false }
        songs.removeAll {
            LocalHeuristicAgent.isHardUnofficialVariant($0) || LocalHeuristicAgent.isLongFormOrMixSpam($0) || $0.id == currentTrack?.id
                || !$0.artist.components(separatedBy: ", ").contains(artist)
        }
        songs = limits.filter(songs, knowledge: knowledge)
        let allYear = songs.filter { !$0.isChristmas }
        if allYear.count >= 4 { songs = allYear }
        // A different one of the big ones each time.
        guard let first = inOrder ? songs.first : songs.prefix(4).randomElement() else { return false }
        if let spoken { confirmSpelling(spoken, query: name, results: songs, gen: gen) }
        let rest = excludingDuplicates(Array(songs.prefix(20)), of: [first]), others = (inOrder ? rest : rest.shuffled()).prefix(inOrder ? 9 : 7)
        await applyPlan(DJPlan(tracks: [first] + others, spokenIntro: "Okay, \(artist).", mood: .serene, updatedDirection: "More like \(artist)"),
                        userRequested: true, gen: gen)
        return true
    }

    private func play(_ latest: NamedMusic.Latest, gen: UInt64) async -> Bool {
        let songs = (try? await activeProvider.fetchLatest(by: latest.artist, latest.kind)) ?? []
        guard isCurrent(gen) else { return true }
        // The one they asked for, spelled right. On some records somebody else comes first.
        let named = songs.flatMap { $0.artist.components(separatedBy: ", ") }.first { SongRequest.likeness($0, latest.artist) >= 0.8 }
        guard let artist = named ?? (latest.isCertain ? NamedMusic.leadArtist(of: songs) : nil) else { return false }
        if !memory.isPrivate { await catalog.ingest(songs) }
        await playList(songs, intro: "This is the latest from \(artist).", gen: gen)
        return true
    }

    private func playAlbum(_ name: String, by artist: String?, gen: UInt64) async -> Bool {
        let songs = (try? await activeProvider.fetchAlbum([name, artist].compactMap(\.self).joined(separator: " "))) ?? []
        guard isCurrent(gen) else { return true }
        guard let first = songs.first, let title = first.album, NamedMusic.isAlbum(title, by: first.artist, named: name, artist: artist) else { return false }
        if !memory.isPrivate { await catalog.ingest(songs) }
        await playList(songs, intro: "This is \(title), by \(first.leadArtist).", gen: gen)
        return true
    }

    // MARK: - The Player Itself

    /// False when the words can't be about the player right now.
    private func carryOut(_ command: PlayerCommand, said: String, gen: UInt64) async -> Bool {
        guard let song = currentTrack else { return false }
        history.begin(said)
        switch command {
        case .hush, .pause:
            restorePreInterruptState()
            await explicitPause()
        case .resume:
            restorePreInterruptState()
            await explicitPlay(gen: gen)
        case .next:
            await skipAndPivot(gen: gen)
        case .stay:
            await reply("Okay, it stays.", gen: gen)
        case .chorus:
            guard let start = currentLyrics?.chorus(after: elapsedSeconds) else {
                acknowledge("I don’t know where it comes in this one.")
                break
            }
            restorePreInterruptState()
            performSeek(to: start)
        case .names(let count):
            let next = upcomingQueue.prefix(count).map { "\($0.plainTitle) by \($0.leadArtist)" }
            await reply(next.isEmpty ? "I haven’t picked the next ones yet." : "Coming up: \(next.formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))).", gen: gen)
        case .removeNext:
            guard let next = upcomingQueue.first else { acknowledge("There’s nothing to take out yet."); break }
            removeQueuedTrack(next)
            if !service.hasOpenQueue { await rebuildCurrentStream(at: elapsedSeconds, gen: gen) }
            await reply("Okay, \(next.plainTitle) is out.", gen: gen)
        case .clearQueue:
            cancelOrders()
            upcomingQueue = []
            await rearranged(gen: gen)
            await reply("All gone. I’ll find something new after this one.", gen: gen)
        case .lastFirst, .swapNext:
            guard upcomingQueue.count > 1 else { acknowledge("There’s nothing to move yet."); break }
            if command == .swapNext { upcomingQueue.swapAt(0, 1) } else { upcomingQueue.insert(upcomingQueue.removeLast(), at: 0) }
            await rearranged(gen: gen)
            await reply(DJLine.queued(upcomingQueue[0]), gen: gen)
        case .stopAfter(let songs):
            cancelOrders()
            cancelStop()
            // What isn't in the queue yet is found on the way.
            if upcomingQueue.count > songs {
                upcomingQueue = Array(upcomingQueue.prefix(songs))
                await rearranged(gen: gen)
            }
            songsLeft = songs
            await reply("Okay, \(songs) more and then I’ll stop.", gen: gen)
        case .timeLeft:
            if let timerEnds { await reply("\(DJLine.length(max(1, timerEnds.timeIntervalSinceNow))) to go.", gen: gen); break }
            await reply(DJLine.end(at: stopsAt, afterSong: stopsAfterSong, songs: songsLeft), gen: gen)
        case .songLeft:
            let left = max(0, (durationSeconds > 0 ? durationSeconds : song.durationSeconds ?? 0) - elapsedSeconds)
            await reply(left > 0 ? "\(DJLine.length(left)) left." : "I don’t know how long it is.", gen: gen)
        case .skip(let seconds):
            restorePreInterruptState()
            performSeek(to: elapsedSeconds + seconds)
        case .jump(let seconds):
            restorePreInterruptState()
            performSeek(to: seconds)
        case .stop(let seconds):
            stop(at: Date() + seconds)
            await reply("Okay. " + DJLine.ending(.after(seconds)), gen: gen)
        case .stopAfterSong:
            cancelStop()
            stopsAfterSong = true
            await reply("Okay, this is the last one.", gen: gen)
        case .keepGoing:
            let isAboutMusic = !Set(Direction.plain(said)).isDisjoint(with: ["going", "stop", "ved"]) && (stopsAt != nil || stopsAfterSong || songsLeft != nil)
            if timerEnds != nil, !isAboutMusic {
                kitchenTimer?.cancel()
                timerEnds = nil
                await reply("Okay, no timer.", gen: gen)
                break
            }
            cancelStop()
            await reply("Okay, I’ll keep going.", gen: gen)
        case .repeatSong(let isOn):
            if isOn, let currentTrack, !limits.allows(currentTrack, knowledge: knowledge) {
                acknowledge("Repeating would go against your limits.")
                break
            }
            await setRepeat(isOn)
            await reply(isOn ? "Okay, on repeat." : "Okay, back to the mix.", gen: gen)
        case .shuffle:
            guard upcomingQueue.count > 1 else {
                acknowledge("There’s nothing to shuffle yet.")
                break
            }
            upcomingQueue.shuffle()
            await rearranged(gen: gen)
            await reply("Okay, shuffled.", gen: gen)
        case .volumeAt(let level):
            if service.hasOwnPlayer { acknowledge("\(service.name) listens to the buttons on the side."); break }
            audioDirector.setVolume(level)
            acknowledge(level > 1 ? "This one goes to eleven." : level == 0 ? "Nearly silent." : "\(Int((level * 100).rounded())) percent.")
        case .advance(let songs):
            upcomingQueue.removeFirst(min(songs - 1, upcomingQueue.count))
            await rearranged(gen: gen)
            guard isCurrent(gen) else { return true }
            await skipAndPivot(gen: gen)
        case .back(let songs):
            guard recentHistory.indices.contains(songs) else {
                acknowledge(recentHistory.count > 1 ? "That’s further back than I remember." : "There’s nothing to go back to yet.")
                break
            }
            await playAgain(recentHistory[songs], then: [song] + upcomingQueue, from: 0, line: "Okay, back to \(recentHistory[songs].plainTitle).", gen: gen)
        case .playNumber(let number), .removeNumber(let number):
            guard let next = number < 0 ? upcomingQueue.last : upcomingQueue.dropFirst(number - 1).first else {
                acknowledge(upcomingQueue.isEmpty ? "I haven’t picked the next ones yet." : "There are only \(upcomingQueue.count) in the queue.")
                break
            }
            if case .playNumber = command { restorePreInterruptState(); await playQueuedTrack(next, gen: gen); break }
            removeQueuedTrack(next)
            if !service.hasOpenQueue { await rebuildCurrentStream(at: elapsedSeconds, gen: gen) }
            await reply("Okay, \(next.plainTitle) is out.", gen: gen)
        case .removeFew(let songs):
            upcomingQueue.removeFirst(min(songs, upcomingQueue.count))
            await rearranged(gen: gen)
            await reply(upcomingQueue.first.map { "Okay. \($0.plainTitle) is next now." } ?? "Okay, they’re out.", gen: gen)
        case .removeArtist:
            let theirs = upcomingQueue.filter { $0.artist.components(separatedBy: ", ").contains { SongRequest.likeness($0, song.leadArtist) >= 0.95 } }
            upcomingQueue.removeAll { theirs.map(\.id).contains($0.id) }
            if !theirs.isEmpty { await rearranged(gen: gen) }
            await reply(theirs.isEmpty ? "There’s nothing more by \(song.leadArtist) in the queue." : "Okay, no more \(song.leadArtist) in the queue.", gen: gen)
        case .queueLength:
            let minutes = Int((TimedSet.length(of: upcomingQueue) / 60).rounded())
            await reply(upcomingQueue.isEmpty ? "Nothing yet. I pick the next ones along the way." : "\(upcomingQueue.count == 1 ? "One song" : "\(upcomingQueue.count) songs")\(minutes > 1 ? ", about \(DJLine.length(Double(minutes) * 60))" : "").", gen: gen)
        case .timer(let seconds):
            await reply("Okay. " + setTimer(for: seconds, said: said), gen: gen)
        case .addTime(let seconds):
            if let timerEnds { await reply("Okay. " + setTimer(for: timerEnds.timeIntervalSinceNow + seconds, said: said), gen: gen); break }
            stop(at: (stopsAt ?? Date()) + seconds)
            await reply("Okay. " + DJLine.end(at: stopsAt, afterSong: false, songs: nil), gen: gen)
        case .stopAfterQueue:
            let songs = upcomingQueue.count
            cancelStop()
            (songsLeft, stopsAfterSong) = (songs > 0 ? songs : nil, songs == 0)
            await reply(songs == 0 ? "Okay, this is the last one." : "Okay, I’ll stop when these \(songs + 1) are done.", gen: gen)
        case .fromEnd(let seconds):
            restorePreInterruptState()
            performSeek(to: max(0, (durationSeconds > 0 ? durationSeconds : song.durationSeconds ?? 0) - seconds))
        case .share(let part):
            restorePreInterruptState()
            performSeek(to: (durationSeconds > 0 ? durationSeconds : song.durationSeconds ?? 0) * part)
        case .volume(let up):
            if service.hasOwnPlayer { acknowledge("\(service.name) listens to the buttons on the side.") }
            else if audioDirector.changeVolume(up: up) { acknowledge(up ? "A bit louder." : "A bit quieter.") }
            else { acknowledge(up ? "That’s my loudest. The buttons on the side do the rest." : "That’s as quiet as I go.") }
        }
        return true
    }

    /// “Jazz like Miles Davis”, “a techno remix of Dreams”: the style is only half of it.
    private static func pointsAtSomeone(_ request: String) -> Bool {
        let words = Set(Direction.plain(request))
        return mentionsArtist(request) || !words.isDisjoint(with: ["by", "like", "from", "of", "version", "versions", "remix", "remixes", "cover", "covers", "called", "album", "song", "track", "his", "her", "their", "this", "that", "between", "answer",
                                        "af", "med", "som", "sang", "nummer", "hans", "hendes", "deres", "den", "det", "mellem", "svar"])
    }

    /// “If Daft Punk and Miles Davis had a baby” isn't about punk.
    private static func mentionsArtist(_ request: String) -> Bool {
        let words = Direction.plain(request)
        for length in stride(from: 4, through: 1, by: -1) where words.count >= length {
            for start in 0...(words.count - length) {
                let name = words[start..<start + length].joined(separator: " ")
                // One short word can be anything. A style is a style, even when a band is called that.
                guard name.count >= 4, StyleBook.style(named: name) == nil, Direction.understand(name) == nil else { continue }
                if Crate.entry(for: name) != nil || length > 1 && CatalogueEar.shared.knows(artist: name) { return true }
            }
        }
        return false
    }

    private static let nobody: Set<String> = [
        "talking", "speaking", "talk", "ads", "adverts", "commercials", "surprises", "questions", "jokes", "notifications", "buffering", "skipping", "stopping", "repeats", "repeating", "minutes", "hours", "between", "please",
        "snak", "reklamer", "overraskelser", "spørgsmål"
    ]

    /// False when there's nobody the words could mean.
    private func carryOut(_ exclusion: Exclusion, said: String, gen: UInt64) async -> Bool {
        let term: String, name: String
        switch exclusion.target {
        case .song:
            guard let song = currentTrack else { return false }
            (term, name) = (DJCandidateRanker.BanFilter.term(for: song), song.plainTitle)
        case .artist:
            guard let artist = currentTrack?.leadArtist else { return false }
            (term, name) = (artist, artist)
        case .named(let words):
            // In the listener's own spelling, or the artist's when it's one of the last ones.
            let heard = ([currentTrack].compactMap(\.self) + upcomingQueue + recentHistory).map(\.leadArtist).first { $0.caseInsensitiveCompare(words) == .orderedSame }
            (term, name) = (heard ?? words.capitalized, heard ?? words.capitalized)
        }
        history.begin(said)
        if exclusion.isForNow { memory.leaveOut(term, until: Date() + 8 * 3600) } else { memory.addPreference(term, isBan: true) }
        let blocked = DJCandidateRanker.BanFilter([term])
        if let activeDirection, blocked.matches(activeDirection) { self.activeDirection = nil }
        if let direction, blocked.matches(direction.text) { self.direction = nil }
        for track in upcomingQueue where blocked.matches(track) { removeQueuedTrack(track) }
        if let currentTrack, blocked.matches(currentTrack) {
            preface = exclusion.isForNow ? "Okay, no \(name) for now." : DJLine.blocked(name)
            await stopCurrentRecording(gen: gen, continuePlaying: preInterruptState == .playing)
        } else {
            await reply(exclusion.isForNow ? "Okay, no \(name) for now." : DJLine.blocked(name), gen: gen)
        }
        return true
    }

    /// “I love techno.” – “I’ll remember that.” – “No, forget it.”
    private func takeBack(_ words: String, requested: Bool = false, gen: UInt64) async -> Bool {
        let last = (noted: noted, forgotten: forgotten)
        (noted, forgotten) = (nil, nil)
        let text = Direction.plain(words).joined(separator: " ")
        if let noted = last.noted, Date().timeIntervalSince(noted.at) < 600, requested || MemoryCommand.forgetting.matches(text) || Phrase.undo.matches(text) {
            history.begin(words)
            forgotten = (memory.forget(noted.note), Date())
            await reply("Okay, forgotten.", gen: gen)
            return true
        }
        if let forgotten = last.forgotten, Date().timeIntervalSince(forgotten.at) < 600, requested || MemoryCommand.keeping.matches(text) || Phrase.undo.matches(text) {
            history.begin(words)
            await bringBack(forgotten.gone)
            await reply("Okay, I’ll keep it.", gen: gen)
            return true
        }
        return false
    }

    func bringBack(_ gone: Forgotten) async {
        memory.restore(gone)
        for (song, _) in gone.hearts { lovedTrackIDs.insert(song.id) }
        syncHearts()
        await diary.restore(gone.history)
        await diary.restore(asks: gone.asks)
        if let before = gone.dreams { dreams.restore(before) }
    }

    /// It's gone from what they asked for as well, and no dream brings it back. Returns both, for a change of mind.
    func forget(_ topic: DreamTopic) async -> Forgotten {
        var gone = Forgotten()
        gone.asks = await diary.forget(asks: topic)
        gone.dreams = dreams.forget(topic)
        return gone
    }

    /// False when it means nothing here, so the words can still be about the music.
    private func carryOut(_ command: MemoryCommand, said: String, gen: UInt64) async -> Bool {
        func resolved(_ words: String) -> String { Phrase.pronouns.contains(words) ? currentTrack?.leadArtist ?? words : words }
        var gone: Forgotten, line: String
        switch command {
        case .allow(let words):
            gone = memory.allow(resolved(words))
            guard let name = gone.allowed.first else { return false }
            line = "Okay, \(name) can play again."
        case .unlearn(let words):
            guard let (all, answer) = await unlearn(resolved(words)) else { return false }
            (gone, line) = (all, answer)
        case .forget(let words, let depth):
            let name = resolved(words), blocked = memory.allow(name)
            gone = memory.forget(about: name)
            if depth == .everything, let (all, _) = await unlearn(name, withHistory: true) { gone.add(all) }
            gone.add(blocked)
            if gone.isEmpty {
                guard depth != .maybe else { return false }
                line = "I hadn’t written anything down about \(name)."
            } else {
                line = gone.notes.count == 1 ? gone.allowed.first.map { "Okay, \($0) can play again." } ?? "Okay, I’ve forgotten that." : "Okay, I’ve forgotten all of that."
            }
        }
        guard isCurrent(gen) else { return true }
        history.begin(said)
        if !gone.isEmpty { forgotten = (gone, Date()) }
        await reply(line, gen: gen)
        return true
    }

    /// What they said about an artist or a style goes, with what Juju concluded from it. What played stays in the
    /// history unless they meant everything.
    private func unlearn(_ words: String, withHistory: Bool = false) async -> (Forgotten, String)? {
        if NamedMusic.isArtist(words) {
            let name = Crate.entry(for: words)?.name ?? words.capitalized
            var gone = memory.forget(artist: name)
            for (song, _) in gone.hearts { lovedTrackIDs.remove(song.id) }
            syncHearts()
            if withHistory { gone.history = await diary.forget(artist: name) }
            gone.add(await forget(.artist(name)))
            return (gone, gone.isEmpty ? "Okay. I hadn’t written \(name) down anyway." : "Okay, I’ve forgotten that you like \(name).")
        }
        if let style = StyleBook.style(named: words) {
            var gone = memory.forget(style: style.name)
            gone.add(await forget(.style(style.name)))
            return (gone, "Okay, I’ve forgotten that you like \(style.name.lowercased()).")
        }
        var gone = memory.forget(about: words)
        // “Forget that I like slow songs.”
        if let topic = Direction.understand(words).flatMap({ DreamTopic(Direction($0)) }) { gone.add(await forget(topic)) }
        return gone.isEmpty ? nil : (gone, "Okay, I’ve forgotten that.")
    }

    /// Hands the player the new order. Some only take songs at the end of their queue.
    private func rearranged(gen: UInt64) async {
        if !service.hasOpenQueue { await rebuildCurrentStream(at: elapsedSeconds, gen: gen) }
        else { await syncUpcomingProviderQueue(upcomingQueue, replacing: true) }
    }

    /// “Use Chirp instead”, “talk less”, “open my liked songs”
    private func carryOut(_ setting: SettingCommand, said: String, gen: UInt64) async {
        history.begin(said)
        let defaults = UserDefaults.standard
        switch setting {
        case .character(let wanted):
            var look = CompanionLook(saved: defaults.data(forKey: "mai.companion") ?? Data())
            look.character = wanted ?? (look.character == .stereo ? .chirp : .stereo)
            defaults.set(try? JSONEncoder().encode(look), forKey: "mai.companion")
            await reply(look.character == .chirp ? "Chirp here. Same songs, more feathers." : "Stereo’s back.", gen: gen)
        case .pads(let colour?):
            var look = CompanionLook(saved: defaults.data(forKey: "mai.companion") ?? Data())
            look.pads = colour
            defaults.set(try? JSONEncoder().encode(look), forKey: "mai.companion")
            await reply(colour == .album ? "I’ll match the cover." : "\(colour.name) it is.", gen: gen)
        case .pads(nil):
            await reply("I’ve got pink, tangerine, blue, mint, or the colour of the cover.", gen: gen)
        case .disc(let id):
            var look = PlayerLook(saved: defaults.data(forKey: "mai.player") ?? Data())
            look.disc = id
            defaults.set(try? JSONEncoder().encode(look), forKey: "mai.player")
            await reply(look.discItem.story, gen: gen)
        case .talks(let isOn):
            settings.talksBetweenSongs = isOn
            if isOn { await reply("Good to be back.", gen: gen) } else { acknowledge("Okay, I’ll only write.") }
        case .voice(let wanted):
            let all = DJVoice.allCases, now = all.firstIndex(of: settings.djVoice) ?? 0
            settings.djVoice = wanted ?? all[(now + 1) % all.count]
            await reply("How’s this? I’m \(settings.djVoice.name).", gen: gen)
        case .source(nil):
            await reply("I play from \(MusicProviderKind.choices.map(\.displayName).formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))). Nothing else yet.", gen: gen)
        case .source(let kind?):
            if kind == activeProviderKind {
                await reply("That’s where we are.", gen: gen)
            } else if sources.status(of: kind).isReady {
                acknowledge("Okay, \(kind.displayName) from here.")
                play(from: kind)
            } else {
                await show(.page(.music(kind)), gen: gen)
            }
        case .whichSource:
            await reply(currentTrack == nil ? "I play from \(activeProviderKind.displayName)." : "From \(activeProviderKind.displayName).", gen: gen)
        case .show(.lyrics(true)) where currentTrack == nil, .share where currentTrack == nil:
            acknowledge("Play something first.")
        case .show(.lyrics(true)) where service.terms.lyrics && !isLoadingLyrics && currentLyrics?.isEmpty != false:
            acknowledge(currentLyrics?.isInstrumental == true ? "This one has no words." : "I couldn’t find the words to this one.")
        case .show(let wish):
            await show(wish, gen: gen)
        case .share:
            if let currentTrack { await show(.share(currentTrack), gen: gen) }
        case .accounts:
            wish = .page(.music())
            await reply("Your accounts are here.", gen: gen)
        case .delete:
            wish = .page(.privacy)
            await reply("You can delete it here. It asks once more first.", gen: gen)
        }
    }

    /// The stage can only show something once the conversation has left it.
    private func show(_ wanted: StageWish, gen: UInt64) async {
        await endSteeringForTransport(gen: gen)
        if isCurrent(gen) { wish = wanted }
    }

    /// Songs by name, in the order they were said.
    private func play(_ list: SongList, said: String, gen: UInt64) async -> Bool {
        state = .thinking
        guard await bridgeReady(for: .request(said), gen: gen) else { return true }
        let songs = limits.filter(await find(list.names.map { ($0, nil) }), knowledge: knowledge)
        guard isCurrent(gen) else { return true }
        guard songs.count >= 2, songs.count >= list.names.count - 1 else { return false }
        history.begin(said)
        let missing = list.names.count > songs.count ? " I couldn’t find one of them." : ""
        guard list.isNext, currentTrack != nil else {
            await playList(songs, intro: "Okay, in that order." + missing, gen: gen)
            return true
        }
        upcomingQueue = prepending(songs)
        requestedIDs.formUnion(songs.map(\.id))
        await rearranged(gen: gen)
        guard isCurrent(gen) else { return true }
        noteQueued(songs[0])
        await reply("Okay, \(songs.map(\.plainTitle).formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))) after this." + missing, gen: gen)
        return true
    }

    /// Nil when there are too few to speak of.
    private func songs(about topic: Topic, for occasion: Occasion? = nil, isGeneral: Bool = false, from era: String? = nil) async -> [Track]? {
        if !service.hasPublicLists, occasion?.isSound != true {
            // Nobody's playlists can be read there.
            if SongTitle.isChristmas(topic.words) { return await carols(0..<4) }
            let styles = Occasion.styles(for: topic.words)
            guard styles.count > 1 else { return styles.isEmpty ? nil : await songs(for: Direction(style: styles[0])) }
            async let one = songs(for: Self.direction(of: styles[0])), two = songs(for: Self.direction(of: styles[1]))
            let blocks = [await one, await two].map { $0.filter { !Occasion.clashes($0.title, with: topic.words) } }.filter { $0.count > 2 }
            return blocks.isEmpty ? nil : blocks.count == 1 ? blocks[0] : TakingTurns.weave(blocks)
        }
        if topicsWithout.contains(topic.words) { return nil }
        let queries = topic.searches(for: occasion, general: isGeneral)
        var found = await Topic.pool(queries, from: activeProvider)
        if found == nil, !Task.isCancelled { found = await Topic.pool(queries, from: activeProvider) }
        guard let found, !Task.isCancelled else { return nil }
        let bans = DJCandidateRanker.BanFilter(memory.bannedArtists())
        var fitting = limits.filter(found.filter { !bans.matches($0) && !(occasion?.isForKids == true && $0.isExplicit == true) && topic.suits(knowledge.facts(for: $0)) }, knowledge: knowledge)
        // “Shape of You” is on lists of the 2020s, and it's from 2017.
        if let span = era.flatMap(Years.span) { fitting.removeAll { song in knowledge.facts(for: song)?.year.map { !span.contains($0) } ?? false } }
        let taste = makeContext(library: ([], [])).taste, love = taste.artistLoveAffinities, today = Date() - 8 * 3600
        let local = occasion?.isSound != true && occasion?.isForKids != true && topic.phrase.range(of: #"\b(?:dansk\w*|børn\w*|jule?\w*|nytår\w*|fest|fredagsbar|music from|from)\b"#, options: .regularExpression) == nil
        if local {
            fitting = Crowd.near(fitting, loving: love.filter { $0.value > 0 }.map(\.key), isAboutAnything: isGeneral || occasion != nil)
        }
        let festive = SongTitle.isChristmas(topic.phrase) || topic.phrase.contains("jule")
        let familiar = occasion?.label == "songs everyone knows"
        let songs = Topic.arrange(fitting, loving: love, isFestive: festive, isSound: occasion?.isSound == true,
                                  familiarOnly: familiar, preferKnown: local,
                                  hasHeard: { taste.lastPlayed($0).map { $0 > today } ?? false })
        if (festive || familiar) && !songs.isEmpty { return songs }
        // A list picked by hand may be short. There are only so many winners of the Melodi Grand Prix.
        guard songs.count >= (occasion == nil ? 8 : 5) else { topicsWithout.insert(topic.words); return nil }
        return songs
    }

    /// The first ten now, and the rest of the list when they run out.
    private func play(_ songs: [Track], about topic: Topic, for occasion: Occasion? = nil, heading wanted: Direction? = nil, line: String? = nil, gen: UInt64) async {
        // A night of rain says nothing about what someone likes.
        if !memory.isPrivate, occasion?.isSound != true { await catalog.ingest(songs) }
        guard isCurrent(gen) else { return }
        let heading = wanted ?? Direction(style: topic.words)
        // Say it back the way they said it: “James Bond themes”.
        let said = conversation?.request ?? ""
        let name = occasion?.label(for: topic.words) ?? said.range(of: topic.phrase, options: [.caseInsensitive, .diacriticInsensitive]).map { String(said[$0]) } ?? topic.phrase
        var size = wantedSize.map { SetOrder(topic.words, $0) }
        let now = size?.take(songs).count ?? (wantedEnd == nil && stopsAt == nil ? 10 : songs.count)
        var plan = DJPlan(tracks: Array(songs.prefix(now)), spokenIntro: line ?? DJLine.topic(name), mood: DJLine.mood(in: topic.words) ?? .golden, updatedDirection: topic.words)
        // Christmas may come, and an hour of rain is no mistake.
        plan.isList = occasion != nil
        await applyPlan(plan, userRequested: true, heading: heading, gen: gen)
        guard isCurrent(gen) else { return }
        topicShelf = (topic.words, Array(songs.dropFirst(now)))
        endless = occasion?.isSound == true ? songs : []
    }

    /// False when nobody has made a list for it.
    private func play(_ occasion: Occasion, said: String, gen: UInt64) async -> Bool {
        state = .thinking
        guard await bridgeReady(for: .request(said), gen: gen) else { return true }
        if occasion.alternates {
            async let one = songs(about: Topic(list: occasion.lists[0]), for: occasion)
            async let two = songs(about: Topic(list: occasion.lists[1]), for: occasion)
            let sets = [await one, await two].compactMap(\.self)
            guard isCurrent(gen) else { return true }
            if sets.count == 2 {
                history.begin(said)
                await play(TakingTurns.weave(sets), about: Topic(list: occasion.lists[0]), for: occasion, line: occasion.line, gen: gen)
                return true
            }
        }
        for list in occasion.lists {
            let topic = Topic(list: list), songs = await songs(about: topic, for: occasion)
            guard isCurrent(gen) else { return true }
            guard let songs else { continue }
            history.begin(said)
            await play(songs, about: topic, for: occasion, line: occasion.line, gen: gen)
            if occasion.showsLyrics, isCurrent(gen) { wish = .lyrics(true) }
            return true
        }
        return false
    }

    /// Birthdays and anthems. False when the catalogue has none.
    private func play(_ ceremony: Ceremony, said: String, gen: UInt64) async -> Bool {
        guard let search = ceremony.search else {
            history.begin(said)
            await reply("Which country’s?", gen: gen)
            if isCurrent(gen) { asked = { Direction.plain($0).count <= 4 ? "the national anthem of " + $0 : nil } }
            return true
        }
        state = .thinking
        guard await bridgeReady(for: .request(said), gen: gen) else { return true }
        let hits = ((try? await makeTools().searchCatalog(search.words, 10)) ?? []).filter { !LocalHeuristicAgent.isHardUnofficialVariant($0) && SongTitle.fold($0.title).contains(SongTitle.fold(search.title)) }
        guard isCurrent(gen) else { return true }
        guard let song = hits.first(where: { NamedMusic.isWellKnown($0) }) ?? hits.first else { return false }
        history.begin(said)
        await applyPlan(DJPlan(tracks: [song], spokenIntro: ceremony.line ?? "", mood: .upbeat, updatedDirection: nil, directRequestTrackID: song.id), userRequested: true, isSecret: ceremony.line != nil, gen: gen)
        return true
    }

    /// True when it's somebody or something the app can leave out.
    private func leaveOut(_ except: Except) -> Bool {
        let name = except.left
        if NamedMusic.isArtist(name) {
            memory.leaveOut(Crate.entry(for: name)?.name ?? name, until: Date() + 8 * 3600)
            return true
        }
        // “Shu-bi-dua men ikke Vuggevise”
        let artist = except.wish.replacing(#/(?i)^(?:(?:please|can you|kan du|play|put on|spil|sæt|some|something by|noget(?: med| af)?|lidt|more|mere) )+/#, with: "")
        guard NamedMusic.isArtist(artist) else {
            // “Pop, but nothing from the charts” names nobody.
            guard !["the", "a", "an", "my", "his", "her", "their", "de", "den", "det", "mine"].contains(Direction.plain(name)[0]), Direction.understand(artist) == nil else { return false }
            exceptTitle = name
            return true
        }
        limits.omitted.insert(Track.recordingKey(title: name, artistKey: artist, id: ""))
        return true
    }

    /// “Stick Waterloo at the end.”
    private func line(up name: String, said: String, gen: UInt64) async -> Bool {
        state = .thinking
        guard await bridgeReady(for: .request(said), gen: gen) else { return true }
        let song = limits.filter(await find([(name, nil)]), knowledge: knowledge).first
        guard isCurrent(gen) else { return true }
        guard let song else { return false }
        history.begin(said)
        upcomingQueue.removeAll { $0.id == song.id }
        upcomingQueue.append(song)
        requestedIDs.insert(song.id)
        await rearranged(gen: gen)
        guard isCurrent(gen) else { return true }
        noteQueued(song)
        await reply(upcomingQueue.count == 1 ? DJLine.queued(song) : "Okay, \(song.plainTitle) comes last.", gen: gen)
        return true
    }

    // MARK: - One After the Other

    /// One of theirs, one of the others'. False when it isn't about two artists or two styles.
    private func play(_ turns: TakingTurns, said: String, gen: UInt64) async -> Bool {
        let areArtists = turns.names.allSatisfy(NamedMusic.isArtist)
        guard areArtists || turns.isCertain && turns.names.allSatisfy({ Direction.understand($0)?.style != nil }) else { return false }
        state = .thinking
        guard await bridgeReady(for: .request(said), gen: gen) else { return true }
        let provider = activeProvider, names = turns.names
        async let one = areArtists ? try? provider.fetchTopSongs(by: names[0]) : try? provider.fetchTopic(names[0])
        async let two = areArtists ? try? provider.fetchTopSongs(by: names[1]) : try? provider.fetchTopic(names[1])
        let found = [await one ?? [], await two ?? []], bans = DJCandidateRanker.BanFilter(memory.bannedArtists())
        guard isCurrent(gen) else { return true }
        let sets = zip(names, found).map { name, songs in
            let official = songs.filter { !LocalHeuristicAgent.isHardUnofficialVariant($0) && !LocalHeuristicAgent.isLongFormOrMixSpam($0) && !SongTitle.isChristmas($0.title) && !bans.matches($0) }
            let theirs = areArtists ? official.filter { $0.artist.components(separatedBy: ", ").contains { SongRequest.likeness($0, name) >= 0.75 } } : official
            return Array(excludingDuplicates(limits.filter(theirs, knowledge: knowledge), of: []).prefix(8))
        }
        guard sets.allSatisfy({ $0.count >= 3 }) else { return false }
        history.begin(said)
        let called = areArtists ? sets.compactMap { NamedMusic.leadArtist(of: $0) } : names
        await playList(TakingTurns.weave(sets), intro: "\(called.joined(separator: " and ")), taking turns.", gen: gen)
        return true
    }

    /// “Warm up with disco, then go full techno.”
    private func play(_ parts: TwoParts, said: String, gen: UInt64) async -> Bool {
        guard let one = Direction.understand(parts.first).map({ Direction($0) }), let two = Direction.understand(parts.second).map({ Direction($0) }) else { return false }
        state = .thinking
        guard await bridgeReady(for: .request(said), gen: gen) else { return true }
        let first = await songs(for: one), second = await songs(for: two)
        guard isCurrent(gen) else { return true }
        let after = excludingDuplicates(second, of: first)
        guard first.count >= 3, after.count >= 3 else { return false }
        history.begin(said)
        await applyPlan(DJPlan(tracks: Array(first.prefix(5)) + Array(after.prefix(7)), spokenIntro: "\(one.text.prefix(1).uppercased() + one.text.dropFirst()) first, then \(two.text).", mood: .golden, updatedDirection: two.text),
                        userRequested: true, heading: two, gen: gen)
        return true
    }

    /// The songs for a direction, before anything plays.
    private func songs(for wanted: Direction) async -> [Track] {
        var wanted = wanted
        wanted.rejected = styleCorrections
        let artists = wanted.hasNamedStyle ? [] : Crate.artists(for: wanted) ?? []
        let context = await buildContext(), tools = makeTools()
        if wanted.hasNamedStyle || !artists.isEmpty { return sanitizeTracks(await dj.planSet(for: wanted, artists: artists, line: "", context: context, tools: tools).tracks, allowTrackID: nil) }
        if let topic = Topic(named: wanted.text), let songs = await songs(about: topic) { return songs }
        guard case .play(let plan)? = try? await heuristicAgent.handleUserRequest("play " + wanted.text, context: context, tools: tools) else { return [] }
        return sanitizeTracks(plan.tracks, allowTrackID: nil)
    }

    /// Every list that answers in time. A slow one is asked again, because by then the bridge has it.
    private func topics(_ names: [(key: Int, list: String)]) async -> [Int: [Track]] {
        let provider = activeProvider
        var lists: [Int: [Track]] = [:]
        for _ in 0..<2 {
            let missing = names.filter { lists[$0.key]?.isEmpty != false }
            guard !missing.isEmpty, !Task.isCancelled else { break }
            await withTaskGroup(of: (Int, [Track])?.self) { group in
                for (key, list) in missing { group.addTask { (key, (try? await provider.fetchTopic(list)) ?? []) } }
                group.addTask {
                    try? await Task.sleep(for: .seconds(4))
                    return nil
                }
                var waiting = missing.count
                while waiting > 0, let answer = await group.next(), let (key, songs) = answer {
                    lists[key] = songs
                    waiting -= 1
                }
                group.cancelAll()
            }
        }
        return lists
    }

    /// One for every decade, from what people call the hits of it.
    private func play(_ decades: Decades, said: String, gen: UInt64) async -> Bool {
        state = .thinking
        guard await bridgeReady(for: .request(said), gen: gen) else { return true }
        let lists = await topics(decades.years.map { ($0, decades.list(for: $0)) })
        guard isCurrent(gen) else { return true }
        let bans = DJCandidateRanker.BanFilter(memory.bannedArtists())
        var songs: [Track] = []
        for year in decades.years {
            let good = Crowd.near(limits.filter(lists[year] ?? [], knowledge: knowledge, after: songs), isAboutAnything: true).filter { song in
                // People put songs from the sixties on their lists of the fifties.
                let released = knowledge.facts(for: song)?.year ?? song.releaseYear
                return !bans.matches(song) && !LocalHeuristicAgent.isHardUnofficialVariant(song) && !song.isChristmas && !songs.contains { $0.leadArtist == song.leadArtist }
                    && released.map { (year..<(year + 10)).contains($0) } ?? true
            }
            if let song = good.prefix(12).randomElement() { songs.append(song) }
        }
        guard songs.count >= max(3, decades.years.count - 2) else { return false }
        history.begin(said)
        await playList(songs, intro: "One from every decade, starting in the \(decades.years[0] % 100)s.", gen: gen)
        return true
    }

    /// The hits of a year, or of all the years before one. False when there are too few.
    private func play(_ years: Years, said: String, gen: UInt64) async -> Bool {
        let before = limits.years
        if years.isRule { limits.years = years.range }
        if let music = years.music, let steer = Direction.understand("music " + music) {
            var wanted = Direction(steer)
            wanted.era = years.era
            history.begin(said)
            await self.steer(to: wanted, change: nil, gen: gen)
            return true
        }
        state = .thinking
        guard await bridgeReady(for: .request(said), gen: gen) else { return true }
        let songs = await songs(in: years)
        guard isCurrent(gen) else { return true }
        guard songs.count >= 8 else {
            limits.years = before
            if let wider = years.wider { return await play(wider, said: said, gen: gen) }
            return false
        }
        history.begin(said)
        var heading = Direction()
        heading.era = years.era
        await play(songs, about: Topic(list: heading.text), heading: heading, line: years.line, gen: gen)
        return true
    }

    private func songs(in years: Years) async -> [Track] {
        let provider = activeProvider, wanted = years.lists
        var lists = await withTaskGroup(of: (Int, [Track]).self) { group in
            for (index, list) in wanted.enumerated() {
                let queries = Topic.yearQueries(list.name, listCount: wanted.count)
                group.addTask { (index, await Topic.pool(queries, from: provider) ?? []) }
            }
            var lists = [[Track]](repeating: [], count: wanted.count)
            for await (index, songs) in group { lists[index] = songs }
            return lists
        }
        let bans = DJCandidateRanker.BanFilter(memory.bannedArtists()), taste = makeContext(library: ([], [])).taste, love = taste.artistLoveAffinities, today = Date() - 8 * 3600
        for (index, list) in wanted.enumerated() {
            lists[index] = Crowd.near(limits.filter(lists[index], knowledge: knowledge), loving: love.filter { $0.value > 0 }.map(\.key), isAboutAnything: true)
                // The 1975 are on every list of 1975.
                .filter { !bans.matches($0) && !$0.artist.contains(String(list.span.lowerBound)) && years.fits(knowledge.facts(for: $0)?.year ?? $0.releaseYear, on: list.span) }
        }
        // One from each in turn, and not always the sixties first.
        if years.range.count > 1 { lists.shuffle() }
        return Topic.arrange(Topic.interleave(lists), loving: love, hasHeard: { taste.lastPlayed($0).map { $0 > today } ?? false })
    }

    // MARK: - A set in parts

    /// Exactly as many as they said. After that the mix goes on from there.
    private func play(_ count: Int, by artist: String, said: String, gen: UInt64) async -> Bool {
        state = .thinking
        guard await bridgeReady(for: .request(said), gen: gen) else { return true }
        let songs = await find(.artist(artist))
        guard isCurrent(gen) else { return true }
        guard songs.count >= min(count, 3) else { return false }
        history.begin(said)
        // Not always the same ones: any of the best known, in their own order.
        let chosen = Set(songs.prefix(max(count + 3, count * 2)).shuffled().prefix(count).map(\.id))
        await applyPlan(DJPlan(tracks: songs.filter { chosen.contains($0.id) }, spokenIntro: "\(count == 1 ? "One" : "\(count)") by \(songs[0].leadArtist).", mood: .golden, updatedDirection: "More like \(artist)"), userRequested: true, heading: Direction(artist: artist), gen: gen)
        return true
    }

    /// “Sad”, “1984”, “Queen” or “Bohemian Rhapsody”, understood the way it is when a listener says it.
    private func songs(saying words: String) async -> [Track] {
        if words == SetPlan.mix { return (try? await curatePlan(reason: .autonomous).tracks) ?? [] }
        if let years = Years(words) ?? Years("music from " + words), years.music == nil { return await find(.years(years.range)) }
        if let occasion = Occasion(words) {
            for list in occasion.lists { if let songs = await songs(about: Topic(list: list), for: occasion) { return songs } }
        }
        if let steer = Direction.understand("music " + words), !steer.isEmpty {
            let wanted = Direction(steer)
            for list in wanted.lists { if let songs = await songs(about: Topic(list: list), isGeneral: true, from: wanted.era) { return songs } }
            return await songs(for: wanted)
        }
        let name = words.replacing(#/(?i)^(?:songs|music|something|sange|musik|noget) (?:by|from|af|med|fra) | (?:songs?|music|sange|musik)$/#, with: "")
        if NamedMusic.isArtist(name) {
            let hits = await find(.artist(name))
            if !hits.isEmpty { return hits }
        }
        if SongLibrary.shared.isTitle(name), let hits = try? await makeTools().searchCatalog(name, 8), let song = NamedMusic.known(name, in: hits, orFirst: true) { return [song] }
        if let topic = Topic(named: words), let songs = await songs(about: topic) { return songs }
        // Nobody made a list for a trip to Skagen, but for a trip.
        for list in Occasion.others(like: words) { if let songs = await songs(about: Topic(list: list), isGeneral: true) { return songs } }
        // A search always finds something. It only counts when it has to do with the words.
        let wanted = Set(SongTitle.fold(words).split(separator: " ").filter { $0.count > 2 })
        return await find(.search(words)).filter { !wanted.isDisjoint(with: SongTitle.fold("\($0.title) \($0.artist) \($0.album ?? "")").split(separator: " ")) }
    }

    /// Every part looked up at once, then put one after the other.
    private func songs(for plan: SetPlan, counted: Bool) async -> [Track] {
        let without = plan.without.map(SongTitle.fold), shares = plan.shares(counted: counted, seconds: wantedEnd.map { $0.date.timeIntervalSinceNow })
        var found = [[Track]](repeating: [], count: plan.parts.count)
        func pointsBack(_ words: String) -> Bool { words.wholeMatch(of: /(?i)(?:something|songs?|more|music|others?|noget|mere)? ?(?:like|similar to|som|der ligner) (?:it|that|them|this|those|det|den|dem)|(?:something|more|noget) (?:similar|lignende)/) != nil }
        await withTaskGroup(of: (Int, [Track]).self) { group in
            for (index, part) in plan.parts.enumerated() where index == 0 || !pointsBack(part.words) { group.addTask { (index, await self.songs(saying: part.words)) } }
            for await (index, songs) in group { found[index] = songs }
        }
        for (index, part) in plan.parts.enumerated() where index > 0 && pointsBack(part.words) {
            if let seed = found[index - 1].first { found[index] = await find(.like(seed, words: "")) }
        }
        var set: [Track] = [], seen = Set<String>(), ends: [Int] = []
        for (index, songs) in found.enumerated() {
            defer { ends.append(set.count) }
            var left = shares[index]
            for song in sanitizeTracks(songs, allowTrackID: nil) where left > 0 {
                guard !without.contains(where: { name in SongTitle.credits(song.artist).contains(name) || SongTitle.fold(song.artist).contains(name) }), seen.insert(song.normalizedDedupKey).inserted else { continue }
                set.append(song)
                left -= 1
            }
        }
        // “Every third one should be rock.”
        if let every = plan.every, ends.count == 2, ends[0] < set.count {
            var most = Array(set[..<ends[0]]), others = Array(set[ends[0]...]), woven: [Track] = []
            while !most.isEmpty || !others.isEmpty {
                let isOther = (woven.count + 1) % every == 0 && !others.isEmpty || most.isEmpty
                woven.append(isOther ? others.removeFirst() : most.removeFirst())
            }
            return woven
        }
        return set
    }

    /// Nil when it has only one part after all, or one of them can't be found.
    private func set(inParts utterance: String) async -> DJPlan? {
        var plan = SetPlan.spoken(utterance)
        if plan == nil, OnDeviceFoundationAgent.isSystemModelAvailable { plan = try? await SetPlan.of(utterance) }
        guard let plan, plan.parts.count >= 2 else { return nil }
        // How it was understood, before the songs are there.
        let names = plan.parts.map(\.name)
        let order = names.joined(separator: ", then ")
        conversation?.doing = order.prefix(1).uppercased() + order.dropFirst()
        toldAt = Date() + 60
        defer { toldAt = .distantPast }
        let counted = SetPlan.isCounted(utterance) || plan.every != nil, songs = await songs(for: plan, counted: counted)
        guard songs.count >= max(3, plan.parts.count) else { return nil }
        var set = DJPlan(tracks: songs, spokenIntro: plan.line, mood: .golden, updatedDirection: plan.parts[plan.parts.count - 1].words)
        set.isList = true
        return set
    }

    // MARK: - Tools for an agent

    /// Looks up what a model asks for. Nothing plays, and what the listener doesn't want stays out.
    private func find(_ tool: MusicTool) async -> [Track] {
        // Several at once would only flicker. The first one stands long enough to be read.
        if Date().timeIntervalSince(toldAt) > 0.9 {
            conversation?.doing = tool.doing
            toldAt = Date()
        }
        let found: [Track]
        switch tool {
        case .list(let name):
            found = await songs(about: Topic(list: name.lowercased())) ?? []
        case .years(let range):
            let years = Years(range), exact = await songs(in: years)
            if exact.count < 8, let wider = years.wider { found = await songs(in: wider) } else { found = exact }
        case .charts(let isDanish):
            var songs: [Track]?
            for list in isDanish ? ["danske hits", "nye danske hits"] : ["charts", "top 40"] where songs == nil { songs = await self.songs(about: Topic(list: list), isGeneral: true) }
            found = songs ?? []
        case .style(let direction):
            found = await songs(for: direction)
        case .artist(let name):
            found = (try? await activeProvider.fetchTopSongs(by: name)) ?? []
        case .album(let name):
            found = (try? await activeProvider.fetchAlbum(name)) ?? []
        case .like(let known, let words):
            var seed = known
            if seed == nil { seed = (try? await makeTools().searchCatalog(words, 5))?.first { !LocalHeuristicAgent.isHardUnofficialVariant($0) } }
            if let seed { found = (try? await makeTools().fetchRelated(seed, 20)) ?? [] } else { found = [] }
        case .search(let words):
            found = (try? await makeTools().searchCatalog(words, 12)) ?? []
        case .newReleases:
            found = await songs(about: Topic(list: "new releases"), isGeneral: true) ?? []
        case .liked:
            found = likedSongs.shuffled()
        }
        return sanitizeTracks(found, allowTrackID: nil).filter { !LocalHeuristicAgent.isHardUnofficialVariant($0) && !LocalHeuristicAgent.isLongFormOrMixSpam($0) }
    }

    // MARK: - An Agent's Hands

    /// The queue as an agent is changing it. None of it plays until the agent is done, so a wrong turn
    /// or a lost connection leaves everything as it was.
    private struct Draft {
        let said: String
        let before: [Track]
        /// A small model fills a blank with whatever is at hand, so its steps have to go back to what was said.
        var isTrusted = false
        var queue: [Track]
        /// A set the model chose song by song. The queue is what comes after it.
        var first: Track?
        var start: (what: String, amount: Amount?)?
        var orders: [SetOrder] = []
        /// Where songs went out. What comes in for them takes their place.
        var gap: (place: Int, count: Int)?
        var gone: [Track] = []
        /// Whether any song came in, once one was looked for.
        var hasFound: Bool?
        /// More of the same is in already.
        var hasMore = false
        var calls: [QueueTool] = []
        /// When the last step was done. Nil while one is under way.
        var restsSince: Date?
        var commands: [PlayerCommand] = []
        var connected = false
        var actions: [DJStep] = []
        var exclusions: [String] = []
        var answer: String?
        /// What Juju says about it afterwards. It comes from what really happened, never from the model.
        var lines: [String] = []

        func startsMusic(with limits: ListeningLimits) -> Bool {
            first != nil || start != nil || actions.contains { step in
                switch step.action {
                case .play, .playArtist, .playAlbum, .latest, .playSimilar, .adjust, .mix, .surprise, .addNext,
                     .playLyrics, .dreamMix, .playLiked, .playHistory, .resume, .timed, .playYears, .playSequence:
                    return true
                case .game: return PartyGame(rawValue: step.value) != nil
                case .schedule: return Later(step.value)?.now != nil
                case .limits:
                    var proposed = limits
                    return proposed.hear(step.value) != nil && proposed.active
                default: return false
                }
            }
        }

        var isChanged: Bool { start != nil || first != nil || !lines.isEmpty || !commands.isEmpty || !actions.isEmpty || answer != nil }
    }

    /// Whoever looks for songs while an order is being filled looks for many.
    private enum Filling { @TaskLocal static var isOn = false }
    private var isFilling: Bool { Filling.isOn }
    private var waiting: [Track] { draft?.queue ?? upcomingQueue }

    /// “Add another hour” is about the queue, unless the music was going to stop anyway. “Two more songs” before bed is the end.
    private func isAboutLength(_ command: PlayerCommand, said: String) -> Bool {
        switch command {
        case .addTime(let seconds): stopsAt == nil && timerEnds == nil && !stopsAfterSong && songsLeft == nil && (seconds >= 1800 || said.contains("add ") || QueueTool.concerns(said))
        case .stopAfter(let songs): songs > 5 && said.range(of: #"\b(?:stop|only|just|then|thats|last|enough|done|out|kun|bare|så|slut|sluk|nok|seng)\b"#, options: .regularExpression) == nil
        default: false
        }
    }

    /// A model gets the wish and the tools, and uses them as it sees fit. False when there is none, or it did nothing.
    private func letAgent(handle said: String, gen: UInt64) async -> Bool {
        guard let agent = queueAgent ?? (forceAgentOverride == nil && OnDeviceFoundationAgent.isSystemModelAvailable ? QueueAgent.work : nil) else { return false }
        state = .thinking
        guard await bridgeReady(for: .request(said), gen: gen) else { return true }
        draft = Draft(said: said, before: upcomingQueue, isTrusted: trustsQueueAgent, queue: upcomingQueue)
        #if DEBUG
        agentSteps = []
        #endif
        let scene = scene(of: upcomingQueue)
        await withTaskGroup(of: Void.self) { group in
            group.addTask { [weak self] in
                let hands: QueueAgent.Hands = { tool in
                    guard let self, self.actionGeneration == gen else { throw CancellationError() }
                    self.draft?.restsSince = nil
                    defer { self.draft?.restsSince = .now }
                    return try await Filling.$isOn.withValue(true) { try await self.use(tool) }
                }
                // The first time after a while, the model's files may still be on their way.
                for pause in [0.4, 1.2, 0] {
                    do { return try await agent(said, scene, hands) } catch {
                        guard pause > 0, await self?.draft?.calls.isEmpty == true else { return }
                        try? await Task.sleep(for: .seconds(pause))
                    }
                }
            }
            group.addTask { [weak self] in
                let end = Date.now + 15
                while .now < end, !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(100))
                    // A small model can go on thinking long after everything is done.
                    if let draft = await self?.draft, draft.isChanged, let rest = draft.restsSince, Date.now.timeIntervalSince(rest) > 3 { return }
                }
            }
            await group.next()
            group.cancelAll()
        }
        guard actionGeneration == gen, !Task.isCancelled else { return true }
        let done = draft
        draft = nil
        // Nothing came in for what was to go, so it stays.
        if let done, done.hasFound == false, let kept = done.gone.first {
            history.begin(said)
            await reply("I couldn’t find that, so \(done.gone.count == 1 ? kept.plainTitle + " stays" : "everything stays as it is").", gen: gen)
            return true
        }
        guard let done, done.isChanged else {
            // Without any model, “more” still means more of the same, and “take Chic out” takes Chic out.
            let isLess = QueueTool.wantsLess(said, of: upcomingQueue)
            guard currentTrack != nil, isLess || QueueTool.onlyWantsMore(said) else { return false }
            draft = Draft(said: said, before: upcomingQueue, queue: upcomingQueue)
            _ = try? await Filling.$isOn.withValue(true) { try await use(isLess ? .remove([]) : .add("same", howMuch: "", .end)) }
            guard isCurrent(gen), let simple = draft, simple.isChanged else { draft = nil; return false }
            draft = nil
            history.begin(said)
            await apply(simple, gen: gen)
            return true
        }
        history.begin(said)
        await apply(done, gen: gen)
        return true
    }

    /// What a model gets to see. Some services' songs may not reach one, so there it only gets the numbers.
    private func scene(of queue: [Track]) -> String {
        let clock = Date.now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "en_GB")))
        guard let currentTrack else { return "It's \(clock). Nothing is playing and the queue is empty." }
        let isHidden = !service.terms.models, kind = direction.flatMap { $0.isVague || isHidden && $0.artist != nil ? nil : $0.text }
        let lines = queue.enumerated().map { "\($0 + 1). \($1.plainTitle) by \($1.leadArtist) \(Int($1.durationSeconds ?? 0) / 60):\(String(format: "%02d", Int($1.durationSeconds ?? 0) % 60))" }
        let list = isHidden ? [] : lines.count > 24 ? lines.prefix(18) + ["…"] + lines.suffix(4) : lines[...]
        return "It's \(clock). Playing: \(isHidden ? "a song" : "\(currentTrack.plainTitle) by \(currentTrack.leadArtist)")\(kind.map { " (\($0))" } ?? "").\nThe queue has \(queue.count) songs, \(Int(SetOrder.length(of: queue) / 60)) minutes\(list.isEmpty ? "." : ":\n" + list.joined(separator: "\n"))"
    }

    #if DEBUG
    /// What a model did last, and what it was told. `./verify ask` shows it.
    private(set) var agentSteps: [String] = []
    #endif

    /// One step on the draft. The answer is for the model.
    private func use(_ wanted: QueueTool) async throws -> String {
        let answer = try await carry(out: wanted)
        #if DEBUG
        agentSteps.append("\(wanted) → \(answer.prefix { $0 != "\n" })")
        #endif
        return answer
    }

    private func carry(out wanted: QueueTool) async throws -> String {
        try Task.checkCancellation()
        guard let work = draft, work.calls.count < (work.isTrusted ? 30 : 4) else { throw CancellationError() }
        let tool = work.isTrusted ? wanted : wanted.placed(as: work.said)
        // A small model that repeats itself is done and doesn't know it.
        guard !work.calls.contains(tool) else { if work.isTrusted { return "That's done already." } else { throw CancellationError() } }
        draft?.calls.append(tool)
        switch tool {
        case .answer(let words):
            guard work.connected, work.calls.isEmpty else { return "Use the app’s reply." }
            draft?.answer = words
            return "Done."
        case .action(let action, let value):
            guard work.connected else { return "That needs another tool." }
            return try await stage(action, value, in: work)
        case .player(let words):
            guard work.isTrusted || Self.isSaid(words, in: work.said), let command = PlayerCommand(words) else { return "The player can't do that." }
            draft?.commands.append(command)
            return "Done."
        case .remove(let positions):
            // “Replace Good Times with …” while it's on: what comes in for it plays now.
            if !work.isTrusted, work.gap == nil, QueueTool.swaps(work.said), let currentTrack, QueueTool.named(in: work.said, among: work.queue).isEmpty, !QueueTool.named(in: work.said, among: [currentTrack]).isEmpty {
                draft?.gap = (1, 1)
                draft?.gone = [currentTrack]
                return "Done, it's out."
            }
            // Whoever is called by name can be found without the model, and sometimes it can't even see them.
            let named = work.isTrusted && service.terms.models ? [] : QueueTool.named(in: work.said, among: work.queue)
            let positions = work.isTrusted ? positions : QueueTool.places(in: work.said, among: work.queue) ?? positions
            let gone = !named.isEmpty ? named : Set(positions).sorted().compactMap { work.queue.indices.contains($0 - 1) ? work.queue[$0 - 1] : nil }, ids = Set(gone.map(\.id))
            if named.isEmpty, !service.terms.models, !QueueTool.pointsAtPlaces(work.said) { return "You can't see the songs, so nothing was removed." }
            guard !gone.isEmpty else { return "There are no songs at those positions." }
            guard work.isTrusted || work.lines.isEmpty || !work.calls.dropLast().contains(where: { if case .add = $0 { true } else { false } }) else { throw CancellationError() }
            let left = work.queue.filter { !ids.contains($0.id) }
            draft?.queue = left
            draft?.gap = (work.queue.firstIndex { ids.contains($0.id) }.map { $0 + 1 } ?? 1, gone.count)
            draft?.gone += gone
            // Nobody gets thrown out to come back with the next few songs.
            if let artist = QueueTool.artist(leavingIn: work.said, with: named) { memory.leaveOut(artist, until: Date() + 3 * 3600) }
            draft?.lines.append(DJLine.removed(gone))
            return "Done, \(gone.count) songs are out.\n" + scene(of: left)
        case .put(let picks, let place):
            guard work.isTrusted else { return "That needs another tool." }
            conversation?.doing = "Choosing \(picks.count) songs"
            let looked = await find(picks), missing = zip(picks, looked).filter { $1 == nil }.map(\.0)
            try Task.checkCancellation()
            let startsOver = place == .now || currentTrack == nil && work.first == nil
            let new = fresh(looked.compactMap(\.self), next: startsOver ? [] : [work.first].compactMap(\.self) + work.queue)
            let gone = missing.isEmpty ? "" : " Not found: \(missing.prefix(20).map(Self.name).joined(separator: "; "))."
            draft?.hasFound = work.hasFound == true || !new.isEmpty
            guard !new.isEmpty else { return "None of them were added." + gone }
            var order = SetOrder("", nil, place: place)
            if startsOver {
                draft?.first = new[0]
                draft?.queue = Array(new.dropFirst())
                draft?.start = nil
                draft?.orders = []
            }
            else { draft?.queue = Self.placing(new, for: &order, in: work.queue) }
            draft?.lines.append(DJLine.added(new, what: "same", amount: nil, whole: nil, count: new.count, place: place))
            let queue = draft?.queue ?? []
            return "\(new.count) added.\(gone) The queue has \(queue.count) songs now, \(Int(SetOrder.length(of: queue) / 60)) minutes."
        case .play(let what, let howMuch):
            guard work.start == nil, work.first == nil else { return "That's done already." }
            guard work.isTrusted || work.lines.isEmpty else { return "They didn't ask for other music." }
            draft?.start = (what, Self.size(howMuch, of: work))
            return "Done, it plays in a moment."
        case .add(let what, let howMuch, let place):
            // “Disco” in answer to “add more songs” is only what's on already.
            // And “take Chic out and add another hour” is no wish for an hour of Chic.
            let isSame = QueueTool.isSame(what) || !work.isTrusted && (!Self.isSaid(what, in: work.said) || !Self.isOneSong(what) && QueueTool.artist(leavingIn: work.said, with: work.gone).map { SongTitle.fold(what).contains(SongTitle.fold($0)) } == true)
            let amount = Amount(howMuch, said: work.said, trusted: work.isTrusted)
            // “Extend the playlist” is done once. A small model does it again with other words, and again.
            if isSame, !work.isTrusted, work.hasMore { throw CancellationError() }
            // The first songs there are don't wait behind anything.
            if currentTrack == nil, work.start == nil, work.first == nil {
                draft?.start = (isSame ? SetPlan.mix : what, Self.size(howMuch, of: work))
                return "Done, it plays in a moment."
            }
            if work.start != nil {
                guard !isSame, work.start?.what.caseInsensitiveCompare(what) != .orderedSame else { return "That's done already." }
                draft?.orders.append(SetOrder(what, amount))
                return "Done, it comes after that."
            }
            if !work.isTrusted {
                let leaves = !QueueTool.named(in: work.said, among: [currentTrack].compactMap(\.self) + work.queue).isEmpty || QueueTool.places(in: work.said, among: work.queue) != nil
                // “Too much Donna Summer” asks for nobody else.
                if isSame, leaves || work.gap != nil, amount == nil, !QueueTool.onlyWantsMore(work.said) { return "Nobody asked for more songs." }
                // For a swap the old ones go first, whatever the model starts with.
                if !isSame, work.gap == nil, leaves, QueueTool.swaps(work.said) {
                    _ = try await use(.remove([]))
                    guard let work = draft, let gap = work.gap else { return "Nothing was removed." }
                    return await add(what, amount ?? .songs(gap.count), at: .before(gap.place), to: work)
                }
            }
            if !work.isTrusted, !isSame, let gap = work.gap { return await add(what, amount ?? .songs(gap.count), at: .before(gap.place), to: work) }
            return await add(isSame ? "same" : what, amount, at: place, to: work)
        }
    }

    private func add(_ what: String, _ amount: Amount?, at place: QueueTool.Place, to work: Draft) async -> String {
        let isSame = what == "same", rest = max(0, durationSeconds - elapsedSeconds)
        // “Make it 3 hours” is all of it together. “Another hour” and “10 by ABBA” come on top.
        let isWhole = switch amount { case .until, .times: true; case nil: false; default: isSame && !Amount.isMore(work.said) }
        var order = SetOrder(what, amount, place: place, onTopOf: isWhole ? work.queue : nil, rest: rest, isSong: Self.isOneSong(what))
        if isWhole, order.missing == 0 {
            // It can also be too long.
            var fitting = SetOrder(what, amount, onTopOf: [], rest: rest)
            let kept = fitting.take(work.queue)
            guard kept.count < work.queue.count else { return "It's that long already." }
            draft?.queue = kept
            draft?.lines.append(DJLine.whole(amount))
            return "Done, the queue has \(kept.count) songs now."
        }
        let wanted = order.missing, found = await songs(for: &order), new = order.take(fresh(found, next: work.queue))
        guard !Task.isCancelled else { return "Cancelled." }
        draft?.hasFound = work.hasFound == true || !new.isEmpty
        guard !new.isEmpty else { return "Nothing found. Try other words." }
        // What comes in for the song that's on plays now.
        if let currentTrack, work.gone == [currentTrack], !work.commands.contains(.next) { draft?.commands.append(.next) }
        order.round = 1
        if isSame { draft?.hasMore = true }
        draft?.queue = Self.placing(new, for: &order, in: work.queue)
        draft?.lines.append(DJLine.added(new, what: what, amount: isWhole ? nil : amount, whole: isWhole ? amount : nil, count: wanted, place: place, isSwap: work.gap != nil))
        if order.missing > 0 { draft?.orders.append(order) }
        return "Done, \(wanted) songs added. The queue has \(work.queue.count + wanted) songs now."
    }

    /// Whether a model's words go back to the listener's, like “driving” to “the drive”.
    private static func isSaid(_ words: String, in said: String) -> Bool {
        let spoken = Direction.plain(said)
        if Direction.plain(words).contains(where: { word in word.count > 2 && spoken.contains { $0 == word || $0.count > 3 && word.count > 3 && $0.prefix(4) == word.prefix(4) } }) { return true }
        // “Slow” is what “langsomme” means.
        guard let meant = Direction.understand("music " + words), let heard = Direction.understand(said) else { return false }
        return meant.style != nil && meant.style == heard.style || meant.era != nil && meant.era == heard.era || meant.origin != nil && meant.origin == heard.origin || !Set(meant.qualities).isDisjoint(with: heard.qualities)
    }

    /// Whoever asks for a playlist wants more than the next ten songs.
    private static func size(_ howMuch: String, of work: Draft) -> Amount? {
        Amount(howMuch, said: work.said, trusted: work.isTrusted) ?? (work.said.range(of: #"(?i)play ?list|mixtape|playliste|spilleliste"#, options: .regularExpression) != nil ? .songs(30) : nil)
    }

    /// “Waterloo”, “September by Earth, Wind & Fire”
    private static func isOneSong(_ what: String) -> Bool {
        SongRequest("play " + what) != nil || Direction.understand("music " + what) == nil && !NamedMusic.isArtist(what) && SongLibrary.shared.isTitle(what)
    }

    /// Songs for an order. The first time it's what anybody gets for these words. After that it goes deeper.
    private func songs(for order: inout SetOrder) async -> [Track] {
        if order.what == "same" {
            if isFestive, topicShelf?.songs.isEmpty != false {
                while order.lists < Occasion.carols.count {
                    defer { order.lists += 3 }
                    let songs = fresh(await carols(order.lists..<order.lists + 3) ?? [], next: waiting)
                    if !songs.isEmpty { return songs }
                }
                return []
            }
            // A party stays a party when the first list has run out.
            if let topic = direction?.style, topicShelf?.songs.isEmpty != false, direction?.hasNamedStyle != true {
                let styles = service.hasPublicLists ? [] : Occasion.styles(for: topic)
                // A block of each, and round again. After the second round it gives up.
                while !styles.isEmpty, order.lists < styles.count * 3 {
                    let block = await songs(for: Self.direction(of: styles[(order.lists + 2) % styles.count]))
                    order.lists += 1
                    let new = fresh(block, next: waiting)
                    if !new.isEmpty { return Array(new.prefix(8)) }
                }
                let lists = styles.isEmpty ? Occasion.others(like: topic) : []
                while order.lists < lists.count {
                    defer { order.lists += 1 }
                    if let songs = await songs(about: Topic(list: lists[order.lists]), isGeneral: true) { return songs }
                }
            }
            guard order.isDry else { return (try? await continuationPlan(max(8, order.missing)))?.tracks ?? [] }
            return await songsNearTheLast() ?? []
        }
        if order.round == 0 {
            if let named = SongRequest("play " + order.what), let hits = try? await makeTools().searchCatalog("\(named.title) \(named.artist)", 8), let song = named.closest(in: hits) { return [song] }
            return await songs(saying: order.what)
        }
        guard !order.isDry, let steer = Direction.understand("music " + order.what) else { return await relatives(30) ?? [] }
        let wanted = Direction(steer)
        var scene = await buildContext()
        scene.recentQueueHistory = waiting.reversed() + recentHistory
        scene.currentTrack = waiting.last ?? currentTrack
        return await dj.planSet(for: wanted, artists: wanted.hasNamedStyle ? [] : Crate.artists(for: wanted) ?? [], line: "", reason: .refill, context: scene, tools: makeTools()).tracks
    }

    private var isFestive: Bool { direction?.style.map(SongTitle.isChristmas) == true }

    /// Christmas songs by searching for them, and nothing else that comes along.
    private func carols(_ searches: Range<Int>) async -> [Track]? {
        let tools = makeTools(), words = searches.compactMap { Occasion.carols.indices.contains($0) ? Occasion.carols[$0] : nil }
        let found = await withTaskGroup(of: (Int, [Track]).self) { group in
            for (index, word) in words.enumerated() { group.addTask { (index, (try? await tools.searchCatalog(word, 15)) ?? []) } }
            var lists = [[Track]](repeating: [], count: words.count)
            for await (index, songs) in group { lists[index] = songs }
            return Topic.interleave(lists)
        }
        var seen = Set<String>()
        let songs = found.filter { $0.isChristmas && !LocalHeuristicAgent.isHardUnofficialVariant($0) && !LocalHeuristicAgent.isLongFormOrMixSpam($0) && seen.insert($0.normalizedDedupKey).inserted }
        return songs.isEmpty ? nil : songs
    }

    /// “Danish pop” is pop by Danes.
    private static func direction(of style: String) -> Direction { Direction.understand(style).map { Direction($0) } ?? Direction(style: style) }

    /// The check every song has to pass, whoever suggested it.
    private func fresh(_ songs: [Track], next queue: [Track]) -> [Track] {
        var songs = songs
        if isFestive { songs.removeAll { !$0.isChristmas } }
        if let topic = direction?.style { songs.removeAll { Occasion.clashes($0.title, with: topic) } }
        return limits.filter(excludingDuplicates(sanitizeTracks(songs, allowTrackID: nil), of: queue).filter { !LocalHeuristicAgent.isHardUnofficialVariant($0) && !LocalHeuristicAgent.isLongFormOrMixSpam($0) }, knowledge: knowledge, after: queue)
    }

    /// Puts songs where the order wants them. What's still to come follows right behind.
    private static func placing(_ songs: [Track], for order: inout SetOrder, in queue: [Track]) -> [Track] {
        var queue = queue
        switch order.place {
        case .end, .now: queue += songs
        case .next: queue.insert(contentsOf: songs, at: 0)
        case .before(let position): queue.insert(contentsOf: songs, at: min(queue.count, max(0, position - 1)))
        case .behind(let id): queue.insert(contentsOf: songs, at: queue.firstIndex { $0.id == id }.map { $0 + 1 } ?? queue.count)
        case .spread:
            let step = max(2, queue.count / max(1, songs.count) + 1)
            for (index, song) in songs.enumerated() { queue.insert(song, at: min(queue.count, 1 + index * step)) }
            order.place = .end
            return queue
        }
        if order.place != .end, let last = songs.last { order.place = .behind(last.id) }
        return queue
    }

    private static func name(_ pick: QueueTool.Pick) -> String {
        switch pick {
        case .known(let song): "\(song.plainTitle) by \(song.leadArtist)"
        case .named(let title, let artist): [title, artist].compactMap(\.self).joined(separator: " by ")
        }
    }

    /// Every song a model named, in its order, or nil where the service has nothing by that name.
    private func find(_ picks: [QueueTool.Pick]) async -> [Track?] {
        var found = [Track?](repeating: nil, count: picks.count)
        let tools = makeTools()
        // Six at a time, so nobody's service feels stormed.
        for start in stride(from: 0, to: picks.count, by: 6) where !Task.isCancelled {
            await withTaskGroup(of: (Int, Track?).self) { group in
                for index in start..<min(start + 6, picks.count) {
                    guard case .named(let title, let artist) = picks[index] else { if case .known(let song) = picks[index] { found[index] = song }; continue }
                    group.addTask { [tools] in
                        guard let artist, let named = SongRequest("play \(title) by \(artist)") else { return (index, (try? await tools.searchCatalog(title, 6))?.first { SongRequest.likeness(SongTitle($0.title).base, SongTitle(title).base) >= 0.85 }) }
                        return (index, named.closest(in: (try? await tools.searchCatalog("\(title) \(artist)", 6)) ?? []))
                    }
                }
                for await (index, song) in group { found[index] = song }
            }
        }
        return found
    }

    /// Puts what the agent did into the real queue, and says so.
    private func apply(_ done: Draft, gen: UInt64) async {
        if let first = done.first {
            let count = done.queue.count + 1
            await applyPlan(DJPlan(tracks: [first] + done.queue, spokenIntro: "That’s \(count) songs, \(DJLine.length((SetOrder.length(of: [first] + done.queue) / 60).rounded() * 60)).", mood: DJLine.mood(in: done.said) ?? .golden, updatedDirection: nil),
                            userRequested: true, heading: Direction.gist(of: done.said).map { Direction($0) } ?? Direction(), gen: gen)
            return deliver(done.orders)
        }
        if let start = done.start {
            // The set is made the way it is when a listener asks for it, only as long as they said.
            wantedSize = start.amount
            if done.connected {
                await playMusic(start.what, said: done.said, gen: gen)
            } else {
                isAfterAgent = true
                await take(await wish(for: start.what, said: done.said), isTyped: true, gen: gen)
                isAfterAgent = false
            }
            guard isCurrent(gen) else { return }
            wantedSize = nil
            guard isCurrent(gen), !done.orders.isEmpty else { return }
            // After the calm hour the party.
            let first = orderedNow
            return deliver(first + done.orders)
        }
        // Some of it may have started while the agent was at work.
        let started = Set(done.before.map(\.id)).subtracting(upcomingQueue.map(\.id)), old = upcomingQueue
        upcomingQueue = done.queue.filter { !started.contains($0.id) && $0.id != currentTrack?.id }
        if !done.lines.isEmpty { queueBefore = history.last.map { (old, $0.at) } }
        pruneDiscoveryIDs()
        if !service.hasOpenQueue { owesOrder = !upcomingQueue.starts(with: old, by: { $0.id == $1.id }) }
        else if upcomingQueue.starts(with: old, by: { $0.id == $1.id }) { await syncUpcomingProviderQueue(Array(upcomingQueue.dropFirst(old.count)), replacing: false, isBehind: true) }
        else { await rearranged(gen: gen) }
        guard isCurrent(gen) else { return }
        deliver(done.orders)
        guard done.commands.isEmpty else {
            for command in done.commands where isCurrent(gen) { _ = await carryOut(command, said: done.said, gen: gen) }
            return
        }
        if let first = upcomingQueue.first(where: { song in !old.contains { $0.id == song.id } }) { history.note { $0.song = first; $0.isQueued = true } }
        // Nobody wants to hear ten steps read out.
        let told = done.lines.count < 3 ? done.lines.joined(separator: ", and ") : "that’s \(upcomingQueue.count) songs now, \(DJLine.length((SetOrder.length(of: upcomingQueue) / 60).rounded() * 60))"
        await reply("Okay, \(told).", gen: gen)
        if owesOrder, isCurrent(gen), state == .playing { await rearranged(gen: gen) }
    }

    /// How a listener would ask for it. Their own words say more than a small model's, as long as the app knows them all.
    private func wish(for what: String, said: String) async -> String {
        if what == SetPlan.mix { return "play my mix" }
        let own = Amount.cut(from: said)
        if Occasion.isEvent(what), !Set(Direction.plain(said)).isDisjoint(with: ["danish", "dansk", "danske"]) { return "play dansk fest" }
        if Occasion(own) != nil || Direction.understand(own).map({ $0.style != nil || $0.origin != nil || $0.era != nil }) == true { return own }
        // “Wedding reception” and “Retirement Party” are also what bands call themselves.
        guard Occasion.isEvent(what) else { return "play " + what }
        if Occasion("music for " + what) != nil { return "music for " + what }
        return "play " + (Occasion.others(like: what).first ?? what) + " music"
    }

    /// Finds the rest of what was ordered while the first of it plays, until it's all there or nobody has more.
    private func deliver(_ orders: [SetOrder]) {
        cancelOrders()
        let orders = orders.filter { $0.missing > 0 }, kind = activeProviderKind, version = catalogGeneration
        guard !orders.isEmpty else { return }
        orderedNow = orders
        orderTask = Task { @MainActor [weak self] in
            await BackgroundTaskGuard.run(named: "mai.dj.orders") {
                await Filling.$isOn.withValue(true) { await self?.fill(orders, from: kind, version: version) }
            }
            guard let self, !Task.isCancelled else { return }
            let missing = orderedNow.reduce(0) { $0 + $1.missing }
            (orderTask, orderedNow) = (nil, [])
            if missing > 2 { showNotice("That’s all I could find. \(upcomingQueue.count) songs are waiting.") }
        }
    }

    private func fill(_ orders: [SetOrder], from kind: MusicProviderKind, version: UInt64) async {
        let end = Date.now + 180
        for index in orders.indices {
            var order = orders[index], misses = 0
            // Every empty answer moves on to other lists and other artists, and then to what comes close.
            while order.missing > 0, !(order.isDry && misses == 3), .now < end {
                let found = await songs(for: &order)
                guard !Task.isCancelled, kind == activeProviderKind, version == catalogGeneration else { return }
                order.round += 1
                let new = order.take(fresh(found, next: upcomingQueue))
                misses = new.isEmpty ? misses + 1 : 0
                if misses == 2, !order.isDry { (order.isDry, misses) = (true, 0) }
                orderedNow[index] = order
                guard !new.isEmpty else { continue }
                let isLast = order.place == .end
                upcomingQueue = Self.placing(new, for: &order, in: upcomingQueue)
                await syncUpcomingProviderQueue(new, replacing: !isLast, isBehind: isLast)
            }
        }
    }

    private func cancelOrders() {
        orderTask?.cancel()
        (orderTask, orderedNow) = (nil, [])
    }

    func waitForOrders() async { await orderTask?.value }

    // MARK: - Later

    /// Sets it up, and says so.
    private func plan(_ wanted: Later) -> String {
        later?.cancel()
        plannedAt = Date()
        later = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wanted.seconds))
            guard let self, !Task.isCancelled, currentTrack != nil else { return }
            plannedAt = nil
            await bring(wanted.wish)
        }
        let what = Occasion(wanted.wish)?.label ?? Direction.gist(of: wanted.wish).map { Direction($0).text } ?? wanted.wish
        return "\(what.prefix(1).uppercased() + what.dropFirst()) in \(DJLine.length(wanted.seconds))."
    }

    /// The song that's on may finish. After it comes what they asked for a while ago.
    private func bring(_ wish: String) async {
        var songs: [Track] = [], heading: Direction?, name = wish
        if let occasion = Occasion(wish) {
            for list in occasion.lists where songs.isEmpty { songs = await self.songs(about: Topic(list: list), for: occasion) ?? [] }
            (heading, name) = (occasion.lists.first.map { Direction(style: $0) }, occasion.label)
        } else if let steer = Direction.gist(of: wish) {
            heading = Direction(steer)
            songs = await self.songs(for: Direction(steer))
            name = Direction(steer).text
        }
        guard !Task.isCancelled, let song = currentTrack else { return }
        songs = excludingDuplicates(songs, of: [song])
        guard let first = songs.first else { return }
        cancelOrders()
        upcomingQueue = Array(songs.prefix(9))
        (direction, activeDirection, topicShelf) = (heading, name, nil)
        pendingSetTransition = (first.id, "Time for \(name).", .golden, name)
        await syncUpcomingProviderQueue(upcomingQueue, replacing: true)
    }

    // MARK: - Timers and Games

    /// The music goes on, and Juju says when the time is up. What it says now comes back.
    private func setTimer(for seconds: Double, said: String) -> String {
        kitchenTimer?.cancel()
        timerEnds = Date() + seconds
        let length = DJLine.length(seconds)
        kitchenTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            // Nobody gets interrupted in the middle of a sentence.
            while let self, !Task.isCancelled, isTalking { try? await Task.sleep(for: .seconds(1)) }
            guard let self, !Task.isCancelled else { return }
            timerEnds = nil
            haptic(.heavy)
            let gen = actionGeneration
            preInterruptState = state == .paused ? .paused : currentTrack == nil ? .idle : .playing
            await speakWithDucking("Time’s up. That was \(length).", gen: gen)
            if isCurrent(gen) { restorePreInterruptState() }
        }
        return "I’ll tell you in \(length)."
    }

    private func start(_ wanted: PartyGame, said: String, gen: UInt64) async {
        endGame()
        if currentTrack == nil || !isMusicPlaying {
            state = .thinking
            guard await bridgeReady(for: .request(said), gen: gen) else { return }
            var songs: [Track]?
            for list in ["kids disco", "party"] where songs == nil { songs = await self.songs(about: Topic(list: list)) }
            guard isCurrent(gen) else { return }
            history.begin(said)
            guard let songs else { return acknowledge("Put some music on first, and then say it again.") }
            await applyPlan(DJPlan(tracks: Array(songs.prefix(20)), spokenIntro: wanted.line, mood: .upbeat, updatedDirection: "party"), userRequested: true, heading: Direction(style: "party"), gen: gen)
        } else {
            history.begin(said)
            await reply(wanted.line, gen: gen)
        }
        guard isCurrent(gen), currentTrack != nil else { return }
        game = wanted
        gameTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: wanted.untilStop)))
                guard let self, !Task.isCancelled, game != nil else { return }
                // Someone is talking to Juju.
                guard state == .playing else { continue }
                try? await activeProvider.pause()
                state = .paused
                syncNowPlayingCenter(force: true)
                try? await Task.sleep(for: .seconds(wanted.silence))
                guard !Task.isCancelled, game != nil else { return }
                guard state == .paused else { continue }
                try? await activeProvider.resume()
                state = .playing
                startPlaybackMonitor()
                syncNowPlayingCenter(force: true)
            }
        }
    }

    private func endGame() {
        gameTask?.cancel()
        (gameTask, game) = (nil, nil)
    }

    /// “The live version of Hotel California.” False when the catalogue doesn't have the song at all.
    private func play(_ wanted: EditionRequest, said: String, gen: UInt64) async -> Bool {
        state = .thinking
        guard await bridgeReady(for: .request(said), gen: gen) else { return true }
        let tools = makeTools(), first = wanted.edition == .original && wanted.artist == nil ? SongLibrary.shared.original(titled: wanted.title)?.artist : wanted.artist
        let plain = [wanted.title, first ?? ""].joined(separator: " ").trimmingCharacters(in: .whitespaces)
        async let usual = try? tools.searchCatalog(plain, 10)
        async let special = wanted.query == plain ? nil : try? tools.searchCatalog(wanted.query, 12)
        let (all, more) = (await usual ?? [], await special ?? [])
        guard isCurrent(gen) else { return true }
        let request = SongRequest("play \(wanted.title) by \(first ?? "")")
        let known = request?.closest(in: all) ?? all.first { SongRequest.likeness(SongTitle($0.title).base, SongTitle(wanted.title).base) >= 0.85 && !LocalHeuristicAgent.isHardUnofficialVariant($0) }
        let hit = wanted.edition == .original ? known : wanted.choose(from: more + all, known: known)
        guard let song = hit ?? known else { return false }
        history.begin(said)
        // The usual one won't do for someone who asked for a clean one.
        if hit == nil, wanted.edition == .clean {
            await reply("I couldn’t find a clean version of \(song.plainTitle).", gen: gen)
            return true
        }
        await playRecording(song, queue: false, check: nil, gen: gen)
        if hit == nil, isCurrent(gen) { acknowledge("I couldn’t find that version, so this is the usual one.") }
        return true
    }

    /// Soundtracks, sides of a record, and artists known by a song.
    private func play(_ way: Roundabout, said: String, gen: UInt64) async -> Bool {
        state = .thinking
        guard await bridgeReady(for: .request(said), gen: gen) else { return true }
        switch way {
        case .soundtrack(let name):
            let songs = (try? await activeProvider.fetchAlbum(name + " original soundtrack")) ?? []
            guard isCurrent(gen) else { return true }
            guard let title = songs.first?.album, SongTitle.fold(title).contains(SongTitle.fold(name)) else { return false }
            history.begin(said)
            // “Interstellar”, however they typed it.
            let film = title.range(of: name, options: [.caseInsensitive, .diacriticInsensitive]).map { String(title[$0]) } ?? name
            await playList(songs, intro: "This is the music from \(film).", gen: gen)
        case .track(let number, let name, let artist):
            let songs = (try? await activeProvider.fetchAlbum([name, artist].compactMap(\.self).joined(separator: " "))) ?? []
            guard isCurrent(gen) else { return true }
            guard songs.indices.contains(number - 1), let first = songs.first, NamedMusic.isAlbum(first.album ?? "", by: first.artist, named: name, artist: artist) else { return false }
            history.begin(said)
            await playList(Array(songs[(number - 1)...]), intro: "Number \(number) on \(first.album ?? name).", gen: gen)
        case .side(let second, let name, let artist):
            let songs = (try? await activeProvider.fetchAlbum([name, artist].compactMap(\.self).joined(separator: " "))) ?? []
            guard isCurrent(gen) else { return true }
            guard let first = songs.first, let title = first.album, NamedMusic.isAlbum(title, by: first.artist, named: name, artist: artist) else { return false }
            history.begin(said)
            await playList(Roundabout.half(songs, second: second), intro: "\(second ? "Side two" : "Side one") of \(title), by \(first.leadArtist).", gen: gen)
        case .artistOf(let song):
            guard let hits = try? await makeTools().searchCatalog(song, 6), isCurrent(gen) else { return !isCurrent(gen) }
            guard case .song(let known)? = NamedMusic.find(song, in: hits) else { return false }
            history.begin(said)
            return await play(byArtist: known.leadArtist, gen: gen)
        }
        return true
    }

    /// Looks for all of them at once and keeps the order.
    private func find(_ names: [(title: String, artist: String?)]) async -> [Track] {
        let tools = makeTools()
        let found = await withTaskGroup(of: (Int, Track?).self) { group in
            for (index, name) in names.enumerated() {
                group.addTask {
                    let query = [name.title, name.artist].compactMap(\.self).joined(separator: " ")
                    let results = ((try? await tools.searchCatalog(query, 6)) ?? []).filter { !LocalHeuristicAgent.isHardUnofficialVariant($0) }
                    if let artist = name.artist {
                        return (index, results.first { song in song.artist.components(separatedBy: ", ").contains { SongRequest.likeness($0, artist) >= 0.8 } })
                    }
                    if case .song(let song)? = NamedMusic.find(name.title, in: results) { return (index, song) }
                    return (index, results.first)
                }
            }
            var found: [Int: Track] = [:]
            for await (index, song) in group { found[index] = song }
            return found
        }
        var seen = Set<String>()
        return names.indices.compactMap { found[$0] }.filter { seen.insert($0.id).inserted }
    }

    private func setRepeat(_ isOn: Bool) async {
        guard let song = currentTrack, repeatsSong != isOn else { return }
        repeatsSong = isOn
        if (try? await activeProvider.repeatSong(isOn)) == true { return }
        upcomingQueue.removeAll { $0.id == song.id }
        if isOn { upcomingQueue.insert(song, at: 0) }
        await syncUpcomingProviderQueue([], replacing: true)
    }

    private func stop(at date: Date) {
        cancelStop()
        stopsAt = date
        let seconds = max(0, date.timeIntervalSinceNow)
        sleepTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled else { return }
            stopsAt = nil
            let gen = actionGeneration
            // A last song with only seconds left ends by itself.
            guard isMusicPlaying, !(stopsAfterSong && durationSeconds - elapsedSeconds <= TimedSet.slack * 2) else { return }
            await audioDirector.fadeOut(over: min(8, seconds / 4))
            // Someone spoke up while it was fading.
            guard !Task.isCancelled, isCurrent(gen) else { return audioDirector.restoreVolume() }
            await explicitPause()
            audioDirector.restoreVolume()
        }
    }

    private func cancelStop() {
        sleepTimer?.cancel()
        sleepTimer = nil
        stopsAt = nil
        stopsAfterSong = false
        songsLeft = nil
        spareSongs = []
        lastFit = nil
    }

    private enum Timing { case open, settled, short }

    /// Keeps the queue ending when the music should, also after a skip or a
    /// break. Short means it takes more songs.
    private func timing() -> Timing {
        guard let stopsAt, let song = currentTrack, !repeatsSong, durationSeconds > 15 else { return .open }
        let rest = max(0, durationSeconds - elapsedSeconds)
        let left = stopsAt.timeIntervalSinceNow - rest
        // This is the last one. If it runs over, it fades when the time is up.
        stopsAfterSong = abs(left) <= TimedSet.slack * 1.5
        if left <= TimedSet.slack * 1.5 || abs(left - TimedSet.length(of: upcomingQueue)) <= TimedSet.slack * 1.5 { return .settled }

        let key = [song.id, String(Int(left / 10))] + upcomingQueue.map(\.id)
        if let lastFit, lastFit.key == key { return lastFit.timing }
        guard rest > 10, service.hasOpenQueue else { return .open }
        let pool = limits.filter(upcomingQueue + spareSongs, knowledge: knowledge)
        guard let set = TimedSet.fit(pool, into: left) else {
            // Hours away, the usual way of finding songs is early enough.
            lastFit = (key, left < 2700 && pool.count < 40 ? .short : .open)
            return lastFit?.timing ?? .open
        }
        spareSongs = excludingDuplicates(pool, of: set)
        upcomingQueue = set
        pruneDiscoveryIDs()
        Task { await syncUpcomingProviderQueue([], replacing: true) }
        return .settled
    }

    private func stopIfLastSong() async {
        guard stopsAfterSong else { return }
        cancelStop()
        await explicitPause()
    }

    /// Nothing is written down or learned until this is off again.
    func setPrivate(_ isPrivate: Bool) {
        guard memory.isPrivate != isPrivate else { return }
        invalidateActions()
        if state == .thinking { restorePreInterruptState() }
        changePrivacy(isPrivate)
    }

    private func changePrivacy(_ isPrivate: Bool) {
        guard memory.isPrivate != isPrivate else { return }
        cancelOrders()
        bridgeRecovery = nil
        requestDraft = ""
        styleCorrections.removeAll()
        limits.clearHistory()
        direction?.rejected.removeAll()
        direction?.reference = nil
        found = nil
        // What was said in private doesn't go along with the next question.
        connectedHistory.clear()
        if memory.isPrivate, !isPrivate { history.clear() }
        if isPrivate { privatePlayback = true }
        diary.setPrivate(isPrivate)
        memory.isPrivate = isPrivate
        Task { [provider = activeProvider] in await provider.setPrivate(isPrivate) }
        if isPrivate { dreams.stop() }
    }

    func deleteHistory() async throws {
        connectedHistory.clear()
        found = nil
        await diary.deleteAll()
        try memory.forgetPlays()
        limits.clearHistory()
    }

    /// With the history off nothing that plays is written down, not even to learn from.
    func keepHistory(for retention: RecallRetention) {
        diary.setRetention(retention)
        memory.keepsPlays = retention != .off
        if retention == .off { try? memory.forgetPlays(); limits.clearHistory() }
    }

    private func noteQueued(_ song: Track) {
        let direction = direction
        history.note { $0.song = song; $0.isQueued = true; $0.direction = direction }
    }

    private func carryOut(_ followUp: FollowUp, gen: UInt64) async {
        switch followUp {
        case .steer(let direction, let change): await steer(to: direction, change: change, gen: gen)
        case .more(let artist): await queueMore(by: artist, gen: gen)
        case .replay(let song): await replay(song, gen: gen)
        case .undo:
            // “Never mind” right after planning something is about the plan.
            if let plannedAt, Date().timeIntervalSince(plannedAt) < 90 {
                later?.cancel()
                self.plannedAt = nil
                return await reply("Okay, forget I said it.", gen: gen)
            }
            await goBack(gen: gen)
        case .name(let song): await reply("That was \(song.plainTitle), by \(song.artist).", gen: gen)
        case .nameNext:
            await reply(upcomingQueue.first.map { "Next up is \($0.plainTitle), by \($0.artist)." } ?? "I haven’t picked the next one yet.", gen: gen)
        case .skip: await skipAndPivot(gen: gen)
        case .thanks: await reply(DJLine.welcome(), gen: gen)
        case .request(let text): await submitSteeringUtterance(text, gen: gen)
        }
    }

    /// Keep the music's direction and change the one thing they asked for.
    private func steer(to wanted: Direction, change: String?, isQuiet: Bool = false, gen: UInt64) async {
        state = .thinking
        guard await bridgeReady(for: .request(conversation?.request ?? wanted.text), gen: gen) else { return }
        var wanted = wanted
        wanted.rejected = styleCorrections
        // Calm, and nobody singing: that's a piano before it's anything else.
        if wanted.style == nil, wanted.voice == .instrumental, wanted.qualities.contains(.calm), wanted.era == nil, wanted.origin == nil, wanted.artist == nil, wanted.sound == nil, wanted.exclusions.isEmpty {
            wanted.style = "solo piano"
            wanted.qualities.removeAll { $0 == .instrumental || $0 == .calm }
        }
        // Metal where nobody screams is what it was in the beginning.
        if wanted.style == "metal", wanted.exclusions == [.screaming], wanted.era == nil, wanted.qualities.isEmpty { (wanted.style, wanted.exclusions, wanted.era) = ("heavy metal", [], "1980s") }
        // “Music from the 90s” lets go of “only songs from before 1980”.
        if let years = limits.years, let era = wanted.era.flatMap(Years.span), !era.overlaps(years) { limits.years = nil }
        // “Something calm”, “music from the 80s”: what everybody puts on their lists beats a guess.
        for list in isQuiet ? [] : wanted.lists {
            guard var songs = await songs(about: Topic(list: list), isGeneral: true, from: wanted.era) else { continue }
            guard isCurrent(gen) else { return }
            if wanted.voice == .instrumental { songs.removeAll { (CatalogueEar.shared.vocals(in: $0)?.value ?? 0) >= 0.5 || knowledge.facts(for: $0)?.language != nil } }
            guard songs.count > 4 else { continue }
            return await play(songs, about: Topic(list: list), heading: wanted, line: change == nil ? DJLine.topic(wanted.listName) : DJLine.steering(to: wanted, change: change), gen: gen)
        }
        guard isCurrent(gen) else { return }
        let named = wanted.hasNamedStyle
        // “Calming music for pets” in the model's words can be the name of a list, too.
        if !named, !isQuiet, wanted.artist == nil, Crate.artists(for: wanted) == nil, let topic = wanted.style.flatMap({ _ in Topic(named: wanted.text) }),
           let songs = await songs(about: topic), isCurrent(gen) {
            return await play(songs, about: topic, gen: gen)
        }
        // “Trap, but make it Christmas”: somebody has mixed these two before.
        if !isQuiet, wanted.artist == nil, wanted.qualities.isEmpty, let both = wanted.style, both.contains(" & ") {
            let parts = both.components(separatedBy: " & ")
            var names = [parts.reversed().joined(separator: " ")]
            // Few have a list of Christmas trap, but Christmas hip hop is close.
            if parts.contains("christmas"), let other = parts.first(where: { $0 != "christmas" }) { names += (StyleBook.style(named: other)?.parents ?? []).map { "christmas " + $0 } }
            for name in names {
                guard let topic = Topic(named: name), let songs = await songs(about: topic) else { continue }
                guard isCurrent(gen) else { return }
                return await play(songs, about: topic, gen: gen)
            }
        }
        guard isCurrent(gen) else { return }
        var artists = named ? [] : Crate.artists(for: wanted) ?? wanted.suggestions
        if !named, artists.isEmpty, OnDeviceFoundationAgent.isSystemModelAvailable, forceAgentOverride == nil {
            artists = await Understanding.artists(for: wanted.text)
            wanted.suggestions = artists
        }
        guard isCurrent(gen) else { return }
        let line = isQuiet ? "" : DJLine.steering(to: wanted, change: change)
        let context = await buildContext(), tools = makeTools()
        guard isCurrent(gen) else { return }
        do {
            if !named && artists.isEmpty {
                // No crate and no model. The nearest mood is the best there is.
                guard case .play(let plan) = try await heuristicAgent.handleUserRequest("play " + wanted.text, context: context, tools: tools) else {
                    return acknowledge("I’m not sure how to do that yet.")
                }
                guard isCurrent(gen) else { return }
                await applyPlan(plan, userRequested: true, heading: wanted, gen: gen)
            } else {
                var plan = await dj.planSet(for: wanted, artists: artists, line: line, context: context, tools: tools)
                // A slow connection isn't a no. By now the songs are usually there.
                if plan.tracks.isEmpty, plan.isLate, isCurrent(gen) {
                    plan = await dj.planSet(for: wanted, artists: artists, line: line, context: context, tools: tools)
                }
                guard isCurrent(gen) else { return }
                if plan.tracks.isEmpty, wanted.origin == "Danish", let era = wanted.era, era.count == 3, let songs = await songs(about: Topic(list: "dansk \(era.prefix(2))er")), isCurrent(gen) {
                    plan = DJPlan(tracks: songs, spokenIntro: line, mood: .golden, updatedDirection: wanted.text)
                }
                if wanted.style?.contains("christmas") == true { plan.tracks.removeAll { !SongTitle.isChristmas($0.title) && !SongTitle.isChristmas($0.album ?? "") } }
                // Where nobody sings, nobody raps or screams either.
                if plan.tracks.isEmpty, wanted.style != nil, wanted.voice == nil, wanted.exclusions.contains(where: { [.rapping, .screaming].contains($0) }) {
                    var quiet = wanted
                    quiet.exclusions.removeAll { [.rapping, .screaming].contains($0) }
                    quiet.qualities.append(.instrumental)
                    plan = await dj.planSet(for: quiet, artists: quiet.hasNamedStyle ? [] : Crate.artists(for: quiet) ?? artists, line: isQuiet ? "" : DJLine.topic(quiet.text), context: context, tools: tools)
                    guard isCurrent(gen) else { return }
                    if !plan.tracks.isEmpty { wanted = quiet }
                }
                // “Sad 90s Swedish reggae for the gym” may be one wish too many. The least
                // important goes first, and Juju says what's left.
                let all = wanted.text
                for step in wanted.looser where plan.tracks.isEmpty {
                    plan = await dj.planSet(for: step, artists: step.hasNamedStyle ? [] : Crate.artists(for: step) ?? artists, line: isQuiet ? "" : "I couldn’t find \(all), so this is \(step.text).", context: context, tools: tools)
                    guard isCurrent(gen) else { return }
                    if !plan.tracks.isEmpty { wanted = step }
                }
                // Better to say that there's singing on it than to say nothing at all.
                if plan.tracks.isEmpty, wanted.voice == .instrumental, wanted.style != nil {
                    var sung = wanted.looser.last ?? wanted
                    sung.qualities.removeAll { $0 == .instrumental }
                    plan = await dj.planSet(for: sung, artists: sung.hasNamedStyle ? [] : Crate.artists(for: sung) ?? artists, line: sung.isInstrument ? "Here’s \(sung.text). I don’t think anybody sings on it." : "I couldn’t find any without singing. This is \(sung.text) all the same.", context: context, tools: tools)
                    guard isCurrent(gen) else { return }
                    if !plan.tracks.isEmpty { wanted = sung }
                }
                await applyPlan(plan, userRequested: true, heading: wanted, gen: gen)
            }
        } catch {
            guard isCurrent(gen) else { return }
            surfaceError(error.localizedDescription)
            restorePreInterruptState()
        }
    }

    /// “Songs like Enjoy the Silence.” False when it's no song the app knows by that name.
    private func play(songsLike name: String, said: String, gen: UInt64) async -> Bool {
        // Somebody somewhere calls themselves Nightcall. It's the song they mean.
        guard Crate.entry(for: name) == nil, StyleBook.style(named: name) == nil else { return false }
        state = .thinking
        guard await bridgeReady(for: .request(said), gen: gen) else { return true }
        let tools = makeTools()
        // “Nightcall by Kavinsky” says whose it is.
        guard let hits = try? await tools.searchCatalog(name, 8),
              let song = SongRequest("play " + name)?.closest(in: hits) ?? NamedMusic.known(name, in: hits, orFirst: true) else { return false }
        let related = (try? await tools.fetchRelated(song, 20)) ?? []
        guard isCurrent(gen) else { return true }
        let near = sanitizeTracks(related, allowTrackID: nil).filter { SongTitle($0.title).base != SongTitle(song.title).base && !LocalHeuristicAgent.isHardUnofficialVariant($0) }
        guard near.count >= 4 else { return false }
        history.begin(said)
        await applyPlan(DJPlan(tracks: Array(near.prefix(10)), spokenIntro: "Close to \(song.plainTitle), then.", mood: .golden, updatedDirection: "More like \(song.leadArtist)"),
                        userRequested: true, heading: Direction(artist: song.leadArtist), gen: gen)
        return true
    }

    /// “More by them” is praise for this song too, so let it finish.
    private func queueMore(by artist: String, gen: UInt64) async {
        state = .thinking
        guard await bridgeReady(for: .request("more by \(artist)"), gen: gen) else { return }
        let found = (try? await makeTools().searchCatalog(artist, 12)) ?? []
        guard isCurrent(gen) else { return }
        let known = Set(([currentTrack].compactMap { $0 } + recentHistory.prefix(6)).map(\.normalizedDedupKey))
        func close(_ track: Track) -> Double { track.artist.components(separatedBy: ", ").map { SongRequest.likeness($0, artist) }.max() ?? 0 }
        let new = sanitizeTracks(found, allowTrackID: nil).filter { !known.contains($0.normalizedDedupKey) }
        // Kevinsky isn't Kavinsky, unless Kavinsky can't be found.
        let exact = new.filter { close($0) == 1 }
        let songs = (exact.isEmpty ? new.filter { close($0) >= 0.8 } : exact).prefix(4)
        guard let first = songs.first else {
            await reply("I couldn’t find anything else by \(artist).", gen: gen)
            return
        }
        upcomingQueue = prepending(Array(songs))
        await syncUpcomingProviderQueue(Array(songs), replacing: service.hasOpenQueue)
        guard isCurrent(gen) else { return }
        direction = Direction(artist: artist)
        noteQueued(first)
        await reply("Okay, more \(artist) after this.", gen: gen)
    }

    private func replay(_ song: Track, gen: UInt64) async {
        if song.id == currentTrack?.id {
            performSeek(to: 0)
            answer("From the top.")
            preInterruptState = .playing
            resumesAfterTalking = true
            restorePreInterruptState()
            return
        }
        let queue = [currentTrack].compactMap { $0 } + upcomingQueue
        await playAgain(song, then: queue, from: 0, line: "Okay, once more.", gen: gen)
    }

    /// “Never mind” brings back the song that was on, where it was.
    private func goBack(gen: UInt64) async {
        if let old = queueBefore, history.exchanges.dropLast().last?.at == old.at {
            queueBefore = nil
            cancelOrders()
            upcomingQueue = old.songs.filter { song in song.id != currentTrack?.id && !recentHistory.prefix(3).contains { $0.id == song.id } }
            await rearranged(gen: gen)
            return await reply("Okay, the queue is as it was.", gen: gen)
        }
        if let queued = history.exchanges.dropLast().last, queued.isQueued, let song = queued.song,
           upcomingQueue.contains(where: { $0.id == song.id }) {
            removeQueuedTrack(song)
            await reply("Okay, I took it out.", gen: gen)
            return
        }
        guard let target = earlier else {
            // “Never mind” before anything has changed only wants to be left alone.
            let isDropped = history.last.map { Phrase.isDropped($0.said) } ?? false
            if isDropped { return acknowledge("Okay.") }
            await reply("There’s nothing to go back to yet.", gen: gen)
            return
        }
        // Going back twice returns to where they were.
        let current = moment
        guard await playAgain(target.song, then: target.queue, from: target.position,
                              line: "Okay, back to \(target.song.plainTitle).", gen: gen) else { return }
        earlier = current
        direction = target.direction
        activeDirection = target.activeDirection
        vibe = target.vibe
    }

    @discardableResult
    private func playAgain(_ song: Track, then queue: [Track], from position: Double, line: String, gen: UInt64) async -> Bool {
        state = .thinking
        guard await bridgeReady(for: .recording(song, next: false), gen: gen) else { return false }
        do {
            guard limits.allows(song, knowledge: knowledge) else {
                acknowledge("That song doesn’t meet the limits I can verify.")
                return false
            }
            let rest = limits.filter(excludingDuplicates(queue, of: [song]), knowledge: knowledge, after: [song])
            try await activeProvider.playSet(tracks: [song] + rest)
            guard isCurrent(gen) else { return false }
            upcomingQueue = rest
            pendingSetTransition = nil
            setActiveTrack(song)
            if position > 5 {
                try? await activeProvider.seek(to: position)
                guard isCurrent(gen) else { return false }
                elapsedSeconds = position
            }
            history.note { $0.song = song }
            preInterruptState = .playing
            await reply(line, gen: gen)
            startPlaybackMonitor()
            return isCurrent(gen)
        } catch {
            guard isCurrent(gen) else { return false }
            surfaceError(error.localizedDescription)
            restorePreInterruptState()
            return false
        }
    }

    // MARK: - Autonomous DJ Flow & Gapless Queue Transitions

    private func startAutonomousFlow(gen: UInt64) async {
        guard isCurrent(gen) else { return }
        #if DEBUG
        audioDirector.beginPlaybackMeasurement()
        #endif
        // Pre-activate audio session immediately so locked AirPods play starts cleanly
        if service.hasOwnPlayer {
            audioDirector.setExternalKeepAlive(active: true)
        } else {
            audioDirector.configureSessionForPlayback(duckOthers: false, mixWithOthers: false)
        }

        state = .thinking
        lastError = nil
        guard await bridgeReady(for: .mix, gen: gen) else { return }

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

    /// Asked for in words, it starts over even when something is on.
    private func startMix(gen: UInt64) async {
        guard currentTrack != nil || wantedEnd != nil || wantedSongs != nil else { return await startAutonomousFlow(gen: gen) }
        state = .thinking
        guard await bridgeReady(for: .mix, gen: gen) else { return }
        direction = nil
        activeDirection = nil
        do {
            let plan = try await curatePlan(reason: .autonomous)
            guard isCurrent(gen) else { return }
            await applyPlan(plan, userRequested: true, gen: gen)
        } catch {
            guard isCurrent(gen) else { return }
            surfaceError(error.localizedDescription)
            restorePreInterruptState()
        }
    }

    private func advanceAutonomously(manualSkip: Bool, gen: UInt64, duringRequest: Bool = false) async {
        guard isCurrent(gen) else { return }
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

        if let next = upcomingQueue.first {
            do {
                let advanced = if needsStreamRestart { false } else { await activeProvider.advance(to: next) }
                guard isCurrent(gen) else { return }
                if !advanced {
                    try await activeProvider.playSet(tracks: upcomingQueue)
                    guard isCurrent(gen) else { return }
                }
                upcomingQueue.removeAll { $0.id == next.id }
                guard adoptNextTrack(next, duringRequest: duringRequest) else { return }
                state = .playing
                syncExternalKeepAlive()
                startPlaybackMonitor()
                if let answer = preface {
                    preface = nil
                    preInterruptState = .playing
                    if settings.talksBetweenSongs { await speakWithDucking(DJLine.introduce(next, after: answer), gen: gen) } else { self.answer(answer) }
                    if isCurrent(gen) { state = .playing }
                    return
                }
                await triggerPendingTransitionIfNeeded(trackID: next.id, gen: gen)
                return
            } catch {
                guard isCurrent(gen) else { return }
                surfaceError(error.localizedDescription)
                if duringRequest { return }
            }
        }

        await startAutonomousFlow(gen: gen)
    }

    private func handleStreamAutoAdvance(finishedID: String?, nextID: String) async {
        guard !service.hasOwnPlayer, let finishedID, currentTrack?.id == finishedID,
              upcomingQueue.first?.id == nextID else { return }
        if streaming != nil, audioDirector.currentStreamID != nextID { return }
        diary.finish(.completed, length: durationSeconds)
        if let prev = currentTrack, prev.id == finishedID {
            memory.recordSignal(
                track: prev,
                kind: .completed,
                wasDiscovery: discoveryTrackIDs.contains(prev.id)
            )
        }
        guard let nextTrack = streaming?.reconcileAutoAdvance(toTrackID: nextID) ?? upcomingQueue.first(where: { $0.id == nextID }) else {
            return
        }
        upcomingQueue.removeAll { $0.id == nextTrack.id }
        let wasLast = stopsAfterSong
        guard adoptNextTrack(nextTrack, duringRequest: isTalking) else { return }
        state = .playing
        if repeatsSong {
            // Line it up behind itself once more.
            upcomingQueue.insert(nextTrack, at: 0)
            await syncUpcomingProviderQueue([], replacing: true)
        }
        if wasLast { return await stopIfLastSong() }
        if audioDirector.currentStreamFailed {
            recoverFailedStream(id: nextID)
            return
        }

        let gen = actionGeneration
        await triggerPendingTransitionIfNeeded(trackID: nextTrack.id, gen: gen)
    }

    /// Both native advance and queue reconstruction can happen mid-draft.
    /// Do not dismiss the composer or speak over a listener's request.
    private func adoptNextTrack(_ track: Track, duringRequest: Bool) -> Bool {
        setActiveTrack(track)
        tracksSinceLastSpoke += 1
        guard duringRequest else { return true }
        needsStreamRestart = audioDirector.currentStreamFailed
        preInterruptState = needsStreamRestart ? .paused : .playing
        if pendingSetTransition?.firstTrackID == track.id { pendingSetTransition = nil }
        return false
    }

    private func playQueuedTrack(_ track: Track, gen: UInt64) async {
        await endSteeringForTransport(gen: gen)
        guard isCurrent(gen), await bridgeReady(for: .queued(track), gen: gen) else { return }
        guard let idx = upcomingQueue.firstIndex(where: { $0.id == track.id }) else { return }
        let sliced = Array(upcomingQueue[idx...])
        do {
            try await activeProvider.playSet(tracks: sliced)
            guard isCurrent(gen) else { return }
            upcomingQueue = Array(sliced.dropFirst())
            setActiveTrack(track)
            state = .playing
            syncExternalKeepAlive()
            startPlaybackMonitor()
        } catch {
            guard isCurrent(gen) else { return }
            surfaceError(error.localizedDescription)
        }
    }

    private func removeQueuedTrack(_ track: Track) {
        if case .queued(let pending) = bridgeRecovery, pending.id == track.id { bridgeRecovery = nil }
        upcomingQueue.removeAll { $0.id == track.id }
        activeProvider.takeOut(track)
    }

    /// Deterministic sub-second fast-path for transport, "more like this" radio expansion,
    /// and explicit artist bans so common AirPods commands never wait on an LLM turn.
    private func tryFastPathSteering(_ utterance: String, gen: UInt64) async -> Bool {
        let lower = utterance.lowercased().trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))

        if let heart = HeartCommand(utterance) {
            guard currentTrack != nil else {
                acknowledge("Play something first.")
                return true
            }
            switch heart {
            case .love:
                setCurrentTrackLoved(true)
                acknowledge("Added to your liked songs.")
            case .remove:
                setCurrentTrackLoved(false)
                acknowledge("Taken off your liked songs.")
            case .removeBefore:
                guard let song = songBefore, memory.isLoved(song) else { acknowledge("It isn’t one of your liked songs."); break }
                removeHeart(song)
                acknowledge("Took \(song.plainTitle) off your liked songs.")
            case .dislike:
                if isCurrentTrackLoved { setCurrentTrackLoved(false) }
                await skipAndPivot(gen: gen)
            }
            return true
        }
        if let isPrivate = Phrase.privacy(lower) {
            changePrivacy(isPrivate)
            await reply(isPrivate ? "Okay, this stays between us. I won’t remember any of it." : "Okay, I’m taking notes again.", gen: gen)
            return true
        }
        if Track.isAskedFor(in: utterance) {
            await reply(currentTrack.map(DJLine.name) ?? "Nothing’s playing right now.", gen: gen)
            return true
        }
        if ["skip", "skip this", "skip it", "skip this song", "skip this one", "next", "next song", "next track", "next one"].contains(lower) {
            await skipAndPivot(gen: gen)
            return true
        }
        if lower == "restart" || Phrase.previous.matches(Direction.plain(utterance).joined(separator: " ")) {
            restorePreInterruptState()
            await playPreviousOrRestart(gen: gen, forceRestart: lower == "restart")
            return true
        }
        if LocalHeuristicAgent.isPauseCommand(utterance)
            || lower.hasPrefix("pause the music for ") {
            try? await activeProvider.pause()
            guard isCurrent(gen) else { return true }
            state = currentTrack == nil ? .idle : .paused
            syncExternalKeepAlive()
            syncNowPlayingCenter(force: true)
            return true
        }
        if LocalHeuristicAgent.isResumeCommand(utterance) {
            restorePreInterruptState()
            await explicitPlay(gen: gen)
            return true
        }

        if let request = SongRequest(utterance) {
            await resolveRecording(request, utterance: utterance, gen: gen)
            return true
        }

        // Instant "surprise me / play something new" exploration burst (boosts catalog newness & 2-hop discovery)
        if ["overrask mig", "overrask os", "surprise us", "noget nyt", "spil noget nyt", "ny musik", "surprise me", "play something new", "something new", "new music", "fresh music", "discover", "explore", "new releases"].contains(lower) {
            state = .thinking
            guard await bridgeReady(for: .request(utterance), gen: gen) else { return true }
            do {
                let plan = try await curatePlan(reason: .discoverFresh)
                guard isCurrent(gen) else { return true }
                await applyPlan(plan, userRequested: true, gen: gen)
            } catch {
                guard isCurrent(gen) else { return true }
                surfaceError(error.localizedDescription)
                restorePreInterruptState()
            }
            return true
        }

        // Instant "more like this" radio expansion around the currently playing track
        if let cur = currentTrack,
           ["more like this", "play more like this", "similar", "more of this", "radio"].contains(lower) || Phrase.similar.matches(Direction.plain(utterance).joined(separator: " ")) {
            await similar(to: cur, said: utterance, gen: gen)
            return true
        }

        if let note = LocalHeuristicAgent.extractPreferenceNote(from: utterance) {
            let saved = memory.addPreference(note)
            await reply(saved == nil ? "This is a private session, so I won’t write that down." : "I’ll remember that.", gen: gen)
            noted = saved.map { ($0, Date()) }
            return true
        }

        if let target = LocalHeuristicAgent.extractBanTarget(from: utterance, currentTrack: currentTrack,
                                                             explicitOnly: true) {
            // “No more talking” names nobody. Blocking a word like that would last for good.
            guard Set(Direction.plain(target)).isDisjoint(with: Self.nobody) else {
                acknowledge("Tell me which artist, and I’ll leave them out.")
                return true
            }
            memory.addPreference(target, isBan: true)
            let blocked = DJCandidateRanker.BanFilter([target])
            if let activeDirection, blocked.matches(activeDirection) { self.activeDirection = nil }
            if let direction, blocked.matches(direction.text) { self.direction = nil }
            let matches: (Track) -> Bool = { blocked.matches($0) }
            for track in upcomingQueue.filter(matches) { removeQueuedTrack(track) }
            if let currentTrack, matches(currentTrack) {
                preface = DJLine.blocked(target)
                await stopCurrentRecording(gen: gen, continuePlaying: preInterruptState == .playing)
            } else {
                await reply(DJLine.blocked(target), gen: gen)
            }
            return true
        }
        return false
    }

    private func stopCurrentRecording(gen: UInt64, continuePlaying: Bool) async {
        // A ban or playback failure should never train another skip.
        monitorTask?.cancel()
        lyricsTask?.cancel()
        pendingSetTransition = nil
        state = .thinking
        await activeProvider.stop()
        guard isCurrent(gen) else { return }
        currentTrack = nil
        needsStreamRestart = false
        currentLyrics = nil
        isLoadingLyrics = false
        durationSeconds = 0
        elapsedSeconds = 0
        trackStartedAt = nil
        recentHistory.removeAll()
        state = .idle
        syncExternalKeepAlive()
        syncNowPlayingCenter(force: true)
        guard continuePlaying else { upcomingQueue.removeAll(); return }
        if upcomingQueue.isEmpty {
            await startAutonomousFlow(gen: gen)
        } else {
            await advanceAutonomously(manualSkip: true, gen: gen)
        }
    }

    private func resolveRecording(_ request: SongRequest, utterance: String, gen: UInt64) async {
        state = .thinking
        let provider = activeProviderKind
        let banned = DJCandidateRanker.BanFilter(memory.bannedArtists())
        if banned.matches(request.artist) || banned.matches(request.title) {
            surfaceError("This is in your blocked list. You can allow it again in Profile, under What Juju remembers.")
            restorePreInterruptState()
            return
        }
        var match = await catalog.exactMatch(title: request.title, artist: request.artist, provider: provider)
        guard isCurrent(gen) else { return }
        let cached = match != nil
        if match == nil {
            do {
                let results = try await makeTools().searchCatalog("\(request.title) \(request.artist)", 6)
                guard isCurrent(gen) else { return }
                match = await catalog.exactMatch(title: request.title, artist: request.artist, provider: provider)
                    ?? request.closest(in: results)
            } catch {
                guard isCurrent(gen) else { return }
                guard await bridgeReady(for: .request(utterance), gen: gen) else { return }
                if case MaiError.missingConfiguration(let message) = error {
                    surfaceError(message)
                } else {
                    surfaceError("Couldn’t search \(provider.displayName). Check your connection and try again.")
                }
                restorePreInterruptState()
                return
            }
        }
        guard isCurrent(gen) else { return }
        // “The James Bond song by Adele” describes a song instead of naming it.
        if match == nil, let described = request.description, let results = try? await makeTools().searchCatalog(described, 6) {
            match = results.first { song in
                !LocalHeuristicAgent.isHardUnofficialVariant(song)
                    && song.artist.components(separatedBy: ", ").contains { SongRequest.likeness($0, request.artist) >= 0.8 }
            }
            guard isCurrent(gen) else { return }
        }
        // Olsen Brothers are Brødrene Olsen to their music service.
        if match == nil, let top = try? await activeProvider.fetchTopSongs(by: request.artist), let known = top.first?.leadArtist {
            let results = (try? await makeTools().searchCatalog("\(request.title) \(known)", 6)) ?? []
            match = request.by(known).closest(in: results + top)
            guard isCurrent(gen) else { return }
        }
        // “Rumours by Fleetwood Mac” is a record.
        if match == nil, !request.queue, await playAlbum(request.title, by: request.artist, gen: gen) { return }
        guard let match else {
            surfaceError("Couldn’t find “\(request.title)” by \(request.artist). Try a different spelling.")
            restorePreInterruptState()
            return
        }
        let check: BridgeRecovery? = service.hasOwnPlayer ? .recording(match, next: request.queue) : cached ? .request(utterance) : nil
        await playRecording(match, queue: request.queue, check: check, gen: gen)
    }

    private func playRecording(_ track: Track, queue: Bool, check: BridgeRecovery?, gen: UInt64) async {
        guard limits.allows(track, knowledge: knowledge) else { return acknowledge("That song doesn’t meet the limits I can verify.") }
        guard !DJCandidateRanker.isBanned(track, bannedTerms: memory.bannedArtists()) else {
            surfaceError("This is in your blocked list. You can allow it again in Profile, under What Juju remembers.")
            restorePreInterruptState()
            return
        }
        if let check, !(await bridgeReady(for: check, gen: gen)) { return }
        if queue, currentTrack != nil {
            upcomingQueue = prepending([track])
            do {
                if !(try await activeProvider.lineUp(upcomingQueue)) { try await activeProvider.enqueue(track: track) }
                guard isCurrent(gen) else { return }
                requestedIDs.insert(track.id)
                discoveryTrackIDs.remove(track.id)
                pruneDiscoveryIDs()
            } catch {
                guard isCurrent(gen) else { return }
                upcomingQueue.removeAll { $0.id == track.id }
                surfaceError("Couldn’t add that song to the queue. Try again.")
                restorePreInterruptState()
                return
            }
            noteQueued(track)
            await reply(DJLine.queued(track), gen: gen)
        } else {
            // The playback monitor fills the tail once this recording starts.
            let plan = DJPlan(tracks: [track], spokenIntro: nil, mood: .serene,
                              updatedDirection: "More like \(track.artist)", directRequestTrackID: track.id)
            await applyPlan(plan, userRequested: true, gen: gen)
            if isCurrent(gen), currentTrack?.id == track.id { requestedTrackID = track.id }
        }
    }

    /// Single centralized choke point for ban filtering, anti-repeat dedup, playback start, and DJ speech decision.
    private func applyPlan(_ plan: DJPlan, userRequested: Bool = false, heading: Direction? = nil, isSecret: Bool = false, gen: UInt64) async {
        func failed(_ message: String) {
            surfaceError(message)
            if userRequested {
                restorePreInterruptState()
            } else {
                state = currentTrack == nil ? .idle : .paused
                syncExternalKeepAlive()
            }
        }

        let bans = DJCandidateRanker.BanFilter(memory.bannedArtists())
        var cleanTracks = plan.isList ? limits.filter(plan.tracks.filter { !bans.matches($0) }, knowledge: knowledge) : sanitizeTracks(plan.tracks, allowTrackID: plan.directRequestTrackID)
        if let exceptTitle { cleanTracks.removeAll { SongRequest.likeness(SongTitle($0.title).base, exceptTitle) >= 0.85 } }
        var spare: [Track] = []
        let end = wantedEnd
        if end != nil || stopsAt != nil {
            // Hearts are kept without a length. Songs Mai has met have one.
            for (index, track) in cleanTracks.enumerated() where track.durationSeconds == nil {
                cleanTracks[index].durationSeconds = await catalog.recording(id: track.id, provider: track.provider)?.durationSeconds
            }
            guard isCurrent(gen) else { return }
        }
        if let date = end?.date ?? stopsAt,
           let set = TimedSet.arrange(cleanTracks, toLast: date.timeIntervalSinceNow, opensWithFirst: plan.directRequestTrackID != nil) {
            spare = excludingDuplicates(cleanTracks, of: set)
            cleanTracks = set
        }
        guard let first = cleanTracks.first else {
            failed(plan.isLate ? "\(activeProviderKind.displayName) is taking too long. Try again in a moment."
                : limits.active ? "I couldn’t verify any songs that fit your limits." : "I couldn’t find anything for that on \(activeProviderKind.displayName).")
            return
        }

        if service.player == .beside, needsAccess {
            let selection = Selection(first) { app, gen in
                await app.applyPlan(plan, userRequested: userRequested, heading: heading, isSecret: isSecret, gen: gen)
            }
            guard await bridgeReady(for: .selection(selection), gen: gen) else { return }
        }

        cancelOrders()
        let size = wantedSize
        wantedSize = nil
        let replaced = userRequested ? moment : nil
        let opener = !localMix || first.id == plan.tracks.first?.id ? plan.spokenIntro : nil
        let line = [preface ?? opener, end?.line ?? size.map(DJLine.size) ?? wantedSongs.map(DJLine.ending(songs:)), promise].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        let isAnswer = preface != nil
        (promise, preface) = (nil, nil)
        let intro = settings.talksBetweenSongs && (userRequested || isAnswer || end != nil || tracksSinceLastSpoke >= 2) && !line.isEmpty ? isSecret ? line : DJLine.introduce(first, after: line) : nil
        // Where nothing may sound over a song, Juju speaks first.
        if !service.terms.talkingOver, let intro {
            Task { [provider = activeProvider] in await provider.prepare(cleanTracks) }
            tracksSinceLastSpoke = 0
            await speakWithDucking(intro, handsOver: true, gen: gen)
            guard isCurrent(gen) else { return }
        }
        do {
            try await activeProvider.playSet(tracks: cleanTracks)
            guard isCurrent(gen) else { return }
            vibe = plan.mood.palette
            if let dir = plan.updatedDirection { activeDirection = dir }
            if userRequested {
                if let replaced { earlier = replaced }
                direction = heading ?? Direction(artist: first.leadArtist)
                direction?.rejected = styleCorrections
                let direction = direction
                history.note { $0.song = first; $0.direction = direction }
            }
            pendingSetTransition = nil
            discoveryTrackIDs = plan.discoveryTrackIDs
            upcomingQueue = Array(cleanTracks.dropFirst())
            if let end { stop(at: end.date) }
            wantedEnd = nil
            spareSongs = spare
            requestedEnd = plan.isList || plan.directRequestTrackID != nil ? cleanTracks.last?.id : nil
            if plan.directRequestTrackID == first.id { requestedIDs.insert(first.id) }
            if userRequested { heardForWish = [] }
            // Its own suggestions don't count as wishes, or it would only ever hear itself.
            if userRequested, heading != nil, plan.directRequestTrackID == nil, !isFromDream { noteAsk() }
            setActiveTrack(first)
            if let songs = wantedSongs {
                cancelStop()
                (songsLeft, stopsAfterSong) = (songs > 1 ? songs - 1 : nil, songs == 1)
                wantedSongs = nil
            }
            consecutiveRemotePausedPolls = 0
            lastFailedRefillAt = nil
            if let size { deliver([SetOrder("same", size, onTopOf: [first] + upcomingQueue)]) }
        } catch {
            guard isCurrent(gen) else { return }
            failed(error.localizedDescription)
            return
        }

        if let intro, service.terms.talkingOver {
            tracksSinceLastSpoke = 0
            preInterruptState = .playing
            await speakWithDucking(intro, gen: gen)
            guard isCurrent(gen) else { return }
        } else if intro == nil {
            tracksSinceLastSpoke += 1
        }

        state = .playing
        syncExternalKeepAlive()
        startPlaybackMonitor()
    }

    private func triggerPendingTransitionIfNeeded(trackID: String, gen: UInt64) async {
        guard let pending = pendingSetTransition, pending.firstTrackID == trackID, let song = currentTrack else { return }
        pendingSetTransition = nil
        vibe = pending.mood.palette
        if let dir = pending.direction { activeDirection = dir }
        if settings.talksBetweenSongs, let intro = pending.spokenIntro, !intro.isEmpty {
            tracksSinceLastSpoke = 0
            preInterruptState = .playing
            await BackgroundTaskGuard.run(named: "mai.dj.transition") {
                await self.speakWithDucking(DJLine.introduce(song, after: intro), isInvited: false, gen: gen)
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

                await self.activeProvider.waitForChange(atMost: self.monitorInterval())
                guard !Task.isCancelled else { break }
                // A look at a player beside Juju costs nothing, and somebody can press a button on the lock screen at any time.
                let isBeside = self.service.player == .beside
                guard self.state == .playing || self.state == .speaking || isBeside && self.state != .idle else { continue }

                tick += 1
                let expectedProvider = self.activeProviderKind
                let expectedGen = self.actionGeneration

                if self.looks(at: tick), let snap = try? await self.activeProvider.currentPlayback() {
                    guard !Task.isCancelled,
                          self.activeProviderKind == expectedProvider,
                          self.actionGeneration == expectedGen else {
                        continue
                    }
                    if snap.durationSeconds > 0 { self.durationSeconds = snap.durationSeconds }
                    self.elapsedSeconds = snap.elapsedSeconds
                    self.maxElapsedForCurrentTrack = max(self.maxElapsedForCurrentTrack, snap.elapsedSeconds)
                    if snap.isPlaying { self.diary.hear(snap.elapsedSeconds) }
                    // A breath before the end, so the next song never gets a word in. A player beside Juju ends by itself.
                    if !isBeside, self.stopsAfterSong, self.durationSeconds > 5, snap.remainingSeconds < 0.6 { await self.stopIfLastSong() }

                    if self.service.hasOwnPlayer {
                        await self.follow(snap)
                    } else if snap.hasEnded {
                        self.runSerialized { gen in await self.advanceAutonomously(manualSkip: false, gen: gen) }
                        continue
                    }

                    // Proactively refill when <= 1 upcoming track remains (full song runway + 30s failure backoff)
                    let refillWindow = self.durationSeconds > 35 ? 30.0 : 14.0
                    let backoffClear = self.lastFailedRefillAt.map { Date().timeIntervalSince($0) >= 30 } ?? true
                    let timing = self.timing()
                    let isEnough = self.songsLeft.map { self.upcomingQueue.count >= $0 } ?? false
                    // iOS may put Juju to sleep in somebody's pocket. A player beside it goes on as long as it has songs.
                    let isAlone = !self.isSceneActive && isBeside && self.upcomingQueue.count < 8
                    let needsRefill = timing == .short || timing == .open && !isEnough && (self.upcomingQueue.isEmpty || isAlone ||
                        (self.upcomingQueue.count == 1 && snap.remainingSeconds > 0 && snap.remainingSeconds < refillWindow))
                    if self.durationSeconds > 15, self.state != .thinking, self.state != .listening,
                       needsRefill,
                       backoffClear,
                       self.refillTask == nil, self.orderTask == nil {
                        self.startProactiveRefill()
                    }
                } else if self.service.countsLooks && self.state == .playing {
                    // Count along in between.
                    let step = 0.5
                    self.elapsedSeconds = min(self.durationSeconds > 0 ? self.durationSeconds : self.elapsedSeconds + step, self.elapsedSeconds + step)
                }

                self.syncNowPlayingCenter(force: false)
            }
        }
    }

    /// Where every look at the player counts, look often when something is likely
    /// to change, and count along in between.
    private func looks(at tick: Int) -> Bool {
        guard service.countsLooks, isSceneActive else { return true }
        let isRestless = elapsedSeconds < 15 || (durationSeconds > 0 && durationSeconds - elapsedSeconds < 10) || consecutiveRemotePausedPolls > 0
        return tick % (isRestless ? 6 : 18) == 0
    }

    private func monitorInterval() -> Duration {
        if isSceneActive { return .milliseconds(500) }
        guard service.countsLooks else { return .seconds(3) }
        let remaining = max(0, durationSeconds - elapsedSeconds)
        return (durationSeconds > 0 && remaining <= 42) ? .seconds(4) : .seconds(10)
    }

    /// Whether the player still misses this many of the songs that wait.
    private func isBehind(by songs: Int) async -> Bool {
        guard !service.hasOpenQueue else { return false }
        var missing = 0
        for song in upcomingQueue where missing < songs { if !(await activeProvider.isLinedUp(song)) { missing += 1 } }
        return missing >= songs
    }

    /// A player that can't take a song back gets the next one just before its turn. A long list goes over
    /// whole at the start of a song, where a short gap bothers nobody. Then a party goes on without Juju.
    private func feed(_ snap: PlaybackSnapshot, startsSong: Bool) async {
        guard !service.hasOpenQueue, snap.isPlaying, !stopsAfterSong, let next = upcomingQueue.first else { return }
        if startsSong, await isBehind(by: 9) { return await rebuildCurrentStream(at: snap.elapsedSeconds, gen: actionGeneration) }
        guard snap.remainingSeconds < 20, !(await activeProvider.isLinedUp(next)) else { return }
        try? await activeProvider.enqueue(track: next)
    }

    /// The player went on by itself, or somebody pressed a button on the lock screen. What it goes on
    /// with now is what really waits.
    private func adoptQueue(of snap: PlaybackSnapshot, from song: Track) {
        if let upcoming = snap.upcoming { upcomingQueue = upcoming } else { upcomingQueue.removeAll { $0.id == song.id } }
    }

    /// Keeps up with a service's own player. It goes on, stops and starts without asking Juju.
    private func follow(_ snap: PlaybackSnapshot) async {
        // Then whatever it's working on decides what happens next.
        let isBusy = state == .listening || state == .thinking
        let startsSong = snap.currentTrack.map { song in song.id != currentTrack?.id && upcomingQueue.contains { $0.id == song.id } } ?? false
        defer { Task { await feed(snap, startsSong: startsSong) } }
        if let remote = snap.currentTrack, remote.id != currentTrack?.id {
            if let previous = currentTrack {
                let playedFor = trackStartedAt.map { Date().timeIntervalSince($0) } ?? 999
                memory.recordSignal(
                    track: previous,
                    kind: playedFor < 28 ? .earlySkip : .completed,
                    wasDiscovery: discoveryTrackIDs.contains(previous.id)
                )
            }
            let wasLast = stopsAfterSong
            adoptQueue(of: snap, from: remote)
            let isFree = adoptNextTrack(remote, duringRequest: isBusy)
            elapsedSeconds = snap.elapsedSeconds
            if wasLast, isFree { return await stopIfLastSong() }
            if isFree { await triggerPendingTransitionIfNeeded(trackID: remote.id, gen: actionGeneration) }
        }

        if snap.hasEnded, stopsAfterSong || isBusy {
            handledQueueEnd = true
            guard isBusy else { return await stopIfLastSong() }
            if stopsAfterSong { cancelStop(); preInterruptState = .paused }
        } else if isBusy, !resumesAfterTalking, currentTrack != nil {
            preInterruptState = snap.isPlaying ? .playing : .paused
        } else if state == .speaking, snap.isPlaying, service.player == .beside, !service.terms.talkingOver {
            return hush()
        }

        if !snap.isPlaying && state == .playing {
            consecutiveRemotePausedPolls += 1
            if consecutiveRemotePausedPolls >= 2 || snap.hasEnded {
                // The last song is over when the player says so, or when it's back at the start after playing a while.
                if snap.hasEnded || durationSeconds > 10 && snap.elapsedSeconds < 2 && maxElapsedForCurrentTrack >= 15 {
                    consecutiveRemotePausedPolls = 0
                    let isEmpty = upcomingQueue.isEmpty
                    runSerialized { gen in
                        if isEmpty { await self.startAutonomousFlow(gen: gen) } else { await self.advanceAutonomously(manualSkip: true, gen: gen) }
                    }
                } else {
                    state = .paused
                    syncExternalKeepAlive()
                    syncNowPlayingCenter(force: true)
                }
            }
        } else if snap.isPlaying {
            consecutiveRemotePausedPolls = 0
            if state == .paused {
                state = .playing
                syncExternalKeepAlive()
            }
        }
    }

    /// After a single recording starts, use the provider's radio graph first.
    /// Searching that title again can fill the queue with covers of the same song.
    private func continuationPlan(_ count: Int = 8) async throws -> DJPlan {
        if let shelf = topicShelf, [direction?.style, activeDirection].contains(shelf.topic), shelf.songs.count < 3, !endless.isEmpty { topicShelf = (shelf.topic, endless.shuffled()) }
        if let shelf = topicShelf, [direction?.style, activeDirection].contains(shelf.topic), shelf.songs.count >= 3 {
            topicShelf = (shelf.topic, Array(shelf.songs.dropFirst(count)))
            return DJPlan(tracks: Array(shelf.songs.prefix(count)), spokenIntro: nil, mood: .golden, updatedDirection: nil)
        }
        if !localMix, !limits.active, direction?.hasNamedStyle != true, let seed = currentTrack, waiting.isEmpty {
            let tools = makeTools()
            let related = (try? await tools.fetchRelated(seed, stopsAt == nil ? 16 : 20)) ?? []
            try Task.checkCancellation()
            var context = makeContext(library: (cachedLibrary?.recent ?? [], cachedLibrary?.liked ?? []))
            context.taste.localModel = await memory.fittedModel()
            let ranked = LocalHeuristicAgent.radioTracks(after: seed, related: related, context: context)
            if ranked.tracks.count >= 3 {
                return DJPlan(tracks: ranked.tracks, spokenIntro: nil, mood: .serene,
                              updatedDirection: nil, discoveryTrackIDs: ranked.discoveryTrackIDs)
            }
        }
        try Task.checkCancellation()
        return try await curatePlan(reason: .refill)
    }

    func waitForRefill() async { await refillTask?.value }

    func startProactiveRefill() {
        let expectedProvider = activeProviderKind
        let refillGen = actionGeneration
        refillTask?.cancel()
        isFindingNext = true
        refillTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.actionGeneration == refillGen {
                    self.refillTask = nil
                    self.isFindingNext = false
                }
            }
            await BackgroundTaskGuard.run(named: "mai.dj.refill") {
                let current = self.currentTrack.map { SongTitle($0.title).base }
                var found: DJPlan?, clean: [Track] = []
                // Every empty answer moves on to other lists and other artists. Look there before the wish gives way.
                for _ in 0..<(self.direction?.hasNamedStyle == true || self.direction?.origin != nil ? 5 : 1) where clean.isEmpty {
                    let plan = try? await self.continuationPlan()
                    guard !Task.isCancelled, self.activeProviderKind == expectedProvider, self.isCurrent(refillGen) else { return }
                    guard let plan else { break }
                    found = plan
                    clean = self.limits.filter(self.excludingDuplicates(self.sanitizeTracks(plan.tracks, allowTrackID: nil), of: self.upcomingQueue),
                                               knowledge: self.knowledge, after: self.upcomingQueue)
                        .filter { SongTitle($0.title).base != current }
                }
                guard let nextPlan = found else {
                    self.lastFailedRefillAt = Date()
                    return
                }
                if clean.isEmpty, !self.localMix || self.followsWish,
                   let near = await self.songsNearTheLast() { clean = near }
                guard self.isCurrent(refillGen) else { return }
                guard let firstNew = clean.first else {
                    self.lastFailedRefillAt = Date()
                    return
                }

                self.lastFailedRefillAt = nil
                self.discoveryTrackIDs.formUnion(nextPlan.discoveryTrackIDs)
                self.upcomingQueue.append(contentsOf: clean)
                self.pruneDiscoveryIDs()
                if let dry = self.drySpell, dry.first == firstNew.id {
                    self.pendingSetTransition = (firstNew.id, dry.line, .golden, dry.direction)
                    self.drySpell = nil
                } else if nextPlan.spokenIntro != nil || nextPlan.updatedDirection != nil {
                    let line = !self.localMix || firstNew.id == nextPlan.tracks.first?.id ? nextPlan.spokenIntro : nil
                    self.pendingSetTransition = (firstNew.id, line, nextPlan.mood, nextPlan.updatedDirection)
                }
                await self.syncUpcomingProviderQueue(clean, replacing: false, isBehind: true)
            }
        }
    }

    /// What they asked for has run dry. Neighbours of the last song go on when they surely belong to the wish.
    /// Then it gives way a little, and Juju says so before anything else plays. When that's gone as well, the
    /// best of it plays again: somebody who asked for lo-fi would rather hear it twice than hear folk.
    private func songsNearTheLast() async -> [Track]? {
        guard let wanted = direction, wanted.hasNamedStyle || wanted.origin != nil else {
            guard !limits.active, direction?.exclusions.isEmpty != false, direction?.voice == nil else { return nil }
            return await relatives(12)
        }
        let known = dry.flatMap { $0.now == wanted ? $0 : nil } ?? (wish: wanted, now: wanted, used: 0)
        if known.used == 0, let near = await relatives(30, belongingTo: wanted) { return near }
        guard direction == wanted else { return nil }
        let context = await buildContext(), tools = makeTools(), steps = known.wish.nextDoor
        for (index, step) in steps.enumerated().dropFirst(known.used) {
            let plan = await dj.planSet(for: step, artists: step.hasNamedStyle ? [] : Crate.artists(for: step) ?? [], line: "", context: context, tools: tools)
            guard !Task.isCancelled, direction == wanted else { return nil }
            let songs = limits.filter(excludingDuplicates(sanitizeTracks(plan.tracks, allowTrackID: nil), of: upcomingQueue + recentHistory.prefix(30)), knowledge: knowledge, after: upcomingQueue)
            guard songs.count >= 3 else { continue }
            direction = step
            dry = (known.wish, step, index + 1)
            drySpell = (songs[0].id, "That’s all the \(known.wish.text) I could find. Now \(step.text).", step.text)
            return Array(songs.prefix(8))
        }
        let again = isFilling ? [] : bestAgain()
        guard let first = again.first else { return nil }
        if known.used <= steps.count { drySpell = (first.id, "That’s all the \(known.wish.text) I could find, so here’s the best of it again.", known.wish.text) }
        direction = known.wish
        dry = (known.wish, known.wish, steps.count + 1)
        return again
    }

    private func relatives(_ memory: Int, belongingTo wish: Direction? = nil) async -> [Track]? {
        guard let seed = upcomingQueue.last ?? currentTrack else { return nil }
        let related = (try? await makeTools().fetchRelated(seed, 16)) ?? []
        let near = limits.filter(excludingDuplicates(sanitizeTracks(related, allowTrackID: nil), of: upcomingQueue + recentHistory.prefix(memory)), knowledge: knowledge, after: upcomingQueue)
            .filter { song in !LocalHeuristicAgent.isHardUnofficialVariant(song) && wish.map { belongs(song, to: $0) } != false }
        return near.isEmpty ? nil : Array(near.prefix(5))
    }

    /// Whether a song nobody looked for belongs to what they asked for. Not knowing isn't enough.
    private func belongs(_ song: Track, to wish: Direction) -> Bool {
        guard song.provider.allowsLearning, let ear = knowledge as? any SongEar, let style = wish.style.flatMap(StyleBook.style(named:)),
              let fit = ear.fit(of: song, to: style), fit.value >= 0.6, fit.certainty >= 0.45 else { return false }
        return RecordingCheck.fit(song, title: SongTitle(song.title), facts: knowledge.facts(for: song), voice: ear.vocals(in: song), direction: wish) != nil
    }

    /// What they liked of it first, nothing they skipped, and nothing from the last few minutes.
    private func bestAgain() -> [Track] {
        let skipped = Set(memory.snapshot(recentFromProvider: [], likedFromProvider: []).recentlySkipped), last = Set(upcomingQueue.map(\.id) + recentHistory.prefix(8).map(\.id))
        let songs = heardForWish.filter { !last.contains($0.id) && !skipped.contains($0.summaryLine) }.shuffled()
        guard songs.count >= 4 else { return [] }
        let best = songs.filter(memory.isLoved) + songs.filter { !memory.isLoved($0) }
        var set: [Track] = [], rest = Array(best.prefix(8))
        while let index = rest.firstIndex(where: { $0.leadArtist != set.last?.leadArtist }) ?? rest.indices.first { set.append(rest.remove(at: index)) }
        return set
    }

    // MARK: - Inline Implicit Intelligence Router & Fallback

    private var localMix: Bool {
        forceAgentOverride == nil && (!service.terms.sharingTaste || !usesCloudKey)
    }

    private var followsWish: Bool {
        MoodShelf.follows(direction) || direction?.qualities.isEmpty == false || direction?.occasion != nil
    }

    private func personalPlan(_ reason: SetPlanReason) async throws -> DJPlan {
        let kind = activeProviderKind, provider = activeProvider, version = catalogGeneration
        let mayRead = canUseLibrary && kind.allowsLearning
        let cached = cachedLibrary.flatMap { mayRead && $0.provider == kind ? $0 : nil }
        let libraryIsFresh = cached.map { Date().timeIntervalSince($0.fetchedAt) < 300 } == true
        let readHistory = kind.allowsLearning && !memory.isPrivate
        let budget = Duration.milliseconds(420)
        async let library = PersonalMix.load(within: budget) {
            guard mayRead, !libraryIsFresh else { return nil as (recent: [Track], liked: [Track])? }
            return try? await provider.fetchTasteLibrary()
        }
        async let journal = PersonalMix.load(within: budget) { [diary] in
            readHistory ? await diary.dreamRows() : nil
        }
        async let fitted = PersonalMix.load(within: budget) { [memory] in
            readHistory ? await memory.fittedModel() : nil
        }
        let (fresh, rows, model) = await (library, journal, fitted)
        try Task.checkCancellation()
        guard kind == activeProviderKind, version == catalogGeneration else { throw CancellationError() }
        let answered = fresh.flatMap { $0.liked.isEmpty && $0.recent.isEmpty ? nil : $0 }
        if let answered { cachedLibrary = (kind, Date(), answered.recent, answered.liked) }
        let account = kind.allowsLearning ? answered?.liked ?? cached?.liked ?? [] : []
        let recent = kind.allowsLearning ? answered?.recent ?? cached?.recent ?? [] : []
        var scene = makeContext(library: (recent, account))
        if kind.allowsLearning {
            let hearts = memory.lovedSongs(limit: 80).filter { $0.provider == kind }
            scene.taste.likedTracks = hearts + account.filter { !memory.isUnloved($0) }
        }
        if let model { scene.taste.localModel = model }
        if reason == .refill {
            scene.recentQueueHistory = Array((waiting.reversed() + recentHistory).prefix(isFilling ? 230 : 30))
            scene.currentTrack = waiting.last ?? currentTrack
        }
        let last = scene.currentTrack
        let follow = reason == .refill && (last?.id == requestedEnd || last.map { requestedIDs.contains($0.id) } == true)
        let wishes = rows?.asks.prefix(24).map(\.topic) ?? []
        let styles = wishes.compactMap { topic -> String? in
            switch topic {
            case .style(let name): name
            case .sound(let sound): sound.rawValue
            default: nil
            }
        }
        mixTurn += 1
        let history = MixHistory(provider: kind, plays: rows?.plays ?? [], artists: wishes.compactMap(\.artist),
                                 styles: styles, following: follow ? last : nil, turn: mixTurn)
        return try await PersonalMix.make(reason, context: scene, tools: makeTools(), history: history).plan
    }

    private func curatePlan(reason: SetPlanReason) async throws -> DJPlan {
        if localMix || isFilling && forceAgentOverride == nil, !limits.active, reason == .discoverFresh || !followsWish {
            return try await personalPlan(reason)
        }
        var context = await buildContext()
        if case .autonomous = reason { context.isFirstMix = currentTrack == nil && recentHistory.isEmpty && direction == nil }
        try Task.checkCancellation()
        let tools = makeTools()
        if forceAgentOverride == nil, limits.active || isFilling || (reason != .discoverFresh && context.direction?.hasNamedStyle == true) {
            if reason == .refill {
                // The latest first. The last song in the queue plays right before what comes now.
                context.recentQueueHistory = Array((waiting.reversed() + recentHistory).prefix(isFilling ? 230 : 30))
                context.currentTrack = waiting.last ?? currentTrack
            }
            return try await dj.planNextSet(reason: reason, context: context, tools: tools)
        }
        let primary = pickEngine()
        do {
            let plan = try await primary.planNextSet(reason: reason, context: context, tools: tools)
            if !plan.tracks.isEmpty || forceAgentOverride != nil || primary is LocalHeuristicAgent {
                return plan
            }
        } catch {
            try Task.checkCancellation()
            if primary is LocalHeuristicAgent { throw error }
            // If On-Device Apple Intelligence fails while locked, try Cloud if available before heuristic
            if usesCloudKey && primary is OnDeviceFoundationAgent {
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
        try Task.checkCancellation()
        let tools = makeTools()
        let engine = OnDeviceFoundationAgent.isSystemModelAvailable ? onDeviceAgent : heuristicAgent
        let primary = forceAgentOverride ?? (LocalHeuristicAgent.canHandleLocally(utterance) ? heuristicAgent : engine)
        do {
            guard primary is OnDeviceFoundationAgent else { return try await primary.handleUserRequest(utterance, context: context, tools: tools) }
            // The phone's model can be busy with something else. Nobody waits for that.
            return try await withThrowingTaskGroup(of: DJResponseKind.self) { group in
                group.addTask { try await primary.handleUserRequest(utterance, context: context, tools: tools) }
                group.addTask {
                    try await Task.sleep(for: .seconds(9))
                    throw MaiError.onDeviceModelUnavailable("The language model is taking too long.")
                }
                defer { group.cancelAll() }
                return try await group.next()!
            }
        } catch {
            try Task.checkCancellation()
            if primary is LocalHeuristicAgent { throw error }
            // The words that are clear say more than a search for the whole sentence.
            if primary is OnDeviceFoundationAgent, let gist = Direction.gist(of: utterance) { return .followUp(.steer(Direction(gist), change: nil)) }
            return try await heuristicAgent.handleUserRequest(utterance, context: context, tools: tools)
        }
    }

    /// Nothing goes to the cloud in a private session.
    private var usesCloudKey: Bool { settings.hasCloudAPIKey && !memory.isPrivate && !privatePlayback && !Self.localTurn }
    /// The listener's own plan answers what they say. It never plans music by itself.
    private var asksChatGPT: Bool { chatGPT?.stage == .signedIn && !memory.isPrivate }
    private var asksCloud: Bool { !memory.isPrivate && (asksChatGPT || settings.hasCloudAPIKey) }
    @TaskLocal private static var localTurn = false

    /// Implicit intelligence rule: Cloud API when a key is set, else Apple FoundationModels, else local heuristic.
    private func pickEngine() -> any SetPlanner {
        if let forceAgentOverride { return forceAgentOverride }
        if !service.terms.models { return heuristicAgent }
        if usesCloudKey { return cloudAgent }
        if OnDeviceFoundationAgent.isSystemModelAvailable { return onDeviceAgent }
        return heuristicAgent
    }

    // MARK: - Voice & Ducking

    private func speakWithDucking(_ text: String, isInvited: Bool = true, handsOver: Bool = false, gen: UInt64) async {
        guard isCurrent(gen) else { return }
        let text = DJLine.tidy(text)
        voice.begin(text)
        conversationEnd?.cancel()
        let isKept = conversation?.isKept ?? true
        conversation = Conversation(request: conversation?.request ?? "", reply: text, isInvited: conversation?.isInvited ?? isInvited, isKept: isKept)
        if isInvited, isKept { history.note { $0.reply = text } }
        state = .speaking
        releaseAnswerWaiters()
        audioDirector.setDucking(true)
        let takesTurns = !service.terms.talkingOver && currentTrack != nil && preInterruptState == .playing
        if takesTurns {
            resumesAfterTalking = true
            try? await activeProvider.pause()
        }
        await audioDirector.prepareSessionForSpeech()
        guard isCurrent(gen) else { return }

        let follow: @MainActor @Sendable (SpeechProgress) -> Void = { [weak self] progress in
            guard let self, self.actionGeneration == gen, self.state == .speaking else { return }
            self.voice.follow(progress)
        }
        var isSpoken = false
        isHushed = false
        // What Juju says can be about a song or a like that may not leave the phone.
        let staysHere = !usesCloudKey || !isKept || !service.terms.sharingTaste
        for engine in staysHere ? [systemVoice] : [cloudVoice, systemVoice] where !isSpoken && !isHushed {
            let words = Task { try await engine.speak(text, onProgress: follow) }
            speech = words
            isSpoken = await withTaskCancellationHandler { (try? await words.value) != nil } onCancel: { words.cancel() }
            guard isCurrent(gen) else { return }
        }
        if takesTurns, !handsOver {
            resumesAfterTalking = false
            let isBehind = await isBehind(by: 1)
            if let currentTrack, owesOrder || isBehind { try? await activeProvider.playSet(tracks: [currentTrack] + upcomingQueue, from: elapsedSeconds) }
            else { try? await activeProvider.resume() }
            guard isCurrent(gen) else { return }
        }
        // If no voice worked, leave the words up long enough to read.
        if !isSpoken, !isHushed { answer(text) }
        voice.level = 0
        // The caller's next state brings the music back up.
    }

    private func endSteeringForTransport(gen: UInt64) async {
        if state == .listening {
            isMicrophoneLive = false
            await speechInput.cancel()
            guard isCurrent(gen) else { return }
            isListeningKeyboardMode = false
            audioDirector.restoreSessionAfterListening()
            restorePreInterruptState()
        } else if state == .speaking {
            await stopAllVoiceOutput()
            guard isCurrent(gen) else { return }
            restorePreInterruptState()
        } else if state == .thinking {
            restorePreInterruptState()
        }
    }

    /// Cuts Juju short. Whatever it was about to do goes on.
    private func hush() {
        isHushed = true
        speech?.cancel()
        Task { await stopAllVoiceOutput() }
    }

    private func stopAllVoiceOutput() async {
        await systemVoice.stopSpeaking()
        await cloudVoice.stopSpeaking()
        voice.level = 0
    }

    // MARK: - Helpers

    private func invalidateActions() {
        bridgeRecovery = nil
        #if DEBUG
        audioDirector.cancelPlaybackMeasurement()
        #endif
        actionGeneration &+= 1
        activeActionTask?.cancel()
        activeActionTask = nil
        tailReplanTask?.cancel()
        tailReplanTask = nil
        refillTask?.cancel()
        refillTask = nil
        isFindingNext = false
        (wantedEnd, wantedSize, draft, isAfterAgent, isMidway) = (nil, nil, nil, false, false)
    }

    private func runSerialized(_ operation: @escaping @MainActor (UInt64) async -> Void) {
        invalidateActions()
        let gen = actionGeneration
        let pendingStop = providerStop
        activeActionTask = Task { @MainActor [weak self] in
            await pendingStop?.value
            guard self?.isCurrent(gen) == true else { return }
            self?.providerStop = nil
            await BackgroundTaskGuard.run(named: "mai.action.\(gen)") {
                await operation(gen)
            }
        }
    }

    private func isCurrent(_ gen: UInt64) -> Bool {
        !Task.isCancelled && actionGeneration == gen
    }

    private func updateBuffering() {
        bufferingTask?.cancel()
        bufferingTask = nil
        guard !service.hasOwnPlayer, audioDirector.isWaitingForStream else {
            isBuffering = false
            return
        }
        bufferingTask = Task { @MainActor [weak self] in
            // Avoid flashing a status label on normal short transitions.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self, self.audioDirector.isWaitingForStream else { return }
            self.isBuffering = true
        }
    }

    private func setActiveTrack(_ track: Track) {
        needsStreamRestart = false
        bridgeRecovery = nil
        handledQueueEnd = false
        isBuffering = false
        updateBuffering()
        if repeatsSong, track.id != currentTrack?.id {
            repeatsSong = false
            let provider = activeProvider
            Task { _ = try? await provider.repeatSong(false) }
        }
        if track.id != currentTrack?.id, let left = songsLeft {
            songsLeft = left > 1 ? left - 1 : nil
            stopsAfterSong = left == 1
        }
        currentTrack = track
        limits.started(track)
        let isRequested = requestedIDs.remove(track.id) != nil
        if requestedEnd != track.id, !upcomingQueue.contains(where: { $0.id == requestedEnd }) { requestedEnd = nil }
        if isRequested, requestedEnd == nil { requestedEnd = track.id }
        diary.begin(track, requested: isRequested)
        let likedInAccount = cachedLibrary?.liked.contains { $0.id == track.id } == true && !memory.isUnloved(track)
        if likedInAccount || memory.isLoved(track) {
            lovedTrackIDs.insert(track.id)
        } else {
            lovedTrackIDs.remove(track.id)
        }
        recentHistory.insert(track, at: 0)
        if recentHistory.count > 30 { recentHistory.removeLast(recentHistory.count - 30) }
        if !heardForWish.contains(where: { $0.id == track.id }) { heardForWish.insert(track, at: 0) }
        if heardForWish.count > 60 { heardForWish.removeLast() }
        memory.recordPlayStart(track: track, wasDiscovery: discoveryTrackIDs.contains(track.id), wasRequested: isRequested,
                               moment: TasteMoment(multimodalContext.currentSnapshot()))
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

    private func syncUpcomingProviderQueue(_ inserted: [Track], replacing: Bool, isBehind: Bool = false) async {
        if service.hasOpenQueue {
            // A player beside Juju gets them all in one go.
            if replacing || service.player == .beside, (try? await activeProvider.lineUp(upcomingQueue)) == true { return }
        } else {
            // What comes last can wait. `feed` hands it over in time.
            if isBehind { return }
            // The player goes on with its own old list, unless it gets the new one.
            if replacing {
                guard !inserted.isEmpty else { return }
                if state == .paused || isTalking { owesOrder = true } else { await rebuildCurrentStream(at: elapsedSeconds, gen: actionGeneration) }
                return
            }
        }
        for t in inserted {
            guard !Task.isCancelled else { return }
            try? await activeProvider.enqueue(track: t)
        }
    }

    private func loadLyrics(for track: Track) {
        lyricsTask?.cancel()
        guard track.provider.service.terms.lyrics else {
            (currentLyrics, isLoadingLyrics, needsDeferredLyrics) = (nil, false, false)
            return
        }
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

    private func prepending(_ songs: [Track]) -> [Track] {
        let rest = excludingDuplicates(upcomingQueue, of: songs)
        return songs + limits.filter(rest, knowledge: knowledge, after: songs)
    }

    private func excludingDuplicates(_ tracks: [Track], of existing: [Track]) -> [Track] {
        let ids = Set(existing.map(\.id))
        let keys = Set(existing.map(\.normalizedDedupKey))
        return tracks.filter { !ids.contains($0.id) && !keys.contains($0.normalizedDedupKey) }
    }

    private func sanitizeTracks(_ tracks: [Track], allowTrackID: String?) -> [Track] {
        let banned = DJCandidateRanker.BanFilter(memory.bannedArtists())
        // In December every search brings up Christmas. It only plays when someone wants it.
        let isFestive = [history.last?.said, direction?.text, currentTrack?.title].compactMap(\.self).contains(where: SongTitle.isChristmas)
        var seenIDs = Set<String>()
        var seenKeys = Set<String>()
        if let cur = currentTrack, cur.id != allowTrackID {
            seenIDs.insert(cur.id)
            seenKeys.insert(cur.normalizedDedupKey)
        }

        var clean: [Track] = []
        for track in tracks {
            guard seenIDs.insert(track.id).inserted else { continue }
            // “Play the live one” is meant as a second helping of the same song.
            guard seenKeys.insert(track.normalizedDedupKey).inserted || track.id == allowTrackID else { continue }
            if banned.matches(track) { continue }
            if !isFestive, track.id != allowTrackID, track.isChristmas { continue }
            clean.append(track)
        }
        return limits.filter(clean, knowledge: knowledge)
    }

    private func syncExternalKeepAlive() {
        let isActiveSession = (state == .playing || state == .thinking || state == .speaking)
        audioDirector.setExternalKeepAlive(active: service.hasOwnPlayer && isActiveSession)
        if state == .playing || state == .speaking {
            multimodalContext.startMonitoring()
        } else {
            multimodalContext.stopMonitoring()
        }
    }

    private func syncNowPlayingCenter(force: Bool) {
        // A service's own player also has the lock screen.
        if service.hasOwnPlayer {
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
            let resumes = resumesAfterTalking
            state = currentTrack == nil ? .idle : .playing
            if resumes, state == .playing {
                let gen = actionGeneration
                Task { @MainActor [weak self] in
                    guard let self, self.isCurrent(gen), self.state == .playing else { return }
                    try? await self.activeProvider.resume()
                    self.syncNowPlayingCenter(force: true)
                }
            }
            // A shortcut can interrupt the first intro before applyPlan starts monitoring.
            if state == .playing && monitorTask == nil { startPlaybackMonitor() }
            if state == .playing, handledQueueEnd, let finished = currentTrack?.id {
                let gen = actionGeneration
                let action = activeActionTask
                Task { @MainActor [weak self] in
                    await action?.value
                    guard let self, self.isCurrent(gen), self.state == .playing,
                          self.handledQueueEnd, self.currentTrack?.id == finished else { return }
                    self.runSerialized { nextGen in
                        await self.advanceAutonomously(manualSkip: true, gen: nextGen)
                    }
                }
            }
        default:
            state = .idle
        }
        voice.level = 0
        syncExternalKeepAlive()
    }

    private func surfaceError(_ message: String) {
        attentionPulseCount += 1
        // Someone talking to Mai gets the answer from Mai, not from a footnote.
        if conversation != nil, isSceneActive { answer(message) } else { showNotice(message) }
    }

    private func showNotice(_ message: String) {
        lastError = message
        errorClearTask?.cancel()
        errorClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4.5))
            guard !Task.isCancelled else { return }
            self?.lastError = nil
        }
    }

    private var activeProvider: any MusicProvider { sources[activeProviderKind] }
    /// What it can do and what it allows. Nothing here asks which service it is.
    var likedSongs: [Track] { memory.lovedSongs().filter { $0.provider == activeProviderKind } }

    private var service: MusicService { activeProviderKind.service }
    /// Nil when the service plays its songs itself.
    private var streaming: (any StreamingProvider)? { activeProvider as? any StreamingProvider }

    private func buildContext() async -> DJContext {
        let expectedProvider = activeProviderKind
        let providerRef = activeProvider
        let version = catalogGeneration
        let library: (recent: [Track], liked: [Track])
        if !canUseLibrary {
            library = ([], [])
        } else if let cached = cachedLibrary,
           cached.provider == expectedProvider,
           Date().timeIntervalSince(cached.fetchedAt) < 300 {
            library = (cached.recent, cached.liked)
        } else if let fetched = try? await providerRef.fetchTasteLibrary() {
            if activeProviderKind == expectedProvider, catalogGeneration == version, !Task.isCancelled {
                await catalog.ingest(fetched.liked + fetched.recent)
                guard catalogGeneration == version, !Task.isCancelled else { return makeContext(library: ([], [])) }
                cachedLibrary = (expectedProvider, Date(), fetched.recent, fetched.liked)
            }
            library = fetched
        } else {
            // A transient failure must not look like an empty library for five minutes.
            library = ([], [])
        }

        var context = makeContext(library: library)
        context.taste.localModel = await memory.fittedModel()
        return context
    }

    private func makeContext(library: (recent: [Track], liked: [Track])) -> DJContext {
        let taste = memory.snapshot(recentFromProvider: library.recent, likedFromProvider: library.liked)
        let multimodal = multimodalContext.currentSnapshot()
        var context = DJContext(
            currentTrack: currentTrack,
            recentQueueHistory: Array(recentHistory.prefix(12)),
            taste: taste,
            currentVibe: vibe,
            activeDirection: activeDirection,
            timeOfDayLabel: multimodal.timeOfDayLabel,
            multimodal: multimodal,
            lastTrackWasInstrumental: currentLyrics?.isInstrumental
        )
        context.provider = activeProviderKind
        context.conversation = history
        context.direction = direction
        if limits.active {
            if limits.familiarity != nil {
                let liked = likedSongs
                context.taste.likedTracks += liked
                limits.remember(library.recent + library.liked + liked)
                limits.remember(taste)
            }
            if context.direction == nil { context.direction = Direction() }
            context.direction?.limits = limits
        }
        context.direction?.rejected = styleCorrections
        context.knowledge = knowledge
        if wantedEnd != nil || stopsAt != nil || wantedSize != nil || isFilling { context.songCount = 20 }
        return context
    }

    private func makeTools() -> DJTools {
        let providerRef = activeProvider
        let version = catalogGeneration
        let index: @MainActor @Sendable ([Track]) async throws -> [Track] = { [weak self] tracks in
            try Task.checkCancellation()
            guard let self, self.catalogGeneration == version else { throw CancellationError() }
            if !self.memory.isPrivate { await self.catalog.ingest(tracks) }
            guard self.catalogGeneration == version else { throw CancellationError() }
            return tracks
        }
        return DJTools(
            searchCatalog: { query, limit in
                try await index(providerRef.searchTracks(query: query, limit: limit))
            },
            fetchRelated: { track, limit in
                try await index(providerRef.fetchRelated(to: track, limit: limit))
            },
            fetchNewReleases: { limit in
                try await index(providerRef.fetchNewReleases(limit: limit))
            },
            searchPlaylists: { query, limit in
                try await index(providerRef.searchPlaylists(query, limit: limit))
            },
            saveTasteNote: { [weak self] note, isBan in
                // Only explicit listener commands above can create a permanent ban.
                await MainActor.run {
                    guard let self, !isBan, !Task.isCancelled, self.catalogGeneration == version else { return }
                    self.noted = self.memory.addPreference(note).map { ($0, Date()) }
                }
            },
            forget: { [weak self] words in
                // Only what they said and whom they blocked. Likes and plays take their own word for it.
                await MainActor.run {
                    guard let self, !Task.isCancelled, self.catalogGeneration == version else { return 0 }
                    var gone = self.memory.forget(about: words)
                    let count = gone.notes.count + gone.away.count
                    if let before = self.forgotten?.gone { gone.add(before) }
                    if count > 0 { self.forgotten = (gone, Date()) }
                    return count
                }
            },
            find: { [weak self] tool in
                guard !Task.isCancelled else { return [] }
                return await self?.find(tool) ?? []
            }
        )
    }

    private func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard isSceneActive, UIApplication.shared.applicationState == .active else { return }
        let generator = haptics[style.rawValue] ?? UIImpactFeedbackGenerator(style: style)
        haptics[style.rawValue] = generator
        generator.impactOccurred()
        generator.prepare()
    }
}
