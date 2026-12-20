import Foundation
import FoundationModels

// MARK: - Strongly Typed @Generable Output for Apple FoundationModels

@Generable
enum GeneratedMood: String {
    case serene
    case twilight
    case golden
    case focus
    case upbeat

    var moodVibe: MoodVibe {
        switch self {
        case .serene: .serene
        case .twilight: .twilight
        case .golden: .golden
        case .focus: .focus
        case .upbeat: .upbeat
        }
    }
}

@Generable
enum GeneratedAction: String {
    case play
    case queue
    case pause
    case resume
    case say
}

@Generable
struct OnDeviceCuratedSet {
    @Guide(description: "2 to 3 real music artist or song search queries matching the user's current vibe and direction (e.g. 'Khruangbin', 'Daft Punk Instant Crush', 'Bonobo'). Never generic meditation words like 'textures', 'ambience', or '432hz'.")
    var searchQueries: [String]

    @Guide(description: "1 to 2 fresh adjacent-scene artists or new release queries NOT in recently played artists, to explore beyond the listener's bubble.")
    var discoveryQueries: [String]

    @Guide(description: "One brief, natural DJ sentence (under 16 words) describing the vibe, never cheesy.")
    var spokenLine: String

    @Guide(description: "Overall visual mood preset.")
    var mood: GeneratedMood

    @Guide(description: "Action to take.")
    var action: GeneratedAction

    @Guide(description: "Optional durable taste note if the user stated a preference or ban, otherwise empty.")
    var tasteNoteToSave: String

    @Guide(description: "True only if tasteNoteToSave is an artist or style the user wants avoided.")
    var isBan: Bool
}

// MARK: - Shared Multi-Source Retrieval Helpers

private struct SearchBatchSpec: Sendable {
    let query: String
    let limit: Int
    let source: CandidateSource
    let tasteProximity: Double
    /// When set to `currentYear`, only tracks with `releaseYear == nil || releaseYear >= currentYear - 1`
    /// receive `.freshRelease`; older catalog hits are downgraded to `.discoveryBridge` (proximity 0.65).
    let freshReleaseCutoffYear: Int?

    init(
        query: String,
        limit: Int,
        source: CandidateSource,
        tasteProximity: Double,
        freshReleaseCutoffYear: Int? = nil
    ) {
        self.query = query
        self.limit = limit
        self.source = source
        self.tasteProximity = tasteProximity
        self.freshReleaseCutoffYear = freshReleaseCutoffYear
    }
}

private struct CollectedRetrieval: Sendable {
    var candidates: [CandidateTrack]
    var rawFreshReleases: [Track]
    var directTopMatch: Track?
}

private enum RetrievalBatch: Sendable {
    case directAndGraph(topMatch: Track?, candidates: [CandidateTrack])
    case candidates([CandidateTrack])
    case rawFreshReleases([Track])
}

private func fetchTwoHopCandidates(
    from seed: Track,
    isDirectSeed: Bool,
    tools: DJTools
) async -> [CandidateTrack] {
    var result: [CandidateTrack] = []
    let hop1 = (try? await tools.fetchRelated(seed, 6)) ?? []
    let seedArtist = seed.primaryArtistNormalized
    let sameArtistProximity = isDirectSeed ? 0.85 : 0.78
    let diffArtistProximity = isDirectSeed ? 0.85 : 0.82

    for track in hop1 {
        let sameArtist = !seedArtist.isEmpty && track.primaryArtistNormalized == seedArtist
        result.append(CandidateTrack(
            track: track,
            source: sameArtist ? .core : .discoveryTwoHop,
            tasteProximity: sameArtist ? sameArtistProximity : diffArtistProximity
        ))
    }

    if let bridge = hop1.first(where: { $0.primaryArtistNormalized != seedArtist }) {
        let hop2 = (try? await tools.fetchRelated(bridge, 6)) ?? []
        for track in hop2 {
            result.append(CandidateTrack(
                track: track,
                source: .discoveryTwoHop,
                tasteProximity: 0.72
            ))
        }
    }

    return result
}

private func fetchBoundedNewReleases(
    tools: DJTools,
    limit: Int = 10,
    timeoutSeconds: Double = 1.5
) async -> [Track] {
    await withTaskGroup(of: [Track]?.self) { group in
        group.addTask {
            (try? await tools.fetchNewReleases(limit)) ?? []
        }
        group.addTask {
            try? await Task.sleep(for: .seconds(timeoutSeconds))
            return nil
        }
        let result: [Track]
        if let first = await group.next(), let tracks = first {
            result = tracks
        } else {
            result = []
        }
        group.cancelAll()
        return result
    }
}

private func prefetchSeedGraphIfNeeded(
    shouldPrefetch: Bool,
    seed: Track?,
    tools: DJTools
) async -> [CandidateTrack]? {
    guard shouldPrefetch else { return nil }
    guard let seed else { return [] }
    return await fetchTwoHopCandidates(from: seed, isDirectSeed: false, tools: tools)
}

