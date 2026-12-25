import XCTest
@testable import Mai

/// What Juju remembers belongs to the listener: they can see it, take it back and change their mind.
@MainActor
final class ForgettingTests: XCTestCase {
    private func store() -> TasteMemoryStore { TasteMemoryStore(inMemory: true) }

    // MARK: - Notes

    func testTheSameThingSaidTwiceIsOneNote() {
        let memory = store()
        memory.addPreference("Remember that I love brass")
        memory.addPreference("i love brass")
        memory.addPreference("keep in mind that mornings should be quiet")
        XCTAssertEqual(memory.notes.map(\.text), ["mornings should be quiet", "I love brass"])
        XCTAssertEqual(memory.notes.first?.line, "Mornings should be quiet")
    }

    func testForgettingIsAboutWhatTheySaidAndNothingElse() {
        let memory = store()
        for note in ["I love techno in the morning", "I prefer deep techno", "I love trap", "I really love hip-hop", "slow songs when it rains"] { memory.addPreference(note) }
        memory.addPreference("Nickelback", isBan: true)
        XCTAssertEqual(memory.forget(about: "techno").notes.count, 2)
        let rap = memory.forget(about: "rap")
        XCTAssertEqual(rap.notes.map(\.note), ["I really love hip-hop"], "The same style under another name. Trap is one of its own.")
        memory.restore(rap)
        XCTAssertEqual(memory.forget(about: "hip hop").notes.count, 1, "However it's written")
        XCTAssertEqual(memory.forget(about: "the rainy slow songs").notes.count, 0, "Every word has to be there")
        XCTAssertTrue(memory.forget(about: "the music").isEmpty)
        XCTAssertEqual(memory.notes.map(\.text).sorted(), ["I love trap", "slow songs when it rains"])
        XCTAssertEqual(memory.bannedArtists(), ["Nickelback"])
        XCTAssertEqual(memory.allow("nickelback").allowed, ["Nickelback"])
        XCTAssertTrue(memory.bannedArtists().isEmpty)
    }

    func testAChangeOfMindBringsEverythingBack() throws {
        let memory = store()
        let song = Track.fixture(id: "yellow", title: "Yellow", artist: "Coldplay"), other = Track.fixture(id: "hurt", title: "Hurt", artist: "Johnny Cash")
        let monday = Date(timeIntervalSinceNow: -86400)
        for track in [song, other] {
            memory.recordPlayStart(track: track, wasRequested: true, at: monday)
            memory.recordSignal(track: track, kind: .loved, at: monday.addingTimeInterval(60))
        }
        memory.addPreference("I love Coldplay")
        memory.addPreference("Coldplay live is even better than Coldplay")
        func picture() -> [String] {
            let taste = memory.snapshot(recentFromProvider: [], likedFromProvider: [])
            return [taste.preferenceNotes.sorted().description, taste.recentlyLoved.sorted().description, "\(taste.recentPlayedTrackDates.count)",
                    memory.lovedSongs().map(\.id).sorted().description, String(format: "%.3f", taste.artistLoveAffinities["coldplay"] ?? 0)]
        }
        let before = picture()
        let gone = memory.forget(artist: "Coldplay")
        XCTAssertEqual(memory.lovedSongs().map(\.id), ["hurt"])
        XCTAssertTrue(memory.notes.isEmpty, "Their own words about it go as well")
        XCTAssertNil(memory.snapshot(recentFromProvider: [], likedFromProvider: []).artistLoveAffinities["coldplay"])
        memory.restore(gone)
        XCTAssertEqual(picture(), before)
    }

    func testAStyleTheyDontLikeAnyMoreStopsCounting() {
        let memory = store()
        memory.addPreference("I love techno")
        let gone = memory.forget(style: "Techno")
        XCTAssertTrue(memory.notes.isEmpty)
        XCTAssertEqual(memory.corrections, [.genre("techno"): .wrong])
        memory.restore(gone)
        XCTAssertEqual(memory.notes.map(\.text), ["I love techno"])
        XCTAssertTrue(memory.corrections.isEmpty)
    }

    func testAPrivateSessionWritesNothingDown() {
        let memory = store()
        memory.isPrivate = true
        XCTAssertNil(memory.addPreference("I love techno"))
        XCTAssertTrue(memory.notes.isEmpty)
        XCTAssertNotNil(memory.addPreference("Nickelback", isBan: true), "Never means never")
    }

