import XCTest
@testable import Mai

@MainActor
final class PersonalMixTests: XCTestCase {
    private nonisolated static func song(_ id: String, _ artist: String, title: String? = nil,
                             provider: MusicProviderKind = .youtubeMusic) -> Track {
        Track(id: id, uri: "song:" + id, title: title ?? "Recording number " + id, artist: artist,
              album: nil, durationSeconds: 240, provider: provider)
    }

    private func scene(_ liked: [Track] = []) -> DJContext {
        let taste = TasteSnapshot(recentTracks: [], likedTracks: liked, preferenceNotes: [],
                                  bannedArtists: [], recentlySkipped: [], recentlyLoved: [], recentlyCompleted: [])
        return DJContext(currentTrack: nil, recentQueueHistory: [], taste: taste, currentVibe: .sereneSky,
                         activeDirection: nil, timeOfDayLabel: "evening")
    }

    private func tools(_ related: [Track] = []) -> DJTools {
        DJTools(searchCatalog: { _, _ in [] }, fetchRelated: { _, _ in related })
    }

    private func event(_ track: Track, days: Int, hour: Int = 20, skip: Bool = false, requested: Bool = false) -> RecallPlay {
        let date = Calendar.current.date(bySettingHour: hour, minute: 5, second: 0,
                                         of: Date().addingTimeInterval(-86400 * Double(days)))!
        return RecallPlay(id: UUID(), track: track, startedAt: date, session: nil, position: nil,
                          requested: requested, heard: skip ? 4 : 240, end: skip ? .skipped : .completed)
    }

    func testAppleAndFallbackUseRealRecordingsWithoutLanguageOrGlobalNewReleases() async throws {
        let heart = Self.song("1", "Blue Circle")
        let answer = Self.song("2", "Red Circle")
        let service = DJTools(searchCatalog: { name, _ in
            XCTAssertEqual(name, heart.leadArtist)
            return [Self.song("3", "Imposter"), heart]
        }, fetchRelated: { seed, _ in
            XCTAssertEqual(seed.id, heart.id)
            return [answer]
        }, fetchNewReleases: { _ in XCTFail(); return [] })
        let engines: [any AgentEngine] = [OnDeviceFoundationAgent(), LocalHeuristicAgent()]
        for engine in engines {
            let plan = try await engine.planNextSet(reason: .autonomous, context: scene([heart]), tools: service)
            XCTAssertEqual(plan.tracks, [heart, answer])
            XCTAssertEqual(plan.discoveryTrackIDs, [answer.id])
            XCTAssertEqual(plan.spokenIntro, PersonalMix.Reason.heart.line)
        }
    }

    func testNoCoverAliasSkippedSongArtistTitleSpamOrBanCanFillAShortSet() async throws {
        let heart = Self.song("1", "North Quartet", title: "Green Taxi")
        let skip = Self.song("2", "South", title: "Red Taxi")
        var input = scene([heart])
        input.taste.bannedArtists = ["East Town"]
        input.taste.recentlySkipped = [skip.summaryLine]
        let bad = [
            Self.song("3", "Imposter", title: "Green Taxi (Previously Unreleased)"),
            Self.song("4", "Other", title: "North Quartet"),
            Self.song("5", "South", title: "Red Taxi (2012 Remaster)"),
            Self.song("6", "East Town, West"), Self.song("7", "Rain Sounds"),
            Self.song("8", "Fitness House"), Self.song("9", "West", title: "At Home (Sped-Up)"),
            Self.song("10", "Uptown Karaoke"), Self.song("11", "Workout Remixes")
        ]
        // Something new may still be no cover of what they love.
        for reason in [SetPlanReason.autonomous, .discoverFresh] {
            let mix = try await PersonalMix.make(reason, context: input, tools: tools(bad), history: MixHistory(provider: .youtubeMusic))
            XCTAssertEqual(mix.picks.map(\.song.id), [heart.id], "\(reason)")
            XCTAssertTrue(mix.late)
        }
    }

    func testEveningNeedsRepeatedEvidenceAndReturnSurvivesThreeWeeks() async throws {
        let jazz = Self.song("1", "Little Keys"), rock = Self.song("2", "Big Riffs")
        let plays = (21...28).flatMap { [event(jazz, days: $0), event(rock, days: $0, hour: 10)] }
        let history = MixHistory(provider: .youtubeMusic, plays: plays, turn: 1)
        let mix = try await PersonalMix.make(.autonomous, context: scene(), tools: tools(), history: history)
        XCTAssertEqual(mix.picks.first?.song.id, jazz.id)
        XCTAssertEqual(mix.picks.first?.reason, .time("evening"))
        let thin = MixHistory(provider: .youtubeMusic, plays: [event(rock, days: 24, requested: true)])
        let one = try await PersonalMix.make(.autonomous, context: scene(), tools: tools(), history: thin)
        XCTAssertEqual(one.picks.first?.reason, .requested)
        let balanced = MixHistory(provider: .youtubeMusic, plays: plays + (21...28).map { event(jazz, days: $0, hour: 10) })
        XCTAssertTrue(MixTaste(scene(), reason: .autonomous, history: balanced).regulars.isEmpty)
    }