private func contextSeedTrack(for context: DJContext, reason: SetPlanReason) -> Track? {
    if case .earlySkip(let skipped) = reason {
        let skippedArtist = (skipped ?? context.currentTrack)?.primaryArtistNormalized
        return (context.taste.likedTracks + context.taste.recentTracks).first { track in
            track.id != skipped?.id
                && track.id != context.currentTrack?.id
                && (skippedArtist == nil || track.primaryArtistNormalized != skippedArtist)
        }
    }
    return context.currentTrack ?? context.taste.likedTracks.first ?? context.taste.recentTracks.first
}

private func collectSearchBatches(
    directQuery: String? = nil,
    specs: [SearchBatchSpec],
    twoHopSeed: Track? = nil,
    fetchFreshReleasesLimit: Int? = nil,
    freshReleaseTimeoutSeconds: Double = 1.5,
    tools: DJTools
) async -> CollectedRetrieval {
    let cleanDirect = directQuery?.trimmingCharacters(in: .whitespacesAndNewlines)
    let hasDirect = !(cleanDirect?.isEmpty ?? true)

    let ordered: [(Int, RetrievalBatch)] = await withTaskGroup(of: (Int, RetrievalBatch).self) { group in
        if hasDirect, let query = cleanDirect {
            group.addTask {
                var batch: [CandidateTrack] = []
                let hits = (try? await tools.searchCatalog(query, 5)) ?? []
                let topMatch = hits.first
                if let topMatch {
                    batch.append(CandidateTrack(
                        track: topMatch,
                        source: .core,
                        tasteProximity: 1.0,
                        isDirectRequest: true
                    ))
                    for hit in hits.dropFirst() {
                        batch.append(CandidateTrack(
                            track: hit,
                            source: .core,
                            tasteProximity: 0.85
                        ))
                    }
                }
                if let seed = topMatch ?? twoHopSeed {
                    let twoHop = await fetchTwoHopCandidates(
                        from: seed,
                        isDirectSeed: topMatch != nil,
                        tools: tools
                    )
                    batch.append(contentsOf: twoHop)
                }
                return (0, .directAndGraph(topMatch: topMatch, candidates: batch))
            }
        } else if let seed = twoHopSeed {
            group.addTask {
                let twoHop = await fetchTwoHopCandidates(from: seed, isDirectSeed: false, tools: tools)
                return (0, .candidates(twoHop))
            }
        }

        for (idx, spec) in specs.enumerated() {
            group.addTask {
                let hits = (try? await tools.searchCatalog(spec.query, spec.limit)) ?? []
                let tagged = hits.map { track -> CandidateTrack in
                    if let cutoffYear = spec.freshReleaseCutoffYear {
                        let isActuallyFresh = track.releaseYear.map { $0 >= cutoffYear - 1 } ?? true
                        if isActuallyFresh {
                            return CandidateTrack(
                                track: track,
                                source: .freshRelease,
                                tasteProximity: spec.tasteProximity
                            )
                        } else {
                            return CandidateTrack(
                                track: track,
                                source: .discoveryBridge,
                                tasteProximity: 0.65
                            )
                        }
                    }
                    return CandidateTrack(
                        track: track,
                        source: spec.source,
                        tasteProximity: spec.tasteProximity
                    )
                }
                return (10 + idx, .candidates(tagged))
            }
        }

        if let freshLimit = fetchFreshReleasesLimit {
            group.addTask {
                let releases = await fetchBoundedNewReleases(
                    tools: tools,
                    limit: freshLimit,
                    timeoutSeconds: freshReleaseTimeoutSeconds
                )
                return (1000, .rawFreshReleases(releases))
            }
        }

        var results: [(Int, RetrievalBatch)] = []
        for await item in group {
            results.append(item)
        }
        return results.sorted { $0.0 < $1.0 }
    }

    var candidates: [CandidateTrack] = []
    var rawFreshReleases: [Track] = []
    var directTopMatch: Track?

    for (_, batch) in ordered {
        switch batch {
        case .directAndGraph(let topMatch, let items):
            directTopMatch = topMatch
            candidates.append(contentsOf: items)
        case .candidates(let items):
            candidates.append(contentsOf: items)
        case .rawFreshReleases(let tracks):
            rawFreshReleases.append(contentsOf: tracks)
        }
    }

    return CollectedRetrieval(
        candidates: candidates,
        rawFreshReleases: rawFreshReleases,
        directTopMatch: directTopMatch
    )
}

private func relatedArtistNames(from candidates: [CandidateTrack]) -> Set<String> {
    Set(
        candidates
            .filter { $0.source != .freshRelease }
            .map(\.track.primaryArtistNormalized)
            .filter { !$0.isEmpty }
    )
}

