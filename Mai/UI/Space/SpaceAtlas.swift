import Foundation

/// Which world belongs to which music. This is the table to change, everything below it only reads it.
/// `research/space/DIRECTOR.md` says how it was checked.
enum SpaceAtlas {
    /// 1. A title can say it all. Whole words, as they're written without accents.
    static let titles: [(world: String, words: String)] = [
        ("snowglobe", """
            christmas, christmastime, xmas, santa claus, santa baby, santa tell me, oh santa, dear santa, jingle bell, jingle bells, let it snow, \
            winter wonderland, sleigh ride, silver bells, marys boy child, rudolph, reindeer, frosty the snowman, silent night, o holy night, holy night, little drummer boy, deck the halls, \
            mistletoe, feliz navidad, navidad, jul, juleaften, juletid, julen, glade jul, last noel, first noel, petit papa noel, weihnacht, weihnachten, \
            stille nacht, natale, joulu, carol of the bells, 12 days of christmas, fairytale of new york
            """),
        ("fireworks", """
            happy new year, new years eve, new year, auld lang syne, nytar, godt nytar, silvester, nochevieja, bonne annee, countdown, \
            celebration, celebrate, party, firework, fireworks
            """),
        ("arcade", "nightcore, 8 bit, 8bit, chiptune, super mario, tetris, pac man, pacman"),
        ("powder", "holi, bhangra, bollywood")
    ]
    /// Words that look like it and aren't: ballads about parties that are over, and Romeo’s Juliet.
    static let notTitles = "new years day, partys over, its my party, celebrated summer, celebration day, celebration of the lizard, tonight i celebrate my love, party favor, 4th of jul"

    /// 2. Where every kind of music lives. One that isn't here lives where its parents in StyleData do,
    /// so “melodic techno” is with techno. When a song is torn between two worlds, the upper one gets it.
    static let homes: [(world: String, styles: String)] = [
        ("snowglobe", "christmas, christmas carol"),
        ("retrosun", """
            synth pop, new wave, synthwave, retrowave, vaporwave, city pop, italo disco, hi nrg, electro, electroclash, darkwave, \
            sophisti pop, yacht rock, euro disco
            """),
        ("arcade", "video game music, chiptune, happy hardcore, eurobeat"),
        ("powder", "bollywood, bhangra, indian pop, big room house"),
        ("bubblegum", "k pop, hyperpop, bubblegum pop, teen pop, sunshine pop, children's music"),
        ("eclipse", "trap, drill, uk drill, grime, phonk, gangsta rap, hardcore hip hop, horrorcore, cloud rap, emo rap, crunk, southern hip hop"),
        ("boombox", "hip hop, breakbeat, big beat, hip house, rap rock, rock and roll, rockabilly, beat music, doo wop"),
        ("twinsuns", """
            reggae, ska, rocksteady, dub, latin, latin pop, latin rock, afrobeats, afrobeat, amapiano, afro house, tribal house, tropical house, \
            highlife, jùjú, soca, calypso, surf rock, flamenco
            """),
        ("midnight", """
            jazz, blues, bossa nova, traditional pop, easy listening, lounge, ragtime, latin jazz, afro cuban jazz, nu jazz, jazz rock, soul blues, chanson, \
            french pop, fado, tango, bolero
            """),
        ("velvet", "soul, r&b, gospel, adult contemporary, blue eyed soul, lovers rock, hip hop soul, psychedelic soul"),
        ("rain", "ballad"),
        ("orrery", "classical, piano, opera, choral, a cappella, soundtrack, musical, waltz, baroque pop, chamber pop"),
        ("aurora", """
            ambient, new age, lo-fi, instrumental hip hop, downtempo, chillout, trip hop, chillwave, \
            ambient techno, dub techno, lullaby, indian classical
            """),
        ("whale", """
            indie, indie rock, indie pop, alternative rock, alternative pop, art pop, britpop, dream pop, noise pop, shoegaze, post rock, slowcore, \
            psychedelic pop, space rock
            """),
        ("campfire", """
            folk, country, singer songwriter, acoustic, soft rock, folk rock, country rock, roots rock, southern rock, heartland rock, folk pop, country pop, \
            indie folk, world music, polka, country rap
            """),
        ("supernova", "rock, metal, punk, grunge, post grunge, power pop, pop punk, noise, industrial, electronic rock, blues rock, funk metal, rap metal, ska punk, emo"),
        ("mirrorball", "pop, disco, funk, nu disco, disco house, funky house, french house, electro swing, jazz funk, acid jazz, funk rock, j pop"),
        ("pulsar", "electronic, dance, house, techno, trance, eurodance, uk garage, ebm")
    ]
    /// These say so little about a song that they count half.
    static let broad = "pop, rock, dance, electronic, indie, latin, ballad, acoustic, soundtrack"

