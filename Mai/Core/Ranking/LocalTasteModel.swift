import Foundation

/// The song-aware fit uses hearts and early skips. The existing metadata-only fit
/// stays available as the control until the planning budget has been verified.
///
/// Uses L1/L2-regularized FTRL-Proximal online logistic regression over sparse,
/// cross-track generalizable features (metadata tokens, structural/version cues,
/// normalized artist & collaborator cues, optional release era and duration soft-bins,
/// and discovery channel propensity).
///
/// Design invariants:
/// - `LocalTasteModel()` is strictly neutral (`adjustment(for:)` returns `0.0`).
/// - Value type, `Equatable`, `Sendable`, zero persisted state (rebuilt from capped ledger).
/// - Bit-for-bit deterministic for a given sequence of `learn(...)` calls (locale-independent
///   tokenization and sorted feature accumulation).
/// - Conservative cold-start ramp and strict `[-maxAdjustment, +maxAdjustment]` output bounds
///   so learned adjustments refine `DJCandidateRanker` scores without overriding bans,
///   direct requests, exposure cooldowns, author diversity caps, or exploration floors.
struct LocalTasteModel: Equatable, Sendable {
    /// Strict symmetric bound in `DJCandidateRanker` score units.
    static let maxAdjustment: Double = 0.35

    private struct FeatureState: Equatable, Sendable {
        var z: Double = 0.0
        var n: Double = 0.0
    }

    private struct FeatureEntry: Sendable {
        let key: String
        let value: Double
    }

    // MARK: - Hyperparameters (FTRL-Proximal + Cold-Start Shrinkage)

    private static let alpha: Double = 0.45
    private static let beta: Double = 1.0
    private static let l1Penalty: Double = 0.12
    private static let l2Penalty: Double = 1.20

    private static let biasAlpha: Double = 0.25
    private static let biasBeta: Double = 1.0
    private static let biasL2Penalty: Double = 2.50

    /// Recency decay constant in days (~4.85-day half-life across the 14-day ledger window).
    private static let recencyTauDays: Double = 7.0
    /// Active recency-weighted signal mass at which cold-start confidence reaches 50%.
    private static let coldStartHalfMass: Double = 3.5
    /// Temperature scaling logit into `tanh` so strong consensus saturates smoothly inside `±maxAdjustment`.
    private static let logitTemperature: Double = 1.15

    /// Hard upper bound on stored sparse feature coordinates to keep memory strictly compact.
    private static let maxStoredFeatures: Int = 1_024
    private static let compactTargetFeatures: Int = 768

    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    // MARK: - Model State

    private var weights: [String: FeatureState] = [:]
    private var biasState: FeatureState = FeatureState()

    private(set) var updateCount: Int = 0
    private(set) var totalSignalWeight: Double = 0.0

    private var activeWeight: Double = 0
    var isNeutral: Bool { activeWeight == 0 && !profile.hasPreferences && corrections.isEmpty }
    var storedFeatureCount: Int { weights.count }

    private var profile = TasteProfile()
    var insights: [TasteInsight] { profile.insights }
    var usesFacts: Bool { profile.hasPreferences || !corrections.isEmpty }
    var tiredOfDiscovery: Bool { profile.tiredOfDiscovery }
    var corrections: [TastePattern: TasteCorrection] {
        get { profile.corrections }
        set { profile.corrections = newValue }
    }

    init() {}

    // MARK: - Online Training

    struct Example: Sendable {
        let track: Track
        let kind: ListeningSignalKind
        let discovery: Bool
        let date: Date
        var moment = TasteMoment()
    }

    /// The ledger is oldest first. Rebuild derived data after deletion or unheart.
    /// Pass the same knowledge to rankAndMix. Nil preserves the control arm.
    static func fit(_ examples: [Example], now: Date, knowledge: (any SongKnowledge)? = nil,
                    corrections: [TastePattern: TasteCorrection] = [:]) -> Self {
        let eligible = examples.filter {
            $0.track.provider.allowsLearning && $0.date <= now && now.timeIntervalSince($0.date) < 14 * 86400
        }.suffix(200)
        let votes = knowledge == nil ? Array(eligible) : eligible.filter { $0.kind != .completed }
        var model = fitMetadata(votes, now: now, activeOnly: knowledge != nil)
        model.updateCount = eligible.count
        if let knowledge { model.profile.fit(Array(eligible), now: now, knowledge: knowledge) }
        model.corrections = corrections
        return model
    }

