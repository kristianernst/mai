import Foundation

/// Public musician credits from Wikidata (CC0). Country describes an artist, independently
/// of the language of a recording. See research/dj/ear/homes for the reduction and audit.
enum ArtistHomes {
    static func origins(of artist: String) -> Set<String> {
        guard let directory else { return [] }
        let key = SongTitle.fold(artist)
        if let result = directory.find(key) { return result }
        // Try the whole credit before splitting names such as Earth, Wind & Fire.
        guard artist.contains(" "), let first = SongTitle.credits(artist).first, first != key else { return [] }
        return directory.find(first) ?? []
    }

    static func artists(from origin: String, style: MusicStyle?) -> [String] {
        ranked[SongTitle.fold(origin)]?[style?.name ?? ""] ?? []
    }

    private typealias Ranking = [String: [String: [String]]]
    private static let directory = Directory()
    private static let ranked = directory?.ranking() ?? [:]

    /// The on-disk index is sorted by SongTitle.fold. A country check reads only the names
    /// on the binary search path. The larger reverse index is built on its first request.
    private struct Directory: Sendable {
        let data: Data
        let count: Int
        let offsets: Int
        let start: Int
        let regions: [Set<String>]
        let genres: [String]

        init?() {
            guard let url = Bundle.main.url(forResource: "ArtistHomes", withExtension: "bin"),
                  let bytes = try? Data(contentsOf: url, options: .mappedIfSafe),
                  bytes.count >= 8, bytes.prefix(4).elementsEqual("JH01".utf8) else { return nil }
            let size = Int(bytes[4]) + Int(bytes[5]) * 256
            let table = 8 + Int(bytes[6]) + Int(bytes[7]) * 256
            let names = table + (size + 1) * 4
            guard size > 0, names <= bytes.count else { return nil }
            let labels = String(decoding: bytes[8..<table], as: UTF8.self).split(separator: "\n")
            guard labels.count == 2 else { return nil }
            regions = labels[0].split(separator: "|").map { Set($0.split(separator: ",").map(String.init)) }
            genres = labels[1].split(separator: "|").map(String.init)
            data = bytes
            count = size
            offsets = table
            start = names
        }

        // Each entry packs a country-set index above a 20-bit offset into the UTF-8 names.
        private func entry(_ i: Int, in bytes: UnsafeRawBufferPointer) -> Int {
            Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offsets + 4 * i, as: UInt32.self)))
        }

        private func row(_ i: Int, in bytes: UnsafeRawBufferPointer) -> (String, Int)? {
            guard i < count else { return nil }
            let word = entry(i, in: bytes)
            let region = word >> 20
            let first = start + (word & 0xFFFFF)
            let end = start + (entry(i + 1, in: bytes) & 0xFFFFF)
            guard regions.indices.contains(region), first < end, end <= bytes.count else { return nil }
            return (String(decoding: bytes[first..<end], as: UTF8.self), region)
        }

        func find(_ key: String) -> Set<String>? {
            guard !key.isEmpty else { return nil }
            return data.withUnsafeBytes { bytes in
                var lo = 0, hi = count
                while lo < hi {
                    let i = (lo + hi) / 2
                    guard let (name, region) = row(i, in: bytes) else { return nil }
                    let candidate = SongTitle.fold(name)
                    if candidate == key { return regions[region] }
                    if candidate < key { lo = i + 1 } else { hi = i }
                }
                return nil
            }
        }

        func ranking() -> Ranking {
            let origins = regions.map { $0.map(SongTitle.fold) }
            let families = genres.map { name -> Set<String> in
                if let id = StyleBook.index(name) {
                    return Set(StyleBook.family(id).map { StyleBook.all[$0].name })
                }
                // A narrow source genre can arrive before the parser learns its spelling.
                return name == "new beat" ? [name, "electronic"] : [name]
            }
            return data.withUnsafeBytes { bytes in
                var cursor = start + (entry(count, in: bytes) & 0xFFFFF)
                var result = Ranking()
                for _ in 0..<count {
                    guard cursor + 2 < bytes.count else { return [:] }
                    let i = Int(bytes[cursor]) + Int(bytes[cursor + 1]) * 256
                    cursor += 2
                    guard let (name, region) = row(i, in: bytes) else { return [:] }
                    var styles: Set<String> = [""]
                    while true {
                        guard cursor < bytes.count else { return [:] }
                        let byte = bytes[cursor]
                        cursor += 1
                        var code = Int(byte & 127)
                        if code == 127 {
                            guard cursor < bytes.count else { return [:] }
                            code += Int(bytes[cursor])
                            cursor += 1
                        }
                        guard code <= families.count else { return [:] }
                        if code > 0 { styles.formUnion(families[code - 1]) }
                        if byte & 128 != 0 { break }
                    }
                    for origin in origins[region] {
                        for style in styles {
                            result[origin, default: [:]][style, default: []].append(name)
                        }
                    }
                }
                return cursor == bytes.count ? result : [:]
            }
        }
    }
}
