import struct MusicKit.MusicAuthorization
import struct MusicKit.MusicSubscription
import Synchronization
import XCTest
@testable import Mai

/// Apple Music without Apple: its answers are written here, in Apple's own form, with made-up songs.
@MainActor
final class AppleMusicTests: XCTestCase {
    /// Answers for Apple, and remembers what it was asked.
    private final class Apple: Sendable {
        struct Question: Equatable { let path: String, method: String, body: String }
        private let asked = Mutex<[Question]>([])
        private let answers: @Sendable (String) throws -> String
        var questions: [Question] { asked.withLock { $0 } }
        init(_ answers: @escaping @Sendable (String) throws -> String) { self.answers = answers }
        var catalogue: AppleCatalogue {
            AppleCatalogue { path, method, body in
                let path = path.replacingOccurrences(of: "%5B", with: "[").replacingOccurrences(of: "%5D", with: "]")
                self.asked.withLock { $0.append(Question(path: path, method: method, body: body.map { String(decoding: $0, as: UTF8.self) } ?? "")) }
                return Data(try self.answers(path).utf8)
            }
        }
    }

    private nonisolated static func song(_ id: String, _ title: String, by artists: [String] = ["Somebody"], credit: String? = nil, album: String = "Record", date: String = "1984-01-01", rating: String? = nil, genres: [String] = ["Pop"]) -> String {
        let names = artists.map { #"{"id":"a-\#($0)","type":"artists","attributes":{"name":"\#($0)"}}"# }.joined(separator: ",")
        return #"{"id":"\#(id)","type":"songs","attributes":{"name":"\#(title)","artistName":"\#(credit ?? artists.joined(separator: " & "))","albumName":"\#(album)","genreNames":\#(genres),"#
            + #""durationInMillis":200000,"releaseDate":"\#(date)","hasLyrics":true,"isrc":"X","discNumber":1,"trackNumber":1,"audioTraits":[],"previews":[],\#(rating.map { #""contentRating":"\#($0)","# } ?? "")"#
            + #""url":"https://music.apple.com/song/\#(id)","playParams":{"id":"\#(id)","kind":"song"}},"relationships":{"artists":{"data":[\#(names)]}}}"#
    }
    private nonisolated static func album(_ id: String, _ title: String, by artist: String = "Fleetwood Mac", date: String = "1977-02-04") -> String { #"{"id":"\#(id)","type":"albums","attributes":{"name":"\#(title)","artistName":"\#(artist)","genreNames":["Rock"],"trackCount":11,"isSingle":false,"isComplete":true,"isCompilation":false,"releaseDate":"\#(date)","url":"https://music.apple.com/a"}}"# }
    private nonisolated static func found(_ kind: String, _ items: [String]) -> String { #"{"results":{"\#(kind)":{"data":[\#(items.joined(separator: ","))]}}}"# }
    private nonisolated static func data(_ items: [String]) -> String { #"{"data":[\#(items.joined(separator: ","))]}"# }
    private nonisolated static func list(_ id: String, _ name: String, editorial: Bool = true, songs: [String]? = nil) -> String {
        #"{"id":"\#(id)","type":"playlists","attributes":{"name":"\#(name)","playlistType":"\#(editorial ? "editorial" : "external")","curatorName":"X","lastModifiedDate":"2026-01-01T00:00:00Z","isChart":false,"url":"https://music.apple.com/p","playParams":{"id":"\#(id)","kind":"playlist"}}\#(songs.map { #","relationships":{"tracks":{"data":[\#($0.joined(separator: ","))]}}"# } ?? "")}"#
    }

    // MARK: - The catalogue

    func testASongBecomesTheSameKindOfTrackAsEverywhere() async throws {
        let apple = Apple { _ in Self.found("songs", [Self.song("7", "Shallow", by: ["Lady Gaga", "Bradley Cooper"], album: "Shallow - Single", date: "2018-01-01", rating: "explicit"), #"{"id":"8","type":"songs"}"#, Self.song("9", "Mrs. Robinson", by: ["Simon & Garfunkel"])]) }
        let tracks = try await AppleMusicProvider(catalogue: apple.catalogue, player: SilentJukebox()).searchTracks(query: "shallow, ok?", limit: 5)
        XCTAssertEqual(tracks.map(\.artist), ["Lady Gaga, Bradley Cooper", "Simon & Garfunkel"], "And what nobody can read doesn't spoil the rest")
        let song = try XCTUnwrap(tracks.first)
        XCTAssertEqual([song.id, song.uri, song.title, song.album ?? ""], ["7", "applemusic:song:7", "Shallow", "Shallow"])
        XCTAssertEqual(song.releaseYear, 2018, "Also west of Greenwich")
        XCTAssertEqual([song.isExplicit, tracks.last?.isExplicit], [true, false])
        XCTAssertEqual(song.durationSeconds, 200)
        XCTAssertTrue(song.link?.absoluteString.hasSuffix("/song/7") == true)
        XCTAssertTrue(apple.questions[0].path.hasPrefix("search?term=shallow%2C%20ok%3F&types=songs&limit=5"), apple.questions[0].path)
    }

    /// The quick way isn't written down anywhere, so Juju never depends on it.
    func testWhatAppleRefusesIsAskedTheLongWay() async throws {
        let apple = Apple { path in
            if path.contains("fields[") { throw URLError(.badServerResponse) }
            return Self.found("songs", [Self.song("1", "Hello")])
        }
        let songs = try await apple.catalogue.search("hello", limit: 3)
        XCTAssertEqual(songs.map(\.title), ["Hello"])
        XCTAssertEqual(apple.questions.count, 2)
        XCTAssertFalse(apple.questions[1].path.contains("omit"))
    }

    /// Whatever comes first, Juju takes the record people mean.
    func testARecordIsTheOneThatPeopleMean() async throws {
        for (words, albums, right) in [
            ("Rumours Fleetwood Mac", [Self.album("1", "Rumours (Deluxe Edition)"), Self.album("2", "Rumours")], "2"),
            ("The Wall Pink Floyd", [Self.album("1", "The Wall - Single", by: "Somebody"), Self.album("2", "The Wall (Remastered)", by: "Pink Floyd"), Self.album("3", "The Wall (Live)", by: "Pink Floyd")], "2"),
        ] {
            let apple = Apple { path in path.hasPrefix("search") ? Self.found("albums", albums) : Self.data([Self.song(path, "Song")]) }
            let songs = try await apple.catalogue.album(words)
            XCTAssertTrue(songs.first?.id.rawValue.hasPrefix("albums/\(right)/") == true, "\(words): \(songs.map(\.id))")
        }
    }

    func testTheAnniversaryEditionIsNoNewRecord() async throws {
        let albums = [Self.album("1", "B'Day (20th Anniversary Edition)", by: "Beyoncé", date: "2026-09-04"), Self.album("2", "COWBOY CARTER", by: "Beyoncé", date: "2024-03-29"), Self.album("3", "RENAISSANCE", by: "Beyoncé", date: "2022-07-29")]
        let apple = Apple { path in
            if path.hasPrefix("search") { return #"{"results":{"artists":{"data":[{"id":"b","type":"artists","attributes":{"name":"Beyoncé"}}]}}}"# }
            if path.contains("/view/") { return Self.data(path.contains("full-albums") ? albums : []) }
            if path.hasPrefix("artists/") { return Self.data([#"{"id":"b","type":"artists","attributes":{"name":"Beyoncé"}}"#]) }
            return Self.data([Self.song(path, "Song")])
        }
        for kind in [Release.album, .any] {
            let songs = try await apple.catalogue.latest(by: "Beyoncé", kind)
            XCTAssertTrue(songs.first?.id.rawValue.hasPrefix("albums/2/") == true, "\(kind): \(songs.map(\.id))")
        }
    }

    /// Apple takes a hundred at a time.
    func testNoSongOfALongQueueIsLost() async throws {
        let apple = Apple { path in
            let ids = path.dropFirst("songs?ids=".count).prefix { $0 != "&" }.split(separator: ",")
            XCTAssertLessThanOrEqual(ids.count, 100)
            return Self.data(ids.map { Self.song(String($0), "Song \($0)") })
        }
        let queue = (1...201).map { Track.fixture(id: "\($0)", provider: .appleMusic) }
        let found = try await apple.catalogue.songs(for: queue)
        XCTAssertEqual(found.map(\.song.id.rawValue), queue.map(\.id))
    }

    func testMoreLikeASongIsNotThatSongAgain() async throws {
        func artist(_ id: String, _ name: String, songs: [String], like others: [String] = []) -> String {
            #"{"id":"\#(id)","type":"artists","attributes":{"name":"\#(name)"},"views":{"top-songs":{"data":[\#(songs.joined(separator: ","))]},"similar-artists":{"data":[\#(others.joined(separator: ","))]}}}"#
        }
        let abba = artist("a", "ABBA", songs: [Self.song("1", "Waterloo", by: ["ABBA"]), Self.song("2", "Waterloo (Live)", by: ["ABBA"]), Self.song("3", "Fernando", by: ["ABBA"])],
                          like: [#"{"id":"b","type":"artists","attributes":{"name":"Boney M."}}"#])
        let boney = artist("b", "Boney M.", songs: [Self.song("4", "Daddy Cool", by: ["Boney M."])])
        let apple = Apple { path in
            path.hasPrefix("search") ? Self.found("artists", [#"{"id":"a","type":"artists","attributes":{"name":"ABBA"}}"#]) : Self.data([path.hasPrefix("artists/a") ? abba : boney])
        }
        let songs = try await apple.catalogue.related(to: .fixture(id: "1", title: "Waterloo", artist: "ABBA", provider: .appleMusic), limit: 10)
        XCTAssertEqual(songs.map(\.title), ["Fernando", "Daddy Cool"])
    }

    func testEverybodyWhoWroteASongIsNamed() async throws {
        let song = Self.song("1", "Dancing Queen", by: ["ABBA"]).replacingOccurrences(of: #""hasLyrics":true"#, with: #""hasLyrics":true,"composerName":"Benny Andersson, Björn Ulvaeus & Stig Anderson""#)
        let apple = Apple { path in path.hasPrefix("songs/1") ? Self.data([song]) : Self.found("artists", []) }
        let credits = try await apple.catalogue.credits(for: .fixture(id: "1", title: "Dancing Queen", artist: "ABBA", provider: .appleMusic))
        XCTAssertEqual(credits?.writers, ["Benny Andersson", "Björn Ulvaeus", "Stig Anderson"])
        XCTAssertEqual(credits?.performers, ["ABBA"])
    }

    func testListsGoByTheirNames() {
        func best(_ names: [String], for query: String) -> [String] { ListName.best(names.map { ($0.replacingOccurrences(of: "*", with: ""), $0.hasSuffix("*")) }, for: query, count: 2).map { names[$0.index] + ($0.isExact ? "" : "?") } }
        XCTAssertEqual(best(["Pure Party*", "’90s Dance Party Essentials*", "Party Starters*"], for: "party"), ["Pure Party*", "Party Starters*"])
        XCTAssertEqual(best(["’90s Club Essentials*", "’90s Hits Essentials*"], for: "90s hits"), ["’90s Hits Essentials*", "’90s Club Essentials*?"])
        XCTAssertEqual(best(["’90s Russian Pop Essentials*"], for: "90s pop"), [], "That's another kind of pop")
        XCTAssertEqual(best(["Family Road Trip*", "Road Trip*"], for: "road trip"), ["Road Trip*", "Family Road Trip*?"])
        XCTAssertEqual(best(["James Bond Essentials*"], for: "james bond themes"), ["James Bond Essentials*"])
        XCTAssertEqual(best(["2000s Hard Rock Essentials*", "Rock Hits: 1991*"], for: "hard rock"), ["2000s Hard Rock Essentials*"])
        XCTAssertEqual(best(["Lo-Fi Chill*"], for: "lofi chill"), ["Lo-Fi Chill*"])
        XCTAssertEqual(best(["Party Karaoke"], for: "party"), [])
        XCTAssertEqual(best(["Global Top 100 Songs 2018*", "Top 100: Global*"], for: "top 100 global").first, "Top 100: Global*")
    }

    func testApplesOwnNamesStandInForJujus() async throws {
        let apple = Apple { path in
            if path.hasPrefix("playlists?ids=") { return Self.data([Self.list("p1", "’90s Dance Party Essentials", songs: [Self.song("1", "One"), Self.song("2", "Two")]), Self.list("p2", "Disco Essentials", songs: [Self.song("3", "Three"), Self.song("2", "Two")])]) }
            return Self.found("playlists", path.contains("90s") ? [Self.list("p1", "’90s Dance Party Essentials")] : path.contains("disco") ? [Self.list("p2", "Disco Essentials")] : [])
        }
        let tracks = try await AppleMusicProvider(catalogue: apple.catalogue, player: SilentJukebox()).fetchTopic("wedding party")
        XCTAssertEqual(tracks.map(\.title), ["Two", "One", "Three"], "What both lists have comes first")
        XCTAssertFalse(apple.questions.contains { $0.path.contains("wedding") })
    }

    /// Its search knows the words of songs, so nobody else has to be asked.
    func testALineLeadsToTheOriginalAndNotToACover() throws {
        func original(_ line: String, _ songs: [(String, String)]) -> String? {
            SongClue("what's that song that goes " + line)?.original(in: songs.enumerated().map { .fixture(id: "\($0)", title: $1.0, artist: $1.1, provider: .appleMusic) }).map { "\($0.song.title) – \($0.song.artist)" }
        }
        XCTAssertEqual(original("on a dark desert highway cool wind in my hair", [("Hotel California", "Eve St. Jones"), ("Hotel California (Cover)", "Passenger"), ("Hotel California", "Eagles")]), "Hotel California – Eagles")
        XCTAssertEqual(original("load up on guns bring your friends", [("Load up on Guns, Bring your Friends", "Ben Frost"), ("Smells Like Teen Spirit", "Nirvana"), ("Smells Like Teen Spirit (Remastered)", "Nirvana")]), "Smells Like Teen Spirit – Nirvana")
        XCTAssertEqual(original("glip glop the frandle zorbs", [("Glip Glop", "Nobody"), ("Glip Glop", "Somebody"), ("Zorbulation", "The Frandles"), ("Zorbulation (Live)", "The Frandles")]), "Zorbulation – The Frandles", "Another title than the line was found by its words")
        XCTAssertNil(original("glip glop the frandle zorbs", [("Glip Glop", "Nobody"), ("Zorbulation", "The Frandles")]))
        XCTAssertNil(SongClue("a song that goes well with a rainy evening at home with tea"))
    }

    /// Suspend Apple's first answer until a later request has had its turn.
    private actor FirstAnswer {
        private var pending: CheckedContinuation<Void, Never>?
        private var held = false

        func delay() async -> Bool {
            guard !held else { return false }
            held = true
            await withCheckedContinuation { pending = $0 }
            return true
        }

        func waitUntilAsked() async throws {
            let deadline = ContinuousClock.now + .seconds(3)
            while pending == nil {
                guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
                try await Task.sleep(for: .milliseconds(5))
            }
        }

        func release() {
            pending?.resume()
            pending = nil
        }
    }

    // MARK: - The listener's library

    func testHeartsAndPlaylistsGoToTheLibrary() async throws {
        let apple = Apple { _ in Self.data([Self.song("1", "One")]) }
        let provider = AppleMusicProvider(catalogue: apple.catalogue, player: SilentJukebox()), song = Track.fixture(id: "1", provider: .appleMusic)
        _ = try await provider.setLiked(true, track: song)
        _ = try await provider.setLiked(false, track: song)
        let isSaved = try await provider.savePlaylist("Friday", of: [song])
        XCTAssertTrue(isSaved)
        XCTAssertEqual(apple.questions.map { "\($0.method) \($0.path)" }, ["POST me/favorites?ids[songs]=1", "DELETE me/ratings/songs/1", "POST me/library/playlists"])
        let body = try XCTUnwrap(apple.questions.last?.body)
        XCTAssertTrue(body.contains(#""name":"Friday""#) && (body.contains(#"{"id":"1","type":"songs"}"#) || body.contains(#"{"type":"songs","id":"1"}"#)), body)
    }

    func testTheLibraryIsReadOnceAndAsCatalogueSongs() async throws {
        @Sendable func owned(_ id: String, _ catalogID: String) -> String { #"{"id":"\#(id)","type":"library-songs","attributes":{"playParams":{"id":"\#(id)","kind":"song","catalogId":"\#(catalogID)"}}}"# }
        let apple = Apple { path in
            if path.hasPrefix("me/recent") { return Self.data([Self.song("5", "Lately"), owned("i.x", "6")]) }
            if path.hasPrefix("me/library/playlists?") { return Self.data([Self.list("p.1", "Gym"), Self.list("p.2", "Favourite Songs")]) }
            if path.hasPrefix("me/library/playlists/p.2/") { return Self.data([owned("i.y", "7")]) }
            return Self.data(["5", "6", "7"].filter { path.contains($0) }.map { Self.song($0, "Song \($0)") })
        }
        let provider = AppleMusicProvider(catalogue: apple.catalogue, player: SilentJukebox())
        let library = try await provider.fetchTasteLibrary()
        XCTAssertEqual(library.recent.map(\.id), ["5", "6"])
        XCTAssertEqual(library.liked.map(\.id), ["7"])
        let count = apple.questions.count
        _ = try await provider.fetchTasteLibrary()
        XCTAssertEqual(apple.questions.count, count)

        let account = AppleMusicAccount(gate: .init(permission: { .authorized }), defaults: defaults(), onLeave: provider.forgetLibrary)
        account.leave()
        _ = try await provider.fetchTasteLibrary()
        XCTAssertEqual(apple.questions.count, 2 * count, "After disconnect both lists must be read afresh")
    }

    func testAnOldReadOrHeartCannotChangeTheNextListenersLibrary() async throws {
        for writing in [false, true] {
            let first = FirstAnswer()
            let reads = Mutex(0)
            let catalogue = AppleCatalogue { path, _, _ in
                if path.hasPrefix("me/recent") { reads.withLock { $0 += 1 } }
                if await first.delay() {
                    return Data(Self.data([Self.song("1", "Old")]).utf8)
                }
                let songs = path.hasPrefix("me/library") ? [] : [Self.song("2", "New")]
                return Data(Self.data(songs).utf8)
            }
            let provider = AppleMusicProvider(catalogue: catalogue, player: SilentJukebox())
            let account = AppleMusicAccount(gate: .init(permission: { .authorized }), defaults: defaults(), onLeave: provider.forgetLibrary)
            let old = Task {
                if writing {
                    _ = try await provider.setLiked(true, track: .fixture(id: "1", provider: .appleMusic))
                } else {
                    _ = try await provider.fetchTasteLibrary()
                }
            }
            try await first.waitUntilAsked()
            account.leave()
            let current = try await provider.fetchTasteLibrary()
            XCTAssertEqual(current.recent.map(\.id), ["2"])
            await first.release()
            do {
                try await old.value
                XCTFail("An earlier account's result must not reach the caller")
            } catch is CancellationError {}
            let cached = try await provider.fetchTasteLibrary()
            XCTAssertEqual(cached.recent.map(\.id), ["2"])
            XCTAssertEqual(reads.withLock { $0 }, writing ? 1 : 2, "A late answer must not clear a newer read")
        }
    }

    /// A list made with a heart in between has to have that heart in it.
    func testAFreshHeartIsAmongTheFavourites() async throws {
        let hearts = Mutex(0)
        let apple = Apple { path in
            if path.hasPrefix("me/favorites") { hearts.withLock { $0 += 1 } }
            if path.hasPrefix("me/recent") { return Self.data([]) }
            if path.hasPrefix("me/library/playlists?") { return Self.data([Self.list("p.1", "Favourite Songs")]) }
            return Self.data(hearts.withLock { $0 } > 0 ? [Self.song("1", "One")] : [])
        }
        let provider = AppleMusicProvider(catalogue: apple.catalogue, player: SilentJukebox())
        let before = try await provider.fetchTasteLibrary().liked
        XCTAssertEqual(before, [])
        _ = try await provider.setLiked(true, track: .fixture(id: "1", provider: .appleMusic))
        let after = try await provider.fetchTasteLibrary().liked
        XCTAssertEqual(after.map(\.title), ["One"])
    }

    // MARK: - The player

    /// Apple's player goes on saying for a moment what was true before an order.
    private final class LateJukebox: Jukebox {
        private let real = SilentJukebox()
        private var before: (song: String?, isPlaying: Bool)?
        var onChange: (() -> Void)? { get { real.onChange } set { real.onChange = newValue } }
        var song: String? { before.map(\.song) ?? real.song }
        var isPlaying: Bool { before?.isPlaying ?? real.isPlaying }
        var time: Double { get { real.time } set { real.time = newValue } }
        func fallBehind() { before = (real.song, real.isPlaying) }
        func catchUp() { before = nil }
        func load(_ tracks: [Track]) async throws -> [Track] { tracks }
        func play(_ tracks: [Track], from seconds: Double) async throws { try await real.play(tracks, from: seconds) }
        func lineUp(_ tracks: [Track], after song: Track) async throws -> [Track] { try await real.lineUp(tracks, after: song) }
        func skip() async throws { try await real.skip() }
        func pause() { real.pause() }
        func resume() async throws { try await real.resume() }
        func stop() { real.stop() }
        func repeatSong(_ isOn: Bool) { real.repeatSong(isOn) }
        func setPrivate(_ isPrivate: Bool) { real.setPrivate(isPrivate) }
    }

    func testAnOrderCountsBeforeApplesPlayerGetsThere() async throws {
        let player = LateJukebox(), provider = AppleMusicProvider(catalogue: Apple { _ in Self.data([]) }.catalogue, player: player)
        let songs = ["1", "2", "3"].map { Track.fixture(id: $0, title: "Song \($0)", provider: .appleMusic) }
        func check(_ title: String, _ isPlaying: Bool, _ order: String) async throws {
            for isLate in [true, false] {
                if !isLate { player.catchUp() }
                let now = try await provider.currentPlayback()
                XCTAssertEqual(now.currentTrack?.title, title, "\(order), late: \(isLate)")
                XCTAssertEqual(now.isPlaying, isPlaying, "\(order), late: \(isLate)")
            }
            player.fallBehind()
        }
        try await provider.playSet(tracks: [songs[0]])
        try await check("Song 1", true, "play")
        try await provider.pause()
        try await check("Song 1", false, "pause")
        try await provider.resume()
        try await check("Song 1", true, "resume")
        try await provider.playSet(tracks: Array(songs[1...]))
        try await check("Song 2", true, "another set")
        _ = await provider.advance(to: songs[2])
        try await check("Song 3", true, "skip")
    }

    // MARK: - The account

    private func defaults() -> UserDefaults { UserDefaults(suiteName: "mai.apple.\(UUID().uuidString)")! }

    private func account(_ initial: MusicAuthorization.Status = .notDetermined, says answer: MusicAuthorization.Status = .authorized, canPlay: Bool = true, canSubscribe: Bool = false, trouble: (any Error)? = nil, defaults: UserDefaults? = nil) -> AppleMusicAccount {
        let permission = Mutex(initial)
        return AppleMusicAccount(gate: .init(permission: { permission.withLock { $0 } }, ask: {
            permission.withLock { $0 = answer }
            return answer
        }, subscription: { if let trouble { throw trouble }; return (canPlay, canSubscribe) }), defaults: defaults ?? self.defaults())
    }

    func testTheFirstSongAsksForPermission() async {
        let account = account()
        XCTAssertEqual(account.status.health, .open)
        let isReadyInAPocket = await account.isReady(onScreen: false)
        XCTAssertFalse(isReadyInAPocket, "Nobody could answer")
        let isReady = await account.isReady(onScreen: true)
        XCTAssertTrue(isReady)
        XCTAssertTrue(account.status.isReady)
        account.leave()
        XCTAssertFalse(account.status.isReady)
    }

    func testEveryObstacleSaysWhatToDo() async {
        for (account, step) in [(account(says: .denied), "Open Settings"), (account(canPlay: false, canSubscribe: true), "See Apple’s offer"), (account(trouble: MusicSubscription.Error.privacyAcknowledgementRequired), "Open Music"), (account(says: .restricted), nil), (account(trouble: MusicSubscription.Error.permissionDenied), "Open Settings"), (account(trouble: URLError(.timedOut)), "Try again")] {
            let isReady = await account.connect(), status = account.status
            XCTAssertFalse(isReady)
            XCTAssertEqual(status.health, .trouble)
            XCTAssertEqual(status.step?.title, step)
            XCTAssertFalse(status.headline.isEmpty || status.advice.isEmpty || status.text.isEmpty)
        }
    }

    func testWhatWorkedOnceIsTakenToWork() async {
        let defaults = defaults(), first = account(defaults: defaults)
        _ = await first.connect()
        let next = account(.authorized, trouble: URLError(.timedOut), defaults: defaults)
        XCTAssertTrue(next.status.isReady)
        await next.refresh()
        XCTAssertTrue(next.status.isReady, "A hiccup stops nobody")
        XCTAssertFalse(account(.denied, defaults: defaults).status.isReady)
    }

    func testTheFirstPlayRechecksASubscriptionFromAnotherLaunch() async {
        let defaults = defaults()
        _ = await account(defaults: defaults).connect()
        let next = account(.authorized, canPlay: false, canSubscribe: true, defaults: defaults)
        let allowed = await next.isReady(onScreen: true)
        XCTAssertFalse(allowed)
        XCTAssertEqual(next.stage, .noSubscription(canSubscribe: true))
    }

    func testSettingsCanFinishConnectingWithoutAskingAgain() async {
        let permission = Mutex(MusicAuthorization.Status.notDetermined)
        let defaults = defaults()
        let account = AppleMusicAccount(gate: .init(permission: { permission.withLock { $0 } }, ask: {
            permission.withLock { $0 = .denied }
            return .denied
        }, subscription: { (true, false) }), defaults: defaults)
        let connected = await account.connect()
        XCTAssertFalse(connected)
        XCTAssertEqual(account.stage, .refused)
        permission.withLock { $0 = .authorized }
        await account.refresh()
        XCTAssertTrue(account.status.isReady)
        permission.withLock { $0 = .restricted }
        let allowed = await account.isReady(onScreen: false)
        XCTAssertFalse(allowed)
        XCTAssertEqual(account.stage, .restricted)
        permission.withLock { $0 = .authorized }
        await account.refresh()
        XCTAssertTrue(account.status.isReady)
        account.leave()
        await account.refresh()
        XCTAssertEqual(account.stage, .unasked)
        let reopened = self.account(.authorized, defaults: defaults)
        await reopened.refresh()
        XCTAssertEqual(reopened.stage, .unasked, "Permission alone can't reconnect a listener who left")
    }

    func testOnlyConnectBringsBackAListenerWhoLeft() async {
        let reads = Mutex(0), defaults = defaults()
        let gate = AppleMusicAccount.Gate(permission: { .authorized }, subscription: {
            reads.withLock { $0 += 1 }
            return (true, false)
        })
        let first = AppleMusicAccount(gate: gate, defaults: defaults)
        _ = await first.connect()
        first.leave()
        let reopened = AppleMusicAccount(gate: gate, defaults: defaults)
        for account in [first, reopened] {
            for onScreen in [true, false, true] {
                await account.refresh()
                let ready = await account.isReady(onScreen: onScreen)
                XCTAssertFalse(ready)
                XCTAssertEqual(account.stage, .unasked)
            }
        }
        XCTAssertEqual(reads.withLock { $0 }, 1, "Nobody asked to connect again")
        XCTAssertEqual(account(.denied, defaults: defaults).stage, .unasked, "Whoever left has no trouble with it, whatever iOS allows")
        let connected = await reopened.connect()
        XCTAssertTrue(connected)
        XCTAssertTrue(AppleMusicAccount(gate: gate, defaults: defaults).status.isReady)
    }

    func testRestrictedOrDeniedAtLaunchNeverPrompts() async {
        for permission in [MusicAuthorization.Status.restricted, .denied] {
            let account = AppleMusicAccount(gate: .init(permission: { permission }, ask: {
                XCTFail("iOS already decided")
                return .authorized
            }, subscription: { XCTFail("Permission comes first"); return (true, false) }), defaults: defaults())
            XCTAssertEqual(account.stage, permission == .restricted ? .restricted : .refused)
            let ready = await account.isReady(onScreen: true)
            XCTAssertFalse(ready)
        }
    }

    func testRetryAfterAnOutageAndReturningFromAnOffer() async {
        let defaults = defaults()
        let attempts = Mutex(0)
        let gate = AppleMusicAccount.Gate(permission: { .authorized }, ask: {
            XCTFail("Retrying a subscription check doesn't ask for permission")
            return .denied
        }, subscription: {
            let attempt = attempts.withLock { $0 += 1; return $0 }
            if attempt == 1 { throw URLError(.notConnectedToInternet) }
            return (attempt >= 3, true)
        })
        let first = AppleMusicAccount(gate: gate, defaults: defaults)
        let connected = await first.connect()
        XCTAssertFalse(connected)
        XCTAssertEqual(first.status.step, .connect("Try again"))
        let retried = await first.connect()
        XCTAssertFalse(retried)
        XCTAssertEqual(first.stage, .noSubscription(canSubscribe: true))
        let reopened = AppleMusicAccount(gate: gate, defaults: defaults)
        XCTAssertFalse(reopened.status.isReady, "Only a working subscription gets the fast start")
        await reopened.refresh()
        XCTAssertTrue(reopened.status.isReady)
        XCTAssertEqual(attempts.withLock { $0 }, 3)
    }

    func testLeavingDuringThePermissionSheetDoesNotReadTheSubscription() async throws {
        let first = FirstAnswer(), defaults = defaults()
        let account = AppleMusicAccount(gate: .init(permission: { .notDetermined }, ask: {
            _ = await first.delay()
            return .authorized
        }, subscription: { XCTFail("Disconnected before Apple answered"); return (true, false) }), defaults: defaults)
        let attempt = Task { await account.connect() }
        try await first.waitUntilAsked()
        XCTAssertTrue(account.status.isBusy)
        account.leave()
        await first.release()
        let connected = await attempt.value
        XCTAssertFalse(connected)
        XCTAssertEqual(account.stage, .unasked)
        XCTAssertFalse(self.account(.authorized, defaults: defaults).status.isReady)
    }

    /// The subscription is still being checked when somebody changes their mind.
    func testWhoLeavesDuringTheFirstCheckStaysAway() async throws {
        let first = FirstAnswer(), defaults = defaults()
        let account = AppleMusicAccount(gate: .init(permission: { .authorized }, subscription: {
            _ = await first.delay()
            return (true, false)
        }), defaults: defaults)
        let attempt = Task { await account.connect() }
        try await first.waitUntilAsked()
        account.leave()
        await first.release()
        let connected = await attempt.value
        XCTAssertFalse(connected)
        XCTAssertEqual(account.stage, .unasked)
        for later in [account, self.account(.authorized, defaults: defaults)] {
            let isReady = await later.isReady(onScreen: true)
            XCTAssertFalse(isReady, "The next song may not connect them again, in this launch or the next")
        }
    }

    func testRevocationWhileTheSubscriptionCheckIsRunningWins() async throws {
        let first = FirstAnswer()
        let permission = Mutex(MusicAuthorization.Status.authorized)
        let account = AppleMusicAccount(gate: .init(permission: { permission.withLock { $0 } }, subscription: {
            _ = await first.delay()
            return (true, false)
        }), defaults: defaults())
        let attempt = Task { await account.connect() }
        try await first.waitUntilAsked()
        permission.withLock { $0 = .denied }
        await first.release()
        let connected = await attempt.value
        XCTAssertFalse(connected)
        XCTAssertEqual(account.stage, .refused)
    }

    func testALateRefreshCannotOverruleANewConnection() async throws {
        let first = FirstAnswer(), defaults = defaults()
        _ = await account(defaults: defaults).connect()
        let account = AppleMusicAccount(gate: .init(permission: { .authorized }, subscription: {
            if await first.delay() { return (false, true) }
            return (true, false)
        }), defaults: defaults)
        let refresh = Task { await account.refresh() }
        try await first.waitUntilAsked()
        let connected = await account.connect()
        XCTAssertTrue(connected)
        await first.release()
        await refresh.value
        XCTAssertEqual(account.stage, .ready)
        XCTAssertTrue(self.account(.authorized, defaults: defaults).status.isReady)
    }

    /// Starts requests while Apple is still thinking, and returns once they wait.
    private func requests(to account: AppleMusicAccount) async -> [Task<Bool, Never>] {
        let started = expectation(description: "Everybody asked")
        started.expectedFulfillmentCount = 3
        let requests = [
            Task { started.fulfill(); return await account.isReady(onScreen: true) },
            Task { started.fulfill(); return await account.isReady(onScreen: false) },
            Task { started.fulfill(); return await account.connect() }
        ]
        await fulfillment(of: [started], timeout: 3)
        return requests
    }

    func testEverybodyWaitsForTheSameConnection() async throws {
        let first = FirstAnswer(), prompts = Mutex(0), reads = Mutex(0)
        let permission = Mutex(MusicAuthorization.Status.notDetermined)
        let account = AppleMusicAccount(gate: .init(permission: { permission.withLock { $0 } }, ask: {
            prompts.withLock { $0 += 1 }
            _ = await first.delay()
            permission.withLock { $0 = .authorized }
            return .authorized
        }, subscription: { reads.withLock { $0 += 1 }; return (true, false) }), defaults: defaults())
        let attempt = Task { await account.connect() }
        try await first.waitUntilAsked()
        let others = await requests(to: account)
        await account.refresh()
        XCTAssertEqual(account.stage, .asking, "Coming back to the foreground doesn't take over")
        await first.release()
        for request in [attempt] + others {
            let ready = await request.value
            XCTAssertTrue(ready)
        }
        XCTAssertEqual(prompts.withLock { $0 }, 1)
        XCTAssertEqual(reads.withLock { $0 }, 1)
    }

    func testLeavingOrRevokingEndsItForEverybodyWhoWaits() async throws {
        for leaves in [true, false] {
            let first = FirstAnswer(), permission = Mutex(MusicAuthorization.Status.authorized), defaults = defaults()
            let account = AppleMusicAccount(gate: .init(permission: { permission.withLock { $0 } }, subscription: {
                _ = await first.delay()
                return (true, false)
            }), defaults: defaults)
            // Somebody who left before and connects again can still be refused meanwhile.
            account.leave()
            let attempt = Task { await account.connect() }
            try await first.waitUntilAsked()
            let others = await requests(to: account)
            if leaves {
                account.leave()
            } else {
                permission.withLock { $0 = .denied }
                await account.refresh()
            }
            let end: AppleMusicAccount.Stage = leaves ? .unasked : .refused
            XCTAssertEqual(account.stage, end)
            await first.release()
            for request in [attempt] + others {
                let ready = await request.value
                XCTAssertFalse(ready)
            }
            XCTAssertEqual(account.stage, end)
            XCTAssertFalse(self.account(.authorized, defaults: defaults).status.isReady, "Nor after the next launch")
        }
    }

    /// Apple said yes, and whoever asked hasn't heard it yet.
    func testLeavingRightAfterApplesAnswerStillCounts() async throws {
        let first = FirstAnswer()
        let account = AppleMusicAccount(gate: .init(permission: { .authorized }, subscription: {
            _ = await first.delay()
            return (true, false)
        }), defaults: defaults())
        let attempt = Task { await account.connect() }
        try await first.waitUntilAsked()
        withObservationTracking { _ = account.stage } onChange: { Task { @MainActor in account.leave() } }
        await first.release()
        let connected = await attempt.value
        XCTAssertFalse(connected, "Or the song would start after all")
        XCTAssertEqual(account.stage, .unasked)
    }

    func testANewConnectionDoesNotWaitForTheOneThatWasLeft() async throws {
        let first = FirstAnswer()
        let account = AppleMusicAccount(gate: .init(permission: { .authorized }, subscription: {
            if await first.delay() { return (false, true) }
            return (true, false)
        }), defaults: defaults())
        let old = Task { await account.connect() }
        try await first.waitUntilAsked()
        account.leave()
        let connected = await account.connect()
        XCTAssertTrue(connected)
        await first.release()
        let oldAnswer = await old.value
        XCTAssertFalse(oldAnswer)
        XCTAssertEqual(account.stage, .ready)
    }

    // MARK: - The whole app

    private actor Voice: VoiceOutputEngine {
        private(set) var said: [String] = []
        private(set) var playedMeanwhile = false
        private var jukebox: SilentJukebox?
        func listen(to jukebox: SilentJukebox) { self.jukebox = jukebox }
        func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws {
            said.append(text)
            if let jukebox, await jukebox.isPlaying { playedMeanwhile = true }
        }
        func stopSpeaking() async {}
    }
    private struct NoLyrics: LyricsProviding { func lyrics(for track: Track) async -> TrackLyrics { TrackLyrics(syncedLines: [], plainLines: [], isInstrumental: false) } }

    private func makeApp(_ apple: Apple) async -> (MaiOrchestrator, SilentJukebox, Voice) {
        let settings = AppSettings(defaults: defaults(), useKeychain: false), jukebox = SilentJukebox(), voice = Voice()
        settings.musicProvider = .appleMusic
        await voice.listen(to: jukebox)
        let app = MaiOrchestrator(settings: settings, memory: TasteMemoryStore(inMemory: true), audioDirector: AudioDirector(), lyricsService: NoLyrics(),
                                  sources: MusicSources([.appleMusic: AppleMusicProvider(catalogue: apple.catalogue, player: jukebox)], accounts: [.appleMusic: account()]),
                                  forceAgentOverride: LocalHeuristicAgent(), systemVoice: voice, cloudVoice: voice)
        app.send(.scenePhaseChanged(.active))
        return (app, jukebox, voice)
    }

    private func say(_ words: String, to app: MaiOrchestrator) async {
        app.send(.submitSteering(words))
        await app.waitForCurrentAction()
    }

    func testJujuNeverTalksOverASong() async throws {
        let apple = Apple { path in path.hasPrefix("search") ? Self.found("songs", (1...8).map { Self.song("\($0)", "Dancing Queen \($0 == 1 ? "" : "\($0)")", by: ["ABBA"]) }) : Self.data([]) }
        let (app, jukebox, voice) = await makeApp(apple)
        await say("play Dancing Queen by ABBA", to: app)
        XCTAssertEqual(app.state, .playing)
        XCTAssertTrue(jukebox.isPlaying)
        app.send(.toggleKeyboardSteer)
        await app.waitForCurrentAction()
        app.send(.submitSteering("louder"))
        var answer: String?
        for _ in 0..<40 where answer == nil { try await Task.sleep(for: .milliseconds(25)); answer = app.conversation?.reply }
        XCTAssertEqual(answer, "Apple Music listens to the buttons on the side.")
        await app.waitForCurrentAction()
        await say("save this as a playlist called Friday", to: app)
        let said = await voice.said, playedMeanwhile = await voice.playedMeanwhile
        XCTAssertTrue(said.last?.hasPrefix("It’s in Apple Music as “Friday”, ") == true, "\(said)")
        XCTAssertFalse(playedMeanwhile, "\(said)")
        XCTAssertTrue(jukebox.isPlaying, "And afterwards the song goes on")
        XCTAssertNil(app.currentLyrics)
        app.setPrivate(true)
        for _ in 0..<50 where !jukebox.isPrivate { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(jukebox.isPrivate, "Nor does Apple note what plays in private")
    }

    func testLeavingTakesEverythingFromThereAlong() async throws {
        let apple = Apple { _ in Self.found("songs", [Self.song("1", "Hello", by: ["Adele"])]) }
        let (app, jukebox, _) = await makeApp(apple)
        await say("play Hello by Adele", to: app)
        app.send(.loveCurrentTrack)
        XCTAssertEqual(app.memory.lovedSongs().count, 1)
        app.disconnect(.appleMusic)
        XCTAssertTrue(app.memory.lovedSongs().isEmpty)
        XCTAssertNil(app.currentTrack)
        for _ in 0..<50 where jukebox.isPlaying { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(jukebox.isPlaying)
    }
}
