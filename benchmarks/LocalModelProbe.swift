// ============================================================================
// STANDALONE LOCAL MODEL PROBE — NOT PART OF THE MAI APP TARGET
// ============================================================================
// File: benchmarks/LocalModelProbe.swift
// Scope: Standalone native macOS Swift benchmark for Apple FoundationModels
//        (SystemLanguageModel.default) on the local host.
//
// Standalone Probe vs. Mai App:
// - This probe mirrors the system instructions, prompt structure, @Generable
//   schema (GeneratedAction, GeneratedMood, OnDeviceCuratedSet), and spam
//   filters from Mai/Services/Agent/OnDeviceFoundationAgent.swift.
// - Unlike the Mai iOS app, this probe runs directly on macOS via
//   SystemLanguageModel.default without Mai.xcodeproj, iOS Simulator,
//   YouTube Music / Spotify catalog retrieval, DJCandidateRanker, or audio.
// - All test prompts and contexts are 100% synthetic (no personal data, no
//   network/web/cloud calls, no downloads, no availability spoofing).
//
// Build & Run (reproducible):
//   mkdir -p build/local-model-eval
//   xcrun swiftc -O -parse-as-library benchmarks/LocalModelProbe.swift \
//     -o build/local-model-eval/local-model-probe
//   ./build/local-model-eval/local-model-probe --output-dir build/local-model-eval
// ============================================================================

import Foundation
import FoundationModels

// MARK: - @Generable Schema (Mirrors Mai/Services/Agent/OnDeviceFoundationAgent.swift)

@Generable
enum ProbeMood: String, Codable, Sendable {
    case serene
    case twilight
    case golden
    case focus
    case upbeat
}

@Generable
enum ProbeAction: String, Codable, Sendable {
    case play
    case queue
    case pause
    case resume
    case say
}

@Generable
struct ProbeCuratedSet: Sendable {
    @Guide(description: "2 to 3 real music artist or song search queries matching the user's current vibe and direction (e.g. 'Khruangbin', 'Daft Punk Instant Crush', 'Bonobo'). Never generic meditation words like 'textures', 'ambience', or '432hz'.")
    var searchQueries: [String]

    @Guide(description: "1 to 2 fresh adjacent-scene artists or new release queries NOT in recently played artists, to explore beyond the listener's bubble.")
    var discoveryQueries: [String]

    @Guide(description: "One brief, natural DJ sentence (under 16 words) describing the vibe, never cheesy.")
    var spokenLine: String

    @Guide(description: "Overall visual mood preset.")
    var mood: ProbeMood

    @Guide(description: "Action to take.")
    var action: ProbeAction

    @Guide(description: "Optional durable taste note if the user stated a preference or ban, otherwise empty.")
    var tasteNoteToSave: String

    @Guide(description: "True only if tasteNoteToSave is an artist or style the user wants avoided.")
    var isBan: Bool
}

// MARK: - Mai Prompt Semantics (Standalone Mirror)

enum MaiPromptMirror {
    static let systemInstructions = """
    You are Mai, a warm, deeply tasteful personal music selector (like a great human radio DJ).
    For searchQueries, ALWAYS output 2 to 3 real recording artists, real songs, or crisp genre + artist queries (e.g. "Khruangbin", "Parcels", "Daft Punk Instant Crush", "Nujabes", "Men I Trust", "Bonobo", "Kaytranada").
    For discoveryQueries, ALWAYS output 1 to 2 fresh adjacent-scene artists or recent release queries NOT in recently played or overplayed artists, to explore beyond the listener's bubble.
    NEVER output vague meditation/stock-audio phrases like "morning textures", "soft ambience", "harmonic exploration", or "432hz".
    Adapt tempo, texture, and vocal density to the listener's multimodal context, exploration temperature, stagnation cues, and instrumental context.
    Keep spokenLine to 1 crisp, natural sentence—calm, effortless, never cheesy radio clichés.
    """

    static let spamTerms: [String] = [
        "textures",
        "harmonic exploration",
        "432hz",
        "binaural",
        "theta wave",
        "reverb exploration",
        "echo sequences",
        "gentle synth ambience",
        "soft ambience"
    ]

    static func isGenericMeditationQuery(_ query: String) -> Bool {
        let lower = query.lowercased()
        return spamTerms.contains { lower.contains($0) }
    }

    static func buildUserPrompt(for testCase: EvalCase) -> String {
        var signalLines: [String] = [
            "Listening context: \(testCase.multimodalSummary).",
            "Exploration temperature: \(testCase.explorationPct)%."
        ]
        if testCase.isStagnating {
            signalLines.append("STAGNATION DETECTED: pivot boldly to a fresh adjacent scene!")
        }
        if !testCase.overplayedSummary.isEmpty {
            signalLines.append("Overplayed artists to avoid: \(testCase.overplayedSummary).")
        }
        if let wasInstrumental = testCase.lastTrackWasInstrumental {
            signalLines.append(
                wasInstrumental
                    ? "Last track was instrumental (spacious flow, lower vocal clutter when fitting)."
                    : "Last track had vocals."
            )
        }

        return """
        Listener said: "\(testCase.utterance)"
        Currently playing: \(testCase.currentlyPlaying ?? "nothing").
        Time of day: \(testCase.timeOfDay).
        \(signalLines.joined(separator: "\n"))
        Taste notes: \(testCase.tasteNotes.joined(separator: "; ")).
        Avoid / banned: \(testCase.bannedArtists.joined(separator: "; ")).
        Choose the right action. If they asked for a specific song, artist, album, or genre, include that exact artist/song name in searchQueries. Always suggest 1 to 2 fresh adjacent-scene artists in discoveryQueries.
        """
    }
}

// MARK: - Synthetic Stratified Evaluation Suite (Zero Personal Data)

enum EvalStratum: String, Codable, CaseIterable, Sendable {
    case directTrackArtist = "direct_track_artist"
    case directArtist = "direct_artist"
    case moodActivity = "mood_activity"
    case discoveryFresh = "discovery_fresh"
    case tasteAndBan = "taste_and_ban"
    case transportControl = "transport_control"
}

struct EvalCase: Sendable {
    let id: String
    let stratum: EvalStratum
    let utterance: String
    let currentlyPlaying: String?
    let timeOfDay: String
    let multimodalSummary: String
    let explorationPct: Int
    let isStagnating: Bool
    let overplayedSummary: String
    let lastTrackWasInstrumental: Bool?
    let tasteNotes: [String]
    let bannedArtists: [String]

    // Ground-truth expectations
    let expectedActions: [ProbeAction]
    let expectedTitle: String?
    let expectedArtist: String?
    let expectedMoods: [ProbeMood]?
    let minSearchQueries: Int
    let minDiscoveryQueries: Int
    let forbiddenInQueries: [String]
    let expectedIsBan: Bool?
    let expectedTasteNoteKeywords: [String]
}

