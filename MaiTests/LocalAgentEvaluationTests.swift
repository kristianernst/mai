import XCTest
@testable import Mai

/// A catalogue with the traps of a real one: a live set of an hour comes before an artist's songs, and covers before the original.
private actor Shop {
    private(set) var searched: [String] = []
    private(set) var related = 0, released = 0
    private let releaseDelay: Duration

    /// Somebody who turns up wherever one looks.
    private let guest: String?

    init(releaseDelay: Duration = .zero, guest: String? = nil) { (self.releaseDelay, self.guest) = (releaseDelay, guest) }

    static func isMix(_ song: Track) -> Bool { song.durationSeconds! > 1000 }
    private func withGuest(_ songs: [Track], _ door: String) -> [Track] { (guest.map { [Self.song("\(door) song", $0, year: 2030)] } ?? []) + songs }

    static func song(_ title: String, _ artist: String, seconds: Double = 200, year: Int = 2018) -> Track {
        Track(id: "\(title) / \(artist)", uri: "", title: title, artist: artist, album: nil, durationSeconds: seconds, provider: .youtubeMusic, releaseYear: year)
    }

    private static let artists = LocalHeuristicAgent.familiarArtists
    private static let known = [
        song("Instant Crush (Slowed + Reverb) 1 Hour", "Daft Punk", seconds: 3600), song("Instant Crush (Acoustic Cover)", "Some Strings"),
        song("Instant Crush", "Daft Punk, Julian Casablancas"), song("Veridis Quo", "Daft Punk"), song("Pause", "Four Tet"),
        song("Love Lockdown", "Kanye West"), song("Don't Play", "Travis Scott"), song("Remember Me", "UMI"), song("Midnight City", "M83"), song("Night Drive", "Air"), song("House of Balloons", "The Weeknd")
    ]

    private func search(_ query: String, _ limit: Int) -> [Track] {
        searched.append(query)
        if Self.artists.contains(query) {
            return Array(withGuest([Self.song("Live Set", query, seconds: 3300)] + (1...4).map { Self.song("\(query) Song \($0)", query) }, "Searched").prefix(limit))
        }
        let words = Direction.plain(query)
        return Array(withGuest(Self.known.filter { Set(Direction.plain($0.title + " " + $0.artist)).isSuperset(of: words) }, "Searched").prefix(limit))
    }

    /// Four neighbours, and a mix like the ones that follow every mix.
    private func near(_ song: Track, _ limit: Int) -> [Track] {
        related += 1
        let start = Self.artists.firstIndex(of: song.leadArtist) ?? 0
        return withGuest([Self.song("3 Hours of Deep Focus", "Focus Music Channel", seconds: 10800)], "Related")
            + (1..<limit).map { Self.song("Neighbour \($0)", Self.artists[(start + $0 * 7) % Self.artists.count]) }
    }

    private func releases() async -> [Track] {
        released += 1
        try? await Task.sleep(for: releaseDelay)
        return withGuest([Self.song("Viral Dance Challenge", "Chart Meme Collective", year: 2030)], "New")
    }

    nonisolated var tools: DJTools {
        DJTools(searchCatalog: { await self.search($0, $1) }, fetchRelated: { await self.near($0, $1) }, fetchNewReleases: { _ in await self.releases() })
    }
}

/// The DJ that works without a model, with only a catalogue to go by.
final class LocalAgentEvaluationTests: XCTestCase {
    private let agent = LocalHeuristicAgent()
    private let khruangbin = Shop.song("People Everywhere", "Khruangbin")

    private func scene(_ song: Track? = nil, heading: String? = nil, _ change: (inout TasteSnapshot) -> Void = { _ in }) -> DJContext {
        var taste = TasteSnapshot(recentTracks: [], likedTracks: [], preferenceNotes: [], bannedArtists: [], recentlySkipped: [], recentlyLoved: [], recentlyCompleted: [])
        change(&taste)
        return DJContext(currentTrack: song, recentQueueHistory: song.map { [$0] } ?? [], taste: taste, currentVibe: .sereneSky, activeDirection: heading, timeOfDayLabel: "midday")
    }

    private func play(_ words: String, in scene: DJContext, from shop: Shop, line: UInt = #line) async throws -> DJPlan {
        let answer = try await agent.handleUserRequest(words, context: scene, tools: shop.tools)
        guard case .play(let plan) = answer else { XCTFail("“\(words)”: \(answer)", line: line); throw CancellationError() }
        XCTAssertFalse(plan.tracks.isEmpty, words, line: line)
        XCTAssertFalse(plan.tracks.contains(where: Shop.isMix), "“\(words)”: \(plan.tracks.map(\.id))", line: line)
        return plan
    }

