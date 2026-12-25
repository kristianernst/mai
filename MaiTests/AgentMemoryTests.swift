import XCTest
@testable import Mai

@MainActor
final class AgentMemoryTests: XCTestCase {
    func testRepeatingANoteDoesNotMultiplyItOrRewriteTheirWords() {
        let memory = TasteMemoryStore(inMemory: true)
        memory.addPreference("Jeg elsker hip-hop")
        memory.addPreference("Husk at JEG elsker hip hop!")
        memory.addPreference("I don't like jazz")
        memory.addPreference("I don’t like jazz.")
        XCTAssertEqual(memory.notes.map(\.text), ["I don't like jazz", "Jeg elsker hip-hop"])
    }

    func testSpokenClausesKeepSubjectsNegativesAndConditions() {
        let cases = [
            ("play something for dinner my wife hates jazz", "my wife hates jazz"),
            ("i'm learning the bass so i love songs with a strong bass line", "i love songs with a strong bass line"),
            ("i'm into soul these days and i can't stand country", "i'm into soul these days"),
            ("i'm into soul these days and i can't stand country", "i can't stand country"),
            ("jeg elsker soul men min kone hader det", "jeg elsker soul"),
            ("jeg elsker soul men min kone hader det", "min kone hader det"),
            ("spil noget til aftensmad min kone hader jazz", "min kone hader jazz"),
            ("jeg elsker disco og jeg foretrækker korte svar", "jeg foretrækker korte svar"),
            ("If you can, play jazz. I love soul", "I love soul"), ("look at me and I love jazz", "I love jazz"),
            ("Play something for dinner, my wife hates jazz", "my wife hates jazz"), ("When I'm sad I love jazz", "When I'm sad I love jazz")
        ]
        for (said, note) in cases { XCTAssertEqual(AgentMemory.quote(note, said: said, in: []), note, said) }
        let fragments = [
            ("i don't like jazz", "like jazz"), ("my wife loves jazz", "loves jazz"),
            ("if i said i love jazz", "i love jazz"), ("hvis jeg sagde jeg elsker jazz", "jeg elsker jazz"),
            ("play something for dinner my wife hates jazz", "hates jazz"),
            ("i really like soul and 90s hip hop", "i really like soul"),
            ("i like soul only in the morning", "i like soul"),
            ("If it's not old school I hate rap", "I hate rap"), ("When I'm sad, I love jazz", "I love jazz"), ("At Christmas I love jazz", "I love jazz"),
            ("i love soul but only when i cook i love jazz", "i love jazz"), ("Når jeg laver mad, jeg elsker soul", "jeg elsker soul")
        ]
        for (said, note) in fragments { XCTAssertNil(AgentMemory.quote(note, said: said, in: []), said) }
    }

    func testNotesComeFromWholeClausesOfWhatTheySaid() {
        let turns = [
            ConversationStore.Turn(at: .distantPast, said: "Play something for dinner, my wife hates jazz.", done: [], answer: "I like opera"),
            .init(at: .now, said: "I don't like jazz", done: [], answer: nil),
            .init(at: .now, said: "Jeg kan ikke lide rock", done: [], answer: nil),
            .init(at: .now, said: "I love noise only on Sundays", done: [], answer: nil)
        ]
        func quote(_ words: String) -> String? { AgentMemory.quote(words, said: "Gem det", in: turns) }
        XCTAssertEqual(quote("My wife hates jazz"), "my wife hates jazz")
        XCTAssertEqual(quote("I don't like jazz"), "I don't like jazz")
        XCTAssertEqual(quote("jeg kan ikke lide rock"), "Jeg kan ikke lide rock")
        for words in ["I like opera", "likes jazz", "like jazz", "I like jazz", "jazz", "Jeg kan lide rock", "lide rock", "I love noise", "my wife hates rock", ""] {
            XCTAssertNil(quote(words), words)
        }
    }

