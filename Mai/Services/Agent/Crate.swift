import Foundation

/// The records a good DJ would bring: artists by style, sound, era and origin.
/// It lets Mai answer “slower” or “something Danish” at once, without asking a
/// model that might make an artist up.
enum Crate {
    struct Entry: Sendable {
        let name: String
        let styles: [String]
        let families: Set<Int>
        let qualities: Set<Direction.Quality>
        let eras: Set<String>
        let origins: Set<String>
    }

    /// The best artists for a direction, best first. Nil when too few fit, so
    /// Mai can think harder instead of settling for something nearby.
    static func artists(for direction: Direction, atLeast minimum: Int = 3) -> [String]? {
        if let matches = matching(direction, minimum: minimum) { return matches }
        if let name = direction.style, let style = StyleBook.style(named: name) {
            let artists = StyleBook.artists(for: style)
            if artists.count >= minimum { return artists }
        }
        #if os(iOS)
        if let shelf = MoodShelf(direction), shelf.seeds.count >= minimum { return shelf.seeds }
        if direction.isPlain, let name = direction.style, let artists = LocalHeuristicAgent.artistsForMix(named: name),
           artists.count >= minimum { return artists }
        #endif
        return nil
    }

    static func matching(_ direction: Direction, minimum: Int) -> [String]? {
        var styles = direction.style?.components(separatedBy: " & ") ?? []
        var pool = entries
        if let artist = direction.artist {
            // Stay close to an artist by staying with what they are known for.
            guard let anchor = entries.first(where: { $0.name.localizedCaseInsensitiveCompare(artist) == .orderedSame }) else { return nil }
            styles = Array(anchor.styles.prefix(2))
            pool.removeAll { $0.name == anchor.name }
        }
        guard !styles.isEmpty || direction.origin != nil || direction.era != nil else { return nil }

        let ids = styles.map(StyleBook.index)
        let wanted = Set(direction.qualities)
        let ranked = pool.compactMap { entry -> (entry: Entry, score: Int)? in
            var score = 0
            if !styles.isEmpty {
                guard let match = styles.indices.first(where: { entry.plays(styles[$0], id: ids[$0]) }) else { return nil }
                score += entry.styles.first == styles[match] ? 3 : 2
                if styles.count > 1, direction.artist == nil, styles.allSatisfy(entry.plays) { score += 2 }
            }
            if let origin = direction.origin {
                guard entry.origins.contains(origin) || (["Nordic", "Scandinavian"].contains(origin) && !entry.origins.isDisjoint(with: nordic)) else { return nil }
            }
            if let era = direction.era { guard entry.eras.contains(era) else { return nil } }
            for quality in wanted {
                // Someone known for the opposite is wrong even if the rest fits.
                guard entry.qualities.isDisjoint(with: quality.rules) else { return nil }
                if entry.has(quality) { score += 2 } else if quality.isEssential { return nil }
            }
            return (entry, score)
        }
        .sorted { $0.score > $1.score }

        // Everyone near the top fits about equally well.
        guard let best = ranked.first?.score else { return nil }
        let fitting = ranked.filter { $0.score >= best - 2 && (wanted.isEmpty || wanted.contains(where: $0.entry.has)) }
        return fitting.count >= minimum ? fitting.map(\.entry.name) : nil
    }

    private static let nordic: Set<String> = ["Nordic", "Scandinavian", "Danish", "Swedish", "Norwegian", "Finnish", "Icelandic"]