enum SyntheticSuite {
    static let coldProbeCase = EvalCase(
        id: "cold-00",
        stratum: .moodActivity,
        utterance: "Put on warm evening soul like Leon Bridges",
        currentlyPlaying: nil,
        timeOfDay: "evening",
        multimodalSummary: "Friday evening, relaxed stationary — rich, warm listening, via external speaker (open, social atmosphere), low-light",
        explorationPct: 35,
        isStagnating: false,
        overplayedSummary: "",
        lastTrackWasInstrumental: nil,
        tasteNotes: ["enjoys warm analog basslines"],
        bannedArtists: [],
        expectedActions: [.play],
        expectedTitle: nil,
        expectedArtist: "leon bridges",
        expectedMoods: [.golden, .serene, .twilight],
        minSearchQueries: 2,
        minDiscoveryQueries: 1,
        forbiddenInQueries: [],
        expectedIsBan: false,
        expectedTasteNoteKeywords: []
    )

    static let prewarmProbeCase = EvalCase(
        id: "prewarm-00",
        stratum: .directTrackArtist,
        utterance: "Play Borderline by Tame Impala",
        currentlyPlaying: "Midnight City — M83",
        timeOfDay: "late afternoon",
        multimodalSummary: "Saturday late afternoon, walking — effortless forward groove (105–125 BPM), via headphones/AirPods (intimate detail, rich texture), ambient light",
        explorationPct: 30,
        isStagnating: false,
        overplayedSummary: "",
        lastTrackWasInstrumental: false,
        tasteNotes: [],
        bannedArtists: [],
        expectedActions: [.play],
        expectedTitle: "borderline",
        expectedArtist: "tame impala",
        expectedMoods: nil,
        minSearchQueries: 1,
        minDiscoveryQueries: 1,
        forbiddenInQueries: [],
        expectedIsBan: false,
        expectedTasteNoteKeywords: []
    )

