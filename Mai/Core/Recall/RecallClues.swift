import Foundation

extension RecallQuery {
    static let labels: [String: String] = {
        var labels: [String:String] = [:]
        for style in Direction.styles where !style.heard.contains(" ") {
            labels[style.heard] = style.name.lowercased()
        }
        let groups = [
            "slow slower slowly langsom langsomme langsomt", "fast quick uptempo hurtig hurtige hurtigt",
            "calm gentle soft mellow quiet chill chilled peaceful still stille rolig rolige roligt blød bløde",
            "upbeat lively energetic bouncy intense loud heavy energisk energiske livlig livlige",
            "playful fun funky sjov sjove", "bright happy cheerful glad glade", "dark moody mørk mørke",
            "warm cozy cosy varm varme", "wistful sad melancholy melancholic trist triste sørgmodig",
            "piano keys klaver klaveret", "brass horns trumpet blæsere blæserne trompet",
            "instrumental instrumentale instrumentalt", "electronic electronics elektronisk elektroniske",
            "guitar guitars guitaren", "bass bas bassen", "acoustic unplugged akustisk akustiske",
            "vocals vocal singing vokal", "folk folkesang", "violin", "banjo", "strings strygere",
            "drums trommer", "saxophone sax saxofon", "synth synths synthy", "soul soulful",
            "live", "remix remixed", "ska", "symphony symfoni"
        ]
        for group in groups {
            let names = group.split(separator: " ").map(String.init)
            for name in names { labels[name] = names[0] }
        }
        for word in ["pop","rock","jazz","soul","funk","blues","rap","disco","opera","house","folk","hiphop","indie"] {
            for suffix in ["sang","sangen","nummer","nummeret","musik"] { labels[word + suffix] = labels[word] ?? word }
        }
        return labels
    }()

    static let filler = Set("""
        what whats which did was were called name the a an of that this it its my i we you they one song tune
        track record thing something music songs tune number sound sounded like sounds kinda kind sort or and
        for to from on in last this yesterday today earlier morning evening night afternoon day days ago week weeks
        month months year weekend played play heard hearing hear listened listening put spin spun listen playing had just
        went back came come right before after followed first next then by with title word words part once twice times
        please hey um ok okay remember remind me think maybe almost very quite really little bit pretty who how
        can could would do trying im find looking cant place had kept repeat replayed repeatedly over again row
        liked loved hearted heart gave asked requested request ask skipped skip hip hop marked at is there about know maybe
        hvad hed hedder det der den som det var vi du jeg med lidt de jeg en et nummer sang sangen nummeret
        ting lyd hørte lyttede spillede spil spille dig noget i til på af fra for om efter før kom inden lige første
        går dag nat forgårs morges morgen formiddag eftermiddag eftermiddags aften aftes aftenen sidste denne
        uge uger siden dage måned måneder år weekend weekenden kan huske finde så nu helt næsten tror vist
        nok og eller igen både gange hinanden flere hvilken hvilket hvem havde ved satte gav markeret bad
        few couple other nogle par forleden om sprang over elskede likede hjerte hjertet hed den titlen ordene teksten rigtig godt lide
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// Few people keep soul and R&B apart when they try to remember a song.
    private static let relatives: [String: [String]] = [
        "soul": ["r&b", "rnb", "rhythm and blues", "funk", "motown", "gospel"], "funk": ["soul", "disco", "r&b"], "disco": ["funk", "house", "dance"],
        "electronic": ["house", "techno", "trance", "synth", "electro", "ambient", "drum and bass", "dance"], "house": ["electronic", "techno", "dance"],
        "rock": ["punk", "metal", "grunge", "alternative", "indie"], "pop": ["dance", "disco", "r&b"], "jazz": ["swing", "bossa nova", "bebop", "blues"],
        "rap": ["hip hop", "hip-hop", "trap"], "hip hop": ["rap", "hip-hop", "trap"], "folk": ["singer-songwriter", "country", "americana"], "blues": ["soul", "rock and roll"]
    ]

    /// No label becomes a fact in the reply. Weak artist evidence can help order a shortlist.
    func affinity(_ track: Track, facts: SongFacts?) -> Double {
        var total = 0.0
        // “Punk” can be a genre, or half of Daft Punk.
        let title = Set(Self.tokens(track.title + " " + track.artist))
        for clue in clues {
            var match: Double = 0
            if title.contains(clue) { match = 0.65 }
            if let facts {
                for label in facts.genres + facts.feels + facts.sounds {
                    let name = label.name.lowercased()
                    let isSame = name == clue || name.hasSuffix(" " + clue) || Self.labels[name] == clue
                    guard isSame || Self.relatives[clue]?.contains(where: name.contains) == true else { continue }
                    let weight = min(1, max(0, label.weight)) * (isSame ? 1 : 0.5)
                    match = max(match, weight * (label.source == .artist ? 0.75 : 1))
                }
                let intensity: Double? = switch clue {
                case "slow": facts.pace.map { 1 - $0.value }
                case "fast": facts.pace?.value
                case "calm": facts.energy.map { 1 - $0.value }
                case "upbeat": facts.energy?.value
                default: nil
                }
                if let intensity { match = max(match, min(1, max(0, (intensity - 0.48) * 2))) }
            }
            total += match
        }
        return total
    }

    func matchesName(_ track: Track) -> Bool {
        guard !names.isEmpty else { return true }
        let metadata = Set(Self.tokens(track.artist + " " + track.title))
        return names.allSatisfy(metadata.contains)
    }
}