    /// 3. The same style can sound very different. The first line that fits a song moves it on, once.
    /// Energy and pace go from 0 to 1. What nobody knows about a song never fits.
    static let moves: [Move] = [
        // Quiet songs don't belong under a mirror ball or into an exploding star, and sad ones have a place of their own.
        Move("mirrorball bubblegum retrosun supernova pulsar velvet whale rain", .energy(0...0.36), .sounds("piano"), .feels("calm warm"), to: "orrery"),
        Move("mirrorball bubblegum retrosun", .energy(0...0.36), .feels("wistful dark tense"), to: "rain"),
        Move("mirrorball bubblegum", .energy(0...0.55), .pace(0...0.36), .feels("wistful dark"), to: "rain"),
        Move("velvet", .energy(0...0.6), .pace(0...0.36), .feels("wistful dark"), .plays("pop, ballad"), to: "rain"),
        Move("whale", .energy(0...0.36), .feels("wistful dark"), .plays("ballad"), to: "rain"),
        Move("mirrorball bubblegum retrosun pulsar", .energy(0...0.36), .feels("calm"), to: "aurora"),
        Move("mirrorball bubblegum", .energy(0...0.55), .pace(0...0.36), to: "velvet"),
        Move("rain", .feels("warm bright playful"), to: "velvet"),
        Move("retrosun pulsar", .energy(0...0.3), to: "aurora"),
        Move("campfire", .energy(0...0.36), .feels("warm wistful"), .plays("soft rock"), .isnt("folk, country"), to: "velvet"),
        // The eighties, unless it's loud guitars or a disco.
        Move("mirrorball pulsar bubblegum", .years(1980...1989), .isnt("disco, funk, house, k pop"), to: "retrosun"),
        Move("supernova", .years(1980...1989), .plays("pop"), .isnt("hard rock, metal, punk"), to: "retrosun"),
        Move("campfire", .years(1980...1989), .plays("soft rock"), .isnt("folk, country"), to: "retrosun"),
        // Guitars that float, and guitars that don't.
        Move("whale", .energy(0.7...1), .plays("rock"), to: "supernova"),
        Move("supernova", .energy(0...0.55), .plays("psychedelic rock, progressive rock, art rock"), .isnt("folk"), to: "whale"),
        // Rock that isn't heavy at all.
        Move("supernova", .energy(0...0.36), to: "campfire"),
        Move("supernova", .energy(0...0.55), .pace(0...0.36), .feels("wistful calm warm"), to: "campfire"),
        Move("supernova", .feels("bright playful"), .plays("pop"), .isnt("hard rock, metal, punk, alternative rock"), to: "mirrorball"),
        // Older than rock and roll, and its first years on the jukebox.
        Move("mirrorball supernova", .years(1900...1959), to: "midnight"),
        Move("supernova", .years(1960...1965), to: "boombox"),
        // Rap got darker.
        Move("boombox", .years(2013...2099), .plays("hip hop"), .feels("dark tense"), to: "eclipse"),
        // Songs for a summer festival, and songs for a party.
        Move("pulsar", .energy(0.7...1), .feels("bright playful"), .plays("edm, progressive house, tropical house, melodic house, folk"), to: "powder"),
        Move("mirrorball pulsar", .energy(0.7...1), .pace(0.7...1), .feels("playful bright"), .plays("dance, house, edm"), .isnt("disco, funk"), to: "fireworks"),
        Move("velvet", .feels("playful bright"), .plays("funk, disco"), to: "mirrorball"),
        Move("mirrorball", .feels("playful bright"), .plays("j pop"), to: "bubblegum")
    ]