    // MARK: - Saying it

    func testForgettingIsHeard() {
        let cases: [(MemoryCommand, [String])] = [
            (.forget("techno", .said), ["forget what I said about techno", "Forget what I told you about techno.", "hey juju, please forget everything I said about techno", "delete the note about techno", "remove my notes on techno", "erase all your notes about techno",
                                        "glem hvad jeg sagde om techno", "glem det jeg fortalte dig om techno", "slet noten om techno"]),
            (.forget("coldplay", .everything), ["forget everything about Coldplay", "forget everything you know about Coldplay", "delete what you know about Coldplay", "forget what you've learned about Coldplay", "glem alt om Coldplay", "glem alt hvad du ved om Coldplay"]),
            (.forget("techno", .maybe), ["forget about techno", "glem techno"]),
            (.unlearn("coldplay"), ["forget that I like Coldplay", "forget I ever liked Coldplay", "forget that I said I love Coldplay", "I don't like Coldplay anymore", "I no longer listen to Coldplay any more", "I've gone off Coldplay", "I'm not into Coldplay anymore",
                                    "glem at jeg kan lide Coldplay", "jeg kan ikke lide Coldplay mere", "jeg gider ikke høre Coldplay længere", "jeg kan ikke længere lide Coldplay"]),
            (.allow("nickelback"), ["you can play Nickelback again", "unblock Nickelback", "unban Nickelback please", "it's okay to play Nickelback again", "Nickelback is okay again", "take Nickelback off the block list", "stop blocking Nickelback", "forget that I hate Nickelback",
                                    "forget I said I don't like Nickelback", "du må gerne spille Nickelback igen", "fjern blokeringen af Nickelback", "Nickelback er okay igen"]),
            (.block("nickelback"), ["I hate Nickelback", "ugh, I really can't stand Nickelback", "I don't like Nickelback so much", "we hate listening to Nickelback", "jeg hader Nickelback", "jeg kan virkelig ikke fordrage Nickelback", "vi kan ikke holde Nickelback ud"])
        ]
        for (command, lines) in cases { for line in lines { XCTAssertEqual(MemoryCommand(line), command, line) } }
    }

    func testMusicAndSettingsAreNotForgetting() {
        for line in ["forget it", "forget that", "never mind", "forget everything", "forget everything you know about me", "delete my history", "forget me not", "play Forget You by CeeLo Green", "can you play Coldplay again", "play that again", "you can play that again",
                     "forget all about that, play some jazz", "forget the timer", "don't you forget about me", "remove the rap songs from the queue", "I don't like this", "I don't like this song anymore", "play songs about forgetting", "the music is good again",
                     "glem det", "slet alt", "glem den sidste sang", "glem det sidste", "forget all about this one, it was a joke", "play I Don't Like Mondays", "forget about it", "I hate this song", "I hate it", "I hate you", "I hated Nickelback", "why do I hate Nickelback", "play I hate Nickelback"] {
            XCTAssertNil(MemoryCommand(line), line)
        }
    }

    /// Remembers what Juju said out loud.
    private actor Voice: VoiceOutputEngine {
        private(set) var said: [String] = []
        func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws { said.append(text) }
        func stopSpeaking() async {}
    }
    private var voice = Voice()

    private func makeMai() -> MaiOrchestrator {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.forget.\(UUID().uuidString)")!, useKeychain: false)
        settings.musicProvider = .youtubeMusic
        voice = Voice()
        return MaiOrchestrator(
            settings: settings, memory: store(), diary: ListeningDiary(),
            audioDirector: AudioDirector(), lyricsService: LyricsService(session: MockURLProtocol.makeSession()),
            sources: MusicSources(Nothing()), forceAgentOverride: LocalHeuristicAgent(), systemVoice: voice, cloudVoice: voice
        )
    }

    private func say(_ words: String, to mai: MaiOrchestrator) async -> String? {
        mai.send(.submitSteering(words))
        await mai.waitForCurrentAction()
        return await voice.said.last
    }

