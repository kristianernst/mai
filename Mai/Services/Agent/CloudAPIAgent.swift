import Foundation

/// Single clean OpenAI-compatible Cloud Agent with grounded tool-calling (`search_catalog`,
/// `fetch_related`, `fetch_new_releases`, `save_taste_note`). Activated automatically when the user adds an API key.
final class CloudAPIAgent: AgentEngine, @unchecked Sendable {
    private let apiKeyProvider: @Sendable () async -> String

    init(apiKeyProvider: @escaping @Sendable () async -> String) {
        self.apiKeyProvider = apiKeyProvider
    }

    func planNextSet(reason: SetPlanReason, context: DJContext, tools: DJTools) async throws -> DJPlan {
        let lead: String
        switch reason {
        case .autonomous:
            lead = "Curate an 8-track musical arc autonomously, blending familiar taste anchors with out-of-network discovery and fresh releases."
        case .earlySkip(let skipped):
            lead = "The listener skipped \"\(skipped?.summaryLine ?? "the last track")\" early. Pivot into a fresher 8-track direction."
        case .refill:
            lead = "Extend the current musical arc seamlessly with 8 fresh tracks."
        case .discoverFresh:
            lead = "Explore fresh, newly released music and adjacent artists close to the listener's taste. Use `fetch_new_releases`, `fetch_related`, and adjacent-scene `search_catalog` calls."
        }

        let prompt = """
        \(lead)
        Time of day: \(context.timeOfDayLabel)
        \(Self.contextSignalsPrompt(for: context))
        Active direction: \(context.activeDirection ?? "autonomous flow matching listener taste")
        Current track: \(context.currentTrack.map { "id=\($0.id) | \($0.summaryLine)" } ?? "none")
        Recent listens: \(context.taste.recentTracks.prefix(8).map { "id=\($0.id) | \($0.summaryLine)" }.joined(separator: "; "))
        Liked songs: \(context.taste.likedTracks.prefix(10).map { "id=\($0.id) | \($0.summaryLine)" }.joined(separator: "; "))
        Completed listens: \(context.taste.recentlyCompleted.prefix(6).joined(separator: "; "))
        Loved tracks: \(context.taste.recentlyLoved.prefix(6).joined(separator: "; "))
        Saved taste notes: \(context.taste.preferenceNotes.prefix(10).joined(separator: "; "))
        Banned / avoid: \(context.taste.bannedArtists.prefix(10).joined(separator: "; "))
        Early skips to steer away from: \(context.taste.recentlySkipped.prefix(5).joined(separator: "; "))

        Use `search_catalog`, `fetch_related`, or `fetch_new_releases` to verify real playable track IDs before returning your JSON plan.
        """

        let result = try await runLoop(userPrompt: prompt, context: context, tools: tools)
        return resolvePlan(
            result,
            context: context,
            reason: reason,
            pinDirectRequestFirst: false,
            fallbackDirection: context.activeDirection
        )
    }

    func handleUserRequest(_ utterance: String, context: DJContext, tools: DJTools) async throws -> DJResponseKind {
        let isDiscovery = DJPromptHelpers.isDiscoveryRequest(utterance)
        let requestReason: SetPlanReason = isDiscovery ? .discoverFresh : .autonomous
        let pinDirectFirst = !isDiscovery && (OnDeviceFoundationAgent.extractDirectQuery(from: utterance) != nil)

        let prompt = """
        The listener just said: "\(utterance)"
        Currently playing: \(context.currentTrack.map { "id=\($0.id) | \($0.summaryLine)" } ?? "nothing")
        Time of day: \(context.timeOfDayLabel)
        \(Self.contextSignalsPrompt(for: context))
        Saved taste notes: \(context.taste.preferenceNotes.prefix(8).joined(separator: "; "))
        Banned / avoid: \(context.taste.bannedArtists.prefix(8).joined(separator: "; "))

        If changing music, call `search_catalog`, `fetch_related`, or `fetch_new_releases` to pick verified track IDs.
        If they expressed a durable taste rule or ban, call `save_taste_note`.
        """

        let result = try await runLoop(userPrompt: prompt, context: context, tools: tools)
        let spoken = result.payload.spokenLine?.trimmingCharacters(in: .whitespacesAndNewlines)

        switch (result.payload.action ?? "play").lowercased() {
        case "pause":
            return .pause(spoken: spoken)
        case "resume":
            return .resume(spoken: spoken)
        case "say", "speak_only":
            return .say(spoken ?? "Here whenever you want to steer.")
        case "queue":
            return .queue(resolvePlan(
                result,
                context: context,
                reason: requestReason,
                pinDirectRequestFirst: pinDirectFirst,
                fallbackDirection: utterance
            ))
        default:
            return .play(resolvePlan(
                result,
                context: context,
                reason: requestReason,
                pinDirectRequestFirst: pinDirectFirst,
                fallbackDirection: utterance
            ))
        }
    }

