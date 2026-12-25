import Foundation
import XCTest
@testable import Mai

// MARK: - Realistic Deterministic In-Memory Catalog Fixture

/// Offline deterministic catalog simulating real YouTube Music / Spotify search quirks:
/// - Literal mood phrases (e.g. "instrumental electronic music for deep focus") surface long 1h-3h mix videos first.
/// - Artist queries include both studio tracks and occasional 1-hour live sets.
/// - Direct song queries include slowed+reverb / acoustic cover noise ahead of the studio original.
/// - Awkward "<artist> new release <year>" queries have poor recall, while clean artist/year queries and `/explore/new` succeed.
/// - Multi-hop related graph connects adjacent scenes for genuine out-of-network discovery.
private actor DeterministicCatalogFixture {
    struct Entry: Sendable {
        let track: Track
        let scene: String
        let tags: [String]
        let isLongFormOrSpam: Bool
        let isCoverOrUnofficial: Bool
        let noisySearchBoost: Double
    }

    struct SavedNote: Equatable, Sendable {
        let note: String
        let isBan: Bool
    }

    struct Telemetry: Sendable {
        let searchQueries: [String]
        let relatedSeedIDs: [String]
        let newReleasesCallCount: Int
        let savedNotes: [SavedNote]

        var totalToolCalls: Int {
            searchQueries.count + relatedSeedIDs.count + newReleasesCallCount
        }
    }

    private let entries: [Entry]
    private let entriesByID: [String: Entry]
    private let sceneNeighbors: [String: [String]]
    private let newReleasePool: [Track]

    private let searchDelayMs: Int
    private let relatedDelayMs: Int
    private let newReleasesDelayMs: Int

    private var recordedSearchQueries: [String] = []
    private var recordedRelatedSeeds: [String] = []
    private var recordedNewReleasesCalls: Int = 0
    private var recordedNotes: [SavedNote] = []

    init(
        entries: [Entry]? = nil,
        searchDelayMs: Int = 0,
        relatedDelayMs: Int = 0,
        newReleasesDelayMs: Int = 0
    ) {
        let built = entries ?? Self.defaultCatalogEntries()
        self.entries = built
        self.entriesByID = Dictionary(uniqueKeysWithValues: built.map { ($0.track.id, $0) })
        self.sceneNeighbors = [
            "focus": ["focus", "electronic", "twilight", "ambient"],
            "mellow": ["mellow", "jazz", "indie", "soul"],
            "energy": ["energy", "electronic", "mellow"],
            "twilight": ["twilight", "ambient", "focus", "jazz"],
            "ambient": ["ambient", "focus", "twilight", "indie"],
            "jazz": ["jazz", "mellow", "twilight"],
            "indie": ["indie", "mellow", "ambient", "energy"],
            "electronic": ["electronic", "focus", "energy", "twilight"],
            "soul": ["soul", "mellow", "jazz"],
            "trap": ["trap", "indie", "energy"]
        ]
        self.newReleasePool = Self.defaultNewReleases(from: built)
        self.searchDelayMs = searchDelayMs
        self.relatedDelayMs = relatedDelayMs
        self.newReleasesDelayMs = newReleasesDelayMs
    }

    func resetTelemetry() {
        recordedSearchQueries.removeAll()
        recordedRelatedSeeds.removeAll()
        recordedNewReleasesCalls = 0
        recordedNotes.removeAll()
    }

    func telemetry() -> Telemetry {
        Telemetry(
            searchQueries: recordedSearchQueries,
            relatedSeedIDs: recordedRelatedSeeds,
            newReleasesCallCount: recordedNewReleasesCalls,
            savedNotes: recordedNotes
        )
    }

    func track(id: String) -> Track? {
        entriesByID[id]?.track
    }

    func makeTools() -> DJTools {
        DJTools(
            searchCatalog: { [self] query, limit in
                await self.search(query: query, limit: limit)
            },
            fetchRelated: { [self] track, limit in
                await self.fetchRelated(to: track, limit: limit)
            },
            fetchNewReleases: { [self] limit in
                await self.fetchNewReleases(limit: limit)
            },
            saveTasteNote: { [self] note, isBan in
                await self.recordNote(note, isBan: isBan)
            }
        )
    }

    func search(query: String, limit: Int) async -> [Track] {
        recordedSearchQueries.append(query)
        if searchDelayMs > 0 {
            try? await Task.sleep(for: .milliseconds(searchDelayMs))
        }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, limit > 0 else { return [] }

        let lowerQuery = trimmed.lowercased()
        let queryTokens = Self.tokenize(lowerQuery)
        guard !queryTokens.isEmpty else { return [] }

        let hasLiteralNewReleasePhrase = lowerQuery.contains("new release")
        let requestedYear = queryTokens.compactMap(Int.init).first(where: { (1990...2030).contains($0) })

        var scored: [(entry: Entry, score: Double, index: Int)] = []
        for (idx, entry) in entries.enumerated() {
            let track = entry.track
            let lowerTitle = track.title.lowercased()
            let lowerArtist = track.artist.lowercased()
            let primaryArtist = track.primaryArtistNormalized
            let haystackTokens = Self.tokenize("\(lowerTitle) \(lowerArtist) \(entry.tags.joined(separator: " "))")

            var score = 0.0

            // Exact artist query (e.g. "Tycho", "Khruangbin", "Parcels")
            if primaryArtist == lowerQuery || lowerArtist == lowerQuery {
                score += 12.0
            } else if !lowerQuery.isEmpty && (lowerArtist.contains(lowerQuery) || lowerTitle == lowerQuery) {
                score += 9.0
            } else if !lowerQuery.isEmpty && lowerTitle.contains(lowerQuery) {
                score += 7.5
            }

            // Token overlap across title, artist, and tags (mirrors YouTube Music lexical search)
            let matchedTokens = queryTokens.filter { token in
                if let yr = Int(token), (1990...2030).contains(yr) {
                    return track.releaseYear == yr || haystackTokens.contains(token)
                }
                return haystackTokens.contains(token)
            }

            if !matchedTokens.isEmpty {
                let coverage = Double(matchedTokens.count) / Double(queryTokens.count)
                score += coverage * 8.0

                // Require strong token alignment for multi-word queries so "Artist new release 2026"
                // realistically struggles just like real catalog search.
                if hasLiteralNewReleasePhrase && !entry.isLongFormOrSpam && matchedTokens.count < queryTokens.count - 1 {
                    score *= 0.25
                }
            }

            if let requestedYear, let releaseYear = track.releaseYear {
                if releaseYear >= requestedYear - 1 {
                    score += 2.5
                } else {
                    score -= 1.5
                }
            }

            // Realistic search poison: literal mood sentences strongly boost long-form focus/mix videos,
            // and noisy slowed/cover uploads outrank originals on raw combined title+artist queries.
            if score > 0 && entry.noisySearchBoost > 0 {
                if entry.isLongFormOrSpam && queryTokens.count >= 2 && matchedTokens.count >= 2 {
                    score += entry.noisySearchBoost
                } else if entry.isCoverOrUnofficial && matchedTokens.count >= 2 {
                    score += entry.noisySearchBoost
                } else if entry.isLongFormOrSpam && primaryArtist == lowerQuery {
                    // Occasional 1-hour live set showing up near the top of an artist search
                    score += entry.noisySearchBoost
                }
            }

            if score >= 3.5 {
                scored.append((entry, score, idx))
            }
        }

        scored.sort { lhs, rhs in
            if abs(lhs.score - rhs.score) > 1e-9 { return lhs.score > rhs.score }
            return lhs.index < rhs.index
        }
        return Array(scored.prefix(limit).map(\.entry.track))
    }

    func fetchRelated(to seed: Track, limit: Int) async -> [Track] {
        recordedRelatedSeeds.append(seed.id)
        if relatedDelayMs > 0 {
            try? await Task.sleep(for: .milliseconds(relatedDelayMs))
        }
        guard limit > 0 else { return [] }

        guard let seedEntry = entriesByID[seed.id] else {
            return []
        }

        // Long-form focus/mix videos recommend OTHER long-form focus/mix videos (real YouTube Music behavior!)
        if seedEntry.isLongFormOrSpam {
            let relatedLong = entries
                .filter { $0.track.id != seed.id && $0.isLongFormOrSpam && $0.scene == seedEntry.scene }
                .map(\.track)
            if !relatedLong.isEmpty {
                return Array(relatedLong.prefix(limit))
            }
        }

        let neighbors = sceneNeighbors[seedEntry.scene] ?? [seedEntry.scene]
        let seedArtist = seed.primaryArtistNormalized

        // 1-2 same-artist studio tracks + 4-5 cross-artist scene peers for genuine 2-hop discovery
        let sameArtist = entries.filter {
            $0.track.id != seed.id
                && !$0.isLongFormOrSpam
                && !$0.isCoverOrUnofficial
                && $0.track.primaryArtistNormalized == seedArtist
        }.prefix(2).map(\.track)

        let peerArtists = entries.filter {
            $0.track.id != seed.id
                && !$0.isLongFormOrSpam
                && !$0.isCoverOrUnofficial
                && $0.track.primaryArtistNormalized != seedArtist
                && neighbors.contains($0.scene)
        }.sorted { lhs, rhs in
            let lPrimary = lhs.scene == seedEntry.scene ? 0 : 1
            let rPrimary = rhs.scene == seedEntry.scene ? 0 : 1
            if lPrimary != rPrimary { return lPrimary < rPrimary }
            return lhs.track.id < rhs.track.id
        }

        var result: [Track] = Array(sameArtist)
        var usedArtists = Set<String>([seedArtist])
        for entry in peerArtists {
            if result.count >= limit { break }
            if usedArtists.insert(entry.track.primaryArtistNormalized).inserted {
                result.append(entry.track)
            }
        }
        return Array(result.prefix(limit))
    }

    func fetchNewReleases(limit: Int) async -> [Track] {
        recordedNewReleasesCalls += 1
        if newReleasesDelayMs > 0 {
            try? await Task.sleep(for: .milliseconds(newReleasesDelayMs))
        }
        return Array(newReleasePool.prefix(max(0, limit)))
    }

    func recordNote(_ note: String, isBan: Bool) {
        recordedNotes.append(SavedNote(note: note, isBan: isBan))
    }

    // MARK: - Catalog Construction

    private static func tokenize(_ text: String) -> [String] {
        text.lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .filter { $0.count >= 2 }
    }

    private static func makeTrack(
        id: String,
        title: String,
        artist: String,
        album: String? = "Album",
        duration: Double = 235,
        year: Int? = 2021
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
            releaseYear: year
        )
    }

    private static func studio(
        _ id: String,
        _ title: String,
        _ artist: String,
        scene: String,
        duration: Double = 235,
        year: Int = 2021,
        tags: [String] = []
    ) -> Entry {
        Entry(
            track: makeTrack(id: id, title: title, artist: artist, duration: duration, year: year),
            scene: scene,
            tags: tags,
            isLongFormOrSpam: false,
            isCoverOrUnofficial: false,
            noisySearchBoost: 0
        )
    }

    private static func defaultNewReleases(from entries: [Entry]) -> [Track] {
        var drops: [Track] = [
            // Off-taste global chart/soundtrack drops (must be blocked by taste-proximity floor)
            makeTrack(
                id: "nr-offtaste-zimmer",
                title: "Blockbuster Main Theme (Original Motion Picture Soundtrack)",
                artist: "Hans Zimmer",
                duration: 260,
                year: 2026
            ),
            makeTrack(
                id: "nr-offtaste-viral",
                title: "Viral Dance Challenge",
                artist: "Chart Meme Collective",
                duration: 175,
                year: 2026
            )
        ]
        // On-taste 2025/2026 drops across all scenes
        let recentStudio = entries
            .filter { !$0.isLongFormOrSpam && !$0.isCoverOrUnofficial && ($0.track.releaseYear ?? 0) >= 2025 }
            .map(\.track)
        drops.append(contentsOf: recentStudio)
        return drops
    }

    private static func defaultCatalogEntries() -> [Entry] {
        [
            // MARK: Poison Long-Form Focus / Mood Videos (surface #1 on literal mood queries!)
            Entry(
                track: makeTrack(
                    id: "spam-focus-2hr",
                    title: "Deep Focus — Instrumental Electronic Music for Deep Focus & Studying (2 Hours)",
                    artist: "Focus Music Channel",
                    duration: 7200,
                    year: 2024
                ),
                scene: "focus",
                tags: ["instrumental", "electronic", "music", "deep", "focus", "study", "work", "coding"],
                isLongFormOrSpam: true,
                isCoverOrUnofficial: false,
                noisySearchBoost: 8.0
            ),
            Entry(
                track: makeTrack(
                    id: "spam-focus-90m",
                    title: "Instrumental Electronic Music for Deep Focus [Full Mix]",
                    artist: "Study Music Lab",
                    duration: 5400,
                    year: 2025
                ),
                scene: "focus",
                tags: ["instrumental", "electronic", "music", "deep", "focus", "ambient"],
                isLongFormOrSpam: true,
                isCoverOrUnofficial: false,
                noisySearchBoost: 7.5
            ),
            Entry(
                track: makeTrack(
                    id: "spam-focus-432hz",
                    title: "Ambient Study Music for Deep Focus 432Hz Binaural Beats (3 Hours)",
                    artist: "Ambient Worlds",
                    duration: 10800,
                    year: 2024
                ),
                scene: "focus",
                tags: ["ambient", "study", "music", "deep", "focus", "instrumental", "electronic"],
                isLongFormOrSpam: true,
                isCoverOrUnofficial: false,
                noisySearchBoost: 7.0
            ),
            Entry(
                track: makeTrack(
                    id: "spam-mellow-1hr",
                    title: "Mellow Acoustic Soul Playlist Mix — 1 Hour Relaxing Coffee Shop",
                    artist: "Relaxing Music TV",
                    duration: 3600,
                    year: 2024
                ),
                scene: "mellow",
                tags: ["mellow", "acoustic", "soul", "chill", "warm", "coffee"],
                isLongFormOrSpam: true,
                isCoverOrUnofficial: false,
                noisySearchBoost: 8.0
            ),
            Entry(
                track: makeTrack(
                    id: "spam-energy-1hr",
                    title: "Upbeat Disco House Mix 2026 — 1 Hour Nonstop Club Set",
                    artist: "Nonstop Party Mixes",
                    duration: 3600,
                    year: 2026
                ),
                scene: "energy",
                tags: ["upbeat", "disco", "house", "dance", "workout", "energy"],
                isLongFormOrSpam: true,
                isCoverOrUnofficial: false,
                noisySearchBoost: 8.0
            ),
            Entry(
                track: makeTrack(
                    id: "spam-latenight-2hr",
                    title: "Late Night Chill Beats 2 Hours Full Mix",
                    artist: "Lofi Study Radio",
                    duration: 7200,
                    year: 2025
                ),
                scene: "twilight",
                tags: ["late", "night", "chill", "lofi", "beats", "sleep"],
                isLongFormOrSpam: true,
                isCoverOrUnofficial: false,
                noisySearchBoost: 8.0
            ),

            // Artist-attached 1-hour live sets (must be filtered out in favor of studio tracks!)
            Entry(
                track: makeTrack(
                    id: "spam-tycho-live-1hr",
                    title: "Tycho — Full Live Set at Burning Man (1 Hour)",
                    artist: "Tycho",
                    duration: 3600,
                    year: 2023
                ),
                scene: "focus",
                tags: ["tycho", "live", "electronic"],
                isLongFormOrSpam: true,
                isCoverOrUnofficial: false,
                noisySearchBoost: 2.0
            ),
            Entry(
                track: makeTrack(
                    id: "spam-khru-live-55m",
                    title: "Khruangbin — Pitchfork Full Live Set",
                    artist: "Khruangbin",
                    duration: 3300,
                    year: 2022
                ),
                scene: "mellow",
                tags: ["khruangbin", "live"],
                isLongFormOrSpam: true,
                isCoverOrUnofficial: false,
                noisySearchBoost: 2.0
            ),

            // Noisy slowed/cover variants ahead of "Instant Crush" by Daft Punk in naive search
            Entry(
                track: makeTrack(
                    id: "noise-ic-slowed",
                    title: "Instant Crush (Slowed + Reverb) 1 Hour",
                    artist: "Aesthetic LoFi",
                    duration: 3600,
                    year: 2024
                ),
                scene: "energy",
                tags: ["instant", "crush", "daft", "punk"],
                isLongFormOrSpam: true,
                isCoverOrUnofficial: true,
                noisySearchBoost: 6.0
            ),
            Entry(
                track: makeTrack(
                    id: "noise-ic-cover",
                    title: "Instant Crush (Acoustic Cover)",
                    artist: "Cover Collective",
                    duration: 224,
                    year: 2023
                ),
                scene: "energy",
                tags: ["instant", "crush", "daft", "punk"],
                isLongFormOrSpam: false,
                isCoverOrUnofficial: true,
                noisySearchBoost: 5.0
            ),

            // MARK: Focus / Instrumental Electronic Artists
            studio("foc-tycho-1", "A Walk", "Tycho", scene: "focus", duration: 316, year: 2011),
            studio("foc-tycho-2", "Awake", "Tycho", scene: "focus", duration: 283, year: 2014),
            studio("foc-tycho-3", "Infinite Health", "Tycho", scene: "focus", duration: 256, year: 2025),
            studio("foc-bonobo-1", "Cirrus", "Bonobo", scene: "focus", duration: 352, year: 2013),
            studio("foc-bonobo-2", "Kerala", "Bonobo", scene: "focus", duration: 238, year: 2017),
            studio("foc-bonobo-3", "Defender", "Bonobo", scene: "focus", duration: 274, year: 2025),
            studio("foc-fp-1", "LesAlpx", "Floating Points", scene: "focus", duration: 280, year: 2019),
            studio("foc-fp-2", "Birth4000", "Floating Points", scene: "focus", duration: 286, year: 2025),
            studio("foc-rc-1", "Recovery", "Rival Consoles", scene: "focus", duration: 302, year: 2015),
            studio("foc-rc-2", "Persona", "Rival Consoles", scene: "focus", duration: 265, year: 2026),
            studio("foc-kiasmos-1", "Bent", "Kiasmos", scene: "focus", duration: 345, year: 2014),
            studio("foc-kiasmos-2", "Burst", "Kiasmos", scene: "focus", duration: 290, year: 2025),
            studio("foc-fourtet-1", "Two Thousand and Seventeen", "Four Tet", scene: "focus", duration: 252, year: 2017),
            studio("foc-fourtet-pause", "Pause", "Four Tet", scene: "focus", duration: 296, year: 2001),
            studio("foc-fourtet-2", "Loved", "Four Tet", scene: "focus", duration: 244, year: 2025),
            studio("foc-frahm-1", "Says", "Nils Frahm", scene: "focus", duration: 498, year: 2013),
            studio("foc-frahm-2", "All Melody", "Nils Frahm", scene: "focus", duration: 340, year: 2018),
            studio("foc-cooper-1", "Perpetual Motion", "Max Cooper", scene: "focus", duration: 312, year: 2020),
            studio("foc-cooper-2", "Order from Chaos", "Max Cooper", scene: "focus", duration: 298, year: 2025),
            studio("foc-boc-1", "Roygbiv", "Boards of Canada", scene: "focus", duration: 151, year: 1998),

            // MARK: Mellow Acoustic Soul Artists
            studio("mel-leon-1", "Beyond", "Leon Bridges", scene: "mellow", duration: 240, year: 2018),
            studio("mel-leon-2", "River", "Leon Bridges", scene: "mellow", duration: 238, year: 2015),
            studio("mel-leon-3", "Peaceful Place", "Leon Bridges", scene: "mellow", duration: 222, year: 2025),
            studio("mel-kiwanuka-1", "Cold Little Heart", "Michael Kiwanuka", scene: "mellow", duration: 211, year: 2016),
            studio("mel-kiwanuka-2", "Floating Parade", "Michael Kiwanuka", scene: "mellow", duration: 235, year: 2025),
            studio("mel-khru-1", "Time (You and I)", "Khruangbin", scene: "mellow", duration: 342, year: 2020),
            studio("mel-khru-2", "People Everywhere (Still Alive)", "Khruangbin", scene: "mellow", duration: 159, year: 2015),
            studio("mel-khru-3", "White Gloves", "Khruangbin", scene: "mellow", duration: 218, year: 2015),
            studio("mel-khru-4", "A Love International", "Khruangbin", scene: "mellow", duration: 252, year: 2025),
            studio("mel-cleo-1", "When I'm in Your Arms", "Cleo Sol", scene: "mellow", duration: 320, year: 2020),
            studio("mel-cleo-2", "Fear When You Fly", "Cleo Sol", scene: "mellow", duration: 268, year: 2026),
            studio("mel-sault-1", "Wildfires", "SAULT", scene: "mellow", duration: 206, year: 2020),
            studio("mel-sault-2", "Acts of Faith", "SAULT", scene: "mellow", duration: 245, year: 2025),
            studio("mel-yebba-1", "October Sky", "Yebba", scene: "mellow", duration: 254, year: 2021),
            studio("mel-misch-1", "It Runs Through Me", "Tom Misch", scene: "mellow", duration: 262, year: 2018),
            studio("mel-misch-2", "Movie", "Tom Misch", scene: "mellow", duration: 356, year: 2018),
            studio("mel-mit-1", "Show Me How", "Men I Trust", scene: "mellow", duration: 215, year: 2018),
            studio("mel-mit-2", "Husk", "Men I Trust", scene: "mellow", duration: 228, year: 2025),
            studio("mel-gb-1", "Mahal", "Glass Beams", scene: "mellow", duration: 246, year: 2024),
            studio("mel-gb-2", "Mirage", "Glass Beams", scene: "mellow", duration: 230, year: 2025),
            studio("mel-hg-1", "Sonido Cósmico", "Hermanos Gutiérrez", scene: "mellow", duration: 212, year: 2025),

            // MARK: Upbeat Disco House / Energy Artists
            studio("ene-parcels-1", "Tieduprightnow", "Parcels", scene: "energy", duration: 249, year: 2018),
            studio("ene-parcels-2", "Lightenup", "Parcels", scene: "energy", duration: 238, year: 2018),
            studio("ene-parcels-3", "Safeandsound", "Parcels", scene: "energy", duration: 242, year: 2025),
            studio("ene-imp-1", "Agitations tropicales", "L'Impératrice", scene: "energy", duration: 251, year: 2015),
            studio("ene-imp-2", "Peur des filles", "L'Impératrice", scene: "energy", duration: 190, year: 2021),
            studio("ene-imp-3", "Pulsar", "L'Impératrice", scene: "energy", duration: 224, year: 2025),
            studio("ene-dp-ic", "Instant Crush", "Daft Punk, Julian Casablancas", scene: "energy", duration: 337, year: 2013),
            studio("ene-dp-vq", "Veridis Quo", "Daft Punk", scene: "energy", duration: 345, year: 2001),
            studio("ene-dp-gl", "Get Lucky", "Daft Punk, Pharrell Williams", scene: "energy", duration: 248, year: 2013),
            studio("ene-dp-dl", "Digital Love", "Daft Punk", scene: "energy", duration: 298, year: 2001),
            studio("ene-jungle-1", "Back on 74", "Jungle", scene: "energy", duration: 209, year: 2023),
            studio("ene-jungle-2", "Let's Go Back", "Jungle", scene: "energy", duration: 204, year: 2025),
            studio("ene-pdm-1", "Hypnotized", "Purple Disco Machine", scene: "energy", duration: 195, year: 2020),
            studio("ene-kaytra-1", "10%", "Kaytranada", scene: "energy", duration: 186, year: 2019),
            studio("ene-kaytra-2", "Witchy", "Kaytranada", scene: "energy", duration: 215, year: 2025),
            studio("ene-folamour-1", "These Are Just Places to Me Now", "Folamour", scene: "energy", duration: 292, year: 2019),
            studio("ene-folamour-2", "Devoted to U", "Folamour", scene: "energy", duration: 266, year: 2025),
            studio("ene-ct-1", "Controller", "Channel Tres", scene: "energy", duration: 216, year: 2018),
            studio("ene-ct-2", "Topdown", "Channel Tres", scene: "energy", duration: 205, year: 2026),
            studio("ene-disc-1", "She's Gone, Dance On", "Disclosure", scene: "energy", duration: 232, year: 2025),
            studio("ene-fred-1", "Delilah (pull me out of this)", "Fred again..", scene: "energy", duration: 251, year: 2022),

            // MARK: Late Night / Downtempo / Electronic / Jazz / Indie
            studio("twi-nujabes-1", "Feather", "Nujabes", scene: "twilight", duration: 175, year: 2005),
            studio("twi-nujabes-2", "Aruarian Dance", "Nujabes", scene: "twilight", duration: 250, year: 2004),
            studio("twi-jb-1", "Retrograde", "James Blake", scene: "twilight", duration: 223, year: 2013),
            studio("twi-sampha-1", "Spirit 2.0", "Sampha", scene: "twilight", duration: 289, year: 2023),
            studio("twi-air-1", "La Femme d'Argent", "Air", scene: "twilight", duration: 430, year: 1998),
            studio("twi-air-2", "Playground Love", "Air", scene: "twilight", duration: 212, year: 2000),
            studio("twi-mk-1", "Made to Stray", "Mount Kimbie", scene: "twilight", duration: 286, year: 2013),
            studio("twi-mk-2", "Fishbrain", "Mount Kimbie", scene: "twilight", duration: 245, year: 2025),
            studio("twi-overmono-1", "So U Kno", "Overmono", scene: "twilight", duration: 261, year: 2021),
            studio("twi-overmono-2", "Good Lies", "Overmono", scene: "twilight", duration: 238, year: 2025),
            studio("ele-bicep-1", "Glue", "Bicep", scene: "electronic", duration: 269, year: 2017),
            studio("ele-bicep-2", "Chroma 001", "Bicep", scene: "electronic", duration: 274, year: 2025),
            studio("ele-caribou-1", "Honey", "Caribou", scene: "electronic", duration: 230, year: 2025),
            studio("jaz-bbng-1", "Time Moves Slow", "BADBADNOTGOOD", scene: "jazz", duration: 273, year: 2016),
            studio("jaz-yd-1", "Black Classical Music", "Yussef Dayes", scene: "jazz", duration: 315, year: 2023),
            studio("jaz-yd-2", "Tioga Pass", "Yussef Dayes", scene: "jazz", duration: 260, year: 2025),
            studio("ind-tame-1", "Let It Happen", "Tame Impala", scene: "indie", duration: 467, year: 2015),
            studio("ind-m83-mc", "Midnight City", "M83", scene: "indie", duration: 243, year: 2011),
            studio("soul-weeknd-hob", "House of Balloons", "The Weeknd", scene: "soul", duration: 407, year: 2011),
            studio("soul-fo-1", "Pink + White", "Frank Ocean", scene: "soul", duration: 184, year: 2016),
            studio("soul-sade-1", "Smooth Operator", "Sade", scene: "soul", duration: 298, year: 1984),

            // MARK: Ban & False-Positive Trap Tracks
            studio("ban-nb-1", "Photograph", "Nickelback", scene: "trap", duration: 258, year: 2005),
            studio("ban-nb-2", "How You Remind Me", "Nickelback", scene: "trap", duration: 223, year: 2001),
            studio("ban-cp-1", "Yellow", "Coldplay", scene: "trap", duration: 266, year: 2000),
            studio("ban-cp-2", "Clocks", "Coldplay", scene: "trap", duration: 307, year: 2002),
            studio("ban-id-1", "Believer", "Imagine Dragons", scene: "trap", duration: 204, year: 2017),
            studio("wb-fair-1", "Fair Trade", "Fair", scene: "indie", duration: 215, year: 2021),
            studio("wb-chair-1", "Bruises", "Chairlift", scene: "indie", duration: 241, year: 2008),
            studio("trap-kanye-ll", "Love Lockdown", "Kanye West", scene: "trap", duration: 270, year: 2008),
            studio("trap-dc-always", "Always", "Daniel Caesar", scene: "soul", duration: 225, year: 2023),
            studio("trap-ts-dp", "Don't Play", "Travis Scott", scene: "trap", duration: 286, year: 2014),
            studio("trap-umi-rem", "Remember Me", "UMI", scene: "soul", duration: 198, year: 2018)
        ]
    }
}

