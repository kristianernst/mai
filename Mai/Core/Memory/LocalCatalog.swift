import Foundation

/// The songs Juju has met lately. It suggests them while somebody types, finds one by title and artist
/// without a search, and knows the cover and length of songs that were written down without them.
///
/// Only names, numbers and public pictures are kept, never an address that plays something or holds a secret.
actor LocalCatalog {
    private static let schemaVersion = 1

    private let file: URL?
    private let capacity: Int
    private let ttl: TimeInterval
    private let flushDelay: Duration
    private let now: @Sendable () -> Date

    private var entries: [EntryKey: CatalogEntry] = [:]
    private var loaded = false
    /// There is something to write for as long as this is set.
    private var pendingFlush: Task<Void, Never>?

    /// Without a file it stays in memory. Songs nobody met again for `ttl` go, and beyond `capacity` the ones used least lately.
    init(fileURL: URL? = nil, capacity: Int = 1500, ttl: TimeInterval = 7 * 24 * 60 * 60,
         flushDelay: Duration = .milliseconds(750), now: @escaping @Sendable () -> Date = { Date() }) {
        file = fileURL
        self.capacity = capacity
        self.ttl = ttl
        self.flushDelay = flushDelay
        self.now = now
    }

    /// Reads the file on this actor, never in the app's main-actor initializer.
    func prepare() {
        guard !loaded else { return }
        loaded = true
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let file, let data = try? Data(contentsOf: file),
              let saved = try? decoder.decode(SavedIndex.self, from: data), saved.schemaVersion == Self.schemaVersion else { return }
        for entry in saved.entries {
            guard let track = Self.clean(entry.track) else { continue }
            entries[EntryKey(track)] = CatalogEntry(track, ingestedAt: entry.ingestedAt, lastAccessedAt: entry.lastAccessedAt)
        }
        trim()
    }

    /// Number of entries that haven't expired.
    var liveEntryCount: Int {
        prepare()
        return entries.values.count { !isExpired($0) }
    }

    func ingest(_ tracks: [Track]) {
        guard !Task.isCancelled else { return }
        let songs = tracks.compactMap(Self.clean)
        guard !songs.isEmpty else { return }
        prepare()
        let date = now()
        for song in songs { entries[EntryKey(song)] = CatalogEntry(song, ingestedAt: date, lastAccessedAt: date) }
        trim()
        scheduleFlush()
    }

    /// The song with this title by this artist, and in this edition: a live version only when it's asked for.
    /// Accents, punctuation, guests and “Official Video” don't matter.
    func exactMatch(title: String, artist: String, provider: MusicProviderKind) -> Track? {
        prepare()
        let title = ParsedTitle(title)
        let artist = ParsedArtist(artist, guests: title.guests)
        guard !title.base.isEmpty, !artist.full.isEmpty else { return nil }

        typealias Rank = (artist: Int, sameBase: Int, isClean: Int, details: Int, ingestedAt: Date)
        let matches = entries.values.compactMap { entry -> (entry: CatalogEntry, rank: Rank)? in
            guard entry.track.provider == provider, !isExpired(entry), title.matches(entry.title),
                  let rank = artist.rank(of: entry.artist) else { return nil }
            let track = entry.track
            let details = [track.album != nil, track.durationSeconds != nil, track.artworkURL != nil, track.releaseYear != nil]
            return (entry, (rank, title.base == entry.title.base ? 1 : 0, entry.title.hasNoise ? 0 : 1, details.count { $0 }, entry.ingestedAt))
        }
        let best = matches.max { $0.rank == $1.rank ? $0.entry.track.id > $1.entry.track.id : $0.rank < $1.rank }
        guard let track = best?.entry.track else { return nil }
        entries[EntryKey(track)]?.lastAccessedAt = now()
        return track
    }

    /// Revalidate a tapped result by identity even if a background refill changed its rank.
    func recording(id: String, provider: MusicProviderKind) -> Track? {
        prepare()
        guard let entry = entries[EntryKey(provider: provider, id: id)], !isExpired(entry) else { return nil }
        return entry.track
    }

    /// Songs with these words, or words that start like them, in their title, artist or album. The best come first.
    func search(_ query: String, provider: MusicProviderKind, limit: Int,
                recentIDs: [String] = [], requireAllTerms: Bool = false) -> [Track] {
        prepare()
        let text = CatalogText.fold(query)
        var seen = Set<String>()
        let words = CatalogText.words(text).filter { seen.insert($0).inserted }
        guard !words.isEmpty else { return [] }
        let editions = ParsedTitle(query).editions
        let needed = requireAllTerms ? words.count : (words.count + 1) / 2
        let date = now()

        func points(_ word: String, in field: Set<String>, whole: Double, start: Double) -> Double {
            if field.contains(word) { return whole }
            return word.count >= 2 && field.contains { $0.hasPrefix(word) } ? start : 0
        }

        var hits: [(entry: CatalogEntry, score: Double, hasAllWords: Bool)] = []
        for entry in entries.values where entry.track.provider == provider && !isExpired(entry) {
            var score = 0.0, matched = 0
            for word in words {
                let found = points(word, in: entry.titleWords, whole: 32, start: 18)
                    + points(word, in: entry.artist.words, whole: 26, start: 14)
                    + points(word, in: entry.albumWords, whole: 9, start: 4.5)
                if found > 0 { matched += 1 }
                score += found
            }
            guard matched >= needed else { continue }

            let title = entry.title, artist = entry.artist
            let hasAllWords = matched == words.count
            score += Double(matched) / Double(words.count) * 42
            if hasAllWords {
                score += 28
                // Favor the listener's recording over similarly named covers.
                if let position = recentIDs.firstIndex(of: entry.track.id) {
                    score += 44 / (1 + Double(position) / 8)
                }
            }

            if title.full == text || title.base == text {
                score += 110
            } else if artist.full == text || artist.primary == text {
                score += 85
            } else if title.full.hasPrefix(text) {
                score += 45
            } else if artist.full.hasPrefix(text) {
                score += 32
            } else if title.full.contains(text) {
                score += 24
            } else if artist.full.contains(text) {
                score += 18
            }

            if editions.isEmpty {
                score += title.editions.isEmpty ? 14 : -16
            } else if title.editions == editions {
                score += 30
            } else {
                score += title.editions.isDisjoint(with: editions) ? -32 : 12
            }
            if !title.hasNoise { score += 4 }
            if entry.track.artworkURL != nil { score += 1 }
            score += 2 / (1 + max(0, date.timeIntervalSince(entry.ingestedAt)) / 86_400)
            hits.append((entry, score, hasAllWords))
        }

        hits.sort { a, b in
            if a.hasAllWords != b.hasAllWords { return a.hasAllWords }
            if a.score != b.score { return a.score > b.score }
            if a.entry.ingestedAt != b.entry.ingestedAt { return a.entry.ingestedAt > b.entry.ingestedAt }
            return a.entry.track.id < b.entry.track.id
        }
        return hits.prefix(limit).map(\.entry.track)
    }

    /// Everything from one service goes, from the file as well.
    func forget(_ provider: MusicProviderKind) {
        prepare()
        entries = entries.filter { $0.key.provider != provider }
        scheduleFlush()
        flush()
    }

    func reset() throws {
        loaded = true
        pendingFlush?.cancel()
        pendingFlush = nil
        entries.removeAll()

        // Only remove the index file. A directory at this path must survive a reset.
        try file?.withUnsafeFileSystemRepresentation { path in
            guard let path else { throw CocoaError(.fileWriteInvalidFileName) }
            if unlink(path) != 0 {
                let error = errno
                if error != ENOENT { throw POSIXError(POSIXErrorCode(rawValue: error) ?? .EIO) }
            }
        }
    }

    // MARK: - The File

    /// Many songs come in at once, so they're written together a moment later.
    private func scheduleFlush() {
        guard file != nil, pendingFlush == nil else { return }
        pendingFlush = Task { [weak self, flushDelay] in
            try? await Task.sleep(for: flushDelay)
            guard !Task.isCancelled else { return }
            await self?.flush()
        }
    }

    /// Writes what is waiting, and what has expired out of the file.
    func flush() {
        let hasChanges = pendingFlush != nil
        pendingFlush?.cancel()
        pendingFlush = nil
        let count = entries.count
        trim()
        guard let file, hasChanges || entries.count < count else { return }

        let latest = entries.values.sorted {
            if $0.lastAccessedAt != $1.lastAccessedAt { return $0.lastAccessedAt > $1.lastAccessedAt }
            return EntryKey($0.track) < EntryKey($1.track)
        }
        let index = SavedIndex(schemaVersion: Self.schemaVersion, savedAt: now(), entries: latest.map {
            SavedEntry(track: $0.track, ingestedAt: $0.ingestedAt, lastAccessedAt: $0.lastAccessedAt)
        })
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        // When the disk is full, the songs are still in memory.
        guard let data = try? encoder.encode(index) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    // MARK: - What Stays

    private func isExpired(_ entry: CatalogEntry) -> Bool { now().timeIntervalSince(entry.ingestedAt) >= ttl }

    private func trim() {
        entries = entries.filter { !isExpired($0.value) }
        guard entries.count > capacity else { return }
        let oldest = entries.sorted { a, b in
            if a.value.lastAccessedAt != b.value.lastAccessedAt { return a.value.lastAccessedAt < b.value.lastAccessedAt }
            if a.value.ingestedAt != b.value.ingestedAt { return a.value.ingestedAt < b.value.ingestedAt }
            return a.key < b.key
        }
        for (key, _) in oldest.prefix(entries.count - capacity) { entries[key] = nil }
    }

    /// Nil for a song without a name, or with an address that isn't safe to keep.
    private static func clean(_ track: Track) -> Track? {
        func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let id = trimmed(track.id), uri = trimmed(track.uri), title = trimmed(track.title), artist = trimmed(track.artist)
        guard !id.isEmpty, !title.isEmpty, !artist.isEmpty, SafeAddress.isSafe(uri: uri) else { return nil }
        let album = trimmed(track.album ?? "")
        return Track(id: id, uri: uri, title: title, artist: artist, album: album.isEmpty ? nil : album,
                     durationSeconds: track.durationSeconds.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }, provider: track.provider,
                     artworkURL: track.artworkURL.flatMap { SafeAddress.isPublic($0) ? $0 : nil }, releaseYear: track.releaseYear)
    }
}

