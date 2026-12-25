import Foundation
import Synchronization

/// Preserve provenance without changing the existing SongFacts persistence format.
struct SongEstimate: Sendable {
    enum Source: Hashable, Sendable {
        case recording, release, artist, credit, language, title, publicLists(Int), lyricsIndex
        case editorial, acoustic
    }
    let judgement: Judgement
    let sources: Set<Source>
}

final class CatalogueEar: SongEar {
    static let shared = CatalogueEar()

    /// The bridge sees a canonical style only. The intersection with search hits stays here.
    typealias Search = @Sendable (String) async -> [String: Int]
    private let table: SongRows
    private let library: SongLibrary
    private let search: Search?
    private let lyrics: LyricMetadata?

    private struct Key: Hashable {
        let id: String
        let style: Int
    }
    private struct Cache {
        // Fit and vocals usually ask about the same track back to back. Never memoize a verdict.
        var last: (artist: String, title: String, evidence: Evidence)?
        var votes = [Key: Int]()
        var words = [String: Bool](), festive = Set<String>()
        var expires = ContinuousClock.now.advanced(by: .seconds(300))

        mutating func expire() {
            if .now >= expires || votes.count + words.count > 20_000 { self = Cache() }
        }
    }
    private let cache = Mutex(Cache())

    init(url: URL? = Bundle.main.url(forResource: "SongEar", withExtension: "bin"),
         library: SongLibrary = .shared, lyrics: LyricMetadata? = nil, search: Search? = nil) {
        self.table = SongRows(url: url, magic: StyleData.edition, columns: 2)
        self.library = library
        self.lyrics = lyrics
        self.search = search
    }

    /// The first nine bits follow the columns of the fitted voice model.
    private struct Voice: OptionSet {
        let rawValue: Int
        static let language = Voice(rawValue: 1 << 0)
        static let credit = Voice(rawValue: 1 << 1)
        static let instrumentalRelease = Voice(rawValue: 1 << 2)
        static let vocalStyle = Voice(rawValue: 1 << 3)
        static let instrumentalStyle = Voice(rawValue: 1 << 4)
        static let vocalArtist = Voice(rawValue: 1 << 5)
        static let instrumentalArtist = Voice(rawValue: 1 << 6)
        static let sung = Voice(rawValue: 1 << 7)
        static let instrumental = Voice(rawValue: 1 << 8)
        static let lyricist = Voice(rawValue: 1 << 9)
        static let noLanguage = Voice(rawValue: 1 << 10)
        static let measured = Voice(rawValue: 1 << 11)
    }

    private struct Entry {
        let flags: Voice
        let codes: [Int]
        init?(_ row: [Substring]?) {
            guard let row, let bits = Int(row[0]), (0..<4096).contains(bits) else { return nil }
            flags = Voice(rawValue: bits)
            var values = [Int]()
            for field in row[1].split(separator: ",") {
                guard let n = Int(field), n >= 0, StyleBook.all.indices.contains(n / 10),
                      (1...6).contains(n % 10) else { return nil }
                values.append(n)
            }
            codes = values
        }
    }

    private struct Evidence {
        let title: SongTitle
        let hasGuest: Bool
        let recording: Entry?
        let artist: Entry?
    }

    private func evidence(_ track: Track) -> Evidence? {
        guard track.provider.allowsLearning else { return nil }
        if let hit = cache.withLock({ state -> Evidence? in
            state.expire()
            guard let last = state.last, last.artist == track.artist, last.title == track.title else { return nil }
            return last.evidence
        }) { return hit }
        let title = SongTitle(track.title)
        let artist = SongTitle.fold(track.artist)
        guard !artist.isEmpty, !title.base.isEmpty else { return nil }
        let multiple = track.artist.contains(", ") || artist.contains(" feat ") || artist.contains(" ft ") || artist.contains(" featuring ")
        let primary = multiple ? SongTitle.credits(track.artist).first ?? artist : artist
        let song = title.performance.isEmpty ? Entry(table.lookup(artist + "|" + title.base)) : nil
        let lead = Entry(table.lookup(artist)) ?? (primary == artist ? nil : Entry(table.lookup(primary)))
        let result = Evidence(title: title, hasGuest: primary != artist, recording: song, artist: lead)
        cache.withLock { $0.last = (track.artist, track.title, result) }
        return result
    }

    func styles(of foldedArtist: String) -> Set<Int> {
        guard let entry = Entry(table.lookup(foldedArtist)) else { return [] }
        return Set(entry.codes.map { $0 / 10 })
    }

    func knows(artist: String) -> Bool { !artist.isEmpty && table.lookup(SongTitle.fold(artist)) != nil }

