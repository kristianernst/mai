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