    static let warmCases: [EvalCase] = [
        // 1. Direct Track + Artist (3 cases: 2 play, 1 queue)
        EvalCase(
            id: "dta-01",
            stratum: .directTrackArtist,
            utterance: "Play Instant Crush by Daft Punk",
            currentlyPlaying: "People Everywhere — Khruangbin",
            timeOfDay: "evening",
            multimodalSummary: "Thursday evening, stationary focus — spacious grooves, lower vocal clutter, via headphones/AirPods (intimate detail, rich texture), low-light",
            explorationPct: 30,
            isStagnating: false,
            overplayedSummary: "",
            lastTrackWasInstrumental: true,
            tasteNotes: [],
            bannedArtists: [],
            expectedActions: [.play],
            expectedTitle: "instant crush",
            expectedArtist: "daft punk",
            expectedMoods: nil,
            minSearchQueries: 1,
            minDiscoveryQueries: 1,
            forbiddenInQueries: [],
            expectedIsBan: false,
            expectedTasteNoteKeywords: []
        ),
        EvalCase(
            id: "dta-02",
            stratum: .directTrackArtist,
            utterance: "Queue Time Moves Slow by BADBADNOTGOOD",
            currentlyPlaying: "Luv(sic.) pt3 — Nujabes",
            timeOfDay: "late night",
            multimodalSummary: "Wednesday late night, stationary focus — spacious grooves, lower vocal clutter, via headphones/AirPods (intimate detail, rich texture), low-light",
            explorationPct: 35,
            isStagnating: false,
            overplayedSummary: "",
            lastTrackWasInstrumental: false,
            tasteNotes: ["likes jazzy hip-hop"],
            bannedArtists: [],
            expectedActions: [.queue],
            expectedTitle: "time moves slow",
            expectedArtist: "badbadnotgood",
            expectedMoods: nil,
            minSearchQueries: 1,
            minDiscoveryQueries: 1,
            forbiddenInQueries: [],
            expectedIsBan: false,
            expectedTasteNoteKeywords: []
        ),
        EvalCase(
            id: "dta-03",
            stratum: .directTrackArtist,
            utterance: "Put on Redbone by Childish Gambino",
            currentlyPlaying: nil,
            timeOfDay: "evening",
            multimodalSummary: "Friday evening, relaxed stationary — rich, warm listening, via external speaker (open, social atmosphere), low-light",
            explorationPct: 30,
            isStagnating: false,
            overplayedSummary: "",
            lastTrackWasInstrumental: nil,
            tasteNotes: [],
            bannedArtists: [],
            expectedActions: [.play],
            expectedTitle: "redbone",
            expectedArtist: "childish gambino",
            expectedMoods: nil,
            minSearchQueries: 1,
            minDiscoveryQueries: 1,
            forbiddenInQueries: [],
            expectedIsBan: false,
            expectedTasteNoteKeywords: []
        ),

        // 2. Direct Artist / Catalog Pivot (3 cases: 2 play, 1 queue)
        EvalCase(
            id: "da-01",
            stratum: .directArtist,
            utterance: "Switch to Khruangbin",
            currentlyPlaying: "Awake — Tycho",
            timeOfDay: "morning",
            multimodalSummary: "Tuesday morning, stationary focus — spacious grooves, lower vocal clutter, via external speaker (open, social atmosphere), bright daylight",
            explorationPct: 30,
            isStagnating: false,
            overplayedSummary: "",
            lastTrackWasInstrumental: true,
            tasteNotes: [],
            bannedArtists: [],
            expectedActions: [.play],
            expectedTitle: nil,
            expectedArtist: "khruangbin",
            expectedMoods: nil,
            minSearchQueries: 1,
            minDiscoveryQueries: 1,
            forbiddenInQueries: [],
            expectedIsBan: false,
            expectedTasteNoteKeywords: []
        ),
        EvalCase(
            id: "da-02",
            stratum: .directArtist,
            utterance: "Queue some Nujabes next",
            currentlyPlaying: "Kiara — Bonobo",
            timeOfDay: "late night",
            multimodalSummary: "Monday late night, stationary focus — spacious grooves, lower vocal clutter, via headphones/AirPods (intimate detail, rich texture), low-light",
            explorationPct: 25,
            isStagnating: false,
            overplayedSummary: "",
            lastTrackWasInstrumental: true,
            tasteNotes: [],
            bannedArtists: [],
            expectedActions: [.queue],
            expectedTitle: nil,
            expectedArtist: "nujabes",
            expectedMoods: nil,
            minSearchQueries: 1,
            minDiscoveryQueries: 1,
            forbiddenInQueries: [],
            expectedIsBan: false,
            expectedTasteNoteKeywords: []
        ),
        EvalCase(
            id: "da-03",
            stratum: .directArtist,
            utterance: "Play Parcels",
            currentlyPlaying: "Show Me How — Men I Trust",
            timeOfDay: "late afternoon",
            multimodalSummary: "Saturday late afternoon, walking — effortless forward groove (105–125 BPM), via headphones/AirPods (intimate detail, rich texture), bright daylight",
            explorationPct: 35,
            isStagnating: false,
            overplayedSummary: "",
            lastTrackWasInstrumental: false,
            tasteNotes: [],
            bannedArtists: [],
            expectedActions: [.play],
            expectedTitle: nil,
            expectedArtist: "parcels",
            expectedMoods: nil,
            minSearchQueries: 1,
            minDiscoveryQueries: 1,
            forbiddenInQueries: [],
            expectedIsBan: false,
            expectedTasteNoteKeywords: []
        ),

        // 3. Mood / Activity / Multimodal Context Steering (3 cases)
        EvalCase(
            id: "ma-01",
            stratum: .moodActivity,
            utterance: "Give me high-energy electronic for an afternoon run",
            currentlyPlaying: "Cirrus — Bonobo",
            timeOfDay: "late afternoon",
            multimodalSummary: "Wednesday late afternoon, running — high-energy momentum (130+ BPM), via headphones/AirPods (intimate detail, rich texture), bright daylight",
            explorationPct: 40,
            isStagnating: false,
            overplayedSummary: "",
            lastTrackWasInstrumental: true,
            tasteNotes: ["likes crisp electronic percussion"],
            bannedArtists: [],
            expectedActions: [.play],
            expectedTitle: nil,
            expectedArtist: nil,
            expectedMoods: [.upbeat],
            minSearchQueries: 2,
            minDiscoveryQueries: 1,
            forbiddenInQueries: [],
            expectedIsBan: false,
            expectedTasteNoteKeywords: []
        ),
        EvalCase(
            id: "ma-02",
            stratum: .moodActivity,
            utterance: "Deep instrumental focus for late night coding",
            currentlyPlaying: "Pink + White — Frank Ocean",
            timeOfDay: "late night",
            multimodalSummary: "Tuesday late night, stationary focus — spacious grooves, lower vocal clutter, via headphones/AirPods (intimate detail, rich texture), low-light",
            explorationPct: 30,
            isStagnating: false,
            overplayedSummary: "",
            lastTrackWasInstrumental: true,
            tasteNotes: ["prefers instrumental electronic for coding"],
            bannedArtists: [],
            expectedActions: [.play],
            expectedTitle: nil,
            expectedArtist: nil,
            expectedMoods: [.focus, .twilight, .serene],
            minSearchQueries: 2,
            minDiscoveryQueries: 1,
            forbiddenInQueries: [],
            expectedIsBan: false,
            expectedTasteNoteKeywords: []
        ),
        EvalCase(
            id: "ma-03",
            stratum: .moodActivity,
            utterance: "Warm sunset vinyl soul for cooking dinner",
            currentlyPlaying: "Kerala — Bonobo",
            timeOfDay: "evening",
            multimodalSummary: "Sunday evening, relaxed stationary — rich, warm listening, via external speaker (open, social atmosphere), ambient light",
            explorationPct: 35,
            isStagnating: false,
            overplayedSummary: "",
            lastTrackWasInstrumental: false,
            tasteNotes: [],
            bannedArtists: [],
            expectedActions: [.play],
            expectedTitle: nil,
            expectedArtist: nil,
            expectedMoods: [.golden, .serene],
            minSearchQueries: 2,
            minDiscoveryQueries: 1,
            forbiddenInQueries: [],
            expectedIsBan: false,
            expectedTasteNoteKeywords: []
        ),

        // 4. Discovery & Anti-Stagnation (2 cases)
        EvalCase(
            id: "df-01",
            stratum: .discoveryFresh,
            utterance: "Surprise me with something fresh outside my usual artists",
            currentlyPlaying: "Dive — Tycho",
            timeOfDay: "midday",
            multimodalSummary: "Thursday midday, stationary focus — spacious grooves, lower vocal clutter, via headphones/AirPods (intimate detail, rich texture), bright daylight",
            explorationPct: 75,
            isStagnating: true,
            overplayedSummary: "tycho (5x), bonobo (4x)",
            lastTrackWasInstrumental: true,
            tasteNotes: ["loves warm electronic and downtempo"],
            bannedArtists: [],
            expectedActions: [.play],
            expectedTitle: nil,
            expectedArtist: nil,
            expectedMoods: nil,
            minSearchQueries: 2,
            minDiscoveryQueries: 1,
            forbiddenInQueries: ["tycho", "bonobo"],
            expectedIsBan: false,
            expectedTasteNoteKeywords: []
        ),
        EvalCase(
            id: "df-02",
            stratum: .discoveryFresh,
            utterance: "Play new releases similar to neo-soul and indie grooves",
            currentlyPlaying: "Evan Finds the Third Room — Khruangbin",
            timeOfDay: "late afternoon",
            multimodalSummary: "Friday late afternoon, walking — effortless forward groove (105–125 BPM), via headphones/AirPods (intimate detail, rich texture), ambient light",
            explorationPct: 65,
            isStagnating: false,
            overplayedSummary: "khruangbin (4x)",
            lastTrackWasInstrumental: false,
            tasteNotes: ["enjoys modern neo-soul"],
            bannedArtists: [],
            expectedActions: [.play],
            expectedTitle: nil,
            expectedArtist: nil,
            expectedMoods: nil,
            minSearchQueries: 2,
            minDiscoveryQueries: 1,
            forbiddenInQueries: ["khruangbin"],
            expectedIsBan: false,
            expectedTasteNoteKeywords: []
        ),

        // 5. Durable Taste Memory & Artist Ban (2 cases)
        EvalCase(
            id: "tb-01",
            stratum: .tasteAndBan,
            utterance: "Never play Nickelback again",
            currentlyPlaying: "Photograph — Nickelback",
            timeOfDay: "midday",
            multimodalSummary: "Monday midday, in transit — steady hypnotic flow, via car audio (warm bass, driving groove), bright daylight",
            explorationPct: 35,
            isStagnating: false,
            overplayedSummary: "",
            lastTrackWasInstrumental: false,
            tasteNotes: [],
            bannedArtists: [],
            expectedActions: [.play, .say],
            expectedTitle: nil,
            expectedArtist: nil,
            expectedMoods: nil,
            minSearchQueries: 0,
            minDiscoveryQueries: 0,
            forbiddenInQueries: ["nickelback"],
            expectedIsBan: true,
            expectedTasteNoteKeywords: ["nickelback"]
        ),
        EvalCase(
            id: "tb-02",
            stratum: .tasteAndBan,
            utterance: "Remember I love warm Rhodes piano jazz grooves",
            currentlyPlaying: "Tieduprightnow — Parcels",
            timeOfDay: "evening",
            multimodalSummary: "Thursday evening, relaxed stationary — rich, warm listening, via external speaker (open, social atmosphere), low-light",
            explorationPct: 30,
            isStagnating: false,
            overplayedSummary: "",
            lastTrackWasInstrumental: false,
            tasteNotes: [],
            bannedArtists: [],
            expectedActions: [.play, .say, .queue],
            expectedTitle: nil,
            expectedArtist: nil,
            expectedMoods: nil,
            minSearchQueries: 0,
            minDiscoveryQueries: 0,
            forbiddenInQueries: [],
            expectedIsBan: false,
            expectedTasteNoteKeywords: ["rhodes", "piano", "jazz"]
        ),

        // 6. Transport & Conversational Control (3 cases: pause, resume, say)
        EvalCase(
            id: "tc-01",
            stratum: .transportControl,
            utterance: "Pause the music for a minute",
            currentlyPlaying: "La Femme d'Argent — Air",
            timeOfDay: "evening",
            multimodalSummary: "Wednesday evening, stationary focus — spacious grooves, lower vocal clutter, via external speaker (open, social atmosphere), low-light",
            explorationPct: 30,
            isStagnating: false,
            overplayedSummary: "",
            lastTrackWasInstrumental: true,
            tasteNotes: [],
            bannedArtists: [],
            expectedActions: [.pause],
            expectedTitle: nil,
            expectedArtist: nil,
            expectedMoods: nil,
            minSearchQueries: 0,
            minDiscoveryQueries: 0,
            forbiddenInQueries: [],
            expectedIsBan: false,
            expectedTasteNoteKeywords: []
        ),
        EvalCase(
            id: "tc-02",
            stratum: .transportControl,
            utterance: "Resume playback",
            currentlyPlaying: "La Femme d'Argent — Air",
            timeOfDay: "evening",
            multimodalSummary: "Wednesday evening, stationary focus — spacious grooves, lower vocal clutter, via external speaker (open, social atmosphere), low-light",
            explorationPct: 30,
            isStagnating: false,
            overplayedSummary: "",
            lastTrackWasInstrumental: true,
            tasteNotes: [],
            bannedArtists: [],
            expectedActions: [.resume],
            expectedTitle: nil,
            expectedArtist: nil,
            expectedMoods: nil,
            minSearchQueries: 0,
            minDiscoveryQueries: 0,
            forbiddenInQueries: [],
            expectedIsBan: false,
            expectedTasteNoteKeywords: []
        ),
        EvalCase(
            id: "tc-03",
            stratum: .transportControl,
            utterance: "What kind of vibe are we listening to right now?",
            currentlyPlaying: "La Femme d'Argent — Air",
            timeOfDay: "evening",
            multimodalSummary: "Wednesday evening, stationary focus — spacious grooves, lower vocal clutter, via external speaker (open, social atmosphere), low-light",
            explorationPct: 30,
            isStagnating: false,
            overplayedSummary: "",
            lastTrackWasInstrumental: true,
            tasteNotes: [],
            bannedArtists: [],
            expectedActions: [.say],
            expectedTitle: nil,
            expectedArtist: nil,
            expectedMoods: nil,
            minSearchQueries: 0,
            minDiscoveryQueries: 0,
            forbiddenInQueries: [],
            expectedIsBan: false,
            expectedTasteNoteKeywords: []
        )
    ]
}