/// Native iOS 26/27 on-device AI agent powered by Apple `FoundationModels`.
final class OnDeviceFoundationAgent: AgentEngine, @unchecked Sendable {
    static var isSystemModelAvailable: Bool {
        SystemLanguageModel.default.isAvailable
    }

    func planNextSet(reason: SetPlanReason, context: DJContext, tools: DJTools) async throws -> DJPlan {
        guard SystemLanguageModel.default.isAvailable else {
            throw MaiError.onDeviceModelUnavailable("Apple Intelligence isn't available on this device.")
        }

        let reasonLine: String
        switch reason {
        case .autonomous:
            reasonLine = "Curate a real 8-track music arc for \(context.timeOfDayLabel) using real artists or songs, balancing familiar taste anchors with fresh discovery."
        case .earlySkip(let skipped):
            reasonLine = "The listener skipped \"\(skipped?.summaryLine ?? "the last track")\" early. Pivot cleanly to different real artists."
        case .refill:
            reasonLine = "Seamlessly continue the set with fresh tracks by real artists matching the current arc."
        case .discoverFresh:
            reasonLine = "Explore fresh, newly released music and adjacent artists close to the listener's taste."
        }

        let prompt = """
        \(reasonLine)
        Currently playing: \(context.currentTrack?.summaryLine ?? "nothing").
        Recent queue: \(context.recentQueueHistory.prefix(4).map(\.summaryLine).joined(separator: "; ")).
        Active direction: \(context.activeDirection ?? "tasteful indie, electronic, soul, or alternative matching the time of day").
        \(Self.contextSignalsPrompt(for: context))
        Recent listens: \(context.taste.recentTracks.prefix(6).map(\.summaryLine).joined(separator: "; ")).
        Liked anchors: \(context.taste.likedTracks.prefix(6).map(\.summaryLine).joined(separator: "; ")).
        Loved: \(context.taste.recentlyLoved.prefix(5).joined(separator: "; ")).
        Taste notes: \(context.taste.preferenceNotes.prefix(6).joined(separator: "; ")).
        Avoid / banned: \(context.taste.bannedArtists.prefix(6).joined(separator: "; ")).
        Recently skipped: \(context.taste.recentlySkipped.prefix(4).joined(separator: "; ")).
        """

        let shouldPrefetchSeedGraph: Bool
        switch reason {
        case .autonomous, .refill, .discoverFresh:
            shouldPrefetchSeedGraph = true
        case .earlySkip:
            shouldPrefetchSeedGraph = false
        }
        let prefetchSeed = shouldPrefetchSeedGraph ? contextSeedTrack(for: context, reason: reason) : nil

        // Overlap optional explore + 2-hop graph I/O with on-device 3B model inference
        async let prefetchedNewReleases = fetchBoundedNewReleases(tools: tools, limit: 10, timeoutSeconds: 1.5)
        async let prefetchedSeedGraph = prefetchSeedGraphIfNeeded(
            shouldPrefetch: shouldPrefetchSeedGraph,
            seed: prefetchSeed,
            tools: tools
        )

        let session = makeSession()
        let response = try await session.respond(to: prompt, generating: OnDeviceCuratedSet.self)
        let (newReleases, seedGraph) = await (prefetchedNewReleases, prefetchedSeedGraph)
        return await materializePlan(
            from: response.content,
            reason: reason,
            context: context,
            tools: tools,
            directUserQuery: nil,
            directionOverride: nil,
            prefetchedNewReleases: newReleases,
            prefetchedSeedGraph: seedGraph
        )
    }

