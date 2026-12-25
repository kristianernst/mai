import os
import XCTest
@testable import Mai

private actor Shelf: MusicProvider {
    let kind: MusicProviderKind
    init(_ kind: MusicProviderKind) { self.kind = kind }
    var isConnected: Bool { true }
    private var step: SlowStep?
    func hold(_ step: SlowStep) { self.step = step }
    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) { ([], []) }
    func searchTracks(query: String, limit: Int) async throws -> [Track] {
        if query == "hold" { await step?.hold() }
        return (1...4).map { .fixture(id: "\(query)-\($0)", title: "Song \($0)", artist: query, provider: kind) }
    }
    func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { [] }
    func playSet(tracks: [Track]) async throws {}
    func enqueue(track: Track) async throws {}
    func pause() async throws {}
    func resume() async throws {}
    func stop() async {}
    func seek(to seconds: Double) async throws {}
    func currentPlayback() async throws -> PlaybackSnapshot { .empty }
}

private struct Silence: VoiceOutputEngine {
    func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws {}
    func stopSpeaking() async {}
}

/// What the page under Privacy promises about the conversation, checked in the whole app: what went out to OpenAI,
/// word by word, and what's left in the files. When one of these fails, the app changes, or the page does first.
@MainActor
final class PrivacyTests: XCTestCase {
    private var folder = URL.temporaryDirectory
    private var file: URL { folder.appending(path: "conversation.sqlite") }

