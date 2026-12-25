import Foundation
import FoundationModels
import Synchronization

// MARK: - Looking Songs Up

private struct SearchBatchSpec: Sendable {
    let query: String
    let limit: Int
    let source: CandidateSource
    let tasteProximity: Double
    /// Songs older than the year before this one aren't fresh. They count as `.discoveryBridge`.
    var freshReleaseCutoffYear: Int?
}

extension Track {
    /// No cover, no karaoke and no hour-long mix.
    var isOfficial: Bool { !LocalHeuristicAgent.isHardUnofficialVariant(self) && !LocalHeuristicAgent.isLongFormOrMixSpam(self) }
}

extension Array where Element: Sendable {
    /// All of them at once, and the answers in the same order.
    func concurrently<Answer: Sendable>(_ work: @escaping @Sendable (Element) async -> Answer) async -> [Answer] {
        await withTaskGroup(of: (Int, Answer).self) { group in
            for (index, item) in enumerated() { group.addTask { (index, await work(item)) } }
            var answers: [(Int, Answer)] = []
            for await answer in group { answers.append(answer) }
            return answers.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }
}

/// Songs close to this one. More by the same artist is no discovery.
private func related(to seed: Track, same: Double = 0.78, other: Double = 0.82, tools: DJTools) async -> [CandidateTrack] {
    let artist = seed.primaryArtistNormalized
    return ((try? await tools.fetchRelated(seed, 6)) ?? []).map { track in
        let isSame = !artist.isEmpty && track.primaryArtistNormalized == artist
        return CandidateTrack(track: track, source: isSame ? .core : .discoveryTwoHop, tasteProximity: isSame ? same : other)
    }
}

/// What's new, or nothing when that takes too long.
private func newReleases(within seconds: Double, tools: DJTools) async -> [Track] {
    await withTaskGroup(of: [Track].self) { group in
        group.addTask { (try? await tools.fetchNewReleases(8)) ?? [] }
        group.addTask {
            try? await Task.sleep(for: .seconds(seconds))
            return []
        }
        defer { group.cancelAll() }
        return await group.next() ?? []
    }
}

/// “Daft Punk – Around the World” also finds everybody else who sings it.
private func theirs(_ hits: [Track], for query: String) -> [Track] {
    guard let artist = query.components(separatedBy: " – ").first, artist != query else { return hits }
    let own = hits.filter { $0.artist.components(separatedBy: ", ").contains { SongRequest.likeness($0, artist) >= 0.8 } }
    return own.isEmpty ? hits : own
}

private func search(_ specs: [SearchBatchSpec], tools: DJTools) async -> [CandidateTrack] {
    await specs.concurrently { spec in
        theirs((try? await tools.searchCatalog(spec.query, spec.limit)) ?? [], for: spec.query).map { track in
            if let cutoff = spec.freshReleaseCutoffYear, let year = track.releaseYear, year < cutoff - 1 {
                return CandidateTrack(track: track, source: .discoveryBridge, tasteProximity: 0.65)
            }
            return CandidateTrack(track: track, source: spec.source, tasteProximity: spec.tasteProximity)
        }
    }.flatMap(\.self)
}

func relatedArtistNames(from candidates: [CandidateTrack]) -> Set<String> {
    Set(candidates.filter { $0.source != .freshRelease }.map(\.track.primaryArtistNormalized).filter { !$0.isEmpty })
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
        case .pause: return .pause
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
}

/// Plans music without a model, from what the crate, the mood mixes and the catalogue know.
final class LocalHeuristicAgent: AgentEngine {
    private struct MoodProfile: Sendable {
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
        /// Either part can be the artist.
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
            words.formUnion(profile.keywords.map(\.0))
            for (phrase, _) in profile.phrases { words.formUnion(phrase.split { !$0.isLetter && !$0.isNumber }.map(String.init)) }
        }
        return words
    }()

    func planNextSet(reason: SetPlanReason, context: DJContext, tools: DJTools) async throws -> DJPlan {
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
        // A mood goes on with artists who fit it. A search for its name finds hour-long mixes.
        let isSkip = if case .earlySkip = reason { true } else { false }
        if !isSkip, let heading = context.activeDirection?.trimmingCharacters(in: .whitespacesAndNewlines),
           let profile = Self.matchMoodProfile(for: Self.stripPlaybackActionPrefixes(heading)),
           !DJCandidateRanker.BanFilter(context.taste.bannedArtists).matches(heading) {
            return await planMoodSet(profile: profile, utterance: heading, reason: reason, isQueue: false,
                                     line: DJLine.opener(mood: profile.mood, reason: reason), context: context, tools: tools)
        }

        let history = MixHistory(provider: context.provider ?? .defaultForBuild, following: reason == .refill ? context.currentTrack : nil)
        return try await PersonalMix.make(reason, context: context, tools: tools, history: history).plan
    }