    func handleUserRequest(_ utterance: String, context: DJContext, tools: DJTools) async throws -> DJResponseKind {
        guard SystemLanguageModel.default.isAvailable else {
            throw MaiError.onDeviceModelUnavailable("Apple Intelligence isn't available on this device.")
        }

        let isDiscovery = DJPromptHelpers.isDiscoveryRequest(utterance)
        let directQuery = isDiscovery ? nil : Self.extractDirectQuery(from: utterance)
        let requestReason: SetPlanReason = isDiscovery ? .discoverFresh : .autonomous
        let shouldPrefetchSeedGraph = isDiscovery || directQuery == nil
        let prefetchSeed = shouldPrefetchSeedGraph ? contextSeedTrack(for: context, reason: requestReason) : nil

        let prompt = """
        Listener said: "\(utterance)"
        Currently playing: \(context.currentTrack?.summaryLine ?? "nothing").
        Time of day: \(context.timeOfDayLabel).
        \(Self.contextSignalsPrompt(for: context))
        Taste notes: \(context.taste.preferenceNotes.prefix(6).joined(separator: "; ")).
        Avoid / banned: \(context.taste.bannedArtists.prefix(6).joined(separator: "; ")).
        Choose the right action. If they asked for a specific song, artist, album, or genre, include that exact artist/song name in searchQueries. Always suggest 1 to 2 fresh adjacent-scene artists in discoveryQueries.
        """

        async let prefetchedNewReleases = fetchBoundedNewReleases(tools: tools, limit: 10, timeoutSeconds: 1.5)
        async let prefetchedSeedGraph = prefetchSeedGraphIfNeeded(
            shouldPrefetch: shouldPrefetchSeedGraph,
            seed: prefetchSeed,
            tools: tools
        )

        let session = makeSession()
        let response = try await session.respond(to: prompt, generating: OnDeviceCuratedSet.self)
        let out = response.content

        let note = out.tasteNoteToSave.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty {
            await tools.saveTasteNote(note, out.isBan)
        }

        let spoken = out.spokenLine.trimmingCharacters(in: .whitespacesAndNewlines)
        switch out.action {
        case .pause:
            return .pause(spoken: spoken.isEmpty ? nil : spoken)
        case .resume:
            return .resume(spoken: spoken.isEmpty ? nil : spoken)
        case .say:
            return .say(spoken.isEmpty ? "Right here with you." : spoken)
        case .queue:
            let (newReleases, seedGraph) = await (prefetchedNewReleases, prefetchedSeedGraph)
            let plan = await materializePlan(
                from: out,
                reason: requestReason,
                context: context,
                tools: tools,
                directUserQuery: directQuery,
                directionOverride: utterance,
                prefetchedNewReleases: newReleases,
                prefetchedSeedGraph: seedGraph
            )
            return .queue(plan)
        case .play:
            let (newReleases, seedGraph) = await (prefetchedNewReleases, prefetchedSeedGraph)
            let plan = await materializePlan(
                from: out,
                reason: requestReason,
                context: context,
                tools: tools,
                directUserQuery: directQuery,
                directionOverride: utterance,
                prefetchedNewReleases: newReleases,
                prefetchedSeedGraph: seedGraph
            )
            return .play(plan)
        }
    }

    /// Extracts a clean catalog query when the user explicitly requests a song, artist, or genre
    /// (e.g. "play instant crush by daft punk" -> "instant crush daft punk").
    static func extractDirectQuery(from utterance: String) -> String? {
        var text = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        let prefixes = [
            #"^(?:hey\s+mai[,\s]+)?"#,
            #"^(?:can\s+you\s+|please\s+|could\s+you\s+)?"#,
            #"^(?:play\s+some|play\s+me|play|put\s+on|queue\s+up|queue|listen\s+to|switch\s+to|change\s+to|spin\s+some|spin)\s+"#
        ]
        for pattern in prefixes {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(location: 0, length: (text as NSString).length)
                text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
            }
        }

        // Convert "instant crush by daft punk" -> "instant crush daft punk" for cleaner catalog search
        if let byRegex = try? NSRegularExpression(pattern: #"\s+by\s+"#, options: [.caseInsensitive]) {
            let range = NSRange(location: 0, length: (text as NSString).length)
            text = byRegex.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
        }