    private func queue(_ words: String, in scene: DJContext, from shop: Shop, line: UInt = #line) async throws -> DJPlan {
        let answer = try await agent.handleUserRequest(words, context: scene, tools: shop.tools)
        guard case .queue(let plan) = answer else { XCTFail("“\(words)”: \(answer)", line: line); throw CancellationError() }
        XCTAssertEqual(plan.updatedDirection, scene.activeDirection, "One more song doesn't change where the music goes", line: line)
        return plan
    }

    /// A catalogue answers “music for deep focus” with videos of three hours.
    func testAMoodIsPlayedByArtistsAndStaysThatWay() async throws {
        for (words, mood, heading, name) in [
            ("Play instrumental electronic music for deep focus", MoodVibe.focus, "Instrumental electronic focus", "deep focus"),
            ("a bit more energy please", .upbeat, "Upbeat disco house", "high energy"),
            ("something chill for late night", .twilight, "Late-night downtempo", "late night")
        ] {
            let shop = Shop()
            let plan = try await play(words, in: scene(), from: shop)
            XCTAssertGreaterThanOrEqual(plan.tracks.count, 6, words)
            XCTAssertGreaterThanOrEqual(Set(plan.tracks.map(\.leadArtist)).count, 4, words)
            XCTAssertGreaterThanOrEqual(plan.discoveryTrackIDs.count, 2, words)
            XCTAssertEqual(plan.mood, mood, words)
            XCTAssertEqual(plan.updatedDirection, heading)
            // Whoever asks for a mood should first hear somebody they'd expect.
            let theirs = try XCTUnwrap(LocalHeuristicAgent.artistsForMix(named: name))
            XCTAssertTrue(plan.tracks.first.map { theirs.contains($0.leadArtist) } == true, "“\(words)” opens with \(plan.tracks[0].artist)")
            let searched = await shop.searched
            XCTAssertTrue(Set(searched).isSubset(of: LocalHeuristicAgent.familiarArtists), "Only artists are looked up: \(searched)")
        }

        // Also when somebody less obvious is loved more.
        let night = try await play("something chill for late night", in: scene { $0.artistLoveAffinities = ["sampha": 2, "mount kimbie": 2] }, from: Shop())
        XCTAssertTrue(LocalHeuristicAgent.artistsForMix(named: "late night")?.contains(night.tracks[0].leadArtist) == true, night.tracks[0].artist)
        XCTAssertTrue(night.tracks.contains { ["Sampha", "Mount Kimbie"].contains($0.artist) })

        // And so it goes on, whether the direction is a name or still the whole request.
        for heading in ["Instrumental electronic focus", "Play instrumental electronic music for deep focus"] {
            let more = try await agent.planNextSet(reason: .refill, context: scene(Shop.song("Awake", "Tycho"), heading: heading), tools: Shop().tools)
            XCTAssertFalse(more.tracks.isEmpty, heading)
            XCTAssertFalse(more.tracks.contains(where: Shop.isMix), heading)
            XCTAssertEqual(more.mood, .focus, heading)
        }

        // A shelf of its own takes these, and may not find a long mix either.
        for (words, mood) in [("Play mellow acoustic soul", MoodVibe.golden), ("Play upbeat disco house", .upbeat)] {
            let plan = try await play(words, in: scene(), from: Shop())
            XCTAssertEqual(plan.mood, mood, words)
        }

        let shop = Shop()
        let plan = try await play("Play instrumental electronic music for deep focus", in: scene { $0.bannedArtists = ["Tycho"] }, from: shop)
        XCTAssertGreaterThanOrEqual(plan.tracks.count, 6)
        XCTAssertFalse(plan.tracks.contains { $0.artist == "Tycho" })
        let searched = await shop.searched
        XCTAssertFalse(searched.contains("Tycho"))
    }

