import AVFoundation
import Foundation
import XCTest
@testable import Mai

@MainActor
final class DJCandidateRankerTests: XCTestCase {

    // MARK: - Fixtures

    private func fixedDate(year: Int = 2026, month: Int = 6, day: Int = 15, hour: Int = 14) -> Date {
        Calendar.current.date(
            from: DateComponents(year: year, month: month, day: day, hour: hour, minute: 0, second: 0)
        )!
    }

    private func makeTrack(
        id: String,
        title: String = "Track",
        artist: String = "Artist",
        album: String? = "Album",
        duration: Double = 210,
        releaseYear: Int? = 2020
    ) -> Track {
        Track(
            id: id,
            uri: "ytm:track:\(id)",
            title: title,
            artist: artist,
            album: album,
            durationSeconds: duration,
            provider: .youtubeMusic,
            artworkURL: nil,
            releaseYear: releaseYear
        )
    }

    private func makeTaste(
        preferenceNotes: [String] = [],
        bannedArtists: [String] = [],
        recentPlayedTrackDates: [String: Date] = [:],
        recentPlayedArtistCounts: [String: Int] = [:],
        recentArtistLastPlayed: [String: Date] = [:],
        artistSkipPenalties: [String: Double] = [:],
        artistLoveAffinities: [String: Double] = [:],
        explorationTemperature: Double = 0.30,
        isStagnating: Bool = false,
        consecutiveEarlySkips: Int = 0
    ) -> TasteSnapshot {
        TasteSnapshot(
            recentTracks: [],
            likedTracks: [],
            preferenceNotes: preferenceNotes,
            bannedArtists: bannedArtists,
            recentlySkipped: [],
            recentlyLoved: [],
            recentlyCompleted: [],
            recentPlayedTrackDates: recentPlayedTrackDates,
            recentPlayedArtistCounts: recentPlayedArtistCounts,
            recentArtistLastPlayed: recentArtistLastPlayed,
            artistSkipPenalties: artistSkipPenalties,
            artistLoveAffinities: artistLoveAffinities,
            explorationTemperature: explorationTemperature,
            isStagnating: isStagnating,
            consecutiveEarlySkips: consecutiveEarlySkips
        )
    }

    private func makeContext(
        currentTrack: Track? = nil,
        taste: TasteSnapshot? = nil,
        activeDirection: String? = nil,
        multimodal: MultimodalContext = .default
    ) -> DJContext {
        DJContext(
            currentTrack: currentTrack,
            recentQueueHistory: [],
            taste: taste ?? makeTaste(),
            currentVibe: .sereneSky,
            activeDirection: activeDirection,
            timeOfDayLabel: multimodal.timeOfDayLabel,
            multimodal: multimodal
        )
    }

    // MARK: - 1. Author Diversity Discount (0.55^k) & Hard Artist Cap

    func testAuthorDiversityPreventsSingleArtistMonopolizingSet() {
        let now = fixedDate()
        let taste = makeTaste(
            artistLoveAffinities: [
                "khruangbin": 1.5,
                "hermano": 0.4,
                "glass beams": 0.4,
                "balthvs": 0.4,
                "skinshape": 0.4,
                "arc de soleil": 0.4,
                "yussef dayes": 0.4
            ]
        )
        let context = makeContext(taste: taste)

        let candidates: [CandidateTrack] = [
            // 4 high-affinity tracks by the same artist
            CandidateTrack(track: makeTrack(id: "k1", title: "Time", artist: "Khruangbin"), source: .core, tasteProximity: 0.95),
            CandidateTrack(track: makeTrack(id: "k2", title: "August 10", artist: "Khruangbin"), source: .core, tasteProximity: 0.94),
            CandidateTrack(track: makeTrack(id: "k3", title: "People Everywhere", artist: "Khruangbin"), source: .core, tasteProximity: 0.93),
            CandidateTrack(track: makeTrack(id: "k4", title: "White Gloves", artist: "Khruangbin"), source: .core, tasteProximity: 0.92),
            // 6 tracks by distinct peers
            CandidateTrack(track: makeTrack(id: "o1", title: "Dunes", artist: "Hermano"), source: .core, tasteProximity: 0.78),
            CandidateTrack(track: makeTrack(id: "o2", title: "Mirage", artist: "Glass Beams"), source: .core, tasteProximity: 0.77),
            CandidateTrack(track: makeTrack(id: "o3", title: "Olas", artist: "BALTHVS"), source: .core, tasteProximity: 0.76),
            CandidateTrack(track: makeTrack(id: "o4", title: "I Didn't Know", artist: "Skinshape"), source: .core, tasteProximity: 0.75),
            CandidateTrack(track: makeTrack(id: "o5", title: "Strolling", artist: "Arc De Soleil"), source: .core, tasteProximity: 0.74),
            CandidateTrack(track: makeTrack(id: "o6", title: "Black Classical", artist: "Yussef Dayes"), source: .core, tasteProximity: 0.73)
        ]

        let result = DJCandidateRanker.rankAndMix(
            candidates: candidates,
            context: context,
            reason: .autonomous,
            targetCount: 8,
            now: now
        )

        XCTAssertEqual(result.tracks.count, 8)
        let khruangbinCount = result.tracks.filter { $0.primaryArtistNormalized == "khruangbin" }.count
        XCTAssertLessThanOrEqual(khruangbinCount, 2, "Hard artist cap and 0.55^k discount must prevent 4 tracks by one artist.")

        let distinctArtists = Set(result.tracks.map(\.primaryArtistNormalized))
        XCTAssertGreaterThanOrEqual(distinctArtists.count, 7, "0.55^k discount should let diverse peers beat discounted repeat tracks.")

        // Adjacent tracks should not repeat the same artist when alternatives exist.
        for idx in 1..<result.tracks.count {
            XCTAssertNotEqual(
                result.tracks[idx].primaryArtistNormalized,
                result.tracks[idx - 1].primaryArtistNormalized,
                "Arc sequencing should avoid back-to-back tracks by the same artist."
            )
        }
    }

    // MARK: - 2. Taste-Gated Catalog Newness