    func styleEvidence(for track: Track, in style: MusicStyle) -> StyleEvidence {
        guard let item = evidence(track), let id = StyleBook.index(style.name) else { return .unknown }
        // The studio recording on Kind of Blue belongs to modal jazz.
        if item.title.performance.isEmpty, SongTitle.fold(track.leadArtist) == "miles davis",
           SongTitle.fold(track.album ?? "").hasPrefix("kind of blue") || item.title.base == "so what",
           let modal = StyleBook.index("modal jazz") {
            if StyleBook.family(modal).contains(id) { return .recording }
            if style.name == "bebop" { return .conflictingRecording }
        }
        let parent = StyleBook.family(id)
        var match = 0, conflict = 0
        for code in item.recording?.codes ?? [] {
            let tag = code / 10, source = code % 10
            if StyleBook.family(tag).contains(id) { match = max(match, source) }
            else if !parent.contains(tag) { conflict = max(conflict, source) }
        }
        if match >= 5 { return .recording }
        if conflict >= 5 { return .conflictingRecording }
        if match > 0 { return .release }
        if conflict > 0 { return .conflictingRelease }
        if item.artist?.codes.contains(where: { StyleBook.family($0 / 10).contains(id) }) == true { return .artist }
        return .unknown
    }

    func fit(of track: Track, to style: MusicStyle) -> Judgement? {
        guard let estimate = fitEvidence(of: track, to: style) else { return nil }
        var result = estimate.judgement
        result.isRecording = estimate.sources.contains(.recording)
        return result
    }

    func fitEvidence(of track: Track, to style: MusicStyle) -> SongEstimate? {
        guard let id = StyleBook.index(style.name), let e = evidence(track) else { return nil }
        let target = StyleBook.family(id)
        var direct = 0, artist = 0
        var contrary = false, otherArtist = false
        var sources = Set<SongEstimate.Source>()
        for code in e.recording?.codes ?? [] {
            let tag = code / 10, origin = code % 10
            if StyleBook.family(tag).contains(id) {
                direct = max(direct, origin == 3 ? 1 : 2)
                if origin >= 5 { sources.insert(.recording) }
                if origin <= 4 || origin == 6 { sources.insert(.release) }
            } else if !target.contains(tag) {
                contrary = true
                sources.insert(origin >= 5 ? .recording : .release)
            }
        }
        for code in e.artist?.codes ?? [] {
            let tag = code / 10, grade = code % 10
            if StyleBook.family(tag).contains(id) { artist = max(artist, grade) }
            else if grade >= 2 && !target.contains(tag) { otherArtist = true }
        }
        if artist > 0 || otherArtist { sources.insert(.artist) }
        let votes = track.provider.allowsLearning ? cache.withLock { state in
            state.expire()
            return state.votes[Key(id: track.id, style: id)] ?? 0
        } : 0
        if votes > 0 { sources.insert(.publicLists(votes)) }
        let mentions = (" " + e.title.base + " ").contains(" " + SongTitle.fold(style.name) + " ")
        if mentions { sources.insert(.title) }
        guard !sources.isEmpty else { return nil }
        let w = StyleData.fit
        var score = w[0]
        if direct > 0 { score += w[1] }
        if direct > 1 { score += w[2] }
        if artist > 0 { score += w[3] }
        if artist > 1 { score += w[4] }
        if artist > 2 { score += w[5] }
        if contrary && direct == 0 { score += w[6] }
        if otherArtist && artist == 0 && direct == 0 { score += w[7] }
        score += w[8] * Double(votes)
        if mentions { score += w[9] }
        return Self.prediction(score, sources)
    }

    func vocals(in track: Track) -> Judgement? {
        guard let estimate = voiceEvidence(in: track) else { return nil }
        var result = estimate.judgement
        result.isRecording = !estimate.sources.isSubset(of: [.artist, .release])
        return result
    }

    func voiceEvidence(in track: Track) -> SongEstimate? {
        guard let e = evidence(track) else { return nil }
        let words = e.title.performance.flatMap { $0.split(separator: " ") }
        if words.contains("instrumental") || words.contains("karaoke") {
            return .init(judgement: .init(value: 0, certainty: StyleData.credit), sources: [.title])
        }
        // Synced words or identifiable dialogue on the original recording
        // outweigh an instrumental artist profile. Never copy to another mix.
        if e.title.performance.isEmpty {
            let lead = SongTitle.fold(track.leadArtist)
            if lead == "idealism" && e.title.base == "sweven" ||
                lead == "boards of canada" && e.title.base == "julie and candy" {
                return .init(judgement: .init(value: 1, certainty: 0.9), sources: [.editorial])
            }
        }
        let indexed = track.provider.allowsLearning ? cache.withLock { state in
            state.expire()
            return state.words[track.id]
        } : nil
        let flags = e.recording?.flags ?? e.artist?.flags ?? []
        var sources = Set<SongEstimate.Source>()
        if flags.contains(.language) { sources.insert(.language) }
        if flags.contains(.credit) { sources.insert(.credit) }
        if flags.contains(.instrumentalRelease) { sources.insert(.release) }
        if !flags.isDisjoint(with: [.vocalStyle, .instrumentalStyle, .lyricist, .noLanguage]) {
            sources.insert(.recording)
        }
        if !flags.isDisjoint(with: [.vocalArtist, .instrumentalArtist]) { sources.insert(.artist) }
        if !flags.isDisjoint(with: [.sung, .instrumental]) {
            sources.insert(flags.contains(.measured) ? .acoustic : .editorial)
        }
        // Credits on this recording outrank album tags or a listing in a lyrics index.
        let credited = !flags.isDisjoint(with: [.credit, .lyricist])
        let silent = flags.contains(.noLanguage) || flags.contains(.instrumental)
        // A timed lyric entry can reveal a sampled voice in a recording
        // otherwise filed as instrumental. An absent entry cannot prove silence.
        if indexed == true && !credited {
            return .init(judgement: .init(value: 0.9, certainty: 0.75), sources: [.lyricsIndex])
        }
        if credited || silent {
            guard credited != silent else { return nil }
            return .init(judgement: .init(value: credited ? 1 : 0, certainty: StyleData.credit), sources: sources)
        }
        guard !sources.isEmpty else { return nil }
        // A collaboration can add a rapper even on an otherwise instrumental release.
        let guest = !e.title.guests.isEmpty || e.hasGuest
        if guest && !flags.contains(.sung) &&
            !flags.isDisjoint(with: [.instrumentalRelease, .instrumentalStyle, .instrumentalArtist]) { return nil }
        var score = StyleData.voice[0]
        for i in 0..<9 where flags.rawValue & (1 << i) != 0 { score += StyleData.voice[i + 1] }
        if indexed == false {
            sources.insert(.lyricsIndex)
            score -= StyleData.voice[8]
        }
        return Self.prediction(score, sources)
    }

