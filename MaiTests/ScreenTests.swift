import struct MusicKit.MusicAuthorization
import SwiftUI
import XCTest
@testable import Mai

/// `./verify screens`: the real screens as pictures, in the states that matter, for somebody to look at.
@MainActor
final class ScreenTests: XCTestCase {
    private struct Silence: VoiceOutputEngine {
        var seconds = 0.0
        func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws { try await Task.sleep(for: .seconds(seconds)) }
        func stopSpeaking() async {}
    }
    private struct NoLyrics: LyricsProviding { func lyrics(for track: Track) async -> TrackLyrics { TrackLyrics(syncedLines: [], plainLines: [], isInstrumental: false) } }

    private func account(_ answer: MusicAuthorization.Status = .authorized, canPlay: Bool = true, canSubscribe: Bool = true) -> AppleMusicAccount {
        AppleMusicAccount(gate: .init(permission: { answer }, ask: { answer }, subscription: { (canPlay, canSubscribe) }), defaults: UserDefaults(suiteName: "mai.screens.\(UUID().uuidString)")!)
    }

    private func makeApp(_ account: AppleMusicAccount, talksFor seconds: Double = 0) -> MaiOrchestrator {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.screens.\(UUID().uuidString)")!, useKeychain: false), music = MadeUpMusic()
        settings.musicProvider = .appleMusic
        settings.talksBetweenSongs = false
        var accounts: [MusicProviderKind: any MusicAccount] = [.appleMusic: account]
        if MusicProviderKind.isPersonalBuild {
            let spotify = SpotifyAuthManager(session: MockURLProtocol.makeSession(), secrets: InMemorySecretStore())
            let bridge = YouTubeMusicProvider(baseURLProvider: { "" }, tokenProvider: { "" }, audioDirector: AudioDirector(), session: MockURLProtocol.makeSession())
            accounts[.spotify] = SpotifyAccount(auth: spotify, api: SpotifyMusicProvider(auth: spotify, clientIDProvider: { "" }), settings: settings)
            accounts[.youtubeMusic] = BridgeAccount(api: bridge, settings: settings)
        }
        let sources = MusicSources(Dictionary(uniqueKeysWithValues: MusicProviderKind.choices.map { ($0, music) }), accounts: accounts)
        return MaiOrchestrator(settings: settings, memory: TasteMemoryStore(inMemory: true), audioDirector: AudioDirector(), lyricsService: NoLyrics(), sources: sources,
                               forceAgentOverride: LocalHeuristicAgent(), systemVoice: Silence(seconds: seconds), cloudVoice: Silence(seconds: seconds))
    }

    /// One picture, or several of the same screen, each this many seconds after the one before.
    private func picture(_ name: String, _ view: some View, size: CGSize? = nil, dark: Bool = false, after seconds: [Double] = [1.6]) async throws {
        guard let folder = ProcessInfo.processInfo.environment["SCREENS"] else { throw XCTSkip("./verify screens") }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        if let size { window.frame.size = size }
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        // A look that another test chose on this simulator doesn't belong in here.
        let looks = try XCTUnwrap(UserDefaults(suiteName: "mai.screens.\(UUID().uuidString)"))
        // A window made by hand counts as one in the background, where nothing moves.
        window.rootViewController = UIHostingController(rootView: view.defaultAppStorage(looks).environment(\.scenePhase, .active))
        window.windowLevel = .alert
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        for (index, pause) in seconds.enumerated() {
            try await Task.sleep(for: .seconds(pause))
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
            try XCTUnwrap(image.pngData()).write(to: URL(filePath: folder).appending(path: name + (seconds.count > 1 ? " \(index + 1)" : "") + ".png"))
        }
    }

    private func playing(_ account: AppleMusicAccount) async -> MaiOrchestrator {
        let app = makeApp(account)
        _ = await account.connect()
        app.send(.scenePhaseChanged(.active))
        app.send(.submitSteering("play party music"))
        await app.waitForCurrentAction()
        return app
    }

    func testStage() async throws {
        try await picture("1 first start", MainStageView(orchestrator: makeApp(account(.notDetermined))))
        let app = makeApp(account(.denied))
        let song = Track(id: "blue", uri: "applemusic:song:blue", title: "Where the Blue River Meets the Sea", artist: "The Blue Maps", album: nil, durationSeconds: nil, provider: .appleMusic)
        app.send(.play(song, next: false))
        await app.waitForCurrentAction()
        try await picture("2 not allowed", MainStageView(orchestrator: app))
        let subscribed = makeApp(account(canPlay: false))
        subscribed.send(.togglePlayPause)
        await subscribed.waitForCurrentAction()
        try await picture("2 subscription", MainStageView(orchestrator: subscribed), dark: true)
        let playing = await playing(account())
        try await picture("3 playing", MainStageView(orchestrator: playing))
        try await picture("4 the words are elsewhere", LyricsStageView(orchestrator: playing).padding(24), dark: true, after: [0.6])
    }

