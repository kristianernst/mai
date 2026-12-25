import Foundation

/// Which playlists go by a name, for services where Juju has to choose among their search results.
/// The YouTube bridge does the same in `_playlist_tracks`.
enum ListName {
    /// “James Bond themes” and “James Bond Essentials” are the same wish. Blues isn't blue.
    static func terms(_ text: String) -> Set<String> {
        let plain = text.lowercased().replacing(/['’‘]/, with: "")
            .replacing(/\blo[\W_]*fi\b/, with: "lofi").replacing(/\bhip[\W_]*hop\b/, with: "hiphop").replacing(/\br\s*(?:&|and|n)\s*b\b/, with: "rnb")
            .replacing(/\b(?:d(?:\s*&\s*|n)b|drum\s*(?:and|&|n)\s*bass)\b/, with: "dnb")
        let words = plain.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return Set(words.map { word in
            let isPlural = word.count > 4 && word.hasSuffix("s") && !word.contains(where: \.isNumber) && !["ss", "us", "is", "as"].contains(String(word.suffix(2))) && word != "blues"
            return isPlural ? String(word.dropLast()) : word
        }).subtracting(small)
    }
    private static let small: Set<String> = ["song", "music", "hits", "the", "for", "and", "of", "a", "essential", "playlist", "theme"]
    /// These say nothing about the music.
    private static let vague: Set<String> = ["classic", "beat", "best", "top", "mix", "pure", "ultimate", "starter", "great", "greatest", "favourite", "favorite", "vibe", "today", "daily", "all", "time", "more"]
    /// “Russian”, “Hindi”, “Tamil”
    private static let languages = Set(Locale.LanguageCode.isoLanguageCodes.compactMap { Locale(identifier: "en_US").localizedString(forLanguageCode: $0.identifier)?.lowercased() })
    nonisolated(unsafe) private static let covers = /(?i)\b(?:karaoke|tribute|covers?|made famous|instrumental versions?|8.?bit|lullaby versions?|workout remix)\b/

    /// The best ones by their names, the closest first. `isCurated` ones win over the rest.
    static func best(_ names: [(name: String, isCurated: Bool)], for query: String, count: Int) -> [(index: Int, isExact: Bool)] {
        let words = terms(query), core = words.subtracting(vague).isEmpty ? words : words.subtracting(vague)
        guard !words.isEmpty else { return [] }
        let welcomesCovers = query.contains(covers)
        return names.enumerated().compactMap { index, list -> (index: Int, isExact: Bool, score: Double)? in
            let terms = terms(list.name), matches = words.intersection(terms).count
            guard core.isSubset(of: terms), welcomesCovers || !list.name.contains(covers) else { return nil }
            // “2000s Hard Rock” is still hard rock. “Family Road Trip” is something else, and “’90s Russian Pop” is no 90s pop.
            let more = terms.subtracting(words).subtracting(vague).filter { $0.wholeMatch(of: /(?:\d\d)?\d0(?:s|er)/) == nil }
            guard !more.contains(where: { languages.contains($0) || Direction.understand($0 + " music")?.origin != nil }) else { return nil }
            let isLiteral = SongTitle.fold(list.name).contains(SongTitle.fold(query))
            return (index, matches == words.count && more.isEmpty,
                    Double(matches) * 4 + (isLiteral ? 3 : 0) + (list.isCurated ? 2 : 0) - Double(more.count) * 2 - Double(terms.subtracting(words).count) * 0.5 - Double(index) * 0.05)
        }
        .sorted { $0.score > $1.score }.prefix(count).map { ($0.index, $0.isExact) }
    }
}
