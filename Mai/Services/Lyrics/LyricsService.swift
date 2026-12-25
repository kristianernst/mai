import Foundation

protocol LyricsProviding: Sendable {
    func lyrics(for track: Track) async -> TrackLyrics
    func clearCache() async
}

extension LyricsProviding {
    func clearCache() async {}
}

/// Lyrics from LRCLIB, which needs no key. Keeps the last few in memory.
actor LyricsService: LyricsProviding {
    private let session: URLSession
    private var cache: [String: TrackLyrics] = [:]
    private var cacheOrder: [String] = []
    private let maxCacheEntries = 64
    private var generation: UInt64 = 0

    init(session: URLSession = .maiMedia) {
        self.session = session
    }

    func clearCache() async {
        generation &+= 1
        cache.removeAll()
        cacheOrder.removeAll()
    }

    func lyrics(for track: Track) async -> TrackLyrics {
        let key = "\(track.provider.rawValue):\(track.id)"
        if let cached = cache[key] {
            return cached
        }

        #if DEBUG
        if track.provider == .ambient {
            let preview = previewLyrics(for: track)
            store(preview, for: key)
            return preview
        }
        #endif

        let none = TrackLyrics(syncedLines: [], plainLines: [], isInstrumental: false)
        let version = generation
        let result = await fetchFromLRCLIB(track: track)
        guard version == generation, !Task.isCancelled else { return none }
        switch result {
        case .found(let fetched):
            store(fetched, for: key)
            return fetched
        case .notFound:
            store(none, for: key)
            return none
        case .transientError:
            // Not kept, so that returning to the song tries again.
            return none
        }
    }

    // MARK: - LRCLIB API

    private enum Outcome<Found> {
        case found(Found)
        case notFound
        case transientError
    }

    private func fetchFromLRCLIB(track: Track) async -> Outcome<TrackLyrics> {
        let primaryArtist = track.artist.split(separator: ",").first.map(String.init) ?? track.artist
        let cleanArtist = primaryArtist.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedTitle = Self.normalizeTitle(track.title)

        let candidateTitles: [String] = normalizedTitle.caseInsensitiveCompare(track.title) == .orderedSame
            ? [track.title]
            : [track.title, normalizedTitle]

        var sawTransientError = false

        // 1. Exact / normalized `/api/get` lookup
        for title in candidateTitles {
            var getComps = URLComponents(string: "https://lrclib.net/api/get")!
            var items = [
                URLQueryItem(name: "track_name", value: title),
                URLQueryItem(name: "artist_name", value: cleanArtist)
            ]
            if let album = track.album, !album.isEmpty {
                items.append(URLQueryItem(name: "album_name", value: album))
            }
            if let dur = track.durationSeconds, dur > 5 {
                items.append(URLQueryItem(name: "duration", value: String(Int(dur.rounded()))))
            }
            getComps.queryItems = items

            if let url = getComps.url {
                switch await fetchJSON(LRCLIBRecord.self, url: url) {
                case .found(let record):
                    return .found(record.toTrackLyrics())
                case .notFound:
                    break
                case .transientError:
                    sawTransientError = true
                }
            }
        }

        // 2. Fallback `/api/search` using normalized title
        var searchComps = URLComponents(string: "https://lrclib.net/api/search")!
        searchComps.queryItems = [
            URLQueryItem(name: "track_name", value: normalizedTitle),
            URLQueryItem(name: "artist_name", value: cleanArtist)
        ]
        if let url = searchComps.url {
            switch await fetchJSON([LRCLIBRecord].self, url: url) {
            case .found(let list):
                if let best = list.first(where: { $0.syncedLyrics != nil }) ?? list.first {
                    return .found(best.toTrackLyrics())
                }
            case .notFound:
                break
            case .transientError:
                sawTransientError = true
            }
        }

        return sawTransientError ? .transientError : .notFound
    }

    private func fetchJSON<T: Decodable>(_ type: T.Type, url: URL) async -> Outcome<T> {
        var req = URLRequest(url: url)
        req.setValue("Mai/0.3", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 6
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else { return .transientError }
            if http.statusCode == 404 { return .notFound }
            guard (200..<300).contains(http.statusCode) else { return .transientError }
            return (try? JSONDecoder().decode(T.self, from: data)).map(Outcome.found) ?? .notFound
        } catch {
            return .transientError
        }
    }

    private func store(_ lyrics: TrackLyrics, for trackID: String) {
        if cache[trackID] == nil {
            cacheOrder.append(trackID)
            if cacheOrder.count > maxCacheEntries {
                let oldest = cacheOrder.removeFirst()
                cache.removeValue(forKey: oldest)
            }
        }
        cache[trackID] = lyrics
    }

    // MARK: - Title Normalization & LRC Parser

    /// LRCLIB often knows a song only without `(feat. …)`, `[Official Audio]` or `- Remastered`.
    static func normalizeTitle(_ title: String) -> String {
        var cleaned = title
        let patterns = [
            #"\s*\((?:feat\.?|ft\.?|with|remaster(?:ed)?|radio edit|album version|explicit|official[^)]*|live[^)]*|deluxe[^)]*).*?\)"#,
            #"\s*\[(?:feat\.?|ft\.?|remaster(?:ed)?|official[^\]]*|audio|video|lyrics?)\]"#,
            #"\s*[-–—]\s*(?:remaster(?:ed)?(?:\s+\d{4})?|radio edit|single version|album version|live).*$"#
        ]
        for pattern in patterns {
            cleaned = cleaned.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? title : trimmed
    }

    static func parseLRC(_ raw: String) -> [LyricLine] {
        var parsed: [(Double, String)] = []
        for line in raw.split(whereSeparator: \.isNewline) {
            let stamps = line.matches(of: /\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]/.matchingSemantics(.unicodeScalar))
            guard let last = stamps.last else { continue }
            let text = line[last.range.upperBound...].trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            for stamp in stamps {
                let minutes = Double(stamp.1) ?? 0, seconds = Double(stamp.2) ?? 0
                parsed.append((minutes * 60 + seconds + (Double("0.\(stamp.3 ?? "0")") ?? 0), text))
            }
        }

        parsed.sort { $0.0 < $1.0 }
        return parsed.enumerated().map { LyricLine(id: $0, timeSeconds: $1.0, text: $1.1) }
    }

    #if DEBUG
    private func previewLyrics(for track: Track) -> TrackLyrics {
        let scripts: [String: [(Double, String)]] = [
            "amb-1": [
                (0, "Morning light drifts across the glass"),
                (6, "Soft fifths hanging in open air"),
                (12, "No rush to name the hour"),
                (18, "Just warmth, breath, and clear horizon"),
                (26, "Let the room widen around the chords"),
                (34, "Every harmonic settles into stillness")
            ],
            "amb-2": [
                (0, "City glow fading past midnight"),
                (6, "Rain traces slow lines down the window"),
                (12, "Deep indigo resonance in low light"),
                (18, "Every note lingers a breath longer"),
                (26, "Velvet stillness for the late hours"),
                (34, "Let the day dissolve behind the glass"),
                (44, "Nothing urgent left tonight")
            ],
            "amb-3": [
                (0, "Warm tape hiss before the needle drops"),
                (6, "Golden hour spilling across wooden floors"),
                (12, "Analog chords gently out of tune"),
                (18, "Memories pressed into translucent vinyl"),
                (26, "Amber overtones drifting slow"),
                (34, "Spinning softly into dusk")
            ],
            "amb-4": [
                (0, "Clear desk, steady breath, quiet pulse"),
                (6, "Minimal intervals built for deep flow"),
                (12, "No clutter competing for your focus"),
                (18, "Just gentle momentum beneath the work"),
                (26, "Pure clarity in every overtone")
            ],
            "amb-5": [
                (0, "Bright shimmer rising across the skyline"),
                (6, "Crisp pulse pulling the tempo forward"),
                (12, "Warm coral air and electric momentum"),
                (18, "Catch the lift in the upper harmonics"),
                (26, "Riding the wave right into the next track")
            ]
        ]

        let raw = scripts[track.id] ?? scripts["amb-1"]!
        let lines = raw.enumerated().map { LyricLine(id: $0, timeSeconds: $1.0, text: $1.1) }
        return TrackLyrics(syncedLines: lines, plainLines: lines.map(\.text), isInstrumental: false)
    }
    #endif
}

private struct LRCLIBRecord: Decodable {
    let instrumental: Bool?
    let plainLyrics: String?
    let syncedLyrics: String?

    func toTrackLyrics() -> TrackLyrics {
        let synced = syncedLyrics.map(LyricsService.parseLRC) ?? []
        let plain = (plainLyrics ?? "")
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return TrackLyrics(
            syncedLines: synced,
            plainLines: plain,
            isInstrumental: instrumental ?? false
        )
    }
}
