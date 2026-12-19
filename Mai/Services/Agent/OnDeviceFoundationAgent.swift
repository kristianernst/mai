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
    @Guide(description: "2 to 4 real music artist or song search queries (e.g. 'Khruangbin', 'Daft Punk Instant Crush', 'Bonobo', 'Men I Trust'). Never generic meditation words like 'textures', 'ambience', or '432hz'.")
    var searchQueries: [String]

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
            reasonLine = "Curate a real 4-track music arc for \(context.timeOfDayLabel) using real artists or songs."
        case .earlySkip(let skipped):
            reasonLine = "The listener skipped \"\(skipped?.summaryLine ?? "the last track")\" early. Pivot cleanly to different real artists."
        case .refill:
            reasonLine = "Seamlessly continue the set with fresh tracks by real artists matching the current arc."
        }

        let prompt = """
        \(reasonLine)
        Active direction: \(context.activeDirection ?? "tasteful indie, electronic, soul, or alternative matching the time of day").
        Recent listens: \(context.taste.recentTracks.prefix(6).map(\.summaryLine).joined(separator: "; ")).
        Liked anchors: \(context.taste.likedTracks.prefix(6).map(\.summaryLine).joined(separator: "; ")).
        Loved: \(context.taste.recentlyLoved.prefix(5).joined(separator: "; ")).
        Taste notes: \(context.taste.preferenceNotes.prefix(6).joined(separator: "; ")).
        Avoid / banned: \(context.taste.bannedArtists.prefix(6).joined(separator: "; ")).
        Recently skipped: \(context.taste.recentlySkipped.prefix(4).joined(separator: "; ")).
        """

        let session = makeSession()
        let response = try await session.respond(to: prompt, generating: OnDeviceCuratedSet.self)
        return await materializePlan(
            from: response.content,
            context: context,
            tools: tools,
            directUserQuery: nil,
            directionOverride: nil
        )
    }

    func handleUserRequest(_ utterance: String, context: DJContext, tools: DJTools) async throws -> DJResponseKind {
        guard SystemLanguageModel.default.isAvailable else {
            throw MaiError.onDeviceModelUnavailable("Apple Intelligence isn't available on this device.")
        }

        let directQuery = Self.extractDirectQuery(from: utterance)
        let prompt = """
        Listener said: "\(utterance)"
        Currently playing: \(context.currentTrack?.summaryLine ?? "nothing").
        Time of day: \(context.timeOfDayLabel).
        Choose the right action. If they asked for a specific song, artist, album, or genre, include that exact artist/song name in searchQueries.
        """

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
            let plan = await materializePlan(
                from: out,
                context: context,
                tools: tools,
                directUserQuery: directQuery,
                directionOverride: utterance
            )
            return .queue(plan)
        case .play:
            let plan = await materializePlan(
                from: out,
                context: context,
                tools: tools,
                directUserQuery: directQuery,
                directionOverride: utterance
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
            For searchQueries, ALWAYS output real recording artists, real songs, or crisp genre + artist queries (e.g. "Khruangbin", "Parcels", "Daft Punk Instant Crush", "Nujabes", "Men I Trust", "Bonobo", "Kaytranada").
            NEVER output vague meditation/stock-audio phrases like "morning textures", "soft ambience", "harmonic exploration", or "432hz".
            Keep spokenLine to 1 crisp, natural sentence—calm, effortless, never cheesy radio clichés.
            """
        )
    }

    private func materializePlan(
        from output: OnDeviceCuratedSet,
        context: DJContext,
        tools: DJTools,
        directUserQuery: String?,
        directionOverride: String?
    ) async -> DJPlan {
        var collected: [Track] = []
        var seen = Set<String>()

        func appendUnique(_ tracks: [Track], cap: Int = 8) {
            for t in tracks where seen.insert(t.id).inserted {
                collected.append(t)
                if collected.count >= cap { break }
            }
        }

        // 1. Honor explicit user requests directly first, then expand into a cohesive radio arc
        if let directQuery = directUserQuery, !directQuery.isEmpty {
            let directHits = (try? await tools.searchCatalog(directQuery, 5)) ?? []
            if let topMatch = directHits.first {
                appendUnique([topMatch])
                let radio = (try? await tools.fetchRelated(topMatch, 7)) ?? []
                appendUnique(radio)
                appendUnique(Array(directHits.dropFirst()))
            }
        }

        // 2. If still under 6 tracks (or autonomous flow), run model queries in parallel
        if collected.count < 6 {
            let modelQueries = output.searchQueries
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && !Self.isGenericMeditationQuery($0) }

            let fallbackSeeds = Self.curatedRealArtists(for: context.timeOfDayLabel)
            let queries = Array((modelQueries.isEmpty ? fallbackSeeds : modelQueries).prefix(4))

            let batches: [(Int, [Track])] = await withTaskGroup(of: (Int, [Track]).self) { group in
                for (idx, q) in queries.enumerated() {
                    group.addTask {
                        let hits = (try? await tools.searchCatalog(q, 4)) ?? []
                        return (idx, hits)
                    }
                }
                var out: [(Int, [Track])] = []
                for await batch in group { out.append(batch) }
                return out.sorted { $0.0 < $1.0 }
            }

            // Interleave top picks across queries for variety rather than 5 tracks from one artist
            for rank in 0..<4 {
                for (_, hits) in batches where hits.indices.contains(rank) {
                    appendUnique([hits[rank]])
                    if collected.count >= 8 { break }
                }
                if collected.count >= 8 { break }
            }
        }

        // 3. Final safety floor via related radio or reliable real artist query
        if collected.isEmpty, let seed = context.currentTrack ?? context.taste.likedTracks.first ?? context.taste.recentTracks.first {
            let related = (try? await tools.fetchRelated(seed, 6)) ?? []
            appendUnique(related)
        }
        if collected.isEmpty {
            let backup = Self.curatedRealArtists(for: context.timeOfDayLabel).first ?? "Khruangbin"
            let hits = (try? await tools.searchCatalog(backup, 6)) ?? []
            appendUnique(hits)
        }

        let spoken = output.spokenLine.trimmingCharacters(in: .whitespacesAndNewlines)
        return DJPlan(
            tracks: collected,
            spokenIntro: spoken.isEmpty ? nil : spoken,
            mood: output.mood.moodVibe,
            updatedDirection: directionOverride ?? context.activeDirection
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
        let query: String
        let line: String
        switch reason {
        case .earlySkip:
            query = context.currentVibe.energy > 0.55 ? "Khruangbin" : "Parcels"
            line = "Shifting the feel."
        case .autonomous, .refill:
            query = context.activeDirection ?? defaultQuery(for: context.timeOfDayLabel)
            line = "Easing into the \(context.timeOfDayLabel)."
        }

        var picks = (try? await tools.searchCatalog(query, 6)) ?? []
        if let first = picks.first, picks.count < 4 {
            let related = (try? await tools.fetchRelated(first, 5)) ?? []
            picks.append(contentsOf: related)
        }
        if picks.isEmpty, let seed = context.taste.likedTracks.first ?? context.taste.recentTracks.first {
            picks = (try? await tools.fetchRelated(seed, 5)) ?? [seed]
        }

        return DJPlan(
            tracks: picks,
            spokenIntro: line,
            mood: mood(for: query),
            updatedDirection: context.activeDirection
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
        if lower.contains("never play") || lower.contains("ban") || lower.contains("don't play") {
            await tools.saveTasteNote(utterance, true)
            let plan = try await planNextSet(reason: .earlySkip(context.currentTrack), context: context, tools: tools)
            return .play(DJPlan(
                tracks: plan.tracks,
                spokenIntro: "Noted—moving away from that lane.",
                mood: plan.mood,
                updatedDirection: plan.updatedDirection
            ))
        }
        if lower.contains("remember") || lower.contains("always") || lower.contains("love") {
            await tools.saveTasteNote(utterance, false)
        }

        let cleaned = OnDeviceFoundationAgent.extractDirectQuery(from: utterance) ?? utterance
        var hits = (try? await tools.searchCatalog(cleaned, 4)) ?? []
        if let seed = hits.first {
            let radio = (try? await tools.fetchRelated(seed, 6)) ?? []
            hits = [seed] + radio + Array(hits.dropFirst())
        }
        return .play(DJPlan(
            tracks: hits,
            spokenIntro: "Got it. Shifting there now.",
            mood: mood(for: utterance),
            updatedDirection: utterance
        ))
    }

    private func defaultQuery(for timeOfDay: String) -> String {
        switch timeOfDay {
        case "morning": "Khruangbin"
        case "midday": "Tycho"
        case "late afternoon": "Kaytranada"
        case "evening": "Frank Ocean"
        default: "Nujabes"
        }
    }

    private func mood(for text: String) -> MoodVibe {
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
        return .serene
    }
}