    func testRememberingTwiceDoesntChangeTheNoteOrPlayAnything() async throws {
        let app = makeMai()
        app.noteIntent = { _ in .preference }
        let words = "My favourite thing is a brass section, especially live."
        _ = await say(words, to: app)
        let note = try XCTUnwrap(app.memory.notes.first)
        XCTAssertEqual(note.text, words)
        app.noteIntent = { _ in .savePrevious }
        for request in ["Add that to your memories", "save that as a preference", "gem det"] {
            let answer = await say(request, to: app)
            XCTAssertTrue(answer?.contains("already") == true || answer?.contains("allerede") == true, request)
            XCTAssertEqual(app.memory.notes, [note], request)
            XCTAssertNil(app.currentTrack)
        }
        _ = await say("forget that", to: app)
        XCTAssertTrue(app.memory.notes.isEmpty)
    }

    /// “I'll remember that”, said Juju, and played jazz the next day.
    func testNeverAgainCountsAlsoWithAnotherWishBehindIt() async {
        for (said, gone) in [("I never want to hear jazz again, play some rock", "jazz"), ("I hate Coldplay, play something else", "coldplay"), ("never play Coldplay again and add some rock", "coldplay"),
                             ("never play jazz again, play some rock", "jazz"), ("spil aldrig jazz igen, spil noget rock", "jazz")] {
            let app = makeMai()
            app.noteIntent = { _ in .preference }
            _ = await say(said, to: app)
            XCTAssertEqual(app.memory.blocked.map { $0.lowercased() }, [gone], said)
        }
    }

    func testTheOtherApostropheSaysTheSame() async {
        let app = makeMai()
        app.noteIntent = { _ in .preference }
        _ = await say("My mum’s favourite is anything with brass", to: app)
        let answer = await say("My mum's favourite is anything with brass", to: app)
        XCTAssertEqual(answer, "I’ve already saved that.")
        XCTAssertEqual(app.memory.notes.map(\.text), ["My mum’s favourite is anything with brass"])
    }

    /// “I love soul, skip this song” became a note as a whole, and the song went on.
    func testANoteAndSomethingForThePlayerInOneSentence() async {
        for (said, song, waits, reply) in [("I really love soul music, skip this song", "one", ["two"], "I’ll remember that."), ("I really love soul music, play Hurt by Johnny Cash next", "on", ["one", "two"], "I’ll remember that. Couldn’t find “Hurt”"),
                                           ("I really love soul music and pause", "on", ["one", "two"], "I’ll remember that.")] {
            let app = makeMai()
            app.noteIntent = { _ in .preference }
            for id in ["on", "two", "one"] {
                app.send(.play(.fixture(id: id, title: "Title \(id)", artist: "Artist \(id)"), next: id != "on"))
                await app.waitForCurrentAction()
            }
            let before = await voice.said.count
            app.send(.toggleKeyboardSteer)
            await app.waitForCurrentAction()
            _ = await say(said, to: app)
            XCTAssertEqual(app.memory.notes.map(\.text), ["I really love soul music"], said)
            XCTAssertEqual(app.currentTrack?.id, song, said)
            XCTAssertEqual(app.upcomingQueue.map(\.id), waits, said)
            let lines = await voice.said.dropFirst(before)
            XCTAssertEqual(lines, [], "The music doesn't stop for it")
            XCTAssertTrue(app.conversation?.reply?.hasPrefix(reply) == true, "\(said): \(app.conversation?.reply ?? "")")
            app.send(.next)
            await app.waitForCurrentAction()
            let later = await voice.said.count
            XCTAssertEqual(later, before, "Nobody says it again at the next skip")
        }
    }

    func testOnlyTheirWordsCanBecomeANoteAndOnlyWhileTheyAreStillHere() async {
        let app = makeMai()
        app.noteIntent = { _ in .savePrevious }
        _ = await say("add that to your memories", to: app)
        XCTAssertTrue(app.memory.notes.isEmpty)
        app.noteIntent = { _ in .musicNow }
        _ = await say("My old records make me happy", to: app)
        app.noteIntent = { _ in .savePrevious }
        _ = await say("keep that thought", to: app)
        XCTAssertEqual(app.memory.notes.map(\.text), ["My old records make me happy"])
        _ = app.memory.forget(about: "records")
        _ = await say("add that to your memories", to: app)
        XCTAssertTrue(app.memory.notes.isEmpty, "A note deleted in Profile must stay gone.")
        app.setPrivate(true)
        app.noteIntent = { _ in .preference }
        _ = await say("I like salsa", to: app)
        app.setPrivate(false)
        app.noteIntent = { _ in .savePrevious }
        _ = await say("gem det", to: app)
        XCTAssertTrue(app.memory.notes.isEmpty)
    }