    func testTasteGatedCatalogNewnessRewardsOnTasteFreshAndBlocksOffTasteSpam() {
        let now = fixedDate(year: 2026, month: 6, day: 15, hour: 14)
        let context = makeContext()

        let onTaste2026 = makeTrack(id: "fresh-hit", title: "Velvet Horizon", artist: "New Aligned Artist", releaseYear: 2026)
        let staleTrack = makeTrack(id: "stale-ok", title: "Old Familiar", artist: "Catalog Artist", releaseYear: 2014)
        let offTaste2026 = makeTrack(id: "chart-spam", title: "Viral Meme Pop", artist: "Off Taste Pop", releaseYear: 2026)
        let solidCoreA = makeTrack(id: "core-a", title: "Warm Tape", artist: "Core Artist A", releaseYear: 2019)
        let solidCoreB = makeTrack(id: "core-b", title: "Analog Glow", artist: "Core Artist B", releaseYear: 2018)
        let solidDisc = makeTrack(id: "disc-a", title: "Dusk Echo", artist: "Adjacent Artist", releaseYear: 2021)

        let candidates: [CandidateTrack] = [
            CandidateTrack(track: staleTrack, source: .core, tasteProximity: 0.80),
            CandidateTrack(track: onTaste2026, source: .freshRelease, tasteProximity: 0.85),
            CandidateTrack(track: offTaste2026, source: .freshRelease, tasteProximity: 0.10),
            CandidateTrack(track: solidCoreA, source: .core, tasteProximity: 0.75),
            CandidateTrack(track: solidCoreB, source: .core, tasteProximity: 0.72),
            CandidateTrack(track: solidDisc, source: .discoveryTwoHop, tasteProximity: 0.74)
        ]

        // Autonomous mode with targetCount = 4 should drop off-taste 2026 spam completely and rank on-taste 2026 first.
        let top4 = DJCandidateRanker.rankAndMix(
            candidates: candidates,
            context: context,
            reason: .autonomous,
            targetCount: 4,
            now: now
        )

        XCTAssertEqual(top4.tracks.first?.id, onTaste2026.id, "On-taste 2026 release must beat stale catalog track.")
        XCTAssertFalse(
            top4.tracks.contains(where: { $0.id == offTaste2026.id }),
            "Off-taste 2026 release (tasteProximity = 0.10) must not hijack slots over aligned tracks."
        )

        // Even when targetCount = 6 in discoverFresh mode, floor-aware fallback must drop off-taste 2026
        // spam (< 0.45) completely whenever qualifying candidates exist.
        let all6 = DJCandidateRanker.rankAndMix(
            candidates: candidates,
            context: context,
            reason: .discoverFresh,
            targetCount: 6,
            now: now
        )
        XCTAssertEqual(all6.tracks.count, 5, "Below-floor off-taste tracks must be dropped when qualifying tracks exist.")
        XCTAssertFalse(all6.tracks.contains(where: { $0.id == offTaste2026.id }))
        let onTasteIdx = try! XCTUnwrap(all6.tracks.firstIndex(where: { $0.id == onTaste2026.id }))
        let staleIdx = try! XCTUnwrap(all6.tracks.firstIndex(where: { $0.id == staleTrack.id }))
        XCTAssertLessThan(onTasteIdx, staleIdx)

        // Absolute last resort: if total qualifying candidates == 0, relax floor so playback never stalls empty.
        let lastResort = DJCandidateRanker.rankAndMix(
            candidates: [CandidateTrack(track: offTaste2026, source: .freshRelease, tasteProximity: 0.10)],
            context: context,
            reason: .autonomous,
            targetCount: 4,
            now: now
        )
        XCTAssertEqual(lastResort.tracks.map(\.id), [offTaste2026.id])
    }

    // MARK: - 3. Exposure Fatigue, 4h Soft-Cooldown, Bans & Current-Track Filtering

    func testExposureFatigueAndCooldownDemoteRecentlyPlayedTracksAndArtists() {
        let now = fixedDate()
        let twoHoursAgo = now.addingTimeInterval(-2 * 3600)
        let tenHoursAgo = now.addingTimeInterval(-10 * 3600)

        let currentTrack = makeTrack(id: "now-playing", title: "Current", artist: "Current Artist")
        let bannedTrack = makeTrack(id: "banned-1", title: "Photograph", artist: "Nickelback")
        let cooldownTrack = makeTrack(id: "cooldown-1", title: "Just Played", artist: "Cooldown Artist")
        let fatiguedTrack = makeTrack(id: "fatigued-1", title: "Overplayed", artist: "Overplayed Artist")
        let unheardA = makeTrack(id: "fresh-a", title: "Unheard Sunrise", artist: "Fresh Artist A")
        let unheardB = makeTrack(id: "fresh-b", title: "Unheard Breeze", artist: "Fresh Artist B")
        let unheardC = makeTrack(id: "fresh-c", title: "Unheard Tide", artist: "Fresh Artist C")

        let taste = makeTaste(
            bannedArtists: ["nickelback"],
            recentPlayedTrackDates: [
                cooldownTrack.id: twoHoursAgo,
                fatiguedTrack.id: tenHoursAgo
            ],
            recentPlayedArtistCounts: [
                "overplayed artist": 4,
                "cooldown artist": 1
            ],
            recentArtistLastPlayed: [
                "overplayed artist": tenHoursAgo,
                "cooldown artist": twoHoursAgo
            ]
        )
        let context = makeContext(currentTrack: currentTrack, taste: taste)

        let candidates: [CandidateTrack] = [
            CandidateTrack(track: currentTrack, source: .core, tasteProximity: 0.95),
            CandidateTrack(track: bannedTrack, source: .core, tasteProximity: 0.95),
            CandidateTrack(track: cooldownTrack, source: .core, tasteProximity: 0.95),
            CandidateTrack(track: fatiguedTrack, source: .core, tasteProximity: 0.90),
            CandidateTrack(track: unheardA, source: .core, tasteProximity: 0.72),
            CandidateTrack(track: unheardB, source: .core, tasteProximity: 0.71),
            CandidateTrack(track: unheardC, source: .core, tasteProximity: 0.70)
        ]

        // 4 fresh non-banned candidates exist (fatigued + 3 unheard), so with targetCount = 4,
        // the 4h soft-cooldown track must stay in reserve and NOT be picked.
        let result = DJCandidateRanker.rankAndMix(
            candidates: candidates,
            context: context,
            reason: .autonomous,
            targetCount: 4,
            now: now
        )

        let ids = result.tracks.map(\.id)
        XCTAssertFalse(ids.contains(currentTrack.id), "Current track must be filtered out unless direct request.")
        XCTAssertFalse(ids.contains(bannedTrack.id), "Banned artist must be filtered out.")
        XCTAssertFalse(ids.contains(cooldownTrack.id), "Track played <4h ago must stay in reserve pool when fresh pool >= targetCount.")
        XCTAssertEqual(ids.count, 4)

        let fatiguedIdx = try! XCTUnwrap(ids.firstIndex(of: fatiguedTrack.id))
        let unheardIndices = [unheardA.id, unheardB.id, unheardC.id].compactMap { ids.firstIndex(of: $0) }
        XCTAssertEqual(unheardIndices.count, 3)
        XCTAssertTrue(
            unheardIndices.allSatisfy { $0 < fatiguedIdx },
            "All unheard tracks/artists must outrank the recently played & fatigued artist."
        )

        // When targetCount exceeds fresh candidates (5 > 4), the reserve cooldown track fills the remaining slot.
        let fallbackResult = DJCandidateRanker.rankAndMix(
            candidates: candidates,
            context: context,
            reason: .autonomous,
            targetCount: 5,
            now: now
        )
        XCTAssertEqual(fallbackResult.tracks.count, 5)
        XCTAssertTrue(
            fallbackResult.tracks.contains(where: { $0.id == cooldownTrack.id }),
            "Reserve pool should supply fallback tracks when fresh candidates are fewer than targetCount."
        )
    }

