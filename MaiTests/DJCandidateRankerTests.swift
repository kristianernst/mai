import AVFoundation
import XCTest
@testable import Mai

@MainActor
final class DJCandidateRankerTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_781_532_000) // 15 June 2026

    private func core(_ song: Track, _ proximity: Double) -> CandidateTrack { CandidateTrack(track: song, source: .core, tasteProximity: proximity) }

    private func rank(_ songs: [CandidateTrack], _ context: DJContext = .listening(), _ reason: SetPlanReason = .autonomous, count: Int = 8) -> RankedSetResult {
        DJCandidateRanker.rankAndMix(candidates: songs, context: context, reason: reason, targetCount: count, pinDirectRequestFirst: true, now: now)
    }

    func testAuthorDiversityPreventsSingleArtistMonopolizingSet() {
        var taste = TasteSnapshot.newcomer
        taste.artistLoveAffinities = ["khruangbin": 1.5]
        let songs = (0..<4).map { core(.sample("k\($0)", "Song \($0)", by: "Khruangbin"), 0.95 - Double($0) / 100) }
            + (0..<6).map { core(.sample("o\($0)", "Other \($0)", by: "Peer \($0)"), 0.46) }
        let set = rank(songs, .listening(taste: taste)).tracks
        XCTAssertEqual(set.count, 8)
        XCTAssertLessThanOrEqual(set.count { $0.artist == "Khruangbin" }, 2)
        XCTAssertFalse(zip(set, set.dropFirst()).contains { $0.artist == $1.artist }, "Never the same artist twice in a row")
    }

    func testAnArtistsHeartsAndSkipsDecideBetweenEqualSongs() {
        var taste = TasteSnapshot.newcomer
        taste.artistLoveAffinities = ["loved": 1]
        taste.artistSkipPenalties = ["skipped": 1]
        let songs = ["Skipped", "Neither", "Loved"].map { core(.sample($0, "Song by \($0)", by: $0), 0.75) }
        XCTAssertEqual(rank(songs, .listening(taste: taste)).tracks.map(\.id), ["Loved", "Neither", "Skipped"])
    }

    /// The next song may already be on when the new set is made.
    func testASkippedSongDoesNotComeStraightBack() {
        let skipped = Track.sample("skipped", "Enough", by: "Somebody"), next = Track.sample("next", "Next", by: "Next")
        let songs = [core(skipped, 0.95), core(.sample("copy", "Enough (Official Video)", by: "Somebody"), 0.95), core(.sample("other", "Other", by: "Other"), 0.6)]
        XCTAssertEqual(rank(songs, .listening(to: next), .earlySkip(skipped)).tracks.map(\.id), ["other"])
    }

    func testNewReleasesHaveToFitTheirTaste() throws {
        let hit = CandidateTrack(track: .sample("hit", "Velvet Horizon", by: "Aligned", year: 2026), source: .freshRelease, tasteProximity: 0.85)
        let spam = CandidateTrack(track: .sample("spam", "Viral Meme Pop", by: "Off Taste", year: 2026), source: .freshRelease, tasteProximity: 0.10)
        let songs = [core(.sample("old", "Old Familiar", by: "Catalog", year: 2014), 0.80), hit, spam,
                     core(.sample("a", "Warm Tape", by: "Core A", year: 2019), 0.75), core(.sample("b", "Analog Glow", by: "Core B", year: 2018), 0.72),
                     CandidateTrack(track: .sample("c", "Dusk Echo", by: "Adjacent", year: 2021), source: .discoveryTwoHop, tasteProximity: 0.74)]
        let four = rank(songs, count: 4).tracks.map(\.id)
        XCTAssertEqual(four.first, "hit")
        XCTAssertFalse(four.contains("spam"))
        let fresh = rank(songs, .listening(), .discoverFresh, count: 6).tracks.map(\.id)
        XCTAssertEqual(Set(fresh), ["old", "hit", "a", "b", "c"], "A slot stays empty before a song that doesn't fit gets it")
        XCTAssertLessThan(try XCTUnwrap(fresh.firstIndex(of: "hit")), try XCTUnwrap(fresh.firstIndex(of: "old")))
        XCTAssertEqual(rank([spam]).tracks.map(\.id), ["spam"], "Anything is better than silence")
    }

    func testExposureFatigueAndCooldownDemoteRecentlyPlayedTracksAndArtists() {
        let current = Track.sample("current", "Current", by: "Current Artist")
        var taste = TasteSnapshot.newcomer
        taste.bannedArtists = ["nickelback"]
        taste.recentPlayedTrackDates = ["justPlayed": now.addingTimeInterval(-2 * 3600), "tired": now.addingTimeInterval(-10 * 3600)]
        taste.recentPlayedArtistCounts = ["overplayed": 4]
        taste.recentArtistLastPlayed = ["overplayed": now.addingTimeInterval(-10 * 3600)]
        let songs = [core(current, 0.95), core(.sample("banned", "Photograph", by: "Nickelback"), 0.95),
                     core(.sample("justPlayed", "Just Played", by: "Cooldown"), 0.95), core(.sample("tired", "Too Often", by: "Overplayed"), 0.90)]
            + (0..<3).map { core(.sample("new\($0)", "Unheard \($0)", by: "Fresh \($0)"), 0.72 - Double($0) / 100) }
        let four = rank(songs, .listening(to: current, taste: taste), count: 4).tracks.map(\.id)
        XCTAssertEqual(Set(four.prefix(3)), ["new0", "new1", "new2"])
        XCTAssertEqual(four.last, "tired")
        let five = rank(songs, .listening(to: current, taste: taste), count: 5).tracks.map(\.id)
        XCTAssertEqual(Set(five), Set(four + ["justPlayed"]), "A song from the last hours only fills what's missing")
    }

    func testStagnationAndEarlySkipPivotToDiscoveries() throws {
        let skipped = Track.sample("skipped", "Repeat Loop", by: "Stagnant")
        let songs = [core(.sample("same", "Same Sound", by: "Stagnant"), 0.90), core(.sample("peer", "Same Loop Two", by: "Echo"), 0.88),
                     CandidateTrack(track: .sample("found1", "New Territory", by: "One"), source: .discoveryTwoHop, tasteProximity: 0.72),
                     CandidateTrack(track: .sample("found2", "Adjacent Signal", by: "Two"), source: .discoveryBridge, tasteProximity: 0.70),
                     CandidateTrack(track: .sample("found3", "Brand New Cut", by: "Three", year: 2026), source: .freshRelease, tasteProximity: 0.72)]
        var stagnating = TasteSnapshot.newcomer
        stagnating.recentPlayedArtistCounts = ["stagnant": 4, "echo": 3]
        stagnating.recentArtistLastPlayed = ["stagnant": now.addingTimeInterval(-1800), "echo": now.addingTimeInterval(-3600)]
        stagnating.artistLoveAffinities = ["stagnant": 1.3, "echo": 1.1]
        stagnating.isStagnating = true
        var loyal = TasteSnapshot.newcomer
        loyal.artistLoveAffinities = ["stagnant": 1.2]
        for (taste, reason) in [(stagnating, SetPlanReason.autonomous), (loyal, .earlySkip(skipped))] {
            let set = rank(songs, .listening(to: skipped, taste: taste), reason, count: 5)
            let ids = set.tracks.map(\.id)
            XCTAssertTrue(set.discoveryTrackIDs.contains(ids[0]), "\(reason)")
            XCTAssertLessThan(try XCTUnwrap(ids.firstIndex(of: "found1")), try XCTUnwrap(ids.firstIndex(of: "same")), "\(reason)")
        }
    }

    func testInterleavedArcPinsDirectRequestFirstAndTracksDiscoveryIDsAccurately() {
        let asked = Track.sample("asked", "Requested Song", by: "Direct Artist", year: 2019)
        var taste = TasteSnapshot.newcomer
        taste.artistLoveAffinities = ["direct artist": 1.2, "core 0": 1.1, "core 1": 1.0, "core 2": 0.95]
        // The song they asked for was also found as a discovery.
        let songs = [CandidateTrack(track: asked, source: .discoveryTwoHop, tasteProximity: 0.99),
                     CandidateTrack(track: asked, source: .core, tasteProximity: 0.80, isDirectRequest: true)]
            + (0..<3).map { core(.sample("core\($0)", "Core \($0)", by: "Core \($0)", year: 2018 - $0), 0.82 - Double($0) / 50) }
            + (0..<2).map { CandidateTrack(track: .sample("found\($0)", "Found \($0)", by: "Found \($0)", year: 2022 - $0), source: .discoveryTwoHop, tasteProximity: 0.72) }
            + (0..<2).map { CandidateTrack(track: .sample("new\($0)", "New \($0)", by: "New \($0)", year: 2026), source: .freshRelease, tasteProximity: 0.78) }
        let set = rank(songs, .listening(taste: taste)), ids = set.tracks.map(\.id)
        XCTAssertEqual(ids.count, 8)
        XCTAssertEqual(Set(ids).count, 8)
        XCTAssertEqual(ids[0], "asked")
        XCTAssertEqual(set.discoveryTrackIDs, ["found0", "found1", "new0", "new1"])
        XCTAssertFalse(set.discoveryTrackIDs.isDisjoint(with: ids.prefix(4)), "Discoveries are woven in, not kept for the end")
        XCTAssertFalse(set.discoveryTrackIDs.isSuperset(of: ids.suffix(4)))
    }

    func testMovementDecidesBetweenLengths() {
        func first(_ activity: MotionActivityKind, _ lengths: [Double]) -> Double? {
            var context = DJContext.listening()
            context.multimodal.activity = activity
            return rank(lengths.map { core(.sample("\($0)", "Song \($0)", by: "Artist \($0)", seconds: $0), 0.75) }, context).tracks.first?.durationSeconds
        }
        XCTAssertEqual(first(.running, [540, 210]), 210)
        XCTAssertEqual(first(.walking, [90, 300]), 300)
    }

    func testRoutesMotionAndTheTimeOfDay() {
        let routes: [([AVAudioSession.Port], AudioOutputRouteKind)] = [
            ([.carAudio], .carAudio), ([.airPlay], .airPlay), ([.headphones], .headphones), ([.bluetoothA2DP], .headphones),
            ([.bluetoothHFP], .headphones), ([.bluetoothLE], .headphones), ([.lineOut], .speaker), ([.HDMI], .speaker), ([.usbAudio], .speaker),
            ([.builtInSpeaker], .builtIn), ([.builtInReceiver], .builtIn), ([], .builtIn),
            ([.builtInSpeaker, .bluetoothA2DP], .headphones), ([.bluetoothHFP, .carAudio], .carAudio)
        ]
        for (ports, route) in routes { XCTAssertEqual(MultimodalContextProvider.classifyRoute(portTypes: ports), route, "\(ports)") }
        XCTAssertEqual(MultimodalContextProvider.classifyMotion(running: true, cycling: false, walking: false, automotive: false, stationary: false), .running)
        XCTAssertEqual(MultimodalContextProvider.classifyMotion(running: false, cycling: false, walking: true, automotive: false, stationary: false), .walking)
        // A Monday and a Saturday.
        for (day, hour, time, isWeekend) in [(15, 9, "morning", false), (13, 20, "evening", true)] {
            let date = Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour))!
            let moment = MultimodalContextProvider().currentSnapshot(now: date)
            XCTAssertEqual(moment.timeOfDayLabel, time)
            XCTAssertEqual(moment.isWeekend, isWeekend)
        }
    }

    func testMultimodalStopMonitoringClearsStaleActivityAndIgnoresStaleUpdates() {
        let provider = MultimodalContextProvider()
        provider.startMonitoring()
        XCTAssertTrue(provider.isMonitoring)
        provider.handleMotionUpdate(.running)
        XCTAssertEqual(provider.currentSnapshot(now: now).activity, .running)
        provider.stopMonitoring()
        XCTAssertFalse(provider.isMonitoring)
        XCTAssertEqual(provider.currentSnapshot(now: now).activity, .unknown)
        provider.handleMotionUpdate(.walking)
        XCTAssertEqual(provider.currentActivity, .unknown, "Too late")
        provider.startMonitoring()
        provider.handleMotionUpdate(.running, generation: 0)
        XCTAssertEqual(provider.currentActivity, .unknown, "From before the restart")
        provider.stopMonitoring()
    }

    /// The real scores of new releases, together with the ranker's floor.
    func testUnrelatedNewReleasesGetNoSlotAndNeverFollowASkip() {
        var taste = TasteSnapshot.newcomer
        taste.preferenceNotes = ["warm analog synthwave and french touch"]
        taste.artistLoveAffinities = ["khruangbin": 1.2, "weakly played": 0.15]
        let context = DJContext.listening(taste: taste, direction: "late night Khruangbin and Daft Punk grooves")
        func scored(_ artists: [String], _ reason: SetPlanReason) -> [CandidateTrack] {
            DJPromptHelpers.scoreFreshReleases(artists.map { .sample($0, "New by \($0)", by: $0, year: 2026) }, context: context, reason: reason, relatedArtists: ["Glass Beams"])
        }
        let artists = ["Hans Zimmer", "Weakly Played", "Khruangbin", "Glass Beams", "Daft Punk"]
        XCTAssertEqual(scored(artists, .autonomous).map(\.tasteProximity), [0.12, 0.12, 0.85, 0.85, 0.85])
        XCTAssertEqual(scored(["Hans Zimmer"], .discoverFresh).map(\.tasteProximity), [0.30], "Still below the ranker's floor of 0.45")

        let skip = SetPlanReason.earlySkip(.sample("skipped", "Skipped", by: "Skipped"))
        let songs = (1...5).map { core(.sample("core\($0)", "Core Cut \($0)", by: "Core \($0)"), 0.78) }
            + [CandidateTrack(track: .sample("found", "Mahal", by: "Glass Beams", year: 2022), source: .discoveryTwoHop, tasteProximity: 0.82)]
            + scored(["Hans Zimmer", "Movie Composer"], skip)
        for reason in [.autonomous, skip] {
            let ids = rank(songs, context, reason, count: 6).tracks.map(\.id)
            XCTAssertEqual(Set(ids), ["core1", "core2", "core3", "core4", "core5", "found"])
            if reason == skip { XCTAssertEqual(ids.first, "found") }
        }

        XCTAssertTrue(DJPromptHelpers.isDiscoveryRequest("Surprise me with something fresh"))
        XCTAssertFalse(DJPromptHelpers.isDiscoveryRequest("Play something new by Khruangbin"))
    }

    func testWordBoundaryBanMatchingBlocksAirWhileAllowingFairAndChair() {
        var taste = TasteSnapshot.newcomer
        taste.bannedArtists = ["Air", "AC/DC"]
        let songs: [Track] = [.sample("a", "Sexy Boy", by: "Air"), .sample("b", "Playground Love — Air", by: "Compilation"), .sample("c", "Back in Black", by: "AC/DC"),
                              .sample("fair", "Fair Trade", by: "Fair"), .sample("chair", "Chair", by: "Chairlift")]
        let filter = DJCandidateRanker.BanFilter(taste.bannedArtists)
        XCTAssertEqual(songs.filter { !filter.matches($0) }.map(\.id), ["fair", "chair"])
        XCTAssertEqual(Set(rank(songs.map { core($0, 0.8) }, .listening(taste: taste)).tracks.map(\.id)), ["fair", "chair"])
        let store = TasteMemoryStore(inMemory: true)
        store.addPreference("likes french house")
        store.addPreference("Air", isBan: true)
        XCTAssertEqual(store.bannedArtists(), ["Air"])
    }

    func testABlockedArtistTakesNobodyElseAlong() {
        let filter = DJCandidateRanker.BanFilter(["Queen", "Drake", "Miles Davis", "Nik & Jay", "Baby Shark", "acdc", "rem", "Blink 182"])
        for (title, artist) in [("Bohemian Rhapsody", "Queen"), ("Under Pressure", "Queen & David Bowie"), ("One Dance", "Rihanna, Drake"), ("Sicko Mode (feat. Drake)", "Travis Scott"), ("Radio Ga Ga by Queen", "Somebody's Channel"),
                                ("So What", "Miles Davis Quintet"), ("Hot!", "Burhan G, Nik & Jay"), ("Baby Shark (Remix)", "Pinkfong"), ("Thunderstruck", "AC/DC"), ("Losing My Religion", "R.E.M."), ("All the Small Things", "blink-182")] {
            XCTAssertTrue(filter.matches(.sample(title, title, by: artist)), "\(title) – \(artist)")
        }
        for (title, artist) in [("Dancing Queen", "ABBA"), ("Queen of Hearts", "Juice Newton"), ("U.N.I.T.Y.", "Queen Latifah"), ("Pink Moon", "Nick Drake"), ("Remember the Time", "Michael Jackson")] {
            XCTAssertFalse(filter.matches(.sample(title, title, by: artist)), "\(title) – \(artist)")
        }
    }

    func testNormalizedDedupCollapsesAudioAndMusicVideoDuplicates() {
        let audio = Track.sample("audio", "Instant Crush", by: "Daft Punk, Julian Casablancas")
        let other = Track.sample("other", "Get Lucky", by: "Daft Punk")
        let copies = ["(Official Video)", "[Official Audio]", "(Live)", "- Live", "(Club Remix)"].map { Track.sample($0, "Instant Crush " + $0, by: "Daft Punk") }
            + [.sample("accent", "Instant Crúsh", by: "Daft Punk")]
        for copy in copies { XCTAssertEqual(copy.normalizedDedupKey, audio.normalizedDedupKey, copy.title) }
        for song in [other, .sample("2", "Instant Crush (Part Two)", by: "Daft Punk")] { XCTAssertNotEqual(song.normalizedDedupKey, audio.normalizedDedupKey, song.title) }

        let set = rank([CandidateTrack(track: copies[0], source: .discoveryTwoHop, tasteProximity: 0.92),
                        CandidateTrack(track: audio, source: .core, tasteProximity: 0.80, isDirectRequest: true),
                        CandidateTrack(track: copies[1], source: .freshRelease, tasteProximity: 0.88), core(other, 0.75)])
        XCTAssertEqual(set.tracks.map(\.id), ["audio", "other"], "What they asked for wins from its copies")
        XCTAssertTrue(set.discoveryTrackIDs.isEmpty)
    }

    func testAMixHasNoStrangersSingingTheirSongs() {
        let theirs = Track.sample("mine", "Instant Crush (feat. Julian Casablancas)", by: "Daft Punk, Julian Casablancas")
        var taste = TasteSnapshot.newcomer
        taste.recentTracks = [theirs]
        let shelf = [Track]([
            .sample("a", "Instant Crush", by: "Glaceo"), .sample("b", "Instant Crush (Cover)", by: "Ruben Dunn"),
            .sample("live", "Instant Crush (Live)", by: "Julian Casablancas"), .sample("c", "Get Lucky", by: "Daft Punk"), .sample("d", "Kerala", by: "Bonobo")
        ]).map { CandidateTrack(track: $0, source: .core, tasteProximity: 0.8) }
        var context = DJContext.listening(taste: taste)
        let mix = DJCandidateRanker.rankAndMix(candidates: shelf, context: context, reason: .autonomous, now: now)
        XCTAssertTrue(Set(mix.tracks.map(\.id)).isDisjoint(with: ["a", "b"]))
        XCTAssertTrue(Set(mix.tracks.map(\.id)).isSuperset(of: ["c", "d"]))
        // Jazz is full of standards that everybody plays.
        context.direction = Direction(style: "jazz")
        let own = Track.sample("blue", "Autumn Leaves", by: "Cannonball Adderley"), other = Track.sample("evans", "Autumn Leaves", by: "Bill Evans")
        context.taste.recentTracks = [own]
        let set = DJCandidateRanker.rankAndMix(candidates: [CandidateTrack(track: other, source: .core, tasteProximity: 0.8)], context: context, reason: .autonomous, now: now)
        XCTAssertEqual(set.tracks.map(\.id), ["evans"])
    }

    // MARK: - What the memory tells the ranker

    /// Plays or judges songs a few minutes apart, and says what the memory makes of it.
    private func tell(_ store: TasteMemoryStore, _ song: String, by artist: String, _ kind: ListeningSignalKind, isNew: Bool = false, at seconds: Double) {
        store.recordSignal(track: .sample(song, song, by: artist), kind: kind, wasDiscovery: isNew, at: now.addingTimeInterval(seconds))
    }

    private func taste(_ store: TasteMemoryStore, at seconds: Double = 0) -> TasteSnapshot {
        store.snapshot(recentFromProvider: [], likedFromProvider: [], now: now.addingTimeInterval(seconds))
    }

    func testTasteMemoryCuriosityBanditAndStagnationDetection() throws {
        let store = TasteMemoryStore(inMemory: true)
        XCTAssertEqual(taste(store).explorationTemperature, 0.30, accuracy: 0.001)
        XCTAssertFalse(taste(store).isStagnating)

        store.recordPlayStart(track: .sample("gem", "gem", by: "Gem"), wasDiscovery: true, at: now)
        tell(store, "gem", by: "Gem", .loved, isNew: true, at: 60)
        let loved = taste(store, at: 120)
        XCTAssertEqual(loved.explorationTemperature, 0.36, accuracy: 0.001)
        XCTAssertGreaterThan(loved.artistLoveAffinities["gem"] ?? 0, 1.0)
        XCTAssertNotNil(loved.recentPlayedTrackDates["gem"])

        tell(store, "miss1", by: "Miss One", .earlySkip, isNew: true, at: 180)
        tell(store, "miss2", by: "Miss Two", .earlySkip, isNew: true, at: 240)
        let skipped = taste(store, at: 300)
        XCTAssertEqual(skipped.explorationTemperature, 0.26, accuracy: 0.001)
        XCTAssertEqual(skipped.consecutiveEarlySkips, 2)
        XCTAssertTrue(skipped.isStagnating)
        XCTAssertGreaterThan(skipped.artistSkipPenalties["miss one"] ?? 0, 0.5)

        // It may have played to an empty room, so it ends the skips and isn't praise.
        tell(store, "fine", by: "Steady", .completed, isNew: true, at: 400)
        let finished = taste(store, at: 460)
        XCTAssertEqual(finished.consecutiveEarlySkips, 0)
        XCTAssertFalse(finished.isStagnating)
        XCTAssertEqual(finished.explorationTemperature, 0.26, accuracy: 0.001)
    }

    func testSixPlaysByTwoArtistsAreOnlyStuckAfterARecentSkip() throws {
        let week = 7 * 86400.0
        for (name, artists, skips, age, isStuck) in [("two artists and a skip", 2, true, 0.0, true), ("three artists", 3, true, 0, false),
                                                     ("an album to the end", 1, false, 0, false), ("last week", 1, true, week + 86400, false)] {
            let store = TasteMemoryStore(inMemory: true)
            for i in 0..<6 { tell(store, "\(i)", by: "Loop \(i % artists)", skips && i == 2 ? .earlySkip : .completed, at: Double(i) * 200 - age) }
            XCTAssertEqual(taste(store, at: 1500).consecutiveEarlySkips, 0, name)
            XCTAssertEqual(taste(store, at: 1500).isStagnating, isStuck, name)
        }
    }

    func testAPlayIsGoneAfterFourteenDays() {
        let store = TasteMemoryStore(inMemory: true)
        store.recordPlayStart(track: .sample("ancient", "Ancient"), at: now.addingTimeInterval(-20 * 86400))
        store.pruneLedgerIfNeeded(now: now, force: true)
        XCTAssertTrue(store.snapshot(recentFromProvider: [], likedFromProvider: [], now: now.addingTimeInterval(-19 * 86400)).recentPlayedTrackDates.isEmpty)
    }

    func testIdempotentHeartTapsOnlyWarmExplorationTemperatureOnce() {
        let store = TasteMemoryStore(inMemory: true)
        var clock = 0.0
        for (song, kinds, temperature) in [("hearts", [ListeningSignalKind.loved, .loved, .loved, .completed], 0.36),
                                           ("finished, then a heart", [.completed, .loved, .loved], 0.42), ("skips", [.earlySkip, .earlySkip], 0.37)] {
            store.recordPlayStart(track: .sample(song, song, by: song), wasDiscovery: true, at: now.addingTimeInterval(clock))
            for kind in kinds {
                clock += 5
                tell(store, song, by: song, kind, isNew: true, at: clock)
            }
            clock += 300
            XCTAssertEqual(taste(store, at: clock).explorationTemperature, temperature, accuracy: 0.001, song)
        }
        XCTAssertEqual(taste(store, at: clock).consecutiveEarlySkips, 1)
    }

    // MARK: - What a song sounds like

    private func fit(_ words: String) throws -> DirectionFit {
        try XCTUnwrap(Direction.understand(words).map(Direction.init).flatMap(DirectionFit.init), words)
    }

    private func label(_ name: String, _ weight: Double = 1) -> SongFacts.Label {
        .init(name: name, weight: weight, source: .catalogue)
    }

    func testPaceEnergyAndFeelGiveIndependentEvidence() throws {
        let intense = SongFacts.Level(value: 0.76, source: .catalogue)
        let slow = SongFacts.Level(value: 0.24, source: .catalogue)
        let heavy = SongFacts(feels: [label("dark"), label("tense", 0.6)], pace: slow, energy: intense)
        let dance = SongFacts(feels: [label("warm"), label("playful", 0.7)], pace: intense, energy: intense)
        let quiet = SongFacts(feels: [label("wistful")], pace: slow, energy: slow)
        for (request, match, miss) in [
            ("slow", heavy, dance), ("fast", dance, heavy), ("lively", heavy, quiet), ("calm", quiet, dance),
            ("happy", dance, heavy), ("sad", quiet, heavy), ("warm", dance, heavy), ("dark", heavy, dance),
            ("aggressive", heavy, dance), ("aggressiv musik", heavy, quiet)
        ] {
            let rule = try fit(request)
            XCTAssertGreaterThan(rule.bonus(for: match), 0, request)
            XCTAssertLessThanOrEqual(rule.bonus(for: match), 0.22, request)
            XCTAssertEqual(rule.bonus(for: miss), 0, request)
            XCTAssertEqual(rule.bonus(for: SongFacts()), 0)
            XCTAssertEqual(rule.bonus(for: nil), 0)
        }
        let aggressive = try fit("aggressive gym music")
        XCTAssertEqual(aggressive.bonus(for: SongFacts(feels: [label("dark")], energy: slow)), 0)
        XCTAssertEqual(aggressive.bonus(for: SongFacts(feels: [label("tense")])), 0)
        XCTAssertGreaterThan(aggressive.bonus(for: SongFacts(feels: [label("tense")], energy: intense)), 0)
        let calm = try fit("calm")
        XCTAssertGreaterThan(calm.bonus(for: SongFacts(feels: [label("calm")])), calm.bonus(for: quiet))
        XCTAssertEqual(try fit("happy").bonus(for: SongFacts(feels: [label("bright", 9)])), 0.22)
    }

    func testTwoStylesBothMatterAcrossTurns() throws {
        for words in ["kinda soul, kinda pop", "lidt pop og lidt soul"] {
            let initial = Direction(try XCTUnwrap(Direction.understand(words)))
            let changed = initial.following(try XCTUnwrap(Direction.understand("a bit slower")))
            XCTAssertEqual(initial.style, changed.style)
            let rule = try XCTUnwrap(DirectionFit(changed))
            let soul = rule.bonus(for: SongFacts(genres: [label("soul")]))
            let pop = rule.bonus(for: SongFacts(genres: [label("pop")]))
            let both = rule.bonus(for: SongFacts(genres: [label("soul"), label("pop")]))
            XCTAssertGreaterThan(soul, 0)
            XCTAssertEqual(soul, pop)
            XCTAssertEqual(both, soul + pop, accuracy: 1e-9)
            XCTAssertEqual(rule.bonus(for: SongFacts(genres: [label("pop"), label("pop")])), pop)
        }
        XCTAssertNil(Direction.understand("soul and pop and rock"))
    }

    func testRankerUsesRecordingBeforeTitleWithNoTasteHistory() throws {
        var scene = DJContext.listening(direction: "sad")
        scene.knowledge = RecordShop()
        let title = Track.sample("literal", "Happy", by: "Unknown")
        let recording = Track.sample("hit", "Superstition", by: "Stevie Wonder")
        let alternatives = [title, recording].map { CandidateTrack(track: $0, source: .core) }
        scene.direction = Direction(try XCTUnwrap(Direction.understand("happy")))
        func first(_ candidates: [CandidateTrack], exact: Bool = false) -> String? {
            DJCandidateRanker.rankAndMix(candidates: candidates, context: scene, reason: .autonomous,
                                         targetCount: 1, pinDirectRequestFirst: exact).tracks.first?.id
        }
        XCTAssertEqual(first(alternatives), "hit")
        scene.activeDirection = "happy"
        scene.direction = nil
        XCTAssertEqual(first(alternatives), "hit")
        let pinned = CandidateTrack(track: title, source: .core, isDirectRequest: true)
        XCTAssertEqual(first([alternatives[1], pinned], exact: true), "literal")
        scene.taste.bannedArtists = ["Stevie Wonder"]
        XCTAssertEqual(first(alternatives), "literal")
        let blocked = CandidateTrack(track: recording, source: .core, isDirectRequest: true)
        XCTAssertEqual(first([blocked, alternatives[0]], exact: true), "literal")
    }

    func testDisallowedProvidersNeverReachDirectionFacts() throws {
        struct Forbidden: SongKnowledge {
            func facts(for track: Track) -> SongFacts? {
                XCTFail("Should not inspect \(track.id)")
                return nil
            }
        }
        var scene = DJContext.listening(direction: "slow and calm")
        scene.knowledge = Forbidden()
        let spotify = Track.fixture(id: "s", provider: .spotify)
        let set = DJCandidateRanker.rankAndMix(candidates: [.init(track: spotify, source: .core)],
                                                context: scene, reason: .autonomous)
        XCTAssertEqual(set.tracks.map(\.id), ["s"])
    }

    /// The app always ranks with what it knows about songs. That has to stay unnoticeable.
    func testRankingWithSongKnowledgeStaysQuick() {
        let artists = ["Nina Simone", "Daft Punk", "Chet Baker", "The Beatles", "Sade", "Radiohead", "Bill Withers", "ABBA", "Kavinsky", "Nobody Yet"]
        let titles = ["Feeling Good", "One More Time", "Almost Blue", "Hey Jude", "Smooth Operator", "Creep", "Lovely Day", "Dancing Queen", "Nightcall", "Unknown"]
        let pool = (0..<60).map { i in
            CandidateTrack(track: .fixture(id: "\(i)", title: i < 10 ? titles[i] : "\(titles[i % 10]) \(i)", artist: artists[i % 10]),
                           source: i % 2 == 0 ? .core : .discoveryTwoHop, tasteProximity: 0.8)
        }
        let shop = RecordShop(), examples = (0..<120).map { i in
            LocalTasteModel.Example(track: pool[i % 60].track, kind: i % 3 == 0 ? .earlySkip : .loved, discovery: false, date: Date(timeIntervalSinceNow: Double(i - 120) * 600))
        }
        var context = DJContext.listening(to: pool[0].track)
        context.taste.localModel = LocalTasteModel.fit(examples, now: Date(), knowledge: shop)
        context.knowledge = shop
        let clock = ContinuousClock()
        let times = (0..<30).map { _ in clock.measure { _ = DJCandidateRanker.rankAndMix(candidates: pool, context: context, reason: .refill) } }.sorted()
        XCTAssertLessThan(times[15], .milliseconds(12))
    }
}

extension Track {
    /// With everything the ranker looks at.
    static func sample(_ id: String, _ title: String = "Track", by artist: String = "Artist", album: String? = "Album",
                       seconds: Double? = 210, year: Int? = 2020) -> Track {
        Track(id: id, uri: "ytm:track:\(id)", title: title, artist: artist, album: album, durationSeconds: seconds, provider: .youtubeMusic, releaseYear: year)
    }
}

extension TasteSnapshot {
    static var newcomer: Self {
        Self(recentTracks: [], likedTracks: [], preferenceNotes: [], bannedArtists: [], recentlySkipped: [], recentlyLoved: [], recentlyCompleted: [])
    }
}

extension DJContext {
    static func listening(to song: Track? = nil, taste: TasteSnapshot = .newcomer, direction: String? = nil) -> Self {
        Self(currentTrack: song, recentQueueHistory: [], taste: taste, currentVibe: .sereneSky, activeDirection: direction, timeOfDayLabel: "evening")
    }
}
