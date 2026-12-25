import Foundation

/// A read-only table of exact artist/title pairs, sorted by UTF-8 bytes.
/// Only the matched row is decoded. Nothing is written to the listener's library.
struct SongLibrary: SongKnowledge {
    static let shared = SongLibrary(url: Bundle.main.url(forResource: "SongLibrary", withExtension: "bin"))

    private let rows: SongRows
    var count: Int { rows.count }

    init(url: URL?) {
        rows = SongRows(url: url, magic: "SNG1", columns: 9)
    }

    func facts(for track: Track) -> SongFacts? {
        guard let row = record(for: track) else { return nil }
        // An editorial assessment may replace pace while keeping a measured sound.
        let source: SongFacts.Source
        let soundSource: SongFacts.Source
        switch row[8] {
        case "c": (source, soundSource) = (.catalogue, .catalogue)
        case "m": (source, soundSource) = (.measured, .measured)
        case "s": (source, soundSource) = (.catalogue, .measured)
        default: return nil
        }
        func level(_ value: Substring) -> SongFacts.Level? {
            guard let n = Int(value), (0...100).contains(n) else { return nil }
            return .init(value: Double(n) / 100, source: source)
        }
        func labels(_ field: Substring, source: SongFacts.Source) -> [SongFacts.Label] {
            field.split(separator: ",").map { name in
                .init(name: String(name), weight: source == .measured ? 0.65 : 0.85, source: source)
            }
        }
        return SongFacts(genres: labels(row[2], source: .catalogue),
                         feels: labels(row[5], source: source), sounds: labels(row[6], source: soundSource),
                         pace: level(row[3]), energy: level(row[4]),
                         year: Int(row[0]) ?? track.releaseYear,
                         language: row[1].isEmpty ? nil : String(row[1]))
    }

    /// Only distinct, dated performer credits on the same documented composition qualify.
    func sameWork(_ a: Track, _ b: Track) -> Bool {
        guard a.provider.allowsLearning, b.provider.allowsLearning,
              let left = record(for: a), !left[7].isEmpty, let right = record(for: b) else { return false }
        return left[7] == right[7]
    }

    func knows(artist: String) -> Bool { rows.holds(prefix: SongTitle.fold(artist) + "|") }

    /// Who recorded a song first, out of everyone known to have done that same song. “Hallelujah”
    /// is also what other songs are called, so the one with the most recordings counts.
    func original(titled title: String) -> (artist: String, year: Int)? {
        let known = rows.all(titled: SongTitle(title).base).filter { !$0.row[7].isEmpty }
        let works = Dictionary(grouping: known) { $0.row[7] }.values.filter { $0.count >= 2 }
        guard let work = works.max(by: { $0.count < $1.count }) else { return nil }
        return work.compactMap { one in Int(one.row[0]).map { (one.artist, $0) } }.min { $0.1 < $1.1 }
    }

    /// Whether a song people know is called exactly this.
    func isTitle(_ words: String) -> Bool { !rows.all(titled: SongTitle(words).base).isEmpty }

    /// Whether this recording is the first of its song. Nil when nobody has written it down.
    func original(of track: Track) -> (artist: String, year: Int, isThis: Bool)? {
        guard let row = record(for: track), !row[7].isEmpty else { return nil }
        let same = rows.all(titled: SongTitle(track.title).base).filter { $0.row[7] == row[7] }
        guard same.count >= 2, let first = same.compactMap({ one in Int(one.row[0]).map { (one.artist, $0) } }).min(by: { $0.1 < $1.1 }) else { return nil }
        return (first.0, first.1, SongTitle.credits(track.artist).contains(first.0) || SongTitle.fold(track.artist) == first.0)
    }

    private func record(for track: Track) -> [Substring]? {
        guard track.provider.allowsLearning, count > 0 else { return nil }
        let title = SongTitle(track.title)
        guard !title.base.isEmpty, title.editions.isEmpty else { return nil }
        let artist = SongTitle.fold(track.artist)
        guard !artist.isEmpty else { return nil }
        if let row = rows.lookup(artist + "|" + title.base) { return row }
        guard track.artist.contains(", ") || track.artist.localizedCaseInsensitiveContains(" f"),
              let primary = SongTitle.credits(track.artist).first, primary != artist else { return nil }
        return rows.lookup(primary + "|" + title.base)
    }
}