    // MARK: - 4. Stagnation & Early-Skip Pivot

    func testStagnationAndEarlySkipPivotPrioritizeOutOfNetworkDiscoveryArtists() {
        let now = fixedDate()
        let skippedCurrent = makeTrack(id: "stag-current", title: "Repeat Loop", artist: "Stagnant Artist")
        let stagnantOther = makeTrack(id: "stag-2", title: "Same Sound", artist: "Stagnant Artist")
        let stagnantPeer = makeTrack(id: "stag-peer", title: "Same Loop Two", artist: "Echo Artist")
        let discoveryOne = makeTrack(id: "disc-1", title: "New Territory", artist: "Fresh Discovery One")
        let discoveryTwo = makeTrack(id: "disc-2", title: "Adjacent Signal", artist: "Fresh Discovery Two")
        let freshDrop = makeTrack(id: "fresh-1", title: "Brand New Cut", artist: "Fresh Discovery Three", releaseYear: 2026)

        let candidates: [CandidateTrack] = [
            CandidateTrack(track: stagnantOther, source: .core, tasteProximity: 0.90),
            CandidateTrack(track: stagnantPeer, source: .core, tasteProximity: 0.88),
            CandidateTrack(track: discoveryOne, source: .discoveryTwoHop, tasteProximity: 0.72),
            CandidateTrack(track: discoveryTwo, source: .discoveryBridge, tasteProximity: 0.70),
            CandidateTrack(track: freshDrop, source: .freshRelease, tasteProximity: 0.72)
        ]

        // Case A: Stagnating taste snapshot
        let stagnatingTaste = makeTaste(
            recentPlayedArtistCounts: ["stagnant artist": 4, "echo artist": 3],
            recentArtistLastPlayed: [
                "stagnant artist": now.addingTimeInterval(-1800),
                "echo artist": now.addingTimeInterval(-3600)
            ],
            artistLoveAffinities: ["stagnant artist": 1.3, "echo artist": 1.1],
            isStagnating: true,
            consecutiveEarlySkips: 2
        )
        let stagnatingResult = DJCandidateRanker.rankAndMix(
            candidates: candidates,
            context: makeContext(currentTrack: skippedCurrent, taste: stagnatingTaste),
            reason: .autonomous,
            targetCount: 5,
            now: now
        )

        XCTAssertTrue(
            stagnatingResult.discoveryTrackIDs.contains(stagnatingResult.tracks[0].id),
            "When stagnating, Slot 0 must pivot immediately to an out-of-network discovery artist."
        )
        XCTAssertNotEqual(stagnatingResult.tracks[0].primaryArtistNormalized, "stagnant artist")
        let stagnantIdxA = try! XCTUnwrap(stagnatingResult.tracks.firstIndex(where: { $0.id == stagnantOther.id }))
        let discOneIdxA = try! XCTUnwrap(stagnatingResult.tracks.firstIndex(where: { $0.id == discoveryOne.id }))
        XCTAssertLessThan(discOneIdxA, stagnantIdxA)

        // Case B: Early-skip reason even before consecutive-skip threshold triggers stagnation
        let earlySkipTaste = makeTaste(
            artistLoveAffinities: ["stagnant artist": 1.2],
            isStagnating: false
        )
        let earlySkipResult = DJCandidateRanker.rankAndMix(
            candidates: candidates,
            context: makeContext(currentTrack: skippedCurrent, taste: earlySkipTaste),
            reason: .earlySkip(skippedCurrent),
            targetCount: 5,
            now: now
        )

        XCTAssertTrue(
            earlySkipResult.discoveryTrackIDs.contains(earlySkipResult.tracks[0].id),
            "Early skip must pivot Slot 0 to a discovery artist instead of replaying the skipped artist."
        )
        let stagnantIdxB = try! XCTUnwrap(earlySkipResult.tracks.firstIndex(where: { $0.id == stagnantOther.id }))
        let discOneIdxB = try! XCTUnwrap(earlySkipResult.tracks.firstIndex(where: { $0.id == discoveryOne.id }))
        XCTAssertLessThan(discOneIdxB, stagnantIdxB)
    }

    // MARK: - 5. Interleaved Arc, Direct-Request Pinning & discoveryTrackIDs Accuracy

    func testInterleavedArcPinsDirectRequestFirstAndTracksDiscoveryIDsAccurately() {
        let now = fixedDate()
        let taste = makeTaste(
            artistLoveAffinities: [
                "direct artist": 1.2,
                "core artist 2": 1.1,
                "core artist 3": 1.0,
                "core artist 4": 0.95
            ],
            explorationTemperature: 0.30
        )
        let context = makeContext(taste: taste)

        let directTrack = makeTrack(id: "direct-0", title: "Requested Song", artist: "Direct Artist", releaseYear: 2019)
        let core2 = makeTrack(id: "core-2", title: "Core Two", artist: "Core Artist 2", releaseYear: 2018)
        let core3 = makeTrack(id: "core-3", title: "Core Three", artist: "Core Artist 3", releaseYear: 2017)
        let core4 = makeTrack(id: "core-4", title: "Core Four", artist: "Core Artist 4", releaseYear: 2016)
        let disc1 = makeTrack(id: "disc-1", title: "Discovery One", artist: "Disc Artist 1", releaseYear: 2022)
        let disc2 = makeTrack(id: "disc-2", title: "Discovery Two", artist: "Disc Artist 2", releaseYear: 2021)
        let fresh1 = makeTrack(id: "fresh-1", title: "Fresh One", artist: "Fresh Artist 1", releaseYear: 2026)
        let fresh2 = makeTrack(id: "fresh-2", title: "Fresh Two", artist: "Fresh Artist 2", releaseYear: 2026)

        // Include a duplicate of directTrack tagged as discovery to verify direct-core deduplication priority.
        let candidates: [CandidateTrack] = [
            CandidateTrack(track: directTrack, source: .discoveryTwoHop, tasteProximity: 0.99, isDirectRequest: false),
            CandidateTrack(track: directTrack, source: .core, tasteProximity: 0.80, isDirectRequest: true),
            CandidateTrack(track: core2, source: .core, tasteProximity: 0.82),
            CandidateTrack(track: core3, source: .core, tasteProximity: 0.80),
            CandidateTrack(track: core4, source: .core, tasteProximity: 0.78),
            CandidateTrack(track: disc1, source: .discoveryTwoHop, tasteProximity: 0.72),
            CandidateTrack(track: disc2, source: .discoveryBridge, tasteProximity: 0.70),
            CandidateTrack(track: fresh1, source: .freshRelease, tasteProximity: 0.78),
            CandidateTrack(track: fresh2, source: .freshRelease, tasteProximity: 0.75)
        ]

        let result = DJCandidateRanker.rankAndMix(
            candidates: candidates,
            context: context,
            reason: .autonomous,
            targetCount: 8,
            pinDirectRequestFirst: true,
            now: now
        )

        XCTAssertEqual(result.tracks.count, 8)
        XCTAssertEqual(Set(result.tracks.map(\.id)).count, 8, "Duplicates must be collapsed to unique tracks.")
        XCTAssertEqual(result.tracks[0].id, directTrack.id, "Pinned direct request must occupy Slot 0.")

        // discoveryTrackIDs must include discovery + fresh tracks, never direct request or core tracks.
        let expectedDiscoveryIDs: Set<String> = [disc1.id, disc2.id, fresh1.id, fresh2.id]
        XCTAssertEqual(result.discoveryTrackIDs, expectedDiscoveryIDs)
        XCTAssertFalse(result.discoveryTrackIDs.contains(directTrack.id))

        // Verify interleaved arc (not clumped at the end: at least one discovery/fresh track in first 4 slots,
        // and at least one core track in second half).
        let firstHalfDiscoveryCount = result.tracks.prefix(4).filter { result.discoveryTrackIDs.contains($0.id) }.count
        let secondHalfCoreCount = result.tracks.suffix(4).filter { !result.discoveryTrackIDs.contains($0.id) }.count
        XCTAssertGreaterThanOrEqual(firstHalfDiscoveryCount, 1, "Discovery/fresh tracks must be woven into the first half of the arc.")
        XCTAssertGreaterThanOrEqual(secondHalfCoreCount, 1, "Core anchors must also appear in the second half so discovery isn't clumped at the end.")
    }

