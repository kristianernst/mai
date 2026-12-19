import Foundation

/// Single clean OpenAI-compatible Cloud Agent with grounded tool-calling (`search_catalog`,
/// `fetch_related`, `save_taste_note`). Activated automatically when the user adds an API key.
final class CloudAPIAgent: AgentEngine, @unchecked Sendable {
    private let apiKeyProvider: @Sendable () async -> String

    init(apiKeyProvider: @escaping @Sendable () async -> String) {
        self.apiKeyProvider = apiKeyProvider
    }

    func planNextSet(reason: SetPlanReason, context: DJContext, tools: DJTools) async throws -> DJPlan {
        let lead: String
        switch reason {
        case .autonomous:
            lead = "Curate an 8-track musical arc autonomously."
        case .earlySkip(let skipped):
            lead = "The listener skipped \"\(skipped?.summaryLine ?? "the last track")\" early. Pivot into a fresher 6-track direction."
        case .refill:
            lead = "Extend the current musical arc seamlessly with 6 fresh tracks."
        }

        let prompt = """
        \(lead)
        Time of day: \(context.timeOfDayLabel)
        Active direction: \(context.activeDirection ?? "autonomous flow matching listener taste")
        Current track: \(context.currentTrack.map { "id=\($0.id) | \($0.summaryLine)" } ?? "none")
        Recent listens: \(context.taste.recentTracks.prefix(8).map { "id=\($0.id) | \($0.summaryLine)" }.joined(separator: "; "))
        Liked songs: \(context.taste.likedTracks.prefix(10).map { "id=\($0.id) | \($0.summaryLine)" }.joined(separator: "; "))
        Completed listens: \(context.taste.recentlyCompleted.prefix(6).joined(separator: "; "))
        Loved tracks: \(context.taste.recentlyLoved.prefix(6).joined(separator: "; "))
        Saved taste notes: \(context.taste.preferenceNotes.prefix(10).joined(separator: "; "))
        Banned / avoid: \(context.taste.bannedArtists.prefix(10).joined(separator: "; "))
        Early skips to steer away from: \(context.taste.recentlySkipped.prefix(5).joined(separator: "; "))

        Use `search_catalog` or `fetch_related` to verify real playable track IDs before returning your JSON plan.
        """

        let result = try await runLoop(userPrompt: prompt, context: context, tools: tools)
        return resolvePlan(result, fallbackDirection: context.activeDirection)
    }

    func handleUserRequest(_ utterance: String, context: DJContext, tools: DJTools) async throws -> DJResponseKind {
        let prompt = """
        The listener just said: "\(utterance)"
        Currently playing: \(context.currentTrack.map { "id=\($0.id) | \($0.summaryLine)" } ?? "nothing")
        Time of day: \(context.timeOfDayLabel)
        Saved taste notes: \(context.taste.preferenceNotes.prefix(8).joined(separator: "; "))
        Banned / avoid: \(context.taste.bannedArtists.prefix(8).joined(separator: "; "))

        If changing music, call `search_catalog` or `fetch_related` to pick verified track IDs.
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
            return .queue(resolvePlan(result, fallbackDirection: utterance))
        default:
            return .play(resolvePlan(result, fallbackDirection: utterance))
        }
    }

    // MARK: - OpenAI Tool-Calling Loop

    private struct LoopResult {
        var payload: CloudPlanJSON
        var discoveredByID: [String: Track]
        var discoveryOrder: [Track]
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
        if let cur = context.currentTrack { discoveredByID[cur.id] = cur }
        for t in context.taste.recentTracks + context.taste.likedTracks { discoveredByID[t.id] = t }
        var discoveryOrder: [Track] = []

        for _ in 0..<4 {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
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
                for call in toolCalls {
                    let callID = call["id"] as? String ?? UUID().uuidString
                    let fn = call["function"] as? [String: Any]
                    let name = fn?["name"] as? String ?? ""
                    let argsStr = fn?["arguments"] as? String ?? "{}"
                    let args = (try? JSONSerialization.jsonObject(with: Data(argsStr.utf8)) as? [String: Any]) ?? [:]

                    let output = await executeTool(
                        name: name,
                        args: args,
                        tools: tools,
                        discoveredByID: &discoveredByID,
                        discoveryOrder: &discoveryOrder
                    )
                    messages.append([
                        "role": "tool",
                        "tool_call_id": callID,
                        "content": output
                    ])
                }
                continue
            }

            let content = message["content"] as? String ?? "{}"
            return LoopResult(
                payload: parsePlanJSON(from: content),
                discoveredByID: discoveredByID,
                discoveryOrder: discoveryOrder
            )
        }

        return LoopResult(payload: CloudPlanJSON(), discoveredByID: discoveredByID, discoveryOrder: discoveryOrder)
    }

    private func executeTool(
        name: String,
        args: [String: Any],
        tools: DJTools,
        discoveredByID: inout [String: Track],
        discoveryOrder: inout [Track]
    ) async -> String {
        switch name {
        case "search_catalog":
            let query = args["query"] as? String ?? ""
            let hits = (try? await tools.searchCatalog(query, 6)) ?? []
            for track in hits {
                if discoveredByID[track.id] == nil { discoveryOrder.append(track) }
                discoveredByID[track.id] = track
            }
            return hits.isEmpty ? "No matching tracks found." : hits.map { "id=\($0.id) | \($0.summaryLine)" }.joined(separator: "\n")

        case "fetch_related":
            let trackID = args["track_id"] as? String ?? ""
            guard let seed = discoveredByID[trackID] else { return "Unknown track_id; call search_catalog first." }
            let hits = (try? await tools.fetchRelated(seed, 6)) ?? []
            for track in hits {
                if discoveredByID[track.id] == nil { discoveryOrder.append(track) }
                discoveredByID[track.id] = track
            }
            return hits.isEmpty ? "No related tracks found." : hits.map { "id=\($0.id) | \($0.summaryLine)" }.joined(separator: "\n")

        case "save_taste_note":
            let note = args["note"] as? String ?? ""
            let isBan = args["is_ban"] as? Bool ?? false
            await tools.saveTasteNote(note, isBan)
            return "Saved."

        default:
            return "Unknown tool."
        }
    }

    private static let systemPrompt = """
    You are Mai, a warm, deeply tasteful personal music selector and autonomous DJ.
    Rules:
    - Always call `search_catalog` or `fetch_related` to pick verified track IDs when curating or changing music.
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

    private func resolvePlan(_ result: LoopResult, fallbackDirection: String?) -> DJPlan {
        let ids = result.payload.trackIDs ?? []
        var ordered: [Track] = ids.compactMap { rawID in
            if let direct = result.discoveredByID[rawID] { return direct }
            let cleanID = rawID.split(separator: ":").last.map(String.init) ?? rawID
            return result.discoveredByID[cleanID]
        }
        if ordered.isEmpty {
            ordered = Array(result.discoveryOrder.prefix(8))
        }

        let mood = result.payload.mood.flatMap(MoodVibe.init(rawValue:)) ?? .serene
        let spoken = result.payload.spokenLine?.trimmingCharacters(in: .whitespacesAndNewlines)
        return DJPlan(
            tracks: ordered,
            spokenIntro: (spoken?.isEmpty == false) ? spoken : nil,
            mood: mood,
            updatedDirection: result.payload.direction ?? fallbackDirection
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