// MARK: - Entries

/// Two services can use the same ID for different songs.
private struct EntryKey: Hashable, Comparable {
    let provider: MusicProviderKind
    let id: String

    init(provider: MusicProviderKind, id: String) { (self.provider, self.id) = (provider, id) }
    init(_ track: Track) { self.init(provider: track.provider, id: track.id) }

    static func < (a: Self, b: Self) -> Bool { (a.provider.rawValue, a.id) < (b.provider.rawValue, b.id) }
}

private struct CatalogEntry {
    let track: Track
    let ingestedAt: Date
    var lastAccessedAt: Date
    let title: ParsedTitle
    let artist: ParsedArtist
    let titleWords: Set<String>
    let albumWords: Set<String>

    init(_ track: Track, ingestedAt: Date, lastAccessedAt: Date) {
        self.track = track
        self.ingestedAt = ingestedAt
        self.lastAccessedAt = lastAccessedAt
        title = ParsedTitle(track.title)
        artist = ParsedArtist(track.artist, guests: title.guests)
        titleWords = Set(CatalogText.words(title.full))
        albumWords = Set(CatalogText.words(CatalogText.fold(track.album ?? "")))
    }
}

private struct SavedIndex: Codable {
    let schemaVersion: Int
    let savedAt: Date
    let entries: [SavedEntry]
}