    func handleUserRequest(_ utterance: String, context: DJContext, tools: DJTools) async throws -> DJResponseKind {
        let said = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        // “Play”, and nothing after it.
        if Self.isResumeCommand(said) { return .resume(spoken: "Here we go.") }

        if let target = Self.extractBanTarget(from: said, currentTrack: context.currentTrack) {
            let blocked = DJCandidateRanker.BanFilter([target])
            if let song = context.currentTrack, !blocked.matches(song) { return .say(DJLine.blocked(target)) }
            var context = context
            context.taste.bannedArtists.append(target)
            if let heading = context.activeDirection, blocked.matches(heading) { context.activeDirection = nil }
            let plan = try await planNextSet(reason: .earlySkip(context.currentTrack), context: context, tools: tools)
            return .play(DJPlan(tracks: plan.tracks, spokenIntro: DJLine.blocked(target), mood: plan.mood,
                                updatedDirection: context.activeDirection, discoveryTrackIDs: plan.discoveryTrackIDs))
        }

        let intent = Self.parseQueueIntent(from: said)
        let isQueue = intent.isQueue, wish = intent.innerUtterance
        func answer(_ plan: DJPlan) -> DJResponseKind { isQueue ? .queue(plan) : .play(plan) }

        if let shelf = MoodShelf.request(wish) {
            return answer(await shelf.plan(in: context, tools: tools, reason: .autonomous,
                                           line: DJLine.steering(to: shelf.direction, change: nil), queue: isQueue))
        }

        // “Something fresh and upbeat” is about both.
        if Self.isLocalDiscoveryRequest(wish) {
            if let profile = Self.matchMoodProfile(for: Self.stripDiscoveryCueWords(wish)) {
                return answer(await planMoodSet(profile: profile, utterance: wish, reason: .discoverFresh, isQueue: isQueue,
                                                line: DJLine.opener(answering: said, mood: profile.mood, reason: .discoverFresh),
                                                context: context, tools: tools))
            }
            let plan = try await planNextSet(reason: .discoverFresh, context: context, tools: tools)
            guard isQueue else { return .play(plan) }
            let first = Array(plan.tracks.prefix(4))
            return .queue(DJPlan(tracks: first, spokenIntro: plan.spokenIntro, mood: plan.mood, updatedDirection: context.activeDirection,
                                 discoveryTrackIDs: plan.discoveryTrackIDs.intersection(first.map(\.id))))
        }

        let cleaned = Self.stripPlaybackActionPrefixes(wish)
        let query = cleaned.isEmpty ? wish : cleaned
        // “Night Drive by Paper Moons” is a song before it is a mood.
        let named = Self.parseExplicitDirectTarget(from: query)
        if named == nil, let profile = Self.matchMoodProfile(for: query) {
            return answer(await planMoodSet(profile: profile, utterance: said, reason: .autonomous, isQueue: isQueue,
                                            line: DJLine.opener(answering: said, mood: profile.mood, reason: .autonomous),
                                            context: context, tools: tools))
        }
        return answer(await planDirectRequest(for: named ?? .freeform(query: query), said: said, query: query, isQueue: isQueue,
                                              context: context, tools: tools))
    }

    private static let playing = #"^(?:play|put\s+on|queue(?:\s+up)?|enqueue|add|spin|listen\s+to)\s+"#

