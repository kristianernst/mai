import Foundation

struct RankedSetResult: Sendable {
    let tracks: [Track]
    let discoveryTrackIDs: Set<String>
}

enum DJCandidateRanker {
    private enum SlotBucket: Hashable, Sendable {
        case core
        case discovery
        case fresh

        static func from(_ candidate: CandidateTrack) -> SlotBucket {
            if candidate.isDirectRequest { return .core }
            switch candidate.source {
            case .core: return .core
            case .discoveryTwoHop, .discoveryBridge: return .discovery
            case .freshRelease: return .fresh
            }
        }
    }

    private struct ScoredCandidate: Sendable {
        let candidate: CandidateTrack
        let artist: String
        let bucket: SlotBucket
        let baseScore: Double
        var selectionScore: Double
        let originalIndex: Int

        init(candidate: CandidateTrack, baseScore: Double, originalIndex: Int) {
            self.candidate = candidate
            self.artist = candidate.track.primaryArtistNormalized
            self.bucket = SlotBucket.from(candidate)
            self.baseScore = baseScore
            self.selectionScore = baseScore
            self.originalIndex = originalIndex
        }
    }

    private struct BucketQuotas: Sendable {
        var core: Int
        var discovery: Int
        var fresh: Int

        subscript(_ bucket: SlotBucket) -> Int {
            get {
                switch bucket {
                case .core: core
                case .discovery: discovery
                case .fresh: fresh
                }
            }
            set {
                switch bucket {
                case .core: core = newValue
                case .discovery: discovery = newValue
                case .fresh: fresh = newValue
                }
            }
        }

        mutating func consume(bucket: SlotBucket) {
            if self[bucket] > 0 {
                self[bucket] -= 1
            } else if core > 0 {
                core -= 1
            } else if discovery >= fresh && discovery > 0 {
                discovery -= 1
            } else if fresh > 0 {
                fresh -= 1
            }
        }
    }

    private static let hardArtistCap = 2
    private static let authorDiversityDecay = 0.55
    private static let softCooldownHours = 4.0
    private static let minReservedExplorationProximity = 0.45
    private static let minFreshPivotProximity = 0.70

    private static let stopWords: Set<String> = [
        "the", "and", "for", "with", "from", "into", "more", "less",
        "play", "music", "song", "songs", "track", "tracks", "some",
        "like", "very", "just", "that", "this", "want", "something"
    ]

    /// Word-boundary, case-insensitive ban matcher shared with `MaiOrchestrator`.
    /// Prevents substring false positives (e.g. banning `"Air"` never blocks `"Fair"` or `"Chair"`).
    static func isBanned(_ track: Track, bannedTerms: [String]) -> Bool {
        isBanned(track, banRegexes: compileBanRegexes(from: bannedTerms))
    }

