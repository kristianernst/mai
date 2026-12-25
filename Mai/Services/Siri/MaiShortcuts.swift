import AppIntents
import Foundation

/// What Siri, Shortcuts and the Action button can ask Mai to do. None of this
/// needs the paid SiriKit capability.
@MainActor
struct SiriSession {
    let mai: MaiOrchestrator

    enum Failure: Error, CustomLocalizedStringResourceConvertible {
        case offline, nothingPlaying, answer(String)
        var localizedStringResource: LocalizedStringResource {
            switch self {
            case .offline: "Juju can’t reach your music right now."
            case .nothingPlaying: "Nothing is playing in Juju."
            case .answer(let text): "\(text)"
            }
        }
    }

    /// Siri expects the music to have started by the time an intent returns.
    func run(_ action: MaiOrchestrator.Action) async throws {
        mai.send(action)
        await mai.waitForAnswer()
        if mai.bridgeRecovery != nil { throw Failure.offline }
        if let problem = mai.lastError { throw Failure.answer(problem) }
    }

    func playMix() async throws {
        switch mai.state {
        case .idle, .paused: try await run(.togglePlayPause)
        case .playing, .listening, .thinking, .speaking: break
        }
    }

    func playSimilar() async throws {
        guard mai.currentTrack != nil else { throw Failure.nothingPlaying }
        try await run(.shortcut(.playSimilar, ""))
    }

    func setLoved(_ loved: Bool) throws -> Track {
        guard let song = mai.currentTrack else { throw Failure.nothingPlaying }
        mai.send(loved ? .loveCurrentTrack : .unloveCurrentTrack)
        return song
    }
}

struct PlayMixIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play My Mix"
    static let description = IntentDescription("Starts a mix picked for you, or carries on where you left off.")
    @Dependency private var mai: MaiOrchestrator

    @MainActor
    func perform() async throws -> some IntentResult {
        try await SiriSession(mai: mai).playMix()
        return .result()
    }
}

enum SiriMood: String, AppEnum {
    case mellow, focus, energy
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Mood"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .mellow: DisplayRepresentation(title: "Mellow", synonyms: ["chill", "calm", "relaxing", "slow"]),
        .focus: DisplayRepresentation(title: "Focus", synonyms: ["work", "study", "concentration"]),
        .energy: DisplayRepresentation(title: "Energy", synonyms: ["upbeat", "energetic", "workout", "party"])
    ]
    var request: String {
        switch self {
        case .mellow: StartMixView.Mood.mellow.request
        case .focus: StartMixView.Mood.focus.request
        case .energy: StartMixView.Mood.energy.request
        }
    }
}

struct PlayMoodIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play a Mood"
    static let description = IntentDescription("Plays music for a mood.")
    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$mood) music") }
    @Parameter(title: "Mood") var mood: SiriMood
    @Dependency private var mai: MaiOrchestrator

    init() {}
    init(mood: SiriMood) { self.mood = mood }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await SiriSession(mai: mai).run(.shortcut(.play, mood.request))
        return .result()
    }
}

struct AskMaiIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Ask Juju"
    static let description = IntentDescription("Ask for a song, an artist or a feeling in your own words.")
    static var parameterSummary: some ParameterSummary { Summary("Ask Juju for \(\.$request)") }
    @Parameter(title: "Request", requestValueDialog: "What do you feel like hearing?") var request: String
    @Dependency private var mai: MaiOrchestrator

    @MainActor
    func perform() async throws -> some IntentResult {
        try await SiriSession(mai: mai).run(.submitSteering(request))
        return .result()
    }
}

struct LoveSongIntent: AppIntent {
    static let title: LocalizedStringResource = "Like This Song"
    static let description = IntentDescription("Adds the song that’s playing to your liked songs.")
    @Dependency private var mai: MaiOrchestrator

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let song = try SiriSession(mai: mai).setLoved(true)
        return .result(dialog: "Added \(song.playerTitle) to your liked songs.")
    }
}

struct MoreLikeThisIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "More Like This"
    static let description = IntentDescription("Fills the queue with songs like the one that’s playing.")
    @Dependency private var mai: MaiOrchestrator

    @MainActor
    func perform() async throws -> some IntentResult {
        try await SiriSession(mai: mai).playSimilar()
        return .result()
    }
}

/// A good fit for the Action button: one press and Mai is listening.
struct TalkToMaiIntent: AppIntent {
    static let title: LocalizedStringResource = "Talk to Juju"
    static let description = IntentDescription("Opens Juju, ready to listen.")
    static let supportedModes: IntentModes = .foreground
    @Dependency private var mai: MaiOrchestrator

    @MainActor
    func perform() async throws -> some IntentResult {
        // iOS refuses the microphone until the app is really in front.
        for _ in 0..<20 where !mai.isReadyToListen { try await Task.sleep(for: .milliseconds(50)) }
        mai.send(.beginVoiceSteer(held: false))
        return .result()
    }
}

struct MaiShortcuts: AppShortcutsProvider {
    static let shortcutTileColor: ShortcutTileColor = .navy

    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TalkToMaiIntent(), phrases: [
            "Talk to \(.applicationName)", "Speak to \(.applicationName)", "Open \(.applicationName) and listen"
        ], shortTitle: "Talk to Juju", systemImageName: "waveform")
        AppShortcut(intent: PlayMixIntent(), phrases: [
            "Play my mix in \(.applicationName)", "Play my \(.applicationName) mix", "Play music in \(.applicationName)",
            "Start \(.applicationName)"
        ], shortTitle: "Play My Mix", systemImageName: "play.fill")
        AppShortcut(intent: AskMaiIntent(), phrases: [
            "Ask \(.applicationName) for a song", "Ask \(.applicationName) for music", "Ask \(.applicationName)"
        ], shortTitle: "Ask Juju", systemImageName: "text.bubble")
        AppShortcut(intent: PlayMoodIntent(), phrases: [
            "Play \(\.$mood) music in \(.applicationName)", "Play something \(\.$mood) in \(.applicationName)"
        ], shortTitle: "Play a Mood", systemImageName: "sparkles")
        AppShortcut(intent: LoveSongIntent(), phrases: [
            "Like this song in \(.applicationName)", "Love this song in \(.applicationName)",
            "Heart this in \(.applicationName)"
        ], shortTitle: "Like This Song", systemImageName: "heart.fill")
        AppShortcut(intent: MoreLikeThisIntent(), phrases: [
            "More like this in \(.applicationName)", "Play more like this in \(.applicationName)"
        ], shortTitle: "More Like This", systemImageName: "wand.and.stars")
    }
}