    /// Titles with a command, a feeling or a mood in them are still titles.
    func testANamedSongComesFirst() async throws {
        for (words, title) in [
            ("play Instant Crush by Daft Punk", "Instant Crush"), ("play Pause by Four Tet", "Pause"), ("play Love Lockdown by Kanye West", "Love Lockdown"),
            ("play Don't Play by Travis Scott", "Don't Play"), ("play Remember Me by UMI", "Remember Me"), ("play Midnight City", "Midnight City"), ("play Air - Night Drive", "Night Drive"), ("play House of Balloons", "House of Balloons")
        ] {
            let plan = try await play(words, in: scene(khruangbin), from: Shop())
            XCTAssertEqual(plan.tracks.first?.title, title, words)
            XCTAssertEqual(plan.directRequestTrackID, plan.tracks.first?.id, words)
            XCTAssertGreaterThanOrEqual(plan.discoveryTrackIDs.count, 2, words)
            XCTAssertFalse(plan.tracks.contains { $0.title.contains("Cover") }, words)
            XCTAssertNil(LocalHeuristicAgent.extractPreferenceNote(from: words))
            XCTAssertNil(LocalHeuristicAgent.extractBanTarget(from: words))
        }
        let crush = try await play("play Instant Crush by Daft Punk", in: scene(), from: Shop())
        XCTAssertEqual(crush.updatedDirection, "Daft Punk", "The guest isn't who it's about")

        let shop = Shop()
        let plan = try await play("Hey Mai, can you put on some Khruangbin?", in: scene(), from: shop)
        XCTAssertEqual(plan.tracks.first?.artist, "Khruangbin")
        XCTAssertEqual(plan.updatedDirection, "Khruangbin")
        let searched = await shop.searched.first
        XCTAssertEqual(searched, "Khruangbin")
        guard case .resume = try await agent.handleUserRequest("play ", context: scene(khruangbin), tools: Shop().tools) else { return XCTFail("Nothing was named") }
    }

    func testAQueuedSongComesAlone() async throws {
        let shop = Shop(), evening = scene(khruangbin, heading: "Mellow acoustic soul")
        for (words, title) in [("queue Veridis Quo by Daft Punk", "Veridis Quo"), ("add Pause by Four Tet to the queue", "Pause"), ("play Instant Crush by Daft Punk next", "Instant Crush")] {
            let plan = try await queue(words, in: evening, from: shop)
            XCTAssertEqual(plan.tracks.map(\.title), [title], words)
            XCTAssertEqual(plan.directRequestTrackID, plan.tracks.first?.id, words)
        }
        let related = await shop.related, released = await shop.released
        XCTAssertEqual([related, released], [0, 0], "Nothing else has to be looked up")

        let some = try await queue("queue something chill for late night", in: evening, from: shop)
        XCTAssertTrue((3...4).contains(some.tracks.count))
        XCTAssertFalse(some.tracks.contains(where: Shop.isMix))
    }

    func testSomethingNewIsNewAndKeepsItsMood() async throws {
        let shop = Shop(), morning = scene(khruangbin) { $0.likedTracks = [self.khruangbin] }
        let upbeat = try await play("something fresh and upbeat", in: morning, from: shop)
        XCTAssertEqual(upbeat.mood, .upbeat)
        XCTAssertGreaterThanOrEqual(upbeat.discoveryTrackIDs.count, 3)
        XCTAssertFalse(upbeat.tracks.contains { $0.artist == "Chart Meme Collective" }, "New isn't enough")
        for words in ["surprise me", "switch it up"] {
            let plan = try await play(words, in: morning, from: shop)
            XCTAssertGreaterThanOrEqual(plan.discoveryTrackIDs.count, 4, words)
            let searched = await shop.searched
            XCTAssertFalse(searched.contains { $0.lowercased().contains(words) }, words)
        }
        let few = try await queue("queue something new", in: morning, from: shop)
        XCTAssertEqual(few.tracks.count, 4)

        let stuck = scene(khruangbin) { $0.likedTracks = [self.khruangbin]; $0.isStagnating = true }
        let plan = try await agent.planNextSet(reason: .autonomous, context: stuck, tools: shop.tools)
        XCTAssertTrue(plan.tracks.first.map { plan.discoveryTrackIDs.contains($0.id) } == true, "After the same artist again and again, somebody else opens")
    }

