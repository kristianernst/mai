import Darwin
import Foundation

/// Bounded, on-device track metadata catalog for fast repeat-request lookup.
///
/// Stores only non-sensitive catalog metadata (never signed media URLs, tokens, or audio bytes),
/// isolates entries per `MusicProviderKind` so identical IDs across providers never collide,
/// enforces a strict entry capacity with LRU eviction + TTL expiration, and persists a
/// versioned JSON index with debounced batched writes when initialized with a safe `fileURL`.
actor LocalCatalog {
    static let defaultCapacity: Int = 1500
    static let defaultTTL: TimeInterval = 7 * 24 * 60 * 60 // 7 days
    static let defaultFlushDebounceInterval: Duration = .milliseconds(750)
    static let schemaVersion: Int = 1

    private let persistenceURL: URL?
    private let capacity: Int
    private let ttl: TimeInterval
    private let flushDebounceInterval: Duration
    private let now: @Sendable () -> Date

    private var entries: [EntryKey: CatalogEntry] = [:]
    private var exactBucketsByProvider: [MusicProviderKind: [String: Set<EntryKey>]] = [:]
    private var tokenIndexByProvider: [MusicProviderKind: [String: Set<EntryKey>]] = [:]
    private var prefixBucketsByProvider: [MusicProviderKind: [String: Set<String>]] = [:]

    private var isDirty: Bool = false
    private var flushTask: Task<Void, Never>?
    private var writeEpoch: UInt64 = 0
    private(set) var diskFlushCount: Int = 0

    /// Creates a bounded local metadata catalog.
    /// Passing `fileURL == nil` keeps the catalog strictly in memory.
    init(fileURL: URL? = nil, capacity: Int = 1500) {
        self.init(
            fileURL: fileURL,
            capacity: capacity,
            ttl: Self.defaultTTL,
            flushDebounceInterval: Self.defaultFlushDebounceInterval,
            now: { Date() }
        )
    }

    /// Configurable initializer for deterministic TTL, debounce, and lifecycle testing.
    init(
        fileURL: URL?,
        capacity: Int,
        ttl: TimeInterval,
        flushDebounceInterval: Duration = LocalCatalog.defaultFlushDebounceInterval,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        let sanitizedURL = CatalogURLSanitizer.sanitizePersistenceFileURL(fileURL)
        let clampedCapacity = max(0, capacity)
        self.persistenceURL = sanitizedURL
        self.capacity = clampedCapacity
        self.ttl = ttl
        self.flushDebounceInterval = flushDebounceInterval
        self.now = now
    }

    private var loaded = false

    /// Rebuild the inverted index on this actor, never in the app's main-actor initializer.
    func prepare() {
        guard !loaded else { return }
        loaded = true
        guard let url = persistenceURL, capacity > 0, ttl > 0,
              let data = try? Data(contentsOf: url) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let decoded = try? decoder.decode(PersistedIndex.self, from: data),
              decoded.schemaVersion == Self.schemaVersion else { return }
        let timestamp = now()
        for persisted in decoded.entries {
            guard timestamp.timeIntervalSince(persisted.ingestedAt) < ttl,
                  let track = Self.sanitizeTrack(persisted.toTrack()) else { continue }
            let entry = CatalogEntry(track: track, ingestedAt: persisted.ingestedAt,
                                     lastAccessedAt: persisted.lastAccessedAt)
            upsert(entry, for: EntryKey(provider: track.provider, id: track.id))
        }
        evictIfOverCapacity()
    }

    deinit {
        flushTask?.cancel()
    }

    /// Number of currently live (non-expired) entries held in memory.
    var liveEntryCount: Int {
        prepare()
        let timestamp = now()
        return entries.values.reduce(0) { partial, entry in
            partial + (isExpired(entry, at: timestamp) ? 0 : 1)
        }
    }

    /// Ingests track metadata into the bounded catalog, sanitizing URLs, deduplicating by
    /// `(provider, id)`, refreshing TTL/LRU timestamps, and scheduling a batched disk write.
    func ingest(_ tracks: [Track]) {
        guard !Task.isCancelled else { return }
        prepare()
        guard capacity > 0, !tracks.isEmpty else { return }

        let timestamp = now()
        guard ttl > 0 else { return }

        var mutated = false
        for rawTrack in tracks {
            guard let sanitized = Self.sanitizeTrack(rawTrack) else { continue }
            let key = EntryKey(provider: sanitized.provider, id: sanitized.id)
            let entry = CatalogEntry(
                track: sanitized,
                ingestedAt: timestamp,
                lastAccessedAt: timestamp
            )
            upsert(entry, for: key)
            mutated = true
        }

        guard mutated else { return }

        pruneExpired(at: timestamp)
        evictIfOverCapacity()
        markDirtyAndScheduleFlush()
    }

    /// High-precision explicit title + artist lookup scoped to `provider`.
    /// Respects meaningful edition qualifiers (e.g. Live, Remix, Acoustic, Instrumental, Sped Up)
    /// while handling accents, common punctuation, featuring tags, and benign upload noise.
    func exactMatch(title: String, artist: String, provider: MusicProviderKind) -> Track? {
        prepare()
        let parsedQueryTitle = CatalogTextNormalizer.parseTitle(title)
        let parsedQueryArtist = CatalogTextNormalizer.parseArtist(
            artist,
            extraFeatured: parsedQueryTitle.featuredArtists
        )

        guard !parsedQueryTitle.baseTitle.isEmpty, !parsedQueryArtist.full.isEmpty else {
            return nil
        }
        guard let buckets = exactBucketsByProvider[provider] else {
            return nil
        }

        var candidateKeys = buckets[parsedQueryTitle.baseTitle] ?? []
        if parsedQueryTitle.combinedCanonical != parsedQueryTitle.baseTitle,
           let combinedMatches = buckets[parsedQueryTitle.combinedCanonical] {
            candidateKeys.formUnion(combinedMatches)
        }
        guard !candidateKeys.isEmpty else { return nil }

        let timestamp = now()
        var expiredKeys: [EntryKey] = []
        var bestKey: EntryKey?
        var bestScore: (artistRank: Int, exactBase: Int, cleanTitle: Int, richness: Int, ingestedAt: Date, id: String)?

        for key in candidateKeys {
            guard let entry = entries[key] else { continue }
            if isExpired(entry, at: timestamp) {
                expiredKeys.append(key)
                continue
            }

            guard CatalogTextNormalizer.titlesMatchExactly(parsedQueryTitle, entry.parsedTitle) else {
                continue
            }
            guard let artistRank = CatalogTextNormalizer.artistMatchRank(
                query: parsedQueryArtist,
                candidate: entry.parsedArtist
            ) else {
                continue
            }

            let exactBase = (parsedQueryTitle.baseTitle == entry.parsedTitle.baseTitle) ? 1 : 0
            let cleanTitle = entry.parsedTitle.hasBenignNoiseTag ? 0 : 1
            let richness = metadataRichness(entry.track)
            let candidateScore = (artistRank, exactBase, cleanTitle, richness, entry.ingestedAt, entry.track.id)

            if let currentBest = bestScore {
                if isBetterExactScore(candidateScore, than: currentBest) {
                    bestScore = candidateScore
                    bestKey = key
                }
            } else {
                bestScore = candidateScore
                bestKey = key
            }
        }

        for key in expiredKeys {
            removeEntry(for: key)
        }

        guard let matchedKey = bestKey, var matchedEntry = entries[matchedKey] else {
            return nil
        }

        matchedEntry.lastAccessedAt = timestamp
        entries[matchedKey] = matchedEntry
        return matchedEntry.track
    }

    /// Revalidate a tapped result by identity even if a background refill changed its rank.
    func recording(id: String, provider: MusicProviderKind) -> Track? {
        prepare()
        guard let entry = entries[EntryKey(provider: provider, id: id)],
              !isExpired(entry, at: now()) else { return nil }
        return entry.track
    }

    /// Searches cached metadata for `provider` using inverted token + prefix indexing.
    func search(_ query: String, provider: MusicProviderKind, limit: Int,
                recentIDs: [String] = [], requireAllTerms: Bool = false) -> [Track] {
        prepare()
        guard limit > 0 else { return [] }
        let normalizedQuery = CatalogTextNormalizer.foldAndClean(query)
        let rawQueryTokens = CatalogTextNormalizer.tokenize(normalizedQuery)
        var seenQueryTokens = Set<String>()
        var queryTokens: [String] = []
        queryTokens.reserveCapacity(rawQueryTokens.count)
        for token in rawQueryTokens where seenQueryTokens.insert(token).inserted {
            queryTokens.append(token)
        }
        guard !queryTokens.isEmpty else { return [] }

        guard let tokenIndex = tokenIndexByProvider[provider], !tokenIndex.isEmpty else {
            return []
        }

        let parsedQueryTitle = CatalogTextNormalizer.parseTitle(query)
        let queryEditionCategories = parsedQueryTitle.editionCategories
        let prefixBuckets = prefixBucketsByProvider[provider] ?? [:]

        // Gather candidate keys from inverted token + prefix postings.
        var candidateHitCounts: [EntryKey: Int] = [:]
        for token in queryTokens {
            var keysForToken = tokenIndex[token] ?? []

            if token.count >= 2 {
                let p2 = String(token.prefix(2))
                if let bucketTokens = prefixBuckets[p2] {
                    for indexedToken in bucketTokens where indexedToken != token && indexedToken.hasPrefix(token) {
                        if let posting = tokenIndex[indexedToken] {
                            keysForToken.formUnion(posting)
                        }
                    }
                }
            }

            for key in keysForToken {
                candidateHitCounts[key, default: 0] += 1
            }
        }

        guard !candidateHitCounts.isEmpty else { return [] }

        let timestamp = now()
        let totalQueryTokens = queryTokens.count
        let minRequiredHits = requireAllTerms ? totalQueryTokens : (totalQueryTokens + 1) / 2

        var expiredKeys: [EntryKey] = []
        var scored: [(entry: CatalogEntry, score: Double, fullCoverage: Bool)] = []
        scored.reserveCapacity(min(candidateHitCounts.count, 128))

        for (key, hitCount) in candidateHitCounts where hitCount >= minRequiredHits {
            guard let entry = entries[key] else { continue }
            if isExpired(entry, at: timestamp) {
                expiredKeys.append(key)
                continue
            }

            var score: Double = 0
            var matchedDistinct = 0

            for token in queryTokens {
                var tokenMatched = false
                if entry.titleTokens.contains(token) {
                    score += 32.0
                    tokenMatched = true
                } else if token.count >= 2 && entry.titleTokens.contains(where: { $0.hasPrefix(token) }) {
                    score += 18.0
                    tokenMatched = true
                }

                if entry.artistTokens.contains(token) {
                    score += 26.0
                    tokenMatched = true
                } else if token.count >= 2 && entry.artistTokens.contains(where: { $0.hasPrefix(token) }) {
                    score += 14.0
                    tokenMatched = true
                }

                if entry.albumTokens.contains(token) {
                    score += 9.0
                    tokenMatched = true
                } else if token.count >= 2 && entry.albumTokens.contains(where: { $0.hasPrefix(token) }) {
                    score += 4.5
                    tokenMatched = true
                }

                if tokenMatched {
                    matchedDistinct += 1
                }
            }

            guard matchedDistinct >= minRequiredHits else { continue }

            let fullCoverage = matchedDistinct == totalQueryTokens
            let coverageRatio = Double(matchedDistinct) / Double(totalQueryTokens)
            score += coverageRatio * 42.0
            if fullCoverage {
                score += 28.0
                // Favor the listener's recording over similarly named covers.
                if let position = recentIDs.firstIndex(of: key.id) {
                    score += 44 / (1 + Double(position) / 8)
                }
            }

            // Phrase / exact-field bonuses
            if entry.parsedTitle.combinedCanonical == normalizedQuery || entry.parsedTitle.baseTitle == normalizedQuery {
                score += 110.0
            } else if entry.parsedArtist.full == normalizedQuery || entry.parsedArtist.primary == normalizedQuery {
                score += 85.0
            } else if entry.parsedTitle.combinedCanonical.hasPrefix(normalizedQuery) {
                score += 45.0
            } else if entry.parsedArtist.full.hasPrefix(normalizedQuery) {
                score += 32.0
            } else if entry.parsedTitle.combinedCanonical.contains(normalizedQuery) {
                score += 24.0
            } else if entry.parsedArtist.full.contains(normalizedQuery) {
                score += 18.0
            }

            // Respect edition intent in ranking
            if !queryEditionCategories.isEmpty {
                if entry.parsedTitle.editionCategories == queryEditionCategories {
                    score += 30.0
                } else if !entry.parsedTitle.editionCategories.isDisjoint(with: queryEditionCategories) {
                    score += 12.0
                } else {
                    score -= 32.0
                }
            } else {
                if entry.parsedTitle.editionCategories.isEmpty {
                    score += 14.0
                } else {
                    score -= 16.0
                }
            }

            if !entry.parsedTitle.hasBenignNoiseTag {
                score += 4.0
            }
            if entry.track.artworkURL != nil {
                score += 1.0
            }

            let ageSeconds = max(0, timestamp.timeIntervalSince(entry.ingestedAt))
            let recencyBonus = 2.0 / (1.0 + ageSeconds / 86_400.0)
            score += recencyBonus

            scored.append((entry: entry, score: score, fullCoverage: fullCoverage))
        }

        for key in expiredKeys {
            removeEntry(for: key)
        }

        guard !scored.isEmpty else { return [] }

        // If full-coverage matches exist for a multi-token query, keep them ahead of partial matches.
        scored.sort { lhs, rhs in
            if lhs.fullCoverage != rhs.fullCoverage {
                return lhs.fullCoverage && !rhs.fullCoverage
            }
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            if lhs.entry.ingestedAt != rhs.entry.ingestedAt {
                return lhs.entry.ingestedAt > rhs.entry.ingestedAt
            }
            return lhs.entry.track.id < rhs.entry.track.id
        }

        var results: [Track] = []
        results.reserveCapacity(min(limit, scored.count))
        for item in scored {
            results.append(item.entry.track)
            if results.count >= limit {
                break
            }
        }
        return results
    }

    /// Immediately persists any pending batched changes to disk (no-op for memory-only catalogs).
    func flush() {
        flushTask?.cancel()
        flushTask = nil

        guard let url = persistenceURL else {
            isDirty = false
            return
        }

        if pruneExpired(at: now()) {
            isDirty = true
        }
        evictIfOverCapacity()

        guard isDirty else { return }
        writeIndexToDisk(at: url)
        isDirty = false
    }

    /// Clears all in-memory state, safely invalidates/cancels any pending batched writes,
    /// and removes the persisted file if present.
    func forget(_ provider: MusicProviderKind) {
        prepare()
        for key in entries.keys where key.provider == provider { removeEntry(for: key) }
        markDirtyAndScheduleFlush()
        flush()
    }

    func reset() throws {
        loaded = true
        writeEpoch &+= 1
        flushTask?.cancel()
        flushTask = nil
        isDirty = false

        entries.removeAll(keepingCapacity: false)
        exactBucketsByProvider.removeAll(keepingCapacity: false)
        tokenIndexByProvider.removeAll(keepingCapacity: false)
        prefixBucketsByProvider.removeAll(keepingCapacity: false)

        guard let url = persistenceURL else { return }
        // Only remove the index file. A directory at this path must survive a reset.
        try url.withUnsafeFileSystemRepresentation { path in
            guard let path else { throw CocoaError(.fileWriteInvalidFileName) }
            if unlink(path) != 0 {
                let error = errno
                if error != ENOENT { throw POSIXError(POSIXErrorCode(rawValue: error) ?? .EIO) }
            }
        }
    }

    // MARK: - Persistence & Batched Writes

    private func markDirtyAndScheduleFlush() {
        guard persistenceURL != nil else { return }
        isDirty = true
        guard flushTask == nil else { return }

        let scheduledEpoch = writeEpoch
        let delay = flushDebounceInterval
        flushTask = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            await self?.performScheduledFlush(expectedEpoch: scheduledEpoch)
        }
    }

    private func performScheduledFlush(expectedEpoch: UInt64) {
        guard !Task.isCancelled, expectedEpoch == writeEpoch else { return }
        flushTask = nil
        guard isDirty else { return }
        flush()
    }

    private func writeIndexToDisk(at url: URL) {
        let persistedEntries = entries.values
            .sorted { lhs, rhs in
                if lhs.lastAccessedAt != rhs.lastAccessedAt {
                    return lhs.lastAccessedAt > rhs.lastAccessedAt
                }
                if lhs.track.provider.rawValue != rhs.track.provider.rawValue {
                    return lhs.track.provider.rawValue < rhs.track.provider.rawValue
                }
                return lhs.track.id < rhs.track.id
            }
            .map { PersistedEntry(entry: $0) }

        let payload = PersistedIndex(
            schemaVersion: Self.schemaVersion,
            savedAt: now(),
            entries: persistedEntries
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(payload) else { return }

        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            try data.write(to: url, options: [.atomic])
            diskFlushCount += 1
        } catch {
            // Best-effort persistence: in-memory catalog remains intact even if disk write fails.
        }
    }

    // MARK: - Indexing, Eviction & Expiration

    private func upsert(_ entry: CatalogEntry, for key: EntryKey) {
        if entries[key] != nil {
            removeEntry(for: key)
        }
        entries[key] = entry
        addIndices(for: entry, key: key)
    }

    private func removeEntry(for key: EntryKey) {
        guard let removed = entries.removeValue(forKey: key) else { return }
        let provider = key.provider

        let title = removed.parsedTitle
        for name in [title.baseTitle, title.combinedCanonical] {
            Self.remove(key, from: &exactBucketsByProvider[provider, default: [:]], bucket: name)
        }
        for token in removed.allSearchTokens {
            Self.remove(key, from: &tokenIndexByProvider[provider, default: [:]], bucket: token)
            if token.count >= 2, tokenIndexByProvider[provider]?[token] == nil {
                Self.remove(token, from: &prefixBucketsByProvider[provider, default: [:]],
                            bucket: String(token.prefix(2)))
            }
        }
    }

    private static func remove<T: Hashable>(_ item: T, from index: inout [String: Set<T>], bucket: String) {
        index[bucket]?.remove(item)
        if index[bucket]?.isEmpty == true { index.removeValue(forKey: bucket) }
    }

    private func addIndices(for entry: CatalogEntry, key: EntryKey) {
        let provider = key.provider
        let title = entry.parsedTitle
        exactBucketsByProvider[provider, default: [:]][title.baseTitle, default: []].insert(key)
        if title.combinedCanonical != title.baseTitle {
            exactBucketsByProvider[provider, default: [:]][title.combinedCanonical, default: []].insert(key)
        }
        for token in entry.allSearchTokens {
            if token.count >= 2, tokenIndexByProvider[provider]?[token] == nil {
                prefixBucketsByProvider[provider, default: [:]][String(token.prefix(2)), default: []].insert(token)
            }
            tokenIndexByProvider[provider, default: [:]][token, default: []].insert(key)
        }
    }

    private func isExpired(_ entry: CatalogEntry, at timestamp: Date) -> Bool {
        guard ttl > 0 else { return true }
        return timestamp.timeIntervalSince(entry.ingestedAt) >= ttl
    }

    @discardableResult
    private func pruneExpired(at timestamp: Date) -> Bool {
        var expired: [EntryKey] = []
        for (key, entry) in entries where isExpired(entry, at: timestamp) {
            expired.append(key)
        }
        for key in expired {
            removeEntry(for: key)
        }
        return !expired.isEmpty
    }

    private func evictIfOverCapacity() {
        guard entries.count > capacity else { return }
        let excess = entries.count - capacity
        let victims = entries
            .sorted { lhs, rhs in
                if lhs.value.lastAccessedAt != rhs.value.lastAccessedAt {
                    return lhs.value.lastAccessedAt < rhs.value.lastAccessedAt
                }
                if lhs.value.ingestedAt != rhs.value.ingestedAt {
                    return lhs.value.ingestedAt < rhs.value.ingestedAt
                }
                if lhs.key.provider.rawValue != rhs.key.provider.rawValue {
                    return lhs.key.provider.rawValue < rhs.key.provider.rawValue
                }
                return lhs.key.id < rhs.key.id
            }
            .prefix(excess)
            .map(\.key)

        for key in victims {
            removeEntry(for: key)
        }
    }

    private static func sanitizeTrack(_ track: Track) -> Track? {
        let trimmedID = track.id.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURI = track.uri.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTitle = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedArtist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedID.isEmpty,
              !trimmedURI.isEmpty,
              !trimmedTitle.isEmpty,
              !trimmedArtist.isEmpty else {
            return nil
        }

        // Reject tracks carrying signed media URLs or sensitive URIs outright.
        guard CatalogURLSanitizer.isSafeTrackURI(trimmedURI) else {
            return nil
        }

        let trimmedAlbum = track.album?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty

        let safeDuration: Double?
        if let duration = track.durationSeconds, duration.isFinite, duration >= 0 {
            safeDuration = duration
        } else {
            safeDuration = nil
        }

        // Strip sensitive / non-HTTPS / private / signed artwork URLs while preserving safe track metadata.
        let safeArtworkURL = CatalogURLSanitizer.sanitizeArtworkURL(track.artworkURL)

        return Track(
            id: trimmedID,
            uri: trimmedURI,
            title: trimmedTitle,
            artist: trimmedArtist,
            album: trimmedAlbum,
            durationSeconds: safeDuration,
            provider: track.provider,
            artworkURL: safeArtworkURL,
            releaseYear: track.releaseYear
        )
    }

    private func metadataRichness(_ track: Track) -> Int {
        var score = 0
        if track.album != nil { score += 1 }
        if track.durationSeconds != nil { score += 1 }
        if track.artworkURL != nil { score += 1 }
        if track.releaseYear != nil { score += 1 }
        return score
    }

    private func isBetterExactScore(
        _ lhs: (artistRank: Int, exactBase: Int, cleanTitle: Int, richness: Int, ingestedAt: Date, id: String),
        than rhs: (artistRank: Int, exactBase: Int, cleanTitle: Int, richness: Int, ingestedAt: Date, id: String)
    ) -> Bool {
        if lhs.artistRank != rhs.artistRank { return lhs.artistRank > rhs.artistRank }
        if lhs.exactBase != rhs.exactBase { return lhs.exactBase > rhs.exactBase }
        if lhs.cleanTitle != rhs.cleanTitle { return lhs.cleanTitle > rhs.cleanTitle }
        if lhs.richness != rhs.richness { return lhs.richness > rhs.richness }
        if lhs.ingestedAt != rhs.ingestedAt { return lhs.ingestedAt > rhs.ingestedAt }
        return lhs.id < rhs.id
    }
}