    // MARK: - 6. Multimodal Route Classification & Running/Walking Duration Fit

    func testMultimodalRouteClassificationAndActivityDurationFit() {
        // Pure audio route classification
        XCTAssertEqual(MultimodalContextProvider.classifyRoute(portTypes: [.carAudio]), .carAudio)
        XCTAssertEqual(MultimodalContextProvider.classifyRoute(portTypes: [.airPlay]), .airPlay)
        XCTAssertEqual(MultimodalContextProvider.classifyRoute(portTypes: [.headphones]), .headphones)
        XCTAssertEqual(MultimodalContextProvider.classifyRoute(portTypes: [.bluetoothA2DP]), .headphones)
        XCTAssertEqual(MultimodalContextProvider.classifyRoute(portTypes: [.bluetoothHFP]), .headphones)
        XCTAssertEqual(MultimodalContextProvider.classifyRoute(portTypes: [.bluetoothLE]), .headphones)
        XCTAssertEqual(MultimodalContextProvider.classifyRoute(portTypes: [.lineOut]), .speaker)
        XCTAssertEqual(MultimodalContextProvider.classifyRoute(portTypes: [.HDMI]), .speaker)
        XCTAssertEqual(MultimodalContextProvider.classifyRoute(portTypes: [.usbAudio]), .speaker)
        XCTAssertEqual(MultimodalContextProvider.classifyRoute(portTypes: [.builtInSpeaker]), .builtIn)
        XCTAssertEqual(MultimodalContextProvider.classifyRoute(portTypes: [.builtInReceiver]), .builtIn)
        XCTAssertEqual(MultimodalContextProvider.classifyRoute(portTypes: []), .builtIn)
        // Priority checks when multiple ports are present
        XCTAssertEqual(MultimodalContextProvider.classifyRoute(portTypes: [.builtInSpeaker, .bluetoothA2DP]), .headphones)
        XCTAssertEqual(MultimodalContextProvider.classifyRoute(portTypes: [.bluetoothHFP, .carAudio]), .carAudio)

        // Pure motion classification
        XCTAssertEqual(
            MultimodalContextProvider.classifyMotion(running: true, cycling: false, walking: false, automotive: false, stationary: false),
            .running
        )
        XCTAssertEqual(
            MultimodalContextProvider.classifyMotion(running: false, cycling: false, walking: true, automotive: false, stationary: false),
            .walking
        )

        // Snapshot calendar weekday vs weekend and lifecycle safety
        let provider = MultimodalContextProvider()
        provider.startMonitoring()
        let weekdaySnap = provider.currentSnapshot(now: fixedDate(year: 2026, month: 6, day: 15, hour: 9))
        XCTAssertFalse(weekdaySnap.isWeekend)
        XCTAssertEqual(weekdaySnap.dayOfWeekLabel, "Monday")
        XCTAssertEqual(weekdaySnap.timeOfDayLabel, "morning")
        let weekendSnap = provider.currentSnapshot(now: fixedDate(year: 2026, month: 6, day: 13, hour: 20))
        XCTAssertTrue(weekendSnap.isWeekend)
        XCTAssertEqual(weekendSnap.dayOfWeekLabel, "Saturday")
        XCTAssertEqual(weekendSnap.timeOfDayLabel, "evening")
        provider.stopMonitoring()
        XCTAssertFalse(provider.isMonitoring)

        // Running duration fit: crisp 3m30s (210s) must beat sprawling 9m (540s) track
        let now = fixedDate()
        let crispTrack = makeTrack(id: "run-crisp", title: "Stride", artist: "Runner Artist A", duration: 210)
        let longTrack = makeTrack(id: "run-long", title: "Infinite Drone", artist: "Runner Artist B", duration: 540)
        let runCandidates = [
            CandidateTrack(track: longTrack, source: .core, tasteProximity: 0.75),
            CandidateTrack(track: crispTrack, source: .core, tasteProximity: 0.75)
        ]
        let runningContext = makeContext(
            multimodal: MultimodalContext(
                activity: .running,
                audioRoute: .headphones,
                dayOfWeekLabel: "Monday",
                timeOfDayLabel: "morning",
                isWeekend: false,
                ambientBrightness: 0.8
            )
        )
        let runResult = DJCandidateRanker.rankAndMix(
            candidates: runCandidates,
            context: runningContext,
            reason: .autonomous,
            targetCount: 2,
            now: now
        )
        XCTAssertEqual(runResult.tracks.map(\.id), [crispTrack.id, longTrack.id])

        // Walking duration fit: groovy 5m (300s) beats very short 90s interlude
        let walkGroove = makeTrack(id: "walk-groove", title: "Sidewalk Groove", artist: "Walk Artist A", duration: 300)
        let shortInterlude = makeTrack(id: "walk-short", title: "Brief Skit", artist: "Walk Artist B", duration: 90)
        let walkingContext = makeContext(
            multimodal: MultimodalContext(
                activity: .walking,
                audioRoute: .headphones,
                dayOfWeekLabel: "Monday",
                timeOfDayLabel: "late afternoon",
                isWeekend: false,
                ambientBrightness: 0.6
            )
        )
        let walkResult = DJCandidateRanker.rankAndMix(
            candidates: [
                CandidateTrack(track: shortInterlude, source: .core, tasteProximity: 0.75),
                CandidateTrack(track: walkGroove, source: .core, tasteProximity: 0.75)
            ],
            context: walkingContext,
            reason: .autonomous,
            targetCount: 2,
            now: now
        )
        XCTAssertEqual(walkResult.tracks.map(\.id), [walkGroove.id, shortInterlude.id])
    }