    func testAskAboutAnOlderNoteAndThenTakeItBack() async {
        let app = makeMai()
        _ = await say("I can't stand country", to: app)
        XCTAssertEqual(app.memory.notes.map(\.text), ["I can't stand country"])
        XCTAssertTrue(app.memory.blocked.contains("country"))
        _ = await say("I love soul", to: app)
        app.noteIntent = { _ in .recall }
        var answer = await say("what did I say about country?", to: app)
        XCTAssertEqual(answer, "You told me “I can't stand country”.")
        _ = await say("forget what I said about country", to: app)
        answer = await say("hvad sagde jeg om country?", to: app)
        XCTAssertEqual(answer, "Jeg har ingen noter om country.")
        XCTAssertTrue(app.memory.blocked.isEmpty)
        XCTAssertEqual(app.memory.notes.map(\.text), ["I love soul"])
    }

    func testConfirmingADislikeStillLetsMeTakeItAllBack() async {
        let app = makeMai()
        _ = await say("I can't stand country", to: app)
        app.noteIntent = { _ in .savePrevious }
        _ = await say("add that to your memories", to: app)
        _ = await say("forget that", to: app)
        XCTAssertTrue(app.memory.notes.isEmpty)
        XCTAssertTrue(app.memory.blocked.isEmpty, "Forget both the dislike and the block it caused.")
    }

    /// The small model sometimes takes them for a question about what they said.
    func testAQuestionAboutWhatPlayedIsNotAboutNotes() async {
        for words in ["which one did I just skip", "what did we listen to last Christmas", "hvad hørte vi i går"] {
            let app = makeMai()
            app.memory.addPreference("I love soul")
            app.noteIntent = { _ in .recall }
            let answer = await say(words, to: app)
            XCTAssertFalse("\(answer)".contains("I love soul"), "\(words): \(answer)")
        }
    }

    func testWrongModelChoiceCannotSaveASongClueOrAQuestion() async {
        for words in ["the best album you think I've never heard", "what do you like about soul?", "play some soft rock and reggae", "make me cry but in a good way", "noget at falde i søvn til", "that 80s song with the saxophone, something about whispering"] {
            let app = makeMai()
            app.noteIntent = { _ in .preference }
            _ = await say(words, to: app)
            XCTAssertTrue(app.memory.notes.isEmpty, words)
        }
    }

    func testJustForTonightAndJustKiddingAreNotPreferences() async {
        let app = makeMai()
        app.noteIntent = { _ in .musicNow }
        _ = await say("I want jazz tonight", to: app)
        app.noteIntent = { _ in .unclear }
        _ = await say("I love jazz. Just kidding!", to: app)
        XCTAssertTrue(app.memory.notes.isEmpty)
        app.noteIntent = { _ in .preference }
        _ = await say("I prefer ska, play some funk", to: app)
        XCTAssertEqual(app.memory.notes.map(\.text), ["I prefer ska"])
        app.noteIntent = { _ in .correction }
        _ = await say("I meant reggae, not ska", to: app)
        XCTAssertEqual(app.memory.notes.map(\.text), ["I meant reggae, not ska"])
    }

    func testForgetThatIsAboutWhatWasJustWrittenDown() async {
        let mai = makeMai()
        var reply = await say("I love techno", to: mai)
        XCTAssertEqual(reply, "I’ll remember that.")
        XCTAssertEqual(mai.memory.notes.map(\.text), ["I love techno"])
        reply = await say("no, forget that", to: mai)
        XCTAssertEqual(reply, "Okay, forgotten.")
        XCTAssertTrue(mai.memory.notes.isEmpty)
        reply = await say("wait, keep it", to: mai)
        XCTAssertEqual(reply, "Okay, I’ll keep it.")
        XCTAssertEqual(mai.memory.notes.map(\.text), ["I love techno"])
        reply = await say("what do you know about me?", to: mai)
        XCTAssertEqual(reply?.hasPrefix("You told me “I love techno”."), true, reply ?? "")
        reply = await say("forget what I said about techno", to: mai)
        XCTAssertEqual(reply, "Okay, I’ve forgotten that.")
        XCTAssertTrue(mai.memory.notes.isEmpty)
        reply = await say("forget what I said about polka", to: mai)
        XCTAssertEqual(reply, "I hadn’t written anything down about polka.")
    }