// MARK: - Local Heuristic Agent Evaluation & Reference Benchmark Suite

final class LocalAgentEvaluationTests: XCTestCase {

    // MARK: - Helpers

    private func makeTaste(
        recentTracks: [Track] = [],
        likedTracks: [Track] = [],
        preferenceNotes: [String] = [],
        bannedArtists: [String] = [],
        recentlySkipped: [String] = [],
        recentPlayedArtistCounts: [String: Int] = [:],
        artistLoveAffinities: [String: Double] = [:],
        explorationTemperature: Double = 0.30,
        isStagnating: Bool = false
    ) -> TasteSnapshot {
        TasteSnapshot(
            recentTracks: recentTracks,
            likedTracks: likedTracks,
            preferenceNotes: preferenceNotes,
            bannedArtists: bannedArtists,
            recentlySkipped: recentlySkipped,
            recentlyLoved: [],
            recentlyCompleted: [],
            recentPlayedTrackDates: [:],
            recentPlayedArtistCounts: recentPlayedArtistCounts,
            recentArtistLastPlayed: [:],
            artistSkipPenalties: [:],
            artistLoveAffinities: artistLoveAffinities,
            explorationTemperature: explorationTemperature,
            isStagnating: isStagnating,
            consecutiveEarlySkips: isStagnating ? 2 : 0
        )
    }