    // MARK: - OpenAI Tool-Calling Loop

    private struct LoopResult {
        var payload: CloudPlanJSON
        var discoveredByID: [String: Track]
        var discoveryOrder: [Track]
        var discoveredSources: [String: CandidateSource]
    }

    private enum ParsedToolCall: Sendable {
        case searchCatalog(query: String)
        case fetchRelated(seed: Track?)
        case fetchNewReleases(limit: Int)
        case saveTasteNote(note: String, isBan: Bool)
        case unknown
    }

    private struct ToolCallRequest: Sendable {
        let index: Int
        let callID: String
        let call: ParsedToolCall
    }

    private struct DiscoveredToolTrack: Sendable {
        let track: Track
        let source: CandidateSource
    }

    private struct ToolCallOutcome: Sendable {
        let index: Int
        let callID: String
        let content: String
        let discoveredTracks: [DiscoveredToolTrack]
    }

    private func runLoop(userPrompt: String, context: DJContext, tools: DJTools) async throws -> LoopResult {
        let apiKey = await apiKeyProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else {
            throw MaiError.missingConfiguration("Add an API key in Settings to enable Cloud intelligence.")
        }

        let url = URL(string: "https://api.openai.com/v1/chat/completions")!

        var messages: [[String: Any]] = [
            ["role": "system", "content": Self.systemPrompt],
            ["role": "user", "content": userPrompt]
        ]

        let toolDefs: [[String: Any]] = [
            [
                "type": "function",
                "function": [
                    "name": "search_catalog",
                    "description": "Search the user's connected music catalog and return real playable track IDs.",
                    "parameters": [
                        "type": "object",
                        "properties": [
                            "query": ["type": "string", "description": "Artist, track, or sonic vibe query"]
                        ],
                        "required": ["query"]
                    ]
                ]
            ],
            [
                "type": "function",
                "function": [
                    "name": "fetch_related",
                    "description": "Fetch related radio tracks seeded by a known track_id.",
                    "parameters": [
                        "type": "object",
                        "properties": [
                            "track_id": ["type": "string"]
                        ],
                        "required": ["track_id"]
                    ]
                ]
            ],
            [
                "type": "function",
                "function": [
                    "name": "fetch_new_releases",
                    "description": "Fetch newly released catalog tracks to inject fresh drops near the listener's taste.",
                    "parameters": [
                        "type": "object",
                        "properties": [
                            "limit": ["type": "integer", "description": "Maximum number of new releases to fetch (1-12, default 10)"]
                        ]
                    ]
                ]
            ],
            [
                "type": "function",
                "function": [
                    "name": "save_taste_note",
                    "description": "Persist a lasting musical preference or artist ban to on-device memory.",
                    "parameters": [
                        "type": "object",
                        "properties": [
                            "note": ["type": "string"],
                            "is_ban": ["type": "boolean"]
                        ],
                        "required": ["note", "is_ban"]
                    ]
                ]
            ]
        ]

        var discoveredByID: [String: Track] = [:]
        var discoveredSources: [String: CandidateSource] = [:]
        if let cur = context.currentTrack {
            discoveredByID[cur.id] = cur
            discoveredSources[cur.id] = .core
        }
        for t in context.taste.recentTracks + context.taste.likedTracks {
            discoveredByID[t.id] = t
            discoveredSources[t.id] = .core
        }
        var discoveryOrder: [Track] = []

        for _ in 0..<4 {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 15
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

            let body: [String: Any] = [
                "model": "gpt-4.1-mini",
                "messages": messages,
                "tools": toolDefs,
                "temperature": 0.7
            ]
            req.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                let errText = String(data: data, encoding: .utf8) ?? "Unknown error"
                throw MaiError.networkFailure("Cloud API error: \(errText)")
            }

            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = json["choices"] as? [[String: Any]],
                  let message = choices.first?["message"] as? [String: Any] else {
                throw MaiError.networkFailure("Malformed Cloud API response.")
            }

            messages.append(message)

            if let toolCalls = message["tool_calls"] as? [[String: Any]], !toolCalls.isEmpty {
                var requests: [ToolCallRequest] = []
                requests.reserveCapacity(toolCalls.count)

                for (idx, call) in toolCalls.enumerated() {
                    let callID = call["id"] as? String ?? UUID().uuidString
                    let fn = call["function"] as? [String: Any]
                    let name = fn?["name"] as? String ?? ""
                    let argsStr = fn?["arguments"] as? String ?? "{}"
                    let args = (try? JSONSerialization.jsonObject(with: Data(argsStr.utf8)) as? [String: Any]) ?? [:]

                    let parsed: ParsedToolCall
                    switch name {
                    case "search_catalog":
                        parsed = .searchCatalog(query: args["query"] as? String ?? "")
                    case "fetch_related":
                        let trackID = args["track_id"] as? String ?? ""
                        let cleanID = trackID.split(separator: ":").last.map(String.init) ?? trackID
                        let seed = discoveredByID[trackID] ?? discoveredByID[cleanID]
                        parsed = .fetchRelated(seed: seed)
                    case "fetch_new_releases":
                        let requested = (args["limit"] as? Int) ?? 10
                        parsed = .fetchNewReleases(limit: max(1, min(12, requested)))
                    case "save_taste_note":
                        let note = args["note"] as? String ?? ""
                        let isBan = args["is_ban"] as? Bool ?? false
                        parsed = .saveTasteNote(note: note, isBan: isBan)
                    default:
                        parsed = .unknown
                    }
                    requests.append(ToolCallRequest(index: idx, callID: callID, call: parsed))
                }

                // Execute all tool_calls concurrently and merge in deterministic request order
                let outcomes: [ToolCallOutcome] = await withTaskGroup(of: ToolCallOutcome.self) { group in
                    for request in requests {
                        group.addTask {
                            await Self.executeParsedTool(request, tools: tools)
                        }
                    }
                    var collected: [ToolCallOutcome] = []
                    collected.reserveCapacity(requests.count)
                    for await outcome in group {
                        collected.append(outcome)
                    }
                    return collected.sorted { $0.index < $1.index }
                }

                for outcome in outcomes {
                    for entry in outcome.discoveredTracks {
                        let track = entry.track
                        if discoveredByID[track.id] == nil {
                            discoveryOrder.append(track)
                        }
                        discoveredByID[track.id] = track
                        if let existing = discoveredSources[track.id] {
                            // Never overwrite an existing `.core` provenance with `.freshRelease` or discovery
                            if existing != .core && entry.source == .freshRelease {
                                discoveredSources[track.id] = .freshRelease
                            }
                        } else {
                            discoveredSources[track.id] = entry.source
                        }
                    }
                    messages.append([
                        "role": "tool",
                        "tool_call_id": outcome.callID,
                        "content": outcome.content
                    ])
                }
                continue
            }

            let content = message["content"] as? String ?? "{}"
            return LoopResult(
                payload: parsePlanJSON(from: content),
                discoveredByID: discoveredByID,
                discoveryOrder: discoveryOrder,
                discoveredSources: discoveredSources
            )
        }