    // MARK: - 7. Adaptive Curiosity Bandit & Stagnation Detector in TasteMemoryStore

    func testTasteMemoryCuriosityBanditAndStagnationDetection() {
        let store = TasteMemoryStore(inMemory: true)
        let baseDate = fixedDate()

        // Default temperature starts at 0.30, not stagnating
        let initial = store.snapshot(recentFromProvider: [], likedFromProvider: [], now: baseDate)
        XCTAssertEqual(initial.explorationTemperature, 0.30, accuracy: 0.001)
        XCTAssertFalse(initial.isStagnating)
        XCTAssertEqual(initial.consecutiveEarlySkips, 0)

        // Loving a discovery track warms explorationTemperature (+0.06 -> 0.36)
        let discLoved = makeTrack(id: "d-love", title: "New Gem", artist: "Discovery Gem")
        store.recordPlayStart(track: discLoved, wasDiscovery: true, at: baseDate)
        store.recordSignal(track: discLoved, kind: .loved, wasDiscovery: true, at: baseDate.addingTimeInterval(60))

        let afterLove = store.snapshot(recentFromProvider: [], likedFromProvider: [], now: baseDate.addingTimeInterval(120))
        XCTAssertEqual(afterLove.explorationTemperature, 0.36, accuracy: 0.001)
        XCTAssertGreaterThan(afterLove.artistLoveAffinities["discovery gem"] ?? 0, 1.0)
        XCTAssertNotNil(afterLove.recentPlayedTrackDates[discLoved.id])

        // Early-skipping two discovery tracks cools explorationTemperature (-0.05 each -> 0.26)
        // and 2 consecutive early skips triggers isStagnating == true!
        let skip1 = makeTrack(id: "d-skip-1", title: "Miss One", artist: "Skip Artist One")
        let skip2 = makeTrack(id: "d-skip-2", title: "Miss Two", artist: "Skip Artist Two")
        store.recordSignal(track: skip1, kind: .earlySkip, wasDiscovery: true, at: baseDate.addingTimeInterval(180))
        store.recordSignal(track: skip2, kind: .earlySkip, wasDiscovery: true, at: baseDate.addingTimeInterval(240))

        let afterSkips = store.snapshot(recentFromProvider: [], likedFromProvider: [], now: baseDate.addingTimeInterval(300))
        XCTAssertEqual(afterSkips.explorationTemperature, 0.26, accuracy: 0.001)
        XCTAssertEqual(afterSkips.consecutiveEarlySkips, 2)
        XCTAssertTrue(afterSkips.isStagnating, "2 consecutive early skips must trigger isStagnating.")
        XCTAssertGreaterThan(afterSkips.artistSkipPenalties["skip artist one"] ?? 0, 0.5)

        // Completing a discovery track ends the streak of skips. It may have played to an empty room, so it isn't praise.
        let comp = makeTrack(id: "d-comp", title: "Solid Fit", artist: "Steady Artist")
        store.recordSignal(track: comp, kind: .completed, wasDiscovery: true, at: baseDate.addingTimeInterval(400))
        let afterComplete = store.snapshot(recentFromProvider: [], likedFromProvider: [], now: baseDate.addingTimeInterval(460))
        XCTAssertEqual(afterComplete.consecutiveEarlySkips, 0)
        XCTAssertFalse(afterComplete.isStagnating)
        XCTAssertEqual(afterComplete.explorationTemperature, 0.26, accuracy: 0.001)

        // Reset and test artist-cluster stagnation: 6 plays across <= 2 artists WITH at least 1 early skip
        // within 7 days triggers isStagnating == true even when consecutiveEarlySkips == 0.
        XCTAssertNoThrow(try store.resetAll())
        for idx in 0..<6 {
            let artist = idx.isMultiple(of: 2) ? "Loop Artist A" : "Loop Artist B"
            let track = makeTrack(id: "loop-\(idx)", title: "Track \(idx)", artist: artist)
            let timestamp = baseDate.addingTimeInterval(Double(idx) * 200)
            store.recordPlayStart(track: track, wasDiscovery: false, at: timestamp)
            let outcome: ListeningSignalKind = (idx == 2) ? .earlySkip : .completed
            store.recordSignal(track: track, kind: outcome, wasDiscovery: false, at: timestamp.addingTimeInterval(30))
        }
        let clustered = store.snapshot(recentFromProvider: [], likedFromProvider: [], now: baseDate.addingTimeInterval(1500))
        XCTAssertEqual(clustered.consecutiveEarlySkips, 0)
        XCTAssertTrue(clustered.isStagnating, "6 recent plays across <= 2 artists with an early skip must trigger echo-chamber stagnation.")

        // Adding a 3rd artist breaks <= 2 artist clustering once recent 6 spans 3 artists
        let breakTrack = makeTrack(id: "break-1", title: "Fresh Air", artist: "Third Artist")
        store.recordPlayStart(track: breakTrack, wasDiscovery: true, at: baseDate.addingTimeInterval(1600))
        let unclustered = store.snapshot(recentFromProvider: [], likedFromProvider: [], now: baseDate.addingTimeInterval(1700))
        XCTAssertFalse(unclustered.isStagnating, "6 recent plays spanning 3 distinct artists should clear artist-cluster stagnation.")
    }

    // MARK: - 8. P0-1 Production Fresh-Release Scoring & Early-Skip Guard