    /// Check recent rankings over at most a day or 24 outcomes. Each
    /// score predates the outcome it is tested against. Ordering matters more
    /// than absolute probabilities for the ranker.
    private static func fitMetadata(_ examples: [Example], now: Date, activeOnly: Bool) -> Self {
        var model = Self()
        // A quiet night should not move the boundary without a new outcome.
        let last = examples.last?.date ?? now
        let recent = examples.suffix(24).firstIndex { last.timeIntervalSince($0.date) <= 86400 }
        let start = recent ?? examples.endIndex
        var positives = [Double](), skips = [Double]()
        var all = TasteProfile.Predictions()
        // When only a minority of positive choices are marked with a heart,
        // restore some of their weight without treating autoplay as approval.
        func strength(_ example: Example) -> Double {
            activeOnly && example.kind == .loved ? 2 : 1
        }
        for (i, example) in examples.enumerated() {
            let prediction = model.learn(track: example.track, kind: example.kind,
                                         wasDiscovery: example.discovery, ageDays: now.timeIntervalSince(example.date) / 86400,
                                         weight: strength(example))
            if activeOnly { all.add(example.kind, prediction) }
            guard i >= start else { continue }
            if example.kind == .earlySkip { skips.append(prediction) }
            else { positives.append(prediction) }
        }

        if activeOnly, examples.count >= 24, let accuracy = all.accuracy, accuracy < 0.56 {
            model.activeWeight = 0
        }

        // Discount the older history only when at least two thirds of
        // skip/positive pairs contradict its predictions. Ties never count.
        guard start > 0, skips.count >= 3, positives.count >= (activeOnly ? 2 : 3),
              examples.count - start >= (activeOnly ? 8 : 10) else { return model }
        let reversedPairs = skips.reduce(0) { count, skip in
            count + positives.filter { $0 < skip }.count
        }
        guard reversedPairs * 3 >= 2 * skips.count * positives.count else { return model }
        var adapted = Self()
        for (i, example) in examples.enumerated() {
            adapted.learn(track: example.track, kind: example.kind, wasDiscovery: example.discovery,
                          ageDays: now.timeIntervalSince(example.date) / 86400, weight: strength(example) * (i < start ? 0.05 : 1))
        }
        return adapted
    }

    /// Applies one regularized online logistic update from a listening outcome.
    ///
    /// - Parameters:
    ///   - track: Track metadata (title/artist always expected; album, releaseYear, durationSeconds optional).
    ///   - kind: Listener outcome (`.loved`, `.completed`, `.earlySkip`).
    ///   - wasDiscovery: Whether this track was served as an out-of-network discovery/fresh track.
    ///   - ageDays: Age of the listening event in days (`>= 0`). Older events decay exponentially.
    ///   - weight: Relative importance of the example in a replay.
    /// - Returns: Feature score immediately before the update, excluding the intercept.
    @discardableResult
    mutating func learn(
        track: Track,
        kind: ListeningSignalKind,
        wasDiscovery: Bool,
        ageDays: Double,
        weight: Double = 1
    ) -> Double {
        guard track.provider.allowsLearning else { return 0 }
        let safeAgeDays = ageDays.isFinite ? max(0.0, ageDays) : 0.0
        let recencyWeight = exp(-safeAgeDays / Self.recencyTauDays) * weight
        let (target, kindWeight) = Self.targetAndWeight(for: kind)
        let sampleWeight = kindWeight * recencyWeight

        guard sampleWeight.isFinite, sampleWeight >= 1e-6 else { return 0 }

        let features = Self.extractFeatures(track: track, isDiscovery: wasDiscovery)

        // Forward pass with current FTRL weights (sorted keys ensure deterministic FP summation).
        let biasWeight = Self.weightForBias(biasState)
        var activeWeights: [Double] = []
        activeWeights.reserveCapacity(features.count)

        var logit = biasWeight
        for entry in features {
            let state = weights[entry.key] ?? FeatureState()
            let w = Self.weightForFeature(state)
            activeWeights.append(w)
            logit += w * entry.value
        }

        let prediction = Self.sigmoid(logit)
        let residual = sampleWeight * (prediction - target)
        guard residual.isFinite else { return 0 }

        // Update regularized bias coordinate (absorbs global listener positivity/negativity baseline).
        Self.applyFTRLUpdate(
            state: &biasState,
            weight: biasWeight,
            gradient: residual,
            alpha: Self.biasAlpha,
            beta: Self.biasBeta
        )

        // Update sparse feature coordinates.
        for idx in features.indices {
            let entry = features[idx]
            let grad = residual * entry.value
            guard grad.isFinite, abs(grad) > 1e-12 else { continue }
            var state = weights[entry.key] ?? FeatureState()
            Self.applyFTRLUpdate(
                state: &state,
                weight: activeWeights[idx],
                gradient: grad,
                alpha: Self.alpha,
                beta: Self.beta
            )
            weights[entry.key] = state
        }

        updateCount += 1
        totalSignalWeight += sampleWeight
        if kind != .completed { activeWeight += sampleWeight }

        if weights.count > Self.maxStoredFeatures {
            compactWeights()
        }
        return logit - biasWeight
    }

