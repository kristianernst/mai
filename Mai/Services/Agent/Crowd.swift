import Foundation
import NaturalLanguage

/// People in Mumbai, Lagos and Memphis all have a list called “sad songs”. When a wish names
/// no place, it's about the songs people around the listener know. Someone who plays Hindi
/// songs gets those, too, wherever they live.
enum Crowd {
    /// Lists travel between these all the time: a-ha and ABBA are on everybody's.
    private static let west: Set<String> = [
        "American", "British", "Canadian", "Irish", "Australian", "Jamaican", "Danish", "Swedish", "Norwegian", "Finnish", "Icelandic", "Faroese", "Nordic", "Scandinavian",
        "German", "Austrian", "Dutch", "Belgian", "French", "Italian", "Spanish", "Portuguese", "Greek", "Polish", "Ukrainian"
    ]
    private static let homes: [String: Set<String>] = [
        "IN": ["Indian"], "JP": ["Japanese"], "KR": ["Korean"], "TR": ["Turkish"], "BR": ["Brazilian", "Latin"], "MX": ["Mexican", "Latin"], "AR": ["Argentinian", "Latin"],
        "CO": ["Colombian", "Latin"], "CU": ["Cuban", "Latin"], "ES": ["Latin"], "NG": ["Nigerian", "African"], "GH": ["Ghanaian", "African"], "ML": ["Malian", "African"],
        "ZA": ["South African", "African"]
    ]

    /// The songs from around here first, then the ones nobody can place. The rest stay out.
    /// When few are from around here, the list is about somewhere else. A wish for just anything
    /// gets none of it then, and any other wish gets all of it.
    static func near(_ songs: [Track], region: String? = Locale.current.region?.identifier, loving artists: [String] = [], isAboutAnything: Bool = false) -> [Track] {
        var around = west.union(region.flatMap { homes[$0] } ?? [])
        for artist in artists { around.formUnion(ArtistHomes.origins(of: artist)) }
        var near: [Track] = [], unplaced: [Track] = [], far = 0
        for song in songs {
            let origins = ArtistHomes.origins(of: song.leadArtist)
            if origins.isEmpty {
                if Crate.entry(for: song.leadArtist) != nil || NamedMusic.isWellKnown(song) { near.append(song) } else { unplaced.append(song) }
            } else if origins.isDisjoint(with: around) { far += 1 } else { near.append(song) }
        }
        // “Afrobeats party” has Rihanna on it and is still Nigeria's.
        if near.count >= 8, isAboutAnything || near.count > far { return near + unplaced }
        if isAboutAnything, far > near.count { return [] }
        return isAboutAnything && isForeign(songs, region) ? [] : songs
    }

    /// “Songs everyone knows”, and all of it in Arabic. The titles tell when the artists can't be placed.
    static func isForeign(_ songs: [Track], _ region: String?) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(songs.prefix(40).map { $0.plainTitle.replacing(#/(?i)official|music|video|audio|lyrics?|feat\.?/#, with: "") }.joined(separator: ". "))
        guard let (language, share) = recognizer.languageHypotheses(withMaximum: 1).first, share >= 0.6 else { return false }
        return !["en", "da", "nb", "nn", "sv", Locale.current.language.languageCode?.identifier, region.flatMap { spoken[$0] }].contains(language.rawValue)
    }

    private static let spoken = ["DE": "de", "AT": "de", "CH": "de", "FR": "fr", "BE": "nl", "NL": "nl", "ES": "es", "MX": "es", "AR": "es", "CO": "es", "CU": "es", "IT": "it", "BR": "pt", "PT": "pt",
                                 "FI": "fi", "IS": "is", "PL": "pl", "UA": "uk", "GR": "el", "TR": "tr", "IN": "hi", "JP": "ja", "KR": "ko"]

    /// Score only songs already in a relevant list. An affinity for an
    /// artist is stronger than a shared style, and a broad parent is weaker.
    struct Affinity {
        private var love = [String: Double]()
        private var styles = [Int: Double]()

        init(_ artists: [String: Double]) {
            for (name, value) in artists where value > 0 {
                let key = SongTitle.fold(name)
                let weight = min(1, value)
                love[key] = max(love[key] ?? 0, weight)
                for id in Self.filings(key) {
                    for related in StyleBook.family(id) {
                        let amount = weight * (id == related ? 1 : 0.5)
                        styles[related] = max(styles[related] ?? 0, amount)
                    }
                }
            }
        }

        private static func filings(_ artist: String) -> Set<Int> {
            let known = (Crate.styles(of: artist) ?? []).compactMap(StyleBook.index)
            return CatalogueEar.shared.styles(of: artist).union(known)
        }

        func preference(for song: Track, lead: String) -> Double {
            if let exact = love[lead] { return 1.8 * exact }
            guard !styles.isEmpty, song.provider.allowsLearning else { return 0 }
            var best = 0.0
            for id in Self.filings(lead) {
                for related in StyleBook.family(id) {
                    let strength = (styles[related] ?? 0) * (id == related ? 1 : 0.5)
                    best = max(best, strength)
                }
            }
            return best * 0.85
        }
    }
}