    func testProductionScoreFreshReleasesBlocksUnrelatedDropsFromReservedSlotsAndEarlySkipOpener() {
        let now = fixedDate(year: 2026, month: 6, day: 15, hour: 14)
        let taste = makeTaste(
            preferenceNotes: ["warm analog synthwave and french touch"],
            artistLoveAffinities: [
                "khruangbin": 1.2,
                "weakly played": 0.15 // <= 0.2 threshold must NOT qualify as taste match
            ]
        )
        let context = makeContext(
            taste: taste,
            activeDirection: "late night Khruangbin and Daft Punk grooves"
        )

        let unrelatedDrop = makeTrack(
            id: "explore-soundtrack",
            title: "Main Title (Original Motion Picture Soundtrack)",
            artist: "Hans Zimmer",
            releaseYear: 2026
        )
        let weakAffinityDrop = makeTrack(
            id: "explore-weak",
            title: "Faint Signal",
            artist: "Weakly Played",
            releaseYear: 2026
        )
        let lovedArtistDrop = makeTrack(
            id: "explore-loved",
            title: "Solstice",
            artist: "Khruangbin",
            releaseYear: 2026
        )
        let relatedArtistDrop = makeTrack(
            id: "explore-related",
            title: "Night Mirage",
            artist: "Glass Beams",
            releaseYear: 2026
        )
        let directionMatchDrop = makeTrack(
            id: "explore-direction",
            title: "Circuit",
            artist: "Daft Punk",
            releaseYear: 2026
        )

        let scoredAuto = DJPromptHelpers.scoreFreshReleases(
            [unrelatedDrop, weakAffinityDrop, lovedArtistDrop, relatedArtistDrop, directionMatchDrop],
            context: context,
            reason: .autonomous,
            relatedArtists: ["Glass Beams"]
        )
        let autoByID = Dictionary(uniqueKeysWithValues: scoredAuto.map { ($0.track.id, $0.tasteProximity) })
        XCTAssertEqual(autoByID[unrelatedDrop.id] ?? -1, 0.12, accuracy: 0.001, "Unrelated /explore/new drop must score 0.12.")
        XCTAssertEqual(autoByID[weakAffinityDrop.id] ?? -1, 0.12, accuracy: 0.001, "Affinity <= 0.2 must not count as a fresh taste match.")
        XCTAssertEqual(autoByID[lovedArtistDrop.id] ?? -1, 0.85, accuracy: 0.001)
        XCTAssertEqual(autoByID[relatedArtistDrop.id] ?? -1, 0.85, accuracy: 0.001)
        XCTAssertEqual(autoByID[directionMatchDrop.id] ?? -1, 0.85, accuracy: 0.001)

        // In .discoverFresh mode, unrelated drops score 0.30 — still strictly below the 0.45 ranker floor.
        let scoredDiscoverFresh = DJPromptHelpers.scoreFreshReleases(
            [unrelatedDrop],
            context: context,
            reason: .discoverFresh
        )
        XCTAssertEqual(scoredDiscoverFresh.first?.tasteProximity ?? -1, 0.30, accuracy: 0.001)

        // Prove unrelated 0.12 /explore/new drops CANNOT enter reserved fresh slots (unused slots reassign to core/discovery)
        // AND CANNOT win an early-skip Slot 0 opener over an on-taste 2-hop track (0.82).
        let skippedTrack = makeTrack(id: "skipped-now", title: "Skipped One", artist: "Skipped Artist")
        let twoHopTrack = makeTrack(id: "two-hop-82", title: "Mahal", artist: "Glass Beams", releaseYear: 2022)
        let coreTracks = (1...5).map { idx in
            CandidateTrack(
                track: makeTrack(id: "core-\(idx)", title: "Core Cut \(idx)", artist: "Core Artist \(idx)", releaseYear: 2020),
                source: .core,
                tasteProximity: 0.78
            )
        }
        let unrelatedCandidates = DJPromptHelpers.scoreFreshReleases(
            [
                unrelatedDrop,
                makeTrack(id: "explore-soundtrack-2", title: "End Credits", artist: "Movie Composer", releaseYear: 2026)
            ],
            context: context,
            reason: .earlySkip(skippedTrack)
        )
        let combinedCandidates = coreTracks
            + [CandidateTrack(track: twoHopTrack, source: .discoveryTwoHop, tasteProximity: 0.82)]
            + unrelatedCandidates

        let autonomousSet = DJCandidateRanker.rankAndMix(
            candidates: combinedCandidates,
            context: context,
            reason: .autonomous,
            targetCount: 6,
            now: now
        )
        XCTAssertEqual(autonomousSet.tracks.count, 6, "Unused fresh slots must reassign to qualifying core/discovery tracks.")
        XCTAssertFalse(
            autonomousSet.tracks.contains(where: { $0.id == unrelatedDrop.id || $0.id == "explore-soundtrack-2" }),
            "Unrelated 0.12 /explore/new drops must NEVER enter reserved fresh slots."
        )

        let earlySkipSet = DJCandidateRanker.rankAndMix(
            candidates: combinedCandidates,
            context: context,
            reason: .earlySkip(skippedTrack),
            targetCount: 6,
            now: now
        )
        XCTAssertEqual(
            earlySkipSet.tracks.first?.id,
            twoHopTrack.id,
            "On-taste 2-hop discovery track (0.82) must win the early-skip opener over unrelated /explore/new drops (0.12)."
        )
        XCTAssertFalse(
            earlySkipSet.tracks.contains(where: { $0.id == unrelatedDrop.id }),
            "Unrelated /explore/new drop must stay excluded during early-skip pivot."
        )

        // Verify shared DJPromptHelpers utilities
        XCTAssertTrue(DJPromptHelpers.isDiscoveryRequest("Surprise me with something fresh"))
        XCTAssertFalse(DJPromptHelpers.isDiscoveryRequest("Play something new by Khruangbin"))
        let overplayedTaste = makeTaste(recentPlayedArtistCounts: ["khruangbin": 4, "bicep": 2])
        XCTAssertEqual(DJPromptHelpers.overplayedArtistsSummary(from: overplayedTaste, limit: 2), "khruangbin (4x), bicep (2x)")
    }

    // MARK: - 9. Word-Boundary Ban Matching

    func testWordBoundaryBanMatchingBlocksAirWhileAllowingFairAndChair() {
        let now = fixedDate()
        let airArtist = makeTrack(id: "ban-air-1", title: "Sexy Boy", artist: "Air")
        let airInTitle = makeTrack(id: "ban-air-2", title: "Playground Love — Air", artist: "Compilation")
        let fairTrack = makeTrack(id: "allow-fair", title: "Fair Trade", artist: "Fair")
        let chairTrack = makeTrack(id: "allow-chair", title: "Chair", artist: "Chairlift")

        XCTAssertTrue(DJCandidateRanker.isBanned(airArtist, bannedTerms: ["Air"]))
        XCTAssertTrue(DJCandidateRanker.isBanned(airInTitle, bannedTerms: ["Air"]))
        XCTAssertFalse(DJCandidateRanker.isBanned(fairTrack, bannedTerms: ["Air"]), "Banning 'Air' must NOT ban 'Fair'.")
        XCTAssertFalse(DJCandidateRanker.isBanned(chairTrack, bannedTerms: ["Air"]), "Banning 'Air' must NOT ban 'Chair'.")

        // Punctuation/special-character artist names also match safely on boundaries.
        let acdcTrack = makeTrack(id: "ban-acdc", title: "Back in Black", artist: "AC/DC")
        XCTAssertTrue(DJCandidateRanker.isBanned(acdcTrack, bannedTerms: ["AC/DC"]))

        let context = makeContext(taste: makeTaste(bannedArtists: ["Air"]))
        let result = DJCandidateRanker.rankAndMix(
            candidates: [
                CandidateTrack(track: airArtist, source: .core, tasteProximity: 0.95),
                CandidateTrack(track: airInTitle, source: .core, tasteProximity: 0.92),
                CandidateTrack(track: fairTrack, source: .core, tasteProximity: 0.78),
                CandidateTrack(track: chairTrack, source: .core, tasteProximity: 0.76)
            ],
            context: context,
            reason: .autonomous,
            targetCount: 4,
            now: now
        )
        XCTAssertEqual(Set(result.tracks.map(\.id)), Set([fairTrack.id, chairTrack.id]))

        // Verify lightweight TasteMemoryStore.bannedArtists() predicate fetch
        let store = TasteMemoryStore(inMemory: true)
        store.addPreference("likes french house", isBan: false)
        store.addPreference("Air", isBan: true)
        XCTAssertEqual(store.bannedArtists(), ["Air"])
    }

