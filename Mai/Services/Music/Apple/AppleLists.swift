import Foundation

/// What Apple's editors call the playlists that Juju asks for by another name.
/// `./verify ask "find: wedding"` shows what there is, and `"list: wedding party"` what comes of it.
enum AppleLists {
    /// The names to look for, or nil when it's called the same there.
    static func names(for words: String) -> [String]? {
        if let year = words.wholeMatch(of: /(\d{4}) top 100/) { return ["pop hits \(year.1)", "rock hits \(year.1)"] }
        return others[words]
    }

    private static let others: [String: [String]] = Dictionary("""
        charts, top 100 hits: top 100 global
        top 40, new hits: todays hits
        new releases: new music daily
        party classics, wedding party, wedding reception, bryllup: 90s dance party, 80s dance party, disco, living room dance party
        80s party: 80s dance party
        90s party: 90s dance party
        2000s party: 2000s dance party
        new years eve, new years eve party, nytårsaften, nytårsfest: countdown to midnight, pure party
        last dance, wedding last dance: timeless love songs, classic love songs
        sing along, sing along songs: crowd pleasers, sing 80s, sing 90s
        classic hits: 80s hits, 70s hits, 90s hits
        oldies, 60s oldies: 60s hits, motown, 60s soul
        soul classics: 70s soul, 60s soul
        reggae: roots reggae, classic reggae deep cuts
        teen hits, teen party: todays hits, teen pop hits
        kids disco, kids party: the kids table, disney hits, toddler party
        toddler songs: toddler party, nursery rhymes
        dinner, dinner music: dinner party
        dinner party jazz: smooth jazz, piano bar
        cooking, cooking music, music for cooking: ultimate dinner party, feeling good
        bbq classics, grill: summer bbq
        road trip rock: classic rock, road trip
        driving at night: night drive
        date night, romantic songs: pure romance, r&b love songs
        sexy r b: slow jams, r&b love songs
        feel good, feel good songs, upbeat songs, happy songs, happy music: happy hits, feeling good, feeling happy
        sad songs, sad pop songs, songs to cry to: heartbreak pop, in my room, sad bangers
        dark songs, dark pop: in my room, dark side of pop the countdown
        rage, rage music, angry music: sad bitter and angry, i miss the mosh pit
        pump up, pump up songs, walk out songs: pure motivation, pure workout
        instrumental music: piano chill, beatstrumentals
        instrumental study music: beatstrumentals, pure focus
        chill beats, study beats, lofi study beats, lofi hip hop: lofi chill, beatstrumentals
        acoustic covers: acoustic hits, acoustic chill
        lazy sunday: sunday morning
        rainy day vibes: rainy day
        yoga vibes: yoga
        danske hits, nye danske hits: top 100 denmark
        danske klassikere: 80s danish hits, 90s danish, 2000s danish hits
        dansk fest, fest: fest den bedste festmusik, 2000s danish hits, 80s danish hits
        mgp, dansk mgp: dansk melodi grand prix
        julemusik, dans om juletræet: danske julesange
        børnedisko, børnefødselsdag: disney hits danmark, the kids table
        børnesange, danske børnesange: glade børnesange, børnesange du kender
        """.split(separator: "\n").flatMap { line in
            let sides = line.split(separator: ":").map { $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } }
            return sides[0].map { ($0, sides[1]) }
        }, uniquingKeysWith: { first, _ in first })

    /// Where Apple keeps favourites, in the languages it may be set to.
    static let favourites: Set<String> = ["favourite songs", "favorite songs", "favoritsange", "favoritter", "lieblingssongs", "favoritlåtar", "favorittlåter", "favoriete nummers",
                                          "titres favoris", "canciones favoritas", "brani preferiti", "músicas favoritas"]
}