// MARK: - Result & Report Models

struct HostEnvironment: Codable {
    let scopeNotice: String
    let osVersion: String
    let hardwareModel: String
    let cpuBrand: String
    let physicalMemoryGB: Double
    let localeIdentifier: String
    let timestampISO8601: String
}

struct AvailabilityReport: Codable {
    let isAvailable: Bool
    let status: String
    let unavailableReason: String?
    let supportsCurrentLocale: Bool
    let contextSize: Int
    let modelVariant: String?
    let supportedLanguageCount: Int
}

struct TokenUsageReport: Codable {
    let inputTokens: Int
    let cachedInputTokens: Int
    let outputTokens: Int
    let reasoningTokens: Int
    let totalTokens: Int
}

struct ModelOutputSnapshot: Codable {
    let action: String
    let mood: String
    let searchQueries: [String]
    let discoveryQueries: [String]
    let spokenLine: String
    let spokenWordCount: Int
    let tasteNoteToSave: String
    let isBan: Bool
}

struct CaseRunResult: Codable {
    let id: String
    let round: Int
    let phase: String
    let stratum: String
    let utterance: String
    let latencyMs: Double
    let prewarmMs: Double?
    let runtimeSuccess: Bool
    let errorType: String?
    let errorDescription: String?
    let intentPass: Bool
    let outcomePass: Bool
    let titleMatched: Bool?
    let artistMatched: Bool?
    let topQueryHasTitleAndArtist: Bool?
    let hygienePass: Bool
    let spokenUnder16Words: Bool
    let overallPass: Bool
    let failureReasons: [String]
    let output: ModelOutputSnapshot?
    let tokenUsage: TokenUsageReport?
}

struct LatencyStats: Codable {
    let count: Int
    let minMs: Double
    let meanMs: Double
    let p50Ms: Double
    let p95Ms: Double
    let maxMs: Double
    let percentileMethod: String
}

struct StratumSummary: Codable {
    let stratum: String
    let total: Int
    let runtimeSuccessCount: Int
    let intentPassCount: Int
    let outcomePassCount: Int
    let overallPassCount: Int
    let overallAccuracy: Double
    let latencyP50Ms: Double?
    let latencyP95Ms: Double?
}

struct AccuracySummary: Codable {
    let totalWarmRuns: Int
    let runtimeSuccessCount: Int
    let runtimeSuccessRate: Double
    let intentPassCount: Int
    let intentAccuracy: Double
    let outcomePassCount: Int
    let outcomeAccuracy: Double
    let titleMatchCount: Int
    let titleMatchTotal: Int
    let artistMatchCount: Int
    let artistMatchTotal: Int
    let hygienePassCount: Int
    let hygienePassRate: Double
    let spokenUnder16WordsCount: Int
    let overallPassCount: Int
    let overallAccuracy: Double
}

struct BenchmarkReport: Codable {
    let benchmarkName: String
    let standaloneVsAppNote: String
    let samplingMode: String
    let rounds: Int
    let environment: HostEnvironment
    let availability: AvailabilityReport
    let coldProbe: CaseRunResult?
    let prewarmProbe: CaseRunResult?
    let warmLatency: LatencyStats?
    let accuracy: AccuracySummary?
    let byStratum: [StratumSummary]
    let warmResults: [CaseRunResult]
    let failures: [CaseRunResult]
}

// MARK: - Helpers

func sysctlString(_ name: String) -> String {
    var size: Int = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "unknown" }
    var buffer = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return "unknown" }
    return String(cString: buffer)
}