    /// Whoever needs help sees the number to call, whatever the size of the words and the phone.
    /// A few songs, a long list, and a small screen where somebody needs large letters.
    func testUpNext() async throws {
        let app = await playing(account())
        try await picture("4 up next, open", MainStageView(orchestrator: app), size: CGSize(width: 867, height: 635))
        try await picture("4 up next", UpNextView(orchestrator: app) {}.padding(24), dark: true, after: [0.6])
        app.trustsQueueAgent = true
        app.queueAgent = { _, _, hands in _ = try await hands(.add("same", howMuch: "30 songs", .end)) }
        await app.finish(.submitSteering("add 30 more songs"))
        await app.waitForOrders()
        XCTAssertGreaterThan(app.upcomingQueue.count, 10)
        for (name, type) in [("", DynamicTypeSize.large), (", large text", .accessibility2)] {
            try await picture("4 up next, a long list\(name)", UpNextView(orchestrator: app) {}.padding(24).dynamicTypeSize(type), after: [0.6])
        }
    }

    func testSomebodyInTrouble() async throws {
        for (name, size) in [("closed", CGSize(width: 466, height: 678)), ("open", CGSize(width: 867, height: 635)), ("upright", CGSize(width: 635, height: 867)),
                             ("narrow", CGSize(width: 382, height: 644)), ("low", CGSize(width: 867, height: 420))] {
            for (text, type) in [("", DynamicTypeSize.large), (", large text", .accessibility3)] {
                let app = makeApp(account(), talksFor: 8)
                app.send(.scenePhaseChanged(.active))
                app.send(.submitSteering("I don’t want to live anymore"))
                try await picture("12 in trouble, \(name)\(text)", MainStageView(orchestrator: app).dynamicTypeSize(type), size: size, after: [2.2])
                app.send(.dismissCare)
                await app.waitForCurrentAction()
            }
        }
    }

    /// What somebody reads before they connect ChatGPT, and what they see afterwards.
    func testChatGPT() async throws {
        for (index, (state, name)) in [("off", "before signing in"), ("on", "signed in"), ("plan", "without permission")].enumerated() {
            let defaults = try XCTUnwrap(UserDefaults(suiteName: "mai.screens.\(UUID().uuidString)"))
            defaults.set(state, forKey: "MAI_CHATGPT_STUB")
            let card = ChatGPTCard(account: ChatGPTAccount(secrets: InMemorySecretStore(), defaults: defaults))
            try await picture("13 ChatGPT, \(name)", card.padding(16), size: CGSize(width: 402, height: 420), dark: index == 1, after: [0.6])
        }
        try await picture("13 ChatGPT, asked whether it may know more", ChatGPTWelcome { _ in }, size: CGSize(width: 402, height: 560), after: [0.6])
    }

    /// The simulator has no camera, so two stick figures dance in front of it.
    func testDance() async throws {
        let defaults = UserDefaults.standard, before = ["MAI_DANCE", DanceSession.introduced].map { ($0, defaults.object(forKey: $0)) }
        defaults.set("two", forKey: "MAI_DANCE")
        defaults.set(true, forKey: DanceSession.introduced)
        defer { for (key, value) in before { defaults.set(value, forKey: key) } }
        try await picture("11 dancing", DanceView(orchestrator: playing(account())), after: [3, 5, 4, 4, 4])
    }

    func testSources() async throws {
        let ready = account()
        _ = await ready.connect()
        for (index, one) in [("not asked", account()), ("refused", account(.denied)), ("no subscription", account(canPlay: false)), ("connected", ready)].enumerated() {
            let app = makeApp(one.1)
            if one.0 != "not asked" { _ = await one.1.connect() }
            try await picture("\(index + 5) Apple Music, \(one.0)", ProfileView(orchestrator: app, at: .music(.appleMusic)), dark: index % 2 == 1, after: [0.9])
        }
        try await picture("9 sources", ProfileView(orchestrator: makeApp(ready), at: .music()), after: [0.9])
        if MusicProviderKind.isPersonalBuild {
            try await picture("9 YouTube Music without a Mac", ProfileView(orchestrator: makeApp(ready), at: .music(.youtubeMusic)), after: [0.9])
        }
        try await picture("9 music before permission", ProfileView(orchestrator: makeApp(account(.notDetermined)), at: .music()), after: [0.9])
        let unavailable = account(canPlay: false)
        _ = await unavailable.connect()
        try await picture("9 music needs subscription", ProfileView(orchestrator: makeApp(unavailable), at: .music()), dark: true, after: [0.9])
        try await picture("10 privacy", ProfileView(orchestrator: makeApp(ready), at: .privacy), after: [0.9])
        try await picture("10 privacy, all of it", ProfileView(orchestrator: makeApp(ready), at: .privacy), size: CGSize(width: 420, height: 2700), after: [0.9])
        let told = makeApp(ready)
        for name in ["Coldplay", "jazz", "R&B"] { told.memory.addPreference(name, isBan: true) }
        try await picture("10 blocked music", NavigationStack { LearnedTasteView(orchestrator: told) }, after: [0.9])
    }
}
