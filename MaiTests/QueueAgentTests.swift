import XCTest
@testable import Mai

/// A model changes the queue with a few tools. These tests are the model.
@MainActor
final class QueueAgentTests: XCTestCase {
    private actor Service: MusicProvider {
        var isConnected: Bool { true }
        private(set) var sets: [[Track]] = []
        private(set) var isPlaying = false
        private var lists: [String: [Track]] = [:]
        func list(_ songs: [Track], as topic: String) { lists[topic] = songs }
        func fetchTopic(_ topic: String) async throws -> [Track] { lists[topic] ?? [] }
        func fetchTopSongs(by artist: String) async throws -> [Track] { lists["by " + artist.lowercased()] ?? [] }
        func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) { ([], []) }
        func searchTracks(query: String, limit: Int) async throws -> [Track] {
            // The title counts first, like in any catalogue.
            let all = lists.values.joined()
            return Array((all.filter { query.localizedCaseInsensitiveContains($0.title) } + all.filter { !query.localizedCaseInsensitiveContains($0.title) && query.localizedCaseInsensitiveContains($0.artist) }).prefix(limit))
        }
        func searchPlaylists(_ query: String, limit: Int) async throws -> [Track] { [] }
        func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { Array((lists["related"] ?? []).shuffled().prefix(limit)) }
        func playSet(tracks: [Track]) async throws { sets.append(tracks); isPlaying = true }
        func enqueue(track: Track) async throws {}
        func pause() async throws { isPlaying = false }
        func resume() async throws { isPlaying = true }
        func stop() async { isPlaying = false }
        func seek(to seconds: Double) async throws {}
        func currentPlayback() async throws -> PlaybackSnapshot { PlaybackSnapshot(currentTrack: sets.last?.first, isPlaying: isPlaying, elapsedSeconds: 1, durationSeconds: 200) }
    }

    private actor Voice: VoiceOutputEngine {
        private(set) var said: [String] = []
        func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws { said.append(text) }
        func stopSpeaking() async {}
    }

    private struct NoLyrics: LyricsProviding {
        func lyrics(for track: Track) async -> TrackLyrics { TrackLyrics(syncedLines: [], plainLines: [], isInstrumental: false) }
    }

    /// Known to everybody, or a party would leave them out.
    private static let stars = ["Queen", "Michael Jackson", "Madonna", "Whitney Houston", "Beyoncé", "Rihanna", "Bruno Mars", "Coldplay", "Dua Lipa", "Lady Gaga", "Katy Perry", "Britney Spears", "Shakira", "Robbie Williams", "Backstreet Boys", "Spice Girls", "Bee Gees", "Donna Summer", "Gloria Gaynor", "Earth, Wind & Fire", "Prince", "David Bowie", "Elton John", "Tina Turner", "Cher", "The Killers", "Pharrell Williams", "Justin Timberlake", "Ed Sheeran", "Taylor Swift", "Adele", "Kylie Minogue", "Daft Punk", "Avicii", "Calvin Harris", "David Guetta", "The Black Eyed Peas", "P!nk", "Usher", "Jennifer Lopez"]

    private func songs(_ count: Int, _ name: String, by artist: String? = nil) -> [Track] {
        (0..<count).map { Track(id: "\(name)\($0)", uri: "ytm:track:\(name)\($0)", title: "\(name) \($0)", artist: artist ?? Self.stars[$0 % Self.stars.count], album: nil, durationSeconds: 200, provider: .youtubeMusic, artworkURL: nil, releaseYear: nil) }
    }

    private func makeApp(_ steps: [QueueTool] = [], party: Int = 100) async -> (MaiOrchestrator, Service, Voice) {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "mai.agent.\(UUID().uuidString)")!, useKeychain: false)
        settings.musicProvider = .youtubeMusic
        let service = Service(), voice = Voice()
        await service.list(songs(party, "Confetti"), as: "party")
        await service.list(songs(30, "Fernando", by: "ABBA"), as: "by abba")
        let app = MaiOrchestrator(
            settings: settings, memory: TasteMemoryStore(inMemory: true),
            audioDirector: AudioDirector(), lyricsService: NoLyrics(), sources: MusicSources(service),
            forceAgentOverride: LocalHeuristicAgent(), systemVoice: voice, cloudVoice: voice)
        teach(app, steps)
        return (app, service, voice)
    }

    private func teach(_ app: MaiOrchestrator, _ steps: [QueueTool]) {
        app.queueAgent = { _, _, hands in for step in steps { _ = try await hands(step) } }
    }

    private func say(_ words: String, to app: MaiOrchestrator) async {
        app.send(.submitSteering(words))
        await app.waitForCurrentAction()
        await app.waitForOrders()
    }

    // MARK: - How much

    func testAmountsComeFromWhatWasSaid() {
        for (words, said, amount) in [
            ("20", "add 20 more songs", .songs(20)), ("7", "make the queue longer", nil), ("3 hours", "make it 3 hours long", .seconds(10800)), ("another hour", "add another hour", .seconds(3600)),
            ("", "add 20 more songs", .songs(20)), ("50", "I need 50 songs for a birthday party", .songs(50)), ("", "a playlist with thirty rock songs", .songs(30)), ("whole evening", "make me a playlist for the whole evening", .seconds(18000)),
            ("until Saturday 22:15", "we have a wedding on saturday, make me a playlist for the whole evening", .seconds(18000)), ("until 2", "we need more music, the party goes on until 2", .until(.clock(hour: 2, minute: 0, isExact: false))),
            ("double", "double the queue", .times(2)), ("3 timer", "lav en playliste til en fest på 3 timer", .seconds(10800)), ("", "den skal vare to timer i alt", .seconds(7200)), ("", "tilføj 5 sange med gasolin", .songs(5)),
            ("a couple", "add a couple of slow ones at the end", .songs(2)), ("40 minutes", "expand it with some funk", nil), ("4 hours", "a party for about 4 hours", .seconds(14400)), ("", "hele natten", .seconds(21600)),
            ("", "give me like fifteen more of these", nil), ("15", "give me like fifteen more of these", .songs(15)), ("7", "we've got two more hours to go", .seconds(7200)), ("5", "vi kører til skagen, det tager fem timer, fyld køen op", .seconds(18000)), ("", "play some 80s songs", nil), ("", "the top 40 songs", nil), ("", "some twenty one pilots songs", nil), ("", "play jazz", nil)
        ] as [(String, String, Amount?)] { XCTAssertEqual(Amount(words, said: said), amount, "“\(words)” of “\(said)”") }
        XCTAssertEqual(Amount("210 minutes", said: "the drive is 320 kilometres", trusted: true), .seconds(12600), "A large model may do the sums")
        for (said, isMore) in ["add another hour": true, "20 more songs": true, "make it 3 hours long": false, "den skal vare to timer i alt": false, "en time til": true, "the queue should be 50 songs": false] { XCTAssertEqual(Amount.isMore(said), isMore, said) }
    }

    func testOnlySentencesAboutTheQueueGoToTheAgent() {
        for said in ["make the queue longer", "add 20 more songs", "make it longer", "add some funk", "can you extend the playlist", "gør køen længere", "fill it up", "we need more music", "I need 50 songs for a birthday party", "keep the first two and throw out the rest",
                     "a party until 2", "music for a wedding, 5 hours", "lav en playliste til en fest", "double it", "swap the last three for abba", "more", "tilføj 5 sange med gasolin", "keep going until three", "make it 3 hours long", "add another hour", "den skal vare to timer i alt", "it should last three hours", "add ten abba songs", "put three songs by queen up next", "add september by earth wind and fire", "jeg skal bruge 25 julesange til i aften"] { XCTAssertTrue(QueueTool.concerns(said), said) }
        for said in ["play some jazz", "play jazz for 20 minutes", "add this to my liked songs", "play dreams by fleetwood mac", "make a playlist called sunday", "something calm", "more jazz", "more like this", "louder", "one more song", "make it louder", "make it jazz", "keep playing for 25 minutes", "play my mix", "play thriller", "longing for you"] { XCTAssertFalse(QueueTool.concerns(said), said) }
    }

    func testTheAmountComesOutOfTheSentence() {
        for (said, left) in [
            ("make me a playlist for a party tonight, about 4 hours", "make me a playlist for a party tonight"), ("I need 50 songs for a birthday party", "I need songs for a birthday party"), ("a playlist with 30 rock songs", "a playlist with rock songs"),
            ("60 danish songs for a summer party", "danish songs for a summer party"), ("a 6 hour playlist for new year's eve", "a playlist for new year's eve"), ("lav en playliste til en fest på 3 timer", "lav en playliste til en fest"),
            ("jeg skal bruge 25 julesange til i aften", "jeg skal bruge julesange til i aften"), ("make a long playlist for a road trip", "make a playlist for a road trip"), ("disco for the whole evening", "disco"), ("party music until 2", "party music"),
            ("play some disco", "play some disco")
        ] { XCTAssertEqual(Amount.cut(from: said), left, said) }
        XCTAssertEqual(Amount("", said: "jeg skal bruge 25 julesange til i aften"), .songs(25))
        XCTAssertEqual(Amount("", said: "make a long playlist for a road trip"), .seconds(10800))
    }

    func testAPlaceOnlyCountsWhenSomebodyNamedIt() {
        func place(_ place: QueueTool.Place, _ said: String) -> QueueTool.Place? { if case .add(_, _, let place) = QueueTool.add("abba", howMuch: "", place).placed(as: said) { place } else { nil } }
        XCTAssertEqual(place(.spread, "add 10 abba songs"), .end)
        XCTAssertEqual(place(.spread, "throw in some abba in between"), .spread)
        XCTAssertEqual(place(.next, "put three songs by queen up next"), .next)
        XCTAssertEqual(place(.before(7), "add a couple of slow ones at the end"), .end)
        XCTAssertEqual(place(.before(7), "put waterloo right before the last song"), .before(7))
        XCTAssertEqual(QueueTool.add("occasion: trip to skagen", howMuch: "", .end).placed(as: "x"), .add("trip to skagen", howMuch: "", .end))
    }

    func testATimeIsSaidLikeATime() {
        XCTAssertEqual(DJLine.ending(.clock(hour: 2, minute: 5, isExact: true)), "I’ll stop at 2:05.")
        XCTAssertEqual(DJLine.whole(.until(.clock(hour: 23, minute: 30, isExact: true))), "enough until 23:30")
    }

    func testOneSongIsNotOneSongs() {
        XCTAssertEqual([1, 2].map { DJLine.size(.songs($0)) }, ["One song of it.", "2 songs of it."])
    }

    func testEmptyQueueHasNoLastSong() {
        XCTAssertNil(QueueTool.places(in: "the last song", among: []))
        XCTAssertNil(QueueTool.places(in: "next two", among: []))
    }

    func testAnOrderKnowsWhatIsMissing() {
        let waiting = songs(7, "Waiting")
        XCTAssertEqual(SetOrder("same", nil).missing, 12)
        XCTAssertEqual(SetOrder("same", .songs(20)).missing, 20)
        XCTAssertEqual(SetOrder("same", .songs(20), onTopOf: waiting).missing, 13)
        XCTAssertEqual(SetOrder("same", .times(2), onTopOf: waiting).missing, 7)
        XCTAssertEqual(SetOrder("same", .seconds(3600)).missing, 17)
        XCTAssertEqual(SetOrder("same", .seconds(600), onTopOf: waiting).missing, 0)
        var order = SetOrder("same", .seconds(3600))
        XCTAssertEqual(order.take(songs(40, "Long")).count, 18, "Shorter ones make it one more")
        XCTAssertEqual(order.missing, 0)
        XCTAssertEqual(SetOrder.length(of: songs(18, "Long")), 3609, accuracy: 1)
    }

    // MARK: - The whole app

    func testMoreSongsComeBehindWhatWaits() async throws {
        let (app, service, voice) = await makeApp()
        await say("play party music", to: app)
        let song = try XCTUnwrap(app.currentTrack), before = app.upcomingQueue
        XCTAssertEqual(before.count, 9)
        teach(app, [.add("same", howMuch: "20", .end)])
        await say("add 20 more songs", to: app)
        XCTAssertEqual(app.currentTrack, song, "The song goes on")
        XCTAssertEqual(app.upcomingQueue.count, 29)
        XCTAssertEqual(Array(app.upcomingQueue.prefix(9)), before)
        XCTAssertEqual(Set(app.upcomingQueue.map(\.id)).count, 29, "Nothing twice")
        XCTAssertNil(app.stopsAt)
        let sets = await service.sets.count, said = await voice.said
        XCTAssertEqual(sets, 1, "Nothing starts over")
        XCTAssertEqual(said.last, "Okay, 20 more.")
        await say("never mind", to: app)
        XCTAssertEqual(app.upcomingQueue, before)
        XCTAssertEqual(app.currentTrack, song)
    }

    func testASetIsAsLongAsTheySay() async throws {
        let (app, _, voice) = await makeApp([.play("party", howMuch: "4 hours")])
        await say("make me a playlist for a party tonight, about 4 hours", to: app)
        XCTAssertEqual(SetOrder.length(of: [try XCTUnwrap(app.currentTrack)] + app.upcomingQueue), 4 * 3600, accuracy: 220)
        XCTAssertNil(app.stopsAt, "A party doesn't end because the list does")
        let said = await voice.said.last ?? ""
        XCTAssertTrue(said.contains("4 hours of it."), said)
    }

    func testAWholeLengthCountsWhatIsThere() async {
        let (app, _, _) = await makeApp()
        await say("play party music", to: app)
        teach(app, [.add("same", howMuch: "2 hours", .end)])
        await say("make it 2 hours long", to: app)
        XCTAssertEqual(SetOrder.length(of: app.upcomingQueue), 2 * 3600, accuracy: 320)
        teach(app, [.add("same", howMuch: "another hour", .end)])
        await say("add another hour", to: app)
        XCTAssertEqual(SetOrder.length(of: app.upcomingQueue), 3 * 3600, accuracy: 440)
        XCTAssertNil(app.stopsAt)
        teach(app, [.add("same", howMuch: "1 hour", .end)])
        await say("make the queue 1 hour long", to: app)
        XCTAssertEqual(SetOrder.length(of: app.upcomingQueue), 3600, accuracy: 320, "It can be too long as well")
    }

    func testSomebodyElsesSongsGoWhereTheyShould() async {
        let (app, _, voice) = await makeApp()
        await say("play party music", to: app)
        let before = app.upcomingQueue
        guard before.count == 9 else { return XCTFail("\(before.count) songs") }
        teach(app, [.add("abba", howMuch: "10", .end)])
        await say("add 10 abba songs", to: app)
        XCTAssertEqual(app.upcomingQueue.suffix(10).map(\.artist), Array(repeating: "ABBA", count: 10))
        XCTAssertEqual(Array(app.upcomingQueue.prefix(9)), before)
        var said = await voice.said.last
        XCTAssertEqual(said, "Okay, 10 by ABBA after that.")
        teach(app, [.remove([1, 3]), .add("abba", howMuch: "2", .next)])
        await say("swap the first and the third in the queue for 2 abba songs", to: app)
        XCTAssertEqual(app.upcomingQueue.prefix(2).map(\.artist), ["ABBA", "ABBA"])
        XCTAssertFalse(app.upcomingQueue.contains(before[0]))
        XCTAssertFalse(app.upcomingQueue.contains(before[2]))
        said = await voice.said.last
        XCTAssertEqual(said, "Okay, Confetti 1 and Confetti 3 are out, and 2 by ABBA in their place.")
    }

    func testASwapIsOneForOne() async {
        let (app, _, voice) = await makeApp()
        await say("play party music", to: app)
        let before = app.upcomingQueue
        teach(app, [.remove([1, 2]), .add("abba", howMuch: "", .end)])
        await say("swap the last three for abba", to: app)
        XCTAssertEqual(Array(app.upcomingQueue.prefix(6)), Array(before.prefix(6)))
        XCTAssertEqual(app.upcomingQueue.dropFirst(6).map(\.artist), ["ABBA", "ABBA", "ABBA"])
        let said = await voice.said.last
        XCTAssertEqual(said, "Okay, 3 songs are out, and 3 by ABBA in their place.")
    }

    func testAModelThatStartsAtTheWrongEndStillSwaps() async throws {
        let (app, _, _) = await makeApp()
        await say("play party music", to: app)
        let before = app.upcomingQueue
        guard before.count == 9 else { return XCTFail("\(before.count) songs") }
        teach(app, [.add("abba", howMuch: "", .end), .remove([5])])
        await say("replace \(before[2].title) with something by abba", to: app)
        XCTAssertEqual(app.upcomingQueue.count, 9)
        XCTAssertEqual(app.upcomingQueue[2].artist, "ABBA")
        // And “too much of somebody” asks for nobody else.
        let queue = app.upcomingQueue
        teach(app, [.add("same", howMuch: "", .end)])
        await say("there's too much abba in the queue", to: app)
        XCTAssertEqual(app.upcomingQueue.map(\.id), queue.filter { $0.artist != "ABBA" }.map(\.id))
    }

    func testASmallModelCannotDoWhatNobodyAskedFor() async {
        let (app, service, _) = await makeApp()
        await say("play party music", to: app)
        let before = app.upcomingQueue, song = app.currentTrack
        teach(app, [.add("same", howMuch: "5", .end), .play("techno", howMuch: ""), .player("stop in 30 minutes"), .play("polka", howMuch: ""), .remove([1])])
        await say("add 5 more songs to the queue", to: app)
        XCTAssertEqual(app.currentTrack, song)
        XCTAssertEqual(app.upcomingQueue.count, before.count + 5)
        XCTAssertNil(app.stopsAt)
        let sets = await service.sets.count
        XCTAssertEqual(sets, 1)
    }

    /// “Add more songs”, and the model says disco, because that's what is on.
    func testWhatNobodySaidIsMoreOfTheSame() async {
        let (app, service, _) = await makeApp()
        await service.list(songs(30, "Glitter"), as: "disco")
        await say("play party music", to: app)
        app.queueAgent = { _, _, hands in while true { _ = try await hands(.add("disco", howMuch: "7", .end)) } }
        await say("add more songs to the queue", to: app)
        XCTAssertEqual(app.upcomingQueue.count, 21, "And saying it again ends it")
        XCTAssertFalse(app.upcomingQueue.contains { $0.title.hasPrefix("Glitter") })
    }

    /// Apple's model takes Chic out, and then wants an hour of Chic.
    func testWhoeverWasThrownOutDoesNotComeBackAsMore() async {
        let (app, _, _) = await makeApp()
        await say("play party music", to: app)
        guard let guest = app.upcomingQueue.first(where: { $0.leadArtist != app.currentTrack?.leadArtist })?.leadArtist else { return XCTFail("Nobody there") }
        let before = app.upcomingQueue.count
        teach(app, [.remove([1]), .add(guest, howMuch: "1 hour", .end)])
        await say("\(guest) out of the queue please, plus another hour of music", to: app)
        XCTAssertFalse(app.upcomingQueue.contains { $0.leadArtist == guest })
        XCTAssertGreaterThan(app.upcomingQueue.count, before + 12)
    }

    /// “Extend the playlist”, and the model does it four times with other words.
    func testMoreOfTheSameComesOnce() async {
        let (app, _, _) = await makeApp()
        await say("play party music", to: app)
        let before = app.upcomingQueue.count
        teach(app, [.add("same", howMuch: "", .end), .add("party", howMuch: "more", .end), .add("more songs", howMuch: "a few", .next)])
        await say("can you extend the playlist", to: app)
        XCTAssertEqual(app.upcomingQueue.count, before + 12)
    }

    func testTheSongThatPlaysCanBeReplaced() async throws {
        let (app, _, _) = await makeApp()
        await say("play party music", to: app)
        let song = try XCTUnwrap(app.currentTrack), before = app.upcomingQueue
        teach(app, [.remove([3]), .add("abba", howMuch: "", .end)])
        await say("replace \(song.title) with something by abba", to: app)
        XCTAssertEqual(app.currentTrack?.artist, "ABBA")
        XCTAssertEqual(app.upcomingQueue.prefix(before.count).map(\.id), before.map(\.id), "And nothing else is gone")
    }

    /// Another song by the same artist is what they asked for, and not more of the same.
    func testASongCanBeSwappedForAnotherByTheSameArtist() async throws {
        let (app, _, _) = await makeApp()
        await say("play party music", to: app)
        teach(app, [.add("abba", howMuch: "2", .next)])
        await say("add 2 abba songs next", to: app)
        let song = app.upcomingQueue[0]
        teach(app, [.remove([1]), .add("Fernando 25 by ABBA", howMuch: "1", .next)])
        await say("replace \(song.title) with Fernando 25 by ABBA", to: app)
        XCTAssertEqual(app.upcomingQueue.first?.title, "Fernando 25")
        // And while one of theirs plays, too. ABBA aren't thrown out for it.
        await say("play abba", to: app)
        let other = app.currentTrack?.title == "Fernando 27" ? "Fernando 28" : "Fernando 27", on = try XCTUnwrap(app.currentTrack?.title)
        teach(app, [.remove([1]), .add("\(other) by ABBA", howMuch: "", .end)])
        await say("replace \(on) with \(other) by ABBA", to: app)
        XCTAssertEqual(app.currentTrack?.title, other)
        teach(app, [.add("abba", howMuch: "3", .end)])
        await say("add 3 abba songs at the end", to: app)
        XCTAssertEqual(app.upcomingQueue.suffix(3).map(\.artist), ["ABBA", "ABBA", "ABBA"])
    }

    func testNothingGoesWhenNothingComesInForIt() async throws {
        let (app, _, voice) = await makeApp()
        await say("play party music", to: app)
        let song = try XCTUnwrap(app.currentTrack), before = app.upcomingQueue
        for gone in [song, before[2]] {
            teach(app, [.remove([1]), .add("Zzyzx Qwerty by Nobody Known", howMuch: "", .end)])
            await say("replace \(gone.title) with Zzyzx Qwerty by Nobody Known", to: app)
            XCTAssertEqual(app.currentTrack, song)
            XCTAssertEqual(app.upcomingQueue.prefix(before.count).map(\.id), before.map(\.id))
            let said = await voice.said.last
            XCTAssertEqual(said, "I couldn’t find that, so \(gone.plainTitle) stays.")
        }
    }

    func testWhoLeavesAndWhoComes() {
        let chic = [Track.fixture(id: "1", title: "Good Times", artist: "Chic"), .fixture(id: "2", title: "Le Freak", artist: "Chic")]
        for (said, artist) in [("take chic out", "Chic"), ("swap chic for some abba", "Chic"), ("byt chic ud med abba", "Chic"), ("replace le freak with something by chic", nil), ("swap le freak for another chic song", nil), ("take le freak by chic out", nil)] {
            XCTAssertEqual(QueueTool.artist(leavingIn: said, with: said.contains("freak") ? [chic[1]] : chic), artist, said)
        }
        let queue = chic + [.fixture(id: "3", title: "Waterloo", artist: "ABBA")]
        XCTAssertEqual(QueueTool.named(in: "swap chic for some abba", among: queue).map(\.artist), ["Chic", "Chic"], "ABBA are who comes")
    }

    func testSomebodyCalledByNameIsFoundWithoutTheModel() async {
        let queue = [("Good Times", "Chic"), ("Hot Stuff", "Donna Summer"), ("Rasputin", "Boney M."), ("Bad Girls", "Donna Summer"), ("Le Freak", "Chic")].map { Track.fixture(id: $0, title: $0, artist: $1) }
        for (said, gone) in [("take chic out", ["Good Times", "Le Freak"]), ("there's too much donna summer in there", ["Hot Stuff", "Bad Girls"]), ("smid boney m ud", ["Rasputin"]), ("replace bad girls with something by whitney houston", ["Bad Girls"]),
                             ("swap donna summer with some abba", ["Hot Stuff", "Bad Girls"]), ("keep the first two and throw out the rest", []), ("clear everything after rasputin", []), ("remove the slow ones", [])] {
            XCTAssertEqual(QueueTool.named(in: said, among: queue).map(\.title), gone, said)
        }
        for (said, places) in [("remove the last three songs", [3, 4, 5]), ("keep the first two and throw out the rest", [3, 4, 5]), ("clear everything after rasputin", [4, 5]), ("swap the first one for abba", [1]), ("remove the slow ones", nil), ("fjern de sidste to", [4, 5])] as [(String, [Int]?)] {
            XCTAssertEqual(QueueTool.places(in: said, among: queue), places, said)
        }
        XCTAssertTrue(QueueTool.wantsLess("take chic out", of: queue))
        XCTAssertTrue(QueueTool.wantsLess("der er for meget donna summer", of: queue))
        XCTAssertFalse(QueueTool.wantsLess("play donna summer", of: queue))
        XCTAssertFalse(QueueTool.wantsLess("take the beatles out", of: queue))
        let (app, _, voice) = await makeApp()
        await say("play party music", to: app)
        guard let guest = app.upcomingQueue.first(where: { $0.leadArtist != app.currentTrack?.leadArtist }) else { return XCTFail("Nobody there") }
        teach(app, [.remove([9])])
        await say("take \(guest.leadArtist) out of the queue", to: app)
        XCTAssertFalse(app.upcomingQueue.contains { $0.leadArtist == guest.leadArtist })
        XCTAssertEqual(app.upcomingQueue.count, 8)
        let said = await voice.said.last ?? ""
        XCTAssertTrue(said.hasSuffix("is out."), said)
    }

    func testAModelLostInThoughtHoldsNobodyUp() async {
        let (app, _, _) = await makeApp()
        await say("play party music", to: app)
        app.queueAgent = { _, _, hands in
            _ = try await hands(.add("same", howMuch: "5", .end))
            try await Task.sleep(for: .seconds(14))
        }
        let began = Date()
        await say("add 5 more songs to the queue", to: app)
        XCTAssertEqual(app.upcomingQueue.count, 14)
        XCTAssertLessThan(Date().timeIntervalSince(began), 6)
    }

    func testWithoutAModelMoreIsStillMore() async {
        let (app, _, voice) = await makeApp()
        await say("play party music", to: app)
        let before = app.upcomingQueue
        app.queueAgent = { _, _, _ in throw URLError(.timedOut) }
        await say("add 20 more songs", to: app)
        XCTAssertEqual(app.upcomingQueue.count, before.count + 20)
        XCTAssertEqual(Array(app.upcomingQueue.prefix(before.count)), before)
        let said = await voice.said.last
        XCTAssertEqual(said, "Okay, 20 more.")
        XCTAssertFalse(QueueTool.onlyWantsMore("more songs by queen"))
        XCTAssertFalse(QueueTool.onlyWantsMore("swap the last three for abba"))
        XCTAssertTrue(QueueTool.onlyWantsMore("gør køen længere"))
    }

    func testEveryEveningKnowsWhatItIsMadeOf() {
        for evening in ["party", "wedding reception", "birthday party", "dansk fest", "road trip", "new year's eve party", "dinner party", "summer bbq", "workout", "rainy day", "christmas songs"] {
            let styles = Occasion.styles(for: evening)
            XCTAssertFalse(styles.isEmpty, evening)
            for style in styles { XCTAssertNotNil(Direction.understand(style).flatMap(\.style), "\(evening): \(style)") }
        }
        XCTAssertFalse(Occasion.isEvent("abba"))
        XCTAssertTrue(Occasion.clashes("How Can You Mend a Broken Heart", with: "wedding party"))
        XCTAssertFalse(Occasion.clashes("How Can You Mend a Broken Heart", with: "party"))
        for said in ["songs for a birthday party", "a retirement party", "musik til en fødselsdag"] { XCTAssertNotNil(Occasion(said), said) }
    }

    func testTheLastSongsArriveWhileTheFirstOnesPlay() async throws {
        let (app, service, _) = await makeApp(party: 14)
        await service.list(songs(90, "Neighbour"), as: "related")
        teach(app, [.play("party", howMuch: "40")])
        app.send(.submitSteering("40 songs for a party"))
        await app.waitForCurrentAction()
        XCTAssertNotNil(app.currentTrack)
        XCTAssertGreaterThan(app.songsToCome, 0, "The rest is on its way")
        await app.waitForOrders()
        XCTAssertEqual(app.upcomingQueue.count, 39)
        XCTAssertEqual(app.songsToCome, 0)
    }

    func testSomethingNewCancelsWhatWasOrdered() async {
        let (app, service, _) = await makeApp(party: 14)
        await service.list(songs(20, "Rainfall"), as: "rainy day")
        teach(app, [.play("party", howMuch: "150")])
        app.send(.submitSteering("150 songs for a party"))
        await app.waitForCurrentAction()
        await say("music for a rainy day", to: app)
        XCTAssertEqual(app.currentTrack?.title.hasPrefix("Rainfall"), true)
        XCTAssertEqual(app.songsToCome, 0)
        XCTAssertFalse(app.upcomingQueue.contains { $0.title.hasPrefix("Confetti") })
    }

    /// ChatGPT knows enough music to choose every song, and the app only looks them up.
    func testALargeModelChoosesTheSongsItself() async throws {
        let (app, service, voice) = await makeApp()
        await service.list([("Dancing Queen", "ABBA"), ("Stand by Me", "Ben E. King"), ("Le Freak", "Chic"), ("September", "Earth, Wind & Fire")].map { title, artist in
            Track(id: title, uri: "ytm:track:" + title, title: title, artist: artist, album: nil, durationSeconds: 240, provider: .youtubeMusic, artworkURL: nil, releaseYear: nil)
        }, as: "real")
        app.trustsQueueAgent = true
        var answers: [String] = []
        app.queueAgent = { _, _, hands in
            let first = try await hands(.put(["Stand by Me by Ben E. King", "Dancing Queen by ABBA", "A Song Nobody Wrote by Nobody"].compactMap { QueueTool.Pick($0) }, .now))
            let second = try await hands(.put(["Le Freak - Chic", "Dancing Queen by ABBA"].compactMap { QueueTool.Pick($0) }, .end))
            await MainActor.run { answers = [first, second] }
        }
        await say("a playlist for my parents' anniversary, you choose", to: app)
        XCTAssertEqual(([app.currentTrack].compactMap(\.self) + app.upcomingQueue).map(\.title), ["Stand by Me", "Dancing Queen", "Le Freak"])
        XCTAssertEqual(answers.first, "Ready, 2 to play. Not found: A Song Nobody Wrote by Nobody. That makes 2 songs, 8 minutes.")
        XCTAssertTrue(answers.last?.hasPrefix("Ready, 1 added.") == true, "\(answers)")
        let said = await voice.said.last ?? ""
        XCTAssertTrue(said.hasPrefix("That’s 3 songs, 12 minutes."), said)
    }

    /// The songs that were left of a party came back after the calm ones that somebody had asked for since.
    func testWhatIsLeftOfAnOldListIsNotForANewWish() async {
        let (app, service, _) = await makeApp()
        await say("play party music", to: app)
        XCTAssertTrue(app.currentTrack?.title.hasPrefix("Confetti") == true)
        let calm = songs(2, "Snow", by: "Ludovico Einaudi")
        await service.list(songs(9, "Quiet", by: "Nils Frahm"), as: "related")
        app.trustsQueueAgent = true
        teach(app, [.put(calm.map { .known($0) }, .now)])
        await say("a playlist that feels like snow", to: app)
        app.startProactiveRefill()
        await app.waitForRefill()
        XCTAssertGreaterThan(app.upcomingQueue.count, 1)
        XCTAssertFalse(app.upcomingQueue.contains { $0.title.hasPrefix("Confetti") }, "\(app.upcomingQueue.map(\.title))")
    }

    func testANameWithANumberIsNoAmount() {
        for name in ["5 Seconds of Summer", "30 Seconds to Mars", "Thirty Seconds to Mars", "10,000 Maniacs", "50 Cent", "7 Years", "7 Years by Lukas Graham", "99 Luftballons", "4 Minutes by Madonna", "twenty one pilots", "twenty one pilots songs"] {
            XCTAssertEqual(Amount.cut(from: name), name)
            XCTAssertNil(Amount(name, said: "play \(name)", trusted: true), name)
        }
        for (words, left) in [("three more songs", "more songs"), ("one song", "song"), ("two hours", ""), ("another hour", ""), ("4 minutes", "")] { XCTAssertEqual(Amount.cut(from: words), left, words) }
        XCTAssertEqual(Amount("three more songs", said: "add three more songs", trusted: true), .songs(3))
        // Apple's model copies any number it sees.
        for (number, said) in [("5", "add 5 Seconds of Summer"), ("50", "add some 50 cent")] { XCTAssertNil(Amount(number, said: said), said) }
        XCTAssertEqual(Amount("5", said: "add 5 songs by 50 Cent"), .songs(5))
        XCTAssertGreaterThan(SongRequest.likeness("30 Seconds to Mars", "Thirty Seconds to Mars"), 0.95)
        XCTAssertLessThan(SongRequest.likeness("30 Seconds to Mars", "Five Seconds to Mars"), 0.9)
    }

    /// A model counts in seconds. “3600 seconds” once added a song called Seconds.
    func testAModelsSecondsAreALengthAndNoTitle() {
        for (words, left) in [("3600 seconds", ""), ("3600 seconds of soul", "soul"), ("soul for 1800 seconds", "soul"), ("songs from 1984", "songs from 1984")] {
            XCTAssertEqual(Amount.cut(from: words), left, words)
        }
        XCTAssertEqual(Amount("3600 seconds", said: "en time mere", trusted: true), .seconds(3600))
    }

    func testChatGPTCanKeepWorkingAcrossManyRounds() async throws {
        let openAI = FakeOpenAI.start([.calls([("put_songs", #"{"songs":["Le Freak by Chic","Good Times by Chic"],"place":"now"}"#)])]
            + (1...9).map { .perform(.add, "another hour of soul \($0)") }
            + [.perform(.remove, "last two"), .perform(.remember, "no country for my sister"), .calls([("perform", "{}")]), .says("Done.")])
        let account = ChatGPTAccount.fake(openAI)
        await account.signIn()
        let agent = CloudAPIAgent(apiKeyProvider: { "" }, chatGPT: account, responses: OpenAIResponses(session: openAI.session))
        let context = DJContext(currentTrack: nil, recentQueueHistory: [], taste: TasteMemoryStore(inMemory: true).snapshot(recentFromProvider: [], likedFromProvider: []), currentVibe: .sereneSky, activeDirection: nil, timeOfDayLabel: "evening")
        let tools = DJTools(searchCatalog: { _, _ in [] }, fetchRelated: { _, _ in [] })
        var steps: [QueueTool] = []
        _ = try await agent.work(on: "ten hours for the festival", in: .inMemory(), scene: .init(), context: context, tools: tools) { step in steps.append(step); return "Done." }
        XCTAssertEqual(steps.count, 12)
        XCTAssertEqual(steps.first, .put([.named(title: "Le Freak", artist: "Chic"), .named(title: "Good Times", artist: "Chic")], .now))
        XCTAssertEqual(steps[1], .action(.add, "another hour of soul 1"))
        XCTAssertEqual(Array(steps.suffix(2)), [.action(.remove, "last two"), .action(.remember, "no country for my sister")])
        let last = try XCTUnwrap(openAI.seen("/responses").last?.body?["input"]?.list)
        let outputs = last.filter { $0["type"] == "function_call_output" }.compactMap { $0["output"]?.text }
        XCTAssertEqual(outputs, Array(repeating: "Done.", count: 12) + ["That call needs other arguments."])
    }

    func testWithSpotifyChatGPTSeesNoSongs() async throws {
        let openAI = FakeOpenAI.start([.calls([("songs_from_playlists", #"{"name":"party"}"#)]), .says("Done.")]), account = ChatGPTAccount.fake(openAI)
        await account.signIn()
        let agent = CloudAPIAgent(apiKeyProvider: { "" }, chatGPT: account, terms: { MusicService.spotify.terms }, responses: OpenAIResponses(session: openAI.session))
        let context = DJContext(currentTrack: nil, recentQueueHistory: [], taste: TasteMemoryStore(inMemory: true).snapshot(recentFromProvider: [], likedFromProvider: []), currentVibe: .sereneSky, activeDirection: nil, timeOfDayLabel: "evening")
        let song = Track.fixture(id: "s", title: "Hidden Song", artist: "Hidden Artist", provider: .spotify)
        let tools = DJTools(searchCatalog: { _, _ in [song] }, fetchRelated: { _, _ in [song] }, find: { _ in [song] })
        _ = try await agent.work(on: "make it longer", in: .inMemory(), scene: .init(music: "The queue has 7 songs."), context: context, tools: tools) { _ in "Done." }
        for seen in openAI.seen("/responses") {
            let text = String(decoding: try JSONEncoder().encode(try XCTUnwrap(seen.body)), as: UTF8.self)
            XCTAssertFalse(text.contains("Hidden"))
            XCTAssertFalse(text.contains("Songs from public playlists"), "It isn't even offered")
        }
    }
}