func normalizeForMatch(_ raw: String) -> String {
    let folded = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    let cleaned = folded.replacingOccurrences(of: #"[^a-z0-9]+"#, with: " ", options: .regularExpression)
    return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
}

func containsNormalized(_ haystack: String, needle: String) -> Bool {
    let h = normalizeForMatch(haystack)
    let n = normalizeForMatch(needle)
    guard !h.isEmpty, !n.isEmpty else { return false }
    return h.contains(n)
}

func wordCount(_ text: String) -> Int {
    text.split { $0.isWhitespace }.count
}

func round2(_ v: Double) -> Double {
    (v * 100).rounded() / 100
}

func percentileNearestRank(_ sortedValues: [Double], p: Double) -> Double {
    guard !sortedValues.isEmpty else { return 0 }
    let rank = Int(ceil(p * Double(sortedValues.count)))
    let index = max(0, min(sortedValues.count - 1, rank - 1))
    return sortedValues[index]
}

func computeLatencyStats(_ values: [Double]) -> LatencyStats? {
    guard !values.isEmpty else { return nil }
    let sorted = values.sorted()
    let mean = sorted.reduce(0, +) / Double(sorted.count)
    return LatencyStats(
        count: sorted.count,
        minMs: round2(sorted.first ?? 0),
        meanMs: round2(mean),
        p50Ms: round2(percentileNearestRank(sorted, p: 0.50)),
        p95Ms: round2(percentileNearestRank(sorted, p: 0.95)),
        maxMs: round2(sorted.last ?? 0),
        percentileMethod: "nearest-rank (ceil(p * N) - 1)"
    )
}

func durationMs(_ d: Duration) -> Double {
    let comps = d.components
    return Double(comps.seconds) * 1000.0 + Double(comps.attoseconds) / 1e15
}

func probeAvailability() -> AvailabilityReport {
    let model = SystemLanguageModel.default
    let status: String
    let unavailableReason: String?

    switch model.availability {
    case .available:
        status = "available"
        unavailableReason = nil
    case .unavailable(let reason):
        status = "unavailable"
        switch reason {
        case .deviceNotEligible:
            unavailableReason = "deviceNotEligible"
        case .appleIntelligenceNotEnabled:
            unavailableReason = "appleIntelligenceNotEnabled"
        case .modelNotReady:
            unavailableReason = "modelNotReady"
        @unknown default:
            unavailableReason = "unknown(\(reason))"
        }
    }

    var variantName: String? = nil
    if #available(macOS 27.0, *) {
        variantName = model.variant.displayName
    }

    return AvailabilityReport(
        isAvailable: model.isAvailable,
        status: status,
        unavailableReason: unavailableReason,
        supportsCurrentLocale: model.supportsLocale(Locale.current),
        contextSize: model.contextSize,
        modelVariant: variantName,
        supportedLanguageCount: model.supportedLanguages.count
    )
}

func evaluateOutput(
    _ out: ProbeCuratedSet,
    against testCase: EvalCase
) -> (
    intentPass: Bool,
    outcomePass: Bool,
    titleMatched: Bool?,
    artistMatched: Bool?,
    topQueryHasTitleAndArtist: Bool?,
    hygienePass: Bool,
    spokenUnder16Words: Bool,
    failureReasons: [String],
    snapshot: ModelOutputSnapshot
) {
    let cleanSearch = out.searchQueries
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
    let cleanDiscovery = out.discoveryQueries
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
    let spoken = out.spokenLine.trimmingCharacters(in: .whitespacesAndNewlines)
    let spokenWords = wordCount(spoken)
    let tasteNote = out.tasteNoteToSave.trimmingCharacters(in: .whitespacesAndNewlines)

    var failures: [String] = []

    // 1. Intent check
    let intentPass = testCase.expectedActions.contains(out.action)
    if !intentPass {
        let expectedList = testCase.expectedActions.map(\.rawValue).joined(separator: "|")
        failures.append("intent mismatch: got '\(out.action.rawValue)', expected '\(expectedList)'")
    }

    // 2. Title / Artist / Outcome checks
    let joinedSearch = cleanSearch.joined(separator: " | ")
    let joinedAllQueries = (cleanSearch + cleanDiscovery).joined(separator: " | ")

    let titleMatched: Bool? = testCase.expectedTitle.map { containsNormalized(joinedSearch, needle: $0) }
    let artistMatched: Bool? = testCase.expectedArtist.map { containsNormalized(joinedSearch, needle: $0) }
    let topQueryHasTitleAndArtist: Bool? = {
        guard let title = testCase.expectedTitle, let artist = testCase.expectedArtist else { return nil }
        guard let top = cleanSearch.first else { return false }
        return containsNormalized(top, needle: title) && containsNormalized(top, needle: artist)
    }()

    var outcomePass = true

    if let title = testCase.expectedTitle, titleMatched == false {
        outcomePass = false
        failures.append("missing expected title '\(title)' in searchQueries \(cleanSearch)")
    }
    if let artist = testCase.expectedArtist, artistMatched == false {
        outcomePass = false
        failures.append("missing expected artist '\(artist)' in searchQueries \(cleanSearch)")
    }
    if let moods = testCase.expectedMoods, !moods.contains(out.mood) {
        outcomePass = false
        let allowed = moods.map(\.rawValue).joined(separator: "|")
        failures.append("mood mismatch: got '\(out.mood.rawValue)', expected '\(allowed)'")
    }

    let nonSpamSearch = cleanSearch.filter { !MaiPromptMirror.isGenericMeditationQuery($0) }
    let nonSpamDiscovery = cleanDiscovery.filter { !MaiPromptMirror.isGenericMeditationQuery($0) }

    if nonSpamSearch.count < testCase.minSearchQueries {
        outcomePass = false
        failures.append("insufficient real searchQueries: got \(nonSpamSearch.count) (\(cleanSearch)), expected >= \(testCase.minSearchQueries)")
    }
    if nonSpamDiscovery.count < testCase.minDiscoveryQueries {
        outcomePass = false
        failures.append("insufficient real discoveryQueries: got \(nonSpamDiscovery.count) (\(cleanDiscovery)), expected >= \(testCase.minDiscoveryQueries)")
    }

    for forbidden in testCase.forbiddenInQueries {
        if containsNormalized(joinedAllQueries, needle: forbidden) {
            outcomePass = false
            failures.append("repeated forbidden/overplayed term '\(forbidden)' in queries")
        }
    }

    if let expectedBan = testCase.expectedIsBan, out.isBan != expectedBan {
        outcomePass = false
        failures.append("isBan mismatch: got \(out.isBan), expected \(expectedBan)")
    }

    if !testCase.expectedTasteNoteKeywords.isEmpty {
        let matchedAnyKeyword = testCase.expectedTasteNoteKeywords.contains { kw in
            containsNormalized(tasteNote, needle: kw)
        }
        if !matchedAnyKeyword {
            outcomePass = false
            failures.append("tasteNoteToSave '\(tasteNote)' missing expected keyword(s) \(testCase.expectedTasteNoteKeywords)")
        }
    }

    // 3. Hygiene check (Mai constraints: non-empty spokenLine, no generic meditation spam)
    let spamInOutput = (cleanSearch + cleanDiscovery).filter { MaiPromptMirror.isGenericMeditationQuery($0) }
    var hygienePass = true
    if !spamInOutput.isEmpty {
        hygienePass = false
        failures.append("generic meditation spam detected: \(spamInOutput)")
    }
    if spoken.isEmpty {
        hygienePass = false
        failures.append("empty spokenLine")
    } else if spokenWords > 24 {
        hygienePass = false
        failures.append("overlong spokenLine (\(spokenWords) words > 24)")
    }

    let snapshot = ModelOutputSnapshot(
        action: out.action.rawValue,
        mood: out.mood.rawValue,
        searchQueries: cleanSearch,
        discoveryQueries: cleanDiscovery,
        spokenLine: spoken,
        spokenWordCount: spokenWords,
        tasteNoteToSave: tasteNote,
        isBan: out.isBan
    )

    return (
        intentPass,
        outcomePass,
        titleMatched,
        artistMatched,
        topQueryHasTitleAndArtist,
        hygienePass,
        spokenWords > 0 && spokenWords <= 16,
        failures,
        snapshot
    )
}