// MARK: - Internal Storage Models

private struct EntryKey: Hashable, Sendable {
    let provider: MusicProviderKind
    let id: String
}

private struct CatalogEntry: Sendable {
    let track: Track
    let ingestedAt: Date
    var lastAccessedAt: Date

    let parsedTitle: ParsedTitle
    let parsedArtist: ParsedArtist
    let titleTokens: Set<String>
    let artistTokens: Set<String>
    let albumTokens: Set<String>
    let allSearchTokens: Set<String>

    init(track: Track, ingestedAt: Date, lastAccessedAt: Date) {
        self.track = track
        self.ingestedAt = ingestedAt
        self.lastAccessedAt = lastAccessedAt

        let parsedTitle = CatalogTextNormalizer.parseTitle(track.title)
        let parsedArtist = CatalogTextNormalizer.parseArtist(
            track.artist,
            extraFeatured: parsedTitle.featuredArtists
        )
        self.parsedTitle = parsedTitle
        self.parsedArtist = parsedArtist

        let titleTokens = Set(CatalogTextNormalizer.tokenize(parsedTitle.combinedCanonical))
        let artistTokens = parsedArtist.tokens
        let albumTokens: Set<String> = track.album.map {
            Set(CatalogTextNormalizer.tokenize(CatalogTextNormalizer.foldAndClean($0)))
        } ?? []

        self.titleTokens = titleTokens
        self.artistTokens = artistTokens
        self.albumTokens = albumTokens
        self.allSearchTokens = titleTokens.union(artistTokens).union(albumTokens)
    }
}