/// The dates stand next to the fields of the track, all on one level.
private struct SavedEntry: Codable {
    let track: Track
    let ingestedAt: Date
    let lastAccessedAt: Date

    private enum CodingKeys: CodingKey { case ingestedAt, lastAccessedAt }

    init(track: Track, ingestedAt: Date, lastAccessedAt: Date) {
        (self.track, self.ingestedAt, self.lastAccessedAt) = (track, ingestedAt, lastAccessedAt)
    }

    init(from decoder: any Decoder) throws {
        track = try Track(from: decoder)
        let dates = try decoder.container(keyedBy: CodingKeys.self)
        ingestedAt = try dates.decode(Date.self, forKey: .ingestedAt)
        lastAccessedAt = try dates.decode(Date.self, forKey: .lastAccessedAt)
    }

    func encode(to encoder: any Encoder) throws {
        try track.encode(to: encoder)
        var dates = encoder.container(keyedBy: CodingKeys.self)
        try dates.encode(ingestedAt, forKey: .ingestedAt)
        try dates.encode(lastAccessedAt, forKey: .lastAccessedAt)
    }
}

// MARK: - Addresses

/// What may be written down: public pictures and opaque song IDs. No signed streams, tokens or private servers.
private enum SafeAddress {
    private static let secretNames: Set<String> = [
        "token", "access_token", "refresh_token", "id_token", "auth", "authorization",
        "api_key", "apikey", "key", "secret", "client_secret", "private_key",
        "password", "passwd", "pwd", "session", "session_id", "sid", "cookie",
        "jwt", "bearer", "credential", "credentials", "oauth", "mai_token",
        // Signed media
        "sig", "signature", "lsig", "sp", "sparams", "expire", "expires", "exp",
        "policy", "key-pair-id", "hmac", "hdnts", "se", "sv", "sr", "st",
        "skoid", "sktid", "skt", "ske", "sks", "skv"
    ]
    private static let secretPrefixes = ["x-amz-", "x-goog-", "x-mai-"]
    private static let mediaPaths = ["/videoplayback", "/stream/", "/prefetch/"]
    private static let mediaExtensions: Set<String> = [
        "m3u8", "mpd", "mp4", "m4a", "m4v", "mp3", "webm", "opus", "aac", "flac", "wav", "ogg", "ts"
    ]
    private static let secretMarkers = [
        "token=", "sig=", "signature=", "expire=", "expires=",
        "auth=", "secret=", "password=", "api_key=", "apikey=", "x-amz-", "x-goog-",
        "x-mai-token", "bearer ", "googlevideo.com", "/videoplayback", "/stream/"
    ]