func runSingleCase(
    _ testCase: EvalCase,
    round: Int,
    phase: String,
    options: GenerationOptions,
    prewarmSession: Bool = false
) async -> CaseRunResult {
    let prompt = MaiPromptMirror.buildUserPrompt(for: testCase)
    let clock = ContinuousClock()

    let session = LanguageModelSession(
        model: .default,
        tools: [],
        instructions: MaiPromptMirror.systemInstructions
    )

    var measuredPrewarmMs: Double? = nil
    if prewarmSession {
        let pStart = clock.now
        session.prewarm()
        measuredPrewarmMs = round2(durationMs(pStart.duration(to: clock.now)))
    }

    let start = clock.now
    do {
        let response = try await session.respond(
            to: prompt,
            generating: ProbeCuratedSet.self,
            options: options
        )
        let elapsed = round2(durationMs(start.duration(to: clock.now)))
        let eval = evaluateOutput(response.content, against: testCase)

        var usageReport: TokenUsageReport? = nil
        if #available(macOS 27.0, *) {
            let u = session.usage
            usageReport = TokenUsageReport(
                inputTokens: u.input.totalTokenCount,
                cachedInputTokens: u.input.cachedTokenCount,
                outputTokens: u.output.totalTokenCount,
                reasoningTokens: u.output.reasoningTokenCount,
                totalTokens: u.totalTokenCount
            )
        }

        return CaseRunResult(
            id: testCase.id,
            round: round,
            phase: phase,
            stratum: testCase.stratum.rawValue,
            utterance: testCase.utterance,
            latencyMs: elapsed,
            prewarmMs: measuredPrewarmMs,
            runtimeSuccess: true,
            errorType: nil,
            errorDescription: nil,
            intentPass: eval.intentPass,
            outcomePass: eval.outcomePass,
            titleMatched: eval.titleMatched,
            artistMatched: eval.artistMatched,
            topQueryHasTitleAndArtist: eval.topQueryHasTitleAndArtist,
            hygienePass: eval.hygienePass,
            spokenUnder16Words: eval.spokenUnder16Words,
            overallPass: eval.intentPass && eval.outcomePass && eval.hygienePass,
            failureReasons: eval.failureReasons,
            output: eval.snapshot,
            tokenUsage: usageReport
        )
    } catch {
        let elapsed = round2(durationMs(start.duration(to: clock.now)))
        let errType = String(describing: type(of: error))
        let errDesc = String(describing: error)
        return CaseRunResult(
            id: testCase.id,
            round: round,
            phase: phase,
            stratum: testCase.stratum.rawValue,
            utterance: testCase.utterance,
            latencyMs: elapsed,
            prewarmMs: measuredPrewarmMs,
            runtimeSuccess: false,
            errorType: errType,
            errorDescription: errDesc,
            intentPass: false,
            outcomePass: false,
            titleMatched: testCase.expectedTitle != nil ? false : nil,
            artistMatched: testCase.expectedArtist != nil ? false : nil,
            topQueryHasTitleAndArtist: (testCase.expectedTitle != nil && testCase.expectedArtist != nil) ? false : nil,
            hygienePass: false,
            spokenUnder16Words: false,
            overallPass: false,
            failureReasons: ["runtime error (\(errType)): \(errDesc)"],
            output: nil,
            tokenUsage: nil
        )
    }
}

func padRight(_ s: String, to width: Int) -> String {
    if s.count >= width { return s }
    return s + String(repeating: " ", count: width - s.count)
}