    static func extractBanTarget(from utterance: String, currentTrack: Track? = nil,
                                 explicitOnly: Bool = false) -> String? {
        let stripped = stripLeadingWakeAndPolite(utterance.replacingOccurrences(of: "’", with: "'"))
        // “Play Don't Play by Travis Scott” blocks nobody.
        guard stripped.groups(playing) == nil else { return nil }

        let commands = #"never(?:\s+ever)?\s+play|don'?t(?:\s+ever)?\s+play|do\s+not(?:\s+ever)?\s+play|stop\s+playing|no\s+more|ban|block"#
        // Only a direct instruction can create a persistent block. A dislike
        // inferred by the planner can still steer the current set.
        let prefix = explicitOnly ? #"^(?:please\s+)?(?:"# + commands + ")"
            : #"(?:^|\b)(?:"# + commands + #"|i\s+hate|hate)"#
        guard var target = stripped.groups(prefix + #"\s+(.+)$"#)?.first?.bare else { return nil }
        // “Any more songs by”, “ever again please”: one after the other.
        for _ in 0..<2 { target = target.without(#"^(?:any\s+more|anymore|any|more|of|songs?\s+by|tracks?\s+by|music\s+by)\s+"#) }
        for _ in 0..<2 { target = target.without(#"\s+(?:ever\s+again|anymore|again|ever|please|for\s+me|in\s+my\s+mix|from\s+now\s+on)$"#) }
        target = target.bare
        let whoeverPlays: Set<String> = ["this", "this artist", "this band", "this guy", "this singer", "this group", "them", "him", "her"]
        if ["this song", "this track"].contains(target.lowercased()) { return currentTrack?.title }
        if whoeverPlays.contains(target.lowercased()) {
            guard let currentTrack else { return nil }
            let artist = primaryArtistDisplayName(from: currentTrack.artist)
            if !artist.isEmpty { return artist }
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
        let leaders = max(2, artists.count / 2)
        let profile = MoodProfile(
            directionLabel: direction.text,
            mood: DJLine.mood(in: direction.text) ?? mood(for: direction.text, activity: context.multimodal.activity),
            coreArtists: Array(artists.prefix(leaders)), discoveryArtists: Array(artists.dropFirst(leaders)), phrases: [], keywords: []
        )
        // Searching for a name also returns covers and lookalikes.
        let byArtist = DJTools(searchCatalog: { query, limit in
            let hits = try await tools.searchCatalog(query, limit + 3)
            let own = hits.filter { $0.artist.components(separatedBy: ", ").contains { SongRequest.likeness($0, query) >= 0.8 } }
            return Array((own.isEmpty && !artists.contains(query) ? hits : own).prefix(limit))
        }, fetchRelated: tools.fetchRelated, fetchNewReleases: tools.fetchNewReleases, searchPlaylists: tools.searchPlaylists)
        return await planMoodSet(profile: profile, utterance: direction.text, heading: direction, reason: reason, isQueue: isQueue,
                                 line: line, context: context, tools: byArtist)
    }

    private func planMoodSet(profile: MoodProfile, utterance: String, heading: Direction? = nil, reason: SetPlanReason,
                             isQueue: Bool, line: String, context: DJContext, tools: DJTools) async -> DJPlan {
        let blocked = DJCandidateRanker.BanFilter(context.taste.bannedArtists)
        let allowLongForm = Self.userExplicitlyRequestedLongForm(utterance)
        let targetCount = isQueue ? 4 : context.songCount

        let core = selectProfileArtists(from: profile.coreArtists, context: context, blocked: blocked, preferLoved: true)
        let discovery = selectProfileArtists(from: profile.discoveryArtists, excluding: core, context: context, blocked: blocked)
        var specs = core.enumerated().map { index, artist in
            SearchBatchSpec(query: artist, limit: 4, source: .core, tasteProximity: index == 0 ? 0.86 : 0.83)
        }
        specs += discovery.enumerated().map { index, artist in
            SearchBatchSpec(query: artist, limit: index == 0 ? 4 : 3, source: .discoveryBridge, tasteProximity: index == 0 ? 0.79 : 0.76)
        }
        if reason == .discoverFresh, let seed = discovery.first ?? core.first {
            let year = Calendar.current.component(.year, from: Date())
            specs.append(SearchBatchSpec(query: "\(seed) \(year)", limit: 4, source: .freshRelease, tasteProximity: 0.82, freshReleaseCutoffYear: year))
        }

        async let found = search(specs, tools: tools)
        async let released = isQueue ? [] : newReleases(within: reason == .discoverFresh ? 0.75 : 0.45, tools: tools)
        let (hits, fresh) = await (found, released)

        var candidates: [CandidateTrack] = []
        func add(_ more: [CandidateTrack]) { candidates += allowLongForm ? more : Self.withoutLongForms(more, \.track) }
        func usable() -> [CandidateTrack] { candidates.filter { !blocked.matches($0.track) } }
        add(hits)

        // A second step away from the best hit only where the first finds little.
        let first = usable()
        if !isQueue, let seed = (first.first { $0.source == .core } ?? first.first)?.track {
            let near = await related(to: seed, tools: tools)
            add(near)
            if usable().filter({ $0.source.isDiscovery }).count < 4,
               let bridge = near.map(\.track).first(where: {
                   $0.primaryArtistNormalized != seed.primaryArtistNormalized && !Self.isLongFormOrMixSpam($0)
               }) {
                let further = (try? await tools.fetchRelated(bridge, 5)) ?? []
                add(further.map { CandidateTrack(track: $0, source: .discoveryTwoHop, tasteProximity: 0.74) })
            }
        }

        // The catalogue may not have these artists. Try others of the mix, then the words themselves.
        if usable().count < min(4, targetCount) {
            let backup = selectProfileArtists(from: profile.coreArtists + profile.discoveryArtists, excluding: core + discovery,
                                              context: context, blocked: blocked)
            add(await search(backup.map { SearchBatchSpec(query: $0, limit: 4, source: .discoveryBridge, tasteProximity: 0.75) }, tools: tools))
        }
        if usable().count < 2 {
            let words = Self.stripPlaybackActionPrefixes(utterance)
            let hits = (try? await tools.searchCatalog(words.isEmpty ? profile.directionLabel : words, 6)) ?? []
            add(hits.map { CandidateTrack(track: $0, source: .core, tasteProximity: 0.72) })
        }

        let family = (profile.coreArtists + profile.discoveryArtists).filter { !blocked.matches($0) }.map { $0.lowercased() }
        add(DJPromptHelpers.scoreFreshReleases(fresh, context: context, reason: reason,
                                               relatedArtists: relatedArtistNames(from: candidates).union(family)))

        var scene = context
        scene.direction = heading ?? Direction.understand(utterance).map(Direction.init)
        scene.activeDirection = scene.direction?.text ?? utterance
        let ranked = DJCandidateRanker.rankAndMix(candidates: candidates, context: scene, reason: reason, targetCount: targetCount)

        var tracks = ranked.tracks
        // Whoever asks for jazz should first hear a name they would expect.
        if scene.direction?.hasNamedStyle != true, reason == .autonomous, let opener = tracks.firstIndex(where: { track in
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

    private func planDirectRequest(for target: DirectTarget, said: String, query: String, isQueue: Bool,
                                   context: DJContext, tools: DJTools) async -> DJPlan {
        let allowLongForm = Self.userExplicitlyRequestedLongForm(said)
        let blocked = DJCandidateRanker.BanFilter(context.taste.bannedArtists)
        let words = switch target {
        case .song(let title, let artist): "\(title) \(artist)"
        case .hyphenated(let partA, let partB): "\(partA) \(partB)"
        case .artist(let words), .freeform(let words): words
        }

        var hits = (try? await tools.searchCatalog(words, 8)) ?? []
        var best = Self.selectBestDirectMatch(from: hits, target: target, utterance: said, blocked: blocked)
        // Title and artist together can miss, or find only covers.
        if best?.isStrongMatch != true {
            let parts: [String] = switch target {
            case .song(let title, let artist): hits.isEmpty ? [artist, title] : [artist]
            case .hyphenated(let partA, let partB): [partA, partB]
            case .artist, .freeform: []
            }
            if !parts.isEmpty {
                var seen = Set(hits.map(\.id))
                hits += await parts.concurrently { (try? await tools.searchCatalog($0, 6)) ?? [] }.flatMap(\.self).filter { seen.insert($0.id).inserted }
                best = Self.selectBestDirectMatch(from: hits, target: target, utterance: said, blocked: blocked)
            }
        }
        let match = best?.track

        // “Queue Veridis Quo by Daft Punk” adds that song and no other.
        let isSong = switch target { case .song, .hyphenated: true; case .artist, .freeform: false }
        if isQueue, isSong, let match {
            return DJPlan(
                tracks: [match],
                spokenIntro: DJLine.opener(answering: said, mood: nil, reason: .autonomous),
                mood: mood(for: "\(match.title) \(match.artist) \(said)", activity: context.multimodal.activity),
                updatedDirection: context.activeDirection,
                directRequestTrackID: match.id
            )
        }

        let targetCount = isQueue ? 4 : context.songCount
        let artist = switch target {
        case .song(_, let artist), .artist(let artist): Self.normalizeForMatch(artist)
        case .hyphenated, .freeform: match.map { Self.normalizeForMatch($0.primaryArtistNormalized) } ?? ""
        }
        let allowUnofficial = Self.userRequestedUnofficialVariant(said)
        var candidates: [CandidateTrack] = []
        func add(_ more: [CandidateTrack]) { candidates += allowLongForm ? more : Self.withoutLongForms(more, \.track) }
        if let match { candidates.append(CandidateTrack(track: match, source: .core, tasteProximity: 1.0, isDirectRequest: true)) }
        for track in allowLongForm ? hits : Self.withoutLongForms(hits, \.self)
        where track.id != match?.id && track.normalizedDedupKey != match?.normalizedDedupKey
            && !blocked.matches(track) && (allowUnofficial || !Self.isHardUnofficialVariant(track)) {
            let isTheirs = !artist.isEmpty && Self.normalizeForMatch(track.artist).contains(artist)
            candidates.append(CandidateTrack(track: track, source: .core, tasteProximity: isTheirs ? 0.84 : 0.76))
        }

        let seed = match ?? context.currentTrack ?? context.taste.likedTracks.first ?? context.taste.recentTracks.first
        async let near = twoHops(from: seed, isDirectSeed: match != nil, tools: tools)
        async let released = isQueue ? [] : newReleases(within: 0.35, tools: tools)
        let (neighbours, fresh) = await (near, released)
        add(neighbours)

        if candidates.filter({ !blocked.matches($0.track) }).count < min(4, targetCount) {
            let artist = freshAdjacentArtist(for: context, blocked: blocked, excluding: [match?.artist, query, context.currentTrack?.artist])
            let hits = (try? await tools.searchCatalog(artist, 6)) ?? []
            add(hits.map { CandidateTrack(track: $0, source: .discoveryBridge, tasteProximity: 0.74) })
        }
        add(DJPromptHelpers.scoreFreshReleases(fresh, context: context, reason: .autonomous, relatedArtists: relatedArtistNames(from: candidates)))

        let ranked = DJCandidateRanker.rankAndMix(candidates: candidates, context: context, reason: .autonomous, targetCount: targetCount,
                                                  pinDirectRequestFirst: match != nil)
        let name = match.map { Self.primaryArtistDisplayName(from: $0.artist) } ?? ""
        return DJPlan(
            tracks: ranked.tracks,
            spokenIntro: match == nil ? DJLine.missed : DJLine.opener(answering: said, mood: nil, reason: .autonomous),
            mood: mood(for: "\(said) \(match?.artist ?? "")", activity: context.multimodal.activity),
            updatedDirection: isQueue ? context.activeDirection : name.isEmpty ? query : name,
            discoveryTrackIDs: ranked.discoveryTrackIDs,
            directRequestTrackID: match?.id
        )
    }

    private func twoHops(from seed: Track?, isDirectSeed: Bool, tools: DJTools) async -> [CandidateTrack] {
        guard let seed else { return [] }
        let near = isDirectSeed ? await related(to: seed, same: 0.85, other: 0.85, tools: tools) : await related(to: seed, tools: tools)
        guard let bridge = near.map(\.track).first(where: { $0.primaryArtistNormalized != seed.primaryArtistNormalized }) else { return near }
        let further = (try? await tools.fetchRelated(bridge, 6)) ?? []
        return near + further.map { CandidateTrack(track: $0, source: .discoveryTwoHop, tasteProximity: 0.72) }
    }

    // MARK: - Profile Artist Selection & Taste Seeding

    /// Two of them, and somebody who has played a lot lately only when there's nobody else.
    private func selectProfileArtists(from pool: [String], excluding: [String] = [], context: DJContext,
                                      blocked: DJCandidateRanker.BanFilter, preferLoved: Bool = false) -> [String] {
        let left = Set(excluding.map(Self.key)).union(skippedArtists(in: context.taste))
        let overplayed = Set(context.taste.recentPlayedArtistCounts.filter { $0.value >= 2 }.keys.map(Self.key))
        var ordered = pool.filter { !left.contains($0.lowercased()) && !blocked.matches($0) }
        if preferLoved {
            let loved = context.taste.artistLoveAffinities
            ordered = ordered.enumerated().sorted { lhs, rhs in
                let lhsLove = loved[lhs.element.lowercased()] ?? 0.0
                let rhsLove = loved[rhs.element.lowercased()] ?? 0.0
                if abs(lhsLove - rhsLove) > 1e-9 { return lhsLove > rhsLove }
                return lhs.offset < rhs.offset
            }.map(\.element)
        }
        var picks = Array(ordered.filter { !overplayed.contains($0.lowercased()) }.prefix(2))
        for artist in ordered where picks.count < 2 && !picks.contains(artist) { picks.append(artist) }
        return picks
    }

    private static func key(_ artist: String) -> String { artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    private func skippedArtists(in taste: TasteSnapshot) -> Set<String> {
        // “Title — Artist, Guest”
        let recent = taste.recentlySkipped.compactMap { line in
            line.range(of: " — ").map { separator in
                let artists = String(line[separator.upperBound...])
                return (artists.split(separator: ",").first.map(String.init) ?? artists).without("feat\\.")
            }
        }
        return Set((taste.artistSkipPenalties.filter { $0.value > 0 }.map(\.key) + recent).map(Self.key)).subtracting([""])
    }

    private func freshAdjacentArtist(for context: DJContext, blocked: DJCandidateRanker.BanFilter,
                                     excluding excluded: [String?]) -> String {
        let pool = switch context.timeOfDayLabel {
        case "morning": ["SAULT", "Little Simz", "Men I Trust", "Tom Misch", "L'Impératrice", "Cleo Sol"]
        case "midday": ["Floating Points", "Caribou", "Bicep", "Four Tet", "Maribou State", "Kiasmos"]
        case "late afternoon": ["Jungle", "Channel Tres", "Fred again..", "Anderson .Paak", "Blood Orange", "Toro y Moi"]
        case "evening": ["BADBADNOTGOOD", "Sade", "Hiatus Kaiyote", "Sampha", "James Blake", "Air"]
        default: ["Mount Kimbie", "Overmono", "Bonobo", "Burial", "Massive Attack", "Nujabes"]
        }
        let heard = skippedArtists(in: context.taste).union(context.taste.recentPlayedArtistCounts.keys.map { $0.lowercased() })
        let left = Set(excluded.compactMap { $0.map(Self.key) })
        let allowed = pool.filter { !blocked.matches($0) }
        let free = allowed.filter { !left.contains($0.lowercased()) }
        return free.first { !heard.contains($0.lowercased()) } ?? free.first ?? allowed.first ?? "Floating Points"
    }

    /// Parts of words count, too: “running”, “rainy”.
    private static let moodWords: [(MoodVibe, [String])] = [
        (.upbeat, ["run", "fast", "energy", "upbeat", "daft", "dance", "disco"]),
        (.golden, ["warm", "sunset", "golden", "vinyl", "soul", "acoustic", "mellow"]),
        (.twilight, ["night", "dark", "rain", "sleep", "midnight", "twilight"]),
        (.focus, ["focus", "work", "study", "minimal", "tycho", "instrumental", "coding"])
    ]

    private func mood(for text: String, activity: MotionActivityKind) -> MoodVibe {
        let text = text.lowercased()
        if let named = Self.moodWords.first(where: { $0.1.contains(where: text.contains) }) { return named.0 }
        return activity == .running || activity == .cycling ? .upbeat : .serene
    }

    // MARK: - Intent Parsing, Exact Match Scoring & Hygiene Helpers

    private static func primaryArtistDisplayName(from raw: String) -> String {
        (raw.split(separator: ",").first.map(String.init) ?? raw)
            .without(#"\s+(?:feat\.?|ft\.?|featuring)(?:\s|$).*$"#).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripLeadingWakeAndPolite(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .without(#"^(?:hey\s+mai|hi\s+mai|ok\s+mai|mai)[,\s]+"#)
            .without(#"^(?:can\s+you|could\s+you|would\s+you|please)\s+"#)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isPauseCommand(_ utterance: String) -> Bool {
        ["pause", "pause music", "pause the music", "pause playback", "pause this",
         "stop", "stop music", "stop the music", "stop playback", "hold on"]
            .contains(stripLeadingWakeAndPolite(utterance).lowercased().bare)
    }

    static func isResumeCommand(_ utterance: String) -> Bool {
        ["resume", "resume music", "resume the music", "resume playback",
         "unpause", "continue", "continue playing", "keep playing", "play", "start playing"]
            .contains(stripLeadingWakeAndPolite(utterance).lowercased().bare)
    }

    static func extractPreferenceNote(from utterance: String) -> String? {
        let stripped = stripLeadingWakeAndPolite(utterance)
        // At the start only, so “play Love Lockdown” isn't one.
        let openings = [
            "remember ", "note that ", "keep in mind ",
            "i love ", "i really love ", "i always love ", "i always like ",
            "i prefer ", "i really like ", "always play "
        ]
        return openings.contains(where: stripped.lowercased().hasPrefix) ? stripped : nil
    }

    private static let queueEnding = #"(?:to\s+(?:the\s+|my\s+)?queue|in\s+(?:the\s+|my\s+)?queue|up\s+next|after\s+this|next)[.!?]*$"#

    static func parseQueueIntent(from utterance: String) -> ParsedQueueIntent {
        let stripped = stripLeadingWakeAndPolite(utterance)
        if let rest = stripped.groups(#"^(?:queue\s+up|queue|enqueue|add\s+to\s+(?:the\s+|my\s+)?queue|up\s+next)\s+(.+)$"#)?.first {
            let inner = rest.trimmingCharacters(in: .whitespacesAndNewlines).without(#"\s+"# + queueEnding).bare
            if !inner.isEmpty { return ParsedQueueIntent(isQueue: true, innerUtterance: inner) }
        }
        if let inner = stripped.groups(#"^(?:add|put|play)\s+(.+?)\s+"# + queueEnding)?.first?.bare, !inner.isEmpty {
            return ParsedQueueIntent(isQueue: true, innerUtterance: inner)
        }

        // “Læg Vågner i nat på som den næste”, “spil så Hello med Adele bagefter”
        for pattern in [#"^(?:put|stick|add|throw|chuck|slip|play|læg|sæt|tilføj|spil|smid)\s+(?:så\s+)?(.+?)\s+(?:(?:at|to)\s+the\s+(?:front|top)(?:\s+of\s+(?:the\s+|my\s+)?(?:queue|list))?|on\s+after\s+this|afterwards|på\s+som\s+(?:den\s+)?næste|som\s+(?:den\s+)?næste|bagefter|i\s+kø(?:en)?|på\s+(?:køen|listen|bagefter)|næste\s+gang|efter\s+(?:den\s+her|denne|det\s+her))[.!?]*$"#,
                        #"^(?:after\s+this|bagefter|efter\s+(?:den\s+her|denne)|næste\s+gang)[,:]?\s+(?:please\s+)?(?:play|put\s+on|queue|spil|sæt|vil\s+jeg\s+høre)\s+(.+)$"#] {
            guard let inner = stripped.groups(pattern)?.first?.bare else { continue }
            let words = Direction.plain(inner)
            guard !words.isEmpty, !["it", "this", "that", "the", "den", "det", "something", "noget", "musik", "music"].contains(words[0]) || words.count > 1 && words[0] == "the" else { continue }
            return ParsedQueueIntent(isQueue: true, innerUtterance: inner)
        }
        return ParsedQueueIntent(isQueue: false, innerUtterance: stripped)
    }

    static func isLocalDiscoveryRequest(_ utterance: String) -> Bool {
        if DJPromptHelpers.isDiscoveryRequest(utterance) { return true }
        let lower = utterance.lowercased()
        if lower.contains(" by ") { return false }
        let extraCues = [
            "fresh music", "new music", "discover", "explore",
            "switch it up", "mix it up", "something different",
            "put me on", "recommend something",
            "fresh tracks", "new tracks", "fresh stuff", "new stuff",
            "something unexpected", "new indie", "fresh indie",
            "new electronic", "fresh electronic", "fresh soul", "new soul"
        ]
        return extraCues.contains { lower.contains($0) }
    }

    private static func stripDiscoveryCueWords(_ utterance: String) -> String {
        stripPlaybackActionPrefixes(utterance)
            .without(#"\b(?:surprise\s+me|something\s+fresh|something\s+new|something\s+different|something\s+unexpected|new\s+releases|fresh\s+releases|discover\s+something|switch\s+it\s+up|mix\s+it\s+up|put\s+me\s+onto|put\s+me\s+on|recommend\s+something)\b"#, leaving: " ")
            .without(#"\b(?:fresh|new|discover|explore)\b"#, leaving: " ")
            .without(#"\b(?:with|and|to|some|something)\b"#, leaving: " ")
            .without(#"\s+"#, leaving: " ").bare
    }

    private static func stripPlaybackActionPrefixes(_ utterance: String) -> String {
        stripLeadingWakeAndPolite(utterance)
            .without(#"^(?:remember\s+(?:that\s+)?|note\s+that\s+|keep\s+in\s+mind\s+)"#)
            .without(#"^(?:i\s+(?:really\s+|always\s+)?(?:love|like|prefer)|always\s+play)\s+"#)
            .without(#"^(?:play\s+me\s+some|play\s+me|play\s+some|play|put\s+on\s+some|put\s+on|listen\s+to\s+some|listen\s+to|switch\s+to|change\s+to|spin\s+some|spin|hear\s+some|hear|give\s+me\s+some|give\s+me|more\s+like)\s+"#)
            .without(#"^(?:some|a\s+little|the\s+song|the\s+track|a\s+song|a\s+track)\s+"#)
            .bare
    }

    private static func parseExplicitDirectTarget(from cleaned: String) -> DirectTarget? {
        let words = cleaned.bare
        if let parts = words.groups(#"^(.+?)\s+by\s+(.+)$"#)?.map(\.bare) {
            guard !parts[1].isEmpty else { return nil }
            let anything: Set<String> = [
                "", "music", "songs", "song", "tracks", "track", "something", "anything",
                "stuff", "tunes", "some music", "some songs", "some tracks"
            ]
            return anything.contains(parts[0].lowercased()) ? .artist(name: parts[1]) : .song(title: parts[0], artist: parts[1])
        }
        if let parts = words.groups(#"^(.+?)\s+[-—–]\s+(.+)$"#)?.map(\.bare), parts.allSatisfy({ $0.count >= 2 }) {
            return .hyphenated(partA: parts[0], partB: parts[1])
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
        // “A bit more energy, please” is about energy. The rest is manners.
        let grammaticalStops: Set<String> = [
            "a", "an", "the", "of", "to", "in", "on", "for", "my", "me", "it", "is", "and", "with", "into",
            "bit", "little", "more", "please", "some", "something", "anything", "i", "im", "we", "want", "need",
            "feel", "feeling", "like", "lets", "let", "us", "make", "bring", "turn", "up", "now", "can", "you"
        ]
        let words = lower.split { !$0.isLetter && !$0.isNumber && $0 != "&" }.map(String.init)
        let content = words.filter { !grammaticalStops.contains($0) }
        guard !content.isEmpty,
              Double(content.filter { moodVocabulary.contains($0) }.count) / Double(content.count) >= 0.65 else { return nil }

        var best: (profile: MoodProfile, score: Int)?
        for profile in moodProfiles {
            let score = profile.phrases.reduce(0) { $0 + (containsWordBoundedPhrase(lower, phrase: $1.0) ? $1.1 : 0) }
                + profile.keywords.reduce(0) { $0 + (words.contains($1.0) ? $1.1 : 0) }
            if score >= 3, score > best?.score ?? 0 { best = (profile, score) }
        }
        return best?.profile
    }

    private static func containsWordBoundedPhrase(_ haystack: String, phrase: String) -> Bool {
        // Most phrases aren't there at all, and this is quicker than the pattern.
        haystack.contains(phrase) && haystack.groups(#"(?<![\p{L}\p{N}_])"# + NSRegularExpression.escapedPattern(for: phrase) + #"(?![\p{L}\p{N}_])"#) != nil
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

    private static let spamPattern = try! NSRegularExpression(pattern: [
        #"\b\d+\s*(?:hours?|hrs?)\b"#,
        #"\b(?:full\s+album|full\s+set|full\s+mix|nonstop\s+mix|non-stop\s+mix|continuous\s+mix|megamix|playlist\s+mix|study\s+mix|focus\s+mix|dj\s+mix|compilation\s+mix)\b"#,
        #"\b(?:music\s+for\s+(?:deep\s+)?(?:focus|studying|study|work|sleep|reading|concentration))\b"#,
        #"\b(?:study\s+music|deep\s+focus\s+(?:music|beats|mix|playlist|session)|sleep\s+music|meditation\s+music)\b"#,
        #"\b(?:432\s*hz|528\s*hz|binaural\s+beats?|theta\s+waves?|alpha\s+waves?|white\s+noise|brown\s+noise|rain\s+sounds?)\b"#
    ].joined(separator: "|"), options: .caseInsensitive)

    private static let genericChannels: Set<String> = [
        "focus music channel", "study music lab", "deep focus lab",
        "ambient worlds", "meditation relax club", "lofi study radio",
        "sleep soundscapes", "relaxing music tv", "playlist mix tv",
        "nonstop party mixes"
    ]

    private static func fits(_ track: Track, _ pattern: NSRegularExpression) -> Bool {
        let text = "\(track.title) \(track.artist)".lowercased()
        return pattern.firstMatch(in: text, range: NSRange(location: 0, length: text.utf16.count)) != nil
    }

    static func isLongFormOrMixSpam(_ track: Track) -> Bool {
        // 11 minutes
        (track.durationSeconds ?? 0) > 660 || fits(track, spamPattern) || genericChannels.contains(track.primaryArtistNormalized)
    }

    /// All of them where nothing else is left.
    private static func withoutLongForms<Song>(_ songs: [Song], _ track: (Song) -> Track) -> [Song] {
        let standard = songs.filter { !isLongFormOrMixSpam(track($0)) }
        return standard.isEmpty ? songs : standard
    }

    private static func userRequestedUnofficialVariant(_ utterance: String) -> Bool {
        let lower = utterance.lowercased()
        let cues = ["cover", "karaoke", "slowed", "sped up", "nightcore", "8d audio", "tribute", "remix", "live", "reverb"]
        return cues.contains { containsWordBoundedPhrase(lower, phrase: $0) }
    }

    private static let unofficialPattern = try! NSRegularExpression(
        pattern: #"\b(?:karaoke|tribute|ringtone|nightcore|8d\s+audio|sped\s+up|slowed(?:\s*\+\s*reverb)?|cover(?:\s+version)?|piano\s+version|instrumental\s+version|lo-?fi\s+version)\b"#,
        options: .caseInsensitive)

    static func isHardUnofficialVariant(_ track: Track) -> Bool { fits(track, unofficialPattern) }

    /// Letters and digits, with one space between words.
    private static func plain(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: #"[^\p{L}\p{N}\s]"#, with: " ", options: .regularExpression)
            .without(#"\s+"#, leaving: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalizeForMatch(_ raw: String) -> String {
        let cleaned = plain(raw.without(#"\s*[\(\[][^\)\]]*[\)\]]"#))
        return cleaned.isEmpty ? key(raw) : cleaned
    }

    private static func tokenOverlapRatio(_ a: String, _ b: String) -> Double {
        let ta = Set(a.split(separator: " ")), tb = Set(b.split(separator: " "))
        return ta.isEmpty ? 0 : Double(ta.intersection(tb).count) / Double(ta.count)
    }

    private static func scoreSongMatch(track: Track, reqTitle: String, reqArtist: String) -> (score: Double, matchedBoth: Bool) {
        let title = normalizeForMatch(reqTitle), artist = normalizeForMatch(reqArtist)
        let trackTitle = normalizeForMatch(track.title), fullTitle = plain(track.title)
        let primaryArtist = normalizeForMatch(track.primaryArtistNormalized), fullArtist = normalizeForMatch(track.artist)

        let titleScore = if trackTitle == title || fullTitle == title {
            6.0
        } else if !title.isEmpty && (trackTitle.contains(title) || fullTitle.contains(title)) {
            4.0
        } else {
            tokenOverlapRatio(title, fullTitle) * 3.2
        }
        let artistScore = if primaryArtist == artist || fullArtist == artist {
            5.0
        } else if !artist.isEmpty && (fullArtist.contains(artist) || artist.contains(primaryArtist) && !primaryArtist.isEmpty) {
            4.2
        } else {
            tokenOverlapRatio(artist, fullArtist) * 3.0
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
        let allowed = hits.filter { !blocked.matches($0) }
        let allowLongForm = userExplicitlyRequestedLongForm(utterance)
        let allowUnofficial = userRequestedUnofficialVariant(utterance)
        let unasked = ["remix", "live", "acoustic"].filter { !containsWordBoundedPhrase(utterance.lowercased(), phrase: $0) }

        var best: ScoredDirectMatch?
        for (index, track) in (allowLongForm ? allowed : withoutLongForms(allowed, \.self)).enumerated() {
            var score = 0.0
            var strong = false

            switch target {
            case .song(let title, let artist):
                (score, strong) = scoreSongMatch(track: track, reqTitle: title, reqArtist: artist)

            case .hyphenated(let partA, let partB):
                let ab = scoreSongMatch(track: track, reqTitle: partB, reqArtist: partA)
                let ba = scoreSongMatch(track: track, reqTitle: partA, reqArtist: partB)
                (score, strong) = ab.score >= ba.score ? ab : ba

            case .artist(let name):
                let wanted = normalizeForMatch(name), artist = normalizeForMatch(track.artist)
                if normalizeForMatch(track.primaryArtistNormalized) == wanted || artist == wanted {
                    (score, strong) = (6.0, true)
                } else if !wanted.isEmpty && artist.contains(wanted) {
                    (score, strong) = (4.5, true)
                } else {
                    score = tokenOverlapRatio(wanted, artist) * 3.0
                }

            case .freeform(let query):
                let wanted = normalizeForMatch(query), title = normalizeForMatch(track.title), artist = normalizeForMatch(track.artist)
                if normalizeForMatch(track.primaryArtistNormalized) == wanted || title == wanted {
                    (score, strong) = (6.0, true)
                } else if !wanted.isEmpty && (title.contains(wanted) || artist.contains(wanted)) {
                    (score, strong) = (4.0, true)
                } else {
                    score = tokenOverlapRatio(wanted, "\(title) \(artist)") * 3.2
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
            for variant in unasked where containsWordBoundedPhrase(track.title.lowercased(), phrase: variant) { score -= 1.2 }

            // Preserve catalog ordering as a light tie-breaker among equally strong matches
            score -= Double(index) * 0.05

            if best.map({ score > $0.score }) ?? true {
                best = ScoredDirectMatch(track: track, score: score, isStrongMatch: strong)
            }
        }

        return best
    }
}

private extension String {
    /// Without what fits this pattern, in upper or lower case.
    func without(_ pattern: String, leaving filler: String = "") -> String {
        replacingOccurrences(of: pattern, with: filler, options: [.regularExpression, .caseInsensitive])
    }

    /// The groups of the first match, in upper or lower case.
    func groups(_ pattern: String) -> [String]? {
        let text = self as NSString
        guard let match = try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
            .firstMatch(in: self, range: NSRange(location: 0, length: text.length)) else { return nil }
        return (1..<match.numberOfRanges).map { text.substring(with: match.range(at: $0)) }
    }

    /// No spaces or punctuation around it.
    var bare: String { trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) }
}