    /// “spotify:track:…” has nothing to hide. An address has to be a public one.
    static func isSafe(uri: String) -> Bool {
        let refused = CharacterSet.controlCharacters.union(.whitespacesAndNewlines)
        guard !uri.isEmpty, uri.count <= 512, uri.rangeOfCharacter(from: refused) == nil else { return false }
        let lower = uri.lowercased()
        if lower.contains("://") || ["data:", "file:", "javascript:", "blob:"].contains(where: lower.hasPrefix) {
            return URL(string: uri).map(isPublic) ?? false
        }
        return !lower.contains("?") && !secretMarkers.contains(where: lower.contains)
    }

    static func isPublic(_ url: URL) -> Bool {
        guard url.absoluteString.count <= 2048, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https", parts.user == nil, parts.password == nil,
              let host = parts.host?.lowercased(), !isPrivate(host: host),
              host != "googlevideo.com", !host.hasSuffix(".googlevideo.com") else { return false }
        let path = parts.path.lowercased()
        guard !mediaPaths.contains(where: path.contains), !mediaExtensions.contains(url.pathExtension.lowercased()) else { return false }
        for item in parts.queryItems ?? [] {
            let name = item.name.lowercased()
            if secretNames.contains(name) || secretPrefixes.contains(where: name.hasPrefix) || looksSecret(item.value ?? "") { return false }
        }
        let fragment = parts.fragment?.lowercased() ?? ""
        return !fragment.contains("=") && !secretMarkers.contains(where: fragment.contains)
    }

    private static func looksSecret(_ value: String) -> Bool {
        // A JSON web token is header.payload.signature.
        value.lowercased().hasPrefix("bearer ")
            || value.hasPrefix("eyJ") && value.split(separator: ".").count == 3 && value.count >= 30
    }

    private static func isPrivate(host raw: String) -> Bool {
        var host = raw
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        while host.hasSuffix(".") { host.removeLast() }

        if host.contains(":") {
            // Private, link-local and mapped IPv4 addresses.
            return host == "::" || host == "::1" || ["fe8", "fe9", "fea", "feb", "fc", "fd"].contains(where: host.hasPrefix)
                || host.range(of: "::ffff:").map { isPrivateIPv4(String(host[$0.upperBound...])) } ?? false
        }
        // A name without a dot, like “localhost”, is in the same network.
        return !host.contains(".") || [".localhost", ".local", ".internal", ".home.arpa"].contains(where: host.hasSuffix)
            || isPrivateIPv4(host)
    }

    private static func isPrivateIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false), bytes = parts.compactMap { UInt8($0) }
        guard parts.count == 4, bytes.count == 4 else { return false }
        return switch (bytes[0], bytes[1]) {
        case (0, _), (10, _), (127, _), (169, 254), (172, 16...31), (192, 168), (100, 64...127): true
        default: false
        }
    }
}