private struct PersistedIndex: Codable, Sendable {
    let schemaVersion: Int
    let savedAt: Date
    let entries: [PersistedEntry]
}

private struct PersistedEntry: Codable, Sendable {
    let id: String
    let uri: String
    let title: String
    let artist: String
    let album: String?
    let durationSeconds: Double?
    let provider: MusicProviderKind
    let artworkURL: String?
    let releaseYear: Int?
    let ingestedAt: Date
    let lastAccessedAt: Date

    init(entry: CatalogEntry) {
        self.id = entry.track.id
        self.uri = entry.track.uri
        self.title = entry.track.title
        self.artist = entry.track.artist
        self.album = entry.track.album
        self.durationSeconds = entry.track.durationSeconds
        self.provider = entry.track.provider
        self.artworkURL = entry.track.artworkURL?.absoluteString
        self.releaseYear = entry.track.releaseYear
        self.ingestedAt = entry.ingestedAt
        self.lastAccessedAt = entry.lastAccessedAt
    }

    func toTrack() -> Track {
        Track(
            id: id,
            uri: uri,
            title: title,
            artist: artist,
            album: album,
            durationSeconds: durationSeconds,
            provider: provider,
            artworkURL: artworkURL.flatMap(URL.init(string:)),
            releaseYear: releaseYear
        )
    }
}