    /// `Name / styles / sound, era and origin`
    private static let entries: [Entry] = """
    Chet Baker / jazz / slow calm sad male old 50s American
    Bill Evans / jazz, piano / slow calm instrumental old 60s American
    Miles Davis / jazz / slow calm instrumental old 50s 60s American
    John Coltrane / jazz / instrumental old 60s American
    Stan Getz / jazz, bossa nova / calm warm instrumental old 60s American
    Ben Webster / jazz / slow calm warm instrumental old 50s American
    Dave Brubeck / jazz / instrumental old 50s 60s American
    Art Blakey / jazz / fast lively instrumental old 50s 60s American
    Sonny Rollins / jazz / instrumental old 50s 60s
    Bud Powell / jazz, bebop / instrumental old 50s
    Modern Jazz Quartet / jazz / instrumental old 50s
    Thelonious Monk / jazz, bebop / instrumental old 50s 60s
    Charles Mingus / jazz / instrumental old 50s 60s
    Cannonball Adderley / jazz / lively happy instrumental old 60s American
    Django Reinhardt / jazz / fast lively happy acoustic instrumental old French
    Herbie Hancock / jazz, funk / lively instrumental old 60s 70s American
    Ella Fitzgerald / jazz / happy female old 50s 60s American
    Billie Holiday / jazz / slow sad female old 50s American
    Sarah Vaughan / jazz / slow warm female old 50s American
    Nina Simone / jazz, soul / dark female old 60s American
    Louis Armstrong / jazz / happy warm male old 50s 60s American
    Nat King Cole / jazz / slow calm warm male old 50s American
    Norah Jones / jazz / slow calm warm female new 2000s American
    Diana Krall / jazz / slow calm female new 90s 2000s
    Melody Gardot / jazz / slow calm female new 2000s 2010s American
    Gregory Porter / jazz, soul / warm male new 2010s American
    Laufey / jazz, pop / slow calm female new 2020s Icelandic
    Samara Joy / jazz / slow female new 2020s American
    José James / jazz, R&B / calm male new 2010s American
    Snarky Puppy / jazz, funk / fast lively instrumental new 2010s American
    Ezra Collective / jazz / fast lively happy instrumental new 2010s 2020s British
    Kamasi Washington / jazz / lively instrumental new 2010s American
    Nubya Garcia / jazz / lively instrumental new 2020s British
    GoGo Penguin / jazz / fast lively instrumental new 2010s British
    BADBADNOTGOOD / jazz, hip hop / dark instrumental new 2010s
    Yussef Dayes / jazz / lively instrumental new 2020s British
    Alfa Mist / jazz / calm dark instrumental new 2010s 2020s British
    Robert Glasper / jazz, R&B / calm new 2010s American
    Esbjörn Svensson Trio / jazz / calm instrumental 2000s Swedish
    Jan Garbarek / jazz, ambient / slow calm instrumental old 80s 90s Norwegian
    Jakob Bro / jazz, ambient / slow calm instrumental new 2010s Danish
    Caecilie Norby / jazz / calm female 90s 2000s Danish
    Sinne Eeg / jazz / slow female new 2010s Danish
    Paolo Conte / jazz / warm male old 80s Italian
    Al Green / soul / slow warm male old 70s American
    Marvin Gaye / soul / warm male old 60s 70s American
    Otis Redding / soul / slow sad male old 60s American
    Aretha Franklin / soul / lively female old 60s American
    Etta James / soul, blues / slow sad female old 60s American
    Bill Withers / soul / calm warm male old 70s American
    Stevie Wonder / soul, funk / lively happy male old 70s American
    Donny Hathaway / soul / slow sad male old 70s American
    Minnie Riperton / soul / slow calm warm female old 70s American
    Curtis Mayfield / soul, funk / lively male old 70s American
    The Supremes / soul, pop / lively happy female old 60s American
    The Temptations / soul / happy male old 60s American
    Sharon Jones & The Dap-Kings / soul, funk / lively female new 2000s 2010s American
    Charles Bradley / soul / sad male new 2010s American
    Leon Bridges / soul / slow calm warm male new 2010s American
    Michael Kiwanuka / soul / calm warm male new 2010s British
    Black Pumas / soul / lively warm male new 2010s American
    Durand Jones & The Indications / soul / warm male new 2010s American
    Cleo Sol / soul, R&B / slow calm warm female new 2020s British
    SAULT / soul, funk / lively female new 2020s British
    Lianne La Havas / soul / calm acoustic female new 2010s British
    Amy Winehouse / soul / sad female 2000s British
    Olivia Dean / soul, pop / happy warm female new 2020s British
    Khruangbin / soul, funk / calm warm instrumental new 2010s American
    Frank Ocean / R&B / slow calm sad male new 2010s American
    SZA / R&B / calm female new 2010s 2020s American
    D'Angelo / R&B, neo soul / slow warm male 90s 2000s American
    Erykah Badu / R&B, neo soul / calm warm female 90s American
    Maxwell / R&B, neo soul / slow warm male 90s American
    Jill Scott / R&B, neo soul / warm female 2000s American
    Hiatus Kaiyote / R&B, neo soul / lively female new 2010s Australian
    Daniel Caesar / R&B / slow calm male new 2010s
    Solange / R&B / calm female new 2010s American
    Anderson .Paak / R&B, funk / lively happy male new 2010s American
    Steve Lacy / R&B, indie / calm male new 2020s American
    Sade / R&B, soul / slow calm warm female old 80s 90s British
    Aaliyah / R&B / calm female 90s American
    TLC / R&B, pop / lively female 90s American
    Usher / R&B / lively male 90s 2000s American
    Destiny's Child / R&B, pop / lively female 90s 2000s American
    Kaytranada / house, R&B / lively warm electronic new 2010s
    A Tribe Called Quest / hip hop, boom bap / calm warm male old 90s American
    De La Soul / hip hop / happy male old 80s 90s American
    Gang Starr / boom bap, hip hop / male old 90s American
    Mobb Deep / boom bap, hip hop / dark male old 90s American
    Big L / boom bap, hip hop / male old 90s American
    Jeru the Damaja / boom bap, hip hop / male old 90s American
    Black Moon / boom bap, hip hop / male old 90s American
    Das EFX / boom bap, hip hop / male old 90s American
    Pete Rock & C.L. Smooth / boom bap, hip hop / male old 90s American
    KRS-One / boom bap, hip hop / male old 90s American
    Nas / hip hop, boom bap / dark male old 90s American
    The Notorious B.I.G. / hip hop / male old 90s American
    2Pac / hip hop / male old 90s American
    Wu-Tang Clan / hip hop, boom bap / dark lively male old 90s American
    OutKast / hip hop / lively happy male 90s 2000s American
    Missy Elliott / hip hop / lively female 90s 2000s American
    Lauryn Hill / hip hop, soul, R&B / warm female 90s American
    Run-D.M.C. / hip hop / lively male old 80s American
    Beastie Boys / hip hop / lively male old 80s 90s American
    Jinsang / lo-fi, instrumental hip hop / slow calm instrumental
    Idealism / lo-fi, instrumental hip hop / slow calm instrumental
    Kupla / lo-fi, instrumental hip hop / slow calm instrumental
    Tomppabeats / lo-fi, instrumental hip hop / calm instrumental
    Saib. / lo-fi, instrumental hip hop / calm instrumental
    Nymano / lo-fi, instrumental hip hop / calm instrumental
    FloFilz / lo-fi, instrumental hip hop / instrumental
    Birocratic / lo-fi, instrumental hip hop / lively instrumental
    L’Indécis / lo-fi, instrumental hip hop / lively instrumental
    Philanthrope / lo-fi, instrumental hip hop / calm instrumental
    Eevee / lo-fi, instrumental hip hop / calm instrumental
    Nujabes / hip hop, lo-fi / slow calm instrumental 2000s Japanese
    J Dilla / hip hop, lo-fi / calm warm instrumental 2000s American
    Kendrick Lamar / hip hop / lively male new 2010s 2020s American
    Tyler, The Creator / hip hop / lively male new 2010s 2020s American
    Little Simz / hip hop / female new 2010s 2020s British
    Loyle Carner / hip hop / slow calm warm male new 2010s British
    Run The Jewels / hip hop / dark lively male new 2010s American
    Isaiah Rashad / hip hop / slow calm male new 2010s American
    Benny Jamz / hip hop / male 2010s 2020s Danish
    Sivas / hip hop / male 2010s Danish
    Artigeardit / hip hop / male 2010s 2020s Danish
    Suspekt / hip hop / dark lively male 2000s 2010s Danish
    Gilli / hip hop, pop / lively male new 2010s 2020s Danish
    Tessa / hip hop / lively female new 2010s 2020s Danish
    Daft Punk / house, disco, electronic / lively happy electronic 90s 2000s French
    Frankie Knuckles / house / warm old 80s 90s American
    Larry Heard / deep house, house / slow calm warm electronic old 80s 90s American
    Kerri Chandler / deep house, house / calm warm electronic 90s American
    Moodymann / deep house, house / slow warm 90s American
    Lane 8 / melodic house, deep house, house / calm electronic new 2010s American
    Ben Böhmer / melodic house, deep house, house / calm electronic new 2010s German
    Nora En Pure / deep house, house / calm instrumental electronic new 2010s
    DJ Koze / house / calm warm electronic new 2010s German
    Disclosure / house, UK garage / lively electronic new 2010s British
    Peggy Gou / house / lively female electronic new 2010s 2020s Korean
    Folamour / house, disco / lively happy electronic new 2010s French
    Barry Can't Swim / house / happy lively electronic new 2020s British
    Fred again.. / house, electronic / lively electronic new 2020s British
    Purple Disco Machine / disco, house / lively happy electronic new 2010s 2020s German
    Kölsch / house, techno / lively instrumental electronic new 2010s Danish
    Jeff Mills / techno / fast lively dark instrumental electronic old 90s American
    Robert Hood / techno / fast dark instrumental electronic old 90s American
    Carl Craig / techno / warm calm instrumental electronic old 90s American
    Plastikman / techno / slow dark instrumental electronic old 90s
    Underworld / techno / lively male electronic 90s British
    Charlotte de Witte / techno / fast lively dark electronic new 2010s Belgian
    Amelie Lens / techno / fast lively dark electronic new 2010s Belgian
    Daniel Avery / techno / slow dark instrumental electronic new 2010s British
    Kiasmos / techno, ambient / calm instrumental electronic new 2010s Icelandic
    Jon Hopkins / techno, ambient / calm instrumental electronic new 2010s British
    Pantha du Prince / techno / calm warm instrumental electronic 2000s German
    Ben Klock / techno / dark instrumental electronic 2010s German
    Marcel Dettmann / techno / dark instrumental electronic 2010s German
    Surgeon / techno / fast dark instrumental electronic 90s British
    The Field / techno, ambient / calm warm instrumental electronic 2000s Swedish
    Rival Consoles / techno, ambient / calm instrumental electronic new 2010s British
    Trentemøller / electronic, techno / dark calm electronic 2000s Danish
    WhoMadeWho / electronic, indie / lively male electronic 2000s 2010s 2020s Danish
    Four Tet / electronic / calm instrumental electronic 2000s 2010s British
    Bonobo / electronic, ambient / calm warm electronic 2000s 2010s British
    Tycho / electronic, ambient / calm warm instrumental electronic new 2010s American
    Caribou / electronic / lively male electronic new 2010s
    Floating Points / electronic / instrumental electronic new 2010s British
    Jamie xx / electronic, house / lively electronic new 2010s 2020s British
    Moderat / electronic / dark male electronic new 2010s German
    Röyksopp / electronic / calm electronic 2000s Norwegian
    Air / electronic / slow calm warm electronic 90s 2000s French
    Justice / electronic, disco / lively electronic 2000s French
    The Chemical Brothers / electronic / fast lively electronic 90s British
    The Prodigy / electronic / fast lively aggressive dark electronic 90s British
    Boards of Canada / electronic, ambient / slow calm instrumental electronic 90s 2000s British
    Mitch Murder / synthwave / instrumental electronic
    Lazerhawk / synthwave / instrumental electronic
    Miami Nights 1984 / synthwave / instrumental electronic
    Dynatron / synthwave / instrumental electronic
    Waveshaper / synthwave / instrumental electronic
    Hotel Pools / synthwave / calm instrumental electronic
    A.L.I.S.O.N / synthwave / calm instrumental electronic
    Mega Drive / synthwave / dark instrumental electronic
    Kavinsky / synthwave, synth pop / dark electronic 2010s French
    College / synthwave / calm electronic 2010s French
    Carpenter Brut / synthwave / fast dark electronic 2010s French
    Perturbator / synthwave / fast dark electronic 2010s French
    The Midnight / synthwave, synth pop / lively electronic 2010s American
    Coldplay / rock, pop / calm male 2000s British
    Kraftwerk / electronic, synth pop / electronic old 70s 80s German
    Björk / electronic, pop / female electronic 90s 2000s Icelandic
    Massive Attack / trip hop / slow dark electronic 90s British
    Portishead / trip hop / slow dark sad female 90s British
    Morcheeba / trip hop / slow calm warm female 90s 2000s British
    Tricky / trip hop / slow dark 90s British
    Zero 7 / trip hop, electronic / slow calm warm 2000s British
    Goldie / drum and bass / fast dark electronic 90s British
    LTJ Bukem / drum and bass / fast calm instrumental electronic 90s British
    Chase & Status / drum and bass / fast lively electronic new 2010s 2020s British
    Nia Archives / drum and bass / fast lively female electronic new 2020s British
    Steve Roach / ambient / slow calm instrumental electronic
    Celer / ambient / slow calm instrumental electronic
    Stars of the Lid / ambient / slow calm instrumental
    Biosphere / ambient / slow calm instrumental electronic
    Brian Eno / ambient / slow calm instrumental electronic old 70s 80s British
    Harold Budd / ambient, piano / slow calm instrumental old 80s American
    Hiroshi Yoshimura / ambient / slow calm instrumental electronic old 80s Japanese
    Stars of the Lid / drone, ambient / slow calm instrumental 2000s American
    Tim Hecker / drone, ambient / slow dark instrumental electronic 2000s 2010s
    Helios / ambient / slow calm warm instrumental new 2000s 2010s American
    Sigur Rós / post rock / slow calm male 2000s Icelandic
    George Winston / piano, solo piano / calm instrumental
    Nils Frahm / piano, ambient, classical / slow calm instrumental new 2010s German
    Ólafur Arnalds / piano, ambient, classical / slow calm sad instrumental new 2010s Icelandic
    Ludovico Einaudi / piano, classical / slow calm instrumental new 2000s 2010s Italian
    Max Richter / classical, ambient / slow calm sad instrumental new 2000s 2010s German
    Yiruma / piano, classical / slow calm instrumental 2000s Korean
    Víkingur Ólafsson / piano, classical / calm instrumental new 2010s Icelandic
    Glenn Gould / classical, piano / instrumental old 50s 80s
    Martha Argerich / classical, piano / lively instrumental old 60s
    Yo-Yo Ma / classical / calm warm instrumental 80s 90s American
    Tame Impala / indie, indie rock / warm male electronic new 2010s Australian
    Mac DeMarco / indie / slow calm warm male new 2010s
    Men I Trust / indie, dream pop / slow calm female new 2010s
    Beach House / dream pop, indie / slow calm female new 2000s 2010s American
    Alvvays / dream pop, indie pop / lively female new 2010s
    Cocteau Twins / dream pop / calm female old 80s 90s British
    Cigarettes After Sex / dream pop, indie / slow calm sad male new 2010s American
    Mazzy Star / dream pop, indie / slow calm sad female old 90s American
    Slowdive / shoegaze, dream pop / slow calm 90s British
    My Bloody Valentine / shoegaze / lively 90s Irish
    The Raveonettes / shoegaze, indie rock / dark 2000s Danish
    Phoebe Bridgers / indie, folk / slow calm sad female new 2010s American
    The National / indie rock, indie / slow sad male 2000s 2010s American
    Phoenix / indie pop, indie rock, indie / lively happy male 2000s French
    Arctic Monkeys / indie rock, rock, indie / lively male 2000s 2010s British
    The Strokes / indie rock, rock, indie / lively male 2000s American
    Franz Ferdinand / indie rock, indie / lively male 2000s British
    Yeah Yeah Yeahs / indie rock, indie / lively female 2000s American
    Wet Leg / indie rock, indie / lively happy female new 2020s British
    Fontaines D.C. / indie rock, indie, punk / dark lively male new 2020s Irish
    The Smiths / indie, indie rock / sad male old 80s British
    Pavement / indie rock, indie / male old 90s American
    Pixies / indie rock, rock / lively old 80s 90s American
    Mew / indie rock, indie / calm male 2000s Danish
    Efterklang / indie / calm male 2000s 2010s Danish
    When Saints Go Machine / indie, electronic / calm male electronic new 2010s Danish
    The Minds of 99 / indie rock, indie, rock / lively male new 2010s 2020s Danish
    Lowly / dream pop, indie / calm female new 2010s Danish
    Agnes Obel / indie, piano, folk / slow calm sad female new 2010s Danish
    Lykke Li / indie pop, indie / sad female electronic 2000s 2010s Swedish
    Peter Bjorn and John / indie pop, indie / happy male 2000s Swedish
    The Beatles / rock, pop / happy male old 60s British
    The Rolling Stones / rock / lively male old 60s 70s British
    The Doors / rock / dark male old 60s American
    Jimi Hendrix / rock, blues / lively male old 60s American
    Led Zeppelin / rock / lively male old 70s British
    Pink Floyd / rock / slow calm male old 70s British
    Fleetwood Mac / rock, pop / warm female old 70s British
    David Bowie / rock, pop / male old 70s 80s British
    Queen / rock / lively male old 70s 80s British
    Bruce Springsteen / rock / lively male old 70s 80s American
    Dire Straits / rock / calm male old 80s British
    The Cure / rock, indie / dark male old 80s British
    Joy Division / rock, punk / dark male old 70s 80s British
    Nirvana / grunge, rock / dark lively aggressive male 90s American
    Pearl Jam / grunge, rock / lively male 90s American
    Soundgarden / grunge, rock / dark lively male 90s American
    Alice in Chains / grunge, rock / slow dark male 90s American
    Radiohead / rock, indie / sad male 90s 2000s British
    Oasis / rock / lively male 90s British
    PJ Harvey / rock, indie rock / dark female 90s 2000s British
    The White Stripes / rock / lively male 2000s American
    Queens of the Stone Age / rock / lively dark male 2000s American
    Alabama Shakes / rock, soul / lively female new 2010s American
    Greta Van Fleet / rock / lively male new 2010s American
    Kashmir / rock, indie rock / sad male 2000s Danish
    D-A-D / rock / lively male 80s 90s Danish
    Måneskin / rock / lively male new 2020s Italian
    Metallica / metal / fast lively aggressive dark male old 80s 90s American
    Black Sabbath / metal, rock / slow dark male old 70s British
    Iron Maiden / metal / fast lively male old 80s British
    Deftones / metal / slow dark male 90s 2000s American
    Opeth / metal / slow calm dark male 2000s Swedish
    Gojira / metal / fast lively aggressive dark male new 2000s 2010s French
    Volbeat / metal, rock / lively male 2000s 2010s Danish
    Rammstein / metal / lively aggressive dark male 90s 2000s German
    Ramones / punk / fast lively male old 70s American
    The Clash / punk, rock / lively male old 70s British
    Green Day / punk, rock / fast lively male 90s 2000s American
    IDLES / punk / fast lively male new 2010s 2020s British
    Iceage / punk / dark lively male new 2010s Danish
    ABBA / pop, disco / lively happy female old 70s Swedish
    Michael Jackson / pop, funk / lively happy male old 80s American
    Madonna / pop / lively female old 80s 90s American
    Prince / pop, funk / lively male old 80s American
    Whitney Houston / pop, R&B / happy female old 80s 90s American
    George Michael / pop / male old 80s 90s British
    a-ha / pop, synth pop / male electronic old 80s Norwegian
    Depeche Mode / synth pop / dark male electronic old 80s 90s British
    Eurythmics / synth pop, pop / female electronic old 80s British
    New Order / synth pop, rock / lively male electronic old 80s British
    Tears for Fears / synth pop, pop / male electronic old 80s British
    Britney Spears / pop / lively female 90s 2000s American
    Spice Girls / pop / lively happy female 90s British
    Backstreet Boys / pop / male 90s American
    Aqua / pop / fast lively happy electronic 90s Danish
    Me & My / pop, eurodance / lively electronic 90s Danish
    Toy-Box / pop, bubblegum pop / lively electronic 90s Danish
    2 Unlimited / eurodance / lively electronic 90s
    Haddaway / eurodance / lively electronic 90s
    Real McCoy / eurodance / lively electronic 90s
    La Bouche / eurodance / lively electronic 90s
    Daze / pop, eurodance / lively electronic 90s Danish
    Cartoons / pop, bubblegum pop / lively electronic 90s Danish
    S.O.A.P. / pop / lively 90s Danish
    Robyn / pop, electronic / lively female electronic 2000s 2010s Swedish
    Veronica Maggio / pop / vocal female Swedish
    Molly Sandén / pop / vocal female Swedish
    Victor Leksell / pop / vocal male Swedish
    Thomas Stenström / pop / vocal male Swedish
    Myra Granberg / pop / vocal female Swedish
    Dua Lipa / pop, disco / lively happy female new 2020s British
    Carly Rae Jepsen / pop / lively happy female new 2010s
    Billie Eilish / pop / slow dark sad female new 2010s 2020s American
    Lorde / pop / dark female new 2010s
    Adele / pop, soul / slow sad female new 2010s British
    Harry Styles / pop / happy male new 2020s British
    Lukas Graham / pop, soul / male new 2010s Danish
    MØ / pop, electronic / lively female electronic new 2010s Danish
    Christopher / pop / happy male new 2010s 2020s Danish
    Medina / pop, electronic / sad female electronic 2000s 2010s Danish
    Tobias Rahim / pop / slow warm male new 2020s Danish
    Rasmus Seebach / pop / warm male 2000s 2010s Danish
    AURORA / pop, electronic / calm female electronic new 2010s Norwegian
    Sigrid / pop / lively female new 2010s Norwegian
    Stromae / pop, electronic / lively male electronic new 2010s Belgian French
    Angèle / pop / female new 2010s 2020s Belgian French
    James Brown / funk, soul / fast lively male old 60s 70s American
    Parliament / funk / lively male old 70s American
    Earth, Wind & Fire / funk, disco, soul / lively happy male old 70s American
    The Meters / funk / warm instrumental old 60s 70s American
    Jamiroquai / funk, disco / lively happy male 90s British
    Vulfpeck / funk / happy lively instrumental new 2010s American
    Cory Wong / funk / fast lively happy instrumental new 2010s 2020s American
    Jungle / funk, disco / lively happy male new 2010s 2020s British
    Parcels / disco, funk, nu disco / calm happy warm male new 2010s Australian
    Chic / disco, funk / lively happy female old 70s American
    Donna Summer / disco / lively female electronic old 70s American
    Bee Gees / disco, pop / lively happy male old 70s Australian
    Sister Sledge / disco / lively happy female old 70s American
    L'Impératrice / disco, nu disco / calm happy female new 2010s 2020s French
    Boney M. / disco / lively happy female old 70s German
    Pino D'Angiò / disco, funk / lively male old 80s Italian
    Nick Drake / folk / slow calm sad acoustic male old 70s British
    Joni Mitchell / folk / calm acoustic female old 70s
    Simon & Garfunkel / folk / calm acoustic male old 60s American
    Bob Dylan / folk, rock / acoustic male old 60s American
    Joan Baez / folk / calm acoustic female old 60s American
    Bon Iver / folk, indie / slow calm sad male new 2000s 2010s American
    Fleet Foxes / folk, indie / calm warm acoustic male new 2000s 2010s American
    Mumford & Sons / folk / lively acoustic male new 2010s British
    José González / folk, indie / slow calm acoustic male 2000s Swedish
    First Aid Kit / folk, country / warm acoustic female new 2010s Swedish
    Kings of Convenience / folk, indie / slow calm acoustic male 2000s Norwegian
    Laura Marling / folk / calm acoustic female new 2010s British
    Johnny Cash / country / dark acoustic male old 50s 60s American
    Dolly Parton / country / happy female old 70s American
    Willie Nelson / country / slow calm warm acoustic male old 70s American
    Kacey Musgraves / country / slow calm warm female new 2010s American
    Chris Stapleton / country, blues / slow male new 2010s American
    Zach Bryan / country, folk / sad acoustic male new 2020s American
    Shania Twain / country, pop / lively happy female 90s
    B.B. King / blues / slow warm male old 60s 70s American
    Muddy Waters / blues / male old 50s 60s American
    Gary Clark Jr. / blues, rock / male new 2010s American
    Bob Marley & The Wailers / reggae / warm happy male old 70s Jamaican
    Toots & The Maytals / reggae / lively happy male old 60s 70s Jamaican
    Gregory Isaacs / reggae / slow calm warm male old 70s 80s Jamaican
    Chronixx / reggae / warm male new 2010s Jamaican
    Protoje / reggae / calm male new 2010s Jamaican
    Koffee / reggae / happy lively female new 2010s 2020s Jamaican
    King Tubby / dub, reggae / slow calm instrumental old 70s Jamaican
    Lee "Scratch" Perry / dub, reggae / slow warm old 70s Jamaican
    Burna Boy / afrobeats / lively male new 2010s 2020s Nigerian African
    Wizkid / afrobeats / calm warm male new 2010s 2020s Nigerian African
    Tems / afrobeats, R&B / slow calm female new 2020s Nigerian African
    Rema / afrobeats / lively male new 2020s Nigerian African
    Ayra Starr / afrobeats / lively female new 2020s Nigerian African
    Fela Kuti / afrobeats, funk / lively male old 70s Nigerian African
    Ali Farka Touré / blues, folk / calm warm acoustic male 90s African
    João Gilberto / bossa nova / slow calm acoustic male old 60s Brazilian Latin
    Astrud Gilberto / bossa nova / calm warm female old 60s Brazilian Latin
    Antônio Carlos Jobim / bossa nova / calm warm old 60s Brazilian Latin
    Bebel Gilberto / bossa nova / calm warm female new 2000s Brazilian Latin
    Marcos Valle / bossa nova, funk / happy warm male old 60s 70s Brazilian Latin
    Buena Vista Social Club / salsa / warm acoustic male 90s Cuban Latin
    Celia Cruz / salsa / fast lively happy female old 70s Cuban Latin
    Héctor Lavoe / salsa / lively male old 70s Latin
    Bad Bunny / reggaeton / lively male new 2020s Latin
    KAROL G / reggaeton / lively female new 2020s Latin
    Rosalía / pop, reggaeton / female electronic new 2010s 2020s Spanish
    Manu Chao / reggae, folk / happy acoustic male 90s 2000s Spanish French
    Lucio Battisti / pop / warm male old 70s Italian
    Mina / pop / female old 60s Italian
    Lucio Dalla / pop / warm male old 70s 80s Italian
    Fred Buscaglione / jazz, pop / happy lively male old 50s Italian
    Renato Carosone / jazz, pop / happy lively male old 50s Italian
    Serge Gainsbourg / pop / calm male old 60s 70s French
    Françoise Hardy / pop / calm sad female old 60s French
    Édith Piaf / pop / sad female old 50s French
    Zaz / pop, jazz / happy lively female new 2010s French
    Mariya Takeuchi / city pop, pop / happy lively female old 80s Japanese
    Tatsuro Yamashita / city pop, pop / happy warm male old 80s Japanese
    Anri / city pop, disco / lively happy female old 80s Japanese
    Lamp / city pop, bossa nova / slow calm 2000s 2010s Japanese
    Éliane Radigue / drone / slow instrumental
    William Basinski / drone / calm instrumental
    Loscil / drone / calm instrumental
    Grandmaster Flash / old school hip hop / male
    Count Basie / big band, swing / instrumental
    Duke Ellington / big band, swing / instrumental
    Benny Goodman / swing, big band / instrumental
    Artie Shaw / swing, big band / instrumental
    E.T. Mensah / highlife / male
    Amakye Dede / highlife / male
    Daddy Lumba / highlife / male
    Emerson String Quartet / chamber music / instrumental
    Takács Quartet / chamber music / instrumental
    Hagen Quartett / chamber music / instrumental
    Tokyo String Quartet / chamber music / instrumental
    Quartetto Italiano / chamber music / instrumental
    Danish String Quartet / chamber music / instrumental
    Kronos Quartet / chamber music / instrumental
    Alban Berg Quartett / chamber music / instrumental
    Academy of Ancient Music / baroque / instrumental
    The English Concert / baroque / instrumental
    Colt Ford / country rap / male
    Bubba Sparxxx / country rap / male
    The Lacs / country rap / male
    Yotto / melodic house / lively
    Marsh / melodic house / calm
    Alisha Chinai / indian pop / female
    Lucky Ali / indian pop / male
    Falguni Pathak / indian pop / female
    Zakir Hussain / indian classical / instrumental
    Shivkumar Sharma / indian classical / instrumental
    Kishori Amonkar / indian classical / female
    M. S. Subbulakshmi / indian classical / female
    Dave Rodgers / eurobeat / lively male
    Rockabye Baby! / lullaby / calm instrumental
    Calabrese / horror punk / lively
    Blitzkid / horror punk / lively
    Black Coffee / afro house / lively
    Shimza / afro house / lively
    Caiiro / afro house / lively
    Eric Whitacre / choral / vocal
    The Sixteen / choral / vocal
    The Tallis Scholars / choral / vocal
    Masonna / noise / lively
    Melt-Banana / noise / lively
    """.split(separator: "\n").compactMap { line in
        let parts = line.components(separatedBy: " / ").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 3 else { return nil }
        let tags = parts[2].components(separatedBy: " ")
        let styles = parts[1].components(separatedBy: ", ")
        let families = Set(styles.compactMap(StyleBook.index).flatMap(StyleBook.family))
        return Entry(name: parts[0], styles: styles, families: families,
                     qualities: Set(tags.compactMap(Direction.Quality.init)), eras: Set(tags.filter { $0.hasSuffix("0s") }),
                     origins: Set(tags.filter { $0.first?.isUppercase == true }))
    }