    func testEveryNoteAndOnlyNamesTheyGaveGoToTheModel() throws {
        let memory = TasteMemoryStore(inMemory: true)
        for i in 1...200 { memory.addPreference("I love band \(i)") }
        memory.addPreference("Named band", isBan: true)
        memory.addPreference("From player", isBan: true, namedByListener: false)
        memory.leaveOut("Tonight")
        memory.recordSignal(track: .fixture(id: "secret", title: "Hidden", artist: "From hearts"), kind: .loved)
        let old = TastePreference(note: "Before the update", isBan: true)
        memory.container.mainContext.insert(old)
        try memory.container.mainContext.save()
        let text = AgentMemory.instructions(memory)
        XCTAssertEqual(text.components(separatedBy: "Note: I love band ").count, 201)
        XCTAssertTrue(text.contains("Blocked: Named band"))
        for secret in ["From player", "Before the update", "Tonight", "Hidden", "From hearts"] { XCTAssertFalse(text.contains(secret), secret) }
        XCTAssertLessThan(text.utf8.count, 6000)
        memory.isPrivate = true
        XCTAssertEqual(AgentMemory.instructions(memory), "")
    }

    func testOnlyMyOwnLikesHelpPickMusicEvenAfterUndo() {
        let memory = TasteMemoryStore(inMemory: true)
        memory.addPreference("I love soul")
        memory.addPreference("My wife hates jazz", isContext: true)
        memory.addPreference("I prefer short answers", isContext: true)
        memory.addPreference("From the player", isBan: true, namedByListener: false)
        memory.restore(memory.forgetWhatIToldYou())
        let taste = memory.snapshot(recentFromProvider: [], likedFromProvider: [])
        XCTAssertEqual(taste.preferenceNotes, ["I love soul"])
        XCTAssertEqual(memory.notes.count, 3)
        XCTAssertEqual(memory.blocked, ["From the player"])
        let context = DJContext(currentTrack: nil, recentQueueHistory: [], taste: taste, currentVibe: .sereneSky, activeDirection: nil, timeOfDayLabel: "morning")
        let mix = MixTaste(context, reason: .autonomous, history: MixHistory(provider: .appleMusic))
        XCTAssertEqual(mix.styles.map { $0.lowercased() }, ["soul"])
        let candidates = ["Jazz", "Soul"].map {
            CandidateTrack(track: .fixture(id: $0, title: $0, artist: $0), source: .core, tasteProximity: 0.6)
        }
        let ranked = DJCandidateRanker.rankAndMix(candidates: candidates, context: context, reason: .autonomous, targetCount: 1)
        XCTAssertEqual(ranked.tracks.first?.id, "Soul")
    }