    func testReplaysRotateAndSurpriseKeepsTheSameRoots() async throws {
        let loved = (0..<8).map { Self.song("h\($0)", "Home \($0)") }
        let unknown = (0..<10).map { Self.song("n\($0)", "Neighbour \($0)") }
        var starts = Set<String>()
        for turn in 0..<5 {
            let mix = try await PersonalMix.make(.autonomous, context: scene(loved), tools: tools(unknown),
                                                 history: MixHistory(provider: .youtubeMusic, turn: turn))
            let first = try XCTUnwrap(mix.picks.first)
            XCTAssertTrue(loved.contains(first.song))
            starts.insert(first.song.id)
            XCTAssertEqual(mix.picks.count, 8)
            XCTAssertLessThanOrEqual(mix.plan.discoveryTrackIDs.count, 5)
        }
        XCTAssertEqual(starts.count, 5)
        let surprise = try await PersonalMix.make(.discoverFresh, context: scene(loved), tools: tools(unknown), history: MixHistory(provider: .youtubeMusic))
        XCTAssertGreaterThanOrEqual(surprise.plan.discoveryTrackIDs.count, 6)
        for pick in surprise.picks where pick.discovery {
            guard case .related(let title) = pick.reason else { return XCTFail("Missing source") }
            XCTAssertTrue(loved.contains { $0.title == title })
        }
    }

    func testSkipIsNeverASeedAndCrowdingIncludesThePreviousQueue() async throws {
        let skipped = Self.song("1", "Tired")
        let other = Self.song("2", "Another")
        let busy = (0..<5).map { Self.song("b\($0)", "Busy Band") }
        var input = scene([skipped, other])
        input.currentTrack = skipped
        input.recentQueueHistory = [skipped, busy[0], busy[1]]
        let rest = (0..<16).map { Self.song("f\($0)", "Fresh \($0)") }
        let service = DJTools(searchCatalog: { name, _ in XCTAssertNotEqual(name, skipped.artist); return [] },
                              fetchRelated: { t, _ in
            XCTAssertEqual(t, other)
            return busy + [Self.song("3", "Tired")] + rest
        })
        let result = try await PersonalMix.make(.earlySkip(skipped), context: input, tools: service, history: MixHistory(provider: .youtubeMusic))
        XCTAssertEqual(result.picks.count, 8)
        XCTAssertFalse(result.picks.contains { $0.song.artist == "Tired" })
        let run = input.recentQueueHistory.reversed().map(\.leadKey) + result.picks.map(\.song.leadKey)
        for end in run.indices {
            let recent = run[max(0, end - 9)...end]
            XCTAssertLessThanOrEqual(recent.filter { $0 == run[end] }.count, 2)
        }
    }

    func testWhatPlayedYesterdayRests() async throws {
        let fresh = Self.song("1", "Morning Band"), worn = Self.song("2", "Evening Band")
        let now = Calendar.current.component(.hour, from: .now)
        let history = MixHistory(provider: .youtubeMusic, plays: [event(worn, days: 1, hour: now)])
        let mix = try await PersonalMix.make(.autonomous, context: scene([fresh, worn]), tools: tools(), history: history)
        XCTAssertEqual(mix.picks.map(\.song), [fresh])
    }

    /// Skipping one song says little about whoever made it. Skipping two says enough for now.
    func testWhoeverIsSkippedTwiceStaysAway() async throws {
        let heart = Self.song("1", "Home Band"), other = Self.song("5", "Tired")
        let skips = [event(Self.song("2", "Tired"), days: 3, skip: true), event(Self.song("3", "Tired"), days: 4, skip: true)]
        for (count, isWelcome) in [(1, true), (2, false)] {
            let history = MixHistory(provider: .youtubeMusic, plays: Array(skips.prefix(count)))
            let mix = try await PersonalMix.make(.autonomous, context: scene([heart]), tools: tools([other]), history: history)
            XCTAssertEqual(mix.picks.contains { $0.song == other }, isWelcome, "\(count) skipped")
        }
    }

    /// They were loved once, and blocked later.
    func testNobodyBlockedIsLookedUp() async throws {
        var input = scene([Self.song("1", "Home Band")])
        input.taste.recentlyLoved = ["Old Song — Blocked Band"]
        input.taste.bannedArtists = ["Blocked Band"]
        let service = DJTools(searchCatalog: { name, _ in XCTAssertNotEqual(name, "Blocked Band"); return [] }, fetchRelated: { _, _ in [] })
        _ = try await PersonalMix.make(.autonomous, context: input, tools: service, history: MixHistory(provider: .youtubeMusic))
    }