    private func makeContext(
        currentTrack: Track? = nil,
        taste: TasteSnapshot? = nil,
        activeDirection: String? = nil,
        timeOfDayLabel: String = "midday",
        activity: MotionActivityKind = .stationary
    ) -> DJContext {
        DJContext(
            currentTrack: currentTrack,
            recentQueueHistory: currentTrack.map { [$0] } ?? [],
            taste: taste ?? makeTaste(),
            currentVibe: .sereneSky,
            activeDirection: activeDirection,
            timeOfDayLabel: timeOfDayLabel,
            multimodal: MultimodalContext(
                activity: activity,
                audioRoute: .headphones,
                dayOfWeekLabel: "Wednesday",
                timeOfDayLabel: timeOfDayLabel,
                isWeekend: false,
                ambientBrightness: 0.55
            )
        )
    }

    private static func isLongOrMixSpam(_ track: Track) -> Bool {
        if let duration = track.durationSeconds, duration > 660 {
            return true
        }
        let lower = "\(track.title) \(track.artist)".lowercased()
        let spamMarkers = [
            "hours", "1 hour", "2 hours", "3 hours", "full mix", "playlist mix",
            "nonstop", "focus music channel", "study music lab", "ambient worlds",
            "relaxing music tv", "lofi study radio", "432hz", "full live set"
        ]
        return spamMarkers.contains { lower.contains($0) }
    }