    static let stringQuartets = entries.filter {
        $0.styles.first == "chamber music" && SongTitle.fold($0.name).contains("quartet")
    }.map(\.name)

    static var pianists: [String] {
        entries.filter { $0.styles.first == "piano" && $0.has(.instrumental) }.map(\.name)
    }

    static var women: [String] { entries.filter { $0.has(.female) }.map(\.name) }
    /// Providers sometimes include an honorific as part of the artist's credit.
    static func credits(_ names: [String], include listed: Set<String>) -> Bool {
        names.contains { name in
            if listed.contains(name) { return true }
            guard let gap = name.firstIndex(of: " "), ["pt", "pandit", "ustad", "the"].contains(String(name[..<gap])) else { return false }
            return listed.contains(String(name[name.index(after: gap)...]))
        }
    }

    static func entry(for artist: String) -> Entry? { byArtist[SongTitle.fold(artist)] }
    /// What an artist is known for, if they are in the crate.
    static func styles(of artist: String) -> [String]? { entry(for: artist)?.styles }
    private static let byArtist = Dictionary(entries.map { (SongTitle.fold($0.name), $0) }) { first, _ in first }
}

extension Crate.Entry {
    /// “Soul” covers neo soul, and “house” covers deep house.
    func plays(_ style: String) -> Bool { plays(style, id: StyleBook.index(style)) }

    func plays(_ style: String, id: Int?) -> Bool {
        if let id { return families.contains(id) }
        return styles.contains { $0 == style || $0.hasSuffix(" " + style) }
    }

    func has(_ quality: Direction.Quality) -> Bool {
        qualities.contains(quality) || (quality == .vocal && !qualities.isDisjoint(with: [.male, .female]))
            || (quality == .slow && qualities.contains(.calm)) || (quality == .lively && qualities.contains(.fast))
    }
}

private extension Direction.Quality {
    /// Things a listener notices at once when they are missing.
    var isEssential: Bool { [.instrumental, .female, .male, .vocal].contains(self) }
}