    /// What somebody can export afterwards has nothing of theirs in it, and all of it is back when they change their mind.
    func testForgettingEverythingAboutAnArtistLeavesNothingInTheHistory() async throws {
        let mai = makeMai()
        func song(_ id: String, _ artist: String) -> Track { .fixture(id: id, title: "Song \(id)", artist: artist, provider: .youtubeMusic) }
        for track in [song("played", "Coldplay"), song("other", "Adele")] {
            mai.diary.begin(track, requested: true)
            for second in 0...20 { mai.diary.hear(Double(second)) }
            mai.diary.finish(.completed)
        }
        // One they love, one whose heart they took back, and one by somebody else.
        for (track, isKept) in [(song("loved", "Coldplay"), true), (song("regretted", "Coldplay"), false), (song("hers", "Adele"), true)] {
            mai.memory.recordSignal(track: track, kind: .loved)
            mai.diary.heart(track, isLoved: true)
            if !isKept { mai.memory.removeHeart(track); mai.diary.heart(track, isLoved: false) }
        }
        func lines() async -> [String] { (await mai.diary.export() ?? "").split(separator: "\n").map(String.init).sorted() }
        let before = await lines()
        for id in ["played", "loved", "regretted", "other", "hers"] { XCTAssertTrue(before.contains { $0.contains(id) }, id) }

        _ = await say("forget everything about Coldplay", to: mai)
        let after = await lines()
        for id in ["Coldplay", "played", "loved", "regretted"] { XCTAssertFalse(after.contains { $0.contains(id) }, "\(id) is still in \(after)") }
        for id in ["other", "hers"] { XCTAssertTrue(after.contains { $0.contains(id) }, "\(id) is by somebody else") }

        _ = await say("no, keep it", to: mai)
        let back = await lines()
        XCTAssertEqual(back, before)
    }

    /// “I can't stand country” is a note as well as a block, and never a wish.
    func testADislikeIsNoWishWhenTheBlockIsGone() async {
        let mai = makeMai()
        _ = await say("I can't stand country", to: mai)
        _ = await say("you can play country again", to: mai)
        XCTAssertTrue(mai.memory.blocked.isEmpty)
        XCTAssertTrue(mai.memory.snapshot(recentFromProvider: [], likedFromProvider: []).preferenceNotes.isEmpty)
        XCTAssertTrue(mai.memory.dreamNotes.isEmpty)
    }

    func testABlockedArtistCanComeBack() async {
        let mai = makeMai()
        _ = await say("never play Nickelback", to: mai)
        XCTAssertEqual(mai.memory.bannedArtists(), ["Nickelback"])
        var reply = await say("you can play Nickelback again", to: mai)
        XCTAssertEqual(reply, "Okay, Nickelback can play again.")
        XCTAssertTrue(mai.memory.bannedArtists().isEmpty)
        reply = await say("undo that", to: mai)
        XCTAssertEqual(mai.memory.bannedArtists(), ["Nickelback"], reply ?? "")
    }

    func testAPrivateSessionSaysSo() async {
        let mai = makeMai()
        mai.setPrivate(true)
        let reply = await say("remember that I love techno", to: mai)
        XCTAssertEqual(reply, "This is a private session, so I won’t write that down.")
        XCTAssertTrue(mai.memory.notes.isEmpty)
    }
}

/// A music service with an empty shelf.
private actor Nothing: MusicProvider {
    var isConnected: Bool { true }
    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) { ([], []) }
    func searchTracks(query: String, limit: Int) async throws -> [Track] { [] }
    func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { [] }
    func playSet(tracks: [Track]) async throws {}
    func enqueue(track: Track) async throws {}
    func pause() async throws {}
    func resume() async throws {}
    func stop() async {}
    func seek(to seconds: Double) async throws {}
    func currentPlayback() async throws -> PlaybackSnapshot { .empty }
}