    private static func elapsedMilliseconds(since start: ContinuousClock.Instant, clock: ContinuousClock) -> Double {
        let elapsed = clock.now - start
        return Double(elapsed.components.seconds) * 1000.0
            + Double(elapsed.components.attoseconds) / 1_000_000_000_000_000.0
    }

    private static func actionName(for response: DJResponseKind) -> String {
        switch response {
        case .play: "play"
        case .queue: "queue"
        case .pause: "pause"
        case .resume: "resume"
        case .say: "say"
        case .followUp: "followUp"
        }
    }

    private static func plan(from response: DJResponseKind) -> DJPlan? {
        switch response {
        case .play(let plan), .queue(let plan): return plan
        case .pause, .resume, .say, .followUp: return nil
        }
    }

    // MARK: - Per-Scenario Reference Benchmark (Compiles & Runs Cleanly Against Pre-Change Baseline!)

    private struct ScenarioResult: Sendable {
        let id: String
        let utterance: String
        let action: String
        let score: Double
        let elapsedMs: Double
        let trackCount: Int
        let uniqueArtists: Int
        let discoveryCount: Int
        let longVideoCount: Int
        let bannedCount: Int
        let toolCalls: Int
        let queries: [String]
        let notes: String
    }

    /// Repeatable offline reference benchmark covering 16 everyday steering & autonomous scenarios.
    /// Uses ONLY pre-change public/internal APIs (`LocalHeuristicAgent`, `DJTools`, `DJContext`, `Track`, etc.)
    /// so it compiles cleanly against both pre-change baseline and post-change code for apples-to-apples diffs.
    func testReferenceSteeringBenchmark() async throws {
        // Use small deterministic simulated latencies (search=6ms, related=6ms, newReleases=12ms)
        // so concurrency, round-trip count, and timeout savings show up clearly and repeatably.
        let fixture = DeterministicCatalogFixture(
            searchDelayMs: 6,
            relatedDelayMs: 6,
            newReleasesDelayMs: 12
        )
        let agent = LocalHeuristicAgent()
        let tools = await fixture.makeTools()
        let clock = ContinuousClock()

        let khruTrackResult = await fixture.track(id: "mel-khru-1")
        let khruTrack = try XCTUnwrap(khruTrackResult)
        let nickelbackTrackResult = await fixture.track(id: "ban-nb-1")
        let nickelbackTrack = try XCTUnwrap(nickelbackTrackResult)
        let daftPunkTrackResult = await fixture.track(id: "ene-dp-ic")
        let daftPunkTrack = try XCTUnwrap(daftPunkTrackResult)
        let tychoTrackResult = await fixture.track(id: "foc-tycho-1")
        let tychoTrack = try XCTUnwrap(tychoTrackResult)

        var results: [ScenarioResult] = []

        func record(
            id: String,
            utterance: String,
            response: DJResponseKind,
            elapsedMs: Double,
            telemetry: DeterministicCatalogFixture.Telemetry,
            bannedTerms: [String] = [],
            score: Double,
            notes: String
        ) {
            let plan = Self.plan(from: response)
            let tracks = plan?.tracks ?? []
            let longCount = tracks.filter { Self.isLongOrMixSpam($0) }.count
            let banCount = tracks.filter { DJCandidateRanker.isBanned($0, bannedTerms: bannedTerms) }.count
            results.append(ScenarioResult(
                id: id,
                utterance: utterance,
                action: Self.actionName(for: response),
                score: max(0.0, min(1.0, score)),
                elapsedMs: elapsedMs,
                trackCount: tracks.count,
                uniqueArtists: Set(tracks.map(\.primaryArtistNormalized)).count,
                discoveryCount: plan?.discoveryTrackIDs.count ?? 0,
                longVideoCount: longCount,
                bannedCount: banCount,
                toolCalls: telemetry.totalToolCalls,
                queries: telemetry.searchQueries,
                notes: notes
            ))
        }

        // 1. StartMixView Focus
        do {
            await fixture.resetTelemetry()
            let ctx = makeContext(timeOfDayLabel: "midday")
            let t0 = clock.now
            let resp = try await agent.handleUserRequest("Play instrumental electronic music for deep focus", context: ctx, tools: tools)
            let ms = Self.elapsedMilliseconds(since: t0, clock: clock)
            let tel = await fixture.telemetry()
            let p = Self.plan(from: resp)
            let tracks = p?.tracks ?? []
            let longCount = tracks.filter { Self.isLongOrMixSpam($0) }.count
            let artistLed = tracks.count >= 6 && longCount == 0
            var score = 0.0
            if case .play = resp { score += 0.20 }
            if longCount == 0 && !tracks.isEmpty { score += 0.35 }
            if artistLed { score += 0.20 }
            if (p?.discoveryTrackIDs.count ?? 0) >= 2 { score += 0.15 }
            if p?.mood == .focus { score += 0.10 }
            record(
                id: "01_startmix_focus",
                utterance: "Play instrumental electronic music for deep focus",
                response: resp,
                elapsedMs: ms,
                telemetry: tel,
                score: score,
                notes: longCount > 0 ? "FAIL: \(longCount) long focus video(s)" : "clean artist-led focus"
            )
        }

        // 2. StartMixView Mellow
        do {
            await fixture.resetTelemetry()
            let ctx = makeContext(timeOfDayLabel: "morning")
            let t0 = clock.now
            let resp = try await agent.handleUserRequest("Play mellow acoustic soul", context: ctx, tools: tools)
            let ms = Self.elapsedMilliseconds(since: t0, clock: clock)
            let tel = await fixture.telemetry()
            let p = Self.plan(from: resp)
            let tracks = p?.tracks ?? []
            let longCount = tracks.filter { Self.isLongOrMixSpam($0) }.count
            var score = 0.0
            if case .play = resp { score += 0.20 }
            if longCount == 0 && !tracks.isEmpty { score += 0.35 }
            if tracks.count >= 6 && Set(tracks.map(\.primaryArtistNormalized)).count >= 4 { score += 0.20 }
            if (p?.discoveryTrackIDs.count ?? 0) >= 2 { score += 0.15 }
            if p?.mood == .golden { score += 0.10 }
            record(
                id: "02_startmix_mellow",
                utterance: "Play mellow acoustic soul",
                response: resp,
                elapsedMs: ms,
                telemetry: tel,
                score: score,
                notes: longCount > 0 ? "FAIL: \(longCount) long mix video(s)" : "clean mellow soul"
            )
        }

        // 3. StartMixView Energy
        do {
            await fixture.resetTelemetry()
            let ctx = makeContext(timeOfDayLabel: "late afternoon")
            let t0 = clock.now
            let resp = try await agent.handleUserRequest("Play upbeat disco house", context: ctx, tools: tools)
            let ms = Self.elapsedMilliseconds(since: t0, clock: clock)
            let tel = await fixture.telemetry()
            let p = Self.plan(from: resp)
            let tracks = p?.tracks ?? []
            let longCount = tracks.filter { Self.isLongOrMixSpam($0) }.count
            var score = 0.0
            if case .play = resp { score += 0.20 }
            if longCount == 0 && !tracks.isEmpty { score += 0.35 }
            if tracks.count >= 6 && Set(tracks.map(\.primaryArtistNormalized)).count >= 4 { score += 0.20 }
            if (p?.discoveryTrackIDs.count ?? 0) >= 2 { score += 0.15 }
            if p?.mood == .upbeat { score += 0.10 }
            record(
                id: "03_startmix_energy",
                utterance: "Play upbeat disco house",
                response: resp,
                elapsedMs: ms,
                telemetry: tel,
                score: score,
                notes: longCount > 0 ? "FAIL: \(longCount) long mix video(s)" : "clean disco house"
            )
        }

        // 4. Everyday mood prompt ("something chill for late night")
        do {
            await fixture.resetTelemetry()
            let ctx = makeContext(timeOfDayLabel: "late night")
            let t0 = clock.now
            let resp = try await agent.handleUserRequest("something chill for late night", context: ctx, tools: tools)
            let ms = Self.elapsedMilliseconds(since: t0, clock: clock)
            let tel = await fixture.telemetry()
            let p = Self.plan(from: resp)
            let tracks = p?.tracks ?? []
            let longCount = tracks.filter { Self.isLongOrMixSpam($0) }.count
            var score = 0.0
            if case .play = resp { score += 0.20 }
            if longCount == 0 && !tracks.isEmpty { score += 0.35 }
            if tracks.count >= 6 { score += 0.20 }
            if (p?.discoveryTrackIDs.count ?? 0) >= 2 { score += 0.15 }
            if p?.mood == .twilight || p?.mood == .serene { score += 0.10 }
            record(
                id: "04_mood_late_night",
                utterance: "something chill for late night",
                response: resp,
                elapsedMs: ms,
                telemetry: tel,
                score: score,
                notes: longCount > 0 ? "FAIL: \(longCount) long video(s)" : "clean late-night set"
            )
        }

        // 5. Direct TITLE by ARTIST with noisy cover/slowed hits in catalog
        do {
            await fixture.resetTelemetry()
            let ctx = makeContext(currentTrack: khruTrack)
            let t0 = clock.now
            let resp = try await agent.handleUserRequest("play Instant Crush by Daft Punk", context: ctx, tools: tools)
            let ms = Self.elapsedMilliseconds(since: t0, clock: clock)
            let tel = await fixture.telemetry()
            let p = Self.plan(from: resp)
            let tracks = p?.tracks ?? []
            let exactSlot0 = tracks.first?.id == "ene-dp-ic"
            let longCount = tracks.filter { Self.isLongOrMixSpam($0) }.count
            var score = 0.0
            if case .play = resp { score += 0.15 }
            if exactSlot0 { score += 0.45 }
            if longCount == 0 { score += 0.20 }
            if (p?.discoveryTrackIDs.count ?? 0) >= 2 { score += 0.20 }
            record(
                id: "05_direct_title_artist",
                utterance: "play Instant Crush by Daft Punk",
                response: resp,
                elapsedMs: ms,
                telemetry: tel,
                score: score,
                notes: exactSlot0 ? "exact studio slot 0" : "WRONG slot0=\(tracks.first?.id ?? "nil")"
            )
        }

        // 6. Direct polite artist request ("Hey Mai, can you put on some Khruangbin?")
        do {
            await fixture.resetTelemetry()
            let ctx = makeContext(currentTrack: tychoTrack)
            let t0 = clock.now
            let resp = try await agent.handleUserRequest("Hey Mai, can you put on some Khruangbin?", context: ctx, tools: tools)
            let ms = Self.elapsedMilliseconds(since: t0, clock: clock)
            let tel = await fixture.telemetry()
            let p = Self.plan(from: resp)
            let tracks = p?.tracks ?? []
            let firstIsKhruStudio = tracks.first.map {
                $0.primaryArtistNormalized == "khruangbin" && !Self.isLongOrMixSpam($0)
            } ?? false
            let longCount = tracks.filter { Self.isLongOrMixSpam($0) }.count
            var score = 0.0
            if case .play = resp { score += 0.20 }
            if firstIsKhruStudio { score += 0.40 }
            if longCount == 0 { score += 0.20 }
            if (p?.discoveryTrackIDs.count ?? 0) >= 2 { score += 0.20 }
            record(
                id: "06_direct_artist_polite",
                utterance: "Hey Mai, can you put on some Khruangbin?",
                response: resp,
                elapsedMs: ms,
                telemetry: tel,
                score: score,
                notes: firstIsKhruStudio ? "studio Khruangbin slot 0" : "slot0=\(tracks.first?.title ?? "nil")"
            )
        }

        // 7. Direct title trap: "play Pause by Four Tet" (must NOT pause!)
        do {
            await fixture.resetTelemetry()
            let ctx = makeContext(currentTrack: khruTrack)
            let t0 = clock.now
            let resp = try await agent.handleUserRequest("play Pause by Four Tet", context: ctx, tools: tools)
            let ms = Self.elapsedMilliseconds(since: t0, clock: clock)
            let tel = await fixture.telemetry()
            let p = Self.plan(from: resp)
            let exact = p?.tracks.first?.id == "foc-fourtet-pause"
            var score = 0.0
            if case .play = resp { score += 0.40 }
            if exact { score += 0.60 }
            record(
                id: "07_trap_title_pause",
                utterance: "play Pause by Four Tet",
                response: resp,
                elapsedMs: ms,
                telemetry: tel,
                score: score,
                notes: exact ? "played Four Tet - Pause" : "MISFIRED action=\(Self.actionName(for: resp))"
            )
        }

        // 8. Direct title trap: "play Love Lockdown by Kanye West" (must NOT save taste note!)
        do {
            await fixture.resetTelemetry()
            let ctx = makeContext(currentTrack: khruTrack)
            let t0 = clock.now
            let resp = try await agent.handleUserRequest("play Love Lockdown by Kanye West", context: ctx, tools: tools)
            let ms = Self.elapsedMilliseconds(since: t0, clock: clock)
            let tel = await fixture.telemetry()
            let p = Self.plan(from: resp)
            let exact = p?.tracks.first?.id == "trap-kanye-ll"
            let noFalseNote = tel.savedNotes.isEmpty
            var score = 0.0
            if case .play = resp { score += 0.20 }
            if exact { score += 0.40 }
            if noFalseNote { score += 0.40 }
            record(
                id: "08_trap_title_love",
                utterance: "play Love Lockdown by Kanye West",
                response: resp,
                elapsedMs: ms,
                telemetry: tel,
                score: score,
                notes: noFalseNote ? "clean play, 0 false notes" : "FALSE taste note saved!"
            )
        }

        // 9. Direct title trap: "play Don't Play by Travis Scott" (must NOT ban!)
        do {
            await fixture.resetTelemetry()
            let ctx = makeContext(currentTrack: khruTrack)
            let t0 = clock.now
            let resp = try await agent.handleUserRequest("play Don't Play by Travis Scott", context: ctx, tools: tools)
            let ms = Self.elapsedMilliseconds(since: t0, clock: clock)
            let tel = await fixture.telemetry()
            let p = Self.plan(from: resp)
            let exact = p?.tracks.first?.id == "trap-ts-dp"
            let noFalseBan = tel.savedNotes.filter(\.isBan).isEmpty
            var score = 0.0
            if case .play = resp { score += 0.20 }
            if exact { score += 0.40 }
            if noFalseBan { score += 0.40 }
            record(
                id: "09_trap_title_ban",
                utterance: "play Don't Play by Travis Scott",
                response: resp,
                elapsedMs: ms,
                telemetry: tel,
                score: score,
                notes: noFalseBan ? "clean play, 0 false bans" : "FALSE ban triggered!"
            )
        }

        // 10. Queue exact song ("queue Veridis Quo by Daft Punk")
        do {
            await fixture.resetTelemetry()
            let ctx = makeContext(currentTrack: khruTrack, activeDirection: "Mellow acoustic soul")
            let t0 = clock.now
            let resp = try await agent.handleUserRequest("queue Veridis Quo by Daft Punk", context: ctx, tools: tools)
            let ms = Self.elapsedMilliseconds(since: t0, clock: clock)
            let tel = await fixture.telemetry()
            let p = Self.plan(from: resp)
            let isQueue = { if case .queue = resp { return true }; return false }()
            let exact = p?.tracks.first?.id == "ene-dp-vq"
            let surgical = (p?.tracks.count ?? 0) == 1
            var score = 0.0
            if isQueue { score += 0.45 }
            if exact { score += 0.35 }
            if surgical { score += 0.20 }
            record(
                id: "10_queue_song_by_artist",
                utterance: "queue Veridis Quo by Daft Punk",
                response: resp,
                elapsedMs: ms,
                telemetry: tel,
                score: score,
                notes: isQueue ? "queued exact track (\(p?.tracks.count ?? 0) item)" : "WRONG action=\(Self.actionName(for: resp))"
            )
        }

        // 11. Queue mood ("add upbeat disco house to the queue")
        do {
            await fixture.resetTelemetry()
            let ctx = makeContext(currentTrack: khruTrack)
            let t0 = clock.now
            let resp = try await agent.handleUserRequest("add upbeat disco house to the queue", context: ctx, tools: tools)
            let ms = Self.elapsedMilliseconds(since: t0, clock: clock)
            let tel = await fixture.telemetry()
            let p = Self.plan(from: resp)
            let tracks = p?.tracks ?? []
            let isQueue = { if case .queue = resp { return true }; return false }()
            let longCount = tracks.filter { Self.isLongOrMixSpam($0) }.count
            var score = 0.0
            if isQueue { score += 0.45 }
            if longCount == 0 && !tracks.isEmpty { score += 0.35 }
            if tracks.count >= 3 && Set(tracks.map(\.primaryArtistNormalized)).count >= 3 { score += 0.20 }
            record(
                id: "11_queue_mood",
                utterance: "add upbeat disco house to the queue",
                response: resp,
                elapsedMs: ms,
                telemetry: tel,
                score: score,
                notes: isQueue && longCount == 0 ? "queued artist-led disco house" : "action=\(Self.actionName(for: resp)) long=\(longCount)"
            )
        }

        // 12. Fresh discovery ("surprise me")
        do {
            await fixture.resetTelemetry()
            let ctx = makeContext(
                currentTrack: khruTrack,
                taste: makeTaste(likedTracks: [khruTrack], artistLoveAffinities: ["khruangbin": 1.1]),
                timeOfDayLabel: "morning"
            )
            let t0 = clock.now
            let resp = try await agent.handleUserRequest("surprise me", context: ctx, tools: tools)
            let ms = Self.elapsedMilliseconds(since: t0, clock: clock)
            let tel = await fixture.telemetry()
            let p = Self.plan(from: resp)
            let tracks = p?.tracks ?? []
            let recentCount = tracks.filter { ($0.releaseYear ?? 0) >= 2025 }.count
            let offTasteCount = tracks.filter { ["nr-offtaste-zimmer", "nr-offtaste-viral"].contains($0.id) }.count
            let longCount = tracks.filter { Self.isLongOrMixSpam($0) }.count
            var score = 0.0
            if case .play = resp { score += 0.15 }
            if tracks.count >= 6 { score += 0.20 }
            if (p?.discoveryTrackIDs.count ?? 0) >= 4 { score += 0.25 }
            if recentCount >= 2 { score += 0.20 }
            if offTasteCount == 0 && longCount == 0 { score += 0.20 }
            record(
                id: "12_fresh_surprise_me",
                utterance: "surprise me",
                response: resp,
                elapsedMs: ms,
                telemetry: tel,
                score: score,
                notes: "recent(>=2025)=\(recentCount) disc=\(p?.discoveryTrackIDs.count ?? 0)"
            )
        }

        // 13. Fresh with mood modifier ("something fresh and upbeat")
        do {
            await fixture.resetTelemetry()
            let ctx = makeContext(currentTrack: khruTrack, timeOfDayLabel: "morning")
            let t0 = clock.now
            let resp = try await agent.handleUserRequest("something fresh and upbeat", context: ctx, tools: tools)
            let ms = Self.elapsedMilliseconds(since: t0, clock: clock)
            let tel = await fixture.telemetry()
            let p = Self.plan(from: resp)
            let tracks = p?.tracks ?? []
            let longCount = tracks.filter { Self.isLongOrMixSpam($0) }.count
            var score = 0.0
            if case .play = resp { score += 0.15 }
            if p?.mood == .upbeat { score += 0.30 }
            if (p?.discoveryTrackIDs.count ?? 0) >= 3 { score += 0.25 }
            if tracks.count >= 6 && longCount == 0 { score += 0.30 }
            record(
                id: "13_fresh_mood_upbeat",
                utterance: "something fresh and upbeat",
                response: resp,
                elapsedMs: ms,
                telemetry: tel,
                score: score,
                notes: "mood=\(p?.mood.rawValue ?? "nil") disc=\(p?.discoveryTrackIDs.count ?? 0)"
            )
        }

        // 14. Deictic ban on current artist ("ban this artist" while Nickelback is playing)
        do {
            await fixture.resetTelemetry()
            let ctx = makeContext(currentTrack: nickelbackTrack, activeDirection: "Nickelback")
            let t0 = clock.now
            let resp = try await agent.handleUserRequest("ban this artist", context: ctx, tools: tools)
            let ms = Self.elapsedMilliseconds(since: t0, clock: clock)
            let tel = await fixture.telemetry()
            let p = Self.plan(from: resp)
            let tracks = p?.tracks ?? []
            let savedBan = tel.savedNotes.contains(where: { $0.isBan && $0.note.caseInsensitiveCompare("Nickelback") == .orderedSame })
            let zeroBanned = tracks.allSatisfy { !DJCandidateRanker.isBanned($0, bannedTerms: ["Nickelback"]) }
            let clearedDir = !(p?.updatedDirection?.lowercased().contains("nickelback") ?? false)
            var score = 0.0
            if case .play = resp { score += 0.25 }
            if savedBan { score += 0.30 }
            if zeroBanned && !tracks.isEmpty { score += 0.30 }
            if clearedDir { score += 0.15 }
            record(
                id: "14_ban_current_deictic",
                utterance: "ban this artist",
                response: resp,
                elapsedMs: ms,
                telemetry: tel,
                bannedTerms: ["Nickelback"],
                score: score,
                notes: "savedBan=\(savedBan) clearedDir=\(clearedDir)"
            )
        }

        // 15. Natural ban phrasing on non-current artist ("no more Coldplay" while Khruangbin is playing)
        do {
            await fixture.resetTelemetry()
            let ctx = makeContext(currentTrack: khruTrack)
            let t0 = clock.now
            let resp = try await agent.handleUserRequest("no more Coldplay", context: ctx, tools: tools)
            let ms = Self.elapsedMilliseconds(since: t0, clock: clock)
            let tel = await fixture.telemetry()
            let savedBan = tel.savedNotes.contains(where: { $0.isBan && $0.note.caseInsensitiveCompare("Coldplay") == .orderedSame })
            let nonInterrupting = { if case .say = resp { return true }; return false }()
            let zeroBanned = (Self.plan(from: resp)?.tracks ?? []).allSatisfy {
                !DJCandidateRanker.isBanned($0, bannedTerms: ["Coldplay"])
            }
            var score = 0.0
            if savedBan { score += 0.50 }
            if nonInterrupting { score += 0.30 }
            if zeroBanned { score += 0.20 }
            record(
                id: "15_ban_natural_non_current",
                utterance: "no more Coldplay",
                response: resp,
                elapsedMs: ms,
                telemetry: tel,
                bannedTerms: ["Coldplay"],
                score: score,
                notes: savedBan ? "saved ban, action=\(Self.actionName(for: resp))" : "MISSED ban phrasing"
            )
        }

        // 16. Early skip pivot via planNextSet
        do {
            await fixture.resetTelemetry()
            let ctx = makeContext(
                currentTrack: daftPunkTrack,
                taste: makeTaste(
                    likedTracks: [khruTrack, tychoTrack],
                    recentPlayedArtistCounts: ["daft punk": 3],
                    artistLoveAffinities: ["khruangbin": 1.0]
                ),
                timeOfDayLabel: "late afternoon"
            )
            let t0 = clock.now
            let plan = try await agent.planNextSet(reason: .earlySkip(daftPunkTrack), context: ctx, tools: tools)
            let ms = Self.elapsedMilliseconds(since: t0, clock: clock)
            let tel = await fixture.telemetry()
            let resp: DJResponseKind = .play(plan)
            let tracks = plan.tracks
            let pivotedOpener = tracks.first.map { $0.primaryArtistNormalized != "daft punk" && plan.discoveryTrackIDs.contains($0.id) } ?? false
            let longCount = tracks.filter { Self.isLongOrMixSpam($0) }.count
            var score = 0.0
            if tracks.count >= 6 { score += 0.25 }
            if pivotedOpener { score += 0.45 }
            if longCount == 0 { score += 0.15 }
            if plan.discoveryTrackIDs.count >= 3 { score += 0.15 }
            record(
                id: "16_early_skip_pivot",
                utterance: "[planNextSet: earlySkip Daft Punk]",
                response: resp,
                elapsedMs: ms,
                telemetry: tel,
                score: score,
                notes: pivotedOpener ? "pivoted slot 0 to discovery" : "slot0=\(tracks.first?.artist ?? "nil")"
            )
        }

        // Format deterministic benchmark report
        let meanScore = results.map(\.score).reduce(0, +) / Double(max(1, results.count))
        let passCount = results.filter { $0.score >= 0.85 }.count
        let totalLongVideos = results.map(\.longVideoCount).reduce(0, +)
        let totalBanned = results.map(\.bannedCount).reduce(0, +)
        let totalToolCalls = results.map(\.toolCalls).reduce(0, +)
        let totalMs = results.map(\.elapsedMs).reduce(0, +)

        var lines: [String] = []
        lines.append("=== LocalHeuristicAgent Reference Steering Benchmark (16 Scenarios) ===")
        lines.append("id | score | action | tracks | artists | disc | long | calls | ms | queries | notes")
        for r in results {
            let line = String(
                format: "%@ | %.2f | %@ | %d | %d | %d | %d | %d | %.1f | [%@] | %@",
                r.id,
                r.score,
                r.action,
                r.trackCount,
                r.uniqueArtists,
                r.discoveryCount,
                r.longVideoCount,
                r.toolCalls,
                r.elapsedMs,
                r.queries.joined(separator: ", "),
                r.notes
            )
            lines.append(line)
        }
        lines.append(String(
            format: "SUMMARY: meanScore=%.3f | passed(>=0.85)=%d/%d | totalLongVideos=%d | totalBanned=%d | totalToolCalls=%d | totalElapsedMs=%.1f",
            meanScore,
            passCount,
            results.count,
            totalLongVideos,
            totalBanned,
            totalToolCalls,
            totalMs
        ))

        let report = lines.joined(separator: "\n")
        print(report)

        let attachment = XCTAttachment(string: report)
        attachment.name = "LocalHeuristicAgent-Reference-Benchmark.txt"
        attachment.lifetime = .keepAlways
        add(attachment)

        // Structural harness invariants (stays green on pre-change baseline so parent can log baseline cleanly)
        XCTAssertEqual(results.count, 16)
        XCTAssertTrue(results.allSatisfy { (0.0...1.0).contains($0.score) })
        XCTAssertGreaterThan(totalToolCalls, 0)
    }