        return LoopResult(
            payload: CloudPlanJSON(),
            discoveredByID: discoveredByID,
            discoveryOrder: discoveryOrder,
            discoveredSources: discoveredSources
        )
    }

    private static func executeParsedTool(
        _ request: ToolCallRequest,
        tools: DJTools
    ) async -> ToolCallOutcome {
        switch request.call {
        case .searchCatalog(let query):
            let hits = (try? await tools.searchCatalog(query, 6)) ?? []
            let content = hits.isEmpty
                ? "No matching tracks found."
                : hits.map { formatToolTrack($0) }.joined(separator: "\n")
            return ToolCallOutcome(
                index: request.index,
                callID: request.callID,
                content: content,
                discoveredTracks: hits.map { DiscoveredToolTrack(track: $0, source: .core) }
            )

        case .fetchRelated(let seed):
            guard let seed else {
                return ToolCallOutcome(
                    index: request.index,
                    callID: request.callID,
                    content: "Unknown track_id; call search_catalog first.",
                    discoveredTracks: []
                )
            }
            let hits = (try? await tools.fetchRelated(seed, 6)) ?? []
            let seedArtist = seed.primaryArtistNormalized
            let discovered = hits.map { track -> DiscoveredToolTrack in
                let isDifferentArtist = track.primaryArtistNormalized != seedArtist
                return DiscoveredToolTrack(track: track, source: isDifferentArtist ? .discoveryTwoHop : .core)
            }
            let content = hits.isEmpty
                ? "No related tracks found."
                : hits.map { formatToolTrack($0) }.joined(separator: "\n")
            return ToolCallOutcome(
                index: request.index,
                callID: request.callID,
                content: content,
                discoveredTracks: discovered
            )

        case .fetchNewReleases(let limit):
            let hits = (try? await tools.fetchNewReleases(limit)) ?? []
            let content = hits.isEmpty
                ? "No new releases available right now."
                : hits.map { formatToolTrack($0) }.joined(separator: "\n")
            return ToolCallOutcome(
                index: request.index,
                callID: request.callID,
                content: content,
                discoveredTracks: hits.map { DiscoveredToolTrack(track: $0, source: .freshRelease) }
            )

        case .saveTasteNote(let note, let isBan):
            await tools.saveTasteNote(note, isBan)
            return ToolCallOutcome(
                index: request.index,
                callID: request.callID,
                content: "Saved.",
                discoveredTracks: []
            )

        case .unknown:
            return ToolCallOutcome(
                index: request.index,
                callID: request.callID,
                content: "Unknown tool.",
                discoveredTracks: []
            )
        }
    }

    private static let systemPrompt = """
    You are Mai, a warm, deeply tasteful personal music selector and autonomous DJ.
    Rules:
    - Always call `search_catalog`, `fetch_related`, or `fetch_new_releases` to pick verified track IDs when curating or changing music.
    - Balance familiar taste anchors with out-of-network discovery (cross-artist `fetch_related` walks and `fetch_new_releases` near the listener's taste).
    - Adapt to the listener's time of day, exploration temperature, stagnation signals, and avoid overplayed artists.
    - Keep `spoken_line` to 1 crisp, natural sentence (under 18 words). Zero radio clichés.
    - When done with tools, respond ONLY with JSON:
      {
        "action": "play" | "queue" | "pause" | "resume" | "say",
        "track_ids": ["id1", "id2", "..."],
        "spoken_line": "one crisp sentence",
        "mood": "serene" | "twilight" | "golden" | "focus" | "upbeat",
        "direction": "optional short vibe summary"
      }
    """

    private static func contextSignalsPrompt(for context: DJContext) -> String {
        let explorationPct = Int((context.taste.explorationTemperature * 100).rounded())
        let overplayed = DJPromptHelpers.overplayedArtistsSummary(from: context.taste)

        // Keep CoreMotion activity, audio output route, and ambient brightness 100% on-device.
        var lines: [String] = [
            "Exploration temperature: \(explorationPct)%"
        ]
        if context.taste.isStagnating {
            lines.append("STAGNATION DETECTED: pivot boldly to a fresh adjacent scene!")
        }
        if !overplayed.isEmpty {
            lines.append("Overplayed artists to avoid: \(overplayed)")
        }
        if let wasInstrumental = context.lastTrackWasInstrumental {
            lines.append(
                wasInstrumental
                    ? "Last track was instrumental (keep spacious flow when fitting)"
                    : "Last track had vocals"
            )
        }
        return lines.joined(separator: "\n")
    }

    private static func formatToolTrack(_ track: Track) -> String {
        if let year = track.releaseYear {
            return "id=\(track.id) | \(track.summaryLine) (\(year))"
        }
        return "id=\(track.id) | \(track.summaryLine)"
    }

    private func parsePlanJSON(from raw: String) -> CloudPlanJSON {
        let cleaned: String
        if let start = raw.firstIndex(of: "{"), let end = raw.lastIndex(of: "}") {
            cleaned = String(raw[start...end])
        } else {
            cleaned = raw
        }
        if let data = cleaned.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(CloudPlanJSON.self, from: data) {
            return decoded
        }
        return CloudPlanJSON()
    }

    private func resolvePlan(
        _ result: LoopResult,
        context: DJContext,
        reason: SetPlanReason,
        pinDirectRequestFirst: Bool,
        fallbackDirection: String?
    ) -> DJPlan {
        let ids = result.payload.trackIDs ?? []
        var candidates: [CandidateTrack] = []
        var seen = Set<String>()

        // Preserve the model's explicit ordering via descending high tasteProximity
        for rawID in ids {
            let resolved: Track?
            if let direct = result.discoveredByID[rawID] {
                resolved = direct
            } else {
                let cleanID = rawID.split(separator: ":").last.map(String.init) ?? rawID
                resolved = result.discoveredByID[cleanID]
            }
            guard let track = resolved, seen.insert(track.id).inserted else { continue }
            let idx = candidates.count
            let proximity = max(0.82, 1.0 - Double(idx) * 0.02)
            let source = result.discoveredSources[track.id] ?? .core
            candidates.append(CandidateTrack(
                track: track,
                source: source,
                tasteProximity: proximity,
                isDirectRequest: pinDirectRequestFirst && idx == 0
            ))
        }

        // Include remaining discovered tracks as backfill for bans, exposure cooldowns, and author diversity
        var backfilledFreshReleases: [Track] = []
        for track in result.discoveryOrder where seen.insert(track.id).inserted {
            let source = result.discoveredSources[track.id] ?? .core
            if source == .freshRelease {
                backfilledFreshReleases.append(track)
            } else {
                candidates.append(CandidateTrack(
                    track: track,
                    source: source,
                    tasteProximity: 0.74
                ))
            }
        }

        if !backfilledFreshReleases.isEmpty {
            let relatedArtists = Set(
                candidates
                    .filter { $0.source != .freshRelease }
                    .map(\.track.primaryArtistNormalized)
                    .filter { !$0.isEmpty }
            )
            candidates.append(contentsOf: DJPromptHelpers.scoreFreshReleases(
                backfilledFreshReleases,
                context: context,
                reason: reason,
                relatedArtists: relatedArtists
            ))
        }

        let directTrackID = pinDirectRequestFirst
            ? candidates.first(where: \.isDirectRequest)?.track.id
            : nil

        let ranked = DJCandidateRanker.rankAndMix(
            candidates: candidates,
            context: context,
            reason: reason,
            targetCount: 8,
            pinDirectRequestFirst: pinDirectRequestFirst
        )

        let mood = result.payload.mood.flatMap(MoodVibe.init(rawValue:)) ?? .serene
        let spoken = result.payload.spokenLine?.trimmingCharacters(in: .whitespacesAndNewlines)
        return DJPlan(
            tracks: ranked.tracks,
            spokenIntro: (spoken?.isEmpty == false) ? spoken : nil,
            mood: mood,
            updatedDirection: result.payload.direction ?? fallbackDirection,
            discoveryTrackIDs: ranked.discoveryTrackIDs,
            directRequestTrackID: directTrackID
        )
    }
}

private struct CloudPlanJSON: Decodable {
    var action: String?
    var trackIDs: [String]?
    var spokenLine: String?
    var mood: String?
    var direction: String?

    enum CodingKeys: String, CodingKey {
        case action, mood, direction
        case trackIDs = "track_ids"
        case spokenLine = "spoken_line"
    }
}