    private static func prediction(_ score: Double, _ sources: Set<SongEstimate.Source>) -> SongEstimate {
        let p = 1 / (1 + exp(-score))
        return .init(judgement: .init(value: p, certainty: max(p, 1 - p)), sources: sources)
    }

    func pace(in track: Track) -> SongEstimate? { level(library.facts(for: track)?.pace, axis: 0) }
    func energy(in track: Track) -> SongEstimate? { level(library.facts(for: track)?.energy, axis: 1) }

    private func level(_ level: SongFacts.Level?, axis: Int) -> SongEstimate? {
        guard let level else { return nil }
        let measured = level.source == .measured
        let certainty = measured ? StyleData.pulse : StyleData.levels[axis]
        return .init(judgement: .init(value: level.value, certainty: certainty),
                     sources: [measured ? .acoustic : .editorial])
    }

    func isChristmas(_ id: String) -> Bool { cache.withLock { $0.festive.contains(id) } }

    /// Some services say themselves what kind of music a song is, and whether it has words.
    func observe(_ songs: [(id: String, genres: [String], hasWords: Bool)]) {
        cache.withLock { state in
            state.expire()
            for song in songs {
                state.words[song.id] = song.hasWords
                // “Christmas: Pop”, “Holiday”
                if song.genres.contains(where: { $0.contains("Christmas") || $0.contains("Holiday") }) { state.festive.insert(song.id) }
                for style in song.genres.compactMap(StyleBook.index) { state.votes[Key(id: song.id, style: style)] = max(1, state.votes[Key(id: song.id, style: style)] ?? 0) }
            }
        }
    }

    /// Keep a count per style and public recording. A repeated search does not create more votes.
    func observe(_ counts: [String: Int], for style: MusicStyle) {
        guard let id = StyleBook.index(style.name) else { return }
        cache.withLock { state in
            state.expire()
            for (recording, count) in counts.prefix(40) where (1...2).contains(count) && !recording.isEmpty {
                state.votes[Key(id: recording, style: id)] = count
            }
        }
    }

    func learn(about tracks: [Track], for style: MusicStyle, within limit: Duration) async {
        guard limit > .zero, !Task.isCancelled, search != nil || lyrics != nil,
              let canonical = StyleBook.style(named: style.name) else { return }
        let deadline = ContinuousClock.now.advanced(by: min(limit, .seconds(1)))
        let publicTracks = Array(tracks.lazy.filter { $0.provider.allowsLearning && !$0.id.isEmpty }.prefix(40))
        let ids = Set(publicTracks.map(\.id))
        guard !ids.isEmpty else { return }
        enum Result: Sendable {
            case lists([String: Int]), lyrics(String, Bool)
        }
        let (events, sink) = AsyncStream<Result>.makeStream()
        let worker = Task {
            await withTaskGroup(of: Void.self) { group in
                if let search { group.addTask { sink.yield(.lists(await search(canonical.name))) } }
                if let lyrics {
                    group.addTask {
                        for track in publicTracks {
                            guard .now < deadline, !Task.isCancelled else { break }
                            if let text = await lyrics.hasWords(track) { sink.yield(.lyrics(track.id, text)) }
                        }
                    }
                }
            }
            sink.finish()
        }
        let timer = Task {
            try? await Task.sleep(until: deadline, clock: .continuous)
            sink.finish()
        }
        defer {
            timer.cancel()
            worker.cancel()
            sink.finish()
        }
        for await event in events {
            guard .now < deadline, !Task.isCancelled else { break }
            switch event {
            case .lists(let counts):
                observe(counts.filter { ids.contains($0.key) }, for: canonical)
            case let .lyrics(id, value):
                cache.withLock { $0.words[id] = value }
            }
        }
    }
}