        text = text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        return text.count >= 2 ? text : nil
    }

    private func makeSession() -> LanguageModelSession {
        LanguageModelSession(
            model: .default,
            tools: [],
            instructions: """
            You are Mai, a warm, deeply tasteful personal music selector (like a great human radio DJ).
            For searchQueries, ALWAYS output 2 to 3 real recording artists, real songs, or crisp genre + artist queries (e.g. "Khruangbin", "Parcels", "Daft Punk Instant Crush", "Nujabes", "Men I Trust", "Bonobo", "Kaytranada").
            For discoveryQueries, ALWAYS output 1 to 2 fresh adjacent-scene artists or recent release queries NOT in recently played or overplayed artists, to explore beyond the listener's bubble.
            NEVER output vague meditation/stock-audio phrases like "morning textures", "soft ambience", "harmonic exploration", or "432hz".
            Adapt tempo, texture, and vocal density to the listener's multimodal context, exploration temperature, stagnation cues, and instrumental context.
            Keep spokenLine to 1 crisp, natural sentence—calm, effortless, never cheesy radio clichés.
            """
        )
    }

    private static func contextSignalsPrompt(for context: DJContext) -> String {
        let explorationPct = Int((context.taste.explorationTemperature * 100).rounded())
        let overplayed = DJPromptHelpers.overplayedArtistsSummary(from: context.taste)

        var lines: [String] = [
            "Listening context: \(context.multimodal.promptSummary).",
            "Exploration temperature: \(explorationPct)%."
        ]
        if context.taste.isStagnating {
            lines.append("STAGNATION DETECTED: pivot boldly to a fresh adjacent scene!")
        }
        if !overplayed.isEmpty {
            lines.append("Overplayed artists to avoid: \(overplayed).")
        }
        if let wasInstrumental = context.lastTrackWasInstrumental {
            lines.append(
                wasInstrumental
                    ? "Last track was instrumental (spacious flow, lower vocal clutter when fitting)."
                    : "Last track had vocals."
            )
        }
        return lines.joined(separator: "\n")
    }

    private func materializePlan(
        from output: OnDeviceCuratedSet,
        reason: SetPlanReason,
        context: DJContext,
        tools: DJTools,
        directUserQuery: String?,
        directionOverride: String?,
        prefetchedNewReleases: [Track],
        prefetchedSeedGraph: [CandidateTrack]?
    ) async -> DJPlan {
        let cleanDirectQuery = directUserQuery?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasDirectQuery = !(cleanDirectQuery?.isEmpty ?? true)

        let modelCoreQueries = output.searchQueries
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !Self.isGenericMeditationQuery($0) }
        let fallbackSeeds = Self.curatedRealArtists(for: context.timeOfDayLabel)
        let coreQueries = Array((modelCoreQueries.isEmpty ? fallbackSeeds : modelCoreQueries).prefix(3))

        let discoveryQueries = Array(
            output.discoveryQueries
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && !Self.isGenericMeditationQuery($0) }
                .prefix(2)
        )

        let sceneSeed: String? = [
            discoveryQueries.first,
            modelCoreQueries.first,
            context.activeDirection?.trimmingCharacters(in: .whitespacesAndNewlines),
            fallbackSeeds.first
        ]
        .compactMap { $0 }
        .first { !$0.isEmpty }

        let contextSeed = contextSeedTrack(for: context, reason: reason)
        let currentYear = Calendar.current.component(.year, from: Date())
        let spoken = output.spokenLine.trimmingCharacters(in: .whitespacesAndNewlines)
        let moodVibe = output.mood.moodVibe

        var specs: [SearchBatchSpec] = []
        for query in coreQueries {
            specs.append(SearchBatchSpec(query: query, limit: 4, source: .core, tasteProximity: 0.80))
        }
        for query in discoveryQueries {
            specs.append(SearchBatchSpec(query: query, limit: 4, source: .discoveryBridge, tasteProximity: 0.75))
        }
        if let seedText = sceneSeed {
            specs.append(SearchBatchSpec(
                query: "\(seedText) new release \(currentYear)",
                limit: 4,
                source: .freshRelease,
                tasteProximity: 0.78,
                freshReleaseCutoffYear: currentYear
            ))
        }

        let collected = await collectSearchBatches(
            directQuery: hasDirectQuery ? cleanDirectQuery : nil,
            specs: specs,
            twoHopSeed: (hasDirectQuery || prefetchedSeedGraph == nil) ? contextSeed : nil,
            fetchFreshReleasesLimit: nil,
            tools: tools
        )

        var candidates = collected.candidates
        if let prefetchedSeedGraph {
            candidates.append(contentsOf: prefetchedSeedGraph)
        }

        // Cold-start safety: if neither direct request nor context had a seed, walk 2 hops from top core candidate
        if !hasDirectQuery, contextSeed == nil,
           let firstCore = candidates.first(where: { $0.source == .core })?.track {
            let twoHop = await fetchTwoHopCandidates(from: firstCore, isDirectSeed: false, tools: tools)
            candidates.append(contentsOf: twoHop)
        }

        // Score global new releases dynamically against taste affinities & discovered related artists
        candidates.append(contentsOf: DJPromptHelpers.scoreFreshReleases(
            prefetchedNewReleases,
            context: context,
            reason: reason,
            relatedArtists: relatedArtistNames(from: candidates)
        ))

        // Final safety floor via reliable real artist query if all sources returned empty
        if candidates.isEmpty {
            let backup = fallbackSeeds.first ?? "Khruangbin"
            let hits = (try? await tools.searchCatalog(backup, 6)) ?? []
            candidates.append(contentsOf: hits.map {
                CandidateTrack(track: $0, source: .core, tasteProximity: 0.70)
            })
        }

        let ranked = DJCandidateRanker.rankAndMix(
            candidates: candidates,
            context: context,
            reason: reason,
            targetCount: 8,
            pinDirectRequestFirst: directUserQuery != nil
        )

        return DJPlan(
            tracks: ranked.tracks,
            spokenIntro: spoken.isEmpty ? nil : spoken,
            mood: moodVibe,
            updatedDirection: directionOverride ?? context.activeDirection,
            discoveryTrackIDs: ranked.discoveryTrackIDs,
            directRequestTrackID: hasDirectQuery ? collected.directTopMatch?.id : nil
        )
    }

    private static func isGenericMeditationQuery(_ query: String) -> Bool {
        let lower = query.lowercased()
        let spamTerms = ["textures", "harmonic exploration", "432hz", "binaural", "theta wave", "reverb exploration", "echo sequences", "gentle synth ambience"]
        return spamTerms.contains { lower.contains($0) }
    }

    private static func curatedRealArtists(for timeOfDay: String) -> [String] {
        switch timeOfDay {
        case "morning": ["Khruangbin", "Men I Trust", "Leon Bridges", "Parcels"]
        case "midday": ["Tycho", "Bonobo", "Four Tet", "Floating Points"]
        case "late afternoon": ["Kaytranada", "Tame Impala", "Jungle", "Anderson .Paak"]
        case "evening": ["Frank Ocean", "Air", "Sade", "James Blake"]
        default: ["Nujabes", "Burial", "Massive Attack", "Four Tet"]
        }
    }
}