    // MARK: - Inference

    /// Returns a bounded score adjustment in `DJCandidateRanker` score units (`[-maxAdjustment, +maxAdjustment]`).
    ///
    /// Uses the centered feature logit (excluding global intercept) scaled by a conservative
    /// cold-start confidence ramp and `tanh` saturation so unseen tracks with no matching learned
    /// features remain neutral (`0.0`).
    func adjustment(for candidate: CandidateTrack, facts: SongFacts? = nil,
                    moment: TasteMoment = .init()) -> Double {
        return adjustment(for: candidate, cues: TasteCues(facts), moment: moment)
    }

    func adjustment(for candidate: CandidateTrack, cues: TasteCues, moment: TasteMoment) -> Double {
        guard candidate.track.provider.allowsLearning else { return 0 }
        if let score = profile.score(cues, in: moment) { return score }
        guard activeWeight > 0, !weights.isEmpty else {
            return 0.0
        }

        let features = Self.extractFeatures(
            track: candidate.track,
            isDiscovery: candidate.source.isDiscovery
        )
        guard !features.isEmpty else { return 0.0 }

        var featureLogit = 0.0
        for entry in features {
            guard let state = weights[entry.key] else { continue }
            let w = Self.weightForFeature(state)
            if w != 0.0 {
                featureLogit += w * entry.value
            }
        }

        guard featureLogit.isFinite, featureLogit != 0.0 else { return 0.0 }

        // Autoplay can create many completions without a single deliberate choice.
        let confidence = activeWeight / (activeWeight + Self.coldStartHalfMass)
        let raw = Self.maxAdjustment * confidence * tanh(featureLogit / Self.logitTemperature)
        guard raw.isFinite else { return 0.0 }
        return max(-Self.maxAdjustment, min(Self.maxAdjustment, raw))
    }

    // MARK: - FTRL-Proximal Helpers

    private static func targetAndWeight(for kind: ListeningSignalKind) -> (target: Double, weight: Double) {
        switch kind {
        case .loved:
            return (1.0, 1.25)
        case .completed:
            return (0.80, 0.65)
        case .earlySkip:
            return (0.0, 1.10)
        }
    }

    private static func weightForBias(_ state: FeatureState) -> Double {
        let denom = (biasBeta + sqrt(max(0.0, state.n))) / biasAlpha + biasL2Penalty
        guard denom > 0 else { return 0.0 }
        return -state.z / denom
    }

    private static func weightForFeature(_ state: FeatureState) -> Double {
        let absZ = abs(state.z)
        guard absZ > l1Penalty else { return 0.0 }
        let sign: Double = state.z >= 0.0 ? 1.0 : -1.0
        let denom = (beta + sqrt(max(0.0, state.n))) / alpha + l2Penalty
        guard denom > 0 else { return 0.0 }
        return -(state.z - sign * l1Penalty) / denom
    }

    private static func applyFTRLUpdate(
        state: inout FeatureState,
        weight: Double,
        gradient: Double,
        alpha: Double,
        beta: Double
    ) {
        let nPrev = max(0.0, state.n)
        let nNext = nPrev + gradient * gradient
        let sigma = (sqrt(nNext) - sqrt(nPrev)) / alpha
        state.z += gradient - sigma * weight
        state.n = nNext
    }

    private static func sigmoid(_ x: Double) -> Double {
        let clamped = max(-20.0, min(20.0, x))
        return 1.0 / (1.0 + exp(-clamped))
    }

    private mutating func compactWeights() {
        let rankedKeys = weights.keys.sorted { lhs, rhs in
            let lState = weights[lhs] ?? FeatureState()
            let rState = weights[rhs] ?? FeatureState()
            let lScore = max(0.0, abs(lState.z) - Self.l1Penalty) + 0.01 * sqrt(max(0.0, lState.n))
            let rScore = max(0.0, abs(rState.z) - Self.l1Penalty) + 0.01 * sqrt(max(0.0, rState.n))
            if abs(lScore - rScore) > 1e-12 {
                return lScore > rScore
            }
            return lhs < rhs
        }

        let keep = Set(rankedKeys.prefix(Self.compactTargetFeatures))
        weights = weights.filter { keep.contains($0.key) }
    }

    // MARK: - Feature Extraction (Zero Train/Serve Skew)