    func testLookingBackByWordsOrLocalDayIsBounded() {
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 23, minute: 59))!
        let turns = [ConversationStore.Turn(at: day, said: "Spil noget til middagen", done: [], answer: "Hvad med soul?")]
            + (0..<20).map { ConversationStore.Turn(at: day + 120, said: "play track \($0)", done: [], answer: nil) }
        XCTAssertTrue(AgentMemory.lookBack("soul middagen", in: turns).contains("Spil noget"))
        let found = AgentMemory.lookBack("2026-12-18", in: turns)
        XCTAssertTrue(found.contains("Hvad med soul?"))
        XCTAssertFalse(found.contains("track"))
        let hidden = AgentMemory.lookBack("2026-12-18", in: turns, withReplies: false)
        XCTAssertTrue(hidden.contains("Spil noget"))
        XCTAssertFalse(hidden.contains("soul"))
        XCTAssertFalse(AgentMemory.lookBack("soul", in: turns, withReplies: false).contains("Spil noget"))
        let recent = AgentMemory.lookBack("track", in: turns)
        XCTAssertEqual(recent.components(separatedBy: "Listener:").count, 13)
        XCTAssertTrue(recent.contains("track 19"))
        XCTAssertFalse(recent.contains("track 0"))
    }

    func testLookingBackAlsoFindsWhatPlayed() {
        func play(_ title: String, _ artist: String, _ day: Int, _ hour: Int, _ end: RecallPlay.End = .completed) -> RecallPlay {
            RecallPlay(id: UUID(), track: .fixture(id: title, title: title, artist: artist), startedAt: Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: 10))!,
                       session: nil, position: nil, requested: nil, heard: 60, end: end)
        }
        let plays = [play("Waterloo", "ABBA", 25, 9), play("Dreams", "Fleetwood Mac", 24, 21, .skipped), play("Last Christmas", "Wham!", 24, 20), play("SOS", "ABBA", 20, 20)]
        func found(_ words: String) -> String { AgentMemory.lookBack(words, in: [], plays: plays) }
        XCTAssertEqual(found("2026-12-24"), "What played, hour by hour:\n2026-12-24 21:00 Dreams by Fleetwood Mac (skipped)\n2026-12-24 20:00 Last Christmas by Wham!")
        XCTAssertEqual(found("from 2026-12-24 to 2026-12-25").components(separatedBy: "\n").count, 4)
        XCTAssertEqual(found("abba"), "What played, hour by hour:\n2026-12-25 09:00 Waterloo by ABBA\n2026-12-20 20:00 SOS by ABBA")
        XCTAssertEqual(found("2026-12-23"), "Nothing was said or played then.")
        let evening = AgentMemory.lookBack("2026-12-24", in: [], plays: (0..<130).map { play("Song \($0)", "Somebody", 24, 20) })
        XCTAssertTrue(evening.hasPrefix("What played, hour by hour, the latest 100 of 130 songs:"), "It has to know that there was more")
        XCTAssertFalse(evening.contains("Song 100 "))
    }

    func testSaveThatUsesEarlierWordsAndNeverTheAgentsAnswer() async {
        let app = makeApp([
            .says("I like opera"), .says("Okay."),
            .perform(.remember, "I like opera"), .perform(.rememberContext, "like jazz"),
            .perform(.rememberContext, "my wife hates jazz"), .says("Done.")
        ])
        await say("Play something for dinner, my wife hates jazz", to: app)
        await say("I don't like jazz", to: app)
        await say("Gem det jeg fortalte dig om min kone", to: app)
        XCTAssertEqual(app.memory.notes.map(\.text), ["my wife hates jazz"])
        XCTAssertTrue(app.memory.snapshot(recentFromProvider: [], likedFromProvider: []).preferenceNotes.isEmpty)
    }

    func testForgettingRemovesTheSourceTheEchoAndThisRequestButUndoRestoresTheNote() async {
        let app = makeApp([
            .perform(.rememberContext, "my wife hates jazz"), .says("Saved."),
            .perform(.remember, "I love soul"), .says("Saved."),
            .says("Your wife hates jazz."),
            .perform(.forget, "my wife"), .says("Forgotten."),
            .perform(.undo), .says("Kept."),
            .perform(.forget, "*"), .says("Forgotten.")
        ])
        await say("Something for dinner, my wife hates jazz", to: app)
        await say("I love soul", to: app)
        await say("Do we agree?", to: app)
        await say("Forget what I told you about my wife", to: app)
        XCTAssertEqual(app.memory.notes.map(\.text), ["I love soul"])
        XCTAssertEqual(app.conversationStore.turns().map(\.said), ["I love soul"])
        await say("No, keep it", to: app)
        XCTAssertEqual(app.memory.notes.map(\.text), ["I love soul", "my wife hates jazz"])
        XCTAssertFalse(app.conversationStore.turns().contains { $0.said.contains("jazz") })
        await say("Forget everything we talked about", to: app)
        XCTAssertTrue(app.memory.notes.isEmpty)
        XCTAssertTrue(app.conversationStore.turns().isEmpty)
    }

    func testCorrectingMyTasteDoesNotChangeMyWifes() async {
        let app = makeApp([
            .perform(.rememberContext, "my wife loves jazz"), .says("Done."),
            .perform(.remember, "I love jazz"), .says("Done."),
            .perform(.forget, "I love jazz"), .perform(.remember, "I prefer blues now"), .says("Done.")
        ])
        await say("my wife loves jazz", to: app)
        await say("I love jazz", to: app)
        await say("Actually, I prefer blues now", to: app)
        XCTAssertEqual(app.memory.notes.map(\.text), ["I prefer blues now", "my wife loves jazz"])
        XCTAssertTrue(app.conversationStore.turns().contains { $0.said == "my wife loves jazz" })
        XCTAssertFalse(app.conversationStore.turns().contains { $0.said == "I love jazz" })
    }

    func testForgetThatCanEraseAConversationEvenWithoutANote() async {
        let app = makeApp([.perform(.remember, "I love soul"), .says("Okay."), .says("Okay."), .perform(.forget), .says("Okay.")])
        await say("I love soul", to: app)
        await say("Dinner with my neighbour tonight", to: app)
        await say("Forget that", to: app)
        XCTAssertEqual(app.conversationStore.turns().map(\.said), ["I love soul"])
        XCTAssertEqual(app.memory.notes.map(\.text), ["I love soul"])
    }

    func testForgetThatAndUndoEraseTheWordsEvenWhenTheNoteWasSavedLater() async {
        for action in [DJAction.forget, .undo] {
            let app = makeApp([.says("Okay."), .perform(.remember, "Jeg elsker soul"), .says("Okay."),
                               .perform(action), .says("Okay."), .perform(.undo), .says("Okay.")])
            await say("Jeg elsker soul", to: app)
            await say("Gem det", to: app)
            await say("Glem det", to: app)
            XCTAssertTrue(app.memory.notes.isEmpty)
            XCTAssertTrue(app.conversationStore.turns().isEmpty, "Erase both the original and the save call")
            await say("Nej, behold det", to: app)
            XCTAssertEqual(app.memory.notes.map(\.text), ["Jeg elsker soul"])
        }
    }

    func testForgetThatCoversBothNotesAndStillWorksWithoutTheUndoState() async {
        let app = makeApp([
            .perform(.remember, "I love soul"), .perform(.remember, "I love funk"), .says("Saved."),
            .perform(.forget), .says("Forgotten."),
            .says("Okay."), .perform(.forget), .says("Forgotten.")
        ])
        await say("I love soul. I love funk.", to: app)
        XCTAssertEqual(app.memory.notes.count, 2)
        await say("Forget that", to: app)
        XCTAssertTrue(app.memory.notes.isEmpty)
        await say("I prefer jazz", to: app)
        app.memory.addPreference("I prefer jazz")
        await say("Forget that", to: app)
        XCTAssertTrue(app.memory.notes.isEmpty, "A note outlives the ten-minute undo")
    }

    func testNotAnymoreCanTakeBackAnEarlierNoteWithoutErasingHearts() async {
        let app = makeApp([.perform(.remember, "I like Coldplay"), .says("Saved."),
                           .perform(.unlearn, "Coldplay"), .says("Okay.")])
        let song = Track.fixture(id: "yellow", title: "Yellow", artist: "Coldplay", provider: .appleMusic)
        app.memory.recordSignal(track: song, kind: .loved)
        await say("I like Coldplay", to: app)
        await say("Not anymore", to: app)
        XCTAssertTrue(app.memory.notes.isEmpty)
        XCTAssertTrue(app.conversationStore.turns().isEmpty)
        XCTAssertTrue(app.memory.isLoved(song))
    }

    func testForgettingTheLastNoteAlsoRemovesWhatJujuRepeated() async {
        let app = makeApp([.perform(.remember, "I love soul"), .says("Saved."),
                           .says("You love soul."), .perform(.forget), .says("Okay.")])
        await say("I love soul", to: app)
        await say("What did I say?", to: app)
        await say("Forget that", to: app)
        XCTAssertTrue(app.conversationStore.turns().isEmpty)
    }

    /// The keyboard writes ’, and a model may answer with '.
    func testBothApostrophesAreTheSame() async {
        XCTAssertEqual(AgentMemory.quote("I don't like country", said: "I don’t like country", in: []), "I don’t like country", "It stays the way they wrote it")
        XCTAssertEqual(AgentMemory.quote("I don’t like country", said: "I don't like country", in: []), "I don't like country")
        let app = makeApp([.perform(.rememberContext, "I don't like country"), .says("Saved."), .perform(.forget, "I don't like country"), .says("Gone.")])
        await say("I don’t like country", to: app)
        XCTAssertEqual(app.memory.notes.map(\.text), ["I don’t like country"])
        await say("Not true anymore", to: app)
        XCTAssertTrue(app.memory.notes.isEmpty)
        XCTAssertTrue(app.conversationStore.turns().isEmpty)
    }

    /// An answer in the same words as an old note doesn't make it the last one, and a button is nothing they said.
    func testForgetThatIsAboutWhatTheySaidLast() async {
        let app = makeApp([.perform(.play, "some soul"), .says("Some soul for you."), .perform(.forget), .says("Forgotten.")])
        app.memory.addPreference("I love soul")
        await say("play some soul", to: app)
        await say("forget that", to: app)
        XCTAssertEqual(app.memory.notes.map(\.text), ["I love soul"])

        let other = makeApp([
            .perform(.remember, "I love funk"), .calls([("search_catalog", #"{"query":"Blue Maps"}"#)]), .calls([("put_songs", #"{"songs":["1","2"],"place":"now"}"#)]), .says("Funk for you."),
            .calls([("search_catalog", #"{"query":"Red Maps"}"#)]), .calls([("put_songs", #"{"songs":["2","4"],"place":"instead"}"#)]), .says("."), .perform(.forget), .says("Forgotten.")
        ])
        await say("I love funk, play some", to: other)
        other.send(.newSongs)
        await other.waitForOrders()
        XCTAssertEqual(other.conversationStore.turns().count, 2)
        await say("forget that", to: other)
        XCTAssertTrue(other.memory.notes.isEmpty)
        XCTAssertFalse(other.conversationStore.turns().contains { $0.said.contains("funk") })
    }

    /// “Never mind” isn't everything they ever told Juju, whatever a model makes of it.
    func testEverythingGoesOnlyWhenTheyAskForEverything() async {
        for words in ["oh forget it, never mind", "forget all about that, play some jazz", "forget everything I said about jazz", "yes"] {
            let app = makeApp([.perform(.forget, "*"), .says("Do you want me to forget everything?"), .perform(.forget, "*"), .says("All gone.")])
            app.memory.addPreference("I love soul")
            await say(words, to: app)
            XCTAssertEqual(app.memory.notes.count, 1, words)
            await say("yes", to: app)
            XCTAssertTrue(app.memory.notes.isEmpty, "Juju asked, and they said yes")
            XCTAssertTrue(app.conversationStore.turns().isEmpty)
        }
        for words in ["Forget everything I told you", "Glem alt hvad jeg har sagt", "delete all my notes"] {
            let app = makeApp([.perform(.forget, "*"), .says("All gone.")])
            app.memory.addPreference("I love soul")
            await say(words, to: app)
            XCTAssertTrue(app.memory.notes.isEmpty, words)
        }
    }

    private struct Quiet: VoiceOutputEngine {
        func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws {}
        func stopSpeaking() async {}
    }

    private func makeApp(_ replies: [FakeOpenAI.Reply]) -> MaiOrchestrator {
        let defaults = UserDefaults(suiteName: "mai.agentMemory.\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults, useKeychain: false)
        settings.musicProvider = .appleMusic
        settings.cloudAPIKey = "sk-test"
        let server = FakeOpenAI.start(replies)
        return MaiOrchestrator(
            settings: settings, memory: TasteMemoryStore(inMemory: true), audioDirector: AudioDirector(),
            lyricsService: LyricsService(session: MockURLProtocol.makeSession()),
            sources: MusicSources([.appleMusic: MadeUpMusic()]), onDeviceAgent: LocalHeuristicAgent(),
            cloudAgent: CloudAPIAgent(apiKeyProvider: { "sk-test" }, responses: OpenAIResponses(session: server.session)),
            systemVoice: Quiet(), cloudVoice: Quiet())
    }

    private func say(_ words: String, to app: MaiOrchestrator) async {
        app.send(.submitSteering(words))
        await app.waitForCurrentAction()
    }
}
