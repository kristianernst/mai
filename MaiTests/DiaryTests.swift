import XCTest
@testable import Mai

/// What's written down while music plays, and that nothing taken back finds its way in again.
@MainActor
final class DiaryTests: XCTestCase {
    private let song = Track.fixture(id: "a", title: "Drift", artist: "Night Arcade")

    private func listen(_ diary: ListeningDiary, seconds: Double) {
        diary.begin(.fixture(id: UUID().uuidString), requested: false)
        for place in stride(from: 0.0, through: seconds, by: 5) { diary.hear(place) }
        diary.finish(.stopped)
    }

    /// A wish is only written down after three minutes of music. Until then it can still be taken back.
    func testAWishFromBeforeIsNeverWrittenDownLater() async {
        let ways: [(String, (ListeningDiary) async -> Void)] = [
            ("a private session in between", { $0.setPrivate(true); self.listen($0, seconds: 20); $0.setPrivate(false) }),
            ("the history was off", { $0.setRetention(.off); $0.setRetention(.days14) }),
            ("they took it back", { _ = await $0.forget(asks: .style("jazz")) }),
            ("they deleted everything", { await $0.deleteAll() })
        ]
        for (name, happens) in ways {
            let diary = ListeningDiary()
            diary.ask(for: .style("jazz"), headphones: false, moving: false)
            listen(diary, seconds: 60)
            await happens(diary)
            listen(diary, seconds: 150)
            let asks = await diary.asks()
            XCTAssertTrue(asks.isEmpty, name)
        }
    }

    func testOnlyTimeThatWasHeardCounts() async throws {
        let diary = ListeningDiary()
        diary.begin(song, requested: true)
        for place in [0.0, 5, 190, 195] { diary.hear(place) }
        diary.finish(.stopped)
        let plays = await diary.plays()
        XCTAssertEqual(try XCTUnwrap(plays.first?.heard), 10, accuracy: 0.01, "Jumping ahead isn't listening")
    }

    func testDontCountThisAlsoHoldsForTheRestOfTheSong() async {
        let diary = ListeningDiary()
        diary.begin(song, requested: true)
        await diary.forgetLatestPlay(of: song)
        for place in stride(from: 0.0, through: 60, by: 5) { diary.hear(place) }
        diary.finish(.completed)
        let plays = await diary.plays()
        XCTAssertTrue(plays.isEmpty)
    }

    // MARK: - And the dreams

    func testDreamsHearOfAHeartTakenBackAndGetNothingInPrivate() async {
        let diary = ListeningDiary()
        var erased: [Bool] = []
        diary.onChange = { erased.append($0) }
        diary.heart(song, isLoved: true)
        diary.heart(song, isLoved: false)
        XCTAssertEqual(erased, [false, true])
        var rows = await diary.dreamRows()
        XCTAssertNotNil(rows)
        diary.setPrivate(true)
        rows = await diary.dreamRows()
        XCTAssertNil(rows)
    }

    private var file: URL!
    override func setUp() async throws { file = FileManager.default.temporaryDirectory.appending(path: "diary-\(UUID().uuidString).json") }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: file) }

    /// Asked for lo-fi on each of the last five days.
    private let habit = DreamKeeper.Sources(
        retention: .days14, plays: [], hearts: [], asks: (0..<5).map { RecallAsk(id: UUID(), at: Date(timeIntervalSinceNow: -60 - 86400 * Double($0)), topic: .style("lo-fi")) },
        notes: [], banned: [], corrections: [:], moments: [:], knowledge: RecordShop())

    func testNewsIsToldOnceAlsoAfterARestartAndDeletingTakesTheKey() async {
        let isKeyGone = expectation(description: "The key is deleted"), real = DreamVault.temporary()
        let vault = DreamVault(privacy: real.privacy, delete: { isKeyGone.fulfill() })
        let keeper = DreamKeeper(file: file, vault: vault)
        keeper.sources = { [habit] in habit }
        keeper.touch()
        await keeper.dream()
        XCTAssertNotNil(keeper.morning)
        keeper.takeMorning()
        let restarted = DreamKeeper(file: file, vault: vault)
        XCTAssertFalse(restarted.memories.isEmpty)
        XCTAssertNil(restarted.morning)
        restarted.clear()
        await fulfillment(of: [isKeyGone], timeout: 1)
    }

    /// This is what a private session does to a dream that's under way.
    func testAStoppedDreamLeavesNothing() async {
        let keeper = DreamKeeper(file: file)
        keeper.sources = { [weak keeper, habit] in
            await keeper?.stop()
            return habit
        }
        keeper.touch()
        let isNew = await keeper.dream()
        XCTAssertFalse(isNew)
        XCTAssertTrue(keeper.memories.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
}