    func testABlockIsAboutWhoWasMeant() async throws {
        let song = Shop.song("Instant Crush", "Daft Punk, Julian Casablancas")
        for (words, target) in [("ban this artist", "Daft Punk"), ("no more of Coldplay please", "Coldplay"), ("stop playing Nickelback ever again", "Nickelback")] {
            XCTAssertEqual(LocalHeuristicAgent.extractBanTarget(from: words, currentTrack: song), target)
        }
        let plan = try await play("ban this artist", in: scene(song, heading: "Daft Punk") { $0.likedTracks = [self.khruangbin, song] }, from: Shop())
        XCTAssertFalse(plan.tracks.contains { $0.artist.contains("Daft Punk") })
        XCTAssertNil(plan.updatedDirection)
        // Nothing plays, so a set comes for it, and it's one without them.
        let quiet = scene { $0.likedTracks = [self.khruangbin, Shop.song("Solid Air", "Bonobo")] }
        let usual = try await agent.planNextSet(reason: .earlySkip(nil), context: quiet, tools: Shop().tools).tracks.map(\.artist)
        XCTAssertGreaterThan(usual.count, 4)
        for artist in Set(usual) {
            let plan = try await play("no more \(artist)", in: quiet, from: Shop())
            XCTAssertFalse(plan.tracks.contains { $0.artist == artist }, artist)
        }
        guard case .say = try await agent.handleUserRequest("no more Coldplay", context: scene(khruangbin), tools: Shop().tools) else {
            return XCTFail("Somebody else is on, so the music goes on")
        }
    }

    /// The search, songs close to another one, what's new, and by name.
    func testABlockedArtistGetsInThroughNoDoor() async throws {
        let wishes = ["something chill for late night", "a bit more energy please", "something fresh and upbeat", "play Instant Crush by Daft Punk", "play Nonexistent Obscure Synth Quartet", "surprise me"]
        var met = Set<String>()
        for words in wishes {
            let open = try await play(words, in: scene(khruangbin) { $0.likedTracks = [self.khruangbin] }, from: Shop(guest: "Coldplay"))
            met.formUnion(open.tracks.filter { $0.artist == "Coldplay" }.map(\.title))
            let blocked = try await play(words, in: scene(khruangbin) { $0.likedTracks = [self.khruangbin]; $0.bannedArtists = ["Coldplay"] }, from: Shop(guest: "Coldplay"))
            XCTAssertFalse(blocked.tracks.contains { $0.artist == "Coldplay" }, words)
        }
        XCTAssertTrue(met.isSuperset(of: ["Searched song", "Related song"]), "Without a block they do get in: \(met)")
        let answer = try await agent.handleUserRequest("queue Pause by Four Tet", context: scene { $0.bannedArtists = ["Four Tet"] }, tools: Shop().tools)
        guard case .queue(let plan) = answer else { return XCTFail("\(answer)") }
        XCTAssertFalse(plan.tracks.contains { $0.artist == "Four Tet" }, "Not even by name")
    }

    /// They skipped somebody a minute ago, so a mood doesn't begin with them.
    func testAMoodLeavesOutWhoWasJustSkipped() async throws {
        let words = "something chill for late night"
        let first = try await play(words, in: scene(), from: Shop()).tracks[0]
        let shop = Shop()
        _ = try await play(words, in: scene { $0.recentlySkipped = [first.summaryLine] }, from: shop)
        let searched = await shop.searched
        XCTAssertFalse(searched.contains(first.leadArtist), "\(first.leadArtist) in \(searched)")
    }

    /// Without a model, “slower” and “with a woman singing” can only choose among artists somebody has listened to.
    func testTheCrateNeverOffersTheOpposite() throws {
        for style in ["jazz", "soul", "R&B", "pop", "rock", "indie", "folk", "hip hop", "electronic", "house"] {
            for (qualities, opposite) in [([Direction.Quality.slow, .female], [Direction.Quality.fast, .male]), ([.lively, .male], [.slow, .female])] {
                var direction = Direction(style: style)
                direction.qualities = qualities
                for artist in Crate.matching(direction, minimum: 1) ?? [] {
                    let entry = try XCTUnwrap(Crate.entry(for: artist))
                    XCTAssertTrue(entry.has(qualities[1]), "\(artist) for \(qualities) \(style)")
                    XCTAssertFalse(opposite.contains(where: entry.has), "\(artist) for \(qualities) \(style)")
                }
            }
        }
        var women = Direction(style: "jazz")
        women.qualities = [.slow, .female]
        XCTAssertTrue(Crate.artists(for: women)?.contains("Norah Jones") == true)
    }

    func testASlowOrEmptyAnswerHoldsNobodyUp() async throws {
        for words in ["play Instant Crush by Daft Punk", "something chill for late night"] {
            let start = ContinuousClock.now
            _ = try await play(words, in: scene(), from: Shop(releaseDelay: .seconds(20)))
            XCTAssertLessThan(start.duration(to: .now), .seconds(1.4), "What's new can wait: \(words)")
        }
        _ = try await play("play Nonexistent Obscure Synth Quartet", in: scene(), from: Shop())
    }
}
