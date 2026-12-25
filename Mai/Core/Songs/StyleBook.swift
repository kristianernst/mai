import Foundation

enum StyleBook {
    /// Index by whole words. Keep original word offsets even for “lo-fi” and “R & B”.
    private struct Book {
        var styles = [MusicStyle]()
        var names = [String: Int]()
        var seeds = [[String]]()
        var widths = [String: Int]()
        var families = [Set<Int>]()

        init() {
            for line in StyleData.rows.split(separator: "\n") {
                let fields = line.split(separator: "|", omittingEmptySubsequences: false)
                func list(_ i: Int, by separator: Character = ",") -> [String] {
                    fields[i].split(separator: separator).map(String.init)
                }
                let traits = list(3).compactMap { text -> MusicStyle.Trait? in
                    let strong = text.hasSuffix("!")
                    guard let kind = MusicStyle.Trait.Kind(rawValue: strong ? String(text.dropLast()) : text)
                    else { return nil }
                    return .init(kind: kind, strength: strong ? 1 : 0.5)
                }
                let style = MusicStyle(name: String(fields[0]), parents: list(1), near: list(2), traits: traits)
                for name in [style.name] + list(4) {
                    let key = SongTitle.fold(name)
                    let words = key.split(separator: " ")
                    guard let first = words.first else { continue }
                    widths[String(first)] = max(words.count, widths[String(first)] ?? 0)
                    names[key] = styles.count
                }
                styles.append(style)
                seeds.append(list(5, by: "\t"))
            }
            for index in styles.indices {
                var seen: Set<Int> = [index]
                var stack = styles[index].parents
                while let parent = stack.popLast() {
                    if let id = names[SongTitle.fold(parent)], seen.insert(id).inserted {
                        stack += styles[id].parents
                    }
                }
                families.append(seen)
            }
        }
    }

    private static let book = Book()

    static func style(named name: String) -> MusicStyle? {
        index(name).map { book.styles[$0] }
    }

    static func artists(for style: MusicStyle) -> [String] {
        // Prefer specialists for narrow styles. Searching the whole career
        // of a crossover artist can produce an entirely different record.
        switch style.name {
        case "bebop":
            return ["Charlie Parker", "Dizzy Gillespie", "Thelonious Monk", "Bud Powell", "Clifford Brown", "Fats Navarro", "Sonny Stitt"]
        case "melodic techno":
            return ["Anyma", "Miss Monique", "Mathame", "ARTBAT", "Tale Of Us", "Adriatique", "Massano", "Mind Against", "Kevin de Vries"]
        case "old school hip hop":
            return ["The Sugarhill Gang", "Kurtis Blow", "Melle Mel", "Grandmaster Flash & The Furious Five",
                    "The Sequence", "Treacherous Three", "Whodini", "Spoonie Gee", "The Cold Crush Brothers", "UTFO"]
        default:
            return index(style.name).map { book.seeds[$0] } ?? []
        }
    }

    static func find(in words: [String]) -> [(style: MusicStyle, range: Range<Int>)] {
        var pieces = [(word: String, offset: Int)]()
        for (i, word) in words.enumerated() {
            let tokens = SongTitle.fold(word).split(separator: " ")
            if tokens.isEmpty, word != "&", word != "-" {
                pieces.append(("", i))
            }
            for token in tokens { pieces.append((String(token), i)) }
        }
        var hits = [(style: MusicStyle, range: Range<Int>, width: Int)]()
        for start in pieces.indices {
            let first = pieces[start]
            guard let width = book.widths[first.word], start == 0 || first.offset != pieces[start - 1].offset else { continue }
            var key = ""
            for end in start..<min(pieces.count, start + width) {
                if end > start { key += " " }
                key += pieces[end].word
                if end + 1 < pieces.count, pieces[end + 1].offset == pieces[end].offset { continue }
                if let index = book.names[key] {
                    hits.append((book.styles[index], first.offset..<(pieces[end].offset + 1), end - start + 1))
                }
            }
        }
        hits.sort { a, b in a.width == b.width ? a.range.lowerBound < b.range.lowerBound : a.width > b.width }
        var used = Set<Int>()
        var result = [(MusicStyle, Range<Int>)]()
        for hit in hits where used.isDisjoint(with: hit.range) {
            used.formUnion(hit.range)
            result.append((hit.style, hit.range))
        }
        return result
    }

    /// “Smooth jazz for dinner” names jazz.
    static func names(_ style: MusicStyle, in text: String) -> Bool {
        guard let id = index(style.name) else { return false }
        return find(in: Direction.plain(text)).contains { index($0.style.name).map(family)?.contains(id) == true }
    }

    static func index(_ name: String) -> Int? { book.names[SongTitle.fold(name)] }
    static var all: [MusicStyle] { book.styles }
    static func family(_ id: Int) -> Set<Int> { book.families[id] }
}
