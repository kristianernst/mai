import XCTest
@testable import Mai

/// What Juju makes of the last two weeks at night: kept in one place, on this iPhone, and always the listener's.
@MainActor
final class NightTests: XCTestCase {
    private struct Facts: SongKnowledge {
        func facts(for track: Track) -> SongFacts? {
            SongFacts(genres: [.init(name: "pop", weight: 1, source: .catalogue)], feels: [.init(name: "calm", weight: 1, source: .catalogue)])
        }
    }

    private var folder: URL!
    private var file: URL { folder.appending(path: "dreams.json") }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "night-\(UUID().uuidString)", directoryHint: .isDirectory)
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    /// Asked for a calm song and heard it to the end, on each of the last evenings.
    private func evenings(_ count: Int) -> DreamKeeper.Sources {
        let calendar = Calendar.current, today = calendar.startOfDay(for: Date())
        let plays = (1...max(1, count)).map { day in
            RecallPlay(id: UUID(), track: .fixture(id: "calm\(day)", title: "Quiet \(day)", artist: "Hidden Name", duration: 200),
                       startedAt: calendar.date(byAdding: .hour, value: -24 * day + 20, to: today)!, session: UUID(), position: 0, requested: true, heard: 200, end: .completed)
        }
        return DreamKeeper.Sources(retention: .days14, plays: count == 0 ? [] : plays.sorted { $0.startedAt > $1.startedAt }, hearts: [], asks: [], notes: [], banned: [], corrections: [:], moments: [:], knowledge: Facts())
    }

    private func keeper(_ vault: DreamVault = .temporary(), evenings count: Int = 5) -> DreamKeeper {
        let keeper = DreamKeeper(file: file, vault: vault), rows = evenings(count)
        keeper.sources = { rows }
        keeper.touch()
        return keeper
    }

    func testAHabitIsNoticedAndSurvivesARestart() async throws {
        let vault = DreamVault.temporary(), first = keeper(vault)
        let isNew = await first.dream()
        XCTAssertTrue(isNew)
        let sentence = try XCTUnwrap(first.memories.first).sentence
        XCTAssertTrue(sentence.contains("calm songs"), sentence)
        XCTAssertNotNil(first.morning)
        let saved = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        XCTAssertFalse(saved.contains("Hidden Name") || saved.contains("Quiet"), "Only what was noticed is kept, not what was played")

        let second = keeper(vault)
        XCTAssertEqual(second.memories, first.memories)
        second.takeMorning()
        XCTAssertNil(second.morning, "It's news once")
        XCTAssertFalse(second.memories.isEmpty)
        XCTAssertNil(keeper(vault).morning, "Also after a restart")
        let again = await second.dream()
        XCTAssertFalse(again, "Once a night")
    }

    func testForgottenStaysForgotten() async throws {
        let vault = DreamVault.temporary(), keeper = keeper(vault)
        await keeper.dream()
        let topic = try XCTUnwrap(keeper.memories.first).topic
        let before = try XCTUnwrap(keeper.forget(topic))
        XCTAssertTrue(keeper.memories.isEmpty)
        XCTAssertFalse(String(decoding: try Data(contentsOf: file), as: UTF8.self).contains("calm"), "What it was can't be read from the file")
        await keeper.dream()
        XCTAssertTrue(keeper.memories.isEmpty, "The same evenings don't bring it back")
        keeper.restore(before)
        await keeper.dream()
        XCTAssertEqual(keeper.memories.first?.topic, topic, "Only they can")
    }

    func testAChangeWhileDreamingWins() async {
        let keeper = DreamKeeper(file: file), rows = evenings(5)
        keeper.sources = { [weak keeper] in
            await MainActor.run { keeper?.touch() }
            return rows
        }
        keeper.touch()
        let isNew = await keeper.dream()
        XCTAssertFalse(isNew)
        XCTAssertTrue(keeper.memories.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testOffMeansOffAndNothingIsLeft() async {
        let keeper = keeper()
        await keeper.dream()
        XCTAssertFalse(keeper.memories.isEmpty)
        keeper.turn(on: false)
        XCTAssertTrue(keeper.memories.isEmpty)
        let isNew = await keeper.dream()
        XCTAssertFalse(isNew)
        keeper.turn(on: true)
        XCTAssertTrue(keeper.memories.isEmpty, "What was there before doesn't come back by itself")
        keeper.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    /// Also what was kept so that forgotten things stay forgotten.
    func testDeletingEverythingDeletesTheDreams() async throws {
        let keeper = keeper()
        await keeper.dream()
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.night.\(UUID().uuidString)")!, useKeychain: false)
        settings.musicProvider = .youtubeMusic
        let mai = MaiOrchestrator(settings: settings, memory: TasteMemoryStore(inMemory: true), dreams: keeper, audioDirector: AudioDirector(),
                                  lyricsService: LyricsService(session: MockURLProtocol.makeSession()), sources: MusicSources(MadeUpMusic()))
        try await mai.resetTasteMemory()
        XCTAssertTrue(keeper.memories.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testALockedOrDamagedBookIsNeverReplaced() async throws {
        let locked = keeper(DreamVault(privacy: { throw DreamVault.Failure.unreadable(errSecInteractionNotAllowed) }, delete: {}))
        let isNew = await locked.dream()
        XCTAssertFalse(isNew)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("damaged".utf8).write(to: file)
        let damaged = keeper()
        let isRead = await damaged.dream()
        XCTAssertFalse(isRead)
        damaged.edited()
        XCTAssertEqual(try Data(contentsOf: file), Data("damaged".utf8), "What was forgotten may be in there")
    }

    // MARK: - What they asked for

    private func listen(_ diary: ListeningDiary, seconds: Double) {
        diary.begin(.fixture(id: UUID().uuidString), requested: false)
        for place in stride(from: 0.0, through: seconds, by: 5) { diary.hear(place) }
        diary.finish(.completed)
    }

    func testAnAskCountsAfterThreeMinutesOfMusic() async {
        let diary = ListeningDiary()
        diary.ask(for: .style("jazz"), headphones: true, moving: false)
        listen(diary, seconds: 170)
        var asks = await diary.asks()
        XCTAssertTrue(asks.isEmpty)
        listen(diary, seconds: 20)
        asks = await diary.asks()
        XCTAssertEqual(asks.map(\.topic), [.style("jazz")])
        XCTAssertEqual(asks.first?.headphones, true)
        listen(diary, seconds: 300)
        asks = await diary.asks()
        XCTAssertEqual(asks.count, 1, "Once for every time they ask")
        let export = await diary.export()
        XCTAssertTrue(export?.contains("jazz · headphones") == true, "They can see it")
    }

    func testAsksGoWithTheHistory() async {
        let diary = ListeningDiary()
        for topic in [DreamTopic.style("jazz"), .style("techno")] {
            diary.ask(for: topic, headphones: false, moving: false)
            listen(diary, seconds: 200)
        }
        let gone = await diary.forget(asks: .style("Jazz"))
        var left = await diary.asks()
        XCTAssertEqual(left.map(\.topic), [.style("techno")])
        await diary.restore(asks: gone)
        left = await diary.asks()
        XCTAssertEqual(left.count, 2)
        await diary.delete(day: Date())
        left = await diary.asks()
        XCTAssertTrue(left.isEmpty)
        diary.setPrivate(true)
        diary.ask(for: .style("jazz"), headphones: false, moving: false)
        listen(diary, seconds: 400)
        left = await diary.asks()
        XCTAssertTrue(left.isEmpty)
    }

    func testAWishBecomesASubjectAndNeverTheirWords() {
        func topic(_ words: String) -> DreamTopic? { Direction.understand(words).flatMap { DreamTopic(Direction($0)) } }
        XCTAssertEqual(topic("some slow jazz for dinner"), .style("jazz"))
        XCTAssertEqual(topic("play lofi"), .style("lo-fi"))
        XCTAssertEqual(topic("something calm"), .sound(.calm))
        XCTAssertNil(DreamTopic(Direction(style: "songs for my sister's wedding")), "A playlist's name can say too much")
        XCTAssertEqual(DreamTopic(note: "I love techno", isBlocked: false), .style("techno"))
        XCTAssertEqual(DreamTopic(note: "I love Coldplay", isBlocked: false), .artist("Coldplay"))
        XCTAssertEqual(DreamTopic(note: "Hello — Adele", isBlocked: true), .song(artist: "Adele", title: "Hello"))
        XCTAssertNil(DreamTopic(note: "mornings should be soft", isBlocked: false))
    }

    // MARK: - Saying it

    func testDreamsAreHeard() {
        for line in ["what did you dream about", "What did you dream last night?", "did you dream about me", "do you dream", "tell me your dreams", "hvad drømte du i nat", "drømmer du", "how did you sleep"] {
            XCTAssertEqual(SmallTalk(line), .dreams, line)
        }
        func matches(_ line: String) -> Bool { Phrase.dreamMix.matches(Direction.plain(line).joined(separator: " ")) }
        for line in ["play your dream mix", "play my dream mix", "dream mix", "play what you dreamt about", "spil din drøm", "spil drømmemix"] { XCTAssertTrue(matches(line), line) }
        for line in ["play dreams", "play dream by priscilla ahn", "play sweet dreams", "dream pop", "play dream on", "play a dream within a dream"] { XCTAssertFalse(matches(line), line) }
        for line in ["yes", "yes please", "ja tak", "sure, go on", "ok play it"] { XCTAssertTrue(Phrase.agreeing.matches(Direction.plain(line).joined(separator: " ")), line) }
        for line in ["no", "yes by lmfao", "play yes", "please play jazz"] { XCTAssertFalse(Phrase.agreeing.matches(Direction.plain(line).joined(separator: " ")), line) }
    }
}