    // MARK: - 10. Normalized (Title, PrimaryArtist) Deduplication

    func testNormalizedDedupCollapsesAudioAndMusicVideoDuplicates() {
        let now = fixedDate()
        let audioTrack = makeTrack(id: "ytm-audio-1", title: "Instant Crush", artist: "Daft Punk, Julian Casablancas")
        let videoTrack = makeTrack(id: "ytm-video-1", title: "Instant Crush (Official Video)", artist: "Daft Punk")
        let bracketAudio = makeTrack(id: "ytm-audio-2", title: "Instant Crush [Official Audio]", artist: "Daft Punk")
        let otherTrack = makeTrack(id: "ytm-other", title: "Get Lucky", artist: "Daft Punk")

        XCTAssertEqual(audioTrack.normalizedDedupKey, videoTrack.normalizedDedupKey)
        XCTAssertEqual(audioTrack.normalizedDedupKey, bracketAudio.normalizedDedupKey)
        XCTAssertNotEqual(audioTrack.normalizedDedupKey, otherTrack.normalizedDedupKey)
        for version in ["Instant Crush (Live)", "Instant Crush - Live", "Instant Crush (Club Remix)", "Instant Crúsh"] {
            XCTAssertEqual(makeTrack(id: version, title: version, artist: "Daft Punk").normalizedDedupKey, audioTrack.normalizedDedupKey, version)
        }
        XCTAssertNotEqual(makeTrack(id: "2", title: "Instant Crush (Part Two)", artist: "Daft Punk").normalizedDedupKey, audioTrack.normalizedDedupKey)

        let result = DJCandidateRanker.rankAndMix(
            candidates: [
                CandidateTrack(track: videoTrack, source: .discoveryTwoHop, tasteProximity: 0.92, isDirectRequest: false),
                CandidateTrack(track: audioTrack, source: .core, tasteProximity: 0.80, isDirectRequest: true),
                CandidateTrack(track: bracketAudio, source: .freshRelease, tasteProximity: 0.88, isDirectRequest: false),
                CandidateTrack(track: otherTrack, source: .core, tasteProximity: 0.75)
            ],
            context: makeContext(),
            reason: .autonomous,
            targetCount: 4,
            pinDirectRequestFirst: true,
            now: now
        )

        XCTAssertEqual(result.tracks.count, 2, "Audio and Official Video/Audio variants must collapse into one track.")
        XCTAssertEqual(result.tracks.first?.id, audioTrack.id, "Direct request `.core` variant must win deduplication.")
        XCTAssertFalse(result.discoveryTrackIDs.contains(audioTrack.id))

        // Verify DJPlan accepts directRequestTrackID cleanly with default nil compatibility.
        let planWithDirect = DJPlan(
            tracks: result.tracks,
            spokenIntro: nil,
            mood: .golden,
            updatedDirection: nil,
            discoveryTrackIDs: result.discoveryTrackIDs,
            directRequestTrackID: audioTrack.id
        )
        XCTAssertEqual(planWithDirect.directRequestTrackID, audioTrack.id)
    }

    func testAMixHasNoStrangersSingingTheirSongs() {
        let theirs = makeTrack(id: "mine", title: "Instant Crush (feat. Julian Casablancas)", artist: "Daft Punk, Julian Casablancas")
        var taste = makeTaste()
        taste.recentTracks = [theirs]
        let shelf = [
            makeTrack(id: "a", title: "Instant Crush", artist: "Glaceo"), makeTrack(id: "b", title: "Instant Crush (Cover)", artist: "Ruben Dunn"),
            makeTrack(id: "live", title: "Instant Crush (Live)", artist: "Julian Casablancas"), makeTrack(id: "c", title: "Get Lucky", artist: "Daft Punk"), makeTrack(id: "d", title: "Kerala", artist: "Bonobo")
        ].map { CandidateTrack(track: $0, source: .core, tasteProximity: 0.8) }
        var context = makeContext(taste: taste)
        let mix = DJCandidateRanker.rankAndMix(candidates: shelf, context: context, reason: .autonomous, now: fixedDate())
        XCTAssertTrue(Set(mix.tracks.map(\.id)).isDisjoint(with: ["a", "b"]))
        XCTAssertTrue(Set(mix.tracks.map(\.id)).isSuperset(of: ["c", "d"]))
        // Jazz is full of standards that everybody plays.
        context.direction = Direction(style: "jazz")
        let own = makeTrack(id: "blue", title: "Autumn Leaves", artist: "Cannonball Adderley"), other = makeTrack(id: "evans", title: "Autumn Leaves", artist: "Bill Evans")
        context.taste.recentTracks = [own]
        let set = DJCandidateRanker.rankAndMix(candidates: [CandidateTrack(track: other, source: .core, tasteProximity: 0.8)], context: context, reason: .autonomous, now: fixedDate())
        XCTAssertEqual(set.tracks.map(\.id), ["evans"])
    }

    // MARK: - 11. Idempotent Heart/Love Taps in TasteMemoryStore