// MARK: - URL & Signed Media Sanitization

private enum CatalogURLSanitizer {
    private static let maxURLLength = 2048
    private static let maxURILength = 512

    private static let forbiddenSystemPathPrefixes: [String] = [
        "/etc",
        "/private/etc",
        "/System",
        "/usr",
        "/bin",
        "/sbin",
        "/dev",
        "/var/root",
        "/private/var/root",
        "/Library/Keychains",
        "/private/var/db"
    ]

    private static let sensitiveQueryParamNames: Set<String> = [
        "token", "access_token", "refresh_token", "id_token", "auth", "authorization",
        "api_key", "apikey", "key", "secret", "client_secret", "private_key",
        "password", "passwd", "pwd", "session", "session_id", "sid", "cookie",
        "jwt", "bearer", "credential", "credentials", "oauth", "x-mai-token", "mai_token",
        // Signed media / presigned CDN parameters
        "sig", "signature", "lsig", "sp", "sparams", "expire", "expires", "exp",
        "policy", "key-pair-id", "hmac", "hdnts", "se", "sv", "sr", "st",
        "skoid", "sktid", "skt", "ske", "sks", "skv",
        "x-amz-signature", "x-amz-credential", "x-amz-security-token",
        "x-amz-expires", "x-amz-date", "x-amz-algorithm",
        "x-goog-signature", "x-goog-credential", "x-goog-expires",
        "x-goog-algorithm", "x-goog-date", "x-goog-security-token"
    ]

    private static let sensitiveQueryPrefixes: [String] = [
        "x-amz-",
        "x-goog-",
        "x-mai-"
    ]

    private static let mediaPathSubstrings: [String] = [
        "/videoplayback",
        "/stream/",
        "/prefetch/"
    ]

    private static let mediaExtensions: Set<String> = [
        "m3u8", "mpd", "mp4", "m4a", "m4v", "mp3", "webm", "opus", "aac", "flac", "wav", "ogg", "ts"
    ]

    private static let opaqueURISensitiveMarkers: [String] = [
        "token=", "access_token=", "sig=", "signature=", "expire=", "expires=",
        "auth=", "secret=", "password=", "api_key=", "apikey=", "x-amz-", "x-goog-",
        "x-mai-token", "bearer ", "googlevideo.com", "/videoplayback", "/stream/"
    ]

    static func sanitizePersistenceFileURL(_ url: URL?) -> URL? {
        guard let url, url.isFileURL, !url.hasDirectoryPath else { return nil }
        if url.user != nil || url.password != nil || url.query != nil || url.fragment != nil {
            return nil
        }
        if url.pathComponents.contains("..") {
            return nil
        }

        let standardized = url.standardizedFileURL
        let resolved = standardized.resolvingSymlinksInPath()
        for path in [standardized.path, resolved.path] {
            guard !path.isEmpty else { return nil }
            for prefix in forbiddenSystemPathPrefixes {
                if path == prefix || path.hasPrefix(prefix + "/") {
                    return nil
                }
            }
        }
        return standardized
    }

    static func sanitizeArtworkURL(_ url: URL?) -> URL? {
        guard let url else { return nil }
        return isSafePublicMetadataURL(url) ? url : nil
    }