    /// 4. Where to go while a world isn't in the app. From there it goes on, so a song always finds a place.
    static let neighbours = [
        "whale": "supernova", "rain": "velvet", "powder": "mirrorball", "arcade": "retrosun", "supernova": "eclipse", "pulsar": "mirrorball", "mirrorball": "pulsar",
        "midnight": "velvet", "orrery": "midnight", "aurora": "whale", "velvet": "midnight", "eclipse": "boombox", "boombox": "eclipse", "campfire": "twinsuns",
        "twinsuns": "campfire", "retrosun": "pulsar", "bubblegum": "mirrorball", "snowglobe": "aurora", "fireworks": "mirrorball"
    ]

    /// 5. How much of its cover each world takes on, from 0 to 1. A fire has to stay a fire and snow has to stay cold.
    /// Stardust isn't here, it takes everything.
    static let takes: [String: Float] = [
        "supernova": 0.7, "pulsar": 0.65, "mirrorball": 0.9, "midnight": 0.75, "orrery": 0.7, "aurora": 0.55, "velvet": 0.8, "eclipse": 0.8, "boombox": 0.75, "campfire": 0.6,
        "twinsuns": 0.6, "retrosun": 0.7, "bubblegum": 0.8, "snowglobe": 0.3, "fireworks": 1, "whale": 0.55, "rain": 0.55, "powder": 1, "arcade": 0.9
    ]

    /// 6. How far the key of colour may take each world, to either side of the wheel. At 1 a drop turns every hue by up to 40 degrees.
    /// Below 0 orange goes to rose, blue to turquoise and green to yellow. Above 0 orange goes to gold, blue to violet and green to turquoise.
    static let keys: [String: ClosedRange<Float>] = [
        "supernova": -0.7...0.2, "pulsar": -0.8...0.9, "mirrorball": -1...0.6, "midnight": -0.7...0.3, "orrery": -0.7...0.4, "aurora": -0.3...1, "velvet": -0.8...0.6,
        "eclipse": -0.9...0.8, "boombox": -0.8...0.35, "campfire": -0.5...0.25, "twinsuns": -0.7...0.25, "retrosun": -0.8...0.6, "bubblegum": -0.9...0.7, "snowglobe": -0.25...0.25,
        "fireworks": -1...0.5, "whale": -0.6...0.9, "rain": -0.5...0.5, "powder": -1...0.35, "arcade": -1...0.5, "stardust": -1...0.8
    ]


    struct Move: Sendable {
        enum Test: Sendable {
            case years(ClosedRange<Int>), energy(ClosedRange<Double>), pace(ClosedRange<Double>)
            /// One of these is enough.
            case feels(String), sounds(String)
            /// Any style of this family, or none of them.
            case plays(String), isnt(String)
        }
        let from: String, tests: [Test], to: String
        init(_ from: String, _ tests: Test..., to: String) { (self.from, self.tests, self.to) = (from, tests, to) }
    }

    // MARK: - Reading it

    /// The name of the world for this song, always the same one. Nobody knows anything? Then it's Stardust.
    static func world(for song: SongNature, among here: Set<String>) -> String {
        var name = world(for: song), tried = Set<String>()
        while !here.contains(name), tried.insert(name).inserted, let other = neighbours[name] { name = other }
        return here.contains(name) ? name : "stardust"
    }

    static func world(for song: SongNature) -> String {
        let title = " " + SongTitle.fold(song.title) + " "
        if !unlikely.contains(where: title.contains), let hit = said.first(where: { $0.words.contains(where: title.contains) }) { return hit.world }

        var votes = [String: Double]()
        for (style, weight) in song.styles { for (world, share) in home(of: style) { votes[world, default: 0] += share * weight * (vague.contains(style) ? 0.5 : 1) } }
        // By name of the table, never by the order of a dictionary, or a tie would change from day to day.
        guard let best = homes.map(\.world).max(by: { (votes[$0] ?? 0) + 1e-9 < votes[$1] ?? 0 }), votes[best] ?? 0 > 0 else { return "stardust" }
        return moves.first { $0.from.contains(best) && $0.tests.allSatisfy { $0.fits(song) } }?.to ?? best
    }