// MARK: - Titles, Editions and Artists

private enum Edition {
    case acoustic, acapella, alternate, clean, cover, demo, edit, extended, instrumental, karaoke, live, lofi
    case orchestral, radioEdit, remix, slowed, spedUp, unplugged
}

/// “Hotel California (Live at Wembley) [HD]” is “hotel california”, in the edition “live at wembley”.
private struct ParsedTitle {
    private(set) var base = ""
    /// With the words of the edition.
    private(set) var full = ""
    private(set) var editions: Set<Edition> = []
    private var editionWords: [String] = []
    private(set) var guests: [String] = []
    /// “Official Video” and the like, which say nothing about the song.
    private(set) var hasNoise = false

    init(_ title: String) {
        base = CatalogText.fold(takeDashes(from: takeBrackets(from: title)))
        if editions.isEmpty { takeBareEdition() }
        // A song can be called “(Live)”.
        if base.isEmpty {
            base = CatalogText.fold(title)
            editions = []
            editionWords = []
        }
        full = ([base] + editionWords).joined(separator: " ")
    }

    func matches(_ other: ParsedTitle) -> Bool {
        editions == other.editions
            && (base == other.base && Set(editionWords) == Set(other.editionWords) || full == other.full)
    }

    private mutating func takeBrackets(from title: String) -> String {
        let chars = Array(title)
        var rest = "", i = 0
        while i < chars.count {
            let open = chars[i]
            if open == "(" || open == "[" {
                let close: Character = open == "(" ? ")" : "]"
                var depth = 1, end = i + 1
                while end < chars.count, depth > 0 {
                    if chars[end] == open { depth += 1 } else if chars[end] == close { depth -= 1 }
                    end += 1
                }
                if depth == 0 {
                    let inner = String(chars[(i + 1)..<(end - 1)])
                    rest += take(inner) ? " " : " \(inner) "
                    i = end
                    continue
                }
            }
            rest.append(open)
            i += 1
        }
        return rest
    }

