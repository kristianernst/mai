import Foundation
import XCTest
@testable import Mai

@MainActor
final class LocalTasteModelTests: XCTestCase {

    // MARK: - Deterministic Test Helpers & Metrics

    /// Seeded SplitMix64 PRNG so every noisy/permutation benchmark is 100% reproducible.
    private struct DeterministicRNG {
        private var state: UInt64

        init(seed: UInt64) {
            self.state = seed
        }

        mutating func nextUInt64() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }

        mutating func nextUnitDouble() -> Double {
            Double(nextUInt64() >> 11) / Double(1 << 53)
        }

        mutating func shuffle<T>(_ items: inout [T]) {
            guard items.count > 1 else { return }
            for idx in stride(from: items.count - 1, through: 1, by: -1) {
                let swapIdx = Int(nextUInt64() % UInt64(idx + 1))
                if swapIdx != idx {
                    items.swapAt(idx, swapIdx)
                }
            }
        }
    }

    private func fixedDate(year: Int = 2026, month: Int = 6, day: Int = 15, hour: Int = 14) -> Date {
        Calendar.current.date(
            from: DateComponents(year: year, month: month, day: day, hour: hour, minute: 0, second: 0)
        )!
    }

    private func makeTrack(
        id: String,
        title: String,
        artist: String,
        album: String? = nil,
        duration: Double? = 210,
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
        bannedArtists: [String] = [],
        recentPlayedTrackDates: [String: Date] = [:],
        recentPlayedArtistCounts: [String: Int] = [:],
        recentArtistLastPlayed: [String: Date] = [:],
        artistSkipPenalties: [String: Double] = [:],
        artistLoveAffinities: [String: Double] = [:],
        localModel: LocalTasteModel = .init()
    ) -> TasteSnapshot {
        var taste = TasteSnapshot(
            recentTracks: [],
            likedTracks: [],
            preferenceNotes: [],
            bannedArtists: bannedArtists,
            recentlySkipped: [],
            recentlyLoved: [],
            recentlyCompleted: [],
            recentPlayedTrackDates: recentPlayedTrackDates,
            recentPlayedArtistCounts: recentPlayedArtistCounts,
            recentArtistLastPlayed: recentArtistLastPlayed,
            artistSkipPenalties: artistSkipPenalties,
            artistLoveAffinities: artistLoveAffinities,
            explorationTemperature: 0.30,
            isStagnating: false,
            consecutiveEarlySkips: 0
        )
        taste.localModel = localModel
        return taste
    }

    private func makeContext(
        currentTrack: Track? = nil,
        taste: TasteSnapshot? = nil
    ) -> DJContext {
        DJContext(
            currentTrack: currentTrack,
            recentQueueHistory: [],
            taste: taste ?? makeTaste(),
            currentVibe: .sereneSky,
            activeDirection: nil,
            timeOfDayLabel: "evening",
            multimodal: .default
        )
    }

    /// Pairwise concordance (ROC-AUC) across all `(positive, negative)` pairs; ties score `0.5`.
    private func pairwiseAUC(positives: [Double], negatives: [Double]) -> Double {
        guard !positives.isEmpty, !negatives.isEmpty else { return 0.5 }
        var wins = 0.0
        let total = Double(positives.count * negatives.count)
        for p in positives {
            for n in negatives {
                if p > n + 1e-12 {
                    wins += 1.0
                } else if abs(p - n) <= 1e-12 {
                    wins += 0.5
                }
            }
        }
        return wins / total
    }

    /// Normalized Discounted Cumulative Gain at `k` over ranked track IDs with ground-truth relevance.
    private func ndcgAtK(rankedTrackIDs: [String], relevanceByID: [String: Double], k: Int) -> Double {
        let limit = min(k, rankedTrackIDs.count)
        guard limit > 0 else { return 0.0 }

        func dcg(_ gains: [Double]) -> Double {
            var sum = 0.0
            for (idx, rel) in gains.enumerated() {
                sum += (pow(2.0, rel) - 1.0) / log2(Double(idx + 2))
            }
            return sum
        }

        let actualGains = rankedTrackIDs.prefix(limit).map { relevanceByID[$0] ?? 0.0 }
        let idealGains = Array(relevanceByID.values.sorted(by: >).prefix(limit))
        let idcg = dcg(idealGains)
        guard idcg > 0 else { return 0.0 }
        return dcg(actualGains) / idcg
    }

    private func precisionAtK(rankedTrackIDs: [String], relevantIDs: Set<String>, k: Int) -> Double {
        let slice = rankedTrackIDs.prefix(k)
        guard !slice.isEmpty else { return 0.0 }
        let hits = slice.filter { relevantIDs.contains($0) }.count
        return Double(hits) / Double(slice.count)
    }

    // MARK: - Synthetic Fictional Benchmark Corpus (Zero Personal Data)

    private struct LabeledExample {
        let track: Track
        let kind: ListeningSignalKind
        let wasDiscovery: Bool
        let ageDays: Double
    }

    /// Synthetic training set: listener prefers warm 1970s/80s longer acoustic/analog/ambient grooves
    /// and early-skips short 2020s loud club/sped-up remixes.
    private func syntheticTrainingExamples(includeYearAndDuration: Bool = true) -> [LabeledExample] {
        let positives: [(String, String, String, String, Double, Int, Bool, Double)] = [
            ("tr-p1", "Velvet Horizon (Acoustic Session)", "Cedar Quartet", "Warm Analog Tapes", 310, 1976, false, 0.4),
            ("tr-p2", "Midnight Analog Groove", "Linden Trio", "Tape Echoes", 340, 1979, true, 1.0),
            ("tr-p3", "Amber Nocturne (Piano Solo)", "Sora Ensemble", "Quiet Dusk", 365, 1974, false, 1.5),
            ("tr-p4", "Dusk Tape Drift (Ambient)", "Marrow Collective", "Velvet Hours", 390, 1982, true, 2.2),
            ("tr-p5", "Golden Horizon (Unplugged)", "Birch & Pine", "Acoustic Sessions", 295, 1978, false, 3.0),
            ("tr-p6", "Warm Midnight Echo", "Harbor Quartet", "Analog Evening", 325, 1981, false, 3.8),
            ("tr-p7", "Velvet Groove (Instrumental)", "Alder Trio", "Tape Studies", 350, 1975, true, 4.5),
            ("tr-p8", "Still Water Nocturne (Acoustic)", "Kestrel Ensemble", "Dusk Tapes", 375, 1984, false, 5.1),
            ("tr-p9", "Quiet Analog Sunrise", "Fennel Quartet", "Horizon Suite", 305, 1977, false, 6.0),
            ("tr-p10", "Soft Tape Resonance (Ambient)", "Cypress Trio", "Midnight Session", 410, 1980, true, 7.2),
            ("tr-p11", "Cedar Horizon (Piano)", "Rowan Ensemble", "Warm Echoes", 330, 1973, false, 8.4),
            ("tr-p12", "Velvet Dusk (Acoustic)", "Orchard Quartet", "Analog Drift", 315, 1983, false, 9.5)
        ]

        let negatives: [(String, String, String, String, Double, Int, Bool, Double)] = [
            ("tr-n1", "Hyper Drop (Club Remix)", "Volt Kicker", "Mega VIP", 118, 2021, true, 0.3),
            ("tr-n2", "Neon Riot (Sped Up)", "Pulse Breaker", "Nightcore Cuts", 105, 2020, false, 0.9),
            ("tr-n3", "Laser Frenzy (VIP Remix)", "Static Dash", "Club Mashup", 126, 2022, true, 1.4),
            ("tr-n4", "Turbo Crash (Bootleg)", "Glitch Surge", "Hyper Club", 112, 2019, false, 2.0),
            ("tr-n5", "Flash Bang (Slowed Reverb)", "Amp Riot", "Viral Edits", 102, 2021, false, 2.8),
            ("tr-n6", "Overdrive Bass (Club Remix)", "Chrome Blitz", "Drop Zone", 122, 2020, true, 3.5),
            ("tr-n7", "Nitro Rush (Nightcore)", "Spark Viper", "Sped Cuts", 98, 2022, false, 4.2),
            ("tr-n8", "Banger Alert (VIP Mashup)", "Kilo Smash", "Club Fever", 130, 2018, true, 5.0),
            ("tr-n9", "Mega Drop (Rework)", "Laser Hype", "Festival VIP", 115, 2021, false, 6.1),
            ("tr-n10", "Strobe Chaos (Club Remix)", "Hyper Fang", "Turbo Mixes", 124, 2019, false, 7.0),
            ("tr-n11", "Siren Blast (Sped Up)", "Neon Crash", "Riot Beats", 108, 2022, true, 8.1),
            ("tr-n12", "Zero Gravity (Bootleg Remix)", "Volt Rush", "Club Drops", 120, 2020, false, 9.2)
        ]

        var all: [LabeledExample] = []
        for idx in 0..<positives.count {
            let p = positives[idx]
            all.append(LabeledExample(
                track: makeTrack(
                    id: p.0,
                    title: p.1,
                    artist: p.2,
                    album: includeYearAndDuration ? p.3 : nil,
                    duration: includeYearAndDuration ? p.4 : nil,
                    releaseYear: includeYearAndDuration ? p.5 : nil
                ),
                kind: idx % 3 == 2 ? .completed : .loved,
                wasDiscovery: p.6,
                ageDays: p.7
            ))
            let n = negatives[idx]
            all.append(LabeledExample(
                track: makeTrack(
                    id: n.0,
                    title: n.1,
                    artist: n.2,
                    album: includeYearAndDuration ? n.3 : nil,
                    duration: includeYearAndDuration ? n.4 : nil,
                    releaseYear: includeYearAndDuration ? n.5 : nil
                ),
                kind: .earlySkip,
                wasDiscovery: n.6,
                ageDays: n.7
            ))
        }
        return all
    }

    /// Strictly held-out test set with ZERO artist overlap and unseen titles.
    private func heldOutUnseenCandidates(
        includeYearAndDuration: Bool = true
    ) -> (positives: [CandidateTrack], negatives: [CandidateTrack], neutrals: [CandidateTrack]) {
        let posSpecs: [(String, String, String, Double, Int, CandidateSource, Double)] = [
            ("ho-p1", "Warm Tape Horizon (Acoustic)", "Unseen Willow Quartet", 335, 1977, .core, 0.72),
            ("ho-p2", "Velvet Nocturne (Piano)", "Unseen Elm Trio", 360, 1981, .discoveryTwoHop, 0.70),
            ("ho-p3", "Midnight Groove Study (Ambient)", "Unseen Moss Ensemble", 380, 1975, .discoveryBridge, 0.69),
            ("ho-p4", "Analog Dusk Session (Unplugged)", "Unseen Fern Collective", 300, 1980, .core, 0.71),
            ("ho-p5", "Quiet Echoes at Dawn (Acoustic)", "Unseen Pebble Quartet", 345, 1978, .discoveryTwoHop, 0.68),
            ("ho-p6", "Soft Horizon Drift (Instrumental)", "Unseen Brook Trio", 395, 1983, .core, 0.70)
        ]

        let negSpecs: [(String, String, String, Double, Int, CandidateSource, Double)] = [
            ("ho-n1", "Turbo Strobe (Club Remix)", "Unseen Blitz Unit", 114, 2021, .core, 0.76),
            ("ho-n2", "Hyper Riot (Sped Up)", "Unseen Dash Crew", 104, 2020, .discoveryTwoHop, 0.75),
            ("ho-n3", "Laser Drop (VIP Bootleg)", "Unseen Surge DJ", 122, 2022, .discoveryBridge, 0.74),
            ("ho-n4", "Neon Crash (Nightcore)", "Unseen Viper Pulse", 109, 2021, .core, 0.76),
            ("ho-n5", "Mega Frenzy (Club Mashup)", "Unseen Chrome Amp", 125, 2019, .discoveryTwoHop, 0.75),
            ("ho-n6", "Nitro Blast (Slowed Reverb)", "Unseen Static Bang", 101, 2022, .core, 0.74)
        ]

        let neutralSpecs: [(String, String, String, Double, Int, CandidateSource, Double)] = [
            ("ho-u1", "Paper Lanterns", "Unseen Harbor North", 215, 2004, .core, 0.72),
            ("ho-u2", "Silver Railway", "Unseen Copper Bell", 225, 2008, .discoveryTwoHop, 0.71),
            ("ho-u3", "Autumn Postcard", "Unseen Glass Compass", 200, 2011, .core, 0.72),
            ("ho-u4", "Painted Bridges", "Unseen Stone Lantern", 230, 2006, .discoveryBridge, 0.70)
        ]

        func build(_ specs: [(String, String, String, Double, Int, CandidateSource, Double)]) -> [CandidateTrack] {
            specs.map { s in
                CandidateTrack(
                    track: makeTrack(
                        id: s.0,
                        title: s.1,
                        artist: s.2,
                        album: nil,
                        duration: includeYearAndDuration ? s.3 : nil,
                        releaseYear: includeYearAndDuration ? s.4 : nil
                    ),
                    source: s.5,
                    tasteProximity: s.6
                )
            }
        }

        return (build(posSpecs), build(negSpecs), build(neutralSpecs))
    }

    // MARK: - 1. Contract, Neutrality, Value Semantics & Determinism

    func testNeutralModelReturnsExactZeroAndIsDeterministicSendableValue() {
        let neutral = LocalTasteModel()
        XCTAssertTrue(neutral.isNeutral)
        XCTAssertEqual(neutral.updateCount, 0)

        let candidates = [
            CandidateTrack(track: makeTrack(id: "c1", title: "Velvet Horizon", artist: "Artist A"), source: .core, tasteProximity: 0.9),
            CandidateTrack(track: makeTrack(id: "c2", title: "Club Drop (Remix)", artist: "Artist B", duration: nil, releaseYear: nil), source: .discoveryTwoHop, tasteProximity: 0.7),
            CandidateTrack(track: makeTrack(id: "c3", title: "Brand New", artist: "Artist C", releaseYear: 2026), source: .freshRelease, tasteProximity: 0.8),
            CandidateTrack(track: makeTrack(id: "c4", title: "Direct Ask", artist: "Artist D"), source: .core, tasteProximity: 0.85, isDirectRequest: true)
        ]

        for candidate in candidates {
            XCTAssertEqual(neutral.adjustment(for: candidate), 0.0, "Untrained LocalTasteModel() must be strictly neutral (0.0).")
        }

        // Value semantics: mutating a copy leaves the original neutral.
        var copy = neutral
        copy.learn(track: candidates[0].track, kind: .loved, wasDiscovery: false, ageDays: 0.5)
        XCTAssertTrue(neutral.isNeutral)
        XCTAssertEqual(neutral.adjustment(for: candidates[0]), 0.0)
        XCTAssertEqual(copy.updateCount, 1)

        // Sendable compile-time & runtime check.
        let sendableBox: any Sendable = copy
        XCTAssertNotNil(sendableBox)

        // Bit-for-bit determinism across two independently trained instances.
        let examples = syntheticTrainingExamples()
        var modelA = LocalTasteModel()
        var modelB = LocalTasteModel()
        for ex in examples {
            modelA.learn(track: ex.track, kind: ex.kind, wasDiscovery: ex.wasDiscovery, ageDays: ex.ageDays)
            modelB.learn(track: ex.track, kind: ex.kind, wasDiscovery: ex.wasDiscovery, ageDays: ex.ageDays)
        }
        XCTAssertEqual(modelA, modelB)

        let heldOut = heldOutUnseenCandidates()
        for candidate in heldOut.positives + heldOut.negatives + heldOut.neutrals {
            XCTAssertEqual(
                modelA.adjustment(for: candidate),
                modelB.adjustment(for: candidate),
                "Identical training streams must produce bit-for-bit identical adjustments."
            )
        }

        // Reverse-chronological rebuild (as stored in TasteMemory's playedAt descending ledger)
        // must remain concordant with chronological rebuild.
        var reverseModel = LocalTasteModel()
        for ex in examples.reversed() {
            reverseModel.learn(track: ex.track, kind: ex.kind, wasDiscovery: ex.wasDiscovery, ageDays: ex.ageDays)
        }
        let revPos = heldOut.positives.map { reverseModel.adjustment(for: $0) }
        let revNeg = heldOut.negatives.map { reverseModel.adjustment(for: $0) }
        XCTAssertGreaterThanOrEqual(
            pairwiseAUC(positives: revPos, negatives: revNeg),
            0.90,
            "Reverse-chronological ledger rebuild must generalize cleanly."
        )
    }

    // MARK: - 2. Strict Bounds, Malformed Input Safety & Compact Memory Cap

    func testStrictBoundsNumericalSafetyAndCompactFeatureCap() {
        var extremePos = LocalTasteModel()
        var extremeNeg = LocalTasteModel()
        let anchor = makeTrack(id: "ext", title: "Analog Velvet Acoustic Session", artist: "Cedar Quartet", album: "Tape Echoes", duration: 320, releaseYear: 1978)

        for _ in 0..<200 {
            extremePos.learn(track: anchor, kind: .loved, wasDiscovery: true, ageDays: 0.0)
            extremeNeg.learn(track: anchor, kind: .earlySkip, wasDiscovery: true, ageDays: 0.0)
        }

        let probe = CandidateTrack(track: anchor, source: .discoveryTwoHop, tasteProximity: 0.80)
        let posAdj = extremePos.adjustment(for: probe)
        let negAdj = extremeNeg.adjustment(for: probe)

        XCTAssertTrue(posAdj.isFinite)
        XCTAssertTrue(negAdj.isFinite)
        XCTAssertGreaterThan(posAdj, 0.25)
        XCTAssertLessThanOrEqual(posAdj, LocalTasteModel.maxAdjustment)
        XCTAssertLessThan(negAdj, -0.25)
        XCTAssertGreaterThanOrEqual(negAdj, -LocalTasteModel.maxAdjustment)

        // Malformed inputs: NaN/Infinity/negative ageDays, invalid duration/year, empty strings.
        var malformed = LocalTasteModel()
        let weirdTracks = [
            makeTrack(id: "m1", title: "", artist: "", duration: .nan, releaseYear: 0),
            makeTrack(id: "m2", title: "   !!!  ", artist: "Unknown", duration: -40, releaseYear: 9999),
            makeTrack(id: "m3", title: "Valid Song", artist: "Valid Artist", duration: .infinity, releaseYear: nil)
        ]
        malformed.learn(track: weirdTracks[0], kind: .loved, wasDiscovery: false, ageDays: .nan)
        malformed.learn(track: weirdTracks[1], kind: .earlySkip, wasDiscovery: true, ageDays: -12.0)
        malformed.learn(track: weirdTracks[2], kind: .completed, wasDiscovery: false, ageDays: .infinity)
        malformed.learn(track: weirdTracks[2], kind: .loved, wasDiscovery: false, ageDays: 5_000.0)

        for t in weirdTracks {
            let adj = malformed.adjustment(for: CandidateTrack(track: t, source: .core, tasteProximity: 0.7))
            XCTAssertTrue(adj.isFinite)
            XCTAssertLessThanOrEqual(abs(adj), LocalTasteModel.maxAdjustment)
        }

        // Vocabulary compaction keeps memory strictly bounded even under 1,500 synthetic unique tracks.
        var flood = LocalTasteModel()
        for idx in 0..<1_500 {
            let t = makeTrack(
                id: "flood-\(idx)",
                title: "UniqueWord\(idx) SecondToken\(idx)",
                artist: "UniqueArtist\(idx)",
                duration: 200,
                releaseYear: 2020
            )
            flood.learn(track: t, kind: idx.isMultiple(of: 2) ? .loved : .earlySkip, wasDiscovery: false, ageDays: 0.1)
        }
        XCTAssertLessThanOrEqual(flood.storedFeatureCount, 1_024, "Sparse feature dictionary must remain strictly bounded.")
    }

    // MARK: - 3. Conservative Cold Start

    func testConservativeColdStartRampsSmoothlyWithEvidence() {
        let trainTrack = makeTrack(
            id: "cs-train",
            title: "Velvet Horizon (Acoustic)",
            artist: "Training Artist",
            duration: 330,
            releaseYear: 1978
        )
        let unseenMatch = CandidateTrack(
            track: makeTrack(
                id: "cs-eval",
                title: "Velvet Echoes (Acoustic)",
                artist: "Different Unseen Artist",
                duration: 325,
                releaseYear: 1979
            ),
            source: .core,
            tasteProximity: 0.75
        )

        let neutral = LocalTasteModel()
        XCTAssertEqual(neutral.adjustment(for: unseenMatch), 0.0)

        // 1 passive completion should barely move an unseen track (L1 shrinkage + cold-start gate).
        var afterOneComplete = LocalTasteModel()
        afterOneComplete.learn(track: trainTrack, kind: .completed, wasDiscovery: false, ageDays: 0.1)
        XCTAssertLessThan(
            abs(afterOneComplete.adjustment(for: unseenMatch)),
            0.015,
            "A single passive completion must not aggressively shift unseen tracks."
        )

        // 1 explicit love should produce only a small, conservative positive nudge (< 0.04).
        var afterOneLove = LocalTasteModel()
        afterOneLove.learn(track: trainTrack, kind: .loved, wasDiscovery: false, ageDays: 0.1)
        let oneLoveAdj = afterOneLove.adjustment(for: unseenMatch)
        XCTAssertGreaterThan(oneLoveAdj, 0.0)
        XCTAssertLessThan(oneLoveAdj, 0.04, "Cold-start gate must keep a single-signal adjustment conservative.")

        // 12 consistent examples produce a clear, meaningful adjustment larger than 1-signal cold start.
        var matured = LocalTasteModel()
        for ex in syntheticTrainingExamples() {
            matured.learn(track: ex.track, kind: ex.kind, wasDiscovery: ex.wasDiscovery, ageDays: ex.ageDays)
        }
        let maturedAdj = matured.adjustment(for: unseenMatch)
        XCTAssertGreaterThan(maturedAdj, 0.08)
        XCTAssertGreaterThan(maturedAdj, oneLoveAdj * 3.0)
        XCTAssertLessThanOrEqual(maturedAdj, LocalTasteModel.maxAdjustment)
    }

    // MARK: - 4. Held-Out Unseen Generalization vs Neutral (Full Metadata & Minimal Ledger)

    func testHeldOutUnseenSongsAndArtistsOutperformNeutralInStandaloneAndRanker() {
        let now = fixedDate()

        // Part A: Full metadata (title, artist, optional album/year/duration)
        var trainedModel = LocalTasteModel()
        for ex in syntheticTrainingExamples(includeYearAndDuration: true) {
            trainedModel.learn(track: ex.track, kind: ex.kind, wasDiscovery: ex.wasDiscovery, ageDays: ex.ageDays)
        }
        let neutralModel = LocalTasteModel()
        let heldOut = heldOutUnseenCandidates(includeYearAndDuration: true)

        let neutralPosScores = heldOut.positives.map { neutralModel.adjustment(for: $0) }
        let neutralNegScores = heldOut.negatives.map { neutralModel.adjustment(for: $0) }
        let trainedPosScores = heldOut.positives.map { trainedModel.adjustment(for: $0) }
        let trainedNegScores = heldOut.negatives.map { trainedModel.adjustment(for: $0) }

        let neutralAUC = pairwiseAUC(positives: neutralPosScores, negatives: neutralNegScores)
        let trainedAUC = pairwiseAUC(positives: trainedPosScores, negatives: trainedNegScores)

        XCTAssertEqual(neutralAUC, 0.50, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(
            trainedAUC,
            0.90,
            "Trained model must generalize strongly to held-out unseen artists/songs (AUC=\(trainedAUC))."
        )

        // End-to-end DJCandidateRanker comparison vs neutral on the held-out unseen candidate pool.
        // Note: disliked tracks deliberately carry slightly higher base tasteProximity (0.74-0.76 vs 0.68-0.72)
        // so neutral ranker favors the wrong tracks unless the learned taste model rescues ranking quality.
        let pool = heldOut.negatives + heldOut.neutrals + heldOut.positives
        var relevanceByID: [String: Double] = [:]
        for c in heldOut.positives { relevanceByID[c.track.id] = 2.0 }
        for c in heldOut.neutrals { relevanceByID[c.track.id] = 1.0 }
        for c in heldOut.negatives { relevanceByID[c.track.id] = 0.0 }
        let positiveIDs = Set(heldOut.positives.map(\.track.id))

        let neutralRanked = DJCandidateRanker.rankAndMix(
            candidates: pool,
            context: makeContext(taste: makeTaste(localModel: neutralModel)),
            reason: .autonomous,
            targetCount: 8,
            now: now
        )
        let trainedRanked = DJCandidateRanker.rankAndMix(
            candidates: pool,
            context: makeContext(taste: makeTaste(localModel: trainedModel)),
            reason: .autonomous,
            targetCount: 8,
            now: now
        )

        let neutralNDCG = ndcgAtK(rankedTrackIDs: neutralRanked.tracks.map(\.id), relevanceByID: relevanceByID, k: 8)
        let trainedNDCG = ndcgAtK(rankedTrackIDs: trainedRanked.tracks.map(\.id), relevanceByID: relevanceByID, k: 8)
        let neutralPrec4 = precisionAtK(rankedTrackIDs: neutralRanked.tracks.map(\.id), relevantIDs: positiveIDs, k: 4)
        let trainedPrec4 = precisionAtK(rankedTrackIDs: trainedRanked.tracks.map(\.id), relevantIDs: positiveIDs, k: 4)
        print("MAI_BENCH holdout auc=\(neutralAUC)->\(trainedAUC) ndcg8=\(neutralNDCG)->\(trainedNDCG) precision4=\(neutralPrec4)->\(trainedPrec4)")

        XCTAssertGreaterThan(
            trainedNDCG,
            neutralNDCG + 0.18,
            "Trained ranker NDCG@8 (\(trainedNDCG)) must substantially beat neutral (\(neutralNDCG))."
        )
        XCTAssertGreaterThan(
            trainedPrec4,
            neutralPrec4,
            "Trained ranker Precision@4 (\(trainedPrec4)) must beat neutral (\(neutralPrec4))."
        )

        // Part B: Minimal ledger mode (ONLY title, artist, wasDiscovery — releaseYear/duration/album == nil)
        var minimalModel = LocalTasteModel()
        for ex in syntheticTrainingExamples(includeYearAndDuration: false) {
            minimalModel.learn(track: ex.track, kind: ex.kind, wasDiscovery: ex.wasDiscovery, ageDays: ex.ageDays)
        }
        let minimalHeldOut = heldOutUnseenCandidates(includeYearAndDuration: false)
        let minimalAUC = pairwiseAUC(
            positives: minimalHeldOut.positives.map { minimalModel.adjustment(for: $0) },
            negatives: minimalHeldOut.negatives.map { minimalModel.adjustment(for: $0) }
        )
        XCTAssertGreaterThanOrEqual(
            minimalAUC,
            0.85,
            "Title/artist-only ledger rebuild must still generalize strongly to unseen artists (AUC=\(minimalAUC))."
        )
    }

    // MARK: - 5. Noisy Feedback Generalization (25% Label-Flip Noise + Distractor Words)

    func testNoisyLabelsAndDistractorsGeneralizeBetterThanNeutralWithoutOverfitting() {
        let now = fixedDate()
        let distractors = ["cobalt", "lantern", "harbor", "pebble", "canyon", "marigold", "compass", "quartz"]
        let baseExamples = syntheticTrainingExamples(includeYearAndDuration: true)

        var noisyModel = LocalTasteModel()
        for (idx, ex) in baseExamples.enumerated() {
            // Deterministic 25% label flip noise (every 4th example inverted) + unrelated distractor word.
            let flip = idx % 4 == 0
            let noisyKind: ListeningSignalKind
            if flip {
                noisyKind = (ex.kind == .earlySkip) ? .loved : .earlySkip
            } else {
                noisyKind = ex.kind
            }
            let distractor = distractors[idx % distractors.count]
            let noisyTrack = makeTrack(
                id: ex.track.id,
                title: "\(ex.track.title) \(distractor)",
                artist: ex.track.artist,
                album: ex.track.album,
                duration: ex.track.durationSeconds,
                releaseYear: ex.track.releaseYear
            )
            noisyModel.learn(track: noisyTrack, kind: noisyKind, wasDiscovery: ex.wasDiscovery, ageDays: ex.ageDays)
        }

        let heldOut = heldOutUnseenCandidates(includeYearAndDuration: true)
        let noisyAUC = pairwiseAUC(
            positives: heldOut.positives.map { noisyModel.adjustment(for: $0) },
            negatives: heldOut.negatives.map { noisyModel.adjustment(for: $0) }
        )
        XCTAssertGreaterThanOrEqual(
            noisyAUC,
            0.80,
            "Model with 25% label-flip noise must still cleanly beat neutral 0.50 (AUC=\(noisyAUC))."
        )

        // End-to-end ranker lift under 25% training noise.
        let pool = heldOut.negatives + heldOut.neutrals + heldOut.positives
        var relevanceByID: [String: Double] = [:]
        for c in heldOut.positives { relevanceByID[c.track.id] = 2.0 }
        for c in heldOut.neutrals { relevanceByID[c.track.id] = 1.0 }
        for c in heldOut.negatives { relevanceByID[c.track.id] = 0.0 }

        let neutralRanked = DJCandidateRanker.rankAndMix(
            candidates: pool,
            context: makeContext(taste: makeTaste(localModel: LocalTasteModel())),
            reason: .autonomous,
            targetCount: 8,
            now: now
        )
        let noisyRanked = DJCandidateRanker.rankAndMix(
            candidates: pool,
            context: makeContext(taste: makeTaste(localModel: noisyModel)),
            reason: .autonomous,
            targetCount: 8,
            now: now
        )
        let neutralNDCG = ndcgAtK(rankedTrackIDs: neutralRanked.tracks.map(\.id), relevanceByID: relevanceByID, k: 8)
        let noisyNDCG = ndcgAtK(rankedTrackIDs: noisyRanked.tracks.map(\.id), relevanceByID: relevanceByID, k: 8)
        print("MAI_BENCH noise25 auc=\(noisyAUC) ndcg8=\(neutralNDCG)->\(noisyNDCG)")
        XCTAssertGreaterThan(
            noisyNDCG,
            neutralNDCG + 0.12,
            "Noisy-trained ranker NDCG@8 (\(noisyNDCG)) must still beat neutral (\(neutralNDCG))."
        )

        // Pure distractor words that appeared equally across positive & negative signals stay near neutral.
        let distractorProbe = CandidateTrack(
            track: makeTrack(id: "dist-1", title: "Cobalt Lantern Harbor", artist: "Neutral Painter", duration: nil, releaseYear: nil),
            source: .core,
            tasteProximity: 0.72
        )
        XCTAssertLessThan(
            abs(noisyModel.adjustment(for: distractorProbe)),
            0.06,
            "Balanced distractor tokens must shrink near neutral rather than overfitting noise."
        )
    }

    // MARK: - 6. Conflicting Signals & Temporal Taste Drift

    func testConflictingSignalsShrinkTowardNeutralAndRecentShiftAdapts() {
        let evalCandidate = CandidateTrack(
            track: makeTrack(
                id: "conf-eval",
                title: "Velvet Horizon (Acoustic)",
                artist: "Unseen Maple Quartet",
                duration: 330,
                releaseYear: 1978
            ),
            source: .core,
            tasteProximity: 0.75
        )

        // Part A: Equal positive & negative signals on the same style at equal recency -> shrinks toward neutral.
        var conflicting = LocalTasteModel()
        var unanimous = LocalTasteModel()
        for idx in 0..<6 {
            let track = makeTrack(
                id: "conf-\(idx)",
                title: "Velvet Horizon Session \(idx) (Acoustic)",
                artist: "Conflict Artist \(idx)",
                duration: 325,
                releaseYear: 1978
            )
            let age = Double(idx) * 0.5 + 0.5
            conflicting.learn(track: track, kind: .loved, wasDiscovery: false, ageDays: age)
            conflicting.learn(track: track, kind: .earlySkip, wasDiscovery: false, ageDays: age)

            unanimous.learn(track: track, kind: .loved, wasDiscovery: false, ageDays: age)
            unanimous.learn(track: track, kind: .loved, wasDiscovery: false, ageDays: age)
        }

        let conflictAdj = conflicting.adjustment(for: evalCandidate)
        let unanimousAdj = unanimous.adjustment(for: evalCandidate)
        XCTAssertGreaterThan(unanimousAdj, 0.12)
        XCTAssertLessThan(
            abs(conflictAdj),
            0.06,
            "Directly conflicting signals must cancel and shrink near neutral (got \(conflictAdj))."
        )
        XCTAssertLessThan(
            abs(conflictAdj),
            abs(unanimousAdj) * 0.35,
            "Conflicting signals must be heavily shrunk compared to unanimous signals."
        )

        // Part B: Temporal drift — loved 11-13 days ago, early-skipped today -> recent taste wins.
        var drifted = LocalTasteModel()
        for idx in 0..<5 {
            let oldTrack = makeTrack(
                id: "old-\(idx)",
                title: "Velvet Horizon Old \(idx) (Acoustic)",
                artist: "Old Artist \(idx)",
                duration: 330,
                releaseYear: 1978
            )
            drifted.learn(track: oldTrack, kind: .loved, wasDiscovery: false, ageDays: 11.0 + Double(idx) * 0.6)
        }
        for idx in 0..<4 {
            let recentTrack = makeTrack(
                id: "new-\(idx)",
                title: "Velvet Horizon New \(idx) (Acoustic)",
                artist: "Recent Artist \(idx)",
                duration: 330,
                releaseYear: 1978
            )
            drifted.learn(track: recentTrack, kind: .earlySkip, wasDiscovery: false, ageDays: 0.1 + Double(idx) * 0.2)
        }

        let driftedAdj = drifted.adjustment(for: evalCandidate)
        XCTAssertLessThan(
            driftedAdj,
            -0.05,
            "Recent early skips must outweigh 12-day-old loves via recency decay (got \(driftedAdj))."
        )
    }

    // MARK: - 7. Sparse Listening History Generalization

    func testSparseHistoryGeneralizesGentlyWithoutOverreacting() {
        var sparse = LocalTasteModel()
        // Only 5 listening signals total (3 loved, 2 earlySkip) across 5 distinct artists.
        let sparseEvents: [(Track, ListeningSignalKind, Double)] = [
            (makeTrack(id: "sp-1", title: "Velvet Tape (Acoustic)", artist: "Sparse Artist A", duration: 330, releaseYear: 1978), .loved, 0.5),
            (makeTrack(id: "sp-2", title: "Analog Horizon (Ambient)", artist: "Sparse Artist B", duration: 360, releaseYear: 1980), .loved, 1.2),
            (makeTrack(id: "sp-3", title: "Midnight Groove (Piano)", artist: "Sparse Artist C", duration: 310, releaseYear: 1976), .loved, 2.0),
            (makeTrack(id: "sp-4", title: "Hyper Drop (Club Remix)", artist: "Sparse Artist D", duration: 112, releaseYear: 2021), .earlySkip, 0.7),
            (makeTrack(id: "sp-5", title: "Neon Crash (Sped Up)", artist: "Sparse Artist E", duration: 106, releaseYear: 2020), .earlySkip, 1.5)
        ]
        for (track, kind, age) in sparseEvents {
            sparse.learn(track: track, kind: kind, wasDiscovery: false, ageDays: age)
        }

        let heldOut = heldOutUnseenCandidates(includeYearAndDuration: true)
        let posScores = heldOut.positives.map { sparse.adjustment(for: $0) }
        let negScores = heldOut.negatives.map { sparse.adjustment(for: $0) }

        let sparseAUC = pairwiseAUC(positives: posScores, negatives: negScores)
        let maxAbsAdj = (posScores + negScores).map(abs).max() ?? 0.0

        XCTAssertGreaterThanOrEqual(
            sparseAUC,
            0.80,
            "Sparse 5-signal history must generalize above neutral 0.50 (AUC=\(sparseAUC))."
        )
        XCTAssertLessThan(
            maxAbsAdj,
            0.18,
            "Sparse 5-signal history must remain conservatively damped (maxAbsAdj=\(maxAbsAdj))."
        )
    }

    // MARK: - 8. Discovery Channel Propensity (Without Penalizing Discovery on Core-Only History)

    func testDiscoveryPropensityLearnsWithoutPenalizingUnseenDiscoveryFromCoreOnlyHistory() {
        let unseenTrack = makeTrack(
            id: "disc-probe",
            title: "Paper Compass",
            artist: "Unseen Neutral Band",
            duration: nil,
            releaseYear: nil
        )
        let coreCandidate = CandidateTrack(track: unseenTrack, source: .core, tasteProximity: 0.75)
        let discCandidate = CandidateTrack(track: unseenTrack, source: .discoveryTwoHop, tasteProximity: 0.75)

        // Core-only history must leave discovery contrast strictly neutral (0.0).
        var coreOnly = LocalTasteModel()
        for idx in 0..<8 {
            let t = makeTrack(id: "co-\(idx)", title: "UniqueCore\(idx)", artist: "CoreBand\(idx)", duration: nil, releaseYear: nil)
            coreOnly.learn(track: t, kind: .loved, wasDiscovery: false, ageDays: Double(idx) * 0.3)
        }
        XCTAssertEqual(coreOnly.adjustment(for: coreCandidate), 0.0, accuracy: 1e-12)
        XCTAssertEqual(coreOnly.adjustment(for: discCandidate), 0.0, accuracy: 1e-12)

        // Discovery-lover vs discovery-skipper models.
        var discLover = LocalTasteModel()
        var discSkipper = LocalTasteModel()
        for idx in 0..<8 {
            let dTrack = makeTrack(id: "dl-\(idx)", title: "UnrelatedTitle\(idx)", artist: "DiscBand\(idx)", duration: nil, releaseYear: nil)
            let cTrack = makeTrack(id: "cl-\(idx)", title: "OtherTitle\(idx)", artist: "CoreOther\(idx)", duration: nil, releaseYear: nil)
            discLover.learn(track: dTrack, kind: .loved, wasDiscovery: true, ageDays: Double(idx) * 0.4)
            discLover.learn(track: cTrack, kind: .completed, wasDiscovery: false, ageDays: Double(idx) * 0.4)

            discSkipper.learn(track: dTrack, kind: .earlySkip, wasDiscovery: true, ageDays: Double(idx) * 0.4)
            discSkipper.learn(track: cTrack, kind: .loved, wasDiscovery: false, ageDays: Double(idx) * 0.4)
        }

        XCTAssertGreaterThan(
            discLover.adjustment(for: discCandidate) - discLover.adjustment(for: coreCandidate),
            0.025,
            "Loving discovery tracks should warm discovery candidate adjustment."
        )
        XCTAssertLessThan(
            discSkipper.adjustment(for: discCandidate) - discSkipper.adjustment(for: coreCandidate),
            -0.025,
            "Repeatedly early-skipping discovery tracks should cool discovery candidate adjustment."
        )
    }

    // MARK: - 9. Realistic Anti-False-Win Sanity Checks (Permutation Null & ID-Leakage Guard)

    func testRandomLabelPermutationNullAndIDLeakagePreventFalseWins() {
        let now = fixedDate()
        let baseExamples = syntheticTrainingExamples(includeYearAndDuration: true)
        let heldOut = heldOutUnseenCandidates(includeYearAndDuration: true)

        // Multi-seed label-permutation null test: training labels are random & independent of features.
        let seeds: [UInt64] = [101, 202, 303, 404, 505]
        var nullAUCs: [Double] = []
        var nullAbsAdjustments: [Double] = []

        // Informative baseline pool where relevant tracks already have higher tasteProximity (0.86 vs 0.62).
        let baselinePos = heldOut.positives.map {
            CandidateTrack(track: $0.track, source: $0.source, tasteProximity: 0.86)
        }
        let baselineNeg = heldOut.negatives.map {
            CandidateTrack(track: $0.track, source: $0.source, tasteProximity: 0.62)
        }
        let informativePool = baselineNeg + baselinePos
        var relByID: [String: Double] = [:]
        for c in baselinePos { relByID[c.track.id] = 1.0 }
        for c in baselineNeg { relByID[c.track.id] = 0.0 }

        let neutralBaseline = DJCandidateRanker.rankAndMix(
            candidates: informativePool,
            context: makeContext(taste: makeTaste(localModel: LocalTasteModel())),
            reason: .autonomous,
            targetCount: 8,
            now: now
        )
        let neutralBaselineNDCG = ndcgAtK(
            rankedTrackIDs: neutralBaseline.tracks.map(\.id),
            relevanceByID: relByID,
            k: 8
        )

        var nullNDCGs: [Double] = []

        for seed in seeds {
            var rng = DeterministicRNG(seed: seed)
            var shuffledKinds = baseExamples.map(\.kind)
            rng.shuffle(&shuffledKinds)

            var nullModel = LocalTasteModel()
            for (idx, ex) in baseExamples.enumerated() {
                nullModel.learn(
                    track: ex.track,
                    kind: shuffledKinds[idx],
                    wasDiscovery: ex.wasDiscovery,
                    ageDays: ex.ageDays
                )
            }

            let posScores = heldOut.positives.map { nullModel.adjustment(for: $0) }
            let negScores = heldOut.negatives.map { nullModel.adjustment(for: $0) }
            nullAUCs.append(pairwiseAUC(positives: posScores, negatives: negScores))
            nullAbsAdjustments.append(contentsOf: (posScores + negScores).map(abs))

            let nullRanked = DJCandidateRanker.rankAndMix(
                candidates: informativePool,
                context: makeContext(taste: makeTaste(localModel: nullModel)),
                reason: .autonomous,
                targetCount: 8,
                now: now
            )
            nullNDCGs.append(
                ndcgAtK(rankedTrackIDs: nullRanked.tracks.map(\.id), relevanceByID: relByID, k: 8)
            )
        }

        let meanNullAUC = nullAUCs.reduce(0, +) / Double(nullAUCs.count)
        let meanNullAbsAdj = nullAbsAdjustments.reduce(0, +) / Double(nullAbsAdjustments.count)
        let meanNullNDCG = nullNDCGs.reduce(0, +) / Double(nullNDCGs.count)
        print("MAI_BENCH shuffled auc=\(meanNullAUC) ndcg8=\(meanNullNDCG)")

        XCTAssertTrue(
            (0.35...0.65).contains(meanNullAUC),
            "Permuted random-label null AUC must stay near chance ~0.50 (got \(meanNullAUC))."
        )
        XCTAssertLessThan(
            meanNullAbsAdj,
            0.07,
            "Regularization must suppress confident hallucinations on random-label noise (meanAbsAdj=\(meanNullAbsAdj))."
        )
        XCTAssertGreaterThanOrEqual(
            meanNullNDCG,
            neutralBaselineNDCG - 0.06,
            "Noise-trained model must not collapse an already-informative baseline ranker (null=\(meanNullNDCG), neutral=\(neutralBaselineNDCG))."
        )

        // Track-ID leakage check: labels correlate only with track.id (not artist/title/era/duration).
        var idOnlyModel = LocalTasteModel()
        for idx in 0..<16 {
            let isPos = idx.isMultiple(of: 2)
            let id = isPos ? "secret-positive-\(idx)" : "secret-negative-\(idx)"
            let track = makeTrack(
                id: id,
                title: "Shared Neutral Song",
                artist: "Shared Neutral Artist",
                duration: 210,
                releaseYear: 2015
            )
            idOnlyModel.learn(track: track, kind: isPos ? .loved : .earlySkip, wasDiscovery: false, ageDays: 1.0)
        }
        let idProbePos = CandidateTrack(
            track: makeTrack(id: "secret-positive-0", title: "Shared Neutral Song", artist: "Shared Neutral Artist", duration: 210, releaseYear: 2015),
            source: .core,
            tasteProximity: 0.75
        )
        let idProbeNeg = CandidateTrack(
            track: makeTrack(id: "secret-negative-1", title: "Shared Neutral Song", artist: "Shared Neutral Artist", duration: 210, releaseYear: 2015),
            source: .core,
            tasteProximity: 0.75
        )
        XCTAssertEqual(
            idOnlyModel.adjustment(for: idProbePos),
            idOnlyModel.adjustment(for: idProbeNeg),
            accuracy: 1e-12,
            "Track ID must never leak into model features."
        )
    }

    // MARK: - 10. Ranker Guardrails Preserved Under Strongly Trained LocalTasteModel

    func testRankerRespectsBansDirectRequestsCooldownFloorsAndArtistCapWithTrainedModel() {
        let now = fixedDate()
        let oneHourAgo = now.addingTimeInterval(-3600)

        var trainedModel = LocalTasteModel()
        for ex in syntheticTrainingExamples(includeYearAndDuration: true) {
            trainedModel.learn(track: ex.track, kind: ex.kind, wasDiscovery: ex.wasDiscovery, ageDays: ex.ageDays)
        }
        // Reinforce one loved artist heavily to stress-test bans, cooldown, and hardArtistCap = 2.
        for idx in 0..<10 {
            trainedModel.learn(
                track: makeTrack(id: "boost-\(idx)", title: "Velvet Acoustic Tape \(idx)", artist: "Cedar Quartet", duration: 330, releaseYear: 1978),
                kind: .loved,
                wasDiscovery: false,
                ageDays: 0.2
            )
        }

        // Strongly disliked track explicitly requested by the listener.
        let directRequestedDisliked = makeTrack(
            id: "direct-disliked",
            title: "Hyper Drop (Club Remix)",
            artist: "Volt Kicker",
            duration: 112,
            releaseYear: 2021
        )
        XCTAssertLessThan(
            trainedModel.adjustment(for: CandidateTrack(track: directRequestedDisliked, source: .core, tasteProximity: 0.8)),
            -0.12,
            "Precondition: localModel genuinely dislikes this style."
        )

        let bannedLoved = makeTrack(
            id: "banned-loved",
            title: "Velvet Horizon (Acoustic Session)",
            artist: "Banned Acoustic Quartet",
            duration: 330,
            releaseYear: 1978
        )
        let cooldownLoved = makeTrack(
            id: "cooldown-loved",
            title: "Velvet Echoes (Acoustic)",
            artist: "Cooldown Quartet",
            duration: 330,
            releaseYear: 1978
        )
        let belowFloorLoved = makeTrack(
            id: "below-floor-loved",
            title: "Velvet Horizon (Acoustic Unplugged)",
            artist: "OffTaste Fresh",
            duration: 330,
            releaseYear: 2026
        )

        // 4 candidates by heavily loved Cedar Quartet (must still be capped at <= 2).
        let cedarCandidates = (1...4).map { idx in
            CandidateTrack(
                track: makeTrack(id: "cedar-\(idx)", title: "Velvet Tape Part \(idx) (Acoustic)", artist: "Cedar Quartet", duration: 330, releaseYear: 1978),
                source: .core,
                tasteProximity: 0.85
            )
        }
        let diversePeers = (1...6).map { idx in
            CandidateTrack(
                track: makeTrack(id: "peer-\(idx)", title: "Evening Track \(idx)", artist: "Peer Artist \(idx)", duration: 220, releaseYear: 2010),
                source: idx <= 3 ? .core : .discoveryTwoHop,
                tasteProximity: 0.72
            )
        }

        let taste = makeTaste(
            bannedArtists: ["Banned Acoustic Quartet"],
            recentPlayedTrackDates: [cooldownLoved.id: oneHourAgo],
            localModel: trainedModel
        )

        let candidates: [CandidateTrack] = [
            CandidateTrack(track: directRequestedDisliked, source: .core, tasteProximity: 0.80, isDirectRequest: true),
            CandidateTrack(track: bannedLoved, source: .core, tasteProximity: 0.95),
            CandidateTrack(track: cooldownLoved, source: .core, tasteProximity: 0.95),
            CandidateTrack(track: belowFloorLoved, source: .freshRelease, tasteProximity: 0.12)
        ] + cedarCandidates + diversePeers

        let result = DJCandidateRanker.rankAndMix(
            candidates: candidates,
            context: makeContext(taste: taste),
            reason: .autonomous,
            targetCount: 8,
            pinDirectRequestFirst: true,
            now: now
        )

        let ids = result.tracks.map(\.id)
        XCTAssertEqual(ids.count, 8)
        XCTAssertEqual(ids.first, directRequestedDisliked.id, "Direct request must stay pinned at Slot 0 even when disliked by localModel.")
        XCTAssertFalse(ids.contains(bannedLoved.id), "Banned artist must stay strictly excluded even when loved by localModel.")
        XCTAssertFalse(ids.contains(cooldownLoved.id), "4h soft-cooldown track must stay in reserve when enough fresh tracks exist.")
        XCTAssertFalse(ids.contains(belowFloorLoved.id), "Below-floor (< 0.45) fresh release must stay excluded even when loved by localModel.")

        let cedarCount = result.tracks.filter { $0.primaryArtistNormalized == "cedar quartet" }.count
        XCTAssertLessThanOrEqual(cedarCount, 2, "Hard artist cap (<= 2) must hold even for a heavily loved localModel artist.")

        for idx in 1..<result.tracks.count {
            XCTAssertNotEqual(
                result.tracks[idx].primaryArtistNormalized,
                result.tracks[idx - 1].primaryArtistNormalized,
                "Arc sequencing must still avoid back-to-back tracks by the same artist."
            )
        }
    }

    /// Counterbalance which side each listener prefers and randomize retrieval
    /// order and proximity independently. Neither title nor artist repeats.
    func testRankingWithOnlyOnePredictiveCue() {
        let now = fixedDate()
        for cue in ["edition", "era", "duration", "noSignal"] {
            var neutral = 0.0, personalized = 0.0, wins = 0, losses = 0
            let trials = 24
            var times = [Double]()
            for seed in 0..<trials {
                var rng = DeterministicRNG(seed: UInt64(101 + seed))
                var model = LocalTasteModel()
                var pool = [CandidateTrack]()
                var relevance = [String: Double]()
                for i in 0..<80 {
                    let isRemix = rng.nextUnitDouble() < 0.5
                    let isOlder = rng.nextUnitDouble() < 0.5
                    let isShort = rng.nextUnitDouble() < 0.5
                    let random = rng.nextUnitDouble() < 0.5
                    let signal = switch cue {
                    case "edition": isRemix
                    case "era": isOlder
                    case "duration": isShort
                    default: random
                    }
                    let preferred = signal == seed.isMultiple(of: 2)
                    let suffix = isRemix ? " (Remix)" : " (Acoustic)"
                    let track = makeTrack(
                        id: "song\(i)", title: "Track\(i)" + suffix, artist: "Band\(i)",
                        duration: (isShort ? 150 : 340) + 35 * rng.nextUnitDouble(),
                        releaseYear: (isOlder ? 1980 : 2015) + Int(8 * rng.nextUnitDouble())
                    )
                    let discovery = rng.nextUnitDouble() < 0.4
                    if i < 48 {
                        let flipped = rng.nextUnitDouble() < 0.2
                        let positive: ListeningSignalKind = rng.nextUnitDouble() < 0.5 ? .loved : .completed
                        model.learn(track: track, kind: preferred != flipped ? positive : .earlySkip,
                                    wasDiscovery: discovery, ageDays: Double(48 - i) / 6)
                    } else {
                        pool.append(CandidateTrack(track: track, source: discovery ? .discoveryTwoHop : .core,
                                                   tasteProximity: 0.62 + 0.16 * rng.nextUnitDouble()))
                        relevance[track.id] = preferred ? 1 : 0
                    }
                }
                rng.shuffle(&pool)
                func score(_ fit: LocalTasteModel) -> Double {
                    let ranked = DJCandidateRanker.rankAndMix(candidates: pool,
                        context: makeContext(taste: makeTaste(localModel: fit)), reason: .autonomous,
                        targetCount: 8, now: now)
                    XCTAssertEqual(ranked.tracks.count, 8)
                    return ndcgAtK(rankedTrackIDs: ranked.tracks.map(\.id), relevanceByID: relevance, k: 8)
                }
                let base = score(LocalTasteModel())
                let start = ContinuousClock.now
                let fitted = score(model)
                let delta = start.duration(to: .now).components
                times.append(Double(delta.seconds) * 1000 + Double(delta.attoseconds) / 1e15)
                neutral += base
                personalized += fitted
                if fitted > base + 1e-8 { wins += 1 }
                if fitted < base - 1e-8 { losses += 1 }
            }
            neutral /= Double(trials)
            personalized /= Double(trials)
            let p95 = times.sorted()[Int(ceil(0.95 * Double(trials))) - 1]
            print("MAI_BENCH cue=\(cue) trials=\(trials) neutral=\(neutral) personalized=\(personalized) wins=\(wins) losses=\(losses) p95_ms=\(p95)")
            if cue == "noSignal" {
                XCTAssertLessThan(abs(personalized - neutral), 0.12)
            } else {
                XCTAssertGreaterThan(personalized, neutral)
            }
        }
    }

    func testRelatedRadioExcludesCoversRemixesLongMixesAndBans() {
        let seed = Track.fixture(id: "seed", title: "Instant Crush (feat. Julian Casablancas)", artist: "Daft Punk")
        let hits: [Track] = [
            .fixture(id: "cover", title: "Instant Crush", artist: "Glaceo"),
            .fixture(id: "remix", title: "Instant Crush (Dance Remix)", artist: "Various"),
            .fixture(id: "ban", title: "Untitled", artist: "Air"),
            .fixture(id: "mix", title: "Full set", artist: "Another", duration: 7200),
            .fixture(id: "ok", title: "Dreams", artist: "Chair"),
            .fixture(id: "adjacent", title: "The Look", artist: "Metronomy")
        ]
        let context = makeContext(currentTrack: seed, taste: makeTaste(bannedArtists: ["Air"]))
        let radio = LocalHeuristicAgent.radioTracks(after: seed, related: hits, context: context)
        XCTAssertEqual(Set(radio.tracks.map(\.id)), ["ok", "adjacent"])
    }

}