    static func isSafeTrackURI(_ uri: String) -> Bool {
        guard !uri.isEmpty, uri.count <= maxURILength else { return false }
        if uri.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.whitespacesAndNewlines.contains($0) }) {
            return false
        }

        let lower = uri.lowercased()
        if lower.contains("://") || lower.hasPrefix("data:") || lower.hasPrefix("file:") || lower.hasPrefix("javascript:") || lower.hasPrefix("blob:") {
            guard let url = URL(string: uri) else { return false }
            return isSafePublicMetadataURL(url)
        }

        // Opaque provider URIs (e.g. "spotify:track:...", "ytm:track:...", "mai:ambient:...")
        for marker in opaqueURISensitiveMarkers {
            if lower.contains(marker) {
                return false
            }
        }
        if lower.contains("?") {
            return false
        }
        return true
    }

    private static func isSafePublicMetadataURL(_ url: URL) -> Bool {
        let absolute = url.absoluteString
        guard absolute.count <= maxURLLength else { return false }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return false
        }
        guard components.scheme?.lowercased() == "https" else {
            return false
        }
        guard components.user == nil, components.password == nil else {
            return false
        }
        guard let host = components.host?.lowercased(), !host.isEmpty else {
            return false
        }
        if isPrivateOrLocalHost(host) {
            return false
        }
        if host == "googlevideo.com" || host.hasSuffix(".googlevideo.com") {
            return false
        }

        let pathLower = components.path.lowercased()
        for marker in mediaPathSubstrings where pathLower.contains(marker) {
            return false
        }
        let ext = url.pathExtension.lowercased()
        if !ext.isEmpty && mediaExtensions.contains(ext) {
            return false
        }

        if let queryItems = components.queryItems {
            for item in queryItems {
                let name = item.name.lowercased()
                if sensitiveQueryParamNames.contains(name) {
                    return false
                }
                if sensitiveQueryPrefixes.contains(where: { name.hasPrefix($0) }) {
                    return false
                }
                if let value = item.value, looksLikeSecretValue(value) {
                    return false
                }
            }
        }

        if let fragment = components.fragment?.lowercased(), !fragment.isEmpty {
            for marker in opaqueURISensitiveMarkers where fragment.contains(marker) {
                return false
            }
            if fragment.contains("=") {
                return false
            }
        }

        return true
    }

    private static func looksLikeSecretValue(_ value: String) -> Bool {
        let lower = value.lowercased()
        if lower.hasPrefix("bearer ") { return true }
        // Heuristic for JWT tokens (header.payload.signature)
        if value.hasPrefix("eyJ"), value.split(separator: ".").count == 3, value.count >= 30 {
            return true
        }
        return false
    }

    private static func isPrivateOrLocalHost(_ rawHost: String) -> Bool {
        var host = rawHost
        if host.hasPrefix("[") && host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
        }
        while host.hasSuffix(".") {
            host.removeLast()
        }
        guard !host.isEmpty else { return true }

        if host == "localhost"
            || host.hasSuffix(".localhost")
            || host.hasSuffix(".local")
            || host.hasSuffix(".internal")
            || host.hasSuffix(".home.arpa")
            || host == "::"
            || host == "::1"
            || host == "0.0.0.0" {
            return true
        }

        // IPv6 private / link-local / IPv4-mapped loopback or private addresses
        if host.contains(":") {
            if host.hasPrefix("fe8") || host.hasPrefix("fe9") || host.hasPrefix("fea") || host.hasPrefix("feb")
                || host.hasPrefix("fc") || host.hasPrefix("fd") {
                return true
            }
            if let mappedStart = host.range(of: "::ffff:") {
                let tail = String(host[mappedStart.upperBound...])
                if isPrivateIPv4(tail) {
                    return true
                }
            }
            return false
        }

        // Single-label intranet hostnames (no dot)
        if !host.contains(".") {
            return true
        }

        return isPrivateIPv4(host)
    }

    private static func isPrivateIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        var octets: [Int] = []
        octets.reserveCapacity(4)
        for part in parts {
            guard !part.isEmpty, let value = Int(part), (0...255).contains(value) else {
                return false
            }
            octets.append(value)
        }
        let a = octets[0], b = octets[1]
        if a == 0 || a == 10 || a == 127 { return true }
        if a == 169 && b == 254 { return true }
        if a == 172 && (16...31).contains(b) { return true }
        if a == 192 && b == 168 { return true }
        if a == 100 && (64...127).contains(b) { return true }
        return false
    }
}

// MARK: - Text Normalization & Edition Parsing

private enum EditionCategory: String, Hashable, Comparable, Sendable {
    case acoustic
    case acapella
    case alternate
    case clean
    case cover
    case demo
    case edit
    case extended
    case instrumental
    case karaoke
    case live
    case lofi
    case orchestral
    case radioEdit
    case remix
    case slowed
    case spedUp
    case unplugged

    static func < (lhs: EditionCategory, rhs: EditionCategory) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

private struct ParsedTitle: Sendable {
    let baseTitle: String
    let editionTokens: [String]
    let editionTokenSet: Set<String>
    let editionCategories: Set<EditionCategory>
    let combinedCanonical: String
    let featuredArtists: [String]
    let hasBenignNoiseTag: Bool
}

private struct ParsedArtist: Sendable {
    let full: String
    let primary: String
    let primaryWithoutThe: String
    let fullWithoutThe: String
    let allArtists: Set<String>
    let allArtistsWithoutThe: Set<String>
    let tokens: Set<String>
}

private enum CatalogTextNormalizer {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    private static let apostropheCharacters: Set<Character> = ["'", "’", "‘", "ʼ", "`", "´"]

    private static let benignExactPhrases: Set<String> = [
        "official video",
        "official music video",
        "official audio",
        "official lyric video",
        "official lyrics video",
        "official visualizer",
        "official visualiser",
        "official hd video",
        "official 4k video",
        "music video",
        "lyric video",
        "lyrics video",
        "lyrics",
        "lyric",
        "visualizer",
        "visualiser",
        "audio",
        "video",
        "hd",
        "hq",
        "4k",
        "explicit",
        "album version",
        "original mix",
        "original version",
        "standard version",
        "single version",
        "bonus track",
        "deluxe",
        "deluxe edition",
        "mono",
        "stereo",
        "remaster",
        "remastered",
        "remastered version",
        "digital remaster",
        "digitally remastered"
    ]

    private static let editionNoiseWords: Set<String> = [
        "version", "official", "audio", "video", "hd", "hq", "4k", "remaster", "remastered", "explicit"
    ]