/// Fast local fallback when Apple Intelligence isn't provisioned and no cloud API key is set.
final class LocalHeuristicAgent: AgentEngine, @unchecked Sendable {
    func planNextSet(reason: SetPlanReason, context: DJContext, tools: DJTools) async throws -> DJPlan {
        let currentYear = Calendar.current.component(.year, from: Date())
        let primaryQuery: String
        let bridgeQuery: String
        let line: String
        let primarySource: CandidateSource

        switch reason {
        case .earlySkip:
            primaryQuery = tasteSeedQuery(for: context, reason: reason)
            bridgeQuery = freshAdjacentArtist(for: context, excluding: primaryQuery)
            line = "Shifting the feel."
            primarySource = .core
        case .discoverFresh:
            let base = tasteSeedQuery(for: context, reason: reason)
            primaryQuery = "\(base) new release \(currentYear)"
            bridgeQuery = freshAdjacentArtist(for: context, excluding: base)
            line = "Pulling in fresh sounds nearby."
            primarySource = .freshRelease
        case .autonomous, .refill:
            if context.taste.isStagnating {
                primaryQuery = freshAdjacentArtist(for: context, excluding: context.currentTrack?.artist)
                bridgeQuery = tasteSeedQuery(for: context, reason: reason)
                line = "Opening up a fresh lane for the \(context.timeOfDayLabel)."
            } else {
                primaryQuery = tasteSeedQuery(for: context, reason: reason)
                bridgeQuery = freshAdjacentArtist(for: context, excluding: primaryQuery)
                line = "Easing into the \(context.timeOfDayLabel)."
            }
            primarySource = .core
        }

        let contextSeed = contextSeedTrack(for: context, reason: reason)
        let specs: [SearchBatchSpec] = [
            SearchBatchSpec(
                query: primaryQuery,
                limit: 6,
                source: primarySource,
                tasteProximity: 0.80,
                freshReleaseCutoffYear: primarySource == .freshRelease ? currentYear : nil
            ),
            SearchBatchSpec(
                query: bridgeQuery,
                limit: 4,
                source: .discoveryBridge,
                tasteProximity: 0.75
            )
        ]

        let collected = await collectSearchBatches(
            specs: specs,
            twoHopSeed: contextSeed,
            fetchFreshReleasesLimit: 8,
            freshReleaseTimeoutSeconds: 1.5,
            tools: tools
        )

        var candidates = collected.candidates

        // Cold-start 2-hop when context had no seed
        if contextSeed == nil, let firstCore = candidates.first?.track {
            let twoHop = await fetchTwoHopCandidates(from: firstCore, isDirectSeed: false, tools: tools)
            candidates.append(contentsOf: twoHop)
        }

        candidates.append(contentsOf: DJPromptHelpers.scoreFreshReleases(
            collected.rawFreshReleases,
            context: context,
            reason: reason,
            relatedArtists: relatedArtistNames(from: candidates)
        ))

        if candidates.isEmpty, let seed = context.taste.likedTracks.first ?? context.taste.recentTracks.first {
            let related = (try? await tools.fetchRelated(seed, 6)) ?? [seed]
            candidates = related.map {
                CandidateTrack(track: $0, source: .core, tasteProximity: 0.70)
            }
        }

        let ranked = DJCandidateRanker.rankAndMix(
            candidates: candidates,
            context: context,
            reason: reason,
            targetCount: 8,
            pinDirectRequestFirst: false
        )

        return DJPlan(
            tracks: ranked.tracks,
            spokenIntro: line,
            mood: mood(for: primaryQuery, activity: context.multimodal.activity),
            updatedDirection: context.activeDirection,
            discoveryTrackIDs: ranked.discoveryTrackIDs
        )
    }