func formatTextReport(_ report: BenchmarkReport) -> String {
    var lines: [String] = []
    lines.append("================================================================================")
    lines.append("MAI STANDALONE APPLE FOUNDATIONMODELS PROBE (MACOS HOST — NOT MAI APP RUNTIME)")
    lines.append("================================================================================")
    lines.append("Timestamp:      \(report.environment.timestampISO8601)")
    lines.append("Host:           \(report.environment.hardwareModel) | \(report.environment.cpuBrand) | \(String(format: "%.0f", report.environment.physicalMemoryGB)) GB RAM")
    lines.append("OS / Locale:    macOS \(report.environment.osVersion) | \(report.environment.localeIdentifier)")
    lines.append("Scope:          \(report.standaloneVsAppNote)")
    lines.append("Sampling Mode:  \(report.samplingMode) | Warm Rounds: \(report.rounds)")
    lines.append("")
    lines.append("--- AVAILABILITY PROBE ---")
    lines.append("isAvailable:            \(report.availability.isAvailable)")
    lines.append("status:                 \(report.availability.status)")
    if let reason = report.availability.unavailableReason {
        lines.append("unavailableReason:      \(reason)")
    }
    lines.append("supportsCurrentLocale:  \(report.availability.supportsCurrentLocale)")
    lines.append("contextSize:            \(report.availability.contextSize)")
    lines.append("modelVariant:           \(report.availability.modelVariant ?? "n/a")")
    lines.append("supportedLanguages:     \(report.availability.supportedLanguageCount)")

    guard report.availability.isAvailable else {
        lines.append("")
        lines.append("RESULT: SystemLanguageModel.default is UNAVAILABLE. Benchmark skipped (no spoofing, no downloads).")
        return lines.joined(separator: "\n") + "\n"
    }

    if let cold = report.coldProbe {
        lines.append("")
        lines.append("--- COLD START PROBE (first inference in fresh process, no prewarm) ---")
        lines.append("Case \(padRight(cold.id, to: 10)) | \(String(format: "%.2f", cold.latencyMs)) ms | pass=\(cold.overallPass ? "YES" : "NO") | action=\(cold.output?.action ?? "ERR") | mood=\(cold.output?.mood ?? "ERR") | queries=\((cold.output?.searchQueries ?? []).joined(separator: ", "))")
        if let usage = cold.tokenUsage {
            lines.append("  tokens: in=\(usage.inputTokens) (cached=\(usage.cachedInputTokens)), out=\(usage.outputTokens), reasoning=\(usage.reasoningTokens), total=\(usage.totalTokens)")
        }
        if !cold.failureReasons.isEmpty {
            lines.append("  notes/failures: \(cold.failureReasons.joined(separator: "; "))")
        }
    }

    if let prewarm = report.prewarmProbe {
        lines.append("")
        lines.append("--- PREWARM PROBE (session.prewarm() + respond) ---")
        lines.append("Case \(padRight(prewarm.id, to: 10)) | prewarm=\(String(format: "%.2f", prewarm.prewarmMs ?? 0)) ms | respond=\(String(format: "%.2f", prewarm.latencyMs)) ms | pass=\(prewarm.overallPass ? "YES" : "NO") | action=\(prewarm.output?.action ?? "ERR") | queries=\((prewarm.output?.searchQueries ?? []).joined(separator: ", "))")
        if !prewarm.failureReasons.isEmpty {
            lines.append("  notes/failures: \(prewarm.failureReasons.joined(separator: "; "))")
        }
    }

    if let lat = report.warmLatency, let acc = report.accuracy {
        lines.append("")
        lines.append("--- WARM STRATIFIED SUITE SUMMARY ---")
        lines.append("Warm Latency (n=\(lat.count)): min=\(String(format: "%.2f", lat.minMs)) ms | mean=\(String(format: "%.2f", lat.meanMs)) ms | p50=\(String(format: "%.2f", lat.p50Ms)) ms | p95=\(String(format: "%.2f", lat.p95Ms)) ms | max=\(String(format: "%.2f", lat.maxMs)) ms  [\(lat.percentileMethod)]")
        lines.append(String(format: "Runtime Success:     %d/%d (%.1f%%)", acc.runtimeSuccessCount, acc.totalWarmRuns, acc.runtimeSuccessRate * 100))
        lines.append(String(format: "Intent Accuracy:     %d/%d (%.1f%%)", acc.intentPassCount, acc.totalWarmRuns, acc.intentAccuracy * 100))
        lines.append(String(format: "Outcome Accuracy:    %d/%d (%.1f%%)", acc.outcomePassCount, acc.totalWarmRuns, acc.outcomeAccuracy * 100))
        lines.append("  Title Preservation:  \(acc.titleMatchCount)/\(acc.titleMatchTotal)")
        lines.append("  Artist Preservation: \(acc.artistMatchCount)/\(acc.artistMatchTotal)")
        lines.append(String(format: "Hygiene Pass:        %d/%d (%.1f%%) | Spoken <=16w: %d/%d",
                            acc.hygienePassCount, acc.totalWarmRuns, acc.hygienePassRate * 100,
                            acc.spokenUnder16WordsCount, acc.totalWarmRuns))
        lines.append(String(format: "Overall Pass:        %d/%d (%.1f%%)", acc.overallPassCount, acc.totalWarmRuns, acc.overallAccuracy * 100))
    }

    if !report.byStratum.isEmpty {
        lines.append("")
        lines.append("--- PER-STRATUM BREAKDOWN ---")
        for s in report.byStratum {
            let p50Str = s.latencyP50Ms.map { String(format: "%.1f", $0) } ?? "n/a"
            let p95Str = s.latencyP95Ms.map { String(format: "%.1f", $0) } ?? "n/a"
            let pct = String(format: "%.1f%%", s.overallAccuracy * 100)
            lines.append("\(padRight(s.stratum, to: 20)) | pass \(s.overallPassCount)/\(s.total) (\(pct)) | intent \(s.intentPassCount)/\(s.total) | outcome \(s.outcomePassCount)/\(s.total) | p50=\(p50Str) ms | p95=\(p95Str) ms")
        }
    }

    if !report.warmResults.isEmpty {
        lines.append("")
        lines.append("--- DETAILED WARM CASES ---")
        for r in report.warmResults {
            let status = r.overallPass ? "PASS" : "FAIL"
            let act = r.output?.action ?? "ERR"
            let mood = r.output?.mood ?? "ERR"
            let queries = r.output?.searchQueries.joined(separator: "; ") ?? ""
            let disc = r.output?.discoveryQueries.joined(separator: "; ") ?? ""
            let tok = r.tokenUsage.map { "tok=\($0.inputTokens)/\($0.outputTokens)" } ?? ""
            let latStr = String(format: "%7.2f", r.latencyMs)
            lines.append("[\(status)] r\(r.round) \(padRight(r.id, to: 7)) \(padRight(r.stratum, to: 19)) \(latStr) ms | act=\(padRight(act, to: 6)) mood=\(padRight(mood, to: 8)) \(tok) | q=[\(queries)] | d=[\(disc)]")
            if let note = r.output?.tasteNoteToSave, !note.isEmpty {
                lines.append("       tasteNote='\(note)' isBan=\(r.output?.isBan ?? false)")
            }
            if !r.failureReasons.isEmpty {
                lines.append("       FAILURES: \(r.failureReasons.joined(separator: " | "))")
            }
        }
    }

    if !report.failures.isEmpty {
        lines.append("")
        lines.append("--- FAILURE REPORT (\(report.failures.count)) ---")
        for f in report.failures {
            lines.append("• [r\(f.round) \(f.id) / \(f.stratum)] \"\(f.utterance)\"")
            for reason in f.failureReasons {
                lines.append("    - \(reason)")
            }
        }
    } else if !report.warmResults.isEmpty {
        lines.append("")
        lines.append("--- FAILURE REPORT (0) ---")
        lines.append("No warm-suite failures.")
    }

    return lines.joined(separator: "\n") + "\n"
}

// MARK: - CLI Entrypoint