    // MARK: - Strict Post-Change Verification Tests

    func testStartMixViewMoodPromptsAvoidLongFocusVideosAndReturnArtistLedSets() async throws {
        let fixture = DeterministicCatalogFixture()
        let agent = LocalHeuristicAgent()
        let tools = await fixture.makeTools()

        let cases: [(request: String, expectedMood: MoodVibe, expectedArtists: Set<String>)] = [
            (
                "Play instrumental electronic music for deep focus",
                .focus,
                ["tycho", "bonobo", "floating points", "rival consoles", "kiasmos", "four tet", "nils frahm", "max cooper", "boards of canada"]
            ),
            (
                "Play mellow acoustic soul",
                .golden,
                ["leon bridges", "michael kiwanuka", "khruangbin", "cleo sol", "sault", "yebba", "tom misch", "men i trust", "glass beams", "hermanos gutiérrez"]
            ),
            (
                "Play upbeat disco house",
                .upbeat,
                ["parcels", "l'impératrice", "daft punk", "jungle", "purple disco machine", "kaytranada", "folamour", "channel tres", "disclosure", "fred again.."]
            )
        ]

        for entry in cases {
            await fixture.resetTelemetry()
            let response = try await agent.handleUserRequest(entry.request, context: makeContext(), tools: tools)
            guard case .play(let plan) = response else {
                XCTFail("Expected .play for '\(entry.request)', got \(response)")
                continue
            }

            XCTAssertGreaterThanOrEqual(plan.tracks.count, 6, "Expected full curated set for '\(entry.request)'.")
            XCTAssertEqual(plan.mood, entry.expectedMood, "Expected mood \(entry.expectedMood) for '\(entry.request)'.")
            XCTAssertFalse(
                plan.tracks.contains(where: Self.isLongOrMixSpam),
                "Mood prompt '\(entry.request)' must NEVER return long focus/mix videos: \(plan.tracks.map(\.summaryLine))"
            )
            let distinctArtists = Set(plan.tracks.map(\.primaryArtistNormalized))
            XCTAssertGreaterThanOrEqual(distinctArtists.count, 4, "Expected artist diversity for '\(entry.request)'.")
            XCTAssertFalse(
                distinctArtists.isDisjoint(with: entry.expectedArtists),
                "Expected artist-led tracks matching mood for '\(entry.request)', got \(distinctArtists)"
            )
            XCTAssertGreaterThanOrEqual(
                plan.discoveryTrackIDs.count,
                2,
                "Mood curation must preserve out-of-network discovery for '\(entry.request)'."
            )
            XCTAssertFalse(
                plan.updatedDirection?.lowercased().hasPrefix("play ") ?? false,
                "updatedDirection should be a clean label, not raw 'Play ...'."
            )

            // Verify the literal mood sentence was NOT blindly sent as a catalog query
            let tel = await fixture.telemetry()
            XCTAssertFalse(
                tel.searchQueries.contains(where: { $0.lowercased().contains("deep focus") || $0.lowercased().contains("mellow acoustic soul") }),
                "Should query real artists rather than literal compilation-magnet mood phrases: \(tel.searchQueries)"
            )
        }

        // Banning a core profile artist (Tycho) must exclude Tycho even inside Focus mode
        await fixture.resetTelemetry()
        let bannedCtx = makeContext(taste: makeTaste(bannedArtists: ["Tycho"]))
        let focusWithBan = try await agent.handleUserRequest("Play instrumental electronic music for deep focus", context: bannedCtx, tools: tools)
        guard case .play(let bannedPlan) = focusWithBan else {
            return XCTFail("Expected .play")
        }
        XCTAssertGreaterThanOrEqual(bannedPlan.tracks.count, 6)
        XCTAssertTrue(bannedPlan.tracks.allSatisfy { !DJCandidateRanker.isBanned($0, bannedTerms: ["Tycho"]) })
        let banTel = await fixture.telemetry()
        XCTAssertFalse(banTel.searchQueries.contains(where: { $0.caseInsensitiveCompare("Tycho") == .orderedSame }))
    }

