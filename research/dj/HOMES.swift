// The agreement between the ear, who writes it, and the mind, who uses it.
// The ear adds Mai/Core/Songs/ArtistHomes.swift with exactly this, plus its data.

/// Where artists come from, by Wikidata (CC0). A country is no language: ABBA are
/// Swedish and sing in English.
enum ArtistHomes {
    /// “Swedish” for ABBA, in the words `Direction.origin` uses. Empty when nobody wrote it down.
    /// Folded like `SongTitle.fold`, and right for “Kygo, Selena Gomez” by the lead artist.
    static func origins(of artist: String) -> Set<String> { [] }

    /// The best known first. With a style, only artists the ear files under it or under a
    /// style that belongs to it.
    static func artists(from origin: String, style: MusicStyle?) -> [String] { [] }
}
