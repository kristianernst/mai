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
        let cues: TasteCues
        let baseScore: Double
        let originalIndex: Int
        /// Known once the song is picked.
        var selectionScore = 0.0

        var bucket: SlotBucket { .from(candidate) }
    }

    private struct BucketQuotas: Sendable {
        private var left: [SlotBucket: Int]

        init(core: Int, discovery: Int, fresh: Int) {
            left = [.core: core, .discovery: discovery, .fresh: fresh]
        }

        subscript(_ bucket: SlotBucket) -> Int { left[bucket, default: 0] }

        mutating func consume(bucket: SlotBucket) {
            let explore: SlotBucket = self[.discovery] >= self[.fresh] ? .discovery : .fresh
            guard let paying = [bucket, .core, explore].first(where: { self[$0] > 0 }) else { return }
            left[paying, default: 0] -= 1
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

    /// One matcher per batch. A blocked word must never match inside a different name.
    struct BanFilter {
        /// A blocked word, and how it stands in a title or among artists when it's a name.
        private let terms: [(word: NSRegularExpression, name: NSRegularExpression?)]
        /// One song by one artist, so another “Hello” can still play.
        private let songs: [(title: String, artist: String)]
        /// “Never play country” is about the music, not about songs with that word in them.
        private let styles: [MusicStyle]
        var hasStyles: Bool { !styles.isEmpty }

        init(_ terms: [String]) {
            styles = terms.compactMap(StyleBook.style(named:))
            let terms = terms.filter { StyleBook.style(named: $0) == nil }
            let songs = terms.map { $0.components(separatedBy: Self.by) }
            self.songs = songs.filter { $0.count == 2 }.map { (SongTitle($0[0]).base, Self.normalize($0[1]).lowercased()) }
            self.terms = zip(terms, songs).filter { $1.count != 2 }.compactMap { term, _ in
                let text = Self.normalize(term), word = Self.spelling(of: text)
                guard !text.isEmpty, let anywhere = Self.regex(#"(?<![\p{L}\p{N}_])"# + word + Self.end) else { return nil }
                // “Dancing Queen” isn't Queen and Nick Drake isn't Drake, but the Miles Davis Quintet is Miles Davis.
                let name = NamedMusic.isArtist(term) ? Self.regex("(?:^|\(Self.joint))\\s*\(word)" + (text.contains(" ") ? Self.end : "(?=\\s*(?:$|\(Self.joint)))")) : nil
                return (anywhere, name)
            }
        }

        /// “AC/DC”, “AC DC” and “acdc” are one band, however somebody writes it.
        private static func spelling(of name: String) -> String {
            let parts = name.split { !$0.isLetter && !$0.isNumber }
            guard !parts.isEmpty else { return NSRegularExpression.escapedPattern(for: name) }
            return parts.map { $0.map(String.init).joined(separator: #"[^\p{L}\p{N}\s]?"#) }.joined(separator: #"[^\p{L}\p{N}]*"#)
        }
        private static let end = #"(?![\p{L}\p{N}_])"#
        /// What stands between names: “Playground Love — Air (feat. Beck)”.
        private static let joint = #"[,;&+()\[\]—–]|\s[-/]\s|\b(?:feat|ft|featuring|with|and|og|by|x|vs)\b\.?"#
        private static func regex(_ pattern: String) -> NSRegularExpression? { try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) }

        /// How a single song is written down.
        static func term(for track: Track) -> String { track.plainTitle + by + track.leadArtist }
        private static let by = " — "

        /// Whoever never wants country can still ask for Johnny Cash. Juju only doesn't pick him.
        func matches(_ track: Track, isAskedFor: Bool = false) -> Bool {
            songs.contains { $0.title == SongTitle(track.title).base && Self.normalize(track.artist).lowercased().contains($0.artist) }
                || isNamed(in: track.artist, asName: true) || isNamed(in: track.title, asName: true)
                || !isAskedFor && styles.contains { CatalogueEar.shared.isKind(of: $0, track) }
        }

        /// A name, or a wish in words, such as “mellow jazz for dinner”.
        func matches(_ text: String) -> Bool { isNamed(in: text) || styles.contains { StyleBook.names($0, in: text) || CatalogueEar.shared.isKnown(text, for: $0) } }

        private func isNamed(in text: String, asName: Bool = false) -> Bool {
            guard !terms.isEmpty, !text.isEmpty else { return false }
            let text = Self.normalize(text), all = NSRange(text.startIndex..., in: text)
            return terms.contains { word, name in
                word.firstMatch(in: text, range: all) != nil && (!asName || name.map { $0.firstMatch(in: text, range: all) != nil } ?? true)
            }
        }

        fileprivate static func normalize(_ text: String) -> String {
            text.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
    }

    static func rankAndMix(
        candidates: [CandidateTrack],
        context: DJContext,
        reason: SetPlanReason,
        targetCount: Int = 8,
        pinDirectRequestFirst: Bool = false,
        now: Date = Date(),
        playlistIDs: Set<String> = [],
        seedArtists: [String] = [],
        exhausted: Bool = false,
        languages: RecordingCheck.TitleLanguages? = nil
    ) -> RankedSetResult {
        guard targetCount > 0, !candidates.isEmpty else {
            return RankedSetResult(tracks: [], discoveryTrackIDs: [])
        }
        let knowledge = context.knowledge, firstMix = context.isFirstMix

        // MARK: 1. Leave out

        let limits = context.direction?.limits
        let recent = limits?.active == true && reason == .refill ? Set(context.recentQueueHistory.map(\.normalizedDedupKey)) : []
        let admitted = limits?.active == true ? candidates.filter {
            (!recent.contains($0.track.normalizedDedupKey) || $0.isDirectRequest) && limits?.allows($0.track, knowledge: knowledge) == true
        } : candidates
        let deduplicated = deduplicate(admitted)
        let banned = BanFilter(context.taste.bannedArtists + (context.direction?.stylesLeftOut ?? []))
        // Looking for more of what they like also finds strangers singing it. Jazz lives on that, a mix doesn't.
        var performers: [String: Set<String>] = [:]
        if context.direction?.style == nil {
            for song in context.taste.likedTracks + context.taste.recentTracks { performers[SongTitle(song.title).base, default: []].formUnion(SongTitle.credits(song.artist)) }
        }

        let currentTrackID = context.currentTrack?.id
        let currentDedupKey = context.currentTrack?.normalizedDedupKey
        let skipped = skippedTrack(from: reason)
        let skippedTrackID = skipped?.id
        let skippedDedupKey = skipped?.normalizedDedupKey

        // The same recording key and exposure date are needed for filtering
        // and scoring. Compute them once, especially for titles with editions.
        typealias Exposure = (candidate: CandidateTrack, lastPlayed: Date?)
        var freshCandidates: [Exposure] = []
        var reserveCandidates: [Exposure] = []

        for (candidate, dedupKey) in deduplicated {
            if banned.matches(candidate.track, isAskedFor: candidate.isDirectRequest) {
                continue
            }
            if !candidate.isDirectRequest, !performers.isEmpty, let own = performers[SongTitle(candidate.track.title).base],
               own.isDisjoint(with: SongTitle.credits(candidate.track.artist)) {
                continue
            }

            let byID = context.taste.recentPlayedTrackDates[candidate.track.id]
            let byName = context.taste.recentPlayedRecordingDates[dedupKey]
            let lastPlayed = byName.map { max(byID ?? $0, $0) } ?? byID
            if !candidate.isDirectRequest {
                if let currentTrackID, candidate.track.id == currentTrackID || dedupKey == currentDedupKey {
                    continue
                }
                if let skippedTrackID, candidate.track.id == skippedTrackID || dedupKey == skippedDedupKey {
                    continue
                }
                if let lastPlayed, limits?.familiarity != .familiar {
                    let hoursSince = max(0.0, now.timeIntervalSince(lastPlayed) / 3600.0)
                    if hoursSince < softCooldownHours {
                        reserveCandidates.append((candidate, lastPlayed))
                        continue
                    }
                }
            }

            freshCandidates.append((candidate, lastPlayed))
        }

        guard !freshCandidates.isEmpty || !reserveCandidates.isEmpty else {
            return RankedSetResult(tracks: [], discoveryTrackIDs: [])
        }

        // Explicit styles own the set, including the first refill. Direct
        // requests and an unprompted mix retain their separate sequencing.
        if !pinDirectRequestFirst, reason != .discoverFresh, let direction = context.direction,
           !candidates.contains(where: \.isDirectRequest),
           let request = RequestedSet(direction, knowledge: knowledge, playlistIDs: playlistIDs, seedArtists: seedArtists, languages: languages) {
            return request.choose(freshCandidates.map(\.candidate), in: context, afterSkip: skipped, count: targetCount, exhausted: exhausted)
        }

        // MARK: 2. Score

        let fit: DirectionFit?
        if knowledge != nil, !pinDirectRequestFirst {
            let direction = context.direction ?? context.activeDirection.flatMap(Direction.understand).map(Direction.init)
            fit = direction.flatMap(DirectionFit.init)
        } else {
            fit = nil
        }
        let directionTokens = buildDirectionTokens(context: context, includeDirection: fit == nil)
        let pivotAvoidArtists = buildPivotAvoidArtists(context: context, reason: reason)
        let currentYear = Calendar.current.component(.year, from: now)

        let moment = TasteMoment(context.multimodal, timeOfDay: context.timeOfDayLabel)
        let useFacts = fit != nil || firstMix || pinDirectRequestFirst || reason == .refill || context.taste.localModel.usesFacts
        let currentArtist = context.currentTrack?.primaryArtistNormalized
        let skippedArtist = skipped?.primaryArtistNormalized
        func scorePool(_ pool: [Exposure], indexOffset: Int) -> [ScoredCandidate] {
            pool.enumerated().map { idx, entry in
                let candidate = entry.candidate
                let artist = candidate.track.primaryArtistNormalized
                let facts = useFacts && candidate.track.provider.allowsLearning ? knowledge?.facts(for: candidate.track) : nil
                let cues = TasteCues(facts)
                return ScoredCandidate(
                    candidate: candidate, artist: artist, cues: cues,
                    baseScore: scoreCandidate(
                        candidate,
                        artist: artist,
                        lastPlayed: entry.lastPlayed,
                        currentArtist: currentArtist,
                        skippedArtist: skippedArtist,
                        cues: cues,
                        directionBonus: fit?.bonus(for: facts) ?? 0,
                        moment: moment,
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

        // MARK: 3. Pick and put in order

        // Songs far from their taste only play when there is nothing else.
        let qualifyingFresh = scoredFresh.filter(isQualifying)
        let qualifyingReserve = scoredReserve.filter(isQualifying)
        let hasAnyQualifying = !qualifyingFresh.isEmpty || !qualifyingReserve.isEmpty

        var remainingFresh = hasAnyQualifying ? qualifyingFresh : scoredFresh
        let usableReserve = hasAnyQualifying ? qualifyingReserve : scoredReserve
        let effectiveTarget = min(targetCount, remainingFresh.count + usableReserve.count)
        // Songs from the last hours only fill what's missing.
        var remainingReserve = remainingFresh.count < effectiveTarget ? usableReserve : []

        var quotas = computeQuotas(
            targetCount: effectiveTarget,
            explorationTemperature: context.taste.explorationTemperature,
            isStagnating: context.taste.isStagnating,
            reason: reason
        )

        if context.taste.localModel.tiredOfDiscovery, reason != .discoverFresh {
            let explore = min(quotas[.discovery] + quotas[.fresh], (effectiveTarget + 3) / 4)
            quotas = BucketQuotas(core: effectiveTarget - explore, discovery: (explore + 1) / 2, fresh: explore / 2)
        }

        var artistCounts: [String: Int] = [:]
        var opening: [ScoredCandidate] = []
        var selectedPool: [ScoredCandidate] = []

        func take(_ index: Int) {
            let item = remainingFresh.remove(at: index)
            if !item.artist.isEmpty { artistCounts[item.artist, default: 0] += 1 }
            quotas.consume(bucket: item.bucket)
            opening.append(item)
        }

        let introduce = firstMix && reason == .autonomous && !context.taste.isStagnating
            && context.activeDirection == nil && context.direction == nil
        if pinDirectRequestFirst, let pinned = bestDirectRequestIndex(in: remainingFresh) {
            take(pinned)
        } else if introduce, let familiar = familiarIndex(in: remainingFresh, taste: context.taste) {
            take(familiar)
        }

        // Match the request itself, even when the provider calls an unrelated
        // novelty track its best neighbour. Leave the regular arc alone on a miss.
        if let knowledge, opening.count < effectiveTarget {
            var anchor = opening.first?.cues
            if anchor == nil, reason == .refill, let seed = context.currentTrack, seed.provider.allowsLearning {
                anchor = TasteCues(knowledge.facts(for: seed))
            }
            if let anchor, !anchor.values.isEmpty,
               let near = neighbour(in: remainingFresh, of: anchor, avoiding: opening.first?.artist ?? currentArtist) {
                take(near)
                if introduce, opening.count < effectiveTarget,
                   let change = neighbour(in: remainingFresh, of: anchor, avoiding: opening.last?.artist, contrast: true),
                   artistCounts[remainingFresh[change].artist, default: 0] < hardArtistCap {
                    take(change)
                }
            }
        }
        let picksNeeded = effectiveTarget - opening.count
        for _ in 0..<picksNeeded {
            guard let pick = pickNext(from: &remainingFresh, quotas: &quotas, artistCounts: &artistCounts)
                ?? pickNext(from: &remainingReserve, quotas: &quotas, artistCounts: &artistCounts) else { break }
            selectedPool.append(pick)
        }

        let sequenced = opening.dropLast() + sequenceArc(
            pinnedFirst: opening.last,
            selected: selectedPool,
            context: context,
            reason: reason
        )

        let discoveryIDs = Set(
            sequenced
                .filter { $0.candidate.source.isDiscovery && !$0.candidate.isDirectRequest }
                .map { $0.candidate.track.id }
        )

        let ranked = sequenced.map(\.candidate.track)
        let tracks = limits?.filter(ranked, knowledge: knowledge) ?? ranked
        return RankedSetResult(tracks: tracks, discoveryTrackIDs: discoveryIDs.intersection(tracks.map(\.id)))
    }

    // MARK: - Leaving Out

    private static func deduplicate(_ candidates: [CandidateTrack]) -> [(CandidateTrack, String)] {
        var result: [(CandidateTrack, String)] = []
        result.reserveCapacity(candidates.count)
        var indexByTrackID: [String: Int] = [:]
        var indexByDedupKey: [String: Int] = [:]

        for incoming in candidates {
            let id = incoming.track.id
            let dedupKey = incoming.track.normalizedDedupKey

            if let existingIdx = indexByTrackID[id] ?? indexByDedupKey[dedupKey] {
                let merged = mergeDuplicate(existing: result[existingIdx].0, incoming: incoming)
                result[existingIdx] = (merged, merged.track.normalizedDedupKey)
                indexByTrackID[id] = existingIdx
                indexByDedupKey[dedupKey] = existingIdx
            } else {
                let idx = result.count
                indexByTrackID[id] = idx
                indexByDedupKey[dedupKey] = idx
                result.append((incoming, dedupKey))
            }
        }

        return result
    }

    private static func mergeDuplicate(
        existing: CandidateTrack,
        incoming: CandidateTrack
    ) -> CandidateTrack {
        let winner = if existing.isDirectRequest != incoming.isDirectRequest {
            existing.isDirectRequest ? existing : incoming
        } else if (existing.source == .core) != (incoming.source == .core) {
            existing.source == .core ? existing : incoming
        } else {
            preferredCandidate(existing, incoming)
        }
        return CandidateTrack(
            track: winner.track,
            source: winner.source,
            tasteProximity: max(existing.tasteProximity, incoming.tasteProximity),
            isDirectRequest: winner.isDirectRequest
        )
    }

    private static func preferredCandidate(_ existing: CandidateTrack, _ incoming: CandidateTrack) -> CandidateTrack {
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
        return incoming.track.title.count < existing.track.title.count ? incoming : existing
    }

    private static func sourceTiePriority(_ source: CandidateSource) -> Int {
        switch source {
        case .freshRelease: 3
        case .discoveryTwoHop: 2
        case .discoveryBridge: 1
        case .core: 0
        }
    }

    // MARK: - Scoring

    private static func scoreCandidate(
        _ candidate: CandidateTrack,
        artist: String,
        lastPlayed: Date?,
        currentArtist: String?,
        skippedArtist: String?,
        cues: TasteCues,
        directionBonus: Double,
        moment: TasteMoment,
        context: DJContext,
        reason: SetPlanReason,
        directionTokens: Set<String>,
        pivotAvoidArtists: Set<String>,
        currentYear: Int,
        now: Date
    ) -> Double {
        // 1. Taste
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
            + (candidate.isDirectRequest ? 0 : directionBonus)

        // 2. New to them, or played too much
        let clampedTemp = max(0.15, min(0.55, context.taste.explorationTemperature))
        var curiosityBoost = 0.70 + clampedTemp
        if case .discoverFresh = reason {
            curiosityBoost += 0.25
        }
        if context.taste.isStagnating {
            curiosityBoost += 0.20
        }

        let artistPlayCount = context.taste.recentPlayedArtistCounts[artist] ?? 0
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
        if lastPlayed == nil {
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
            if let lastTrackDate = lastPlayed {
                let hoursSinceTrack = max(0.0, now.timeIntervalSince(lastTrackDate) / 3600.0)
                if hoursSinceTrack <= 72.0 {
                    noveltyAndFatigue -= 0.85 * exp(-hoursSinceTrack / 24.0)
                }
            }
        }

        // 3. Newly released
        var catalogNewness = 0.0
        let releaseYear = candidate.track.releaseYear
        if (releaseYear ?? .min) >= currentYear - 1 || candidate.source == .freshRelease {
            var newnessRaw = switch releaseYear {
            case nil: 0.42
            case let year? where year >= currentYear: 0.52
            case currentYear - 1: 0.36
            default: 0.20
            }
            if case .discoverFresh = reason {
                newnessRaw += 0.25
            }
            catalogNewness = newnessRaw * (0.25 + 0.75 * candidate.tasteProximity)
        }

        // 4. The moment, and a change of course after skips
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

        // 5. Skipped artists
        let negativeFeedback: Double
        if candidate.isDirectRequest {
            negativeFeedback = 0.0
        } else {
            let rawSkipPenalty = max(0.0, context.taste.artistSkipPenalties[artist] ?? 0.0)
            negativeFeedback = min(1.4, rawSkipPenalty * 0.65)
        }

        // 6. What the taste model learned
        let rawLocalAdjustment = candidate.track.provider.allowsLearning && !candidate.isDirectRequest
            ? context.taste.localModel.adjustment(for: candidate, cues: cues, moment: moment) : 0
        let localModelAdjustment: Double
        if candidate.source.isDiscovery && candidate.tasteProximity < minReservedExplorationProximity {
            // Below-floor exploration tracks can never be lifted by learned boosts.
            localModelAdjustment = min(0.0, rawLocalAdjustment)
        } else {
            localModelAdjustment = rawLocalAdjustment
        }

        return tasteAffinity + noveltyAndFatigue + catalogNewness + multimodalFit - negativeFeedback + localModelAdjustment
    }

    private static func buildDirectionTokens(context: DJContext, includeDirection: Bool) -> Set<String> {
        var combined = context.taste.preferenceNotes
        if includeDirection, let direction = context.activeDirection, !direction.isEmpty {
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

    // MARK: - Picking and Ordering

    private static func computeQuotas(
        targetCount: Int,
        explorationTemperature: Double,
        isStagnating: Bool,
        reason: SetPlanReason
    ) -> BucketQuotas {
        if case .discoverFresh = reason {
            let core = Int((Double(targetCount) * 0.30).rounded())
            let explore = targetCount - core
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

    private static func familiarIndex(in pool: [ScoredCandidate], taste: TasteSnapshot) -> Int? {
        let eligible = pool.indices.filter {
            pool[$0].bucket == .core && pool[$0].candidate.tasteProximity >= minReservedExplorationProximity
        }
        for library in [taste.likedTracks, taste.recentTracks] {
            let known = Set(library.filter { $0.provider.allowsLearning }.map(\.primaryArtistNormalized))
            let familiar = eligible.filter { known.contains(pool[$0].artist) }
            if let index = bestCandidateIndex(in: pool, indices: familiar, artistCounts: [:]) { return index }
        }
        return bestCandidateIndex(in: pool, indices: eligible, artistCounts: [:])
    }

    private static func neighbour(in pool: [ScoredCandidate], of anchor: TasteCues,
                                  avoiding artist: String?, contrast: Bool = false) -> Int? {
        var best: Int?, score = -Double.infinity
        for (index, item) in pool.enumerated() where item.artist != artist
            && item.candidate.tasteProximity >= minReservedExplorationProximity {
            guard let match = anchor.match(item.cues, contrast: contrast) else { continue }
            let value = match + item.baseScore * 0.25
            if value > score {
                score = value
                best = index
            }
        }
        return best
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
        artistCounts: inout [String: Int]
    ) -> ScoredCandidate? {
        guard !pool.isEmpty else { return nil }

        let underCapIndices = pool.indices.filter { idx in
            let artist = pool[idx].artist
            return artist.isEmpty || artistCounts[artist, default: 0] < hardArtistCap
        }
        let eligibleIndices = underCapIndices.isEmpty ? Array(pool.indices) : underCapIndices

        var searchIndices = eligibleIndices.filter { quotas[pool[$0].bucket] > 0 }
        if searchIndices.isEmpty {
            // Discovery and new releases share the exploration budget. If one
            // source runs dry, use the other before giving a slot back to core.
            let explore = eligibleIndices.filter { pool[$0].bucket != .core }
            searchIndices = explore.isEmpty ? eligibleIndices : explore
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
        var best: (index: Int, score: Double)?
        for idx in indices {
            let score = effectiveScore(for: pool[idx], artistCounts: artistCounts)
            if let best, !isBetter(lhsScore: score, lhsItem: pool[idx], rhsScore: best.score, rhsItem: pool[best.index]) { continue }
            best = (idx, score)
        }
        return best?.index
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
        let sortedSelected = selected.sorted { lhs, rhs in
            if abs(lhs.selectionScore - rhs.selectionScore) > 1e-9 { return lhs.selectionScore > rhs.selectionScore }
            if abs(lhs.baseScore - rhs.baseScore) > 1e-9 { return lhs.baseScore > rhs.baseScore }
            return lhs.originalIndex < rhs.originalIndex
        }
        var buckets = Dictionary(grouping: sortedSelected, by: \.bucket)

        guard let opener = pinnedFirst ?? popOpener(from: &buckets, context: context, reason: reason) else { return [] }
        var sequenced = [opener]

        let cycle = arcCycle(
            openingBucket: opener.bucket,
            remainingCore: buckets[.core, default: []].count,
            remainingExplore: buckets[.discovery, default: []].count + buckets[.fresh, default: []].count
        )

        var cycleCursor = 0
        let remainingTotal = buckets.values.reduce(0) { $0 + $1.count }

        for _ in 0..<remainingTotal {
            let lastArtist = sequenced.last?.artist ?? ""
            for offset in 0..<cycle.count {
                let candidateBucket = cycle[(cycleCursor + offset) % cycle.count]
                guard let top = buckets[candidateBucket]?.first else { continue }

                // Prevent below-floor filler from jumping ahead of higher-scoring tracks. The best one always passes.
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

                guard let picked = popNext(from: &buckets, bucket: candidateBucket, avoidingArtist: lastArtist) else { continue }
                sequenced.append(picked)
                cycleCursor = (cycleCursor + offset + 1) % cycle.count
                break
            }
        }

        return sequenced
    }

    private static func popOpener(
        from buckets: inout [SlotBucket: [ScoredCandidate]],
        context: DJContext,
        reason: SetPlanReason
    ) -> ScoredCandidate? {
        if context.taste.isStagnating || isEarlySkip(reason),
           let bucket = bestNonEmptyBucket(among: [.discovery, .fresh], in: buckets, filter: {
               $0.candidate.tasteProximity >= ($0.bucket == .fresh ? minFreshPivotProximity : minReservedExplorationProximity)
           }) {
            return buckets[bucket]?.removeFirst()
        }

        if case .discoverFresh = reason,
           let bucket = bestNonEmptyBucket(among: [.fresh, .discovery], in: buckets, filter: {
               $0.candidate.tasteProximity >= minReservedExplorationProximity
           }) {
            return buckets[bucket]?.removeFirst()
        }

        // Standard arc opens with Core unless an on-taste Fresh/Discovery track decisively outscores Core.
        var bucket = SlotBucket.core
        if let other = bestNonEmptyBucket(among: [.fresh, .discovery], in: buckets), let top = buckets[other]?.first,
           top.selectionScore > (buckets[.core]?.first?.selectionScore ?? -.infinity) + 0.20 {
            bucket = other
        }
        return popNext(from: &buckets, bucket: bucket, avoidingArtist: "")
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