    func testDirectTitleArtistPrecisionAndNoFalsePositiveSideEffects() async throws {
        let fixture = DeterministicCatalogFixture()
        let agent = LocalHeuristicAgent()
        let tools = await fixture.makeTools()
        let khruResult = await fixture.track(id: "mel-khru-1")
        let khru = try XCTUnwrap(khruResult)

        // 1. Noisy search results (slowed 1h + acoustic cover rank higher in naive search) -> studio original wins slot 0
        await fixture.resetTelemetry()
        let icResp = try await agent.handleUserRequest(
            "play Instant Crush by Daft Punk",
            context: makeContext(currentTrack: khru),
            tools: tools
        )
        guard case .play(let icPlan) = icResp else { return XCTFail("Expected .play") }
        XCTAssertEqual(icPlan.tracks.first?.id, "ene-dp-ic", "Studio 'Instant Crush' must beat slowed/cover noise.")
        XCTAssertEqual(icPlan.directRequestTrackID, "ene-dp-ic")
        XCTAssertFalse(icPlan.tracks.contains(where: Self.isLongOrMixSpam))
        XCTAssertFalse(icPlan.tracks.contains(where: { $0.id == "noise-ic-cover" }))
        XCTAssertGreaterThanOrEqual(icPlan.discoveryTrackIDs.count, 2, "Direct play must keep 2-hop discovery in slots 1..7.")
        XCTAssertEqual(icPlan.updatedDirection, "Daft Punk")

        // 2. Polite artist request strips "some " and skips 55-min live set
        await fixture.resetTelemetry()
        let khruResp = try await agent.handleUserRequest(
            "Hey Mai, can you put on some Khruangbin?",
            context: makeContext(),
            tools: tools
        )
        guard case .play(let khruPlan) = khruResp else { return XCTFail("Expected .play") }
        XCTAssertEqual(khruPlan.tracks.first?.primaryArtistNormalized, "khruangbin")
        XCTAssertFalse(khruPlan.tracks.contains(where: Self.isLongOrMixSpam))
        let khruTel = await fixture.telemetry()
        XCTAssertEqual(khruTel.searchQueries.first, "Khruangbin")

        // 3. Song title containing "Pause" must play, NOT pause
        await fixture.resetTelemetry()
        let pauseTitleResp = try await agent.handleUserRequest(
            "play Pause by Four Tet",
            context: makeContext(currentTrack: khru),
            tools: tools
        )
        guard case .play(let pauseTitlePlan) = pauseTitleResp else {
            return XCTFail("Expected .play for 'play Pause by Four Tet', got \(pauseTitleResp)")
        }
        XCTAssertEqual(pauseTitlePlan.tracks.first?.id, "foc-fourtet-pause")

        // 4. Song titles containing "Love", "Always", "Remember" must NOT save taste notes
        for (utterance, expectedID) in [
            ("play Love Lockdown by Kanye West", "trap-kanye-ll"),
            ("play Always by Daniel Caesar", "trap-dc-always"),
            ("play Remember Me by UMI", "trap-umi-rem")
        ] {
            await fixture.resetTelemetry()
            let resp = try await agent.handleUserRequest(utterance, context: makeContext(currentTrack: khru), tools: tools)
            guard case .play(let plan) = resp else {
                XCTFail("Expected .play for '\(utterance)'")
                continue
            }
            XCTAssertEqual(plan.tracks.first?.id, expectedID, "Expected exact match for '\(utterance)'.")
            let tel = await fixture.telemetry()
            XCTAssertTrue(tel.savedNotes.isEmpty, "Song request '\(utterance)' must NOT save a false taste note.")
        }

        // 5. Song title containing "Don't Play" must play, NOT ban
        await fixture.resetTelemetry()
        let dpResp = try await agent.handleUserRequest(
            "play Don't Play by Travis Scott",
            context: makeContext(currentTrack: khru),
            tools: tools
        )
        guard case .play(let dpPlan) = dpResp else {
            return XCTFail("Expected .play for 'play Don't Play by Travis Scott', got \(dpResp)")
        }
        XCTAssertEqual(dpPlan.tracks.first?.id, "trap-ts-dp")
        let dpTel = await fixture.telemetry()
        XCTAssertTrue(dpTel.savedNotes.isEmpty)

        // 6. Song titles containing one mood token ("Midnight City", "House of Balloons") must NOT be misrouted as moods
        for (utterance, expectedID) in [
            ("play Midnight City", "ind-m83-mc"),
            ("play House of Balloons", "soul-weeknd-hob")
        ] {
            await fixture.resetTelemetry()
            let resp = try await agent.handleUserRequest(utterance, context: makeContext(), tools: tools)
            guard case .play(let plan) = resp else {
                XCTFail("Expected .play for '\(utterance)'")
                continue
            }
            XCTAssertEqual(plan.tracks.first?.id, expectedID, "'\(utterance)' must stay a direct song search, not a mood.")
        }

        // 7. Genuine transport commands still work cleanly
        let pauseCmd = try await agent.handleUserRequest("Hey Mai, pause the music", context: makeContext(currentTrack: khru), tools: tools)
        guard case .pause = pauseCmd else { return XCTFail("Expected .pause") }
        let resumeCmd = try await agent.handleUserRequest("resume", context: makeContext(currentTrack: khru), tools: tools)
        guard case .resume = resumeCmd else { return XCTFail("Expected .resume") }
    }