    func handleUserRequest(_ utterance: String, context: DJContext, tools: DJTools) async throws -> DJResponseKind {
        let lower = utterance.lowercased()
        if lower.contains("pause") || lower == "stop" {
            return .pause(spoken: "Pausing right here.")
        }
        if lower.contains("resume") || lower == "continue" || lower == "play" {
            return .resume(spoken: "Bringing it back.")
        }
        if let cleanedTarget = Self.extractBanTarget(from: utterance, currentTrack: context.currentTrack) {
            await tools.saveTasteNote(cleanedTarget, true)
            var updatedContext = context
            if !updatedContext.taste.bannedArtists.contains(where: { $0.caseInsensitiveCompare(cleanedTarget) == .orderedSame }) {
                updatedContext.taste.bannedArtists.append(cleanedTarget)
            }
            let plan = try await planNextSet(reason: .earlySkip(context.currentTrack), context: updatedContext, tools: tools)
            return .play(DJPlan(
                tracks: plan.tracks,
                spokenIntro: "Noted—moving away from \(cleanedTarget).",
                mood: plan.mood,
                updatedDirection: plan.updatedDirection,
                discoveryTrackIDs: plan.discoveryTrackIDs
            ))
        }
        if lower.contains("remember") || lower.contains("always") || lower.contains("love") {
            await tools.saveTasteNote(utterance, false)
        }
        if DJPromptHelpers.isDiscoveryRequest(utterance) {
            let plan = try await planNextSet(reason: .discoverFresh, context: context, tools: tools)
            return .play(plan)
        }

        let cleaned = OnDeviceFoundationAgent.extractDirectQuery(from: utterance) ?? utterance
        let contextSeed = context.currentTrack ?? context.taste.likedTracks.first ?? context.taste.recentTracks.first
        let collected = await collectSearchBatches(
            directQuery: cleaned,
            specs: [],
            twoHopSeed: contextSeed,
            fetchFreshReleasesLimit: 8,
            freshReleaseTimeoutSeconds: 1.5,
            tools: tools
        )

        var candidates = collected.candidates
        candidates.append(contentsOf: DJPromptHelpers.scoreFreshReleases(
            collected.rawFreshReleases,
            context: context,
            reason: .autonomous,
            relatedArtists: relatedArtistNames(from: candidates)
        ))

        let ranked = DJCandidateRanker.rankAndMix(
            candidates: candidates,
            context: context,
            reason: .autonomous,
            targetCount: 8,
            pinDirectRequestFirst: collected.directTopMatch != nil
        )

        return .play(DJPlan(
            tracks: ranked.tracks,
            spokenIntro: "Got it. Shifting there now.",
            mood: mood(for: utterance, activity: context.multimodal.activity),
            updatedDirection: utterance,
            discoveryTrackIDs: ranked.discoveryTrackIDs,
            directRequestTrackID: collected.directTopMatch?.id
        ))
    }

    static func extractBanTarget(from utterance: String, currentTrack: Track? = nil) -> String? {
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let pattern = #"\b(?:never\s+play|don't\s+play|dont\s+play|do\s+not\s+play|ban)\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = trimmed as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: trimmed, range: fullRange),
              match.numberOfRanges >= 2,
              match.range(at: 1).location != NSNotFound else {
            return nil
        }
        var target = ns.substring(with: match.range(at: 1))
        if let suffixRegex = try? NSRegularExpression(pattern: #"\s+(?:anymore|again|ever)$"#, options: [.caseInsensitive]) {
            let range = NSRange(location: 0, length: (target as NSString).length)
            target = suffixRegex.stringByReplacingMatches(in: target, range: range, withTemplate: "")
        }
        target = target.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        let lowerTarget = target.lowercased()
        if ["this", "this artist", "this song", "this track", "them"].contains(lowerTarget),
           let currentArtist = currentTrack?.artist.trimmingCharacters(in: .whitespacesAndNewlines),
           !currentArtist.isEmpty {
            return currentArtist
        }
        return target.count >= 2 ? target : nil
    }