    private static let said = titles.map { (world: $0.world, words: list($0.words).map { " \($0) " }) }
    private static let unlikely = list(notTitles).map { " \($0)" }
    private static let vague = Set(list(broad).compactMap(StyleBook.index))
    private static let listed: [Int: String] = {
        var found = [Int: String]()
        for (world, styles) in homes { for style in list(styles) { if let id = StyleBook.index(style) { found[id] = found[id] ?? world } } }
        return found
    }()
    static func list(_ text: String) -> [String] { text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } }

    /// A style with two parents in two worlds gives half to each.
    static func home(of style: Int, depth: Int = 0) -> [String: Double] {
        if let world = listed[style] { return [world: 1] }
        let parents = StyleBook.all[style].parents.compactMap(StyleBook.index)
        guard depth < 6, !parents.isEmpty else { return [:] }
        return parents.reduce(into: [:]) { all, parent in
            for (world, share) in home(of: parent, depth: depth + 1) { all[world, default: 0] += share / Double(parents.count) }
        }
    }
}

private extension SpaceAtlas.Move.Test {
    func fits(_ song: SongNature) -> Bool {
        func plays(_ names: String) -> Bool {
            let wanted = SpaceAtlas.list(names).compactMap(StyleBook.index)
            return song.styles.contains { style, weight in weight >= 0.3 && !StyleBook.family(style).isDisjoint(with: wanted) }
        }
        func any(_ words: String, _ known: Set<String>) -> Bool { words.split(separator: " ").contains { known.contains(String($0)) } }
        return switch self {
        case .years(let span): song.year.map(span.contains) ?? false
        case .energy(let span): song.energy.map(span.contains) ?? false
        case .pace(let span): song.pace.map(span.contains) ?? false
        case .feels(let words): any(words, song.feels)
        case .sounds(let words): any(words, song.sounds)
        case .plays(let names): plays(names)
        case .isnt(let names): !plays(names)
        }
    }
}

/// What the phone knows about a song. It's about the music, never about whoever dances to it.
struct SongNature: Equatable, Sendable {
    var title = "", artist = ""
    /// Numbers of the StyleBook, the most exact ones only, and how much each is worth.
    var styles = [Int: Double]()
    var year: Int?
    var energy: Double?, pace: Double?
    var feels = Set<String>(), sounds = Set<String>()

    /// Knows nothing.
    init() {}

    init(_ track: Track, facts: SongFacts?, ear: CatalogueEar) {
        (title, artist) = (track.title, track.artist)
        (year, energy, pace) = (facts?.year ?? track.releaseYear, facts?.energy?.value, facts?.pace?.value)
        (feels, sounds) = (Set(facts?.feels.map(\.name) ?? []), Set(facts?.sounds.map(\.name) ?? []))
        var known = [Int: Double]()
        for label in facts?.genres ?? [] { if let id = StyleBook.index(label.name) { known[id] = label.source == .artist ? 0.35 : 0.8 } }
        for (id, style) in StyleBook.all.enumerated() {
            let worth = switch ear.styleEvidence(for: track, in: style) { case .recording: 1.0; case .release: 0.7; case .artist: 0.35; default: 0.0 }
            if worth > known[id] ?? 0 { known[id] = worth }
        }
        // Somebody who says “hard rock” has also said “rock”.
        styles = known.filter { id, worth in !known.contains { $0.key != id && $0.value >= worth && StyleBook.family($0.key).contains(id) } }
    }

    /// How lively it is, 0 to 1, for as long as nobody has heard much of it. Nil when nobody can say.
    var liveliness: Float? {
        if let energy { return Float(energy) }
        let traits = styles.filter { $0.value >= 0.35 }.flatMap { StyleBook.all[$0.key].traits }
        let push = traits.reduce(0.0) { sum, trait in
            switch trait.kind { case .intense: sum + trait.strength; case .fast: sum + trait.strength / 2; case .gentle: sum - trait.strength; case .slow: sum - trait.strength / 2; default: sum }
        }
        return push == 0 ? nil : Float(min(0.9, max(0.2, 0.55 + push * 0.35)))
    }

    /// A number of its own for every song, 0 to 1. The same one tomorrow, whichever service plays it.
    var seed: Float {
        let hash = (SongTitle.fold(artist) + "|" + SongTitle(title).base).utf8.reduce(UInt64(0xCBF29CE484222325)) { ($0 ^ UInt64($1)) &* 0x100000001B3 }
        return Float((hash ^ hash >> 29) % 9973) / 9973
    }
}