    private static let stopWords: Set<String> = [
        "the", "and", "for", "with", "from", "into", "this", "that", "your", "you",
        "are", "was", "were", "have", "has", "not", "but", "all", "one", "two",
        "out", "off", "our", "her", "his", "its", "can", "will", "just", "like",
        "more", "less", "very", "some", "song", "songs", "track", "tracks", "music",
        "album", "single", "official", "video", "audio", "lyric", "lyrics",
        "visualizer", "version", "feat", "featuring", "part", "vol", "volume",
        "disc", "side", "untitled", "original", "mix", "edit", "tracklist",
        "various", "artists", "artist", "unknown"
    ]

    private static let genericAlbumNames: Set<String> = [
        "album", "single", "ep", "greatest hits", "best of", "compilation", "unknown"
    ]

    private static let cueLexicon: [(cue: String, triggers: Set<String>)] = [
        ("live", ["live", "concert", "session", "sessions", "kexp", "boiler", "unplugged"]),
        ("acoustic", ["acoustic", "stripped", "unplugged", "piano", "solo"]),
        ("remix", ["remix", "remixes", "rework", "bootleg", "vip", "club", "dub", "mashup", "megamix"]),
        ("extended", ["extended", "continuous"]),
        ("instrumental", ["instrumental", "instrumentals", "lofi", "beat", "beats", "ambient", "drone", "interlude", "overture", "prelude", "nocturne", "etude", "sonata"]),
        ("altered_speed", ["slowed", "reverb", "sped", "nightcore", "chopped", "screwed"]),
        ("remaster_demo", ["remaster", "remastered", "demo", "deluxe", "bonus", "anniversary"]),
        ("soundtrack", ["soundtrack", "score", "ost", "theme", "cinematic", "suite"])
    ]

    private static let durationCenters: [(key: String, center: Double)] = [
        ("dur:short", 110.0),
        ("dur:medium", 205.0),
        ("dur:long", 315.0),
        ("dur:extended", 450.0)
    ]

    private static let eraCenters: [(key: String, center: Double)] = [
        ("era:classic", 1974.0),
        ("era:80s", 1985.0),
        ("era:90s", 1995.0),
        ("era:2000s", 2005.0),
        ("era:2010s", 2015.0),
        ("era:2020s", 2024.0)
    ]

    private static func extractFeatures(track: Track, isDiscovery: Bool) -> [FeatureEntry] {
        var map: [String: Double] = [:]

        func addFeature(_ key: String, _ value: Double) {
            guard value.isFinite, value > 0 else { return }
            if let existing = map[key] {
                map[key] = max(existing, value)
            } else {
                map[key] = value
            }
        }

        // 1. Primary artist & collaborator features
        let primaryArtist = normalizeText(track.primaryArtistNormalized)
        if !primaryArtist.isEmpty && primaryArtist != "unknown" && primaryArtist != "various artists" {
            addFeature("a:\(primaryArtist)", 0.75)
        }

        let secondaryArtists = extractSecondaryArtists(from: track.artist, primary: primaryArtist)
        for coArtist in secondaryArtists.prefix(2) {
            addFeature("co:\(coArtist)", 0.45)
        }

        let hasCollabInTitle = titleHasCollaborationMarker(track.title)
        if !secondaryArtists.isEmpty || hasCollabInTitle {
            addFeature("meta:collab", 0.35)
        }

        // Artist descriptive tokens (helps generalize across scene-named ensembles/groups)
        let artistTokens = extractUniqueTokens(from: track.artist, limit: 6)
        if !artistTokens.isEmpty {
            let tokenWeight = min(0.40, 0.45 / sqrt(Double(artistTokens.count)))
            for tok in artistTokens {
                addFeature("at:\(tok)", tokenWeight)
            }
        }

        // 2. Title + optional album tokens and structural/version cues
        let titleRawTokens = rawWords(from: track.title)
        let albumText: String
        if let album = track.album {
            let normAlbum = normalizeText(album)
            albumText = genericAlbumNames.contains(normAlbum) ? "" : album
        } else {
            albumText = ""
        }
        let albumRawTokens = albumText.isEmpty ? [] : rawWords(from: albumText)
        let combinedRawSet = Set(titleRawTokens).union(albumRawTokens)

        var matchedCues: [String] = []
        for entry in cueLexicon {
            if !entry.triggers.isDisjoint(with: combinedRawSet) {
                matchedCues.append(entry.cue)
            }
        }
        if !matchedCues.isEmpty {
            let cueWeight = min(0.55, 0.65 / sqrt(Double(matchedCues.count)))
            for cue in matchedCues {
                addFeature("cue:\(cue)", cueWeight)
            }
        }

        let contentTokens = extractUniqueTokens(from: titleRawTokens + albumRawTokens, limit: 12)
        if !contentTokens.isEmpty {
            let contentWeight = min(0.60, 0.85 / sqrt(Double(contentTokens.count)))
            for tok in contentTokens {
                addFeature("t:\(tok)", contentWeight)
            }
        }

        // 3. Optional duration soft-bin features
        if let duration = track.durationSeconds, duration.isFinite, (15.0...3600.0).contains(duration) {
            for (key, weight) in softBin(value: duration, centers: durationCenters, scale: 0.55) {
                addFeature(key, weight)
            }
        }

        // 4. Optional release era soft-bin features
        if let year = track.releaseYear, (1920...2050).contains(year) {
            for (key, weight) in softBin(value: Double(year), centers: eraCenters, scale: 0.55) {
                addFeature(key, weight)
            }
        }

        // 5. Discovery channel propensity (active only for discovery so core-only history stays neutral to discovery)
        if isDiscovery {
            addFeature("ch:discovery", 0.45)
        }

        // Deterministic sorted order prevents hash-seed FP rounding drift.
        return map.keys.sorted().compactMap { key in
            guard let val = map[key] else { return nil }
            return FeatureEntry(key: key, value: val)
        }
    }