    static func rankAndMix(
        candidates: [CandidateTrack],
        context: DJContext,
        reason: SetPlanReason,
        targetCount: Int = 8,
        pinDirectRequestFirst: Bool = false,
        now: Date = Date()
    ) -> RankedSetResult {
        guard targetCount > 0, !candidates.isEmpty else {
            return RankedSetResult(tracks: [], discoveryTrackIDs: [])
        }

        // MARK: Stage 1 — Hard Filtering & Deduplication

        let deduplicated = deduplicate(candidates)
        let banRegexes = compileBanRegexes(from: context.taste.bannedArtists)

        let currentTrackID = context.currentTrack?.id
        let currentDedupKey = context.currentTrack?.normalizedDedupKey
        let skipped = skippedTrack(from: reason)
        let skippedTrackID = skipped?.id
        let skippedDedupKey = skipped?.normalizedDedupKey

        var freshCandidates: [CandidateTrack] = []
        var reserveCandidates: [CandidateTrack] = []

        for candidate in deduplicated {
            if isBanned(candidate.track, banRegexes: banRegexes) {
                continue
            }

            if !candidate.isDirectRequest {
                let dedupKey = candidate.track.normalizedDedupKey
                if let currentTrackID, candidate.track.id == currentTrackID || dedupKey == currentDedupKey {
                    continue
                }
                if let skippedTrackID, candidate.track.id == skippedTrackID || dedupKey == skippedDedupKey {
                    continue
                }
                if let lastPlayed = context.taste.recentPlayedTrackDates[candidate.track.id] {
                    let hoursSince = max(0.0, now.timeIntervalSince(lastPlayed) / 3600.0)
                    if hoursSince < softCooldownHours {
                        reserveCandidates.append(candidate)
                        continue
                    }
                }
            }

            freshCandidates.append(candidate)
        }

        guard !freshCandidates.isEmpty || !reserveCandidates.isEmpty else {
            return RankedSetResult(tracks: [], discoveryTrackIDs: [])
        }

        // MARK: Stage 2 — Heavy Ranker (Multi-Action Expected Value Score)

        let directionTokens = buildDirectionTokens(context: context)
        let pivotAvoidArtists = buildPivotAvoidArtists(context: context, reason: reason)
        let currentYear = Calendar.current.component(.year, from: now)

        func scorePool(_ pool: [CandidateTrack], indexOffset: Int) -> [ScoredCandidate] {
            pool.enumerated().map { idx, candidate in
                ScoredCandidate(
                    candidate: candidate,
                    baseScore: scoreCandidate(
                        candidate,
                        context: context,
                        reason: reason,
                        directionTokens: directionTokens,
                        pivotAvoidArtists: pivotAvoidArtists,
                        currentYear: currentYear,
                        now: now
                    ),
                    originalIndex: indexOffset + idx
                )
            }
        }

        let scoredFresh = scorePool(freshCandidates, indexOffset: 0)
        let scoredReserve = scorePool(reserveCandidates, indexOffset: freshCandidates.count)

        // MARK: Stage 3 — Iterative AuthorDiversityScorer + Floor-Aware Slot Allocation + Arc Sequencing

        // Exclude below-floor off-taste exploration tracks whenever ANY qualifying candidate exists;
        // only relax below floor as an absolute last resort when total qualifying candidates == 0.
        let qualifyingFresh = scoredFresh.filter(isQualifying)
        let qualifyingReserve = scoredReserve.filter(isQualifying)
        let hasAnyQualifying = !qualifyingFresh.isEmpty || !qualifyingReserve.isEmpty

        var remainingFresh = hasAnyQualifying ? qualifyingFresh : scoredFresh
        let usableReserve = hasAnyQualifying ? qualifyingReserve : scoredReserve
        let effectiveTarget = min(targetCount, remainingFresh.count + usableReserve.count)
        // Soft-cooldown reserve pool is only consulted when qualifying fresh candidates are fewer than targetCount.
        var remainingReserve = remainingFresh.count < effectiveTarget ? usableReserve : []

        var quotas = computeQuotas(
            targetCount: effectiveTarget,
            explorationTemperature: context.taste.explorationTemperature,
            isStagnating: context.taste.isStagnating,
            reason: reason
        )

        var artistCounts: [String: Int] = [:]
        var pinnedFirst: ScoredCandidate?
        var selectedPool: [ScoredCandidate] = []

        if pinDirectRequestFirst, let pinnedIdx = bestDirectRequestIndex(in: remainingFresh) {
            let item = remainingFresh.remove(at: pinnedIdx)
            if !item.artist.isEmpty {
                artistCounts[item.artist, default: 0] += 1
            }
            quotas.consume(bucket: item.bucket)
            pinnedFirst = item
        }

        let picksNeeded = effectiveTarget - (pinnedFirst == nil ? 0 : 1)
        for _ in 0..<picksNeeded {
            let pick: ScoredCandidate?
            if !remainingFresh.isEmpty {
                pick = pickNext(
                    from: &remainingFresh,
                    quotas: &quotas,
                    artistCounts: &artistCounts,
                    enforceFloor: hasAnyQualifying
                )
            } else if !remainingReserve.isEmpty {
                pick = pickNext(
                    from: &remainingReserve,
                    quotas: &quotas,
                    artistCounts: &artistCounts,
                    enforceFloor: hasAnyQualifying
                )
            } else {
                pick = nil
            }

            if let pick {
                selectedPool.append(pick)
            } else {
                break
            }
        }

        let sequenced = sequenceArc(
            pinnedFirst: pinnedFirst,
            selected: selectedPool,
            context: context,
            reason: reason
        )

        let discoveryIDs = Set(
            sequenced
                .filter { $0.candidate.source.isDiscovery && !$0.candidate.isDirectRequest }
                .map { $0.candidate.track.id }
        )

        return RankedSetResult(
            tracks: sequenced.map(\.candidate.track),
            discoveryTrackIDs: discoveryIDs
        )
    }

