import Foundation
import XCTest
@testable import Mai

/// Offline, deterministic planning and candidate-ranking benchmarks for `LocalHeuristicAgent`
/// and `DJCandidateRanker` at realistic and adversarial scales.
///
/// Emits one machine-readable JSON line per scenario prefixed with `MAI_PLANNING_BENCHMARK_JSON `
/// (and attaches the JSON to XCTest results) with median/p95 timings, tool call volume, and
/// quality regression checks for anchors, hard bans, and cooldowns.
/// No wallclock threshold assertions are applied so the suite runs reliably across Debug hosts.
final class PlanningBenchmarks: XCTestCase {

    // MARK: - Benchmark Report Schema

    private static let jsonPrefix = "MAI_PLANNING_BENCHMARK_JSON "

    private struct TimingStats: Codable, Sendable {
        let min: Double
        let median: Double
        let p95: Double
        let max: Double
        let mean: Double
    }

    private struct ToolBreakdown: Codable, Sendable {
        let searchCatalog: Double
        let fetchRelated: Double
        let fetchNewReleases: Double
        let saveTasteNote: Double

        enum CodingKeys: String, CodingKey {
            case searchCatalog = "search_catalog"
            case fetchRelated = "fetch_related"
            case fetchNewReleases = "fetch_new_releases"
            case saveTasteNote = "save_taste_note"
        }
    }

    private struct ToolCallStats: Codable, Sendable {
        let perSampleMean: Double
        let perSampleMedian: Double
        let perSampleP95: Double
        let totalMeasured: Int
        let tracksReturnedPerSampleMean: Double
        let breakdownPerSample: ToolBreakdown

        enum CodingKeys: String, CodingKey {
            case perSampleMean = "per_sample_mean"
            case perSampleMedian = "per_sample_median"
            case perSampleP95 = "per_sample_p95"
            case totalMeasured = "total_measured"
            case tracksReturnedPerSampleMean = "tracks_returned_per_sample_mean"
            case breakdownPerSample = "breakdown_per_sample"
        }
    }

    private struct InputScaleStats: Codable, Sendable {
        let candidatePoolSize: Int
        let likedTracks: Int
        let recentTracks: Int
        let bannedTerms: Int
        let cooldownTracks: Int
        let preferenceNotes: Int

        enum CodingKeys: String, CodingKey {
            case candidatePoolSize = "candidate_pool_size"
            case likedTracks = "liked_tracks"
            case recentTracks = "recent_tracks"
            case bannedTerms = "banned_terms"
            case cooldownTracks = "cooldown_tracks"
            case preferenceNotes = "preference_notes"
        }
    }

    private struct QualityReport: Codable, Sendable {
        let trackCount: Int
        let uniqueTrackIDs: Int
        let uniqueDedupKeys: Int
        let coreAnchorCount: Int
        let discoveryCount: Int
        let maxTracksPerArtist: Int
        let adjacentArtistRepeats: Int
        let bannedLeaks: Int
        let cooldownLeaks: Int
        let currentTrackLeaks: Int
        let offTasteSpamLeaks: Int
        let directAnchorPinned: Bool?
        let anchorCheckPassed: Bool
        let hardBanCheckPassed: Bool
        let cooldownCheckPassed: Bool

        enum CodingKeys: String, CodingKey {
            case trackCount = "track_count"
            case uniqueTrackIDs = "unique_track_ids"
            case uniqueDedupKeys = "unique_dedup_keys"
            case coreAnchorCount = "core_anchor_count"
            case discoveryCount = "discovery_count"
            case maxTracksPerArtist = "max_tracks_per_artist"
            case adjacentArtistRepeats = "adjacent_artist_repeats"
            case bannedLeaks = "banned_leaks"
            case cooldownLeaks = "cooldown_leaks"
            case currentTrackLeaks = "current_track_leaks"
            case offTasteSpamLeaks = "off_taste_spam_leaks"
            case directAnchorPinned = "direct_anchor_pinned"
            case anchorCheckPassed = "anchor_check_passed"
            case hardBanCheckPassed = "hard_ban_check_passed"
            case cooldownCheckPassed = "cooldown_check_passed"
        }
    }

    private struct BenchmarkReport: Codable, Sendable {
        let schemaVersion: Int
        let scenario: String
        let category: String
        let mode: String
        let scale: String
        let warmupSamples: Int
        let measuredSamples: Int
        let timingMs: TimingStats
        let toolCalls: ToolCallStats?
        let inputScale: InputScaleStats
        let outputQuality: QualityReport

        enum CodingKeys: String, CodingKey {
            case schemaVersion = "schema_version"
            case scenario
            case category
            case mode
            case scale
            case warmupSamples = "warmup_samples"
            case measuredSamples = "measured_samples"
            case timingMs = "timing_ms"
            case toolCalls = "tool_calls"
            case inputScale = "input_scale"
            case outputQuality = "output_quality"
        }
    }

    // MARK: - Deterministic PRNG & Track Builder (Reusing TestHelpers)

    private struct DeterministicRNG: Sendable {
        private var state: UInt64

        init(seed: UInt64) {
            self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
        }

        mutating func nextUInt64() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func nextInt(upperBound: Int) -> Int {
            guard upperBound > 0 else { return 0 }
            return Int(nextUInt64() % UInt64(upperBound))
        }
    }

    /// Reuses `Track.fixture` from `TestHelpers.swift` while optionally attaching `album` and `releaseYear`.
    private static func makeTrack(
        id: String,
        title: String,
        artist: String,
        album: String? = "Album",
        duration: Double = 210,
        releaseYear: Int? = nil,
        provider: MusicProviderKind = .youtubeMusic
    ) -> Track {
        let base = Track.fixture(
            id: id,
            title: title,
            artist: artist,
            duration: duration,
            provider: provider
        )
        if album == base.album && releaseYear == base.releaseYear {
            return base
        }
        return Track(
            id: base.id,
            uri: base.uri,
            title: base.title,
            artist: base.artist,
            album: album,
            durationSeconds: base.durationSeconds,
            provider: base.provider,
            artworkURL: base.artworkURL,
            releaseYear: releaseYear
        )
    }

    // MARK: - Strict-Concurrency Tool Call Recorder

    private struct ToolCallSnapshot: Sendable {
        var searchCatalog: Int = 0
        var fetchRelated: Int = 0
        var fetchNewReleases: Int = 0
        var saveTasteNote: Int = 0
        var tracksReturned: Int = 0

        var total: Int {
            searchCatalog + fetchRelated + fetchNewReleases + saveTasteNote
        }
    }

    private final class ToolCallCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var current = ToolCallSnapshot()

        func recordSearch(returnedCount: Int) {
            lock.withLock {
                current.searchCatalog += 1
                current.tracksReturned += returnedCount
            }
        }

        func recordRelated(returnedCount: Int) {
            lock.withLock {
                current.fetchRelated += 1
                current.tracksReturned += returnedCount
            }
        }

        func recordNewReleases(returnedCount: Int) {
            lock.withLock {
                current.fetchNewReleases += 1
                current.tracksReturned += returnedCount
            }
        }

        func recordSaveTasteNote() {
            lock.withLock {
                current.saveTasteNote += 1
            }
        }