    private static func normalizeText(_ text: String) -> String {
        text
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: posixLocale)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func rawWords(from text: String) -> [String] {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: posixLocale)
        return folded
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    private static func extractUniqueTokens(from text: String, limit: Int) -> [String] {
        extractUniqueTokens(from: rawWords(from: text), limit: limit)
    }

    private static func extractUniqueTokens(from rawWords: [String], limit: Int) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        result.reserveCapacity(min(limit, rawWords.count))

        for raw in rawWords {
            guard raw.count >= 3 else { continue }
            guard raw.contains(where: { $0.isLetter }) else { continue }
            if stopWords.contains(raw) { continue }

            let stemmed = stemToken(raw)
            guard stemmed.count >= 3, !stopWords.contains(stemmed) else { continue }
            if seen.insert(stemmed).inserted {
                result.append(stemmed)
                if result.count >= limit { break }
            }
        }
        return result
    }

    /// Lightweight, deterministic plural/inflection normalizer so e.g. `"grooves"` matches `"groove"`
    /// and `"melodies"` matches `"melody"` without destructive stemming collisions.
    private static func stemToken(_ token: String) -> String {
        if token.count >= 6 && token.hasSuffix("ies") {
            return String(token.dropLast(3)) + "y"
        }
        if token.count >= 6 && token.hasSuffix("es") {
            let base = String(token.dropLast(2))
            if base.hasSuffix("x") || base.hasSuffix("ch") || base.hasSuffix("sh") {
                return base
            }
        }
        if token.count >= 5 && token.hasSuffix("s") {
            let excludedSuffixes = ["ss", "us", "is", "os", "as"]
            if !excludedSuffixes.contains(where: { token.hasSuffix($0) }) {
                return String(token.dropLast())
            }
        }
        return token
    }

    private static func extractSecondaryArtists(from rawArtist: String, primary: String) -> [String] {
        let folded = normalizeText(rawArtist)
        guard !folded.isEmpty else { return [] }

        let normalizedSeparators = folded
            .replacingOccurrences(of: #"\b(?:feat\.?|ft\.?|featuring|with)\b"#, with: ",", options: .regularExpression)
            .replacingOccurrences(of: ";", with: ",")

        let parts = normalizedSeparators
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != primary && $0 != "unknown" && $0 != "various artists" }

        var seen = Set<String>()
        var unique: [String] = []
        for part in parts where seen.insert(part).inserted {
            unique.append(part)
        }
        return unique
    }

    private static func titleHasCollaborationMarker(_ title: String) -> Bool {
        let folded = normalizeText(title)
        return folded.range(of: #"(?:^|[\s\(\[])(?:feat\.?|ft\.?|featuring)\b"#, options: .regularExpression) != nil
    }

    private static func softBin(
        value: Double,
        centers: [(key: String, center: Double)],
        scale: Double
    ) -> [(String, Double)] {
        guard let first = centers.first, let last = centers.last else { return [] }
        if value <= first.center {
            return [(first.key, scale)]
        }
        if value >= last.center {
            return [(last.key, scale)]
        }
        for idx in 0..<(centers.count - 1) {
            let lo = centers[idx]
            let hi = centers[idx + 1]
            if value >= lo.center && value <= hi.center {
                let span = hi.center - lo.center
                guard span > 0 else { return [(lo.key, scale)] }
                let t = (value - lo.center) / span
                var out: [(String, Double)] = []
                let loWeight = scale * (1.0 - t)
                let hiWeight = scale * t
                if loWeight > 1e-6 { out.append((lo.key, loWeight)) }
                if hiWeight > 1e-6 { out.append((hi.key, hiWeight)) }
                return out
            }
        }
        return []
    }
}