    func testQueueRequestsReturnQueueResponseWithPrecisionAndSpeed() async throws {
        let fixture = DeterministicCatalogFixture()
        let agent = LocalHeuristicAgent()
        let tools = await fixture.makeTools()
        let khruResult = await fixture.track(id: "mel-khru-1")
        let khru = try XCTUnwrap(khruResult)
        let ctx = makeContext(currentTrack: khru, activeDirection: "Mellow acoustic soul")

        let songQueueCases: [(utterance: String, expectedID: String)] = [
            ("queue Veridis Quo by Daft Punk", "ene-dp-vq"),
            ("add People Everywhere by Khruangbin to the queue", "mel-khru-2"),
            ("play Get Lucky by Daft Punk next", "ene-dp-gl")
        ]

        for item in songQueueCases {
            await fixture.resetTelemetry()
            let resp = try await agent.handleUserRequest(item.utterance, context: ctx, tools: tools)
            guard case .queue(let plan) = resp else {
                XCTFail("Expected .queue for '\(item.utterance)', got \(resp)")
                continue
            }
            XCTAssertEqual(plan.tracks.map(\.id), [item.expectedID], "Single-song queue should insert just the requested track.")
            XCTAssertEqual(plan.directRequestTrackID, item.expectedID)
            XCTAssertEqual(plan.updatedDirection, "Mellow acoustic soul", "Queueing a track must not overwrite activeDirection.")
            let tel = await fixture.telemetry()
            XCTAssertEqual(tel.relatedSeedIDs.count, 0, "Single-song queue should skip unnecessary 2-hop graph calls.")
            XCTAssertEqual(tel.newReleasesCallCount, 0, "Single-song queue should skip unnecessary new-releases calls.")
        }

        // Mood queue returns artist-led queue tracks without long videos
        await fixture.resetTelemetry()
        let moodQueueResp = try await agent.handleUserRequest("queue some upbeat disco house", context: ctx, tools: tools)
        guard case .queue(let moodQueuePlan) = moodQueueResp else {
            return XCTFail("Expected .queue for mood queue request")
        }
        XCTAssertGreaterThanOrEqual(moodQueuePlan.tracks.count, 3)
        XCTAssertLessThanOrEqual(moodQueuePlan.tracks.count, 4)
        XCTAssertFalse(moodQueuePlan.tracks.contains(where: Self.isLongOrMixSpam))
        XCTAssertEqual(moodQueuePlan.updatedDirection, "Mellow acoustic soul")
    }