/// Both resources have the same checked offset directory and sorted UTF-8 keys.
struct SongRows: Sendable {
    private let columns: Int
    private let data: Data
    let count: Int

    init(url: URL?, magic: String, columns: Int) {
        self.columns = columns
        guard let url, let bytes = try? Data(contentsOf: url, options: .alwaysMapped),
              bytes.count >= 12, bytes.starts(with: magic.utf8),
              bytes.word(at: 4) > 0 else {
            data = Data()
            count = 0
            return
        }
        let size = bytes.word(at: 4)
        guard size <= (bytes.count - 12) / 4, bytes.word(at: 8) == 12 + size * 4,
              bytes.word(at: 8 + size * 4) == bytes.count else {
            data = Data()
            count = 0
            return
        }
        data = bytes
        count = size
    }

    /// Whether any row starts with this.
    func holds(prefix: String) -> Bool {
        guard count > 0, prefix.count > 1 else { return false }
        let wanted = Data(prefix.utf8)
        var low = 0, high = count
        while low < high {
            let mid = low + (high - low) / 2, start = data.word(at: 8 + 4 * mid), end = data.word(at: 12 + 4 * mid)
            guard start < end, end <= data.count else { return false }
            let row = data[start..<min(end, start + wanted.count)]
            if row.elementsEqual(wanted) { return true }
            if row.lexicographicallyPrecedes(wanted) { low = mid + 1 } else { high = mid }
        }
        return false
    }

    /// Every row with this title, whoever sings it. It reads the whole table, so only on request.
    func all(titled base: String) -> [(artist: String, row: [Substring])] {
        guard count > 0, !base.isEmpty else { return [] }
        let needle = Data("|\(base)\t".utf8)
        var found: [(String, [Substring])] = [], from = 12 + count * 4
        while let hit = data.range(of: needle, in: from..<data.count) {
            from = hit.upperBound
            // The row that holds this place.
            var low = 0, high = count
            while high - low > 1 {
                let mid = low + (high - low) / 2
                if data.word(at: 8 + 4 * mid) <= hit.lowerBound { low = mid } else { high = mid }
            }
            let start = data.word(at: 8 + 4 * low), end = data.word(at: 12 + 4 * low)
            guard start <= hit.lowerBound, hit.upperBound <= end, end <= data.count,
                  let artist = String(data: data[start..<hit.lowerBound], encoding: .utf8), !artist.contains("\t"),
                  let line = String(data: data[hit.upperBound..<end], encoding: .utf8) else { continue }
            let row = line.split(separator: "\t", omittingEmptySubsequences: false)
            if row.count == columns { found.append((artist, row)) }
        }
        return found
    }

    func lookup(_ key: String) -> [Substring]? {
        var prefix = key + "\t"
        return prefix.withUTF8 { needle in
            data.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress, let target = needle.baseAddress else { return nil }
                func offset(_ index: Int) -> Int {
                    Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: 8 + 4 * index, as: UInt32.self)))
                }
                var low = 0, high = count
                while low < high {
                    let mid = low + (high - low) / 2
                    let start = offset(mid), end = offset(mid + 1)
                    guard start >= 12 + count * 4, start < end, end <= bytes.count else { return nil }
                    let order = memcmp(base + start, target, min(needle.count, end - start))
                    if order == 0, end - start >= needle.count {
                        let range = (start + needle.count)..<end
                        guard let line = String(bytes: bytes[range], encoding: .utf8) else { return nil }
                        let row = line.split(separator: "\t", omittingEmptySubsequences: false)
                        return row.count == columns ? row : nil
                    }
                    if order <= 0 { low = mid + 1 } else { high = mid }
                }
                return nil
            }
        }
    }
}

private extension Data {
    func word(at offset: Int) -> Int {
        withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self))) }
    }
}