// MARK: - Listening situations and corrections

/// Only coarse facts observed at play start. Missing motion or route stays missing.
struct TasteMoment: Codable, Equatable, Sendable {
    enum Condition: String, Codable, CaseIterable, Sendable {
        case morning, midday, afternoon = "late afternoon", evening, night = "late night"
        case running, walking, cycling, stationary, automotive
        case headphones, speaker, carAudio, airPlay

        var phrase: String {
            switch self {
            case .morning: "in the morning"
            case .midday: "at midday"
            case .afternoon: "in the late afternoon"
            case .evening: "in the evening"
            case .night: "late at night"
            case .running: "on a run"
            case .walking: "on a walk"
            case .cycling: "on a bike ride"
            case .stationary: "when still"
            case .automotive: "in transit"
            case .headphones: "on headphones"
            case .speaker: "on speakers"
            case .carAudio: "on car speakers"
            case .airPlay: "on AirPlay"
            }
        }
    }

    private(set) var conditions: [Condition] = []

    init() {}
    init(_ condition: Condition) { conditions = [condition] }

    init(_ context: MultimodalContext, timeOfDay: String? = nil) {
        let daypart = Condition(rawValue: timeOfDay ?? context.timeOfDayLabel)
        if let daypart, [.morning, .midday, .afternoon, .evening, .night].contains(daypart) {
            conditions.append(daypart)
        }
        // The system also uses builtIn and unknown as fallbacks.
        if let activity = Condition(rawValue: context.activity.rawValue) { conditions.append(activity) }
        if let route = Condition(rawValue: context.audioRoute.rawValue) { conditions.append(route) }
    }
}

/// A correction targets the musical idea in every situation, including future fits.
enum TasteCorrection: Codable, Equatable, Sendable {
    case wrong
    case only(TasteMoment.Condition)
}

struct TasteInsight: Identifiable, Equatable, Sendable {
    let id: TastePattern
    let condition: TasteMoment.Condition?
    let plays: Int
    let hearts: Int
    let skips: Int

    var title: String {
        let when = condition.map { " " + $0.phrase } ?? ""
        return "You often like \(id.name)\(when)."
    }

    var evidence: String {
        "\(plays) plays, \(hearts) likes, \(skips) early " + (skips == 1 ? "skip" : "skips")
    }
}

// MARK: - Musical characteristics

enum TastePattern: Hashable, Codable, Sendable {
    case genre(String), feel(String), sound(String), pace(String), energy(String)
    case blend(String, String), style(String, String)

    var name: String {
        switch self {
        case .genre(let value): value
        case .feel(let value), .pace(let value), .energy(let value): "\(value) songs"
        case .sound(let value): "songs with \(value)"
        case .blend(let a, let b): "\(a) and \(b) together"
        case .style(let adjective, let genre): "\(adjective) \(genre)"
        }
    }
}

/// A few reliable cues beat counting every label a provider happens to supply.
struct TasteCues: Sendable {
    var values: [(pattern: TastePattern, strength: Double)] = []

    init(_ facts: SongFacts?) {
        guard let facts else { return }
        func strongest(_ labels: [SongFacts.Label], count: Int) -> [(String, Double)] {
            var result: [(String, Double)] = []
            for label in labels where label.weight.isFinite && label.weight > 0 {
                let name = label.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !name.isEmpty, name.count <= 40 else { continue }
                let weight = min(label.weight, 1) * (label.source == .artist ? 0.6 : 1)
                if let i = result.firstIndex(where: { $0.0 == name }) {
                    if result[i].1 >= weight { continue }
                    result.remove(at: i)
                }
                let index = result.firstIndex { $0.1 < weight || ($0.1 == weight && $0.0 > name) } ?? result.count
                if index < count {
                    result.insert((name, weight), at: index)
                    if result.count > count { result.removeLast() }
                }
            }
            return result
        }
        let genres = strongest(facts.genres, count: 2)
        for (genre, weight) in genres { values.append((.genre(genre), weight)) }
        if genres.count == 2 {
            let a = genres[0].0, b = genres[1].0
            values.append((.blend(min(a, b), max(a, b)), genres[1].1))
        }
        if let (feel, weight) = strongest(facts.feels, count: 1).first {
            values.append((.feel(feel), weight))
        }
        if let (sound, weight) = strongest(facts.sounds, count: 1).first {
            values.append((.sound(sound), weight))
        }
        func level(_ value: SongFacts.Level?, low: String, high: String) -> (String, Double)? {
            guard let value, (0...1).contains(value.value), abs(value.value - 0.5) >= 0.15 else { return nil }
            return (value.value < 0.5 ? low : high, value.source == .artist ? 0.3 : 1)
        }
        if let (pace, weight) = level(facts.pace, low: "slow", high: "fast") {
            values.append((.pace(pace), weight))
            if let (genre, strength) = genres.first {
                values.append((.style(pace, genre), min(weight, strength)))
            }
        }
        if let (energy, weight) = level(facts.energy, low: "gentle", high: "high-energy") {
            values.append((.energy(energy), weight))
        }
    }
}