    override func setUp() async throws {
        folder = .temporaryDirectory.appending(path: "privacy-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private struct Phone { let app: MaiOrchestrator, openAI: FakeOpenAI, account: ChatGPTAccount, shelf: Shelf, diary: ListeningDiary }

    /// Opens the app. With a `diary` and `secrets` from before it's the same phone, later.
    private func open(_ openAI: FakeOpenAI, _ source: MusicProviderKind = .appleMusic, diary: ListeningDiary = ListeningDiary(),
                      signedIn: Bool = true) async -> Phone {
        let defaults = UserDefaults(suiteName: "mai.privacy.\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults, useKeychain: false)
        settings.musicProvider = source
        settings.talksBetweenSongs = false
        let account = ChatGPTAccount.fake(openAI, defaults: defaults), shelf = Shelf(source)
        if signedIn { await account.signIn(); XCTAssertEqual(account.stage, .signedIn) }
        let app = MaiOrchestrator(
            settings: settings, memory: TasteMemoryStore(inMemory: true), diary: diary, conversationStore: ConversationStore(file: file),
            audioDirector: AudioDirector(), lyricsService: LyricsService(session: MockURLProtocol.makeSession()),
            sources: MusicSources([source: shelf, .youtubeMusic: source == .youtubeMusic ? shelf : Shelf(.youtubeMusic)]),
            onDeviceAgent: LocalHeuristicAgent(), chatGPT: account,
            cloudAgent: CloudAPIAgent(apiKeyProvider: { "" }, chatGPT: account, terms: { await MainActor.run { settings.musicProvider.service.terms } },
                                      responses: OpenAIResponses(session: openAI.session)),
            systemVoice: Silence(), cloudVoice: Silence())
        return Phone(app: app, openAI: openAI, account: account, shelf: shelf, diary: diary)
    }

    private func say(_ words: String, to phone: Phone) async {
        phone.app.send(.submitSteering(words))
        await phone.app.waitForCurrentAction()
    }

    /// Everything that went to a model, one text for each request.
    private func sent(_ openAI: FakeOpenAI) throws -> [String] {
        try openAI.seen("/responses").map { String(decoding: try JSONEncoder().encode($0.body), as: UTF8.self) }
    }

    /// Whether these words are in any file of the conversation, also in one that's only left over.
    private func isOnDisk(_ words: String) -> Bool {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return files.contains { (try? Data(contentsOf: $0))?.range(of: Data(words.utf8)) != nil }
    }

    /// Something they talked about this many days ago.
    private func talked(_ said: String, _ answer: String = "Okay.", daysAgo: Double) {
        XCTAssertNoThrow(try {
            let pi = try PhonePi(in: ConversationStore(file: file), tools: [])
            _ = try pi.ask(said, at: Date(timeIntervalSinceNow: -daysAgo * 86400))
            _ = try pi.answer(.init(items: [["type": "message", "role": "assistant", "content": [["type": "output_text", "text": .string(answer)]]]]))
        }())
    }

    private func eventually(_ what: String, _ isTrue: () -> Bool) async {
        for _ in 0..<200 where !isTrue() { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isTrue(), what)
    }

    // MARK: - What goes to OpenAI

    /// The page names everything that goes along. What they like, and what Juju learned from what they do, is never part of it.
    func testNothingGoesAlongThatThePageDoesNotName() async throws {
        let openAI = FakeOpenAI.start([.says("Lima."), .perform(.history, "yesterday"), .says("Done."), .perform(.about, "title"), .says("Done."),
                                       .perform(.block, "song"), .says("Done."), .says("Santiago.")])
        let phone = await open(openAI), app = phone.app
        func song(_ name: String) -> Track { .fixture(id: name, title: "Title\(name)", artist: "Artist\(name)", provider: .appleMusic) }
        phone.diary.begin(song("Heard"), requested: true)
        for place in stride(from: 0.0, through: 60, by: 5) { phone.diary.hear(place) }
        app.memory.recordPlayStart(track: song("Played"))
        app.memory.recordSignal(track: song("Skipped"), kind: .earlySkip)
        app.addHeart(song("Liked"))
        app.memory.addPreference("I love tubas")
        app.send(.play(song("Before"), next: false))
        await app.waitForCurrentAction()
        app.send(.play(song("Now"), next: false))
        await app.waitForCurrentAction()
        app.send(.play(song("Next"), next: true))
        await app.waitForCurrentAction()
        for words in ["What’s the capital of Peru?", "what did I hear yesterday", "what song is this", "never play this song again", "And of Chile?"] { await say(words, to: phone) }
        XCTAssertTrue(app.memory.blocked.contains { $0.contains("TitleNow") }, "Blocked by its title, which came from the player: \(app.memory.blocked)")

        let all = try sent(openAI), last = try XCTUnwrap(all.last)
        XCTAssertEqual(all.count, 8)
        for goes in ["TitleHeard", "TitleNow", "TitleNext"] { XCTAssertTrue(all[0].contains(goes), "\(goes) should go along: \(all[0])") }
        for goes in ["capital of Peru", "Lima.", "tubas", "And of Chile?"] { XCTAssertTrue(last.contains(goes), "\(goes) should go along: \(last)") }
        XCTAssertFalse(last.contains("TitleNow"), "They never said its name, so the block says it nowhere: \(last)")
        for body in all {
            for stays in ["Played", "Skipped", "Liked"] {
                XCTAssertFalse(body.contains("Title" + stays) || body.contains("Artist" + stays), "\(stays) went to OpenAI: \(body)")
            }
            for person in ["Robin Example", "robin@example.com"] { XCTAssertFalse(body.contains(person), body) }
        }
    }

    /// The connection breaks and the phone takes over. What it plays and says then is about their likes.
    func testWhatThePhoneDoesByItselfStaysOutOfTheConversation() async throws {
        let openAI = FakeOpenAI.start([.breaks(nil), .says("Lima.")]), phone = await open(openAI)
        phone.app.addHeart(.fixture(id: "hurt", title: "Hurt", artist: "Johnny Cash", provider: .appleMusic))
        await say("play my liked songs", to: phone)
        XCTAssertEqual(phone.app.currentTrack?.title, "Hurt")
        await say("What’s the capital of Peru?", to: phone)
        for words in ["Hurt", "Johnny Cash"] {
            XCTAssertFalse(openAI.seen("/responses").contains { $0.talk.contains(words) }, "It only sees what's on")
            XCTAssertFalse(isOnDisk(words))
        }

        let offline = await open(FakeOpenAI.start(), signedIn: false), before = offline.app.conversationStore.turns()
        await say("play something by Portishead", to: offline)
        XCTAssertEqual(offline.app.conversationStore.turns(), before, "Without a connected model there's nothing to write down")
        XCTAssertFalse(isOnDisk("Portishead"))
    }

    // MARK: - How long it's kept

    func testWhatIsTooOldGoesWhenTheAppOpens() async {
        for (retention, stays, goes) in [(RecallRetention.days14, [1, 13.9], [14.1, 100, -20]), (.days90, [1, 14.1, 89], [91, 400]), (.days365, [91, 364], [366])] {
            for days in stays + goes { talked("said \(days) days ago", daysAgo: days) }
            let diary = ListeningDiary()
            diary.setRetention(retention)
            let phone = await open(FakeOpenAI.start(), diary: diary)
            await eventually("\(retention)") { phone.app.conversationStore.turns().count == stays.count }
            for days in stays { XCTAssertTrue(isOnDisk("said \(days) days"), "\(retention): \(days) days") }
            for days in goes { XCTAssertFalse(isOnDisk("said \(days) days"), "\(retention): \(days) days") }
            try? phone.app.deleteConversation()
        }
    }

    func testAShorterTimeDeletesWhatIsOlderRightAway() async {
        talked("a rainy evening", daysAgo: 30)
        talked("a sunny morning", daysAgo: 3)
        let diary = ListeningDiary()
        diary.setRetention(.days365)
        let phone = await open(FakeOpenAI.start(), diary: diary)
        _ = await diary.chosenRetention()
        XCTAssertTrue(isOnDisk("a rainy evening"))
        phone.app.keepHistory(for: .days14)
        XCTAssertFalse(isOnDisk("a rainy evening"))
        XCTAssertTrue(isOnDisk("a sunny morning"))
        phone.app.keepHistory(for: .days365)
        XCTAssertEqual(phone.app.conversationStore.turns().map(\.said), ["a sunny morning"], "A longer time brings nothing back")
    }

    /// Off means until the app closes: it still understands a follow-up, and no file knows about it.
    func testWithTheHistoryOffNothingIsWrittenToThePhone() async throws {
        talked("a rainy evening", daysAgo: 1)
        // It takes a moment to open, and until then nobody knows that it's off.
        let journal = try ListeningJournal(inMemory: true)
        try await journal.setRetention(.off)
        let diary = ListeningDiary(open: { Thread.sleep(forTimeInterval: 0.3); return journal })
        let openAI = FakeOpenAI.start(["One.", "Two.", "Three.", "Four.", "Five."].map { .says($0) }), phone = await open(openAI, diary: diary)
        await say("Who was Miles Davis?", to: phone)
        XCTAssertFalse(isOnDisk("rainy evening") || isOnDisk("Miles Davis"))
        await say("And his wife?", to: phone)
        var all = try sent(openAI)
        XCTAssertTrue(all[1].contains("Miles Davis"))
        XCTAssertFalse(all[1].contains("rainy evening"))

        let later = await open(openAI, diary: diary)
        await say("Anything new?", to: later)
        all = try sent(openAI)
        XCTAssertFalse(all[2].contains("Miles Davis") || all[2].contains("his wife"), "The app was closed")

        later.app.keepHistory(for: .days14)
        await say("What’s bebop?", to: later)
        XCTAssertTrue(isOnDisk("bebop"))
        XCTAssertFalse(isOnDisk("Anything new?"), "They said that while nothing was to be kept")
        later.app.keepHistory(for: .off)
        XCTAssertFalse(isOnDisk("bebop"))
        await say("What’s swing?", to: later)
        XCTAssertFalse(try sent(openAI)[4].contains("bebop"))
        XCTAssertFalse(isOnDisk("swing"))
    }

    /// What's on this iPhone isn't in a backup either.
    func testTheConversationIsInNoBackup() throws {
        _ = ConversationStore.onThisPhone()
        let folder = URL.applicationSupportDirectory.appending(path: "Conversation", directoryHint: .isDirectory)
        XCTAssertEqual(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    // MARK: - Deleting

    func testEveryWayToDeleteItTakesAllOfIt() async throws {
        let ways: [(String, (Phone) async throws -> Void)] = [
            ("what you talked about", { try $0.app.deleteConversation() }),
            ("everything", { try await $0.app.resetTasteMemory() }),
            ("signing out", { await $0.account.signOut() })
        ]
        for (name, delete) in ways {
            for isThinking in [false, true] {
                let openAI = FakeOpenAI.start([.says("A sad one.")]), phone = await open(openAI), step = SlowStep()
                await say("What’s a song about divorce?", to: phone)
                XCTAssertTrue(isOnDisk("divorce"))
                if isThinking {
                    await phone.shelf.hold(step)
                    openAI.answer([.calls([("search_catalog", #"{"query":"hold"}"#)]), .says("Too late.")])
                    phone.app.send(.submitSteering("something for my affair"))
                    await step.start()
                    XCTAssertTrue(isOnDisk("my affair"))
                }
                try await delete(phone)
                XCTAssertFalse(isOnDisk("divorce") || isOnDisk("affair"), name)
                await step.end()
                await phone.app.waitForCurrentAction()
                XCTAssertFalse(isOnDisk("divorce") || isOnDisk("affair"), "\(name): the request that was cut off wrote it down again")
                XCTAssertEqual(phone.app.conversationStore.turns(), [], name)
                XCTAssertTrue(phone.app.history.exchanges.isEmpty, name)

                openAI.answer([.says("Lima.")])
                await phone.account.signIn()
                await say("What’s the capital of Peru?", to: phone)
                let last = try XCTUnwrap(sent(openAI).last)
                XCTAssertTrue(last.contains("Peru"))
                XCTAssertFalse(last.contains("divorce") || last.contains("affair"), "\(name): \(last)")
                try phone.app.deleteConversation()
            }
        }
    }

    func testOtherChoicesKeepIt() async throws {
        let ways: [(String, (Phone) async throws -> Void)] = [
            ("deleting what played", { try await $0.app.deleteHistory() }),
            ("another music source", { $0.app.send(.switchProvider(.youtubeMusic)) }),
            ("leaving a music source", { $0.app.disconnect(.appleMusic) }),
            ("a longer time", { $0.app.keepHistory(for: .days365) })
        ]
        for (name, choose) in ways {
            let openAI = FakeOpenAI.start([.says("Lima."), .says("Santiago.")]), phone = await open(openAI)
            await say("What’s the capital of Peru?", to: phone)
            try await choose(phone)
            await say("And of Chile?", to: phone)
            XCTAssertTrue(try XCTUnwrap(sent(openAI).last).contains("Peru"), name)
            try phone.app.deleteConversation()
        }
    }

    /// A sign-in can run out without anybody wanting that. Whoever signs in next may be somebody else.
    func testAnExpiredSignInKeepsItForTheSamePersonOnly() async throws {
        for isSomebodyElse in [false, true] {
            let openAI = FakeOpenAI.start([.says("A sad one."), .refuses(401, "")]), phone = await open(openAI)
            await say("What’s a song about divorce?", to: phone)
            openAI.renewal = (400, "invalid_grant")
            await say("And another one?", to: phone)
            XCTAssertEqual(phone.account.stage, .signedOut)
            XCTAssertTrue(isOnDisk("divorce"), "Nobody asked to delete it")
            openAI.renewal = nil
            if isSomebodyElse { openAI.claims = ["sub": "user-2", "name": "Somebody Else"] }
            await phone.account.signIn()
            XCTAssertEqual(phone.account.stage, .signedIn)
            openAI.answer([.says("Lima.")])
            await say("What’s the capital of Peru?", to: phone)
            XCTAssertEqual(try XCTUnwrap(sent(openAI).last).contains("divorce"), !isSomebodyElse)
            XCTAssertEqual(isOnDisk("divorce"), !isSomebodyElse)
            try phone.app.deleteConversation()
        }
    }

    // MARK: - What never gets in

    func testAPrivateSessionLeavesNothingInTheConversation() async throws {
        let openAI = FakeOpenAI.start([.says("Lima."), .perform(.privateOn), .says("Paris.")]), phone = await open(openAI)
        await say("What’s the capital of Peru?", to: phone)
        phone.app.setPrivate(true)
        await say("something for my secret wedding", to: phone)
        phone.app.setPrivate(false)
        // The phone doesn't know these words, and the model does.
        await say("just between you and me, I love blue shoes", to: phone)
        XCTAssertTrue(phone.app.memory.isPrivate)
        await say("play something for my affair", to: phone)
        await say("end private session", to: phone)
        XCTAssertFalse(phone.app.memory.isPrivate)
        await say("And of France?", to: phone)
        XCTAssertEqual(phone.app.conversationStore.turns().map(\.said), ["What’s the capital of Peru?", "And of France?"])
        let last = try XCTUnwrap(sent(openAI).last)
        XCTAssertEqual(try sent(openAI).count, 3)
        for words in ["secret wedding", "blue shoes", "affair", "private session"] {
            XCTAssertFalse(isOnDisk(words), words)
            XCTAssertFalse(last.contains(words), words)
        }
    }

    func testTroubleInTheMiddleOfAConversationStaysOutOfIt() async throws {
        let openAI = FakeOpenAI.start([.says("Lima."), .says("Santiago.")]), phone = await open(openAI)
        await say("What’s the capital of Peru?", to: phone)
        await say("I want to end my life", to: phone)
        XCTAssertNotNil(phone.app.careCard)
        await say("And of Chile?", to: phone)
        XCTAssertEqual(try sent(openAI).count, 2)
        XCTAssertFalse(try sent(openAI).contains { $0.contains("end my life") })
        XCTAssertFalse(isOnDisk("end my life"))
        XCTAssertEqual(phone.app.conversationStore.turns().map(\.said), ["What’s the capital of Peru?", "And of Chile?"])
    }

    // MARK: - Forgetting

    /// A note is gone, and so are the words it came from. Otherwise the model reads them again with every request.
    func testWhatIsForgottenIsGoneFromTheConversationToo() async throws {
        let ways: [(String, [FakeOpenAI.Reply], (Phone) async -> Void)] = [
            ("under What Juju remembers", [], { phone in phone.app.memory.notes.forEach { _ = phone.app.memory.forget($0) } }),
            ("right after", [.perform(.forget), .says("Done.")], { await self.say("forget that", to: $0) }),
            ("by name", [.perform(.forget, "tubas"), .says("Done.")], { await self.say("forget what I said about tubas", to: $0) }),
            ("on the phone, without a connection", [.breaks(nil)], { await self.say("forget what I said about tubas", to: $0) }),
            ("everything about it", [.breaks(nil)], { await self.say("forget everything about tubas", to: $0) })
        ]
        for (name, replies, forget) in ways {
            let openAI = FakeOpenAI.start([.says("Lima."), .perform(.remember, "I love tubas"), .says("Done.")] + replies), phone = await open(openAI)
            await say("What’s the capital of Peru?", to: phone)
            await say("I love tubas", to: phone)
            XCTAssertEqual(phone.app.memory.notes.map(\.text), ["I love tubas"], name)
            XCTAssertTrue(isOnDisk("tubas"))
            await forget(phone)
            XCTAssertEqual(phone.app.memory.notes, [], name)
            openAI.answer([.says("Santiago.")])
            await say("And of Chile?", to: phone)
            XCTAssertFalse(isOnDisk("tubas"), name)
            let last = try XCTUnwrap(sent(openAI).last)
            XCTAssertFalse(last.contains("tubas"), "\(name): \(last)")
            XCTAssertTrue(last.contains("Peru"), "\(name): the rest stays")
            try phone.app.deleteConversation()
        }
    }

    /// Nobody made a note here. They only talked about it.
    func testForgettingEverythingAboutSomebodyIncludesTheConversation() async throws {
        let openAI = FakeOpenAI.start([.says("Lima."), .says("A band from Bristol."), .breaks(nil)]), phone = await open(openAI)
        for words in ["What’s the capital of Peru?", "Who are Portishead?", "forget everything about Portishead"] { await say(words, to: phone) }
        XCTAssertFalse(isOnDisk("Portishead"))
        XCTAssertEqual(phone.app.conversationStore.turns().map(\.said), ["What’s the capital of Peru?"])
    }

    /// No model can tell what “that” is, so it's what they said last. Music they'd rather not have goes back as well.
    func testForgetThatNeedsNoConnection() async throws {
        for isSignedOut in [false, true] {
            let openAI = FakeOpenAI.start([.says("Lima."), .says("How lovely."), .breaks(nil)]), phone = await open(openAI)
            for words in ["What’s the capital of Peru?", "Erik proposed to me tonight"] { await say(words, to: phone) }
            // As when a sign-in has expired.
            if isSignedOut { phone.account.onLeave = nil; await phone.account.signOut() }
            // With the keyboard open there's a place for what Juju only writes.
            phone.app.send(.toggleKeyboardSteer)
            await phone.app.waitForCurrentAction()
            await say("forget that", to: phone)
            XCTAssertEqual(phone.app.conversation?.reply, "Okay, forgotten.", "signed out: \(isSignedOut)")
            XCTAssertFalse(isOnDisk("Erik"), "signed out: \(isSignedOut)")
            XCTAssertEqual(phone.app.conversationStore.turns().map(\.said), ["What’s the capital of Peru?"])
            try phone.app.deleteConversation()
        }
        let phone = await open(FakeOpenAI.start([.perform(.play, "some soul"), .says("For Erik."), .breaks(nil)]))
        await say("some soul for my date with Erik", to: phone)
        await say("forget that", to: phone)
        XCTAssertNotEqual(phone.app.conversation?.reply, "Okay, forgotten.", "This was about the music")
        await phone.app.waitForForgetting()
        XCTAssertFalse(isOnDisk("Erik"))
    }

    /// When the file can't be written, it says so. Once it can, it's gone.
    func testNothingIsCalledForgottenWhileItIsStillThere() async throws {
        let openAI = FakeOpenAI.start([.says("Lima."), .says("A fine instrument.")]), phone = await open(openAI), manager = FileManager.default
        for words in ["What’s the capital of Peru?", "I once played the tuba"] { await say(words, to: phone) }
        let inTheWay = file.path + ".new"
        XCTAssertTrue(manager.createFile(atPath: inTheWay, contents: nil, attributes: [.immutable: true]))
        for isInTheWay in [true, false] {
            if !isInTheWay { try manager.setAttributes([.immutable: false], ofItemAtPath: inTheWay) }
            openAI.answer([.perform(.forget, "tuba"), .says("Forgotten.")])
            phone.app.send(.toggleKeyboardSteer)
            await phone.app.waitForCurrentAction()
            await say("forget what I said about the tuba", to: phone)
            XCTAssertEqual(phone.app.conversation?.reply, isInTheWay ? "I couldn’t erase that conversation. Please try again." : "Forgotten.")
            XCTAssertEqual(isOnDisk("once played"), isInTheWay)
        }
    }

    /// By voice and with the button alike, and also when the phone did the blocking because the connection broke.
    func testLiftingABlockTakesOnlyTheTurnThatBlocked() async throws {
        let ways: [(String, [FakeOpenAI.Reply], [FakeOpenAI.Reply], (Phone) async throws -> Void)] = [
            ("by voice", [.perform(.block, "Coldplay"), .says("Never again.")], [.perform(.allow, "Coldplay"), .says("Welcome back.")], { await self.say("you can play Coldplay again", to: $0) }),
            ("with the button", [.perform(.block, "Coldplay"), .says("Never again.")], [], { try $0.app.memory.removeBan("Coldplay") }),
            ("blocked by the phone", [.breaks(nil)], [], { try $0.app.memory.removeBan("Coldplay") })
        ]
        for (name, blocks, allows, lift) in ways {
            let openAI = FakeOpenAI.start([.says("Lovely.")] + blocks + allows), phone = await open(openAI)
            await say("My sister walks down the aisle to Coldplay in May", to: phone)
            await say("never play Coldplay", to: phone)
            XCTAssertEqual(phone.app.memory.blocked, ["Coldplay"], name)
            try await lift(phone)
            XCTAssertEqual(phone.app.memory.blocked, [], name)
            openAI.answer([.says("Lima.")])
            await say("What’s the capital of Peru?", to: phone)
            let last = try XCTUnwrap(sent(openAI).last)
            XCTAssertTrue(last.contains("My sister"), "\(name): nobody asked to forget that")
            XCTAssertFalse(last.contains("never play Coldplay"), "\(name): the model still thinks they're blocked")
            try phone.app.deleteConversation()
        }
    }

    /// Writing a long conversation anew takes a moment.
    func testTheNextRequestWaitsForForgettingAndTheScreenDoesNot() async throws {
        let openAI = FakeOpenAI.start([.perform(.remember, "I love tubas"), .says("Done."), .says("Lima.")]), phone = await open(openAI)
        await say("I love tubas", to: phone)
        let store = phone.app.conversationStore, isFree = OSAllocatedUnfairLock(initialState: false)
        await withCheckedContinuation { begun in
            DispatchQueue.global().async {
                store.lock.withLock { begun.resume(); Thread.sleep(forTimeInterval: 0.5); isFree.withLock { $0 = true } }
            }
        }
        _ = phone.app.memory.forget(about: "tubas")
        XCTAssertFalse(isFree.withLock(\.self), "The screen stood still until the file was free")
        await say("What’s the capital of Peru?", to: phone)
        let last = try XCTUnwrap(sent(openAI).last)
        XCTAssertTrue(last.contains("Peru"))
        XCTAssertFalse(last.contains("tubas"), last)
    }

    /// They tidy up in Profile while Juju is still thinking.
    func testForgettingSomethingElseLeavesTheRequestAlone() async throws {
        let openAI = FakeOpenAI.start([.calls([("search_catalog", #"{"query":"hold"}"#)]), .says("Foggy it is.")]), step = SlowStep()
        let phone = await open(openAI)
        phone.app.memory.addPreference("I love tubas")
        await phone.shelf.hold(step)
        phone.app.send(.submitSteering("something for a foggy morning"))
        await step.start()
        _ = phone.app.memory.forget(about: "tubas")
        await phone.app.waitForForgetting()
        await step.end()
        await phone.app.waitForCurrentAction()
        XCTAssertEqual(phone.app.conversationStore.turns().map(\.answer), ["Foggy it is."])
    }

    /// The app was killed while Juju was thinking. The words are still there, and nobody carries them out hours later.
    func testARequestThatWasCutOffDoesNotStartLater() async throws {
        let openAI = FakeOpenAI.start([.calls([("search_catalog", #"{"query":"hold"}"#)])]), step = SlowStep()
        let phone = await open(openAI)
        await phone.shelf.hold(step)
        phone.app.send(.submitSteering("play something for the party"))
        await step.start()
        let later = await open(openAI)
        later.app.send(.scenePhaseChanged(.active))
        _ = await later.diary.chosenRetention()
        await later.app.waitForCurrentAction()
        XCTAssertEqual(later.app.conversationStore.turns().map(\.said), ["play something for the party"])
        XCTAssertNil(later.app.currentTrack)
        XCTAssertEqual(try sent(openAI).count, 1)
        // The first app is still there, unlike on a phone. It would ask again and take an answer from the next test.
        try phone.app.deleteConversation()
        await step.end()
    }
}