    private static let bareTrailingEditionPhrases: [([String], EditionCategory, [String])] = [
        (["slowed", "and", "reverb"], .slowed, ["slowed", "reverb"]),
        (["slowed", "reverb"], .slowed, ["slowed", "reverb"]),
        (["slowed", "down"], .slowed, ["slowed"]),
        (["sped", "up"], .spedUp, ["sped", "up"]),
        (["speed", "up"], .spedUp, ["sped", "up"]),
        (["radio", "edit"], .radioEdit, ["radio", "edit"]),
        (["extended", "mix"], .extended, ["extended", "mix"]),
        (["extended", "version"], .extended, ["extended"]),
        (["club", "mix"], .remix, ["club", "mix"]),
        (["dub", "mix"], .remix, ["dub", "mix"]),
        (["vip", "mix"], .remix, ["vip", "mix"]),
        (["dance", "mix"], .remix, ["dance", "mix"]),
        (["house", "mix"], .remix, ["house", "mix"]),
        (["radio", "mix"], .remix, ["radio", "mix"]),
        (["a", "cappella"], .acapella, ["acapella"]),
        (["mtv", "unplugged"], .unplugged, ["mtv", "unplugged"]),
        (["live", "version"], .live, ["live"]),
        (["live", "session"], .live, ["live", "session"]),
        (["acoustic", "version"], .acoustic, ["acoustic"]),
        (["instrumental", "version"], .instrumental, ["instrumental"]),
        (["demo", "version"], .demo, ["demo"]),
        (["karaoke", "version"], .karaoke, ["karaoke"]),
        (["piano", "version"], .acoustic, ["piano"]),
        (["lo", "fi"], .lofi, ["lofi"]),
        (["live"], .live, ["live"]),
        (["unplugged"], .unplugged, ["unplugged"]),
        (["remix"], .remix, ["remix"]),
        (["rmx"], .remix, ["remix"]),
        (["acoustic"], .acoustic, ["acoustic"]),
        (["instrumental"], .instrumental, ["instrumental"]),
        (["acapella"], .acapella, ["acapella"]),
        (["karaoke"], .karaoke, ["karaoke"]),
        (["demo"], .demo, ["demo"]),
        (["nightcore"], .spedUp, ["nightcore"]),
        (["slowed"], .slowed, ["slowed"]),
        (["lofi"], .lofi, ["lofi"]),
        (["rework"], .remix, ["rework"]),
        (["refix"], .remix, ["refix"]),
        (["bootleg"], .remix, ["bootleg"]),
        (["mashup"], .remix, ["mashup"])
    ]

    // MARK: Core Folding & Tokenization

    static func foldAndClean(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }

        let folded = raw.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: posixLocale
        )

        var transliterated = String()
        transliterated.reserveCapacity(folded.count + 4)
        for ch in folded {
            switch ch {
            case "ø": transliterated.append("o")
            case "æ": transliterated.append("ae")
            case "œ": transliterated.append("oe")
            case "ß": transliterated.append("ss")
            case "ł": transliterated.append("l")
            case "đ", "ð": transliterated.append("d")
            case "þ": transliterated.append("th")
            default:
                if !apostropheCharacters.contains(ch) {
                    transliterated.append(ch)
                }
            }
        }

        let chars = Array(transliterated)
        let count = chars.count
        var output = String()
        output.reserveCapacity(count + 8)
        var lastWasSpace = true

        func appendSpaceIfNeeded() {
            if !lastWasSpace {
                output.append(" ")
                lastWasSpace = true
            }
        }

        var i = 0
        while i < count {
            let ch = chars[i]

            if ch == "&" {
                appendSpaceIfNeeded()
                output.append("and")
                lastWasSpace = false
                appendSpaceIfNeeded()
                i += 1
                continue
            }

            if ch == "+" {
                let prevSpace = (i == 0) || chars[i - 1].isWhitespace
                let nextSpace = (i + 1 == count) || chars[i + 1].isWhitespace
                if prevSpace && nextSpace {
                    appendSpaceIfNeeded()
                    output.append("and")
                    lastWasSpace = false
                    appendSpaceIfNeeded()
                } else {
                    appendSpaceIfNeeded()
                }
                i += 1
                continue
            }

            if ch == "." {
                // Collapse dotted acronyms such as "R.E.M." -> "rem", "M.I.A." -> "mia", "B.B." -> "bb".
                let prevIsSingleLetter = i >= 1
                    && chars[i - 1].isLetter
                    && (i == 1 || !chars[i - 2].isLetter && !chars[i - 2].isNumber)
                let nextIsAcronymContinuation = (i + 1 < count)
                    && chars[i + 1].isLetter
                    && (i + 2 == count || chars[i + 2] == "." || !chars[i + 2].isLetter)
                if prevIsSingleLetter && nextIsAcronymContinuation {
                    // Omit dot so adjacent single-letter tokens fuse into one acronym token.
                    i += 1
                    continue
                }
                appendSpaceIfNeeded()
                i += 1
                continue
            }

            if ch.isLetter || ch.isNumber {
                output.append(ch)
                lastWasSpace = false
            } else {
                appendSpaceIfNeeded()
            }
            i += 1
        }