    func testIdempotentHeartTapsOnlyWarmExplorationTemperatureOnce() {
        let store = TasteMemoryStore(inMemory: true)
        let baseDate = fixedDate()
        let discoveryTrack = makeTrack(id: "disc-heart", title: "Golden Hour", artist: "Discovery Gem")

        store.recordPlayStart(track: discoveryTrack, wasDiscovery: true, at: baseDate)
        for tap in 1...5 {
            store.recordSignal(
                track: discoveryTrack,
                kind: .loved,
                wasDiscovery: true,
                at: baseDate.addingTimeInterval(Double(tap) * 5)
            )
        }
        // Finishing the already-loved song must also not double-warm temperature.
        store.recordSignal(
            track: discoveryTrack,
            kind: .completed,
            wasDiscovery: true,
            at: baseDate.addingTimeInterval(200)
        )

        let snap = store.snapshot(recentFromProvider: [], likedFromProvider: [], now: baseDate.addingTimeInterval(220))
        XCTAssertEqual(
            snap.explorationTemperature,
            0.36,
            accuracy: 0.001,
            "5 consecutive .loved taps (+ finishing) on the same discovery track must warm explorationTemperature ONCE (+0.06)."
        )

        // Verify transitioning .completed -> .loved is allowed once and capped cleanly, and repeated .earlySkip is idempotent.
        let track2 = makeTrack(id: "disc-upgrade", title: "Slow Burn", artist: "Discovery Two")
        store.recordPlayStart(track: track2, wasDiscovery: true, at: baseDate.addingTimeInterval(300))
        store.recordSignal(track: track2, kind: .completed, wasDiscovery: true, at: baseDate.addingTimeInterval(500))
        store.recordSignal(track: track2, kind: .loved, wasDiscovery: true, at: baseDate.addingTimeInterval(510))
        store.recordSignal(track: track2, kind: .loved, wasDiscovery: true, at: baseDate.addingTimeInterval(515))

        let afterUpgrade = store.snapshot(recentFromProvider: [], likedFromProvider: [], now: baseDate.addingTimeInterval(530))
        XCTAssertEqual(afterUpgrade.explorationTemperature, 0.42, accuracy: 0.001)

        let skipTrack = makeTrack(id: "disc-skip-dup", title: "Skip Once", artist: "Skip Artist")
        store.recordPlayStart(track: skipTrack, wasDiscovery: true, at: baseDate.addingTimeInterval(600))
        store.recordSignal(track: skipTrack, kind: .earlySkip, wasDiscovery: true, at: baseDate.addingTimeInterval(610))
        store.recordSignal(track: skipTrack, kind: .earlySkip, wasDiscovery: true, at: baseDate.addingTimeInterval(612))

        let afterDupSkip = store.snapshot(recentFromProvider: [], likedFromProvider: [], now: baseDate.addingTimeInterval(620))
        XCTAssertEqual(afterDupSkip.consecutiveEarlySkips, 1, "Duplicate .earlySkip on the same play must not increment consecutiveEarlySkips twice.")
        XCTAssertEqual(afterDupSkip.explorationTemperature, 0.37, accuracy: 0.001)
    }

    // MARK: - 12. Happy Single-Artist Session & Expired (>7d) Ledger Stagnation Guards

    func testHappySingleArtistSessionAndExpiredLedgerDoNotTriggerStagnation() {
        let store = TasteMemoryStore(inMemory: true)
        let now = fixedDate()

        // Case A: Happily finishing 6 tracks of 1 artist (0 early skips) must NEVER trigger stagnation.
        for idx in 0..<6 {
            let track = makeTrack(id: "album-\(idx)", title: "Album Track \(idx)", artist: "Favorite Band")
            let playedAt = now.addingTimeInterval(-Double(6 - idx) * 240)
            store.recordPlayStart(track: track, wasDiscovery: false, at: playedAt)
            store.recordSignal(track: track, kind: .completed, wasDiscovery: false, at: playedAt.addingTimeInterval(200))
        }
        let happySnap = store.snapshot(recentFromProvider: [], likedFromProvider: [], now: now)
        XCTAssertEqual(happySnap.consecutiveEarlySkips, 0)
        XCTAssertFalse(happySnap.isStagnating, "Happily completing 6 tracks of 1 artist must NOT trigger isStagnating.")

        // Case B: 6 ledger entries older than 7 days (even with an early skip) must NOT trigger stagnation.
        XCTAssertNoThrow(try store.resetAll())
        let eightDaysAgo = now.addingTimeInterval(-8 * 24 * 3600)
        for idx in 0..<6 {
            let track = makeTrack(id: "old-\(idx)", title: "Old Track \(idx)", artist: "Old Artist")
            let playedAt = eightDaysAgo.addingTimeInterval(Double(idx) * 200)
            store.recordPlayStart(track: track, wasDiscovery: false, at: playedAt)
            let kind: ListeningSignalKind = (idx == 2) ? .earlySkip : .completed
            store.recordSignal(track: track, kind: kind, wasDiscovery: false, at: playedAt.addingTimeInterval(30))
        }
        let expiredSnap = store.snapshot(recentFromProvider: [], likedFromProvider: [], now: now)
        XCTAssertEqual(expiredSnap.consecutiveEarlySkips, 0)
        XCTAssertFalse(expiredSnap.isStagnating, "Ledger entries older than 7 days must NOT trigger isStagnating.")

        // Verify forced ledger prune deletes >14d rows cleanly.
        let twentyDaysAgo = now.addingTimeInterval(-20 * 24 * 3600)
        let ancientTrack = makeTrack(id: "ancient-1", title: "Ancient", artist: "Ancient Artist")
        store.recordPlayStart(track: ancientTrack, wasDiscovery: false, at: twentyDaysAgo)
        store.pruneLedgerIfNeeded(now: now, force: true)
        let prunedSnap = store.snapshot(recentFromProvider: [], likedFromProvider: [], now: now)
        XCTAssertNil(prunedSnap.recentPlayedTrackDates[ancientTrack.id])
    }

    // MARK: - 13. MultimodalContextProvider Stop Clears Stale Activity

    func testMultimodalStopMonitoringClearsStaleActivityAndIgnoresStaleUpdates() {
        let provider = MultimodalContextProvider()
        XCTAssertEqual(provider.currentActivity, .unknown)

        provider.startMonitoring()
        XCTAssertTrue(provider.isMonitoring)

        // Simulate an active running update while monitoring
        provider.handleMotionUpdate(.running)
        XCTAssertEqual(provider.currentActivity, .running)
        XCTAssertEqual(provider.currentSnapshot(now: fixedDate()).activity, .running)

        // Stopping must immediately clear stale `.running` activity back to `.unknown`
        provider.stopMonitoring()
        XCTAssertFalse(provider.isMonitoring)
        XCTAssertEqual(provider.currentActivity, .unknown)
        XCTAssertEqual(provider.currentSnapshot(now: fixedDate()).activity, .unknown)

        // Any delayed callback arriving after stop must be ignored
        provider.handleMotionUpdate(.walking)
        XCTAssertEqual(provider.currentActivity, .unknown)

        // Restarting with a fresh generation must ignore callbacks carrying a stale generation ID
        provider.startMonitoring()
        provider.handleMotionUpdate(.running, generation: 0)
        XCTAssertEqual(provider.currentActivity, .unknown)
        provider.stopMonitoring()
    }
}

extension DJCandidateRankerTests {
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
        var scene = makeContext(activeDirection: "sad")
        scene.knowledge = RecordShop()
        let title = makeTrack(id: "literal", title: "Happy", artist: "Unknown")
        let recording = makeTrack(id: "hit", title: "Superstition", artist: "Stevie Wonder")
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
        scene.taste = makeTaste(bannedArtists: ["Stevie Wonder"])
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
        var scene = makeContext(activeDirection: "slow and calm")
        scene.knowledge = Forbidden()
        let spotify = Track.fixture(id: "s", provider: .spotify)
        let set = DJCandidateRanker.rankAndMix(candidates: [.init(track: spotify, source: .core)],
                                                context: scene, reason: .autonomous)
        XCTAssertEqual(set.tracks.map(\.id), ["s"])
    }
}