    /// Seeds the core query from the listener's real direction/history/loved taste first,
    /// falling back to hardcoded curated artists ONLY on a true cold start.
    private func tasteSeedQuery(for context: DJContext, reason: SetPlanReason) -> String {
        let banned = context.taste.bannedArtists
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        var skippedArtists = Set<String>()
        for (artist, penalty) in context.taste.artistSkipPenalties where penalty > 0 {
            let norm = artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !norm.isEmpty { skippedArtists.insert(norm) }
        }
        let isEarlySkip: Bool
        if case .earlySkip(let skipped) = reason {
            isEarlySkip = true
            if let artist = skipped?.primaryArtistNormalized, !artist.isEmpty {
                skippedArtists.insert(artist)
            }
            if let artist = context.currentTrack?.primaryArtistNormalized, !artist.isEmpty {
                skippedArtists.insert(artist)
            }
        } else {
            isEarlySkip = false
        }
        for skippedLine in context.taste.recentlySkipped {
            if let sep = skippedLine.range(of: " — ") {
                let artistPart = String(skippedLine[sep.upperBound...])
                let primary = artistPart.split(separator: ",").first.map(String.init) ?? artistPart
                let norm = primary
                    .replacingOccurrences(of: "feat.", with: "", options: .caseInsensitive)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                if !norm.isEmpty { skippedArtists.insert(norm) }
            }
        }

        let overplayedArtists = Set(
            context.taste.recentPlayedArtistCounts
                .filter { $0.value >= 2 }
                .map { $0.key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )

        func isAvoided(_ raw: String, excludeOverplayed: Bool) -> Bool {
            let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !lower.isEmpty else { return true }
            if banned.contains(where: { lower.contains($0) }) { return true }
            if skippedArtists.contains(lower) { return true }
            if excludeOverplayed && overplayedArtists.contains(lower) { return true }
            return false
        }

        // 1. Active direction
        if !isEarlySkip,
           let dir = context.activeDirection?.trimmingCharacters(in: .whitespacesAndNewlines),
           !dir.isEmpty,
           !banned.contains(where: { dir.lowercased().contains($0) }) {
            return dir
        }

        // 2. Current track artist (when not pivoting away from it)
        if !isEarlySkip && !context.taste.isStagnating,
           let cur = context.currentTrack {
            let artist = cur.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            if !isAvoided(cur.primaryArtistNormalized, excludeOverplayed: true), !artist.isEmpty {
                return artist
            }
        }

        // 3. Top loved artist in artistLoveAffinities (excluding overplayed/skipped/banned)
        let lovedRanked = context.taste.artistLoveAffinities
            .filter { $0.value > 0 }
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
        if let topLoved = lovedRanked.first(where: { !isAvoided($0.key, excludeOverplayed: true) }) {
            return topLoved.key
        }

        // 4. Liked or recent library tracks before falling back to cold-start defaults
        for track in context.taste.likedTracks + context.taste.recentTracks {
            if !isAvoided(track.primaryArtistNormalized, excludeOverplayed: true) {
                let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
                if !artist.isEmpty { return artist }
            }
        }

        // 5. Relax overplayed exclusion on personal taste before cold-start fallback
        if let lovedFallback = lovedRanked.first(where: { !isAvoided($0.key, excludeOverplayed: false) }) {
            return lovedFallback.key
        }
        for track in context.taste.likedTracks + context.taste.recentTracks {
            if !isAvoided(track.primaryArtistNormalized, excludeOverplayed: false) {
                let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
                if !artist.isEmpty { return artist }
            }
        }

        // 6. True cold start ONLY
        if isEarlySkip {
            return freshAdjacentArtist(for: context, excluding: context.currentTrack?.artist)
        }
        return defaultQuery(for: context.timeOfDayLabel, activity: context.multimodal.activity)
    }

    private func defaultQuery(for timeOfDay: String, activity: MotionActivityKind) -> String {
        switch activity {
        case .running, .cycling:
            return "Kaytranada"
        case .walking:
            return "Parcels"
        default:
            break
        }
        switch timeOfDay {
        case "morning": return "Khruangbin"
        case "midday": return "Tycho"
        case "late afternoon": return "Kaytranada"
        case "evening": return "Frank Ocean"
        default: return "Nujabes"
        }
    }

    private func freshAdjacentArtist(for context: DJContext, excluding excluded: String?) -> String {
        let pool: [String]
        switch context.timeOfDayLabel {
        case "morning":
            pool = ["SAULT", "Little Simz", "Men I Trust", "Tom Misch", "L'Impératrice", "Cleo Sol"]
        case "midday":
            pool = ["Floating Points", "Caribou", "Bicep", "Four Tet", "Maribou State", "Kiasmos"]
        case "late afternoon":
            pool = ["Jungle", "Channel Tres", "Fred again..", "Anderson .Paak", "Blood Orange", "Toro y Moi"]
        case "evening":
            pool = ["BADBADNOTGOOD", "Sade", "Hiatus Kaiyote", "Sampha", "James Blake", "Air"]
        default:
            pool = ["Mount Kimbie", "Overmono", "Bonobo", "Burial", "Massive Attack", "Nujabes"]
        }

        let overplayed = Set(context.taste.recentPlayedArtistCounts.keys.map { $0.lowercased() })
        let banned = context.taste.bannedArtists.map { $0.lowercased() }
        let excludedLower = excluded?.lowercased()

        for candidate in pool {
            let lower = candidate.lowercased()
            if lower == excludedLower { continue }
            if overplayed.contains(lower) { continue }
            if banned.contains(where: { !$0.isEmpty && lower.contains($0) }) { continue }
            return candidate
        }
        return pool.first ?? "Floating Points"
    }

    private func mood(for text: String, activity: MotionActivityKind) -> MoodVibe {
        let l = text.lowercased()
        if l.contains("run") || l.contains("fast") || l.contains("energy") || l.contains("upbeat") || l.contains("daft") || l.contains("dance") {
            return .upbeat
        }
        if l.contains("warm") || l.contains("sunset") || l.contains("golden") || l.contains("vinyl") || l.contains("soul") {
            return .golden
        }
        if l.contains("night") || l.contains("dark") || l.contains("rain") || l.contains("sleep") || l.contains("midnight") {
            return .twilight
        }
        if l.contains("focus") || l.contains("work") || l.contains("study") || l.contains("minimal") || l.contains("tycho") {
            return .focus
        }
        if activity == .running || activity == .cycling {
            return .upbeat
        }
        return .serene
    }
}