    // MARK: - Stage 1 Helpers

    private static func deduplicate(_ candidates: [CandidateTrack]) -> [CandidateTrack] {
        var result: [CandidateTrack] = []
        var indexByTrackID: [String: Int] = [:]
        var indexByDedupKey: [String: Int] = [:]

        for incoming in candidates {
            let id = incoming.track.id
            let dedupKey = incoming.track.normalizedDedupKey

            if let existingIdx = indexByTrackID[id] ?? indexByDedupKey[dedupKey] {
                let merged = mergeDuplicate(existing: result[existingIdx], incoming: incoming)
                result[existingIdx] = merged
                indexByTrackID[id] = existingIdx
                indexByDedupKey[dedupKey] = existingIdx
                indexByTrackID[merged.track.id] = existingIdx
                indexByDedupKey[merged.track.normalizedDedupKey] = existingIdx
            } else {
                let idx = result.count
                indexByTrackID[id] = idx
                indexByDedupKey[dedupKey] = idx
                result.append(incoming)
            }
        }

        return result
    }

    private static func mergeDuplicate(
        existing: CandidateTrack,
        incoming: CandidateTrack
    ) -> CandidateTrack {
        let maxProximity = max(existing.tasteProximity, incoming.tasteProximity)

        // Direct requests always take precedence over non-direct duplicates.
        if existing.isDirectRequest != incoming.isDirectRequest {
            let winner = existing.isDirectRequest ? existing : incoming
            return CandidateTrack(
                track: winner.track,
                source: winner.source,
                tasteProximity: maxProximity,
                isDirectRequest: true
            )
        }

        if existing.isDirectRequest && incoming.isDirectRequest {
            let winner = preferredCandidate(existing, incoming, prioritizeCore: true)
            return CandidateTrack(
                track: winner.track,
                source: winner.source,
                tasteProximity: maxProximity,
                isDirectRequest: true
            )
        }

        // Prioritize `.core` over out-of-network duplicates while keeping highest `tasteProximity`.
        if (existing.source == .core) != (incoming.source == .core) {
            let coreWinner = existing.source == .core ? existing : incoming
            return CandidateTrack(
                track: coreWinner.track,
                source: .core,
                tasteProximity: maxProximity,
                isDirectRequest: false
            )
        }

        let winner = preferredCandidate(existing, incoming, prioritizeCore: false)
        return CandidateTrack(
            track: winner.track,
            source: winner.source,
            tasteProximity: maxProximity,
            isDirectRequest: false
        )
    }

    private static func preferredCandidate(
        _ existing: CandidateTrack,
        _ incoming: CandidateTrack,
        prioritizeCore: Bool
    ) -> CandidateTrack {
        if prioritizeCore && (existing.source == .core) != (incoming.source == .core) {
            return existing.source == .core ? existing : incoming
        }
        if incoming.tasteProximity > existing.tasteProximity + 1e-9 {
            return incoming
        }
        if existing.tasteProximity > incoming.tasteProximity + 1e-9 {
            return existing
        }
        if sourceTiePriority(incoming.source) != sourceTiePriority(existing.source) {
            return sourceTiePriority(incoming.source) > sourceTiePriority(existing.source) ? incoming : existing
        }
        // Prefer cleaner audio title over parenthetical video variants (e.g. "Instant Crush" over "(Official Video)").
        if incoming.track.title.count < existing.track.title.count {
            return incoming
        }
        return existing
    }

    private static func sourceTiePriority(_ source: CandidateSource) -> Int {
        switch source {
        case .freshRelease: 3
        case .discoveryTwoHop: 2
        case .discoveryBridge: 1
        case .core: 0
        }
    }