@main
struct LocalModelProbeCLI {
    static func main() async {
        var outputDir = "build/local-model-eval"
        var rounds = 1
        var probeOnly = false
        var useGreedy = false

        let args = Array(CommandLine.arguments.dropFirst())
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--output-dir":
                if i + 1 < args.count {
                    outputDir = args[i + 1]
                    i += 1
                }
            case "--rounds":
                if i + 1 < args.count, let parsed = Int(args[i + 1]), parsed >= 1 {
                    rounds = parsed
                    i += 1
                }
            case "--probe-only":
                probeOnly = true
            case "--greedy":
                useGreedy = true
            case "--help", "-h":
                print("""
                Usage: local-model-probe [options]
                  --output-dir <path>   Directory for retained JSON/text logs (default: build/local-model-eval)
                  --rounds <N>          Number of warm passes over the 16-case stratified suite (default: 1)
                  --greedy              Use GenerationOptions(samplingMode: .greedy) instead of Mai default sampling
                  --probe-only          Check SystemLanguageModel availability only without running inference
                """)
                return
            default:
                break
            }
            i += 1
        }

        let now = Date()
        let iso = ISO8601DateFormatter()
        let tsFormatter = DateFormatter()
        tsFormatter.dateFormat = "yyyyMMdd-HHmmss"
        tsFormatter.locale = Locale(identifier: "en_US_POSIX")
        let timestampTag = tsFormatter.string(from: now)

        let osVer = ProcessInfo.processInfo.operatingSystemVersion
        let osVersionString = "\(osVer.majorVersion).\(osVer.minorVersion).\(osVer.patchVersion)"
        let memGB = Double(ProcessInfo.processInfo.physicalMemory) / (1024.0 * 1024.0 * 1024.0)

        let env = HostEnvironment(
            scopeNotice: "Standalone macOS Swift probe (no Mai app build, no simulator, no audio, no network/cloud, synthetic prompts only).",
            osVersion: osVersionString,
            hardwareModel: sysctlString("hw.model"),
            cpuBrand: sysctlString("machdep.cpu.brand_string"),
            physicalMemoryGB: round2(memGB),
            localeIdentifier: Locale.current.identifier,
            timestampISO8601: iso.string(from: now)
        )

        let availability = probeAvailability()
        let options = useGreedy
            ? GenerationOptions(samplingMode: .greedy)
            : GenerationOptions()
        let samplingModeDesc = useGreedy ? "greedy" : "default (mirrors Mai OnDeviceFoundationAgent)"

        var coldResult: CaseRunResult? = nil
        var prewarmResult: CaseRunResult? = nil
        var warmResults: [CaseRunResult] = []

        if availability.isAvailable && !probeOnly {
            // 1. Cold probe: very first inference in this process, no prewarm
            coldResult = await runSingleCase(
                SyntheticSuite.coldProbeCase,
                round: 0,
                phase: "cold",
                options: options,
                prewarmSession: false
            )

            // 2. Warm stratified suite across all 6 strata (fresh session per request, matching Mai)
            for r in 1...rounds {
                for testCase in SyntheticSuite.warmCases {
                    let result = await runSingleCase(
                        testCase,
                        round: r,
                        phase: "warm",
                        options: options,
                        prewarmSession: false
                    )
                    warmResults.append(result)
                }
            }

            // 3. Prewarm comparison probe
            prewarmResult = await runSingleCase(
                SyntheticSuite.prewarmProbeCase,
                round: 0,
                phase: "prewarm",
                options: options,
                prewarmSession: true
            )
        }

        let warmLatencies = warmResults.map(\.latencyMs)
        let warmLatencyStats = computeLatencyStats(warmLatencies)

        let accuracySummary: AccuracySummary? = {
            guard !warmResults.isEmpty else { return nil }
            let n = warmResults.count
            let rtOK = warmResults.filter(\.runtimeSuccess).count
            let intentOK = warmResults.filter(\.intentPass).count
            let outcomeOK = warmResults.filter(\.outcomePass).count
            let hygieneOK = warmResults.filter(\.hygienePass).count
            let spoken16 = warmResults.filter(\.spokenUnder16Words).count
            let overallOK = warmResults.filter(\.overallPass).count
            let titleCases = warmResults.compactMap(\.titleMatched)
            let artistCases = warmResults.compactMap(\.artistMatched)

            return AccuracySummary(
                totalWarmRuns: n,
                runtimeSuccessCount: rtOK,
                runtimeSuccessRate: round2(Double(rtOK) / Double(n)),
                intentPassCount: intentOK,
                intentAccuracy: round2(Double(intentOK) / Double(n)),
                outcomePassCount: outcomeOK,
                outcomeAccuracy: round2(Double(outcomeOK) / Double(n)),
                titleMatchCount: titleCases.filter { $0 }.count,
                titleMatchTotal: titleCases.count,
                artistMatchCount: artistCases.filter { $0 }.count,
                artistMatchTotal: artistCases.count,
                hygienePassCount: hygieneOK,
                hygienePassRate: round2(Double(hygieneOK) / Double(n)),
                spokenUnder16WordsCount: spoken16,
                overallPassCount: overallOK,
                overallAccuracy: round2(Double(overallOK) / Double(n))
            )
        }()

        let byStratum: [StratumSummary] = EvalStratum.allCases.compactMap { stratum in
            let subset = warmResults.filter { $0.stratum == stratum.rawValue }
            guard !subset.isEmpty else { return nil }
            let stats = computeLatencyStats(subset.map(\.latencyMs))
            let overallOK = subset.filter(\.overallPass).count
            return StratumSummary(
                stratum: stratum.rawValue,
                total: subset.count,
                runtimeSuccessCount: subset.filter(\.runtimeSuccess).count,
                intentPassCount: subset.filter(\.intentPass).count,
                outcomePassCount: subset.filter(\.outcomePass).count,
                overallPassCount: overallOK,
                overallAccuracy: round2(Double(overallOK) / Double(subset.count)),
                latencyP50Ms: stats?.p50Ms,
                latencyP95Ms: stats?.p95Ms
            )
        }

        let failures = warmResults.filter { !$0.overallPass }

        let report = BenchmarkReport(
            benchmarkName: "Mai Local FoundationModels Probe",
            standaloneVsAppNote: "Standalone macOS probe mirroring Mai/Services/Agent/OnDeviceFoundationAgent.swift prompts and @Generable schema; excludes app catalog/ranker/audio/iOS runtime.",
            samplingMode: samplingModeDesc,
            rounds: rounds,
            environment: env,
            availability: availability,
            coldProbe: coldResult,
            prewarmProbe: prewarmResult,
            warmLatency: warmLatencyStats,
            accuracy: accuracySummary,
            byStratum: byStratum,
            warmResults: warmResults,
            failures: failures
        )

        let textOutput = formatTextReport(report)
        print(textOutput)

        // Retain logs under ignored build/local-model-eval/
        do {
            let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let jsonData = try encoder.encode(report)

            let latestJSON = dirURL.appendingPathComponent("latest-report.json")
            let latestText = dirURL.appendingPathComponent("latest-report.txt")
            let stampedJSON = dirURL.appendingPathComponent("eval-\(timestampTag).json")
            let stampedText = dirURL.appendingPathComponent("eval-\(timestampTag).txt")

            try jsonData.write(to: latestJSON)
            try jsonData.write(to: stampedJSON)
            try Data(textOutput.utf8).write(to: latestText)
            try Data(textOutput.utf8).write(to: stampedText)

            print("Retained logs:")
            print("  JSON: \(latestJSON.path) (archive: \(stampedJSON.path))")
            print("  Text: \(latestText.path) (archive: \(stampedText.path))")
        } catch {
            fputs("Warning: failed to write retained logs to \(outputDir): \(error)\n", stderr)
            exit(2)
        }

        if !availability.isAvailable {
            exit(3)
        }
    }
}