extension TasteCues {
    /// A contrast needs both common ground and a known change. Unknown
    /// pace, for example, says nothing about whether a song is slower.
    func match(_ other: Self, contrast: Bool) -> Double? {
        var shared = 0.0, difference = 0.0
        var genreMatch = false
        for (key, weight) in values {
            switch key {
            case .blend, .style: continue
            default: break
            }
            if let pair = other.values.first(where: { $0.pattern == key }) {
                let importance: Double
                if case .genre = key {
                    genreMatch = true
                    importance = 2
                } else {
                    importance = 1
                }
                shared += importance * min(weight, pair.strength)
            } else if contrast {
                let changed = other.values.contains {
                    switch (key, $0.pattern) {
                    case (.pace, .pace), (.energy, .energy), (.feel, .feel), (.genre, .genre): true
                    default: false
                    }
                }
                if changed { difference += weight }
            }
        }
        guard shared > 0 else { return nil }
        if contrast { return difference > 0 ? difference + min(shared, 1) : nil }
        // A shared tempo alone should not beat a direct stylistic neighbour.
        return shared + (genreMatch ? 3 : 0)
    }
}

// MARK: - Evidence from choices

/// A short-lived summary. No titles, identifiers or raw sensor readings survive the fit.
struct TasteProfile: Equatable, Sendable {
    typealias Condition = TasteMoment.Condition
    typealias Example = LocalTasteModel.Example

    private struct Votes: Equatable, Sendable {
        var plays = 0, hearts = 0, skips = 0
        var yes = 0.0, no = 0.0

        mutating func record(_ kind: ListeningSignalKind, weight: Double) {
            plays += 1
            switch kind {
            case .loved: hearts += 1; yes += weight
            case .earlySkip: skips += 1; no += weight
            case .completed: break
            }
        }

        func supportsPreference(_ rate: Double) -> Bool {
            let mass = yes + no
            return mass >= 4 && abs(yes - mass * rate) >= 1.8 * sqrt(mass * rate * (1 - rate))
        }

        // Four neutral votes keep the first few choices modest.
        var score: Double { (yes - no) / (4 + yes + no) }
    }

    private struct Evidence: Equatable, Sendable {
        var all = Votes()
        var byCondition: [Condition: Votes] = [:]

        func preference(in moment: TasteMoment) -> (Double, Condition?) {
            var best = all.score
            var winner: Condition?
            for key in moment.conditions {
                guard let local = byCondition[key], local.hearts + local.skips >= 4 else { continue }
                let outside = all.yes - all.no - (local.yes - local.no)
                // A context has to disagree with choices elsewhere. A few matching
                // evenings shouldn't turn a general preference into an evening rule.
                guard outside * local.score < 0, abs(outside) >= 1,
                      abs(local.score - all.score) > max(0.15, abs(best - all.score)) else { continue }
                best = local.score
                winner = key
            }
            return (best, winner)
        }
    }

    private var evidence: [TastePattern: Evidence] = [:]
    var corrections: [TastePattern: TasteCorrection] = [:]
    private(set) var tiredOfDiscovery = false