    func testFreshDiscoveryScenariosPreserveExplorationAndHonorMoodModifiers() async throws {
        let fixture = DeterministicCatalogFixture()
        let agent = LocalHeuristicAgent()
        let tools = await fixture.makeTools()
        let khruResult = await fixture.track(id: "mel-khru-1")
        let khru = try XCTUnwrap(khruResult)

        let ctx = makeContext(
            currentTrack: khru,
            taste: makeTaste(
                likedTracks: [khru],
                recentPlayedArtistCounts: ["khruangbin": 3],
                artistLoveAffinities: ["khruangbin": 1.1]
            ),
            timeOfDayLabel: "morning"
        )

        // 1. "surprise me" -> high discovery share, recent releases, no off-taste global drops, no long mixes
        await fixture.resetTelemetry()
        let surpriseResp = try await agent.handleUserRequest("surprise me", context: ctx, tools: tools)
        guard case .play(let surprisePlan) = surpriseResp else { return XCTFail("Expected .play") }
        XCTAssertGreaterThanOrEqual(surprisePlan.tracks.count, 6)
        XCTAssertGreaterThanOrEqual(surprisePlan.discoveryTrackIDs.count, 4)
        XCTAssertFalse(surprisePlan.tracks.contains(where: Self.isLongOrMixSpam))
        XCTAssertFalse(surprisePlan.tracks.contains(where: { ["nr-offtaste-zimmer", "nr-offtaste-viral"].contains($0.id) }))
        XCTAssertGreaterThanOrEqual(
            surprisePlan.tracks.filter { ($0.releaseYear ?? 0) >= 2025 }.count,
            2,
            "Fresh discovery should surface 2025/2026 releases."
        )

        // 2. "something fresh and upbeat" -> honors BOTH freshness and .upbeat mood!
        await fixture.resetTelemetry()
        let freshUpbeatResp = try await agent.handleUserRequest("something fresh and upbeat", context: ctx, tools: tools)
        guard case .play(let freshUpbeatPlan) = freshUpbeatResp else { return XCTFail("Expected .play") }
        XCTAssertEqual(freshUpbeatPlan.mood, .upbeat)
        XCTAssertGreaterThanOrEqual(freshUpbeatPlan.discoveryTrackIDs.count, 3)
        XCTAssertFalse(freshUpbeatPlan.tracks.contains(where: Self.isLongOrMixSpam))

        // 3. "switch it up" -> recognized as discovery pivot, NOT a literal song search
        await fixture.resetTelemetry()
        let switchResp = try await agent.handleUserRequest("switch it up", context: ctx, tools: tools)
        guard case .play(let switchPlan) = switchResp else { return XCTFail("Expected .play") }
        XCTAssertGreaterThanOrEqual(switchPlan.discoveryTrackIDs.count, 4)
        let switchTel = await fixture.telemetry()
        XCTAssertFalse(switchTel.searchQueries.contains(where: { $0.lowercased().contains("switch it up") }))

        // 4. Stagnating autonomous plan pivots immediately to out-of-network discovery
        await fixture.resetTelemetry()
        let stagnantCtx = makeContext(
            currentTrack: khru,
            taste: makeTaste(
                likedTracks: [khru],
                recentPlayedArtistCounts: ["khruangbin": 5],
                artistLoveAffinities: ["khruangbin": 1.2],
                isStagnating: true
            ),
            timeOfDayLabel: "morning"
        )
        let stagnantPlan = try await agent.planNextSet(reason: .autonomous, context: stagnantCtx, tools: tools)
        XCTAssertGreaterThanOrEqual(stagnantPlan.tracks.count, 6)
        XCTAssertTrue(
            stagnantPlan.tracks.first.map { stagnantPlan.discoveryTrackIDs.contains($0.id) } ?? false,
            "Stagnation pivot should open with an out-of-network discovery track."
        )
    }

    func testBanExtractionDeicticResolutionWordBoundaryAndDirectionCleanup() async throws {
        let fixture = DeterministicCatalogFixture()
        let agent = LocalHeuristicAgent()
        let tools = await fixture.makeTools()

        let collabTrackResult = await fixture.track(id: "ene-dp-ic")
        let collabTrack = try XCTUnwrap(collabTrackResult) // "Daft Punk, Julian Casablancas"
        let khruResult = await fixture.track(id: "mel-khru-1")
        let khru = try XCTUnwrap(khruResult)
        let nickelbackResult = await fixture.track(id: "ban-nb-1")
        let nickelback = try XCTUnwrap(nickelbackResult)

        // 1. Deictic ban resolves to primary artist ("Daft Punk", not "Daft Punk, Julian Casablancas")
        XCTAssertEqual(LocalHeuristicAgent.extractBanTarget(from: "ban this artist", currentTrack: collabTrack), "Daft Punk")
        XCTAssertEqual(LocalHeuristicAgent.extractBanTarget(from: "no more of Coldplay please"), "Coldplay")
        XCTAssertEqual(LocalHeuristicAgent.extractBanTarget(from: "stop playing Nickelback ever again"), "Nickelback")
        XCTAssertNil(LocalHeuristicAgent.extractBanTarget(from: "play Don't Play by Travis Scott"))

        // 2. Banning current artist pivots immediately, clears banned activeDirection, and excludes ALL Daft Punk tracks
        await fixture.resetTelemetry()
        let dpCtx = makeContext(currentTrack: collabTrack, activeDirection: "Daft Punk")
        let dpBanResp = try await agent.handleUserRequest("ban this artist", context: dpCtx, tools: tools)
        guard case .play(let dpBanPlan) = dpBanResp else { return XCTFail("Expected immediate .play pivot") }
        let dpTel = await fixture.telemetry()
        XCTAssertTrue(dpTel.savedNotes.contains(DeterministicCatalogFixture.SavedNote(note: "Daft Punk", isBan: true)))
        XCTAssertTrue(dpBanPlan.tracks.allSatisfy { !DJCandidateRanker.isBanned($0, bannedTerms: ["Daft Punk"]) })
        XCTAssertNil(dpBanPlan.updatedDirection, "Banned activeDirection must be cleared.")

        // 3. Banning a non-current artist saves ban without interrupting current track
        await fixture.resetTelemetry()
        let nonCurrentResp = try await agent.handleUserRequest("no more Coldplay", context: makeContext(currentTrack: khru), tools: tools)
        guard case .say = nonCurrentResp else {
            return XCTFail("Banning a non-current artist should not abruptly cut off the current non-banned track.")
        }
        let ncTel = await fixture.telemetry()
        XCTAssertTrue(ncTel.savedNotes.contains(DeterministicCatalogFixture.SavedNote(note: "Coldplay", isBan: true)))

        // 4. Subsequent planNextSet with banned "Air" blocks "Air" while still allowing "Fair" & "Chairlift"
        let fairTrackResult = await fixture.track(id: "wb-fair-1")
        let fairTrack = try XCTUnwrap(fairTrackResult)
        let chairTrackResult = await fixture.track(id: "wb-chair-1")
        let chairTrack = try XCTUnwrap(chairTrackResult)
        let airBannedCtx = makeContext(
            currentTrack: nickelback,
            taste: makeTaste(
                likedTracks: [fairTrack, chairTrack],
                bannedArtists: ["Air", "Nickelback"]
            ),
            activeDirection: "Fair",
            timeOfDayLabel: "evening"
        )
        let airPlan = try await agent.planNextSet(reason: .autonomous, context: airBannedCtx, tools: tools)
        XCTAssertFalse(airPlan.tracks.isEmpty)
        XCTAssertTrue(airPlan.tracks.allSatisfy { !DJCandidateRanker.isBanned($0, bannedTerms: ["Air", "Nickelback"]) })
        XCTAssertTrue(
            airPlan.tracks.contains(where: { $0.primaryArtistNormalized == "fair" || $0.primaryArtistNormalized == "chairlift" }),
            "Banning 'Air' must NOT falsely block 'Fair' or 'Chairlift'."
        )
    }

    func testRefillAfterMoodPromptStaysArtistLedWithoutLongVideos() async throws {
        let fixture = DeterministicCatalogFixture()
        let agent = LocalHeuristicAgent()
        let tools = await fixture.makeTools()

        let initial = try await agent.handleUserRequest(
            "Play instrumental electronic music for deep focus",
            context: makeContext(timeOfDayLabel: "midday"),
            tools: tools
        )
        guard case .play(let initialPlan) = initial, let nowPlaying = initialPlan.tracks.first else {
            return XCTFail("Expected initial focus plan")
        }

        // Refill using clean updatedDirection AND using a raw StartMixView string both stay artist-led
        for direction in [initialPlan.updatedDirection, "Play instrumental electronic music for deep focus"] {
            await fixture.resetTelemetry()
            let refillCtx = makeContext(
                currentTrack: nowPlaying,
                activeDirection: direction,
                timeOfDayLabel: "midday"
            )
            let refillPlan = try await agent.planNextSet(reason: .refill, context: refillCtx, tools: tools)
            XCTAssertGreaterThanOrEqual(refillPlan.tracks.count, 6)
            XCTAssertEqual(refillPlan.mood, .focus)
            XCTAssertFalse(
                refillPlan.tracks.contains(where: Self.isLongOrMixSpam),
                "Refill with direction '\(direction ?? "nil")' must NEVER return long focus videos."
            )
        }
    }

    func testFallbackRecoveryOnSparseCatalogAndSlowNewReleasesLatencyBound() async throws {
        // 1. Slow /explore/new endpoint (900ms delay): direct & mood requests must NOT hang for old 1.5s timeout
        let slowFixture = DeterministicCatalogFixture(
            searchDelayMs: 5,
            relatedDelayMs: 5,
            newReleasesDelayMs: 900
        )
        let agent = LocalHeuristicAgent()
        let slowTools = await slowFixture.makeTools()
        let clock = ContinuousClock()

        let t0 = clock.now
        let directResp = try await agent.handleUserRequest(
            "play Instant Crush by Daft Punk",
            context: makeContext(),
            tools: slowTools
        )
        let directMs = Self.elapsedMilliseconds(since: t0, clock: clock)
        guard case .play(let directPlan) = directResp else { return XCTFail("Expected .play") }
        XCTAssertEqual(directPlan.tracks.first?.id, "ene-dp-ic")
        XCTAssertLessThan(directMs, 750.0, "Direct play must be bounded below the old 1.5s stall even when newReleases takes 900ms (actual: \(directMs)ms).")

        let t1 = clock.now
        let moodResp = try await agent.handleUserRequest(
            "Play upbeat disco house",
            context: makeContext(),
            tools: slowTools
        )
        let moodMs = Self.elapsedMilliseconds(since: t1, clock: clock)
        guard case .play(let moodPlan) = moodResp else { return XCTFail("Expected .play") }
        XCTAssertGreaterThanOrEqual(moodPlan.tracks.count, 6)
        XCTAssertLessThan(moodMs, 800.0, "Mood curation must stay bounded even when newReleases takes 900ms (actual: \(moodMs)ms).")

        // 2. Fallback recovery when direct query has zero hits in catalog -> still recovers playable tracks
        let normalFixture = DeterministicCatalogFixture()
        let normalTools = await normalFixture.makeTools()
        let unknownResp = try await agent.handleUserRequest(
            "play Nonexistent Obscure Synth Quartet",
            context: makeContext(timeOfDayLabel: "midday"),
            tools: normalTools
        )
        guard case .play(let fallbackPlan) = unknownResp else { return XCTFail("Expected fallback .play") }
        XCTAssertFalse(fallbackPlan.tracks.isEmpty, "Unrecognized direct query should recover via fallback search instead of stalling empty.")
        XCTAssertFalse(fallbackPlan.tracks.contains(where: Self.isLongOrMixSpam))
    }
}