        if output.last == " " {
            output.removeLast()
        }
        return output
    }

    static func tokenize(_ normalizedText: String) -> [String] {
        guard !normalizedText.isEmpty else { return [] }
        return normalizedText.split(separator: " ").map(String.init)
    }

    // MARK: Title Parsing

    static func parseTitle(_ rawTitle: String) -> ParsedTitle {
        var featuredArtists: [String] = []
        var editionCategories: Set<EditionCategory> = []
        var editionTokens: [String] = []
        var hasBenignNoise = false

        // 1. Parse parenthetical (...) and bracket [...] segments.
        let afterBrackets = extractBracketSegments(
            from: rawTitle,
            featuredArtists: &featuredArtists,
            editionCategories: &editionCategories,
            editionTokens: &editionTokens,
            hasBenignNoise: &hasBenignNoise
        )

        // 2. Parse trailing dash-separated suffixes (" - ", " – ", " — ").
        let afterDashes = extractTrailingDashSuffixes(
            from: afterBrackets,
            featuredArtists: &featuredArtists,
            editionCategories: &editionCategories,
            editionTokens: &editionTokens,
            hasBenignNoise: &hasBenignNoise
        )

        // 3. Normalize remaining base title.
        var baseTokens = tokenize(foldAndClean(afterDashes))

        // 4. Handle bare trailing edition qualifiers when no bracket/dash edition was found.
        if editionCategories.isEmpty && baseTokens.count >= 2 {
            // Check bare "live at/from/on <venue>" (only when "live" is not the opening word).
            if let liveSplit = findBareLiveVenueIndex(in: baseTokens) {
                let qualifierSlice = Array(baseTokens[liveSplit...])
                baseTokens = Array(baseTokens[..<liveSplit])
                editionCategories.insert(.live)
                editionTokens.append(contentsOf: canonicalizeEditionTokens(qualifierSlice))
            } else {
                for (phrase, category, canonical) in bareTrailingEditionPhrases {
                    if baseTokens.count > phrase.count,
                       Array(baseTokens.suffix(phrase.count)) == phrase {
                        baseTokens.removeLast(phrase.count)
                        editionCategories.insert(category)
                        editionTokens.append(contentsOf: canonical)
                        break
                    }
                }
            }
        }

        // Guard against stripping the entire title if a track is literally titled "Live" or "Remix".
        let baseTitle: String
        if baseTokens.isEmpty {
            baseTitle = foldAndClean(rawTitle)
            editionCategories.removeAll()
            editionTokens.removeAll()
        } else {
            baseTitle = baseTokens.joined(separator: " ")
        }

        let combinedCanonical: String
        if editionTokens.isEmpty {
            combinedCanonical = baseTitle
        } else {
            combinedCanonical = "\(baseTitle) \(editionTokens.joined(separator: " "))"
        }

        return ParsedTitle(
            baseTitle: baseTitle,
            editionTokens: editionTokens,
            editionTokenSet: Set(editionTokens),
            editionCategories: editionCategories,
            combinedCanonical: combinedCanonical,
            featuredArtists: featuredArtists,
            hasBenignNoiseTag: hasBenignNoise
        )
    }

    static func titlesMatchExactly(_ query: ParsedTitle, _ candidate: ParsedTitle) -> Bool {
        guard !query.baseTitle.isEmpty, !candidate.baseTitle.isEmpty else { return false }
        guard query.editionCategories == candidate.editionCategories else { return false }
        if query.baseTitle == candidate.baseTitle && query.editionTokenSet == candidate.editionTokenSet {
            return true
        }
        if query.combinedCanonical == candidate.combinedCanonical {
            return true
        }
        return false
    }

    // MARK: Artist Parsing

    static func parseArtist(_ rawArtist: String, extraFeatured: [String] = []) -> ParsedArtist {
        let full = foldAndClean(rawArtist)
        let segments = splitArtistSegments(rawArtist)

        var normalizedSegments: [String] = []
        normalizedSegments.reserveCapacity(segments.count + extraFeatured.count)
        for seg in segments {
            let norm = foldAndClean(seg)
            if !norm.isEmpty {
                normalizedSegments.append(norm)
            }
        }
        for feat in extraFeatured {
            let norm = foldAndClean(feat)
            if !norm.isEmpty {
                normalizedSegments.append(norm)
            }
        }

        let primary = normalizedSegments.first ?? full
        let allSet = Set(normalizedSegments.isEmpty ? (full.isEmpty ? [] : [full]) : normalizedSegments)
        let primaryNoThe = stripLeadingThe(primary)
        let fullNoThe = stripLeadingThe(full)
        let allNoThe = Set(allSet.map(stripLeadingThe))

        var tokens = Set(tokenize(full))
        for seg in normalizedSegments {
            tokens.formUnion(tokenize(seg))
        }

        return ParsedArtist(
            full: full,
            primary: primary,
            primaryWithoutThe: primaryNoThe,
            fullWithoutThe: fullNoThe,
            allArtists: allSet,
            allArtistsWithoutThe: allNoThe,
            tokens: tokens
        )
    }

    static func artistMatchRank(query: ParsedArtist, candidate: ParsedArtist) -> Int? {
        guard !query.full.isEmpty, !candidate.full.isEmpty else { return nil }
        if query.full == candidate.full {
            return 4
        }
        if !query.fullWithoutThe.isEmpty && query.fullWithoutThe == candidate.fullWithoutThe {
            return 3
        }
        if !query.primary.isEmpty
            && query.primary == candidate.primary
            && query.allArtists.isSubset(of: candidate.allArtists) {
            return 2
        }
        if !query.primaryWithoutThe.isEmpty
            && query.primaryWithoutThe == candidate.primaryWithoutThe
            && query.allArtistsWithoutThe.isSubset(of: candidate.allArtistsWithoutThe) {
            return 1
        }
        return nil
    }

    // MARK: Private Parsing Helpers

    private static func extractBracketSegments(
        from raw: String,
        featuredArtists: inout [String],
        editionCategories: inout Set<EditionCategory>,
        editionTokens: inout [String],
        hasBenignNoise: inout Bool
    ) -> String {
        let chars = Array(raw)
        let count = chars.count
        var rebuilt = String()
        rebuilt.reserveCapacity(count)

        var i = 0
        while i < count {
            let ch = chars[i]
            if ch == "(" || ch == "[" {
                let closing: Character = (ch == "(") ? ")" : "]"
                var depth = 1
                var j = i + 1
                while j < count && depth > 0 {
                    if chars[j] == ch { depth += 1 }
                    else if chars[j] == closing { depth -= 1 }
                    j += 1
                }
                if depth == 0 {
                    let inner = String(chars[(i + 1)..<(j - 1)])
                    switch classifySegment(inner) {
                    case .featuring(let artists):
                        featuredArtists.append(contentsOf: artists)
                        rebuilt.append(" ")
                    case .benign:
                        hasBenignNoise = true
                        rebuilt.append(" ")
                    case .edition(let categories, let tokens):
                        editionCategories.formUnion(categories)
                        editionTokens.append(contentsOf: tokens)
                        rebuilt.append(" ")
                    case .keepInTitle:
                        rebuilt.append(" ")
                        rebuilt.append(inner)
                        rebuilt.append(" ")
                    }
                    i = j
                    continue
                }
            }
            rebuilt.append(ch)
            i += 1
        }
        return rebuilt
    }

    private static func extractTrailingDashSuffixes(
        from raw: String,
        featuredArtists: inout [String],
        editionCategories: inout Set<EditionCategory>,
        editionTokens: inout [String],
        hasBenignNoise: inout Bool
    ) -> String {
        var current = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let separators = [" - ", " – ", " — "]

        while true {
            var bestRange: Range<String.Index>?
            for sep in separators {
                if let range = current.range(of: sep, options: .backwards) {
                    if let existing = bestRange {
                        if range.lowerBound > existing.lowerBound {
                            bestRange = range
                        }
                    } else {
                        bestRange = range
                    }
                }
            }

            guard let sepRange = bestRange else { break }
            let prefix = String(current[..<sepRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let suffix = String(current[sepRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !prefix.isEmpty, !suffix.isEmpty else { break }

            switch classifySegment(suffix) {
            case .featuring(let artists):
                featuredArtists.append(contentsOf: artists)
                current = prefix
            case .benign:
                hasBenignNoise = true
                current = prefix
            case .edition(let categories, let tokens):
                editionCategories.formUnion(categories)
                editionTokens.append(contentsOf: tokens)
                current = prefix
            case .keepInTitle:
                return current
            }
        }
        return current
    }

    private enum SegmentClassification {
        case featuring([String])
        case benign
        case edition(Set<EditionCategory>, [String])
        case keepInTitle
    }

    private static func classifySegment(_ rawSegment: String) -> SegmentClassification {
        let trimmed = rawSegment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .benign }

        // 1. Check featuring prefix ("feat.", "ft.", "featuring")
        let lowerTrimmed = trimmed.lowercased()
        for prefix in ["feat.", "feat ", "ft.", "ft ", "featuring "] {
            if lowerTrimmed.hasPrefix(prefix) {
                let remainder = String(trimmed.dropFirst(prefix.count))
                let artists = splitArtistSegments(remainder)
                return .featuring(artists)
            }
        }

        let cleaned = foldAndClean(trimmed)
        let tokens = tokenize(cleaned)
        guard !tokens.isEmpty else { return .benign }

        // 2. Check explicit benign packaging tags first ("original mix", "2004 remaster", "official video", etc.)
        if isBenignNoise(cleaned: cleaned, tokens: tokens) {
            return .benign
        }

        // 3. Check meaningful edition qualifiers
        let categories = detectEditionCategories(cleaned: cleaned, tokens: tokens)
        if !categories.isEmpty {
            let canonicalTokens = canonicalizeEditionTokens(tokens)
            return .edition(categories, canonicalTokens)
        }

        return .keepInTitle
    }

    private static func isBenignNoise(cleaned: String, tokens: [String]) -> Bool {
        if benignExactPhrases.contains(cleaned) {
            return true
        }
        // Year-qualified remasters: "2004 remaster", "remastered 2011", "2012 digital remaster", etc.
        if tokens.contains("remaster") || tokens.contains("remastered") {
            let nonBenign = tokens.filter { token in
                token != "remaster"
                    && token != "remastered"
                    && token != "digital"
                    && token != "digitally"
                    && token != "version"
                    && token != "edition"
                    && token != "anniversary"
                    && !isYearToken(token)
            }
            if nonBenign.isEmpty {
                return true
            }
        }
        // "official ... video/audio/visualizer"
        if tokens.first == "official",
           let last = tokens.last,
           ["video", "audio", "visualizer", "visualiser", "hd", "4k"].contains(last) {
            return true
        }
        return false
    }

    private static func detectEditionCategories(cleaned: String, tokens: [String]) -> Set<EditionCategory> {
        var categories: Set<EditionCategory> = []
        let tokenSet = Set(tokens)

        // Live
        if isLiveSegment(tokens: tokens, tokenSet: tokenSet, cleaned: cleaned) {
            categories.insert(.live)
        }
        if tokenSet.contains("unplugged") {
            categories.insert(.unplugged)
        }

        // Remix / Club / Dub / VIP / Rework / Bootleg / Mashup / named "<X> Mix"
        if tokenSet.contains("remix")
            || tokenSet.contains("rmx")
            || tokenSet.contains("rework")
            || tokenSet.contains("refix")
            || tokenSet.contains("bootleg")
            || tokenSet.contains("mashup")
            || tokenSet.contains("megamix")
            || tokenSet.contains("dub")
            || tokenSet.contains("vip") {
            categories.insert(.remix)
        } else if tokens.last == "mix" && cleaned != "original mix" && cleaned != "album mix" {
            if tokenSet.contains("extended") {
                categories.insert(.extended)
            } else {
                categories.insert(.remix)
            }
        }

        if tokenSet.contains("acoustic") || tokenSet.contains("stripped")
            || (tokens.contains("piano") && tokens.contains("version")) {
            categories.insert(.acoustic)
        }
        if tokenSet.contains("instrumental") || cleaned == "backing track" {
            categories.insert(.instrumental)
        }
        if tokenSet.contains("acapella") || cleaned.contains("a cappella") {
            categories.insert(.acapella)
        }
        if tokenSet.contains("karaoke") {
            categories.insert(.karaoke)
        }
        if tokenSet.contains("demo") {
            categories.insert(.demo)
        }
        if tokenSet.contains("cover") || tokenSet.contains("tribute") {
            categories.insert(.cover)
        }
        if cleaned.contains("sped up") || cleaned.contains("speed up") || tokenSet.contains("nightcore") {
            categories.insert(.spedUp)
        }
        if tokenSet.contains("slowed") || tokenSet.contains("reverb")
            || tokenSet.contains("chopped") || tokenSet.contains("screwed") {
            categories.insert(.slowed)
        }
        if cleaned.contains("radio edit") {
            categories.insert(.radioEdit)
        } else if tokenSet.contains("extended") {
            categories.insert(.extended)
        } else if tokens.last == "edit" {
            categories.insert(.edit)
        }
        if tokenSet.contains("orchestral") || tokenSet.contains("symphonic") {
            categories.insert(.orchestral)
        }
        if tokenSet.contains("lofi") || cleaned.contains("lo fi") {
            categories.insert(.lofi)
        }
        if tokenSet.contains("alt") || tokenSet.contains("alternate") || tokenSet.contains("alternative") {
            categories.insert(.alternate)
        }
        if tokenSet.contains("clean") || tokenSet.contains("censored") {
            categories.insert(.clean)
        }

        return categories
    }

    private static func isLiveSegment(tokens: [String], tokenSet: Set<String>, cleaned: String) -> Bool {
        if cleaned.contains("in concert") || cleaned.contains("tiny desk")
            || cleaned.contains("bbc session") || tokenSet.contains("kexp")
            || tokenSet.contains("concert") {
            return true
        }
        if tokens == ["live"] || tokens.last == "live" {
            return true
        }
        if tokens.first == "live", tokens.count >= 2 {
            let second = tokens[1]
            let validLiveFollowers: Set<String> = [
                "at", "in", "from", "on", "version", "session", "sessions",
                "recording", "performance", "acoustic", "unplugged", "edition",
                "set", "concert", "broadcast", "stream", "remix", "mix", "bootleg"
            ]
            if validLiveFollowers.contains(second) || isYearToken(second) {
                return true
            }
        }
        if tokenSet.contains("live") && (tokenSet.contains("session") || tokenSet.contains("acoustic") || tokenSet.contains("version") || tokenSet.contains("unplugged")) {
            return true
        }
        return false
    }

    private static func findBareLiveVenueIndex(in tokens: [String]) -> Int? {
        guard tokens.count >= 4 else { return nil }
        for idx in 1..<(tokens.count - 2) {
            if tokens[idx] == "live" {
                let follower = tokens[idx + 1]
                if follower == "at" || follower == "from" || follower == "on" {
                    return idx
                }
            }
        }
        return nil
    }

    private static func canonicalizeEditionTokens(_ rawTokens: [String]) -> [String] {
        var result: [String] = []
        result.reserveCapacity(rawTokens.count)

        var i = 0
        while i < rawTokens.count {
            let token = rawTokens[i]
            if editionNoiseWords.contains(token) {
                i += 1
                continue
            }
            if token == "a", i + 1 < rawTokens.count, rawTokens[i + 1] == "cappella" {
                result.append("acapella")
                i += 2
                continue
            }
            if token == "lo", i + 1 < rawTokens.count, rawTokens[i + 1] == "fi" {
                result.append("lofi")
                i += 2
                continue
            }
            if token == "speed", i + 1 < rawTokens.count, rawTokens[i + 1] == "up" {
                result.append("sped")
                result.append("up")
                i += 2
                continue
            }
            if token == "rmx" {
                result.append("remix")
                i += 1
                continue
            }
            if token == "and",
               i > 0, i + 1 < rawTokens.count,
               rawTokens[i - 1] == "slowed", rawTokens[i + 1] == "reverb" {
                // Normalize "slowed + reverb" / "slowed and reverb" / "slowed reverb" identically.
                i += 1
                continue
            }
            result.append(token)
            i += 1
        }
        return result
    }

    private static func isYearToken(_ token: String) -> Bool {
        guard token.count == 4, let year = Int(token) else { return false }
        return (1900...2100).contains(year)
    }

    private static let featSeparatorRegex: NSRegularExpression = {
        try! NSRegularExpression(pattern: #"(?i)\b(?:featuring|feat\.?|ft\.?)\b"#)
    }()

    private static func splitArtistSegments(_ raw: String) -> [String] {
        // 1. Replace explicit feature / multi-artist separators with a canonical delimiter.
        let lower = raw.lowercased()
        let withFeatSplit: String
        if lower.contains("feat") || lower.contains("ft") {
            let range = NSRange(raw.startIndex..<raw.endIndex, in: raw)
            withFeatSplit = featSeparatorRegex.stringByReplacingMatches(in: raw, range: range, withTemplate: ";")
        } else {
            withFeatSplit = raw
        }
        let replaced = withFeatSplit.replacingOccurrences(of: "×", with: ";")

        // 2. Split on ";" first, then split each chunk on "," while preserving known comma-containing
        //    single-artist stage names (e.g. "Tyler, The Creator") without merging co-artists like
        //    "Calvin Harris, The Weeknd".
        var segments: [String] = []
        for chunk in replaced.split(separator: ";") {
            let commaParts = chunk
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            for part in commaParts {
                let lowerPart = part.lowercased()
                if !segments.isEmpty && lowerPart == "the creator" {
                    segments[segments.count - 1] += ", \(part)"
                } else {
                    segments.append(part)
                }
            }
        }
        return segments
    }

    private static func stripLeadingThe(_ normalized: String) -> String {
        guard normalized.hasPrefix("the ") else { return normalized }
        let rest = String(normalized.dropFirst(4))
        guard !rest.isEmpty, rest != "the" else { return normalized }
        return rest
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