    private static func compileBanRegexes(from bannedTerms: [String]) -> [NSRegularExpression] {
        bannedTerms.compactMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let escaped = NSRegularExpression.escapedPattern(for: trimmed)
            let pattern = #"(?<![\p{L}\p{N}_])"# + escaped + #"(?![\p{L}\p{N}_])"#
            return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        }
    }

    private static func isBanned(_ track: Track, banRegexes: [NSRegularExpression]) -> Bool {
        guard !banRegexes.isEmpty else { return false }
        let haystacks = [track.artist, track.primaryArtistNormalized, track.title]
        for haystack in haystacks where !haystack.isEmpty {
            let range = NSRange(haystack.startIndex..<haystack.endIndex, in: haystack)
            for regex in banRegexes {
                if regex.firstMatch(in: haystack, options: [], range: range) != nil {
                    return true
                }
            }
        }
        return false
    }

    // MARK: - Stage 2 Heavy Ranker Helpers

    private static func scoreCandidate(
        _ candidate: CandidateTrack,
        context: DJContext,
        reason: SetPlanReason,
        directionTokens: Set<String>,
        pivotAvoidArtists: Set<String>,
        currentYear: Int,
        now: Date
    ) -> Double {
        let artist = candidate.track.primaryArtistNormalized

        // 1. Taste Affinity
        let rawLove = max(0.0, context.taste.artistLoveAffinities[artist] ?? 0.0)
        let artistLoveComponent = min(1.5, rawLove) * 0.45
        let proximityComponent = candidate.tasteProximity * 0.55

        let overlapBonus: Double
        if directionTokens.isEmpty {
            overlapBonus = 0.0
        } else {
            let trackText = [
                candidate.track.title,
                candidate.track.artist,
                candidate.track.album ?? ""
            ].joined(separator: " ")
            let matches = tokenize(trackText).intersection(directionTokens).count
            overlapBonus = min(0.28, Double(matches) * 0.14)
        }

        let directRequestBonus = candidate.isDirectRequest ? 0.25 : 0.0
        let tasteAffinity = artistLoveComponent + proximityComponent + overlapBonus + directRequestBonus

        // 2. Personal Novelty vs Exposure Fatigue (Taste-Proximity Gated)
        let clampedTemp = max(0.15, min(0.55, context.taste.explorationTemperature))
        var curiosityBoost = 0.70 + clampedTemp
        if case .discoverFresh = reason {
            curiosityBoost += 0.25
        }
        if context.taste.isStagnating {
            curiosityBoost += 0.20
        }

        let artistPlayCount = context.taste.recentPlayedArtistCounts[artist] ?? 0
        let currentArtist = context.currentTrack?.primaryArtistNormalized
        let skippedArtist = skippedTrack(from: reason)?.primaryArtistNormalized
        let isCurrentOrSkippedArtist = !artist.isEmpty && (artist == currentArtist || artist == skippedArtist)

        let proximityGate = max(0.0, min(1.0, (candidate.tasteProximity - 0.35) / 0.40))

        var noveltyAndFatigue = 0.0
        let isUnheardArtist = !artist.isEmpty
            && artistPlayCount == 0
            && context.taste.recentArtistLastPlayed[artist] == nil
            && !isCurrentOrSkippedArtist
        if isUnheardArtist {
            noveltyAndFatigue += 0.38 * curiosityBoost * proximityGate
        }
        if context.taste.recentPlayedTrackDates[candidate.track.id] == nil {
            noveltyAndFatigue += 0.18 * proximityGate
        }

        if !candidate.isDirectRequest {
            if let lastArtistDate = context.taste.recentArtistLastPlayed[artist] {
                let hoursSinceArtist = max(0.0, now.timeIntervalSince(lastArtistDate) / 3600.0)
                noveltyAndFatigue -= 0.55 * exp(-hoursSinceArtist / 8.0)
            }
            if artistPlayCount > 0 {
                noveltyAndFatigue -= 0.10 * Double(min(5, artistPlayCount))
            }
            if let lastTrackDate = context.taste.recentPlayedTrackDates[candidate.track.id] {
                let hoursSinceTrack = max(0.0, now.timeIntervalSince(lastTrackDate) / 3600.0)
                if hoursSinceTrack <= 72.0 {
                    noveltyAndFatigue -= 0.85 * exp(-hoursSinceTrack / 24.0)
                }
            }
        }

        // 3. Catalog Newness (Taste-Gated)
        let catalogNewness: Double
        let isRecentReleaseYear = (candidate.track.releaseYear ?? Int.min) >= (currentYear - 1)
        if isRecentReleaseYear || candidate.source == .freshRelease {
            var newnessRaw: Double
            if let releaseYear = candidate.track.releaseYear {
                if releaseYear >= currentYear {
                    newnessRaw = 0.52
                } else if releaseYear == currentYear - 1 {
                    newnessRaw = 0.36
                } else {
                    newnessRaw = 0.20
                }
            } else {
                newnessRaw = 0.42
            }
            if case .discoverFresh = reason {
                newnessRaw += 0.25
            }
            let tasteGate = 0.25 + 0.75 * candidate.tasteProximity
            catalogNewness = newnessRaw * tasteGate
        } else {
            catalogNewness = 0.0
        }

        // 4. Multimodal Relevancy & Stagnation / Early-Skip Pivot
        var multimodalFit = 0.0
        if let duration = candidate.track.durationSeconds {
            switch context.multimodal.activity {
            case .running, .cycling:
                if (150.0...330.0).contains(duration) {
                    multimodalFit += 0.18
                } else if duration > 450.0 {
                    multimodalFit -= 0.25
                }
            case .walking:
                if (150.0...390.0).contains(duration) {
                    multimodalFit += 0.12
                }
            case .stationary where !context.multimodal.isWeekend:
                if (200.0...480.0).contains(duration) {
                    multimodalFit += 0.10
                }
            case .stationary, .automotive, .unknown:
                break
            }
        }

        if context.multimodal.audioRoute == .headphones && candidate.source.isDiscovery {
            multimodalFit += 0.08 * proximityGate
        }

        let isPivoting = context.taste.isStagnating || isEarlySkip(reason)
        if isPivoting {
            let qualifiesForPivotBoost = candidate.source.isDiscovery
                && (candidate.source != .freshRelease || candidate.tasteProximity >= minFreshPivotProximity)
            if qualifiesForPivotBoost && !artist.isEmpty && !pivotAvoidArtists.contains(artist) {
                multimodalFit += 0.48
            } else if !candidate.isDirectRequest && !artist.isEmpty && pivotAvoidArtists.contains(artist) {
                multimodalFit -= 0.35
            }
        }

        // 5. Negative Feedback Demotion
        let negativeFeedback: Double
        if candidate.isDirectRequest {
            negativeFeedback = 0.0
        } else {
            let rawSkipPenalty = max(0.0, context.taste.artistSkipPenalties[artist] ?? 0.0)
            negativeFeedback = min(1.4, rawSkipPenalty * 0.65)
        }

        return tasteAffinity + noveltyAndFatigue + catalogNewness + multimodalFit - negativeFeedback
    }

    private static func buildDirectionTokens(context: DJContext) -> Set<String> {
        var combined = context.taste.preferenceNotes
        if let direction = context.activeDirection, !direction.isEmpty {
            combined.append(direction)
        }
        guard !combined.isEmpty else { return [] }
        return tokenize(combined.joined(separator: " "))
    }

    private static func tokenize(_ text: String) -> Set<String> {
        let parts = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        var tokens = Set<String>()
        for part in parts where part.count >= 3 {
            let token = String(part)
            if !stopWords.contains(token) {
                tokens.insert(token)
            }
        }
        return tokens
    }

    private static func buildPivotAvoidArtists(context: DJContext, reason: SetPlanReason) -> Set<String> {
        var avoid = Set<String>()
        if let currentArtist = context.currentTrack?.primaryArtistNormalized, !currentArtist.isEmpty {
            avoid.insert(currentArtist)
        }
        if let skippedArtist = skippedTrack(from: reason)?.primaryArtistNormalized, !skippedArtist.isEmpty {
            avoid.insert(skippedArtist)
        }
        let sortedRecent = context.taste.recentPlayedArtistCounts
            .filter { !$0.key.isEmpty && $0.value > 0 }
            .sorted { lhs, rhs in
                lhs.value != rhs.value ? lhs.value > rhs.value : lhs.key < rhs.key
            }
        for (idx, entry) in sortedRecent.enumerated() where idx < 2 || (idx < 3 && entry.value >= 2) {
            avoid.insert(entry.key)
        }
        return avoid
    }

    private static func skippedTrack(from reason: SetPlanReason) -> Track? {
        if case .earlySkip(let track) = reason { return track }
        return nil
    }

    private static func isEarlySkip(_ reason: SetPlanReason) -> Bool {
        if case .earlySkip = reason { return true }
        return false
    }

    private static func isQualifying(_ item: ScoredCandidate) -> Bool {
        item.bucket == .core || item.candidate.tasteProximity >= minReservedExplorationProximity
    }

    // MARK: - Stage 3 Selection & Arc Sequencing Helpers

    private static func computeQuotas(
        targetCount: Int,
        explorationTemperature: Double,
        isStagnating: Bool,
        reason: SetPlanReason
    ) -> BucketQuotas {
        guard targetCount > 0 else {
            return BucketQuotas(core: 0, discovery: 0, fresh: 0)
        }

        if case .discoverFresh = reason {
            let core = Int((Double(targetCount) * 0.30).rounded())
            let explore = max(0, targetCount - core)
            let fresh = (explore + 1) / 2
            return BucketQuotas(core: core, discovery: explore - fresh, fresh: fresh)
        }

        let clampedTemp = max(0.15, min(0.55, explorationTemperature))
        // Default temp = 0.30 -> exploreShare = 0.50 -> 4 core / 2 discovery / 2 fresh for targetCount = 8.
        var exploreShare = 0.20 + clampedTemp
        if isStagnating {
            exploreShare = min(0.80, exploreShare + 0.15)
        } else if isEarlySkip(reason) {
            exploreShare = min(0.75, exploreShare + 0.10)
        }

        let exploreTarget = min(targetCount, Int((Double(targetCount) * exploreShare).rounded()))
        let discoveryTarget = (exploreTarget + 1) / 2
        return BucketQuotas(
            core: max(0, targetCount - exploreTarget),
            discovery: discoveryTarget,
            fresh: exploreTarget - discoveryTarget
        )
    }

    private static func bestDirectRequestIndex(in pool: [ScoredCandidate]) -> Int? {
        let directIndices = pool.indices.filter { pool[$0].candidate.isDirectRequest }
        return bestCandidateIndex(in: pool, indices: directIndices, artistCounts: [:])
    }

    private static func effectiveScore(
        for item: ScoredCandidate,
        artistCounts: [String: Int]
    ) -> Double {
        guard !item.artist.isEmpty else { return item.baseScore }
        let count = artistCounts[item.artist, default: 0]
        guard count > 0 else { return item.baseScore }
        let multiplier = pow(authorDiversityDecay, Double(count))
        return item.baseScore >= 0
            ? item.baseScore * multiplier
            : item.baseScore - (1.0 - multiplier) * 0.50
    }

    private static func pickNext(
        from pool: inout [ScoredCandidate],
        quotas: inout BucketQuotas,
        artistCounts: inout [String: Int],
        enforceFloor: Bool
    ) -> ScoredCandidate? {
        guard !pool.isEmpty else { return nil }

        let underCapIndices = pool.indices.filter { idx in
            let artist = pool[idx].artist
            return artist.isEmpty || artistCounts[artist, default: 0] < hardArtistCap
        }
        let eligibleIndices = underCapIndices.isEmpty ? Array(pool.indices) : underCapIndices

        // 1. Prefer candidates belonging to a bucket with remaining quota (and meeting the exploration floor).
        let quotaMatchedIndices = eligibleIndices.filter { idx in
            let item = pool[idx]
            guard quotas[item.bucket] > 0 else { return false }
            return !enforceFloor || isQualifying(item)
        }

        // 2. Floor-aware fallback: when a reserved discovery/fresh bucket lacks qualifying tracks,
        // reassign the unused slot to `.core` or qualifying discovery (>= floor) rather than below-floor tracks.
        let searchIndices: [Int]
        if !quotaMatchedIndices.isEmpty {
            searchIndices = quotaMatchedIndices
        } else if enforceFloor {
            let qualifyingIndices = eligibleIndices.filter { isQualifying(pool[$0]) }
            searchIndices = qualifyingIndices.isEmpty ? eligibleIndices : qualifyingIndices
        } else {
            searchIndices = eligibleIndices
        }

        guard let bestIdx = bestCandidateIndex(in: pool, indices: searchIndices, artistCounts: artistCounts) else {
            return nil
        }

        var chosen = pool.remove(at: bestIdx)
        chosen.selectionScore = effectiveScore(for: chosen, artistCounts: artistCounts)
        if !chosen.artist.isEmpty {
            artistCounts[chosen.artist, default: 0] += 1
        }
        quotas.consume(bucket: chosen.bucket)
        return chosen
    }

    private static func bestCandidateIndex(
        in pool: [ScoredCandidate],
        indices: [Int],
        artistCounts: [String: Int]
    ) -> Int? {
        var bestIndex: Int?
        var bestScore = -Double.infinity

        for idx in indices {
            let item = pool[idx]
            let score = effectiveScore(for: item, artistCounts: artistCounts)
            guard let currentBestIdx = bestIndex else {
                bestIndex = idx
                bestScore = score
                continue
            }
            if isBetter(lhsScore: score, lhsItem: item, rhsScore: bestScore, rhsItem: pool[currentBestIdx]) {
                bestIndex = idx
                bestScore = score
            }
        }

        return bestIndex
    }

    private static func isBetter(
        lhsScore: Double,
        lhsItem: ScoredCandidate,
        rhsScore: Double,
        rhsItem: ScoredCandidate
    ) -> Bool {
        if abs(lhsScore - rhsScore) > 1e-9 { return lhsScore > rhsScore }
        if abs(lhsItem.baseScore - rhsItem.baseScore) > 1e-9 { return lhsItem.baseScore > rhsItem.baseScore }
        if abs(lhsItem.candidate.tasteProximity - rhsItem.candidate.tasteProximity) > 1e-9 {
            return lhsItem.candidate.tasteProximity > rhsItem.candidate.tasteProximity
        }
        return lhsItem.originalIndex < rhsItem.originalIndex
    }

    private static func sequenceArc(
        pinnedFirst: ScoredCandidate?,
        selected: [ScoredCandidate],
        context: DJContext,
        reason: SetPlanReason
    ) -> [ScoredCandidate] {
        var buckets: [SlotBucket: [ScoredCandidate]] = [.core: [], .discovery: [], .fresh: []]
        let sortedSelected = selected.sorted { lhs, rhs in
            if abs(lhs.selectionScore - rhs.selectionScore) > 1e-9 { return lhs.selectionScore > rhs.selectionScore }
            if abs(lhs.baseScore - rhs.baseScore) > 1e-9 { return lhs.baseScore > rhs.baseScore }
            return lhs.originalIndex < rhs.originalIndex
        }
        for item in sortedSelected {
            buckets[item.bucket, default: []].append(item)
        }

        var sequenced: [ScoredCandidate] = []
        let openingBucket: SlotBucket

        if let pinnedFirst {
            sequenced.append(pinnedFirst)
            openingBucket = .core
        } else if let opener = popOpener(from: &buckets, context: context, reason: reason) {
            sequenced.append(opener)
            openingBucket = opener.bucket
        } else {
            return []
        }

        let cycle = arcCycle(
            openingBucket: openingBucket,
            remainingCore: buckets[.core, default: []].count,
            remainingExplore: buckets[.discovery, default: []].count + buckets[.fresh, default: []].count
        )

        var cycleCursor = 0
        let remainingTotal = buckets.values.reduce(0) { $0 + $1.count }

        for _ in 0..<remainingTotal {
            let lastArtist = sequenced.last?.artist ?? ""
            var picked: ScoredCandidate?

            for offset in 0..<cycle.count {
                let candidateBucket = cycle[(cycleCursor + offset) % cycle.count]
                guard let top = buckets[candidateBucket]?.first else { continue }

                // Prevent below-floor filler from jumping ahead of higher-scoring tracks.
                if top.candidate.tasteProximity < minReservedExplorationProximity,
                   let higherBucket = bestNonEmptyBucket(
                       among: [.core, .discovery, .fresh].filter { $0 != candidateBucket },
                       in: buckets
                   ),
                   let higherTop = buckets[higherBucket]?.first,
                   higherTop.selectionScore > top.selectionScore + 1e-9
                {
                    continue
                }

                if let popped = popNext(from: &buckets, bucket: candidateBucket, avoidingArtist: lastArtist) {
                    picked = popped
                    cycleCursor = (cycleCursor + offset + 1) % cycle.count
                    break
                }
            }

            if picked == nil, let fallbackBucket = bestNonEmptyBucket(among: [.core, .discovery, .fresh], in: buckets) {
                picked = popNext(from: &buckets, bucket: fallbackBucket, avoidingArtist: lastArtist)
            }

            guard let picked else { break }
            sequenced.append(picked)
        }

        return sequenced
    }

    private static func popOpener(
        from buckets: inout [SlotBucket: [ScoredCandidate]],
        context: DJContext,
        reason: SetPlanReason
    ) -> ScoredCandidate? {
        let isPivoting = context.taste.isStagnating || isEarlySkip(reason)

        if isPivoting {
            // Pivot immediately on Slot 0 to the strongest qualifying discovery track
            // (fresh releases require >= 0.70 taste proximity to lead a pivot).
            if let bucket = bestNonEmptyBucket(among: [.discovery, .fresh], in: buckets, filter: { item in
                item.bucket == .fresh
                    ? item.candidate.tasteProximity >= minFreshPivotProximity
                    : item.candidate.tasteProximity >= minReservedExplorationProximity
            }) {
                return buckets[bucket]?.removeFirst()
            }
        }

        if case .discoverFresh = reason {
            if let bucket = bestNonEmptyBucket(among: [.fresh, .discovery], in: buckets, filter: {
                $0.candidate.tasteProximity >= minReservedExplorationProximity
            }) {
                return buckets[bucket]?.removeFirst()
            }
        }

        // Standard arc opens with Core unless an on-taste Fresh/Discovery track decisively outscores Core.
        let topCore = buckets[.core]?.first
        let bestNonCoreBucket = bestNonEmptyBucket(among: [.fresh, .discovery], in: buckets)
        if let topCore,
           let nonCoreBucket = bestNonCoreBucket,
           let topNonCore = buckets[nonCoreBucket]?.first
        {
            if topNonCore.candidate.tasteProximity >= minReservedExplorationProximity
                && topNonCore.selectionScore > topCore.selectionScore + 0.20
            {
                return buckets[nonCoreBucket]?.removeFirst()
            }
            return buckets[.core]?.removeFirst()
        }

        if topCore != nil { return buckets[.core]?.removeFirst() }
        if let nonCoreBucket = bestNonCoreBucket { return buckets[nonCoreBucket]?.removeFirst() }
        return nil
    }

    private static func arcCycle(
        openingBucket: SlotBucket,
        remainingCore: Int,
        remainingExplore: Int
    ) -> [SlotBucket] {
        switch openingBucket {
        case .core:
            return remainingCore >= remainingExplore - 1
                ? [.core, .discovery, .core, .fresh, .discovery, .core, .fresh]
                : [.discovery, .core, .fresh, .discovery, .core, .fresh, .discovery]
        case .discovery:
            return [.core, .fresh, .discovery, .core, .discovery, .fresh, .core]
        case .fresh:
            return [.discovery, .core, .fresh, .discovery, .core, .fresh, .discovery]
        }
    }

    private static func bestNonEmptyBucket(
        among candidates: [SlotBucket],
        in buckets: [SlotBucket: [ScoredCandidate]],
        filter: ((ScoredCandidate) -> Bool)? = nil
    ) -> SlotBucket? {
        var winner: SlotBucket?
        var winnerScore = -Double.infinity

        for bucket in candidates {
            guard let top = buckets[bucket]?.first else { continue }
            if let filter, !filter(top) { continue }
            if top.selectionScore > winnerScore + 1e-9 {
                winner = bucket
                winnerScore = top.selectionScore
            }
        }
        return winner
    }

    private static func popNext(
        from buckets: inout [SlotBucket: [ScoredCandidate]],
        bucket: SlotBucket,
        avoidingArtist lastArtist: String
    ) -> ScoredCandidate? {
        guard var queue = buckets[bucket], !queue.isEmpty else { return nil }

        let chosenIndex: Int
        if !lastArtist.isEmpty,
           queue[0].artist == lastArtist,
           let alternateIdx = queue.indices.first(where: { idx in
               queue[idx].artist != lastArtist
                   && (queue[idx].candidate.tasteProximity >= minReservedExplorationProximity
                       || queue[0].candidate.tasteProximity < minReservedExplorationProximity)
           })
        {
            chosenIndex = alternateIdx
        } else {
            chosenIndex = 0
        }

        let item = queue.remove(at: chosenIndex)
        buckets[bucket] = queue
        return item
    }
}