    func testAnExplicitEndingGetsItsOwnRunThenReturnsToFavourites() async throws {
        let end = Self.song("0", "Closing credits")
        let old = (0..<8).map { Self.song("f\($0)", "Band \($0)") }
        let same = (0..<12).map { Self.song("r\($0)", "Cousin \($0)") }
        let service = DJTools(searchCatalog: { _, _ in [] }, fetchRelated: { t, _ in t == end ? same : [] })
        var input = scene(old)
        input.currentTrack = end
        let mix = try await PersonalMix.make(.refill, context: input, tools: service, history: MixHistory(provider: .youtubeMusic, following: end))
        XCTAssertEqual(mix.picks.prefix(3).map(\.reason), Array(repeating: .follows(end.artist), count: 3))
        XCTAssertTrue(mix.picks.suffix(4).contains { old.contains($0.song) })
    }

    func testColdStartDoesNotTreatNegativeHistoryAsTaste() async throws {
        let disliked = Self.song("1", "Unwanted")
        var input = scene()
        input.taste.recentTracks = [disliked]
        let song = Self.song("3", "Local Trio")
        let service = DJTools(searchCatalog: { _, _ in XCTFail(); return [] }, fetchRelated: { _, _ in XCTFail(); return [] },
                              searchPlaylists: { label, _ in label == "danske hits" ? [disliked, song] : [] })
        let history = MixHistory(provider: .youtubeMusic, plays: [event(disliked, days: 6, skip: true)], danish: true)
        let mix = try await PersonalMix.make(.autonomous, context: input, tools: service, history: history)
        XCTAssertEqual(mix.picks.map(\.song), [song])
        XCTAssertEqual(mix.picks.first?.reason, .first("danske hits"))
    }

    func testSpotifyUsesDeclaredMusicOnlyAndNoSongKnowledge() async throws {
        struct Forbidden: SongKnowledge {
            func facts(for track: Track) -> SongFacts? { XCTFail(); return nil }
        }
        let secret = Self.song("1", "Unasked", provider: .spotify)
        let yes = Self.song("2", "Named Band", provider: .spotify)
        var input = scene([secret])
        input.knowledge = Forbidden()
        input.taste.recentTracks = [secret]
        input.taste.artistLoveAffinities = ["unasked": 10]
        let service = DJTools(searchCatalog: { q, _ in
            XCTAssertEqual(q, yes.artist)
            return [yes, secret]
        }, fetchRelated: { _, _ in XCTFail(); return [] })
        let history = MixHistory(provider: .spotify, plays: [event(secret, days: 8)], artists: [yes.artist])
        let mix = try await PersonalMix.make(.autonomous, context: input, tools: service, history: history)
        XCTAssertEqual(mix.picks.map(\.song), [yes])
    }

    func testAListReturningNothingDoesNotPoisonTheNextTry() async throws {
        let input = scene()
        let unavailable = try await PersonalMix.make(.autonomous, context: input, tools: tools(), history: MixHistory(provider: .youtubeMusic))
        XCTAssertTrue(unavailable.late)
        XCTAssertTrue(unavailable.picks.isEmpty)
        let song = Self.song("ok", "One Good Band")
        let working = DJTools(searchCatalog: { _, _ in [] }, fetchRelated: { _, _ in [] },
                              searchPlaylists: { _, _ in [song] })
        let retry = try await PersonalMix.make(.autonomous, context: input, tools: working, history: MixHistory(provider: .youtubeMusic))
        XCTAssertFalse(retry.late)
        XCTAssertEqual(retry.picks.map(\.song), [song])
    }

    func testNotesOnlySendRecognisedMusicToTheService() async throws {
        var input = scene()
        input.taste.preferenceNotes = ["I hate metal", "I love jazz at my secret project", "I prefer calm music"]
        let service = DJTools(searchCatalog: { _, _ in XCTFail(); return [] }, fetchRelated: { _, _ in XCTFail(); return [] },
                              searchPlaylists: { name, _ in
            XCTAssertTrue(["jazz", "calm songs"].contains(name))
            return [Self.song(name, "A Band")]
        })
        let mix = try await PersonalMix.make(.autonomous, context: input, tools: service, history: MixHistory(provider: .youtubeMusic))
        XCTAssertEqual(Set(mix.picks.map(\.song.id)), ["jazz", "calm songs"])
    }

    func testHangingSourceCannotHoldTheFirstAnswerOrAHeart() async throws {
        let heart = Self.song("h", "Home Band"), neighbour = Self.song("r", "Away Band")
        for ready in [true, false] {
            let service = DJTools(searchCatalog: { _, _ in
                await Task.detached { try? await Task.sleep(for: .seconds(2)) }.value
                return []
            }, fetchRelated: { _, _ in ready ? [neighbour] : [] })
            let start = ContinuousClock.now
            let mix = try await PersonalMix.make(.autonomous, context: scene([heart]), tools: service, history: MixHistory(provider: .youtubeMusic))
            XCTAssertLessThan(start.duration(to: .now), .seconds(1))
            XCTAssertEqual(mix.picks.first?.song, heart)
            XCTAssertTrue(mix.late)
        }
    }
}
