import Foundation
import FoundationModels
import Synchronization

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
}

private enum RetrievalBatch: Sendable {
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

/// “Daft Punk – Around the World” also finds everybody else who sings it.
private func theirs(_ hits: [Track], for query: String) -> [Track] {
    guard let artist = query.components(separatedBy: " – ").first, artist != query else { return hits }
    let own = hits.filter { $0.artist.components(separatedBy: ", ").contains { SongRequest.likeness($0, artist) >= 0.8 } }
    return own.isEmpty ? hits : own
}

private func collectSearchBatches(
    specs: [SearchBatchSpec],
    fetchFreshReleasesLimit: Int? = nil,
    freshReleaseTimeoutSeconds: Double = 1.5,
    tools: DJTools
) async -> CollectedRetrieval {
    let ordered: [(Int, RetrievalBatch)] = await withTaskGroup(of: (Int, RetrievalBatch).self) { group in
        for (idx, spec) in specs.enumerated() {
            group.addTask {
                let hits = theirs((try? await tools.searchCatalog(spec.query, spec.limit)) ?? [], for: spec.query)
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

    for (_, batch) in ordered {
        switch batch {
        case .candidates(let items):
            candidates.append(contentsOf: items)
        case .rawFreshReleases(let tracks):
            rawFreshReleases.append(contentsOf: tracks)
        }
    }

    return CollectedRetrieval(
        candidates: candidates,
        rawFreshReleases: rawFreshReleases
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

    /// Ready before the listener has finished talking. Used once, so one request
    /// can't color the next.
    private let listening = Mutex<LanguageModelSession?>(nil)
    private let dj = LocalHeuristicAgent()

    func prewarm() {
        guard Self.isSystemModelAvailable else { return }
        let session = Understanding.prepare()
        listening.withLock { $0 = session }
    }

    func planNextSet(reason: SetPlanReason, context: DJContext, tools: DJTools) async throws -> DJPlan {
        try await dj.planNextSet(reason: reason, context: context, tools: tools)
    }

    /// The model works out what was meant. The DJ, who knows real songs and what
    /// the listener likes, picks the music.
    func handleUserRequest(_ utterance: String, context: DJContext, tools: DJTools) async throws -> DJResponseKind {
        guard SystemLanguageModel.default.isAvailable else {
            throw MaiError.onDeviceModelUnavailable("Apple Intelligence isn't available on this device.")
        }
        let scene = FollowUp.Scene(playing: context.currentTrack,
                                   before: context.recentQueueHistory.first { $0.id != context.currentTrack?.id }, direction: context.direction)
        let ready = listening.withLock { session in
            defer { session = nil }
            return session
        }
        let understood = try await Understanding.of(utterance, after: context.conversation, in: scene, using: ready)
        let isQueue = understood.kind == .queue
        switch understood.kind {
        case .other(let followUp): return .followUp(followUp)
        case .pause: return .pause(spoken: nil)
        case .resume: return .resume(spoken: nil)
        case .answer: return .say(understood.request.isEmpty ? "I’m here. What would you like to hear?" : understood.request)
        case .play, .queue: break
        }
        guard let direction = understood.direction else {
            // A real artist or song, which the catalogue can find by name.
            if !isQueue { return .followUp(.request("play " + understood.request)) }
            return try await dj.handleUserRequest("queue " + understood.request, context: context, tools: tools)
        }
        if !isQueue { return .followUp(.steer(direction, change: nil)) }
        let artists = Crate.artists(for: direction) ?? direction.suggestions
        return .queue(await dj.planSet(for: direction, artists: artists, line: "", isQueue: true, context: context, tools: tools))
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

}

/// Fast local fallback when Apple Intelligence isn't provisioned and no cloud API key is set.
final class LocalHeuristicAgent: AgentEngine {
    private static let maxStandardTrackDurationSeconds: Double = 660.0 // 11 minutes
    private static let standardNewReleasesTimeoutSeconds: Double = 0.45
    private static let directNewReleasesTimeoutSeconds: Double = 0.35
    private static let discoverFreshNewReleasesTimeoutSeconds: Double = 0.75

    private struct MoodProfile: Sendable {
        let id: String
        let directionLabel: String
        let mood: MoodVibe
        let coreArtists: [String]
        let discoveryArtists: [String]
        let phrases: [(String, Int)]
        let keywords: [(String, Int)]
    }

    /// The named mixes already have an editorial selection of artists.
    static func preset(for direction: Direction) -> (mood: MoodVibe, artists: [String])? {
        guard let profile = moodProfiles.first(where: { $0.directionLabel.caseInsensitiveCompare(direction.text) == .orderedSame }) else { return nil }
        return (profile.mood, Array(profile.coreArtists.prefix(2)) + profile.discoveryArtists + profile.coreArtists.dropFirst(2))
    }

    /// These are search suggestions for an existing mix, never evidence of a recording's style.
    static func artistsForMix(named name: String) -> [String]? {
        moodProfiles.first { profile in
            profile.phrases.contains { $0.0.caseInsensitiveCompare(name) == .orderedSame }
        }?.coreArtists
    }

    /// Artists Mai suggests, which listeners then ask for by name.
    static var familiarArtists: [String] {
        moodProfiles.flatMap(\.coreArtists) + moodProfiles.flatMap(\.discoveryArtists)
    }

    struct ParsedQueueIntent: Sendable {
        let isQueue: Bool
        let innerUtterance: String
    }

    private enum DirectTarget: Sendable {
        case song(title: String, artist: String)
        case hyphenated(partA: String, partB: String)
        case artist(name: String)
        case freeform(query: String)
    }

    private struct ScoredDirectMatch: Sendable {
        let track: Track
        let score: Double
        let isStrongMatch: Bool
    }

    private static let moodProfiles: [MoodProfile] = [
        MoodProfile(
            id: "deep_focus_electronic",
            directionLabel: "Instrumental electronic focus",
            mood: .focus,
            coreArtists: ["Tycho", "Bonobo", "Floating Points", "Rival Consoles", "Kiasmos", "Four Tet"],
            discoveryArtists: ["Nils Frahm", "Max Cooper", "Christian Löffler", "Jon Hopkins", "Boards of Canada", "Olafur Arnalds"],
            phrases: [
                ("deep focus", 6),
                ("instrumental electronic", 6),
                ("for focus", 5),
                ("for studying", 5),
                ("for study", 5),
                ("for coding", 5),
                ("for work", 4),
                ("study music", 5),
                ("focus music", 5),
                ("less vocals", 4),
                ("no vocals", 4)
            ],
            keywords: [
                ("focus", 3),
                ("instrumental", 3),
                ("electronic", 2),
                ("study", 3),
                ("studying", 3),
                ("coding", 3),
                ("concentration", 3),
                ("work", 2),
                ("minimal", 2)
            ]
        ),
        MoodProfile(
            id: "mellow_acoustic_soul",
            directionLabel: "Mellow acoustic soul",
            mood: .golden,
            coreArtists: ["Leon Bridges", "Michael Kiwanuka", "Khruangbin", "Cleo Sol", "Lianne La Havas", "Bill Withers"],
            discoveryArtists: ["SAULT", "Yebba", "Tom Misch", "Men I Trust", "Nick Hakim", "Olivia Dean"],
            phrases: [
                ("mellow acoustic soul", 7),
                ("acoustic soul", 6),
                ("mellow acoustic", 5),
                ("warm soul", 5),
                ("neo soul", 5),
                ("sunday morning", 5),
                ("warm vinyl", 4),
                ("acoustic chill", 4)
            ],
            keywords: [
                ("mellow", 3),
                ("acoustic", 3),
                ("soul", 2),
                ("unplugged", 3),
                ("warm", 2),
                ("warmer", 3),
                ("cozy", 3),
                ("golden", 2),
                ("vinyl", 2)
            ]
        ),
        MoodProfile(
            id: "upbeat_disco_house",
            directionLabel: "Upbeat disco house",
            mood: .upbeat,
            coreArtists: ["Parcels", "L'Impératrice", "Daft Punk", "Jungle", "Purple Disco Machine", "Kaytranada"],
            discoveryArtists: ["Folamour", "Channel Tres", "Disclosure", "Fred again..", "Roosevelt", "SG Lewis"],
            phrases: [
                ("upbeat disco house", 7),
                ("disco house", 6),
                ("upbeat disco", 5),
                ("french house", 5),
                ("french touch", 5),
                ("nu disco", 5),
                ("high energy", 5),
                ("more upbeat", 5),
                ("for running", 5),
                ("for workout", 5)
            ],
            keywords: [
                ("upbeat", 3),
                ("disco", 3),
                ("house", 2),
                ("dance", 3),
                ("energetic", 3),
                ("energy", 3),
                ("workout", 3),
                ("running", 3),
                ("gym", 3),
                ("party", 3),
                ("fast", 2),
                ("faster", 3)
            ]
        ),
        MoodProfile(
            id: "late_night_downtempo",
            directionLabel: "Late-night downtempo",
            mood: .twilight,
            coreArtists: ["Nujabes", "James Blake", "Air", "Massive Attack", "Burial", "Frank Ocean"],
            discoveryArtists: ["Sampha", "Mount Kimbie", "Overmono", "Zero 7", "Portishead", "Little Dragon"],
            phrases: [
                ("late night", 9),
                ("after hours", 5),
                ("trip hop", 5),
                ("rainy evening", 5),
                ("dark electronic", 5),
                ("night drive", 5)
            ],
            keywords: [
                ("midnight", 3),
                ("twilight", 3),
                ("rainy", 3),
                ("rain", 2),
                ("moody", 3),
                ("dark", 2),
                ("darker", 3),
                ("downtempo", 3),
                ("nocturnal", 3)
            ]
        ),
        MoodProfile(
            id: "calm_ambient_chill",
            directionLabel: "Calm ambient & chill",
            mood: .serene,
            coreArtists: ["Men I Trust", "Air", "Tycho", "Khruangbin", "Brian Eno", "Sade"],
            discoveryArtists: ["Maribou State", "Cigarettes After Sex", "Beach House", "Nils Frahm", "Helios", "Washed Out"],
            phrases: [
                ("slow down", 5),
                ("wind down", 5),
                ("something calmer", 5),
                ("something chill", 5),
                ("ambient piano", 5),
                ("chill vibes", 4)
            ],
            keywords: [
                ("chill", 3),
                ("calm", 3),
                ("calmer", 3),
                ("relax", 3),
                ("relaxing", 3),
                ("relaxed", 3),
                ("serene", 3),
                ("peaceful", 3),
                ("ambient", 3),
                ("sleep", 3),
                ("sleepy", 3),
                ("soft", 2),
                ("gentle", 2),
                ("quieter", 3),
                ("slow", 2),
                ("slower", 3)
            ]
        ),
        MoodProfile(
            id: "jazz_groove",
            directionLabel: "Warm jazz & groove",
            mood: .golden,
            coreArtists: ["Nujabes", "BADBADNOTGOOD", "Yussef Dayes", "Robert Glasper", "Alfa Mist", "Kamasi Washington"],
            discoveryArtists: ["Ezra Collective", "Tom Misch", "Nubya Garcia", "J Dilla", "Kamaal Williams", "Mansur Brown"],
            phrases: [
                ("lo-fi", 5),
                ("lofi beats", 5),
                ("coffee shop", 5),
                ("bossa nova", 5),
                ("jazz fusion", 5),
                ("jazz hop", 5)
            ],
            keywords: [
                ("jazz", 4),
                ("lofi", 3),
                ("bossa", 3),
                ("coffee", 2),
                ("cafe", 2),
                ("beats", 2)
            ]
        ),
        MoodProfile(
            id: "indie_dream_pop",
            directionLabel: "Indie & dream pop",
            mood: .serene,
            coreArtists: ["Tame Impala", "Men I Trust", "Beach House", "Mac DeMarco", "Phoenix", "Alvvays"],
            discoveryArtists: ["Blood Orange", "Toro y Moi", "Unknown Mortal Orchestra", "Crumb", "Babe Rainbow", "Mild High Club"],
            phrases: [
                ("dream pop", 5),
                ("indie rock", 5),
                ("bedroom pop", 5),
                ("psych rock", 5),
                ("psychedelic rock", 5)
            ],
            keywords: [
                ("indie", 4),
                ("alternative", 3),
                ("shoegaze", 4),
                ("psychedelic", 3)
            ]
        ),
        MoodProfile(
            id: "smooth_soul_rnb",
            directionLabel: "Smooth soul & R&B",
            mood: .golden,
            coreArtists: ["Frank Ocean", "Anderson .Paak", "Sade", "D'Angelo", "Blood Orange", "Steve Lacy"],
            discoveryArtists: ["Hiatus Kaiyote", "Cleo Sol", "Solange", "Thundercat", "Kaytranada", "Daniel Caesar"],
            phrases: [
                ("r&b", 5),
                ("smooth soul", 5),
                ("smooth groove", 4)
            ],
            keywords: [
                ("rnb", 4),
                ("funk", 3),
                ("soulful", 3),
                ("smooth", 2),
                ("groove", 2),
                ("grooves", 2)
            ]
        ),
        MoodProfile(
            id: "forward_electronic",
            directionLabel: "Forward electronic",
            mood: .upbeat,
            coreArtists: ["Bicep", "Four Tet", "Caribou", "Floating Points", "Disclosure", "Overmono"],
            discoveryArtists: ["Fred again..", "Barry Can't Swim", "Jamie xx", "Ross from Friends", "Maribou State", "Tourist"],
            phrases: [
                ("deep house", 5),
                ("uk garage", 5),
                ("electronic dance", 5),
                ("club electronic", 5)
            ],
            keywords: [
                ("techno", 4),
                ("garage", 3),
                ("synthwave", 4),
                ("electronica", 4),
                ("breakbeat", 4),
                ("club", 2),
                ("electronic", 3)
            ]
        )
    ]

    private static let moodVocabulary: Set<String> = {
        var words: Set<String> = [
            "music", "songs", "song", "tracks", "track", "beats", "beat",
            "vibe", "vibes", "mood", "sound", "sounds", "mix", "set", "playlist",
            "deep", "more", "less", "very", "super", "really", "something", "some",
            "good", "nice", "great", "pure", "light", "heavy", "high", "low",
            "vocals", "vocal", "late", "night", "morning", "afternoon", "evening",
            "sunday", "fresh", "new", "style", "rock", "pop", "hop", "hip",
            "french", "touch", "dream", "bedroom", "psych", "nova", "fusion",
            "shop", "piano", "hours", "after", "drive", "wind", "down", "uk",
            "nu", "lo", "fi", "no", "rnb", "r&b", "warmer", "darker", "lighter",
            "brighter", "quieter", "faster", "slower", "calmer"
        ]
        for profile in moodProfiles {
            for (kw, _) in profile.keywords {
                words.insert(kw)
            }
            for (phrase, _) in profile.phrases {
                for token in phrase.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
                    words.insert(String(token).lowercased())
                }
            }
        }
        return words
    }()

    func planNextSet(reason: SetPlanReason, context: DJContext, tools: DJTools) async throws -> DJPlan {
        // Keep one compiled block list for this plan, including seed lookups.
        let blocked = DJCandidateRanker.BanFilter(context.taste.bannedArtists)
        if reason != .discoverFresh, let direction = context.direction, MoodShelf.follows(direction),
           let shelf = MoodShelf(direction) {
            return await shelf.plan(in: context, tools: tools, reason: reason,
                                    line: DJLine.opener(mood: nil, reason: reason), queue: false)
        }
        if let direction = context.direction, direction.limits.active {
            return await direction.limits.plan(in: context, tools: tools, reason: reason)
        }
        // “Slow vocal jazz” stays slow and vocal, also after a skip.
        if reason != .discoverFresh, let direction = context.direction, !direction.isPlain || !direction.suggestions.isEmpty,
           let artists = Crate.artists(for: direction) ?? (direction.suggestions.isEmpty ? nil : direction.suggestions) {
            return await planSet(for: direction, artists: artists, line: DJLine.opener(mood: nil, reason: reason), reason: reason,
                                 context: context, tools: tools)
        }
        // If activeDirection describes a mood/genre (including StartMixView prompts or clean mood labels),
        // stay artist-led on refills/autonomous/discoverFresh runs rather than querying literal mood strings.
        if !isEarlySkip(reason),
           let dir = context.activeDirection?.trimmingCharacters(in: .whitespacesAndNewlines),
           !dir.isEmpty,
           !blocked.matches(dir),
           let profile = Self.matchMoodProfile(for: Self.stripPlaybackActionPrefixes(dir)) {
            return await planMoodSet(
                profile: profile,
                blocked: blocked,
                utterance: dir,
                reason: reason,
                context: context,
                tools: tools,
                targetCount: context.songCount,
                isQueue: false,
                line: DJLine.opener(mood: profile.mood, reason: reason)
            )
        }

        let history = MixHistory(provider: context.provider ?? .defaultForBuild, following: reason == .refill ? context.currentTrack : nil)
        return try await PersonalMix.make(reason, context: context, tools: tools, history: history).plan
    }

    func handleUserRequest(_ utterance: String, context: DJContext, tools: DJTools) async throws -> DJResponseKind {
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .say("Tell me what you feel like hearing.")
        }

        // 1. Strict transport controls (never misfire on titles like "play Pause by Four Tet")
        if Self.isPauseCommand(trimmed) {
            return .pause(spoken: "Okay, paused.")
        }
        if Self.isResumeCommand(trimmed) {
            return .resume(spoken: "Here we go.")
        }

        // 2. Guarded ban handling (never misfire on titles like "play Don't Play by Travis Scott")
        if let cleanedTarget = Self.extractBanTarget(from: trimmed, currentTrack: context.currentTrack) {
            await tools.saveTasteNote(cleanedTarget, true)
            var updatedContext = context
            if !updatedContext.taste.bannedArtists.contains(where: { $0.caseInsensitiveCompare(cleanedTarget) == .orderedSame }) {
                updatedContext.taste.bannedArtists.append(cleanedTarget)
            }
            if let dir = updatedContext.activeDirection,
               DJCandidateRanker.BanFilter([cleanedTarget]).matches(dir) {
                updatedContext.activeDirection = nil
            }

            let shouldPivotImmediately: Bool
            if let current = context.currentTrack {
                shouldPivotImmediately = DJCandidateRanker.isBanned(current, bannedTerms: [cleanedTarget])
            } else {
                shouldPivotImmediately = true
            }

            if shouldPivotImmediately {
                let plan = try await planNextSet(
                    reason: .earlySkip(context.currentTrack),
                    context: updatedContext,
                    tools: tools
                )
                return .play(DJPlan(
                    tracks: plan.tracks,
                    spokenIntro: DJLine.blocked(cleanedTarget),
                    mood: plan.mood,
                    updatedDirection: updatedContext.activeDirection,
                    discoveryTrackIDs: plan.discoveryTrackIDs
                ))
            }

            return .say(DJLine.blocked(cleanedTarget))
        }

        // 3. Explicit durable taste preference (never misfire on titles containing "love"/"always"/"remember")
        if let note = Self.extractPreferenceNote(from: trimmed) {
            await tools.saveTasteNote(note, false)
        }

        // 4. Queue intent ("queue ...", "add ... to the queue", "play ... next")
        let queueIntent = Self.parseQueueIntent(from: trimmed)
        let inner = queueIntent.innerUtterance

        if let shelf = MoodShelf.request(inner) {
            let plan = await shelf.plan(in: context, tools: tools, reason: .autonomous,
                                        line: DJLine.steering(to: shelf.direction, change: nil), queue: queueIntent.isQueue)
            return queueIntent.isQueue ? .queue(plan) : .play(plan)
        }

        // 5. Discovery / fresh intent (including mood modifiers like "something fresh and upbeat")
        if Self.isLocalDiscoveryRequest(inner) {
            let moodRemainder = Self.stripDiscoveryCueWords(inner)
            let plan: DJPlan
            if let moodProfile = Self.matchMoodProfile(for: moodRemainder) {
                plan = await planMoodSet(
                    profile: moodProfile,
                    blocked: DJCandidateRanker.BanFilter(context.taste.bannedArtists),
                    utterance: inner,
                    reason: .discoverFresh,
                    context: context,
                    tools: tools,
                    targetCount: queueIntent.isQueue ? 4 : context.songCount,
                    isQueue: queueIntent.isQueue,
                    line: DJLine.opener(answering: trimmed, mood: moodProfile.mood, reason: .discoverFresh)
                )
            } else {
                let fullPlan = try await planNextSet(reason: .discoverFresh, context: context, tools: tools)
                if queueIntent.isQueue {
                    let sliced = Array(fullPlan.tracks.prefix(4))
                    let slicedIDs = Set(sliced.map(\.id))
                    plan = DJPlan(
                        tracks: sliced,
                        spokenIntro: fullPlan.spokenIntro,
                        mood: fullPlan.mood,
                        updatedDirection: context.activeDirection,
                        discoveryTrackIDs: fullPlan.discoveryTrackIDs.intersection(slicedIDs)
                    )
                } else {
                    plan = fullPlan
                }
            }
            return queueIntent.isQueue ? .queue(plan) : .play(plan)
        }

        // 6. Strip playback/preference prefixes cleanly
        let cleaned = Self.stripPlaybackActionPrefixes(inner)
        let effectiveQuery = cleaned.isEmpty ? inner : cleaned

        // 7. Explicit `TITLE by ARTIST`, `songs by ARTIST`, or `ARTIST - TITLE` takes precedence over mood routing
        if let explicitDirect = Self.parseExplicitDirectTarget(from: effectiveQuery) {
            return await handleDirectRequest(
                target: explicitDirect,
                rawUtterance: trimmed,
                cleanedQuery: effectiveQuery,
                isQueue: queueIntent.isQueue,
                context: context,
                tools: tools
            )
        }

        // 8. Mood / Genre / Activity curation (StartMixView prompts & everyday steering -> real artist-led tracks!)
        if let moodProfile = Self.matchMoodProfile(for: effectiveQuery) {
            let plan = await planMoodSet(
                profile: moodProfile,
                blocked: DJCandidateRanker.BanFilter(context.taste.bannedArtists),
                utterance: trimmed,
                reason: .autonomous,
                context: context,
                tools: tools,
                targetCount: queueIntent.isQueue ? 4 : context.songCount,
                isQueue: queueIntent.isQueue,
                line: DJLine.opener(answering: trimmed, mood: moodProfile.mood, reason: .autonomous)
            )
            return queueIntent.isQueue ? .queue(plan) : .play(plan)
        }

        // 9. Freeform direct artist or song search (e.g. "Khruangbin", "Midnight City", "Bohemian Rhapsody")
        return await handleDirectRequest(
            target: .freeform(query: effectiveQuery),
            rawUtterance: trimmed,
            cleanedQuery: effectiveQuery,
            isQueue: queueIntent.isQueue,
            context: context,
            tools: tools
        )
    }

    static func extractBanTarget(from utterance: String, currentTrack: Track? = nil,
                                 explicitOnly: Bool = false) -> String? {
        let trimmed = utterance.replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let stripped = stripLeadingWakeAndPolite(trimmed)

        // Never treat explicit playback/queue commands as bans (e.g. "play Don't Play by Travis Scott")
        if let playPrefixRegex = try? NSRegularExpression(
            pattern: #"^(?:play|put\s+on|queue(?:\s+up)?|enqueue|add|spin|listen\s+to)\s+"#,
            options: [.caseInsensitive]
        ) {
            let range = NSRange(location: 0, length: (stripped as NSString).length)
            if playPrefixRegex.firstMatch(in: stripped, options: [], range: range) != nil {
                return nil
            }
        }

        let commands = #"never(?:\s+ever)?\s+play|don'?t(?:\s+ever)?\s+play|do\s+not(?:\s+ever)?\s+play|stop\s+playing|no\s+more|ban|block"#
        // Only a direct instruction can create a persistent block. A dislike
        // inferred by the planner can still steer the current set.
        let prefix = explicitOnly ? #"^(?:please\s+)?(?:"# + commands + ")"
            : #"(?:^|\b)(?:"# + commands + #"|i\s+hate|hate)"#
        let pattern = prefix + #"\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = stripped as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: stripped, range: fullRange),
              match.numberOfRanges >= 2,
              match.range(at: 1).location != NSNotFound else {
            return nil
        }
        var target = ns.substring(with: match.range(at: 1))
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        if let leadingRegex = try? NSRegularExpression(
            pattern: #"^(?:any\s+more|anymore|any|more|of|songs?\s+by|tracks?\s+by|music\s+by)\s+"#,
            options: [.caseInsensitive]
        ) {
            for _ in 0..<2 {
                let range = NSRange(location: 0, length: (target as NSString).length)
                let next = leadingRegex.stringByReplacingMatches(in: target, range: range, withTemplate: "")
                if next == target { break }
                target = next
            }
        }
        if let suffixRegex = try? NSRegularExpression(
            pattern: #"\s+(?:ever\s+again|anymore|again|ever|please|for\s+me|in\s+my\s+mix|from\s+now\s+on)$"#,
            options: [.caseInsensitive]
        ) {
            for _ in 0..<2 {
                let range = NSRange(location: 0, length: (target as NSString).length)
                let next = suffixRegex.stringByReplacingMatches(in: target, range: range, withTemplate: "")
                if next == target { break }
                target = next
            }
        }
        target = target.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        let lowerTarget = target.lowercased()
        let deicticTargets: Set<String> = [
            "this", "this artist", "this band", "this guy", "this singer", "this group",
            "this song", "this track", "them", "him", "her"
        ]
        if ["this song", "this track"].contains(lowerTarget) { return currentTrack?.title }
        if deicticTargets.contains(lowerTarget) {
            guard let currentTrack else { return nil }
            let primary = primaryArtistDisplayName(from: currentTrack.artist)
            if !primary.isEmpty {
                return primary
            }
        }
        return target.count >= 2 ? target : nil
    }

    // MARK: - Mood / Genre Artist-Led Curation

    /// A set led by particular artists, from the crate or suggested by a model.
    func planSet(for direction: Direction, artists: [String], line: String, reason: SetPlanReason = .autonomous,
                 isQueue: Bool = false, context: DJContext, tools: DJTools) async -> DJPlan {
        if let shelf = MoodShelf(direction) {
            return await shelf.plan(in: context, tools: tools, reason: reason, line: line, queue: isQueue)
        }
        var context = context
        context.direction = direction
        let leaders = max(2, artists.count / 2)
        let profile = MoodProfile(
            id: "direction", directionLabel: direction.text,
            mood: DJLine.mood(in: direction.text) ?? mood(for: direction.text, activity: context.multimodal.activity),
            coreArtists: Array(artists.prefix(leaders)), discoveryArtists: Array(artists.dropFirst(leaders)), phrases: [], keywords: []
        )
        // Searching for a name also returns covers and lookalikes.
        let byArtist = DJTools(searchCatalog: { query, limit in
            let hits = try await tools.searchCatalog(query, limit + 3)
            let own = hits.filter { $0.artist.components(separatedBy: ", ").contains { SongRequest.likeness($0, query) >= 0.8 } }
            return Array((own.isEmpty && !artists.contains(query) ? hits : own).prefix(limit))
        }, fetchRelated: tools.fetchRelated, fetchNewReleases: tools.fetchNewReleases, searchPlaylists: tools.searchPlaylists, saveTasteNote: tools.saveTasteNote, forget: tools.forget)
        return await planMoodSet(
            profile: profile, blocked: DJCandidateRanker.BanFilter(context.taste.bannedArtists), utterance: direction.text, reason: reason,
            context: context, tools: byArtist, targetCount: isQueue ? 4 : context.songCount, isQueue: isQueue, line: line
        )
    }

    private func planMoodSet(
        profile: MoodProfile,
        blocked: DJCandidateRanker.BanFilter,
        utterance: String,
        reason: SetPlanReason,
        context: DJContext,
        tools: DJTools,
        targetCount: Int,
        isQueue: Bool,
        line: String
    ) async -> DJPlan {
        let allowLongForm = Self.userExplicitlyRequestedLongForm(utterance)
        let currentYear = Calendar.current.component(.year, from: Date())

        let coreArtists = selectProfileArtists(
            from: profile.coreArtists,
            count: 2,
            excluding: [],
            context: context,
            blocked: blocked,
            preferLoved: true
        )
        let discoveryArtists = selectProfileArtists(
            from: profile.discoveryArtists,
            count: 2,
            excluding: coreArtists,
            context: context,
            blocked: blocked,
            preferLoved: false
        )

        var specs: [SearchBatchSpec] = []
        for (idx, artist) in coreArtists.enumerated() {
            specs.append(SearchBatchSpec(
                query: artist,
                limit: 4,
                source: .core,
                tasteProximity: idx == 0 ? 0.86 : 0.83
            ))
        }
        for (idx, artist) in discoveryArtists.enumerated() {
            specs.append(SearchBatchSpec(
                query: artist,
                limit: idx == 0 ? 4 : 3,
                source: .discoveryBridge,
                tasteProximity: idx == 0 ? 0.79 : 0.76
            ))
        }
        if case .discoverFresh = reason,
           let freshSeed = discoveryArtists.first ?? coreArtists.first {
            specs.append(SearchBatchSpec(
                query: "\(freshSeed) \(currentYear)",
                limit: 4,
                source: .freshRelease,
                tasteProximity: 0.82,
                freshReleaseCutoffYear: currentYear
            ))
        }

        let freshTimeout = (reason == .discoverFresh)
            ? Self.discoverFreshNewReleasesTimeoutSeconds
            : Self.standardNewReleasesTimeoutSeconds

        let collected = await collectSearchBatches(
            specs: specs,
            fetchFreshReleasesLimit: isQueue ? nil : 8,
            freshReleaseTimeoutSeconds: freshTimeout,
            tools: tools
        )

        var candidates = Self.filterLongFormCandidates(collected.candidates, allowLongForm: allowLongForm)

        // Fast 1-hop related graph expansion from top clean core hit (and 2nd hop only if discovery is thin)
        if !isQueue,
           let seedTrack = candidates.first(where: {
               $0.source == .core && !blocked.matches($0.track)
           })?.track ?? candidates.first(where: {
               !blocked.matches($0.track)
           })?.track {
            let hop1 = (try? await tools.fetchRelated(seedTrack, 6)) ?? []
            let seedArtist = seedTrack.primaryArtistNormalized
            let hop1Candidates = hop1.map { track -> CandidateTrack in
                let sameArtist = !seedArtist.isEmpty && track.primaryArtistNormalized == seedArtist
                return CandidateTrack(
                    track: track,
                    source: sameArtist ? .core : .discoveryTwoHop,
                    tasteProximity: sameArtist ? 0.78 : 0.82
                )
            }
            candidates.append(contentsOf: Self.filterLongFormCandidates(hop1Candidates, allowLongForm: allowLongForm))

            let discoveryCount = candidates.filter {
                $0.source.isDiscovery && !blocked.matches($0.track)
            }.count
            if discoveryCount < 4,
               let bridge = hop1.first(where: {
                   $0.primaryArtistNormalized != seedArtist && !Self.isLongFormOrMixSpam($0)
               }) {
                let hop2 = (try? await tools.fetchRelated(bridge, 5)) ?? []
                let hop2Candidates = hop2.map {
                    CandidateTrack(track: $0, source: .discoveryTwoHop, tasteProximity: 0.74)
                }
                candidates.append(contentsOf: Self.filterLongFormCandidates(hop2Candidates, allowLongForm: allowLongForm))
            }
        }

        // Fallback if profile artists were sparse in this catalog: try backup profile artists, then clean direction
        let usableCount = candidates.filter { !blocked.matches($0.track) }.count
        if usableCount < min(4, targetCount) {
            let backupArtists = selectProfileArtists(
                from: profile.coreArtists + profile.discoveryArtists,
                count: 2,
                excluding: coreArtists + discoveryArtists,
                context: context,
                blocked: blocked,
                preferLoved: false
            )
            if !backupArtists.isEmpty {
                let backupSpecs = backupArtists.map {
                    SearchBatchSpec(query: $0, limit: 4, source: .discoveryBridge, tasteProximity: 0.75)
                }
                let backupCollected = await collectSearchBatches(specs: backupSpecs, tools: tools)
                candidates.append(contentsOf: Self.filterLongFormCandidates(backupCollected.candidates, allowLongForm: allowLongForm))
            }
        }

        let usableAfterBackup = candidates.filter { !blocked.matches($0.track) }.count
        if usableAfterBackup < 2 {
            let fallbackQuery = Self.stripPlaybackActionPrefixes(utterance)
            let hits = (try? await tools.searchCatalog(fallbackQuery.isEmpty ? profile.directionLabel : fallbackQuery, 6)) ?? []
            let fallbackCandidates = hits.map {
                CandidateTrack(track: $0, source: .core, tasteProximity: 0.72)
            }
            candidates.append(contentsOf: Self.filterLongFormCandidates(fallbackCandidates, allowLongForm: allowLongForm))
        }

        // Score fresh releases using both discovered related artists AND the profile's non-banned artists
        var profileRelated = relatedArtistNames(from: candidates)
        for artist in profile.coreArtists + profile.discoveryArtists {
            if !blocked.matches(artist) {
                profileRelated.insert(artist.lowercased())
            }
        }
        let scoredFresh = DJPromptHelpers.scoreFreshReleases(
            collected.rawFreshReleases,
            context: context,
            reason: reason,
            relatedArtists: profileRelated
        )
        candidates.append(contentsOf: Self.filterLongFormCandidates(scoredFresh, allowLongForm: allowLongForm))

        var scene = context
        if profile.id != "direction" {
            scene.direction = Direction.understand(utterance).map(Direction.init)
        }
        scene.activeDirection = scene.direction?.text ?? utterance
        let ranked = DJCandidateRanker.rankAndMix(
            candidates: candidates,
            context: scene,
            reason: reason,
            targetCount: targetCount,
            pinDirectRequestFirst: false
        )

        var tracks = ranked.tracks
        // Whoever asks for jazz should first hear a name they would expect.
        if scene.direction?.hasNamedStyle != true, case .autonomous = reason, let opener = tracks.firstIndex(where: { track in
            let artist = track.leadArtist
            return profile.coreArtists.contains { SongRequest.likeness($0, artist) >= 0.9 }
        }), opener > 0 {
            var promoted = tracks
            promoted.insert(promoted.remove(at: opener), at: 0)
            if !zip(promoted, promoted.dropFirst()).contains(where: { $0.primaryArtistNormalized == $1.primaryArtistNormalized }) {
                tracks = promoted
            }
        }

        return DJPlan(
            tracks: tracks,
            spokenIntro: line,
            mood: profile.mood,
            updatedDirection: isQueue ? context.activeDirection : profile.directionLabel,
            discoveryTrackIDs: ranked.discoveryTrackIDs
        )
    }

    // MARK: - Direct Track / Artist Request Handling

    private func handleDirectRequest(
        target: DirectTarget,
        rawUtterance: String,
        cleanedQuery: String,
        isQueue: Bool,
        context: DJContext,
        tools: DJTools
    ) async -> DJResponseKind {
        let allowLongForm = Self.userExplicitlyRequestedLongForm(rawUtterance)
        let blocked = DJCandidateRanker.BanFilter(context.taste.bannedArtists)

        let primaryQuery: String
        switch target {
        case .song(let title, let artist):
            primaryQuery = "\(title) \(artist)"
        case .hyphenated(let partA, let partB):
            primaryQuery = "\(partA) \(partB)"
        case .artist(let name):
            primaryQuery = name
        case .freeform(let query):
            primaryQuery = query
        }

        var allHits = (try? await tools.searchCatalog(primaryQuery, 8)) ?? []
        var best = Self.selectBestDirectMatch(
            from: allHits,
            target: target,
            utterance: rawUtterance,
            blocked: blocked
        )

        // Fallback search when combined song+artist search missed or returned only covers/noise
        if best == nil || !(best?.isStrongMatch ?? false) {
            let fallbackQueries: [String]
            switch target {
            case .song(let title, let artist):
                fallbackQueries = allHits.isEmpty ? [artist, title] : [artist]
            case .hyphenated(let partA, let partB):
                fallbackQueries = [partA, partB]
            case .artist, .freeform:
                fallbackQueries = []
            }

            if !fallbackQueries.isEmpty {
                let fallbackHits: [Track] = await withTaskGroup(of: (Int, [Track]).self) { group in
                    for (idx, q) in fallbackQueries.enumerated() {
                        group.addTask {
                            let hits = (try? await tools.searchCatalog(q, 6)) ?? []
                            return (idx, hits)
                        }
                    }
                    var ordered: [(Int, [Track])] = []
                    for await pair in group {
                        ordered.append(pair)
                    }
                    return ordered.sorted { $0.0 < $1.0 }.flatMap(\.1)
                }
                var seenIDs = Set(allHits.map(\.id))
                for track in fallbackHits where seenIDs.insert(track.id).inserted {
                    allHits.append(track)
                }
                best = Self.selectBestDirectMatch(
                    from: allHits,
                    target: target,
                    utterance: rawUtterance,
                    blocked: blocked
                )
            }
        }

        // Fast, surgical single-track queue for explicit song requests ("queue Veridis Quo by Daft Punk")
        if isQueue,
           let matched = best?.track,
           Self.isExplicitSongTarget(target) {
            let plan = DJPlan(
                tracks: [matched],
                spokenIntro: DJLine.opener(answering: rawUtterance, mood: nil, reason: .autonomous),
                mood: mood(for: "\(matched.title) \(matched.artist) \(rawUtterance)", activity: context.multimodal.activity),
                updatedDirection: context.activeDirection,
                discoveryTrackIDs: [],
                directRequestTrackID: matched.id
            )
            return .queue(plan)
        }

        let targetCount = isQueue ? 4 : context.songCount
        var candidates: [CandidateTrack] = []
        let requestedArtistNorm: String?
        switch target {
        case .song(_, let artist), .artist(let artist):
            requestedArtistNorm = Self.normalizeForMatch(artist)
        case .hyphenated, .freeform:
            requestedArtistNorm = best.map { Self.normalizeForMatch($0.track.primaryArtistNormalized) }
        }

        if let matched = best?.track {
            candidates.append(CandidateTrack(
                track: matched,
                source: .core,
                tasteProximity: 1.0,
                isDirectRequest: true
            ))
        }

        let nonLongHits = allowLongForm ? allHits : allHits.filter { !Self.isLongFormOrMixSpam($0) }
        let usableHits = nonLongHits.isEmpty ? allHits : nonLongHits
        for track in usableHits {
            if let matched = best?.track,
               track.id == matched.id || track.normalizedDedupKey == matched.normalizedDedupKey {
                continue
            }
            if blocked.matches(track) { continue }
            if !Self.userRequestedUnofficialVariant(rawUtterance) && Self.isHardUnofficialVariant(track) {
                continue
            }
            let sameArtist = requestedArtistNorm.map {
                !$0.isEmpty && Self.normalizeForMatch(track.artist).contains($0)
            } ?? false
            candidates.append(CandidateTrack(
                track: track,
                source: .core,
                tasteProximity: sameArtist ? 0.84 : 0.76
            ))
        }

        let resolvedBest = best
        let isDirectSeed = resolvedBest != nil
        let contextSeed = context.currentTrack ?? context.taste.likedTracks.first ?? context.taste.recentTracks.first
        let graphSeed = resolvedBest?.track ?? contextSeed

        async let twoHopTask = Self.fetchFilteredTwoHop(
            seed: graphSeed,
            isDirectSeed: isDirectSeed,
            allowLongForm: allowLongForm,
            tools: tools
        )
        async let freshTask = Self.fetchDirectFreshReleases(
            isQueue: isQueue,
            tools: tools
        )

        let (twoHopCandidates, rawFreshReleases) = await (twoHopTask, freshTask)
        candidates.append(contentsOf: twoHopCandidates)

        // Fallback recovery if direct search + graph returned too few usable tracks
        let usableNow = candidates.filter { !blocked.matches($0.track) }.count
        if usableNow < min(4, targetCount) {
            let fallbackArtist = freshAdjacentArtist(
                for: context, blocked: blocked,
                excluding: [best?.track.artist, cleanedQuery, context.currentTrack?.artist]
            )
            let fallbackHits = (try? await tools.searchCatalog(fallbackArtist, 6)) ?? []
            let fallbackCandidates = fallbackHits.map {
                CandidateTrack(track: $0, source: .discoveryBridge, tasteProximity: 0.74)
            }
            candidates.append(contentsOf: Self.filterLongFormCandidates(fallbackCandidates, allowLongForm: allowLongForm))
        }

        let scoredFresh = DJPromptHelpers.scoreFreshReleases(
            rawFreshReleases,
            context: context,
            reason: .autonomous,
            relatedArtists: relatedArtistNames(from: candidates)
        )
        candidates.append(contentsOf: Self.filterLongFormCandidates(scoredFresh, allowLongForm: allowLongForm))

        let ranked = DJCandidateRanker.rankAndMix(
            candidates: candidates,
            context: context,
            reason: .autonomous,
            targetCount: targetCount,
            pinDirectRequestFirst: best != nil
        )

        let cleanDirection: String?
        if isQueue {
            cleanDirection = context.activeDirection
        } else if let matched = best?.track {
            let primary = Self.primaryArtistDisplayName(from: matched.artist)
            cleanDirection = primary.isEmpty ? cleanedQuery : primary
        } else {
            cleanDirection = cleanedQuery
        }

        let plan = DJPlan(
            tracks: ranked.tracks,
            spokenIntro: best == nil ? DJLine.missed : DJLine.opener(answering: rawUtterance, mood: nil, reason: .autonomous),
            mood: mood(for: "\(rawUtterance) \(best?.track.artist ?? "")", activity: context.multimodal.activity),
            updatedDirection: cleanDirection,
            discoveryTrackIDs: ranked.discoveryTrackIDs,
            directRequestTrackID: best?.track.id
        )
        return isQueue ? .queue(plan) : .play(plan)
    }

    // MARK: - Profile Artist Selection & Taste Seeding

    private func selectProfileArtists(
        from pool: [String],
        count: Int,
        excluding: [String],
        context: DJContext,
        blocked: DJCandidateRanker.BanFilter,
        preferLoved: Bool
    ) -> [String] {
        guard count > 0, !pool.isEmpty else { return [] }
        let excludedSet = Set(excluding.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        let overplayed = Set(
            context.taste.recentPlayedArtistCounts
                .filter { $0.value >= 2 }
                .map { $0.key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        )
        let skipped = buildSkippedArtistSet(from: context, reason: .autonomous)

        let eligible = pool.filter { artist in
            let lower = artist.lowercased()
            if excludedSet.contains(lower) { return false }
            if blocked.matches(artist) { return false }
            if skipped.contains(lower) { return false }
            return true
        }

        let ordered: [String]
        if preferLoved {
            let loved = context.taste.artistLoveAffinities
            ordered = eligible.enumerated().sorted { lhs, rhs in
                let lhsLove = loved[lhs.element.lowercased()] ?? 0.0
                let rhsLove = loved[rhs.element.lowercased()] ?? 0.0
                if abs(lhsLove - rhsLove) > 1e-9 { return lhsLove > rhsLove }
                return lhs.offset < rhs.offset
            }.map(\.element)
        } else {
            ordered = eligible
        }

        var picks: [String] = []
        for artist in ordered where !overplayed.contains(artist.lowercased()) {
            picks.append(artist)
            if picks.count >= count { return picks }
        }
        // Relax overplayed constraint only if we still need more artists from this profile
        for artist in ordered where !picks.contains(artist) {
            picks.append(artist)
            if picks.count >= count { return picks }
        }
        return picks
    }

    private func buildSkippedArtistSet(from context: DJContext, reason: SetPlanReason) -> Set<String> {
        var skippedArtists = Set<String>()
        for (artist, penalty) in context.taste.artistSkipPenalties where penalty > 0 {
            let norm = artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !norm.isEmpty { skippedArtists.insert(norm) }
        }
        if case .earlySkip(let skipped) = reason {
            if let artist = skipped?.primaryArtistNormalized, !artist.isEmpty {
                skippedArtists.insert(artist)
            }
            if let artist = context.currentTrack?.primaryArtistNormalized, !artist.isEmpty {
                skippedArtists.insert(artist)
            }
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
        return skippedArtists
    }

    private func freshAdjacentArtist(for context: DJContext, blocked: DJCandidateRanker.BanFilter,
                                     excluding excluded: [String?]) -> String {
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
        let skipped = buildSkippedArtistSet(from: context, reason: .autonomous)
        let excludedSet = Set(
            excluded
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )

        for candidate in pool {
            let lower = candidate.lowercased()
            if excludedSet.contains(lower) { continue }
            if overplayed.contains(lower) { continue }
            if skipped.contains(lower) { continue }
            if blocked.matches(candidate) { continue }
            return candidate
        }
        // Relax overplayed if all pool artists were played before, still honoring bans & explicit exclusions
        for candidate in pool {
            let lower = candidate.lowercased()
            if excludedSet.contains(lower) { continue }
            if blocked.matches(candidate) { continue }
            return candidate
        }
        return pool.first(where: { !blocked.matches($0) }) ?? "Floating Points"
    }

    private func mood(for text: String, activity: MotionActivityKind) -> MoodVibe {
        let l = text.lowercased()
        if l.contains("run") || l.contains("fast") || l.contains("energy") || l.contains("upbeat") || l.contains("daft") || l.contains("dance") || l.contains("disco") {
            return .upbeat
        }
        if l.contains("warm") || l.contains("sunset") || l.contains("golden") || l.contains("vinyl") || l.contains("soul") || l.contains("acoustic") || l.contains("mellow") {
            return .golden
        }
        if l.contains("night") || l.contains("dark") || l.contains("rain") || l.contains("sleep") || l.contains("midnight") || l.contains("twilight") {
            return .twilight
        }
        if l.contains("focus") || l.contains("work") || l.contains("study") || l.contains("minimal") || l.contains("tycho") || l.contains("instrumental") || l.contains("coding") {
            return .focus
        }
        if activity == .running || activity == .cycling {
            return .upbeat
        }
        return .serene
    }

    // MARK: - Intent Parsing, Exact Match Scoring & Hygiene Helpers

    private static func fetchFilteredTwoHop(
        seed: Track?,
        isDirectSeed: Bool,
        allowLongForm: Bool,
        tools: DJTools
    ) async -> [CandidateTrack] {
        guard let seed else { return [] }
        let raw = await fetchTwoHopCandidates(from: seed, isDirectSeed: isDirectSeed, tools: tools)
        return filterLongFormCandidates(raw, allowLongForm: allowLongForm)
    }

    private static func fetchDirectFreshReleases(
        isQueue: Bool,
        tools: DJTools
    ) async -> [Track] {
        guard !isQueue else { return [] }
        return await fetchBoundedNewReleases(
            tools: tools,
            limit: 8,
            timeoutSeconds: directNewReleasesTimeoutSeconds
        )
    }

    private func isEarlySkip(_ reason: SetPlanReason) -> Bool {
        if case .earlySkip = reason { return true }
        return false
    }

    private static func isExplicitSongTarget(_ target: DirectTarget) -> Bool {
        switch target {
        case .song, .hyphenated: return true
        case .artist, .freeform: return false
        }
    }

    private static func primaryArtistDisplayName(from raw: String) -> String {
        var first = raw.split(separator: ",").first.map(String.init) ?? raw
        if let featRange = first.range(of: #"\s+(?:feat\.?|ft\.?|featuring)(?:\s|$).*$"#, options: [.regularExpression, .caseInsensitive]) {
            first.removeSubrange(featRange)
        }
        return first.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripLeadingWakeAndPolite(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns = [
            #"^(?:hey\s+mai|hi\s+mai|ok\s+mai|mai)[,\s]+"#,
            #"^(?:can\s+you|could\s+you|would\s+you|please)\s+"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(location: 0, length: (result as NSString).length)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "")
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isPauseCommand(_ utterance: String) -> Bool {
        let stripped = stripLeadingWakeAndPolite(utterance)
            .lowercased()
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        let exact: Set<String> = [
            "pause", "pause music", "pause the music", "pause playback", "pause this",
            "stop", "stop music", "stop the music", "stop playback", "hold on"
        ]
        return exact.contains(stripped)
    }

    static func isResumeCommand(_ utterance: String) -> Bool {
        let stripped = stripLeadingWakeAndPolite(utterance)
            .lowercased()
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        let exact: Set<String> = [
            "resume", "resume music", "resume the music", "resume playback",
            "unpause", "continue", "continue playing", "keep playing", "play", "start playing"
        ]
        return exact.contains(stripped)
    }

    static func extractPreferenceNote(from utterance: String) -> String? {
        let stripped = stripLeadingWakeAndPolite(utterance)
        let lower = stripped.lowercased()
        // Never treat explicit play/queue requests as taste notes (e.g. "play Love Lockdown by Kanye West")
        if let directPlayRegex = try? NSRegularExpression(
            pattern: #"^(?:play|put\s+on|queue(?:\s+up)?|enqueue|add|spin|listen\s+to)\s+"#,
            options: [.caseInsensitive]
        ) {
            let range = NSRange(location: 0, length: (stripped as NSString).length)
            if directPlayRegex.firstMatch(in: stripped, options: [], range: range) != nil {
                return nil
            }
        }
        let preferencePrefixes = [
            "remember ", "note that ", "keep in mind ",
            "i love ", "i really love ", "i always love ", "i always like ",
            "i prefer ", "i really like ", "always play "
        ]
        if preferencePrefixes.contains(where: { lower.hasPrefix($0) }) {
            return stripped
        }
        return nil
    }

    static func parseQueueIntent(from utterance: String) -> ParsedQueueIntent {
        let stripped = stripLeadingWakeAndPolite(utterance)
        let ns = stripped as NSString
        let fullRange = NSRange(location: 0, length: ns.length)

        if let leadRegex = try? NSRegularExpression(
            pattern: #"^(?:queue\s+up|queue|enqueue|add\s+to\s+(?:the\s+|my\s+)?queue|up\s+next)\s+(.+)$"#,
            options: [.caseInsensitive]
        ),
           let match = leadRegex.firstMatch(in: stripped, options: [], range: fullRange),
           match.range(at: 1).location != NSNotFound {
            let inner = cleanQueueTrailingModifiers(ns.substring(with: match.range(at: 1)))
            if !inner.isEmpty {
                return ParsedQueueIntent(isQueue: true, innerUtterance: inner)
            }
        }

        if let wrapRegex = try? NSRegularExpression(
            pattern: #"^(?:add|put|play)\s+(.+?)\s+(?:to\s+(?:the\s+|my\s+)?queue|in\s+(?:the\s+|my\s+)?queue|up\s+next|after\s+this|next)[.!?]*$"#,
            options: [.caseInsensitive]
        ),
           let match = wrapRegex.firstMatch(in: stripped, options: [], range: fullRange),
           match.range(at: 1).location != NSNotFound {
            let inner = ns.substring(with: match.range(at: 1))
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            if !inner.isEmpty {
                return ParsedQueueIntent(isQueue: true, innerUtterance: inner)
            }
        }

        // “Læg Vågner i nat på som den næste”, “spil så Hello med Adele bagefter”
        for pattern in [#"^(?:put|stick|add|throw|chuck|slip|play|læg|sæt|tilføj|spil|smid)\s+(?:så\s+)?(.+?)\s+(?:(?:at|to)\s+the\s+(?:front|top)(?:\s+of\s+(?:the\s+|my\s+)?(?:queue|list))?|on\s+after\s+this|afterwards|på\s+som\s+(?:den\s+)?næste|som\s+(?:den\s+)?næste|bagefter|i\s+kø(?:en)?|på\s+(?:køen|listen|bagefter)|næste\s+gang|efter\s+(?:den\s+her|denne|det\s+her))[.!?]*$"#,
                        #"^(?:after\s+this|bagefter|efter\s+(?:den\s+her|denne)|næste\s+gang)[,:]?\s+(?:please\s+)?(?:play|put\s+on|queue|spil|sæt|vil\s+jeg\s+høre)\s+(.+)$"#] {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive), let match = regex.firstMatch(in: stripped, range: fullRange), match.range(at: 1).location != NSNotFound else { continue }
            let inner = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            let words = Direction.plain(inner)
            guard !words.isEmpty, !["it", "this", "that", "the", "den", "det", "something", "noget", "musik", "music"].contains(words[0]) || words.count > 1 && words[0] == "the" else { continue }
            return ParsedQueueIntent(isQueue: true, innerUtterance: inner)
        }

        return ParsedQueueIntent(isQueue: false, innerUtterance: stripped)
    }

    private static func cleanQueueTrailingModifiers(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trailRegex = try? NSRegularExpression(
            pattern: #"\s+(?:to\s+(?:the\s+|my\s+)?queue|in\s+(?:the\s+|my\s+)?queue|up\s+next|after\s+this|next)[.!?]*$"#,
            options: [.caseInsensitive]
        ) {
            let range = NSRange(location: 0, length: (text as NSString).length)
            text = trailRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
        }
        return text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
    }

    static func isLocalDiscoveryRequest(_ utterance: String) -> Bool {
        if DJPromptHelpers.isDiscoveryRequest(utterance) { return true }
        let lower = utterance.lowercased()
        if lower.contains(" by ") { return false }
        let extraCues = [
            "fresh music", "new music", "discover", "explore",
            "switch it up", "mix it up", "something different",
            "put me on", "put me onto", "recommend something",
            "fresh tracks", "new tracks", "fresh stuff", "new stuff",
            "something unexpected", "new indie", "fresh indie",
            "new electronic", "fresh electronic", "fresh soul", "new soul"
        ]
        return extraCues.contains { lower.contains($0) }
    }

    private static func stripDiscoveryCueWords(_ utterance: String) -> String {
        var text = stripPlaybackActionPrefixes(utterance)
        let patterns = [
            #"\b(?:surprise\s+me|something\s+fresh|something\s+new|something\s+different|something\s+unexpected|new\s+releases|fresh\s+releases|discover\s+something|switch\s+it\s+up|mix\s+it\s+up|put\s+me\s+onto|put\s+me\s+on|recommend\s+something)\b"#,
            #"\b(?:fresh|new|discover|explore)\b"#,
            #"\b(?:with|and|to|some|something)\b"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(location: 0, length: (text as NSString).length)
                text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
            }
        }
        text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
    }

    private static func stripPlaybackActionPrefixes(_ utterance: String) -> String {
        var text = stripLeadingWakeAndPolite(utterance)
        let patterns = [
            #"^(?:remember\s+(?:that\s+)?|note\s+that\s+|keep\s+in\s+mind\s+)?"#,
            #"^(?:i\s+(?:really\s+|always\s+)?(?:love|like|prefer)|always\s+play)\s+"#,
            #"^(?:play\s+me\s+some|play\s+me|play\s+some|play|put\s+on\s+some|put\s+on|listen\s+to\s+some|listen\s+to|switch\s+to|change\s+to|spin\s+some|spin|hear\s+some|hear|give\s+me\s+some|give\s+me|more\s+like)\s+"#,
            #"^(?:some|a\s+little|the\s+song|the\s+track|a\s+song|a\s+track)\s+"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(location: 0, length: (text as NSString).length)
                text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
            }
        }
        return text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
    }

    private static func parseExplicitDirectTarget(from cleaned: String) -> DirectTarget? {
        let trimmed = cleaned.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        guard !trimmed.isEmpty else { return nil }
        let ns = trimmed as NSString
        let fullRange = NSRange(location: 0, length: ns.length)

        // Pattern 1: "<title> by <artist>" or "songs/music by <artist>"
        if let byRegex = try? NSRegularExpression(pattern: #"^(.+?)\s+by\s+(.+)$"#, options: [.caseInsensitive]),
           let match = byRegex.firstMatch(in: trimmed, options: [], range: fullRange),
           match.range(at: 1).location != NSNotFound,
           match.range(at: 2).location != NSNotFound {
            let left = ns.substring(with: match.range(at: 1))
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            let right = ns.substring(with: match.range(at: 2))
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            guard !right.isEmpty else { return nil }
            let genericLeft: Set<String> = [
                "music", "songs", "song", "tracks", "track", "something", "anything",
                "stuff", "tunes", "some music", "some songs", "some tracks"
            ]
            if left.isEmpty || genericLeft.contains(left.lowercased()) {
                return .artist(name: right)
            }
            return .song(title: left, artist: right)
        }

        // Pattern 2: "<artist> - <title>" or "<title> — <artist>"
        if let dashRegex = try? NSRegularExpression(pattern: #"^(.+?)\s+[-—–]\s+(.+)$"#, options: []),
           let match = dashRegex.firstMatch(in: trimmed, options: [], range: fullRange),
           match.range(at: 1).location != NSNotFound,
           match.range(at: 2).location != NSNotFound {
            let partA = ns.substring(with: match.range(at: 1))
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            let partB = ns.substring(with: match.range(at: 2))
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            if partA.count >= 2 && partB.count >= 2 {
                return .hyphenated(partA: partA, partB: partB)
            }
        }

        return nil
    }

    static func radioTracks(after seed: Track, related: [Track], context: DJContext) -> RankedSetResult {
        let artist = seed.primaryArtistNormalized
        // By title alone, so a cover doesn't follow the original.
        let title = SongTitle(seed.title).base
        let candidates = related.compactMap { track -> CandidateTrack? in
            guard track.id != seed.id, SongTitle(track.title).base != title,
                  !isLongFormOrMixSpam(track), !isHardUnofficialVariant(track) else { return nil }
            let familiar = track.primaryArtistNormalized == artist
            return CandidateTrack(track: track, source: familiar ? .core : .discoveryTwoHop,
                                  tasteProximity: familiar ? 0.80 : 0.75)
        }
        return DJCandidateRanker.rankAndMix(candidates: candidates, context: context,
                                             reason: .refill, targetCount: context.songCount > 8 ? related.count : 6)
    }

    static func canHandleLocally(_ text: String) -> Bool {
        let intent = parseQueueIntent(from: text)
        return intent.isQueue || MoodShelf.request(intent.innerUtterance) != nil || matchMoodProfile(for: stripPlaybackActionPrefixes(text)) != nil
    }

    private static func matchMoodProfile(for cleaned: String) -> MoodProfile? {
        let lower = cleaned.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lower.isEmpty else { return nil }

        // “A bit more energy, please” is about energy. The rest is manners.
        let grammaticalStops: Set<String> = [
            "a", "an", "the", "of", "to", "in", "on", "for", "my", "me", "it", "is", "and", "with", "into",
            "bit", "little", "more", "please", "some", "something", "anything", "i", "im", "we", "want", "need",
            "feel", "feeling", "like", "lets", "let", "us", "make", "bring", "turn", "up", "now", "can", "you"
        ]
        let rawTokens = lower
            .split { !$0.isLetter && !$0.isNumber && $0 != "&" }
            .map(String.init)
            .filter { !$0.isEmpty }
        let contentTokens = rawTokens.filter { !grammaticalStops.contains($0) }
        guard !contentTokens.isEmpty else { return nil }

        let moodTokenCount = contentTokens.filter { moodVocabulary.contains($0) }.count
        let coverage = Double(moodTokenCount) / Double(contentTokens.count)
        guard coverage >= 0.65 else { return nil }

        let tokenSet = Set(rawTokens)
        var bestProfile: MoodProfile?
        var bestScore = 0

        for profile in moodProfiles {
            var score = 0
            for (phrase, weight) in profile.phrases {
                if containsWordBoundedPhrase(lower, phrase: phrase) {
                    score += weight
                }
            }
            for (kw, weight) in profile.keywords {
                if tokenSet.contains(kw) {
                    score += weight
                }
            }
            if score > bestScore {
                bestScore = score
                bestProfile = profile
            }
        }

        return bestScore >= 3 ? bestProfile : nil
    }

    private static func containsWordBoundedPhrase(_ haystack: String, phrase: String) -> Bool {
        guard haystack.range(of: phrase, options: .caseInsensitive) != nil else { return false }
        let escaped = NSRegularExpression.escapedPattern(for: phrase)
        let pattern = #"(?<![\p{L}\p{N}_])"# + escaped + #"(?![\p{L}\p{N}_])"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return false
        }
        let range = NSRange(haystack.startIndex..<haystack.endIndex, in: haystack)
        return regex.firstMatch(in: haystack, options: [], range: range) != nil
    }

    // MARK: - Long-Form / Generic Focus-Video & Variant Filtering

    private static func userExplicitlyRequestedLongForm(_ utterance: String) -> Bool {
        let lower = utterance.lowercased()
        let allowCues = [
            "full album", "live set", "dj set", "dj mix", "essential mix",
            "boiler room", "1 hour", "2 hour", "3 hour", "continuous mix", "megamix"
        ]
        return allowCues.contains { lower.contains($0) }
    }

    private static let spamPatterns = [
            #"\b\d+\s*(?:hours?|hrs?)\b"#,
            #"\b(?:full\s+album|full\s+set|full\s+mix|nonstop\s+mix|non-stop\s+mix|continuous\s+mix|megamix|playlist\s+mix|study\s+mix|focus\s+mix|dj\s+mix|compilation\s+mix)\b"#,
            #"\b(?:music\s+for\s+(?:deep\s+)?(?:focus|studying|study|work|sleep|reading|concentration))\b"#,
            #"\b(?:study\s+music|deep\s+focus\s+(?:music|beats|mix|playlist|session)|sleep\s+music|meditation\s+music)\b"#,
            #"\b(?:432\s*hz|528\s*hz|binaural\s+beats?|theta\s+waves?|alpha\s+waves?|white\s+noise|brown\s+noise|rain\s+sounds?)\b"#
        ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    static func isLongFormOrMixSpam(_ track: Track) -> Bool {
        if let duration = track.durationSeconds, duration > maxStandardTrackDurationSeconds {
            return true
        }
        let combined = "\(track.title) \(track.artist)".lowercased()
        let ns = combined as NSString
        let range = NSRange(location: 0, length: ns.length)
        if spamPatterns.contains(where: { $0.firstMatch(in: combined, range: range) != nil }) { return true }
        let genericChannels: Set<String> = [
            "focus music channel", "study music lab", "deep focus lab",
            "ambient worlds", "meditation relax club", "lofi study radio",
            "sleep soundscapes", "relaxing music tv", "playlist mix tv",
            "nonstop party mixes"
        ]
        return genericChannels.contains(track.primaryArtistNormalized)
    }

    private static func filterLongFormCandidates(
        _ candidates: [CandidateTrack],
        allowLongForm: Bool
    ) -> [CandidateTrack] {
        guard !allowLongForm else { return candidates }
        let standard = candidates.filter { !isLongFormOrMixSpam($0.track) }
        return standard.isEmpty ? candidates : standard
    }

    private static func userRequestedUnofficialVariant(_ utterance: String) -> Bool {
        let lower = utterance.lowercased()
        let cues = ["cover", "karaoke", "slowed", "sped up", "nightcore", "8d audio", "tribute", "remix", "live", "reverb"]
        return cues.contains { containsWordBoundedPhrase(lower, phrase: $0) }
    }

    private static let hardPatterns = [
            #"\b(?:karaoke|tribute|ringtone|nightcore|8d\s+audio|sped\s+up|slowed(?:\s*\+\s*reverb)?|cover(?:\s+version)?|piano\s+version|instrumental\s+version|lo-?fi\s+version)\b"#
        ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    static func isHardUnofficialVariant(_ track: Track) -> Bool {
        let combined = "\(track.title) \(track.artist)".lowercased()
        let ns = combined as NSString
        let range = NSRange(location: 0, length: ns.length)
        if hardPatterns.contains(where: { $0.firstMatch(in: combined, range: range) != nil }) { return true }
        return false
    }

    private static func normalizeForMatch(_ raw: String) -> String {
        let withoutBrackets = raw.replacingOccurrences(
            of: #"\s*[\(\[][^\)\]]*[\)\]]"#,
            with: "",
            options: .regularExpression
        )
        let cleaned = withoutBrackets
            .lowercased()
            .replacingOccurrences(of: #"[^\p{L}\p{N}\s]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) : cleaned
    }

    private static func tokenOverlapRatio(_ a: String, _ b: String) -> Double {
        let ta = Set(a.split(separator: " ").map(String.init))
        let tb = Set(b.split(separator: " ").map(String.init))
        guard !ta.isEmpty, !tb.isEmpty else { return 0.0 }
        return Double(ta.intersection(tb).count) / Double(ta.count)
    }

    private static func scoreSongMatch(
        track: Track,
        reqTitle: String,
        reqArtist: String
    ) -> (score: Double, matchedBoth: Bool) {
        let normReqTitle = normalizeForMatch(reqTitle)
        let normReqArtist = normalizeForMatch(reqArtist)
        let normTrackTitle = normalizeForMatch(track.title)
        let fullTrackTitle = track.title
            .lowercased()
            .replacingOccurrences(of: #"[^\p{L}\p{N}\s]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let normPrimaryArtist = normalizeForMatch(track.primaryArtistNormalized)
        let normFullArtist = normalizeForMatch(track.artist)

        var titleScore = 0.0
        if normTrackTitle == normReqTitle || fullTrackTitle == normReqTitle {
            titleScore = 6.0
        } else if !normReqTitle.isEmpty && (normTrackTitle.contains(normReqTitle) || fullTrackTitle.contains(normReqTitle)) {
            titleScore = 4.0
        } else {
            titleScore = tokenOverlapRatio(normReqTitle, fullTrackTitle) * 3.2
        }

        var artistScore = 0.0
        if normPrimaryArtist == normReqArtist || normFullArtist == normReqArtist {
            artistScore = 5.0
        } else if !normReqArtist.isEmpty && (normFullArtist.contains(normReqArtist) || normReqArtist.contains(normPrimaryArtist) && !normPrimaryArtist.isEmpty) {
            artistScore = 4.2
        } else {
            artistScore = tokenOverlapRatio(normReqArtist, normFullArtist) * 3.0
        }

        let matchedBoth = titleScore >= 3.0 && artistScore >= 3.0
        return (titleScore + artistScore + (matchedBoth ? 2.0 : 0.0), matchedBoth)
    }

    private static func selectBestDirectMatch(
        from hits: [Track],
        target: DirectTarget,
        utterance: String,
        blocked: DJCandidateRanker.BanFilter
    ) -> ScoredDirectMatch? {
        let nonBanned = hits.filter { !blocked.matches($0) }
        guard !nonBanned.isEmpty else { return nil }

        let allowLongForm = userExplicitlyRequestedLongForm(utterance)
        let standardPool = allowLongForm ? nonBanned : nonBanned.filter { !isLongFormOrMixSpam($0) }
        let pool = standardPool.isEmpty ? nonBanned : standardPool
        let utteranceLower = utterance.lowercased()
        let allowUnofficial = userRequestedUnofficialVariant(utterance)

        var best: ScoredDirectMatch?
        for (idx, track) in pool.enumerated() {
            var score = 0.0
            var strong = false

            switch target {
            case .song(let reqTitle, let reqArtist):
                let pair = scoreSongMatch(track: track, reqTitle: reqTitle, reqArtist: reqArtist)
                score += pair.score
                strong = pair.matchedBoth

            case .hyphenated(let partA, let partB):
                let ab = scoreSongMatch(track: track, reqTitle: partB, reqArtist: partA)
                let ba = scoreSongMatch(track: track, reqTitle: partA, reqArtist: partB)
                if ab.score >= ba.score {
                    score += ab.score
                    strong = ab.matchedBoth
                } else {
                    score += ba.score
                    strong = ba.matchedBoth
                }

            case .artist(let reqArtist):
                let normReq = normalizeForMatch(reqArtist)
                let normPrimary = normalizeForMatch(track.primaryArtistNormalized)
                let normFull = normalizeForMatch(track.artist)
                if normPrimary == normReq || normFull == normReq {
                    score += 6.0
                    strong = true
                } else if !normReq.isEmpty && normFull.contains(normReq) {
                    score += 4.5
                    strong = true
                } else {
                    score += tokenOverlapRatio(normReq, normFull) * 3.0
                }

            case .freeform(let reqQuery):
                let normReq = normalizeForMatch(reqQuery)
                let normTitle = normalizeForMatch(track.title)
                let normPrimary = normalizeForMatch(track.primaryArtistNormalized)
                let normFullArtist = normalizeForMatch(track.artist)
                if normPrimary == normReq || normTitle == normReq {
                    score += 6.0
                    strong = true
                } else if !normReq.isEmpty && (normTitle.contains(normReq) || normFullArtist.contains(normReq)) {
                    score += 4.0
                    strong = true
                } else {
                    score += tokenOverlapRatio(normReq, "\(normTitle) \(normFullArtist)") * 3.2
                }
            }

            if !allowLongForm && isLongFormOrMixSpam(track) {
                score -= 6.0
                strong = false
            }
            if !allowUnofficial && isHardUnofficialVariant(track) {
                score -= 4.5
                strong = false
            }
            for softVariant in ["remix", "live", "acoustic"] {
                if !containsWordBoundedPhrase(utteranceLower, phrase: softVariant)
                    && containsWordBoundedPhrase(track.title.lowercased(), phrase: softVariant) {
                    score -= 1.2
                }
            }

            // Preserve catalog ordering as a light tie-breaker among equally strong matches
            score -= Double(idx) * 0.05

            if best == nil || score > best!.score {
                best = ScoredDirectMatch(track: track, score: score, isStrongMatch: strong)
            }
        }

        return best
    }
}