    mutating func fit(_ examples: [Example], now: Date, knowledge: any SongKnowledge) {
        var seen = Set<String>()
        let plays = examples.reversed().filter {
            $0.kind == .completed || seen.insert($0.track.normalizedDedupKey).inserted
        }.reversed()
        let active = plays.filter { $0.kind != .completed }
        let discoveries = active.filter(\.discovery).suffix(3)
        tiredOfDiscovery = discoveries.count >= 3 && discoveries.allSatisfy {
            $0.kind == .earlySkip && now.timeIntervalSince($0.date) < 86400
        }
        guard let last = active.last else { return }
        let recent = active.suffix(24).filter { last.date.timeIntervalSince($0.date) <= 86400 }
        let boundary = recent.first?.date ?? last.date
        var latest = Self()
        var change = Predictions()
        let positive = Double(active.filter { $0.kind == .loved }.count)
        // When hearts are rare, compare a style to this listener's usual
        // response. Keep some absolute signal for one-sided histories.
        let rate = (positive + 4) / (Double(active.count) + 8)
        for example in plays {
            let cues = TasteCues(knowledge.facts(for: example.track))
            let age = now.timeIntervalSince(example.date)
            let weight = exp(-age / (7 * 86400))
            if example.kind != .completed, example.date >= boundary, let score = score(cues, in: example.moment) {
                change.add(example.kind, score)
            }
            record(example, cues, weight)
            if example.date >= boundary { latest.record(example, cues, weight) }
        }
        // A label seen only on autoplay must not displace metadata fallback.
        evidence = evidence.filter { $0.value.all.hearts + $0.value.all.skips > 0 }
        // Every score precedes the vote it predicts. Require sustained
        // contradiction to switch, and sit out long, uninformative histories.
        if recent.count >= 10, recent.count < active.count, let accuracy = change.accuracy, accuracy <= 1.0 / 3 {
            evidence = latest.evidence
        } else if active.count >= 24, positive >= 3, Double(active.count) - positive >= 3, !evidence.isEmpty {
            // Require at least one tendency stronger than ordinary sampling
            // noise. Test situations separately so opposite tastes don't cancel.
            abstain = !evidence.values.contains { row in
                row.all.supportsPreference(rate) || row.byCondition.values.contains { $0.supportsPreference(rate) }
            }
        }
        confidence = min(1, Double(active.count) / 8)
        baseRate = rate
    }

    struct Predictions {
        var hearts = [Double](), skips = [Double]()

        mutating func add(_ kind: ListeningSignalKind, _ score: Double) {
            if kind == .loved { hearts.append(score) } else { skips.append(score) }
        }

        var accuracy: Double? {
            guard hearts.count >= 3, skips.count >= 3 else { return nil }
            var wins = 0.0
            for heart in hearts {
                for skip in skips { wins += heart == skip ? 0.5 : heart > skip ? 1 : 0 }
            }
            return wins / Double(hearts.count * skips.count)
        }
    }

    private var abstain = false
    var hasPreferences: Bool { !abstain && !evidence.isEmpty }
    private var baseRate = 0.5
    private var confidence = 1.0

    private mutating func record(_ play: Example, _ cues: TasteCues, _ weight: Double) {
        for (key, strength) in cues.values {
            evidence[key, default: Evidence()].all.record(play.kind, weight: weight * strength)
            for condition in play.moment.conditions {
                evidence[key, default: Evidence()].byCondition[condition, default: Votes()]
                    .record(play.kind, weight: weight * strength)
            }
        }
    }

    /// Nil requests the existing metadata fallback. Zero is deliberate abstention.
    func score(_ cues: TasteCues, in moment: TasteMoment) -> Double? {
        var total = 0.0, matched = false, explicit = false
        for (pattern, weight) in cues.values {
            if let rule = corrections[pattern] {
                guard case .only(let condition) = rule, moment.conditions.contains(condition) else { return 0 }
                explicit = true
            }
            guard let row = evidence[pattern], row.all.hearts + row.all.skips > 0 else { continue }
            matched = true
            let preference = row.preference(in: moment)
            let mass = row.all.yes + row.all.no
            let center = (2 * baseRate - 1) * mass / (4 + mass)
            total += (preference.0 - center) * weight
        }
        if explicit { return LocalTasteModel.maxAdjustment }
        if abstain { return 0 }
        guard matched else { return nil }
        return LocalTasteModel.maxAdjustment * confidence * tanh(total)
    }

    var insights: [TasteInsight] {
        guard !abstain else { return [] }
        var choices = [(Double, TasteInsight)]()
        for (pattern, row) in evidence where corrections[pattern] == nil {
            func offer(_ votes: Votes, when condition: Condition?) {
                guard votes.hearts >= 2, votes.hearts > 2 * votes.skips, votes.score > 0.18 else { return }
                let insight = TasteInsight(id: pattern, condition: condition, plays: votes.plays,
                                           hearts: votes.hearts, skips: votes.skips)
                choices.append((votes.score, insight))
            }
            offer(row.all, when: nil)
            for (condition, local) in row.byCondition {
                if row.preference(in: TasteMoment(condition)).1 == condition { offer(local, when: condition) }
            }
        }
        choices.sort {
            if $0.0 != $1.0 { return $0.0 > $1.0 }
            return $0.1.title < $1.1.title
        }
        var result: [TasteInsight] = []
        for (_, insight) in choices where !result.contains(where: { $0.id == insight.id }) {
            result.append(insight)
            if result.count == 3 { break }
        }
        return result
    }
}
