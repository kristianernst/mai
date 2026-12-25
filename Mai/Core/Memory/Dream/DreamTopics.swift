import Foundation

extension DreamTopic {
    /// Also used before the journal writes a typed request.
    var isOffLimits: Bool {
        switch self {
        case .sound: false
        case .style(let name): StyleBook.index(name).map(DreamCatalogue.excluded) ?? true
        case .artist(let name): DreamCatalogue.review(name) != .artist
        case .song, .album: true // These are never journalled as asks.
        }
    }

    var canonical: Self {
        if case .style(let name) = self, let style = StyleBook.style(named: name) { return .style(style.name) }
        return self
    }

    var parents: [Self] {
        guard case .style(let name) = self, let id = StyleBook.index(name) else { return [] }
        return StyleBook.family(id).compactMap { $0 == id ? nil : .style(StyleBook.all[$0].name) }
    }
}

/// A match may authorize naming an artist. It never authorizes quoting an upload's title.
enum DreamCatalogue {
    enum Review { case excluded, unknown, artist }

    private static let restricted = Set([
        "gospel", "spiritual jazz", "new age", "choral", "christmas", "political hip hop",
        "children's music", "lullaby"
    ].compactMap(StyleBook.index))

    static func excluded(_ id: Int) -> Bool { !StyleBook.family(id).isDisjoint(with: restricted) }

    private static let seeds: [String: Set<Int>] = {
        var result = [String: Set<Int>]()
        for (index, style) in StyleBook.all.enumerated() {
            for name in StyleBook.artists(for: style) {
                result[SongTitle.fold(name), default: []].insert(index)
            }
        }
        return result
    }()

    // Same exact keys as CatalogueEar and SongLibrary. A lead credit alone cannot
    // approve a group of guests, and a fit score cannot rule out a sensitive style.
    private static let ear = SongRows(url: Bundle.main.url(forResource: "SongEar", withExtension: "bin"),
                                      magic: StyleData.edition, columns: 2)
    private static let songs = SongRows(url: Bundle.main.url(forResource: "SongLibrary", withExtension: "bin"),
                                        magic: "SNG1", columns: 9)

    private static func restrictedEntry(_ row: [Substring]?) -> Bool {
        guard let row else { return false }
        for field in row[1].split(separator: ",") {
            guard let code = Int(field), code >= 0, StyleBook.all.indices.contains(code / 10),
                  (1...6).contains(code % 10), !excluded(code / 10) else { return true }
        }
        return false
    }

    static func review(_ artist: String, title: String? = nil) -> Review {
        let name = SongTitle.fold(artist)
        guard !name.isEmpty, artist.count <= 80,
              !artist.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return .excluded }
        let styles = Crate.styles(of: artist)
        let entry = ear.lookup(name)
        guard seeds[name]?.contains(where: excluded) != true,
              styles?.contains(where: { DreamTopic.style($0).isOffLimits }) != true,
              !restrictedEntry(entry) else { return .excluded }
        if let title {
            let recording = SongTitle(title)
            let key = name + "|" + recording.base
            if restrictedEntry(ear.lookup(key)) { return .excluded }
            if recording.editions.isEmpty, let row = songs.lookup(key) {
                guard !row[2].split(separator: ",").contains(where: { DreamTopic.style(String($0)).isOffLimits }),
                      !sensitiveFeel(String(row[5])) else { return .excluded }
                return .artist
            }
        }
        return seeds[name] != nil || styles != nil || entry != nil ? .artist : .unknown
    }

    static func sensitiveFeel(_ name: String) -> Bool {
        !["", "calm", "fun", "playful", "upbeat", "bright", "warm"].contains(name.lowercased())
    }
}

/// Match the journal's blocks and corrections even if the request used another spelling.
struct DreamFilter {
    let bans: DJCandidateRanker.BanFilter
    private let corrected: Set<TastePattern>
    private let styles: Set<Int>

    init(_ banned: [String], _ corrections: [TastePattern: TasteCorrection]) {
        bans = .init(banned)
        corrected = Set(corrections.keys)
        var excluded = Set(banned.compactMap(StyleBook.index))
        for case .genre(let name) in corrections.keys {
            if let id = StyleBook.index(name) { excluded.insert(id) }
        }
        styles = excluded
    }

    func blocks(_ topic: DreamTopic) -> Bool {
        if bans.matches(topic.name) { return true }
        switch topic {
        case .style(let name):
            return StyleBook.index(name).map { !StyleBook.family($0).isDisjoint(with: styles) } ?? true
        case .sound(let sound):
            if corrected.contains(sound.pattern) { return true }
            switch sound {
            case .fun: return corrected.contains(.feel("playful"))
            case .slow: return false
            case .upbeat: return corrected.contains(.pace("fast")) || corrected.contains(.energy("high-energy"))
            case .calm: return corrected.contains(.energy("gentle"))
            }
        default: return false
        }
    }
}
