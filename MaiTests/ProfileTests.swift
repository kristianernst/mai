import XCTest
@testable import Mai

@MainActor
final class ProfileTests: XCTestCase {
    private let funk = Track.fixture(id: "funk", title: "Super Freak", artist: "Rick James")
    private let soul = Track.fixture(id: "soul", title: "Tell Me Something Good", artist: "Rufus")
    private let spotify = Track.fixture(id: "away", title: "Around the World", artist: "Daft Punk", provider: .spotify)

    private func makeMai(provider: MusicProviderKind = .youtubeMusic, sources: MusicSources? = nil) -> MaiOrchestrator {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.profile.\(UUID().uuidString)")!, useKeychain: false)
        settings.musicProvider = provider
        return MaiOrchestrator(
            settings: settings, memory: TasteMemoryStore(inMemory: true), diary: ListeningDiary(),
            audioDirector: AudioDirector(), lyricsService: LyricsService(session: MockURLProtocol.makeSession()),
            sources: sources ?? MusicSources(MadeUpMusic()), forceAgentOverride: LocalHeuristicAgent()
        )
    }

    private func like(_ songs: Track..., in mai: MaiOrchestrator) {
        for (i, song) in songs.enumerated() { mai.memory.recordSignal(track: song, kind: .loved, at: Date(timeIntervalSinceNow: Double(i - 60))) }
    }

    func testNewestLikeComesFirstAndSongsFromElsewhereComeLast() {
        let mai = makeMai(), shelf = LikedShelf()
        like(funk, soul, spotify, in: mai)
        shelf.load(from: mai)
        XCTAssertEqual(shelf.songs.map(\.id), ["soul", "funk", "away"])
        XCTAssertEqual(shelf.songs.map(shelf.canPlay), [true, true, false])
    }

    func testOnlyAvailableSourcesAppearInLikesHistoryAndSharing() async throws {
        let sources = MusicSources([.appleMusic: MadeUpMusic()])
        let mai = makeMai(provider: .appleMusic, sources: sources), shelf = LikedShelf()
        let apple = Track.fixture(id: "here", title: "Available", provider: .appleMusic)
        let preview = Track.fixture(id: "preview", title: "Preview only", provider: .ambient)
        like(funk, spotify, apple, preview, in: mai)
        shelf.load(from: mai)
        XCTAssertEqual(shelf.songs.map(\.id), [apple.id])
        XCTAssertEqual(mai.memory.lovedSongs().count, 4)

        let diary = ListeningDiary()
        for song in [apple, funk, preview] {
            diary.begin(song, requested: true)
            diary.hear(0)
            diary.hear(2)
            diary.finish(.stopped)
            diary.heart(song, isLoved: true)
        }
        let visible = await diary.plays(from: sources)
        XCTAssertEqual(visible.map(\.track.id), [apple.id])
        let shared = await diary.export(from: sources)
        let text = try XCTUnwrap(shared)
        XCTAssertTrue(text.contains(apple.title))
        XCTAssertTrue(text.contains("Added"))
        for hidden in [funk, preview] {
            XCTAssertFalse(text.contains(hidden.title))
            XCTAssertFalse(text.contains(hidden.provider.displayName))
        }
        let all = await diary.plays()
        XCTAssertEqual(all.count, 3, "Changing builds leaves saved plays intact")
    }

    func testTakingAHeartBackCanBeUndoneInTheSamePlace() {
        let mai = makeMai(), shelf = LikedShelf()
        like(funk, soul, in: mai)
        shelf.load(from: mai)
        let song = shelf.songs[0]

        shelf.toggle(song, in: mai)
        XCTAssertFalse(shelf.isLiked(song))
        XCTAssertFalse(mai.memory.isLoved(song))
        XCTAssertEqual(shelf.songs.first, song, "The row stays until the page is left")

        shelf.toggle(song, in: mai)
        XCTAssertTrue(shelf.isLiked(song))
        XCTAssertTrue(mai.memory.isLoved(song))

        shelf.toggle(song, in: mai)
        shelf.load(from: mai)
        XCTAssertEqual(shelf.songs.map(\.id), ["funk"])

        // Liked again while it plays, and then somebody comes back to the page.
        like(song, in: mai)
        shelf.load(from: mai)
        XCTAssertEqual(shelf.songs.first, song)
        XCTAssertTrue(shelf.isLiked(song), "A new heart isn't one that was taken back")
    }

    func testClearingEverythingAlsoClearsLikes() async throws {
        let mai = makeMai(), shelf = LikedShelf()
        like(funk, in: mai)
        mai.memory.addPreference("Polka", isBan: true)
        try await mai.resetTasteMemory()
        shelf.load(from: mai)
        XCTAssertTrue(shelf.songs.isEmpty)
        XCTAssertTrue(mai.memory.bannedArtists().isEmpty)
    }

    func testDeletingTheHistoryKeepsLikesAndNothingElse() async throws {
        let mai = makeMai(), shelf = LikedShelf()
        like(funk, in: mai)
        mai.memory.recordPlayStart(track: funk)
        XCTAssertFalse(mai.memory.recentRecordingIDs().isEmpty)
        try await mai.deleteHistory()
        shelf.load(from: mai)
        XCTAssertEqual(shelf.songs.map(\.id), ["funk"])
        XCTAssertTrue(mai.memory.recentRecordingIDs().isEmpty, "The list Juju learns from goes too")
    }

    func testWithTheHistoryOffOnlyLikesAreKept() {
        let mai = makeMai(), shelf = LikedShelf()
        mai.memory.recordPlayStart(track: funk)
        mai.keepHistory(for: .off)
        XCTAssertTrue(mai.memory.recentRecordingIDs().isEmpty)
        mai.memory.recordPlayStart(track: funk)
        mai.memory.recordSignal(track: funk, kind: .earlySkip)
        XCTAssertTrue(mai.memory.recentRecordingIDs().isEmpty, "Off means off")
        like(funk, in: mai)
        shelf.load(from: mai)
        XCTAssertEqual(shelf.songs.map(\.id), ["funk"])
        mai.keepHistory(for: .days14)
        mai.memory.recordPlayStart(track: funk)
        XCTAssertFalse(mai.memory.recentRecordingIDs().isEmpty)
    }

    func testUnknownLooksFallBackToTheDefault() {
        XCTAssertEqual(CompanionLook(saved: Data()), CompanionLook())
        XCTAssertEqual(CompanionLook(saved: Data(#"{"character":"yeti","pads":"blue"}"#.utf8)), CompanionLook(pads: .blue))
    }
}