    private mutating func takeDashes(from title: String) -> String {
        var rest = title.trimmingCharacters(in: .whitespacesAndNewlines)
        while let dash = [" - ", " – ", " — "].compactMap({ rest.range(of: $0, options: .backwards) }).max(by: { $0.lowerBound < $1.lowerBound }) {
            let name = rest[..<dash.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            let suffix = rest[dash.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !suffix.isEmpty, take(suffix) else { break }
            rest = name
        }
        return rest
    }

    /// False when these words belong to the title.
    private mutating func take(_ segment: String) -> Bool {
        let segment = segment.trimmingCharacters(in: .whitespacesAndNewlines), lower = segment.lowercased()
        if let lead = ["feat.", "feat ", "ft.", "ft ", "featuring "].first(where: lower.hasPrefix) {
            guests += ParsedArtist.names(in: String(segment.dropFirst(lead.count)))
            return true
        }
        let text = CatalogText.fold(segment), words = CatalogText.words(text)
        if words.isEmpty || Self.isNoise(text, words) {
            hasNoise = true
            return true
        }
        let kinds = Self.editions(in: text, words)
        editions.formUnion(kinds)
        if !kinds.isEmpty { editionWords += Self.spelled(words) }
        return !kinds.isEmpty
    }

    /// “Hotel California live”, without brackets or a dash.
    private mutating func takeBareEdition() {
        let words = CatalogText.words(base)
        if let live = words.indices.first(where: { $0 > 0 && $0 + 2 < words.count && words[$0] == "live" && ["at", "from", "on"].contains(words[$0 + 1]) }) {
            base = words[..<live].joined(separator: " ")
            editions = [.live]
            editionWords += Self.spelled(Array(words[live...]))
        } else if let phrase = Self.barePhrases.first(where: { base.hasSuffix(" " + $0) }) {
            base = String(base.dropLast(phrase.count + 1))
            let words = CatalogText.words(phrase)
            editions = Self.editions(in: phrase, words)
            editionWords += phrase == "slowed down" ? ["slowed"] : Self.spelled(words)
        }
    }

    // MARK: Words

    /// Longer ones first.
    private static let barePhrases = [
        "slowed and reverb", "slowed reverb", "slowed down", "sped up", "speed up", "radio edit", "extended mix", "extended version",
        "club mix", "dub mix", "vip mix", "dance mix", "house mix", "radio mix", "a cappella", "mtv unplugged", "live version", "live session",
        "acoustic version", "instrumental version", "demo version", "karaoke version", "piano version", "lo fi",
        "live", "unplugged", "remix", "rmx", "acoustic", "instrumental", "acapella", "karaoke", "demo", "nightcore", "slowed", "lofi",
        "rework", "refix", "bootleg", "mashup"
    ]

    private static let noise: Set<String> = [
        "music video", "lyric video", "lyrics video", "lyrics", "lyric", "visualizer", "visualiser", "audio", "video", "hd", "hq", "4k",
        "explicit", "album version", "original mix", "original version", "standard version", "single version", "bonus track",
        "deluxe", "deluxe edition", "mono", "stereo"
    ]

    private static func isNoise(_ text: String, _ words: [String]) -> Bool {
        // “2004 Remaster”, “Digitally Remastered”
        let isRemaster = words.contains { $0.hasPrefix("remaster") } && words.allSatisfy {
            ["remaster", "remastered", "digital", "digitally", "version", "edition", "anniversary"].contains($0) || isYear($0)
        }
        // “Official Lyric Video”
        let isOfficial = words[0] == "official" && ["video", "audio", "visualizer", "visualiser", "hd", "4k"].contains(words[words.count - 1])
        return noise.contains(text) || isRemaster || isOfficial
    }

    private static let editionNames: [String: Edition] = [
        "unplugged": .unplugged, "remix": .remix, "rmx": .remix, "rework": .remix, "refix": .remix, "bootleg": .remix, "mashup": .remix,
        "megamix": .remix, "dub": .remix, "vip": .remix, "acoustic": .acoustic, "stripped": .acoustic, "instrumental": .instrumental,
        "acapella": .acapella, "karaoke": .karaoke, "demo": .demo, "cover": .cover, "tribute": .cover, "nightcore": .spedUp,
        "slowed": .slowed, "reverb": .slowed, "chopped": .slowed, "screwed": .slowed, "orchestral": .orchestral, "symphonic": .orchestral,
        "lofi": .lofi, "alt": .alternate, "alternate": .alternate, "alternative": .alternate, "clean": .clean, "censored": .clean
    ]

    private static func editions(in text: String, _ words: [String]) -> Set<Edition> {
        var found = Set(words.compactMap { editionNames[$0] })
        for (phrase, edition) in [("a cappella", Edition.acapella), ("sped up", .spedUp), ("speed up", .spedUp), ("lo fi", .lofi)] where text.contains(phrase) {
            found.insert(edition)
        }
        if isLive(text, words) { found.insert(.live) }
        // “Chromatics Mix”
        if words.last == "mix", !found.contains(.remix), text != "album mix" { found.insert(words.contains("extended") ? .extended : .remix) }
        if words.contains("piano"), words.contains("version") { found.insert(.acoustic) }
        if text == "backing track" { found.insert(.instrumental) }
        if text.contains("radio edit") {
            found.insert(.radioEdit)
        } else if words.contains("extended") {
            found.insert(.extended)
        } else if words.last == "edit" {
            found.insert(.edit)
        }
        return found
    }

    private static func isLive(_ text: String, _ words: [String]) -> Bool {
        if words.last == "live" || words.contains("kexp") || words.contains("concert") { return true }
        if ["in concert", "tiny desk", "bbc session"].contains(where: text.contains) { return true }
        guard words.contains("live") else { return false }
        let followers: Set<String> = [
            "at", "in", "from", "on", "version", "session", "sessions", "recording", "performance", "acoustic", "unplugged", "edition",
            "set", "concert", "broadcast", "stream", "remix", "mix", "bootleg"
        ]
        return words[0] == "live" && (followers.contains(words[1]) || isYear(words[1]))
            || !Set(words).isDisjoint(with: ["session", "acoustic", "version", "unplugged"])
    }

    /// The words of an edition, spelled the same way however somebody writes them.
    private static func spelled(_ words: [String]) -> [String] {
        let noise: Set<String> = ["version", "official", "audio", "video", "hd", "hq", "4k", "remaster", "remastered", "explicit"]
        return words.indices.compactMap { i in
            switch (i > 0 ? words[i - 1] : "", words[i], i + 1 < words.count ? words[i + 1] : "") {
            case ("slowed", "and", "reverb"), (_, "a", "cappella"), (_, "lo", "fi"): nil
            case ("a", "cappella", _): "acapella"
            case ("lo", "fi", _): "lofi"
            case (_, "speed", "up"): "sped"
            case (_, "rmx", _): "remix"
            case (_, let word, _): noise.contains(word) ? nil : word
            }
        }
    }

    private static func isYear(_ word: String) -> Bool {
        word.count == 4 && Int(word).map((1900...2100).contains) ?? false
    }
}

private struct ParsedArtist {
    let full: String
    let primary: String
    let words: Set<String>
    private let all: Set<String>

    init(_ artist: String, guests: [String]) {
        full = CatalogText.fold(artist)
        let names = (Self.names(in: artist) + guests).map(CatalogText.fold).filter { !$0.isEmpty }
        primary = names.first ?? full
        all = names.isEmpty ? [full] : Set(names)
        words = Set(([full] + names).flatMap(CatalogText.words))
    }

    /// How well the artist of a song fits this one, 4 at best. Nil when it's somebody else, or when somebody they named is missing.
    func rank(of other: ParsedArtist) -> Int? {
        func bare(_ name: String) -> String { name.hasPrefix("the ") && name != "the the" ? String(name.dropFirst(4)) : name }
        if full == other.full { return 4 }
        if bare(full) == bare(other.full) { return 3 }
        if primary == other.primary, all.isSubset(of: other.all) { return 2 }
        if bare(primary) == bare(other.primary), Set(all.map(bare)).isSubset(of: other.all.map(bare)) { return 1 }
        return nil
    }

    private static let featuring = try! NSRegularExpression(pattern: #"(?i)\b(?:featuring|feat\.?|ft\.?)\b|×"#)

    static func names(in credit: String) -> [String] {
        let whole = NSRange(credit.startIndex..., in: credit)
        var names: [String] = []
        for part in featuring.stringByReplacingMatches(in: credit, range: whole, withTemplate: ";").split(whereSeparator: { ";,".contains($0) }) {
            let name = part.trimmingCharacters(in: .whitespacesAndNewlines)
            // “Tyler, The Creator” is one name. “Calvin Harris, The Weeknd” are two.
            if name.lowercased() == "the creator", let last = names.popLast() {
                names.append("\(last), \(name)")
            } else if !name.isEmpty {
                names.append(name)
            }
        }
        return names
    }
}

private enum CatalogText {
    private static let locale = Locale(identifier: "en_US_POSIX")
    /// What folding leaves alone. Apostrophes go, so that “dont” finds “don’t”.
    private static let letters: [Character: String] = [
        "ø": "o", "æ": "ae", "œ": "oe", "ß": "ss", "ł": "l", "đ": "d", "ð": "d", "þ": "th",
        "'": "", "’": "", "‘": "", "ʼ": "", "`": "", "´": ""
    ]

    static func words(_ folded: String) -> [String] { folded.split(separator: " ").map(String.init) }

    /// Lower case letters and numbers with single spaces, without accents. “R.E.M.” is “rem”, and “&” is “and”.
    static func fold(_ raw: String) -> String {
        let folded = raw.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
        let chars = Array(folded.map { letters[$0] ?? String($0) }.joined())
        var result = "", hasGap = false
        func add(_ text: String) {
            if hasGap, !result.isEmpty { result += " " }
            result += text
            hasGap = false
        }
        for (i, char) in chars.enumerated() {
            let last = i > 0 ? chars[i - 1] : " ", next = i + 1 < chars.count ? chars[i + 1] : " "
            if char.isLetter || char.isNumber {
                add(String(char))
            } else if char == "&" || char == "+" && last.isWhitespace && next.isWhitespace {
                hasGap = true
                add("and")
                hasGap = true
            } else if char == ".", last.isLetter, i == 1 || !chars[i - 2].isLetter && !chars[i - 2].isNumber,
                      next.isLetter, i + 2 == chars.count || chars[i + 2] == "." || !chars[i + 2].isLetter {
                // Between the letters of “R.E.M.”
                continue
            } else {
                hasGap = true
            }
        }
        return result
    }
}