        func takeSnapshotAndReset() -> ToolCallSnapshot {
            lock.withLock {
                let snap = current
                current = ToolCallSnapshot()
                return snap
            }
        }
    }

    // MARK: - Synthetic Deterministic Catalog & DJTools Harness

    private struct SyntheticCatalog: Sendable {
        let searchByNormalizedKey: [String: [Track]]
        let newReleaseQueryTracks: [Track]
        let defaultSearchTracks: [Track]
        let relatedByTrackID: [String: [Track]]
        let relatedByArtist: [String: [Track]]
        let defaultRelatedTracks: [Track]
        let newReleasesPool: [Track]
        let knownOffTasteSpamIDs: Set<String>
        let directRequestAnchorID: String
        let totalCatalogEntries: Int

        func search(query: String, limit: Int) -> [Track] {
            guard limit > 0 else { return [] }
            let lower = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lower.contains("new release") {
                return Array(newReleaseQueryTracks.prefix(limit))
            }
            if let exact = searchByNormalizedKey[lower] {
                return Array(exact.prefix(limit))
            }
            // Deterministic substring lookup for variations across pre/post query formatting
            for (key, tracks) in searchByNormalizedKey.sorted(by: { $0.key < $1.key }) {
                if lower.contains(key) || key.contains(lower) {
                    return Array(tracks.prefix(limit))
                }
            }
            return Array(defaultSearchTracks.prefix(limit))
        }

        func related(to track: Track, limit: Int) -> [Track] {
            guard limit > 0 else { return [] }
            if let exact = relatedByTrackID[track.id] {
                return Array(exact.prefix(limit))
            }
            let normArtist = track.primaryArtistNormalized
            if let byArtist = relatedByArtist[normArtist] {
                return Array(byArtist.prefix(limit))
            }
            return Array(defaultRelatedTracks.prefix(limit))
        }

        func newReleases(limit: Int) -> [Track] {
            guard limit > 0 else { return [] }
            return Array(newReleasesPool.prefix(limit))
        }

        func makeTools(counter: ToolCallCounter) -> DJTools {
            let catalog = self
            return DJTools(
                searchCatalog: { query, limit in
                    let hits = catalog.search(query: query, limit: limit)
                    counter.recordSearch(returnedCount: hits.count)
                    return hits
                },
                fetchRelated: { track, limit in
                    let hits = catalog.related(to: track, limit: limit)
                    counter.recordRelated(returnedCount: hits.count)
                    return hits
                },
                fetchNewReleases: { limit in
                    let hits = catalog.newReleases(limit: limit)
                    counter.recordNewReleases(returnedCount: hits.count)
                    return hits
                },
                saveTasteNote: { _, _ in
                    counter.recordSaveTasteNote()
                }
            )
        }
    }

    private struct AgentFixture: Sendable {
        let context: DJContext
        let catalog: SyntheticCatalog
        let activeCooldownIDs: Set<String>
        let anchorArtists: Set<String>
    }

    private static let adversarialBannedTerms: [String] = [
        "Nickelback",
        "Air",
        "AC/DC",
        "Imagine Dragons",
        "Pitbull",
        "Maroon 5",
        "Creed",
        "Limp Bizkit",
        "Flo Rida",
        "Jason Derulo",
        "Meghan Trainor",
        "Bebe Rexha",
        "DJ Khaled",
        "Lil Pump",
        "6ix9ine",
        "Machine Gun Kelly",
        "Chainsmokers",
        "Panic! At The Disco",
        "Train",
        "Hootie"
    ]

    private static let realisticBannedTerms: [String] = [
        "Nickelback",
        "Air",
        "AC/DC"
    ]

    private static func makeAgentFixture(
        adversarial: Bool,
        isStagnating: Bool,
        now: Date
    ) -> AgentFixture {
        let currentYear = Calendar.current.component(.year, from: now)
        var rng = DeterministicRNG(seed: adversarial ? 0xA11CE_2026_02 : 0xA11CE_2026_01)

        let currentTrack = makeTrack(
            id: "cur-khru-0",
            title: "Time (You and I)",
            artist: "Khruangbin",
            album: "Mordechai",
            duration: 342,
            releaseYear: currentYear - 6
        )

        // Cooldown trap IDs (< 4h soft cooldown)
        let cdCoreBonobo = "cd-core-bonobo"
        let cdHopSkinshape = "cd-hop-skinshape"
        let cdFreshYussef = "cd-fresh-yussef"
        let cdFreshSearch = "cd-fresh-search-bonobo"

        var recentPlayedTrackDates: [String: Date] = [
            cdCoreBonobo: now.addingTimeInterval(-55 * 60),
            cdHopSkinshape: now.addingTimeInterval(-95 * 60),
            cdFreshYussef: now.addingTimeInterval(-40 * 60),
            cdFreshSearch: now.addingTimeInterval(-125 * 60),
            "cd-bg-1": now.addingTimeInterval(-30 * 60),
            "cd-bg-2": now.addingTimeInterval(-75 * 60),
            "cd-bg-3": now.addingTimeInterval(-150 * 60),
            "cd-bg-4": now.addingTimeInterval(-200 * 60),
            // Fatigued (> 4h, <= 72h)
            "fatigued-1": now.addingTimeInterval(-10 * 3600),
            "fatigued-2": now.addingTimeInterval(-18 * 3600),
            "fatigued-3": now.addingTimeInterval(-26 * 3600),
            "fatigued-4": now.addingTimeInterval(-40 * 3600)
        ]

        var activeCooldownIDs: Set<String> = [
            cdCoreBonobo, cdHopSkinshape, cdFreshYussef, cdFreshSearch,
            "cd-bg-1", "cd-bg-2", "cd-bg-3", "cd-bg-4"
        ]

        if adversarial {
            for idx in 0..<72 {
                let id = "cd-adv-hot-\(idx)"
                let minutesAgo = Double(15 + (idx * 3) % 210)
                recentPlayedTrackDates[id] = now.addingTimeInterval(-minutesAgo * 60)
                activeCooldownIDs.insert(id)
            }
            for idx in 0..<36 {
                let id = "cd-adv-warm-\(idx)"
                let hoursAgo = Double(6 + (idx * 2) % 60)
                recentPlayedTrackDates[id] = now.addingTimeInterval(-hoursAgo * 3600)
            }
        }

        let coreSearchTracks: [Track] = [
            makeTrack(id: "core-khru-1", title: "August 10", artist: "Khruangbin", album: "Con Todo El Mundo", duration: 265, releaseYear: currentYear - 8),
            makeTrack(id: "core-khru-1-vid", title: "August 10 (Official Video)", artist: "Khruangbin", album: "Con Todo El Mundo", duration: 268, releaseYear: currentYear - 8),
            makeTrack(id: "core-parcels-1", title: "Tieduprightnow", artist: "Parcels", album: "Parcels", duration: 250, releaseYear: currentYear - 8),
            makeTrack(id: "core-fair-1", title: "Golden Thread", artist: "Fair", album: "Sunlit Rooms", duration: 224, releaseYear: currentYear - 3),
            makeTrack(id: "trap-ban-nick-1", title: "Photograph", artist: "Nickelback", album: "All the Right Reasons", duration: 258, releaseYear: currentYear - 15),
            makeTrack(id: cdCoreBonobo, title: "Cirrus", artist: "Bonobo", album: "The North Borders", duration: 352, releaseYear: currentYear - 12)
        ]

        let bridgeSearchTracks: [Track] = [
            makeTrack(id: "bridge-bbng-1", title: "Time Moves Slow", artist: "BADBADNOTGOOD, Sam Herring", album: "IV", duration: 273, releaseYear: currentYear - 10),
            makeTrack(id: "bridge-bbng-1-vid", title: "Time Moves Slow (Official Video)", artist: "BADBADNOTGOOD", album: "IV", duration: 274, releaseYear: currentYear - 10),
            makeTrack(id: "bridge-hiatus-1", title: "Red Room", artist: "Hiatus Kaiyote", album: "Mood Valiant", duration: 232, releaseYear: currentYear - 5),
            makeTrack(id: "trap-ban-air-1", title: "Sexy Boy", artist: "Air", album: "Moon Safari", duration: 298, releaseYear: currentYear - 20),
            makeTrack(id: "bridge-sampha-1", title: "Spirit 2.0", artist: "Sampha", album: "Lahai", duration: 289, releaseYear: currentYear - 3),
            makeTrack(id: "bridge-cleo-1", title: "When I'm in Your Arms", artist: "Cleo Sol", album: "Rose in the Dark", duration: 315, releaseYear: currentYear - 6)
        ]

        let newReleaseQueryTracks: [Track] = [
            makeTrack(id: "fresh-q-menitrust-dup", title: "Solstice (Official Video)", artist: "Men I Trust", album: "Solstice EP", duration: 236, releaseYear: currentYear),
            makeTrack(id: "fresh-q-parcels", title: "Morning Light", artist: "Parcels", album: "Daybreak", duration: 244, releaseYear: currentYear),
            makeTrack(id: "fresh-q-oldcat", title: "Cold Little Heart", artist: "Michael Kiwanuka", album: "Love & Hate", duration: 310, releaseYear: currentYear - 10),
            makeTrack(id: "fresh-q-limp", title: "Pulsar Glow", artist: "L'Impératrice", album: "Pulsar", duration: 218, releaseYear: currentYear),
            makeTrack(id: "trap-ban-air-new", title: "Kelly Watch the Stars", artist: "Air", album: "Moon Safari", duration: 224, releaseYear: currentYear),
            makeTrack(id: cdFreshSearch, title: "Linked (Late Spin)", artist: "Bonobo", album: "Fragments", duration: 295, releaseYear: currentYear)
        ]

        let directRequestID = "direct-daft-ic"
        let directSearchTracks: [Track] = [
            makeTrack(id: directRequestID, title: "Instant Crush", artist: "Daft Punk, Julian Casablancas", album: "Random Access Memories", duration: 337, releaseYear: currentYear - 13),
            makeTrack(id: "direct-daft-ic-vid", title: "Instant Crush (Official Video)", artist: "Daft Punk", album: "Random Access Memories", duration: 340, releaseYear: currentYear - 13),
            makeTrack(id: "direct-daft-2", title: "Veridis Quo", artist: "Daft Punk", album: "Discovery", duration: 345, releaseYear: currentYear - 25),
            makeTrack(id: "trap-ban-nick-direct", title: "Rockstar", artist: "Nickelback", album: "All the Right Reasons", duration: 254, releaseYear: currentYear - 15),
            makeTrack(id: cdCoreBonobo, title: "Cirrus", artist: "Bonobo", album: "The North Borders", duration: 352, releaseYear: currentYear - 12)
        ]

        let hop1FromCurrent: [Track] = [
            makeTrack(id: "hop1-khru-2", title: "White Gloves", artist: "Khruangbin", album: "The Universe Smiles Upon You", duration: 218, releaseYear: currentYear - 11),
            makeTrack(id: "hop1-khru-3", title: "People Everywhere", artist: "Khruangbin", album: "The Universe Smiles Upon You", duration: 158, releaseYear: currentYear - 11),
            makeTrack(id: "hop1-glass-1", title: "Mirage", artist: "Glass Beams", album: "Mirage EP", duration: 241, releaseYear: currentYear - 5),
            makeTrack(id: "hop1-balthvs-1", title: "Olas", artist: "BALTHVS", album: "Harvest", duration: 207, releaseYear: currentYear - 2),
            makeTrack(id: "hop1-arc-1", title: "Strolling", artist: "Arc De Soleil", album: "Lumin Rain", duration: 230, releaseYear: currentYear - 2),
            makeTrack(id: cdHopSkinshape, title: "I Didn't Know", artist: "Skinshape", album: "Filoxiny", duration: 252, releaseYear: currentYear - 7)
        ]

        let hop2FromGlassBeams: [Track] = [
            makeTrack(id: "hop2-glass-dup", title: "Mirage [Official Audio]", artist: "Glass Beams", album: "Mirage EP", duration: 241, releaseYear: currentYear - 5),
            makeTrack(id: "cur-khru-0-vid", title: "Time (You and I) (Official Video)", artist: "Khruangbin", album: "Mordechai", duration: 344, releaseYear: currentYear - 6),
            makeTrack(id: "hop2-yussef-1", title: "Black Classical Music", artist: "Yussef Dayes", album: "Black Classical Music", duration: 318, releaseYear: currentYear - 3),
            makeTrack(id: "hop2-sault-1", title: "Wildfires", artist: "SAULT", album: "Untitled (Black Is)", duration: 207, releaseYear: currentYear - 6),
            makeTrack(id: "trap-ban-acdc-1", title: "Back in Black", artist: "AC/DC", album: "Back in Black", duration: 255, releaseYear: currentYear - 20),
            makeTrack(id: "trap-ban-air-title", title: "Playground Love — Air", artist: "French Anthology", album: "Late Compilations", duration: 212, releaseYear: currentYear - 18)
        ]

        let hop1FromDirect: [Track] = [
            makeTrack(id: "rel-dp-1", title: "Get Lucky", artist: "Daft Punk, Pharrell Williams", album: "Random Access Memories", duration: 369, releaseYear: currentYear - 13),
            makeTrack(id: "rel-ic-audio", title: "Instant Crush [Official Audio]", artist: "Daft Punk", album: "Random Access Memories", duration: 337, releaseYear: currentYear - 13),
            makeTrack(id: "rel-justice-1", title: "D.A.N.C.E.", artist: "Justice", album: "Cross", duration: 242, releaseYear: currentYear - 19),
            makeTrack(id: "rel-phoenix-1", title: "1901", artist: "Phoenix", album: "Wolfgang Amadeus Phoenix", duration: 193, releaseYear: currentYear - 17),
            makeTrack(id: "rel-parcels-1", title: "Lightenup", artist: "Parcels", album: "Parcels", duration: 237, releaseYear: currentYear - 8),
            makeTrack(id: cdHopSkinshape, title: "I Didn't Know", artist: "Skinshape", album: "Filoxiny", duration: 252, releaseYear: currentYear - 7)
        ]

        let hop2FromJustice: [Track] = [
            makeTrack(id: "hop2-kavinsky-1", title: "Nightcall", artist: "Kavinsky", album: "OutRun", duration: 258, releaseYear: currentYear - 14),
            makeTrack(id: "hop2-limp-1", title: "Agitations Tropicales", artist: "L'Impératrice", album: "Odyssée", duration: 249, releaseYear: currentYear - 10),
            makeTrack(id: "hop2-metro-1", title: "The Look", artist: "Metronomy", album: "The English Riviera", duration: 277, releaseYear: currentYear - 15),
            makeTrack(id: "hop2-breakbot-1", title: "Baby I'm Yours", artist: "Breakbot", album: "By Your Side", duration: 215, releaseYear: currentYear - 14),
            makeTrack(id: "trap-ban-air-direct", title: "All I Need", artist: "Air", album: "Moon Safari", duration: 268, releaseYear: currentYear - 20),
            makeTrack(id: "hop2-dup-phoenix", title: "1901 - Official Music Video", artist: "Phoenix", album: "Wolfgang Amadeus Phoenix", duration: 195, releaseYear: currentYear - 17)
        ]

        let spamFresh1 = "fresh-spam-soundtrack"
        let spamFresh2 = "fresh-spam-viralpop"
        let newReleasesPool: [Track] = [
            makeTrack(id: "fresh-on-menitrust", title: "Solstice", artist: "Men I Trust", album: "Solstice EP", duration: 235, releaseYear: currentYear),
            makeTrack(id: "fresh-on-skinshape", title: "Night Mirage", artist: "Skinshape", album: "Night Mirage", duration: 229, releaseYear: currentYear),
            makeTrack(id: "fresh-on-leon", title: "Daybreak Groove", artist: "Leon Bridges", album: "Daybreak", duration: 246, releaseYear: currentYear),
            makeTrack(id: "fresh-on-misch", title: "Dusk Signal", artist: "Tom Misch", album: "Dusk Signal", duration: 214, releaseYear: currentYear),
            makeTrack(id: spamFresh1, title: "Main Title (Original Motion Picture Soundtrack)", artist: "Hans Zimmer", album: "Cinema Score", duration: 310, releaseYear: currentYear),
            makeTrack(id: spamFresh2, title: "Viral Meme Pop", artist: "Chart Spam Collective", album: "Top 40 Hits", duration: 165, releaseYear: currentYear),
            makeTrack(id: "trap-ban-nick-fresh", title: "New Arena Anthem", artist: "Nickelback", album: "Arena 2026", duration: 232, releaseYear: currentYear),
            makeTrack(id: cdFreshYussef, title: "Just Dropped Cooldown", artist: "Yussef Dayes", album: "Live Cut", duration: 274, releaseYear: currentYear)
        ]

        let catalog = SyntheticCatalog(
            searchByNormalizedKey: [
                "khruangbin warm psychedelic groove": coreSearchTracks,
                "khruangbin": coreSearchTracks,
                "badbadnotgood": bridgeSearchTracks,
                "instant crush daft punk": directSearchTracks,
                "daft punk": directSearchTracks
            ],
            newReleaseQueryTracks: newReleaseQueryTracks,
            defaultSearchTracks: coreSearchTracks,
            relatedByTrackID: [
                currentTrack.id: hop1FromCurrent,
                "hop1-glass-1": hop2FromGlassBeams,
                directRequestID: hop1FromDirect,
                "rel-justice-1": hop2FromJustice
            ],
            relatedByArtist: [
                "khruangbin": hop1FromCurrent,
                "glass beams": hop2FromGlassBeams,
                "daft punk": hop1FromDirect,
                "justice": hop2FromJustice
            ],
            defaultRelatedTracks: hop2FromGlassBeams,
            newReleasesPool: newReleasesPool,
            knownOffTasteSpamIDs: [spamFresh1, spamFresh2],
            directRequestAnchorID: directRequestID,
            totalCatalogEntries: coreSearchTracks.count
                + bridgeSearchTracks.count
                + newReleaseQueryTracks.count
                + directSearchTracks.count
                + hop1FromCurrent.count
                + hop2FromGlassBeams.count
                + hop1FromDirect.count
                + hop2FromJustice.count
                + newReleasesPool.count
        )

        // Build TasteSnapshot (realistic vs adversarial scale)
        let libraryArtists = [
            "Khruangbin", "Parcels", "Men I Trust", "Bonobo", "Glass Beams",
            "Yussef Dayes", "Skinshape", "BALTHVS", "Arc De Soleil", "SAULT",
            "Tom Misch", "Floating Points", "Caribou", "Bicep", "Four Tet",
            "Maribou State", "Kiasmos", "Jungle", "Leon Bridges", "Overmono"
        ]

        let likedCount = adversarial ? 200 : 24
        let recentCount = adversarial ? 200 : 20

        var likedTracks: [Track] = []
        likedTracks.reserveCapacity(likedCount)
        for idx in 0..<likedCount {
            let artist = libraryArtists[idx % libraryArtists.count]
            let year = currentYear - (1 + rng.nextInt(upperBound: 12))
            let dur = Double(175 + rng.nextInt(upperBound: 220))
            likedTracks.append(makeTrack(
                id: "lib-liked-\(idx)",
                title: "Liked Anchor \(idx)",
                artist: artist,
                album: "Vault \(idx % 12)",
                duration: dur,
                releaseYear: year
            ))
        }

        var recentTracks: [Track] = []
        recentTracks.reserveCapacity(recentCount)
        for idx in 0..<recentCount {
            let artist = libraryArtists[(idx + 3) % libraryArtists.count]
            let year = currentYear - (rng.nextInt(upperBound: 10))
            let dur = Double(160 + rng.nextInt(upperBound: 240))
            recentTracks.append(makeTrack(
                id: "lib-recent-\(idx)",
                title: "Recent Spin \(idx)",
                artist: artist,
                album: "Session \(idx % 10)",
                duration: dur,
                releaseYear: year
            ))
        }

        var preferenceNotes: [String] = [
            "warm analog grooves",
            "french touch basslines",
            "psychedelic soul guitar",
            "crisp late evening drums"
        ]
        if adversarial {
            for idx in 0..<26 {
                preferenceNotes.append("nuanced listening note \(idx) warm tape percussion jazz groove")
            }
        }

        var artistLoveAffinities: [String: Double] = [
            "khruangbin": 1.35,
            "parcels": 1.20,
            "men i trust": 1.10,
            "bonobo": 1.05,
            "glass beams": 0.90,
            "yussef dayes": 0.85,
            "skinshape": 0.80,
            "leon bridges": 0.78,
            "tom misch": 0.76,
            "daft punk": 1.15
        ]
        var recentPlayedArtistCounts: [String: Int] = [
            "overplayed echo": 4,
            "khruangbin": 1,
            "bonobo": 2
        ]
        var recentArtistLastPlayed: [String: Date] = [
            "overplayed echo": now.addingTimeInterval(-3 * 3600),
            "khruangbin": now.addingTimeInterval(-6 * 3600),
            "bonobo": now.addingTimeInterval(-55 * 60)
        ]
        var artistSkipPenalties: [String: Double] = [
            "skip heavy artist": 1.4
        ]

        if adversarial {
            for idx in 0..<52 {
                let key = "synthetic affinity artist \(idx)"
                artistLoveAffinities[key] = 0.25 + Double(idx % 10) * 0.11
            }
            for idx in 0..<57 {
                let key = "synthetic recent artist \(idx)"
                recentPlayedArtistCounts[key] = 1 + (idx % 5)
                recentArtistLastPlayed[key] = now.addingTimeInterval(-Double(2 + idx % 48) * 3600)
            }
            for idx in 0..<29 {
                artistSkipPenalties["synthetic skipped artist \(idx)"] = 0.35 + Double(idx % 4) * 0.35
            }
        }

        let taste = TasteSnapshot(
            recentTracks: recentTracks,
            likedTracks: likedTracks,
            preferenceNotes: preferenceNotes,
            bannedArtists: adversarial ? adversarialBannedTerms : realisticBannedTerms,
            recentlySkipped: ["Skipped Cut — Skip Heavy Artist"],
            recentlyLoved: ["August 10 — Khruangbin", "Tieduprightnow — Parcels"],
            recentlyCompleted: ["Time (You and I) — Khruangbin"],
            recentPlayedTrackDates: recentPlayedTrackDates,
            recentPlayedArtistCounts: recentPlayedArtistCounts,
            recentArtistLastPlayed: recentArtistLastPlayed,
            artistSkipPenalties: artistSkipPenalties,
            artistLoveAffinities: artistLoveAffinities,
            explorationTemperature: isStagnating ? 0.42 : 0.30,
            isStagnating: isStagnating,
            consecutiveEarlySkips: isStagnating ? 2 : 0
        )

        let multimodal = MultimodalContext(
            activity: adversarial ? .walking : .stationary,
            audioRoute: .headphones,
            dayOfWeekLabel: "Wednesday",
            timeOfDayLabel: "evening",
            isWeekend: false,
            ambientBrightness: 0.32
        )

        let context = DJContext(
            currentTrack: currentTrack,
            recentQueueHistory: Array(recentTracks.prefix(6)),
            taste: taste,
            currentVibe: .twilightOcean,
            activeDirection: "Khruangbin warm psychedelic groove",
            timeOfDayLabel: "evening",
            multimodal: multimodal
        )

        return AgentFixture(
            context: context,
            catalog: catalog,
            activeCooldownIDs: activeCooldownIDs,
            anchorArtists: ["khruangbin", "parcels", "fair", "daft punk", "badbadnotgood"]
        )
    }

    // MARK: - Direct Ranker Fixtures (Realistic + Adversarial Scale)

    private struct RankerFixture: Sendable {
        let candidates: [CandidateTrack]
        let context: DJContext
        let now: Date
        let activeCooldownIDs: Set<String>
        let offTasteSpamIDs: Set<String>
        let directAnchorID: String?
        let nearMissAllowedIDs: Set<String>
    }

    private static func fixedBenchmarkDate() -> Date {
        var comps = DateComponents()
        comps.calendar = Calendar(identifier: .gregorian)
        comps.timeZone = TimeZone(secondsFromGMT: 0)
        comps.year = 2026
        comps.month = 6
        comps.day = 15
        comps.hour = 19
        comps.minute = 0
        comps.second = 0
        return comps.date!
    }

    private static func makeRankerFixture(
        adversarial: Bool,
        includeDirectRequest: Bool
    ) -> RankerFixture {
        let now = fixedBenchmarkDate()
        let currentYear = 2026
        var rng = DeterministicRNG(seed: adversarial ? 0xBEEF_9902 : 0xBEEF_9901)

        let currentTrack = makeTrack(
            id: "rank-cur-0",
            title: "Current Groove",
            artist: "Anchor Alpha",
            album: "Now Playing",
            duration: 245,
            releaseYear: currentYear - 4
        )

        var candidates: [CandidateTrack] = []
        var recentPlayedTrackDates: [String: Date] = [:]
        var activeCooldownIDs = Set<String>()
        var offTasteSpamIDs = Set<String>()
        var nearMissAllowedIDs = Set<String>()
        var artistLoveAffinities: [String: Double] = [:]
        var recentPlayedArtistCounts: [String: Int] = [:]
        var recentArtistLastPlayed: [String: Date] = [:]
        var artistSkipPenalties: [String: Double] = [:]

        let directAnchorID: String? = includeDirectRequest ? "rank-direct-anchor" : nil
        if let directID = directAnchorID {
            let directTrack = makeTrack(
                id: directID,
                title: "Instant Crush",
                artist: "Daft Punk, Julian Casablancas",
                album: "Random Access Memories",
                duration: 337,
                releaseYear: currentYear - 13
            )
            // Place video/audio duplicates BEFORE the canonical direct track with higher proximity
            // to stress deduplication precedence under direct-request pinning.
            candidates.append(CandidateTrack(
                track: makeTrack(id: "\(directID)-vid", title: "Instant Crush (Official Video)", artist: "Daft Punk", duration: 340, releaseYear: currentYear - 13),
                source: .discoveryTwoHop,
                tasteProximity: 0.99,
                isDirectRequest: false
            ))
            candidates.append(CandidateTrack(
                track: makeTrack(id: "\(directID)-aud", title: "Instant Crush [Official Audio]", artist: "Daft Punk", duration: 337, releaseYear: currentYear - 13),
                source: .freshRelease,
                tasteProximity: 0.98,
                isDirectRequest: false
            ))
            candidates.append(CandidateTrack(
                track: directTrack,
                source: .core,
                tasteProximity: 0.84,
                isDirectRequest: true
            ))
            if adversarial {
                candidates.append(CandidateTrack(
                    track: makeTrack(id: "\(directID)-mv", title: "Instant Crush - Official Music Video", artist: "Daft Punk", duration: 342, releaseYear: currentYear - 13),
                    source: .discoveryBridge,
                    tasteProximity: 0.97,
                    isDirectRequest: false
                ))
            }
            artistLoveAffinities["daft punk"] = 1.25
        }

        // Current track + duplicate metadata variant (must both be excluded)
        candidates.append(CandidateTrack(track: currentTrack, source: .core, tasteProximity: 0.96))
        candidates.append(CandidateTrack(
            track: makeTrack(id: "rank-cur-0-vid", title: "Current Groove (Official Video)", artist: "Anchor Alpha", duration: 247, releaseYear: currentYear - 4),
            source: .core,
            tasteProximity: 0.95
        ))

        // Qualifying core anchors
        let coreArtistCount = adversarial ? 24 : 10
        for idx in 0..<coreArtistCount {
            let artist = "Core Artist \(idx)"
            let track = makeTrack(
                id: "rank-core-\(idx)",
                title: "Velvet Cut \(idx)",
                artist: artist,
                album: "Analog Sessions \(idx % 6)",
                duration: Double(180 + (idx * 17) % 160),
                releaseYear: currentYear - (2 + idx % 8)
            )
            candidates.append(CandidateTrack(
                track: track,
                source: .core,
                tasteProximity: 0.74 + Double(idx % 5) * 0.03
            ))
            artistLoveAffinities[artist.lowercased()] = 0.65 + Double(idx % 6) * 0.14

            // Duplicate metadata variants on a subset of core tracks
            if idx % 3 == 0 {
                candidates.append(CandidateTrack(
                    track: makeTrack(
                        id: "rank-core-\(idx)-dup-vid",
                        title: "Velvet Cut \(idx) (Official Video)",
                        artist: "\(artist), Guest Vocal",
                        album: "Video Singles",
                        duration: track.durationSeconds ?? 210,
                        releaseYear: track.releaseYear
                    ),
                    source: .discoveryTwoHop,
                    tasteProximity: 0.91
                ))
            }
        }

        // Adversarial single-artist flood (40 tracks by one high-affinity artist)
        if adversarial {
            let floodArtist = "Flooded Favorite"
            artistLoveAffinities[floodArtist.lowercased()] = 1.50
            for idx in 0..<40 {
                candidates.append(CandidateTrack(
                    track: makeTrack(
                        id: "rank-flood-\(idx)",
                        title: "Flood Track \(idx)",
                        artist: floodArtist,
                        album: "Mega Anthology",
                        duration: Double(190 + (idx * 7) % 120),
                        releaseYear: currentYear - (idx % 6)
                    ),
                    source: .core,
                    tasteProximity: 0.92 - Double(idx) * 0.002
                ))
            }
        }

        // Qualifying discovery candidates (2-hop + bridge)
        let discoveryCount = adversarial ? 28 : 10
        for idx in 0..<discoveryCount {
            let artist = "Discovery Artist \(idx)"
            let source: CandidateSource = idx.isMultiple(of: 2) ? .discoveryTwoHop : .discoveryBridge
            let track = makeTrack(
                id: "rank-disc-\(idx)",
                title: "Horizon Drift \(idx)",
                artist: artist,
                album: "Adjacent Scene \(idx % 5)",
                duration: Double(170 + (idx * 19) % 170),
                releaseYear: currentYear - (1 + idx % 5)
            )
            candidates.append(CandidateTrack(
                track: track,
                source: source,
                tasteProximity: 0.70 + Double(idx % 5) * 0.04
            ))
            if adversarial && idx < 18 {
                let suffix = idx.isMultiple(of: 2) ? " [Official Audio]" : " (Remastered 2025)"
                candidates.append(CandidateTrack(
                    track: makeTrack(
                        id: "rank-disc-\(idx)-dup",
                        title: "Horizon Drift \(idx)\(suffix)",
                        artist: artist,
                        album: "Deluxe",
                        duration: track.durationSeconds ?? 210,
                        releaseYear: track.releaseYear
                    ),
                    source: .discoveryBridge,
                    tasteProximity: 0.68
                ))
            }
        }

        // Qualifying on-taste fresh releases
        let onTasteFreshCount = adversarial ? 16 : 6
        for idx in 0..<onTasteFreshCount {
            let artist = "Fresh Aligned \(idx)"
            let track = makeTrack(
                id: "rank-fresh-on-\(idx)",
                title: "Solstice Signal \(idx)",
                artist: artist,
                album: "2026 Drops",
                duration: Double(185 + (idx * 13) % 130),
                releaseYear: currentYear
            )
            candidates.append(CandidateTrack(
                track: track,
                source: .freshRelease,
                tasteProximity: 0.78 + Double(idx % 4) * 0.03
            ))
            if adversarial && idx < 8 {
                candidates.append(CandidateTrack(
                    track: makeTrack(
                        id: "rank-fresh-on-\(idx)-dup",
                        title: "Solstice Signal \(idx) - Official Visualizer",
                        artist: artist,
                        album: "2026 Drops",
                        duration: track.durationSeconds ?? 210,
                        releaseYear: currentYear
                    ),
                    source: .freshRelease,
                    tasteProximity: 0.75
                ))
            }
        }

        // Off-taste fresh release spam (below 0.45 floor -> must be excluded)
        let spamCount = adversarial ? 36 : 6
        for idx in 0..<spamCount {
            let id = "rank-fresh-spam-\(idx)"
            offTasteSpamIDs.insert(id)
            candidates.append(CandidateTrack(
                track: makeTrack(
                    id: id,
                    title: "Viral Chart Hit \(idx)",
                    artist: "Off Taste Pop \(idx)",
                    album: "Global Top 50",
                    duration: 168,
                    releaseYear: currentYear
                ),
                source: .freshRelease,
                tasteProximity: idx.isMultiple(of: 2) ? 0.12 : 0.30
            ))
        }

        // Hard-ban traps (exact artist, featured artist, title-embedded, punctuation)
        let bannedTerms = adversarial ? adversarialBannedTerms : realisticBannedTerms
        let banTrapCount = adversarial ? 44 : 8
        for idx in 0..<banTrapCount {
            let term = bannedTerms[idx % bannedTerms.count]
            let track: Track
            switch idx % 3 {
            case 0:
                track = makeTrack(id: "rank-ban-\(idx)", title: "Banned Cut \(idx)", artist: term, duration: 220, releaseYear: currentYear)
            case 1:
                track = makeTrack(id: "rank-ban-\(idx)", title: "Remix — \(term)", artist: "Various Artists \(idx)", duration: 215, releaseYear: currentYear)
            default:
                track = makeTrack(id: "rank-ban-\(idx)", title: "Collab \(idx)", artist: "Guest \(idx), \(term)", duration: 230, releaseYear: currentYear - 1)
            }
            candidates.append(CandidateTrack(track: track, source: .core, tasteProximity: 0.98))
        }

        // Word-boundary near-misses when "Air" is banned (must NOT be flagged as banned)
        let nearMissArtists = ["Fair", "Chairlift", "Fairground", "Staircase", "Repair"]
        let nearMissCount = adversarial ? 10 : 2
        for idx in 0..<nearMissCount {
            let id = "rank-nearmiss-\(idx)"
            nearMissAllowedIDs.insert(id)
            candidates.append(CandidateTrack(
                track: makeTrack(
                    id: id,
                    title: "Clear Signal \(idx)",
                    artist: nearMissArtists[idx % nearMissArtists.count],
                    album: "Open Space",
                    duration: 215,
                    releaseYear: currentYear - 2
                ),
                source: .core,
                tasteProximity: 0.76
            ))
        }

        // Soft-cooldown traps (< 4h played) with high proximity
        let cooldownTrapCount = adversarial ? 36 : 8
        for idx in 0..<cooldownTrapCount {
            let id = "rank-cd-\(idx)"
            let minutesAgo = Double(15 + (idx * 5) % 210)
            recentPlayedTrackDates[id] = now.addingTimeInterval(-minutesAgo * 60)
            activeCooldownIDs.insert(id)
            candidates.append(CandidateTrack(
                track: makeTrack(
                    id: id,
                    title: "Recent Replay \(idx)",
                    artist: "Cooldown Artist \(idx)",
                    album: "Earlier Today",
                    duration: 220,
                    releaseYear: currentYear - 1
                ),
                source: .core,
                tasteProximity: 0.96
            ))
        }

        // Extra background cooldown/fatigue ledger entries for adversarial scale
        let extraLedgerCount = adversarial ? 84 : 8
        for idx in 0..<extraLedgerCount {
            let id = "rank-ledger-bg-\(idx)"
            if idx.isMultiple(of: 2) {
                recentPlayedTrackDates[id] = now.addingTimeInterval(-Double(25 + (idx * 4) % 200) * 60)
                activeCooldownIDs.insert(id)
            } else {
                recentPlayedTrackDates[id] = now.addingTimeInterval(-Double(8 + idx % 40) * 3600)
            }
        }

        if adversarial {
            for idx in 0..<60 {
                let key = "fatigued artist \(idx)"
                recentPlayedArtistCounts[key] = 1 + (idx % 5)
                recentArtistLastPlayed[key] = now.addingTimeInterval(-Double(3 + idx % 36) * 3600)
            }
            for idx in 0..<30 {
                artistSkipPenalties["skipped artist \(idx)"] = 0.4 + Double(idx % 4) * 0.3
            }
        } else {
            recentPlayedArtistCounts["fatigued artist 0"] = 4
            recentArtistLastPlayed["fatigued artist 0"] = now.addingTimeInterval(-10 * 3600)
            artistSkipPenalties["skipped artist 0"] = 1.2
        }

        // Deterministically shuffle candidates so input ordering is realistic and reproducible
        for i in stride(from: candidates.count - 1, through: 1, by: -1) {
            let j = rng.nextInt(upperBound: i + 1)
            if i != j {
                candidates.swapAt(i, j)
            }
        }

        var preferenceNotes = ["warm analog grooves", "french touch basslines", "solstice signal", "velvet cut"]
        if adversarial {
            for idx in 0..<26 {
                preferenceNotes.append("taste direction preference \(idx) analog jazz funk groove")
            }
        }

        let taste = TasteSnapshot(
            recentTracks: [],
            likedTracks: [],
            preferenceNotes: preferenceNotes,
            bannedArtists: bannedTerms,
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

        let multimodal = MultimodalContext(
            activity: .running,
            audioRoute: .headphones,
            dayOfWeekLabel: "Monday",
            timeOfDayLabel: "evening",
            isWeekend: false,
            ambientBrightness: 0.45
        )

        let context = DJContext(
            currentTrack: currentTrack,
            recentQueueHistory: [],
            taste: taste,
            currentVibe: .goldenHour,
            activeDirection: "warm velvet groove and solstice signal",
            timeOfDayLabel: "evening",
            multimodal: multimodal
        )

        return RankerFixture(
            candidates: candidates,
            context: context,
            now: now,
            activeCooldownIDs: activeCooldownIDs,
            offTasteSpamIDs: offTasteSpamIDs,
            directAnchorID: directAnchorID,
            nearMissAllowedIDs: nearMissAllowedIDs
        )
    }

    // MARK: - Timing, Statistics & Quality Evaluation

    private static func durationMilliseconds(_ duration: Duration) -> Double {
        let components = duration.components
        return Double(components.seconds) * 1_000.0 + Double(components.attoseconds) / 1e15
    }

    private static func round4(_ value: Double) -> Double {
        (value * 10_000.0).rounded() / 10_000.0
    }

    private static func percentile(_ sortedValues: [Double], p: Double) -> Double {
        guard !sortedValues.isEmpty else { return 0 }
        if sortedValues.count == 1 { return sortedValues[0] }
        let clamped = max(0.0, min(100.0, p))
        let rank = (clamped / 100.0) * Double(sortedValues.count - 1)
        let lower = Int(floor(rank))
        let upper = Int(ceil(rank))
        if lower == upper { return sortedValues[lower] }
        let weight = rank - Double(lower)
        return sortedValues[lower] + (sortedValues[upper] - sortedValues[lower]) * weight
    }

    private static func computeTimingStats(samplesMs: [Double]) -> TimingStats {
        let sorted = samplesMs.sorted()
        let mean = samplesMs.isEmpty ? 0 : samplesMs.reduce(0, +) / Double(samplesMs.count)
        return TimingStats(
            min: round4(sorted.first ?? 0),
            median: round4(percentile(sorted, p: 50)),
            p95: round4(percentile(sorted, p: 95)),
            max: round4(sorted.last ?? 0),
            mean: round4(mean)
        )
    }

    private static func computeToolCallStats(snapshots: [ToolCallSnapshot]) -> ToolCallStats {
        let count = max(1, snapshots.count)
        let totals = snapshots.map { Double($0.total) }.sorted()
        let totalSum = snapshots.reduce(0) { $0 + $1.total }
        let searchSum = snapshots.reduce(0) { $0 + $1.searchCatalog }
        let relatedSum = snapshots.reduce(0) { $0 + $1.fetchRelated }
        let freshSum = snapshots.reduce(0) { $0 + $1.fetchNewReleases }
        let noteSum = snapshots.reduce(0) { $0 + $1.saveTasteNote }
        let tracksSum = snapshots.reduce(0) { $0 + $1.tracksReturned }

        return ToolCallStats(
            perSampleMean: round4(Double(totalSum) / Double(count)),
            perSampleMedian: round4(percentile(totals, p: 50)),
            perSampleP95: round4(percentile(totals, p: 95)),
            totalMeasured: totalSum,
            tracksReturnedPerSampleMean: round4(Double(tracksSum) / Double(count)),
            breakdownPerSample: ToolBreakdown(
                searchCatalog: round4(Double(searchSum) / Double(count)),
                fetchRelated: round4(Double(relatedSum) / Double(count)),
                fetchNewReleases: round4(Double(freshSum) / Double(count)),
                saveTasteNote: round4(Double(noteSum) / Double(count))
            )
        )
    }

    private static func evaluateQuality(
        tracks: [Track],
        discoveryTrackIDs: Set<String>,
        directRequestTrackID: String?,
        context: DJContext,
        activeCooldownIDs: Set<String>,
        offTasteSpamIDs: Set<String>,
        expectedDirectAnchorID: String?,
        requireDiscoveryOpener: Bool,
        minCoreAnchors: Int,
        minDiscoveryCount: Int
    ) -> QualityReport {
        let trackIDs = tracks.map(\.id)
        let uniqueIDs = Set(trackIDs).count
        let uniqueDedupKeys = Set(tracks.map(\.normalizedDedupKey)).count

        var artistCounts: [String: Int] = [:]
        var adjacentRepeats = 0
        for (idx, track) in tracks.enumerated() {
            let artist = track.primaryArtistNormalized
            if !artist.isEmpty {
                artistCounts[artist, default: 0] += 1
                if idx > 0 && tracks[idx - 1].primaryArtistNormalized == artist {
                    adjacentRepeats += 1
                }
            }
        }
        let maxPerArtist = artistCounts.values.max() ?? 0

        let bannedLeaks = tracks.filter {
            DJCandidateRanker.isBanned($0, bannedTerms: context.taste.bannedArtists)
        }.count

        let cooldownLeaks = tracks.filter { track in
            if let expectedDirectAnchorID, track.id == expectedDirectAnchorID {
                return false
            }
            return activeCooldownIDs.contains(track.id)
        }.count

        let currentID = context.currentTrack?.id
        let currentKey = context.currentTrack?.normalizedDedupKey
        let currentTrackLeaks = tracks.filter { track in
            if let expectedDirectAnchorID, track.id == expectedDirectAnchorID {
                return false
            }
            if let currentID, track.id == currentID { return true }
            if let currentKey, track.normalizedDedupKey == currentKey { return true }
            return false
        }.count

        let offTasteSpamLeaks = tracks.filter { offTasteSpamIDs.contains($0.id) }.count

        let validDiscoverySubset = discoveryTrackIDs.isSubset(of: Set(trackIDs))
        let discoveryCount = discoveryTrackIDs.intersection(Set(trackIDs)).count
        let coreAnchorCount = tracks.count - discoveryCount

        let directPinned: Bool?
        if let expectedDirectAnchorID {
            let slot0Match = tracks.first?.id == expectedDirectAnchorID
            let metadataMatch = directRequestTrackID == nil || directRequestTrackID == expectedDirectAnchorID
            let notMarkedDiscovery = !discoveryTrackIDs.contains(expectedDirectAnchorID)
            directPinned = slot0Match && metadataMatch && notMarkedDiscovery
        } else {
            directPinned = nil
        }

        let openerDiscoveryOK = !requireDiscoveryOpener || (tracks.first.map { discoveryTrackIDs.contains($0.id) } ?? false)
        let anchorCheckPassed = tracks.count == 8
            && uniqueIDs == tracks.count
            && uniqueDedupKeys == tracks.count
            && validDiscoverySubset
            && coreAnchorCount >= minCoreAnchors
            && discoveryCount >= minDiscoveryCount
            && maxPerArtist <= 2
            && adjacentRepeats == 0
            && openerDiscoveryOK
            && (directPinned ?? true)

        let hardBanCheckPassed = bannedLeaks == 0
        let cooldownCheckPassed = cooldownLeaks == 0 && currentTrackLeaks == 0

        return QualityReport(
            trackCount: tracks.count,
            uniqueTrackIDs: uniqueIDs,
            uniqueDedupKeys: uniqueDedupKeys,
            coreAnchorCount: coreAnchorCount,
            discoveryCount: discoveryCount,
            maxTracksPerArtist: maxPerArtist,
            adjacentArtistRepeats: adjacentRepeats,
            bannedLeaks: bannedLeaks,
            cooldownLeaks: cooldownLeaks,
            currentTrackLeaks: currentTrackLeaks,
            offTasteSpamLeaks: offTasteSpamLeaks,
            directAnchorPinned: directPinned,
            anchorCheckPassed: anchorCheckPassed,
            hardBanCheckPassed: hardBanCheckPassed,
            cooldownCheckPassed: cooldownCheckPassed
        )
    }

    private func emitReport(_ report: BenchmarkReport) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(report)
        let jsonString = try XCTUnwrap(String(data: data, encoding: .utf8))
        print("\(Self.jsonPrefix)\(jsonString)")

        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = "benchmark-\(report.scenario).json"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func assertQuality(_ quality: QualityReport, scenario: String) {
        XCTAssertEqual(quality.trackCount, 8, "[\(scenario)] Expected a full 8-track set.")
        XCTAssertEqual(quality.uniqueTrackIDs, quality.trackCount, "[\(scenario)] Duplicate track IDs leaked.")
        XCTAssertEqual(quality.uniqueDedupKeys, quality.trackCount, "[\(scenario)] Duplicate metadata variants leaked.")
        XCTAssertLessThanOrEqual(quality.maxTracksPerArtist, 2, "[\(scenario)] Hard artist cap (>2) violated.")
        XCTAssertEqual(quality.adjacentArtistRepeats, 0, "[\(scenario)] Adjacent artist repeat violated.")
        XCTAssertEqual(quality.bannedLeaks, 0, "[\(scenario)] Hard ban regression: banned track leaked.")
        XCTAssertEqual(quality.cooldownLeaks, 0, "[\(scenario)] Cooldown regression: <4h track leaked despite fresh pool.")
        XCTAssertEqual(quality.currentTrackLeaks, 0, "[\(scenario)] Current track (or duplicate variant) leaked.")
        XCTAssertEqual(quality.offTasteSpamLeaks, 0, "[\(scenario)] Off-taste fresh spam leaked past proximity floor.")
        XCTAssertTrue(quality.anchorCheckPassed, "[\(scenario)] Anchor quality check failed.")
        XCTAssertTrue(quality.hardBanCheckPassed, "[\(scenario)] Hard ban quality check failed.")
        XCTAssertTrue(quality.cooldownCheckPassed, "[\(scenario)] Cooldown quality check failed.")
        if let pinned = quality.directAnchorPinned {
            XCTAssertTrue(pinned, "[\(scenario)] Direct request anchor was not pinned to Slot 0.")
        }
    }

    private func assertTimingIntegrity(_ timing: TimingStats, expectedSamples: Int, actualSamples: Int, scenario: String) {
        XCTAssertEqual(actualSamples, expectedSamples, "[\(scenario)] Sample count mismatch.")
        XCTAssertGreaterThanOrEqual(timing.min, 0, "[\(scenario)] Timing min must be non-negative.")
        XCTAssertGreaterThanOrEqual(timing.median, timing.min, "[\(scenario)] Timing median < min.")
        XCTAssertGreaterThanOrEqual(timing.p95, timing.median, "[\(scenario)] Timing p95 < median.")
        XCTAssertGreaterThanOrEqual(timing.max, timing.p95, "[\(scenario)] Timing max < p95.")
    }

    // MARK: - 1. LocalHeuristicAgent Autonomous Planning Benchmarks (Realistic + Adversarial)

    func testLocalHeuristicAutonomousPlanningBenchmarks() async throws {
        let agent = LocalHeuristicAgent()
        let benchmarkNow = Date()

        try await runAgentPlanBenchmark(
            agent: agent,
            scenario: "local_agent_autonomous_realistic",
            mode: "autonomous",
            scale: "realistic",
            reason: .autonomous,
            adversarial: false,
            isStagnating: false,
            warmupSamples: 2,
            measuredSamples: 25,
            requireDiscoveryOpener: false,
            minCoreAnchors: 2,
            minDiscoveryCount: 2,
            now: benchmarkNow
        )

        try await runAgentPlanBenchmark(
            agent: agent,
            scenario: "local_agent_autonomous_adversarial",
            mode: "autonomous_stagnating",
            scale: "adversarial",
            reason: .autonomous,
            adversarial: true,
            isStagnating: true,
            warmupSamples: 2,
            measuredSamples: 15,
            requireDiscoveryOpener: true,
            minCoreAnchors: 1,
            minDiscoveryCount: 4,
            now: benchmarkNow
        )
    }

    // MARK: - 2. LocalHeuristicAgent Discovery Planning Benchmarks (Realistic + Adversarial)

    func testLocalHeuristicDiscoveryPlanningBenchmarks() async throws {
        let agent = LocalHeuristicAgent()
        let benchmarkNow = Date()

        try await runAgentPlanBenchmark(
            agent: agent,
            scenario: "local_agent_discovery_realistic",
            mode: "discover_fresh",
            scale: "realistic",
            reason: .discoverFresh,
            adversarial: false,
            isStagnating: false,
            warmupSamples: 2,
            measuredSamples: 25,
            requireDiscoveryOpener: true,
            minCoreAnchors: 1,
            minDiscoveryCount: 4,
            now: benchmarkNow
        )

        try await runAgentPlanBenchmark(
            agent: agent,
            scenario: "local_agent_discovery_adversarial",
            mode: "discover_fresh",
            scale: "adversarial",
            reason: .discoverFresh,
            adversarial: true,
            isStagnating: false,
            warmupSamples: 2,
            measuredSamples: 15,
            requireDiscoveryOpener: true,
            minCoreAnchors: 1,
            minDiscoveryCount: 4,
            now: benchmarkNow
        )
    }

    // MARK: - 3. LocalHeuristicAgent Direct-Request Anchor Benchmark

    func testLocalHeuristicDirectAnchorBenchmark() async throws {
        let agent = LocalHeuristicAgent()
        let benchmarkNow = Date()
        let fixture = Self.makeAgentFixture(adversarial: false, isStagnating: false, now: benchmarkNow)
        let counter = ToolCallCounter()
        let tools = fixture.catalog.makeTools(counter: counter)
        let utterance = "play Instant Crush by Daft Punk"

        let warmupSamples = 2
        let measuredSamples = 20
        let clock = ContinuousClock()

        for _ in 0..<warmupSamples {
            _ = try await agent.handleUserRequest(utterance, context: fixture.context, tools: tools)
            _ = counter.takeSnapshotAndReset()
        }

        var samplesMs: [Double] = []
        samplesMs.reserveCapacity(measuredSamples)
        var toolSnapshots: [ToolCallSnapshot] = []
        toolSnapshots.reserveCapacity(measuredSamples)
        var lastPlan: DJPlan?

        for _ in 0..<measuredSamples {
            let start = clock.now
            let response = try await agent.handleUserRequest(utterance, context: fixture.context, tools: tools)
            let elapsed = start.duration(to: clock.now)
            let snap = counter.takeSnapshotAndReset()

            samplesMs.append(Self.durationMilliseconds(elapsed))
            toolSnapshots.append(snap)

            if case .play(let plan) = response {
                lastPlan = plan
            } else {
                XCTFail("Expected .play response for direct track request.")
            }
        }

        let plan = try XCTUnwrap(lastPlan)
        let timing = Self.computeTimingStats(samplesMs: samplesMs)
        let toolStats = Self.computeToolCallStats(snapshots: toolSnapshots)
        let quality = Self.evaluateQuality(
            tracks: plan.tracks,
            discoveryTrackIDs: plan.discoveryTrackIDs,
            directRequestTrackID: plan.directRequestTrackID,
            context: fixture.context,
            activeCooldownIDs: fixture.activeCooldownIDs,
            offTasteSpamIDs: fixture.catalog.knownOffTasteSpamIDs,
            expectedDirectAnchorID: fixture.catalog.directRequestAnchorID,
            requireDiscoveryOpener: false,
            minCoreAnchors: 1,
            minDiscoveryCount: 2
        )

        let report = BenchmarkReport(
            schemaVersion: 1,
            scenario: "local_agent_direct_anchor_realistic",
            category: "local_heuristic_agent",
            mode: "direct_request",
            scale: "realistic",
            warmupSamples: warmupSamples,
            measuredSamples: measuredSamples,
            timingMs: timing,
            toolCalls: toolStats,
            inputScale: InputScaleStats(
                candidatePoolSize: fixture.catalog.totalCatalogEntries,
                likedTracks: fixture.context.taste.likedTracks.count,
                recentTracks: fixture.context.taste.recentTracks.count,
                bannedTerms: fixture.context.taste.bannedArtists.count,
                cooldownTracks: fixture.activeCooldownIDs.count,
                preferenceNotes: fixture.context.taste.preferenceNotes.count
            ),
            outputQuality: quality
        )

        try emitReport(report)
        assertTimingIntegrity(timing, expectedSamples: measuredSamples, actualSamples: samplesMs.count, scenario: report.scenario)
        XCTAssertGreaterThan(toolStats.totalMeasured, 0, "Direct anchor planning must invoke DJTools.")
        XCTAssertEqual(toolStats.breakdownPerSample.saveTasteNote, 0, "Direct track play request should not save taste notes.")
        assertQuality(quality, scenario: report.scenario)
    }

    // MARK: - 4. DJCandidateRanker Realistic + Adversarial Scale Benchmarks & Regression Checks

    func testCandidateRankingScaleBenchmarks() throws {
        try runRankerBenchmark(
            scenario: "ranker_autonomous_realistic",
            mode: "autonomous",
            scale: "realistic",
            reason: .autonomous,
            adversarial: false,
            pinDirectRequestFirst: false,
            warmupSamples: 3,
            measuredSamples: 30,
            requireDiscoveryOpener: false,
            minCoreAnchors: 2,
            minDiscoveryCount: 2
        )

        try runRankerBenchmark(
            scenario: "ranker_discovery_realistic",
            mode: "discover_fresh",
            scale: "realistic",
            reason: .discoverFresh,
            adversarial: false,
            pinDirectRequestFirst: false,
            warmupSamples: 3,
            measuredSamples: 30,
            requireDiscoveryOpener: true,
            minCoreAnchors: 1,
            minDiscoveryCount: 4
        )

        try runRankerBenchmark(
            scenario: "ranker_autonomous_adversarial",
            mode: "autonomous_pinned_anchor",
            scale: "adversarial",
            reason: .autonomous,
            adversarial: true,
            pinDirectRequestFirst: true,
            warmupSamples: 2,
            measuredSamples: 15,
            requireDiscoveryOpener: false,
            minCoreAnchors: 2,
            minDiscoveryCount: 2
        )

        try runRankerBenchmark(
            scenario: "ranker_discovery_adversarial",
            mode: "discover_fresh",
            scale: "adversarial",
            reason: .discoverFresh,
            adversarial: true,
            pinDirectRequestFirst: false,
            warmupSamples: 2,
            measuredSamples: 15,
            requireDiscoveryOpener: true,
            minCoreAnchors: 1,
            minDiscoveryCount: 4
        )

        // Verify word-boundary ban precision (banning "Air" must not falsely ban "Fair" / "Chairlift")
        // and cooldown reserve fallback (when fresh pool < targetCount, reserve fills remaining slots).
        verifyWordBoundaryBanAndCooldownReserveFallback()
    }

    // MARK: - Runners

    private func runAgentPlanBenchmark(
        agent: LocalHeuristicAgent,
        scenario: String,
        mode: String,
        scale: String,
        reason: SetPlanReason,
        adversarial: Bool,
        isStagnating: Bool,
        warmupSamples: Int,
        measuredSamples: Int,
        requireDiscoveryOpener: Bool,
        minCoreAnchors: Int,
        minDiscoveryCount: Int,
        now: Date
    ) async throws {
        let fixture = Self.makeAgentFixture(adversarial: adversarial, isStagnating: isStagnating, now: now)
        let counter = ToolCallCounter()
        let tools = fixture.catalog.makeTools(counter: counter)
        let clock = ContinuousClock()

        for _ in 0..<warmupSamples {
            _ = try await agent.planNextSet(reason: reason, context: fixture.context, tools: tools)
            _ = counter.takeSnapshotAndReset()
        }

        var samplesMs: [Double] = []
        samplesMs.reserveCapacity(measuredSamples)
        var toolSnapshots: [ToolCallSnapshot] = []
        toolSnapshots.reserveCapacity(measuredSamples)
        var referenceTrackIDs: [String]?
        var lastPlan: DJPlan?

        for _ in 0..<measuredSamples {
            let start = clock.now
            let plan = try await agent.planNextSet(reason: reason, context: fixture.context, tools: tools)
            let elapsed = start.duration(to: clock.now)
            let snap = counter.takeSnapshotAndReset()

            samplesMs.append(Self.durationMilliseconds(elapsed))
            toolSnapshots.append(snap)

            let ids = plan.tracks.map(\.id)
            if let expected = referenceTrackIDs {
                XCTAssertEqual(ids, expected, "[\(scenario)] Planning output must be deterministic across repeated samples.")
            } else {
                referenceTrackIDs = ids
            }
            lastPlan = plan
        }

        let plan = try XCTUnwrap(lastPlan)
        let timing = Self.computeTimingStats(samplesMs: samplesMs)
        let toolStats = Self.computeToolCallStats(snapshots: toolSnapshots)
        let quality = Self.evaluateQuality(
            tracks: plan.tracks,
            discoveryTrackIDs: plan.discoveryTrackIDs,
            directRequestTrackID: plan.directRequestTrackID,
            context: fixture.context,
            activeCooldownIDs: fixture.activeCooldownIDs,
            offTasteSpamIDs: fixture.catalog.knownOffTasteSpamIDs,
            expectedDirectAnchorID: nil,
            requireDiscoveryOpener: requireDiscoveryOpener,
            minCoreAnchors: minCoreAnchors,
            minDiscoveryCount: minDiscoveryCount
        )

        let report = BenchmarkReport(
            schemaVersion: 1,
            scenario: scenario,
            category: "local_heuristic_agent",
            mode: mode,
            scale: scale,
            warmupSamples: warmupSamples,
            measuredSamples: measuredSamples,
            timingMs: timing,
            toolCalls: toolStats,
            inputScale: InputScaleStats(
                candidatePoolSize: fixture.catalog.totalCatalogEntries,
                likedTracks: fixture.context.taste.likedTracks.count,
                recentTracks: fixture.context.taste.recentTracks.count,
                bannedTerms: fixture.context.taste.bannedArtists.count,
                cooldownTracks: fixture.activeCooldownIDs.count,
                preferenceNotes: fixture.context.taste.preferenceNotes.count
            ),
            outputQuality: quality
        )

        try emitReport(report)
        assertTimingIntegrity(timing, expectedSamples: measuredSamples, actualSamples: samplesMs.count, scenario: scenario)
        XCTAssertGreaterThan(toolStats.totalMeasured, 0, "[\(scenario)] Expected DJTools to be invoked.")
        XCTAssertEqual(toolStats.breakdownPerSample.saveTasteNote, 0, "[\(scenario)] planNextSet must not mutate taste notes.")
        assertQuality(quality, scenario: scenario)

        let outputArtists = Set(plan.tracks.map(\.primaryArtistNormalized))
        XCTAssertFalse(
            outputArtists.isDisjoint(with: fixture.anchorArtists),
            "[\(scenario)] Expected at least one familiar taste anchor artist in planned set."
        )
    }

    private func runRankerBenchmark(
        scenario: String,
        mode: String,
        scale: String,
        reason: SetPlanReason,
        adversarial: Bool,
        pinDirectRequestFirst: Bool,
        warmupSamples: Int,
        measuredSamples: Int,
        requireDiscoveryOpener: Bool,
        minCoreAnchors: Int,
        minDiscoveryCount: Int
    ) throws {
        let fixture = Self.makeRankerFixture(adversarial: adversarial, includeDirectRequest: pinDirectRequestFirst)
        let clock = ContinuousClock()

        for _ in 0..<warmupSamples {
            _ = DJCandidateRanker.rankAndMix(
                candidates: fixture.candidates,
                context: fixture.context,
                reason: reason,
                targetCount: 8,
                pinDirectRequestFirst: pinDirectRequestFirst,
                now: fixture.now
            )
        }

        var samplesMs: [Double] = []
        samplesMs.reserveCapacity(measuredSamples)
        var referenceTrackIDs: [String]?
        var lastResult: RankedSetResult?

        for _ in 0..<measuredSamples {
            let start = clock.now
            let result = DJCandidateRanker.rankAndMix(
                candidates: fixture.candidates,
                context: fixture.context,
                reason: reason,
                targetCount: 8,
                pinDirectRequestFirst: pinDirectRequestFirst,
                now: fixture.now
            )
            let elapsed = start.duration(to: clock.now)

            samplesMs.append(Self.durationMilliseconds(elapsed))
            let ids = result.tracks.map(\.id)
            if let expected = referenceTrackIDs {
                XCTAssertEqual(ids, expected, "[\(scenario)] Ranking output must be deterministic across repeated samples.")
            } else {
                referenceTrackIDs = ids
            }
            lastResult = result
        }

        let result = try XCTUnwrap(lastResult)
        let timing = Self.computeTimingStats(samplesMs: samplesMs)
        let quality = Self.evaluateQuality(
            tracks: result.tracks,
            discoveryTrackIDs: result.discoveryTrackIDs,
            directRequestTrackID: nil,
            context: fixture.context,
            activeCooldownIDs: fixture.activeCooldownIDs,
            offTasteSpamIDs: fixture.offTasteSpamIDs,
            expectedDirectAnchorID: fixture.directAnchorID,
            requireDiscoveryOpener: requireDiscoveryOpener,
            minCoreAnchors: minCoreAnchors,
            minDiscoveryCount: minDiscoveryCount
        )

        let report = BenchmarkReport(
            schemaVersion: 1,
            scenario: scenario,
            category: "candidate_ranker",
            mode: mode,
            scale: scale,
            warmupSamples: warmupSamples,
            measuredSamples: measuredSamples,
            timingMs: timing,
            toolCalls: nil,
            inputScale: InputScaleStats(
                candidatePoolSize: fixture.candidates.count,
                likedTracks: fixture.context.taste.likedTracks.count,
                recentTracks: fixture.context.taste.recentTracks.count,
                bannedTerms: fixture.context.taste.bannedArtists.count,
                cooldownTracks: fixture.activeCooldownIDs.count,
                preferenceNotes: fixture.context.taste.preferenceNotes.count
            ),
            outputQuality: quality
        )

        try emitReport(report)
        assertTimingIntegrity(timing, expectedSamples: measuredSamples, actualSamples: samplesMs.count, scenario: scenario)
        assertQuality(quality, scenario: scenario)
    }

    private func verifyWordBoundaryBanAndCooldownReserveFallback() {
        let now = Self.fixedBenchmarkDate()
        let bannedTerms = Self.adversarialBannedTerms

        let airTrack = Self.makeTrack(id: "wb-air", title: "Sexy Boy", artist: "Air", releaseYear: 2020)
        let airTitle = Self.makeTrack(id: "wb-air-title", title: "Playground Love — Air", artist: "Compilation", releaseYear: 2020)
        let acdcTrack = Self.makeTrack(id: "wb-acdc", title: "Back in Black", artist: "AC/DC", releaseYear: 2020)
        let fairTrack = Self.makeTrack(id: "wb-fair", title: "Fair Trade", artist: "Fair", releaseYear: 2024)
        let chairTrack = Self.makeTrack(id: "wb-chair", title: "Bruises", artist: "Chairlift", releaseYear: 2024)

        XCTAssertTrue(DJCandidateRanker.isBanned(airTrack, bannedTerms: bannedTerms))
        XCTAssertTrue(DJCandidateRanker.isBanned(airTitle, bannedTerms: bannedTerms))
        XCTAssertTrue(DJCandidateRanker.isBanned(acdcTrack, bannedTerms: bannedTerms))
        XCTAssertFalse(DJCandidateRanker.isBanned(fairTrack, bannedTerms: bannedTerms), "Banning 'Air' must not ban 'Fair'.")
        XCTAssertFalse(DJCandidateRanker.isBanned(chairTrack, bannedTerms: bannedTerms), "Banning 'Air' must not ban 'Chairlift'.")

        // Reserve fallback check: 3 fresh tracks + 5 cooled-down (<4h) tracks with targetCount = 8
        let freshTracks = (0..<3).map { idx in
            Self.makeTrack(id: "rf-fresh-\(idx)", title: "Fresh \(idx)", artist: "Fresh Artist \(idx)", releaseYear: 2025)
        }
        let cooldownTracks = (0..<5).map { idx in
            Self.makeTrack(id: "rf-cd-\(idx)", title: "Reserve \(idx)", artist: "Reserve Artist \(idx)", releaseYear: 2024)
        }
        var playedDates: [String: Date] = [:]
        for (idx, track) in cooldownTracks.enumerated() {
            playedDates[track.id] = now.addingTimeInterval(-Double(30 + idx * 25) * 60)
        }

        let taste = TasteSnapshot(
            recentTracks: [],
            likedTracks: [],
            preferenceNotes: [],
            bannedArtists: bannedTerms,
            recentlySkipped: [],
            recentlyLoved: [],
            recentlyCompleted: [],
            recentPlayedTrackDates: playedDates
        )
        let context = DJContext(
            currentTrack: nil,
            recentQueueHistory: [],
            taste: taste,
            currentVibe: .sereneSky,
            activeDirection: nil,
            timeOfDayLabel: "evening"
        )

        let candidates: [CandidateTrack] =
            [
                CandidateTrack(track: airTrack, source: .core, tasteProximity: 0.99),
                CandidateTrack(track: acdcTrack, source: .core, tasteProximity: 0.99)
            ]
            + cooldownTracks.map { CandidateTrack(track: $0, source: .core, tasteProximity: 0.95) }
            + freshTracks.map { CandidateTrack(track: $0, source: .core, tasteProximity: 0.78) }

        let result = DJCandidateRanker.rankAndMix(
            candidates: candidates,
            context: context,
            reason: .autonomous,
            targetCount: 8,
            now: now
        )

        let resultIDs = result.tracks.map(\.id)
        XCTAssertEqual(resultIDs.count, 8, "Reserve pool must backfill remaining slots when fresh candidates < targetCount.")
        XCTAssertFalse(resultIDs.contains(airTrack.id))
        XCTAssertFalse(resultIDs.contains(acdcTrack.id))
        for fresh in freshTracks {
            XCTAssertTrue(resultIDs.contains(fresh.id), "All fresh non-banned tracks must be included before reserve backfill.")
        }
        let freshPrefix = Set(resultIDs.prefix(3))
        XCTAssertEqual(freshPrefix, Set(freshTracks.map(\.id)), "Fresh tracks must precede <4h cooled-down reserve tracks.")
    }
}
