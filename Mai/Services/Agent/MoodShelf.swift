import Foundation

/// A catalog description and a few independent ways to get there if the service
/// can't look inside playlists. Only these musical terms leave the phone.
struct MoodShelf: Sendable {
    let direction: Direction
    let query: String
    let seeds: [String]
    let language: String?
    let decade: Int?
    let currentYear: Bool
    let styles: [MusicStyle]
    private let presetMood: MoodVibe?
    var obscure: Bool { direction.occasion == "discovery" }

    private static func blend(_ first: String, _ second: String) -> String? {
        switch [first, second].sorted() {
        case ["pop", "soul"]: "soul pop"
        case ["disco", "funk"]: "disco funk"
        case ["hip hop", "jazz"]: "jazz rap"
        case ["funk", "house"]: "funky house"
        case ["jazz", "soul"]: "soul jazz"
        case ["folk", "rock"]: "folk rock"
        case ["pop", "rock"]: "pop rock"
        case ["disco", "house"]: "disco house"
        default: nil
        }
    }

    static func follows(_ direction: Direction?) -> Bool {
        guard let direction else { return false }
        return direction.hasNamedStyle || direction.era != nil || direction.origin != nil ||
            direction.sound != nil || direction.voice != nil || !direction.exclusions.isEmpty
    }

    static func request(_ text: String) -> Self? {
        guard !text.contains(" by "), let steer = Direction.understand(text) else { return nil }
        // “Play Happy” and similar unqualified titles still belong to song search.
        let words = Direction.plain(text)
        if words.first == "play", words.count == 2, steer.style == nil { return nil }
        return Self(Direction(steer))
    }

    init?(_ request: Direction) {
        var d = request
        if d.limits.rules.contains(.women), !d.qualities.contains(.female) { d.qualities.append(.female) }
        if d.limits.rules.contains(.danish), d.origin == nil {
            d.origin = "Danish"
            d.isSung = true
        }
        direction = d
        self.styles = d.bookStyles
        let preset = LocalHeuristicAgent.preset(for: d)
        presetMood = preset?.mood
        let q = Set(d.qualities)
        let anchor = d.artist.flatMap(Crate.styles(of:))?.first
        let styles = d.style?.components(separatedBy: " & ") ?? []
        let style: String?
        if styles.count == 2 {
            style = Self.blend(styles[0], styles[1]) ?? styles.joined(separator: " ")
        } else {
            style = d.style ?? anchor
        }
        let fast = !q.isDisjoint(with: [.lively, .fast, .happy])
        let soft = !q.isDisjoint(with: [.calm, .slow, .sad])
        let year = Calendar.current.component(.year, from: Date())
        currentYear = d.era == String(year)
        if let era = d.era, era.hasSuffix("s"), let start = Int(era.dropLast()) {
            decade = start < 100 ? 1900 + start : start
        } else {
            decade = nil
        }
        language = d.origin.flatMap { RecordingCheck.languages[$0] }
        let era = d.era.map { $0 + " " } ?? ""
        let genre = style ?? (d.occasion == "dancing" ? "dance" : "songs")
        let feel = q.contains(.sad) ? "sad " : soft ? "chill " : fast ? "upbeat " : ""
        let suggestion: (String, [String])
        if let style, d.artist == nil, !self.styles.isEmpty, self.styles.count == styles.count {
            // Search for the intersection. A language or era must never replace the style.
            let exact = Crate.matching(d, minimum: 1) ?? []
            let artists = self.styles.flatMap(StyleBook.artists)
            let known = Self.sounds[style]?.1 ?? []
            let hasModifiers = !q.isEmpty || d.era != nil || d.origin != nil
            // Let hand-filed specialists help a thin or hard-to-find artist list.
            // A broad parent genre still starts with its own artists.
            let specialists = exact.filter { Crate.entry(for: $0)?.styles.first == style }
            var possible = preset?.artists ?? (hasModifiers ? exact + artists + known : specialists + artists + known + exact)
            if possible.isEmpty, d.era == nil, d.origin == nil {
                possible = Crate.matching(Direction(style: d.style), minimum: 1) ?? []
            }
            if style == "solo piano" { possible = Crate.pianists + possible }
            if d.sound == "string quartet" { possible = Crate.stringQuartets + possible }
            possible += self.styles.flatMap { SongEarArtists.additional[$0.name] ?? [] }
            if let origin = d.origin {
                // A country narrows the artist search. Only the recording
                // can establish a request to hear words in that language.
                let local = self.styles.flatMap { Self.localArtists(from: origin, style: $0) }
                possible = exact + local + possible.filter { RecordingCheck.home(of: $0, includes: origin) }
                if d.isSung {
                    // Start with singers, then verify the words on each recording.
                    possible = exact.filter { Crate.entry(for: $0)?.qualities.contains(.vocal) == true } + possible
                }
            }
            if let era = d.era {
                let likely = possible.filter { name in
                    let eras = Crate.entry(for: name)?.eras ?? []
                    return eras.isEmpty || eras.contains(era)
                }
                // Era files are incomplete. Search the better leads first,
                // but an actual recording date can still prove an exception.
                let dated = likely.filter { Crate.entry(for: $0)?.eras.contains(era) == true }
                possible = dated + likely + possible
            }
            if let quality = q.first(where: { $0 == .male || $0 == .female }) {
                possible = possible.filter { Crate.entry(for: $0)?.has(quality) == true }
            }
            var seen = Set<String>()
            seeds = possible.filter { seen.insert(SongTitle.fold($0)).inserted }
            query = Self.description(of: d, genre: style, styles: self.styles)
            return
        } else if currentYear {
            guard style == nil, language == nil else { return nil }
            suggestion = (era + (genre == "songs" ? "hits" : genre + " hits"), ["Olivia Dean", "RAYE", "Harry Styles"])
        } else if let language {
            // Do not turn e.g. French metal into a French pop station.
            if let style, !["pop", "indie pop", "synth pop", "synthwave", "electronic", "hip hop", "rock"].contains(style) {
                return nil
            }
            if style == "hip hop" && language != "da" && language != "de" { return nil }
            if style == "rock" && language != "da" { return nil }
            switch language {
            case "da" where d.occasion == "discovery":
                suggestion = ("dansk indie", ["Guldimund", "Katinka Band", "Bisse", "Barselona"])
            case "da" where style == "synthwave" || style == "electronic" || style == "synth pop":
                suggestion = ("dansk synthpop", ["The Minds Of 99", "Nephew", "Hugorm", "Ulige Numre"])
            case "da" where decade == 1980:
                suggestion = ("danske 80er hits", ["Tøsedrengene", "TV-2", "Dodo & The Dodos", "Rocazino"])
            case "da" where style == "hip hop":
                suggestion = ("dansk rap", ["Gilli", "Tessa", "Suspekt", "Artigeardit"])
            case "da" where style == "rock":
                suggestion = ("dansk rock", ["Nephew", "The Minds Of 99", "Magtens Korridorer", "Hugorm"])
            case "da" where soft:
                suggestion = ("stille danske sange", ["Hjalmer", "Anne Linnet", "Guldimund", "Tina Dickow"])
            case "da":
                suggestion = (fast ? "glade danske sommerhits" : era + "danske sange",
                              ["Rasmus Seebach", "Thomas Helmig", "Medina", "Andreas Odbjerg", "Danser med Drenge"])
            case "sv": suggestion = ("svenska " + era + "låtar", ["Veronica Maggio", "Håkan Hellström", "Laleh", "Oskar Linnros"])
            case "no": suggestion = ("norske " + era + "sanger", ["Karpe", "Sondre Justad", "deLillos", "Gabrielle"])
            case "fr": suggestion = (era + "pop française", ["Stromae", "Angèle", "Clara Luciani", "Zaz"])
            case "de" where style == "hip hop": suggestion = ("Deutschrap", ["Marteria", "Cro", "Peter Fox", "K.I.Z"])
            case "de": suggestion = ("deutsche " + era + "Lieder", ["Nena", "Clueso", "Wir sind Helden", "AnnenMayKantereit"])
            case "es" where soft: suggestion = ("baladas tristes en español", ["Natalia Lafourcade", "Mon Laferte", "Jesse & Joy", "Sin Bandera"])
            case "es": suggestion = ("pop latino en español", ["Shakira", "Juanes", "Álvaro Soler", "Carlos Vives"])
            case "it": suggestion = ("canzoni italiane amore", ["Eros Ramazzotti", "Laura Pausini", "Lucio Dalla", "Giorgia"])
            case "en": suggestion = (feel + era + "English " + genre, ["Adele", "Stevie Wonder", "Lorde", "Michael Jackson"])
            default: suggestion = (Self.description(of: d, genre: genre, styles: self.styles), [])
            }
        } else if d.origin == "Latin" && (d.occasion == "dancing" || fast) {
            suggestion = ("fiesta latina reggaeton", ["J Balvin", "Daddy Yankee", "Don Omar", "Bad Bunny"])
        } else if d.origin != nil && style == nil {
            suggestion = (Self.description(of: d, genre: genre, styles: self.styles), [])
        } else if d.occasion == "discovery" {
            switch style {
            case "funk": suggestion = ("rare funk grooves", ["The Poets Of Rhythm", "The Sure Fire Soul Ensemble", "The Bamboos", "Orgone"])
            case "soul": suggestion = ("rare soul deep cuts", ["Thee Sacred Souls", "Penny & The Quarters", "The Altons", "Lady Wray"])
            case "electronic", "house": suggestion = ("underground electronic gems", ["K-LONE", "Dauwd", "Barker", "Leon Vynehall"])
            default: suggestion = ("indie pop deep cuts", ["Benny Sings", "Pearl & The Oysters", "Skinshape", "Mildlife", "Hether"])
            }
        } else if let decade {
            let names: [String]
            switch (decade, style) {
            case (1990, "hip hop"): names = ["A Tribe Called Quest", "Nas", "Wu-Tang Clan", "Lauryn Hill"]
            case (1980, "synth pop"): names = ["Eurythmics", "Tears for Fears", "New Order", "Bronski Beat"]
            case (1960, "soul"): names = ["Otis Redding", "Sam Cooke", "Aretha Franklin", "The Supremes"]
            case (1950, "rock and roll"), (1950, "rock"): names = ["Chuck Berry", "Little Richard", "Buddy Holly", "Elvis Presley"]
            case (1970, "disco"): names = ["Chic", "Donna Summer", "Bee Gees", "Sister Sledge"]
            case (1990, nil) where d.occasion == "dancing": names = ["Corona", "Haddaway", "SNAP!", "La Bouche"]
            case (2000, "rock"): names = ["The Strokes", "The Killers", "Franz Ferdinand", "Linkin Park"]
            case (2000, "pop"): names = ["Britney Spears", "Nelly Furtado", "Kylie Minogue", "Christina Aguilera"]
            default: return nil
            }
            suggestion = (era + genre + " hits", names)
        } else if d.artist != nil {
            switch style {
            case "synthwave" where fast: suggestion = ("fast outrun synthwave", ["Carpenter Brut", "Perturbator", "Dance With The Dead", "Power Glove"])
            case "synthwave" where soft: suggestion = ("chill synthwave", ["HOME", "College", "Timecop1983", "FM-84"])
            case "house" where soft, "disco" where soft: suggestion = ("downtempo french house", ["Air", "Sébastien Tellier", "Parcels", "Breakbot"])
            case "house", "disco": suggestion = ("funky french house", ["Justice", "Cassius", "Modjo", "Breakbot"])
            case "jazz" where !q.isDisjoint(with: [.vocal, .female]):
                suggestion = ("vocal jazz standards", ["Sarah Vaughan", "Ella Fitzgerald", "Billie Holiday", "Nina Simone"])
            case "soul" where q.contains(.new): suggestion = ("modern soul", ["Leon Bridges", "Cleo Sol", "Durand Jones", "Michael Kiwanuka"])
            case "soul" where fast: suggestion = ("upbeat motown soul", ["Stevie Wonder", "The Temptations", "The Supremes", "Jackie Wilson"])
            default: return nil
            }
        } else if let style, let sound = Self.sounds[style] {
            suggestion = sound
        } else if style == "piano" && (soft || q.contains(.instrumental) || d.occasion != nil) {
            suggestion = ("peaceful solo piano", ["Ólafur Arnalds", "Yiruma", "Ludovico Einaudi", "Joep Beving"])
        } else if (style == "electronic" || style == "synth pop") && q.contains(.dark) {
            suggestion = ("dark synthwave", ["Kavinsky", "Perturbator", "Gesaffelstein", "Lorn"])
        } else if style == nil {
            switch d.occasion {
            case "cooking": suggestion = ("feel good cooking funk", ["Jungle", "Parcels", "Stevie Wonder", "Bill Withers"])
            case "the gym": suggestion = ("aggressive workout metal", ["Rage Against The Machine", "System Of A Down", "Slipknot", "Bring Me The Horizon"])
            case "running": suggestion = ("running 170 bpm", ["Sub Focus", "Pendulum", "Wilkinson", "Chase & Status"])
            case "cleaning", "the shower": suggestion = ("feel good sing along", ["ABBA", "Dua Lipa", "Whitney Houston", "Earth, Wind & Fire"])
            case "driving": suggestion = ("road trip classics", ["Fleetwood Mac", "Tom Petty and the Heartbreakers", "The Killers", "Dire Straits"])
            case "romance": suggestion = ("romantic dinner soul", ["Sade", "Al Green", "Etta James", "Marvin Gaye"])
            case "sleep": suggestion = ("peaceful ambient sleep", ["Harold Budd", "Hammock", "Stars Of The Lid", "Brian Eno"])
            case "focus" where q.isEmpty || q.contains(.instrumental) || soft, "reading" where q.isEmpty || soft:
                suggestion = ("instrumental focus", ["Tycho", "Nils Frahm", "J Dilla", "Hania Rani"])
            case nil where q.contains(.instrumental):
                suggestion = ("instrumental music", ["Nils Frahm", "Tycho", "Hania Rani", "Ólafur Arnalds"])
            case nil where q.contains(.sad): suggestion = ("rainy day sad acoustic", ["Bon Iver", "Phoebe Bridgers", "Daughter", "Sufjan Stevens"])
            case nil where q.contains(.happy): suggestion = ("feel good soul pop", ["Stevie Wonder", "Jungle", "Earth, Wind & Fire", "Parcels"])
            case nil where q.contains(.warm): suggestion = ("cozy coffee acoustic", ["Norah Jones", "Jack Johnson", "José González", "Leon Bridges"])
            default: return nil
            }
        } else {
            return nil
        }
        query = suggestion.0
        var seen = Set<String>()
        var extra = (d.origin != nil || decade != nil) ? Crate.matching(d, minimum: 1) ?? [] : []
        if let origin = d.origin, style == nil { extra += ArtistHomes.artists(from: origin, style: nil) }
        seeds = (suggestion.1 + extra).filter { seen.insert(SongTitle.fold($0)).inserted }
    }

    /// The most famous local rock artist may mostly make pop records.
    /// Favour specialists among the best-known names, keeping the top two
    /// in a narrow style where sibling filings are common. The caller
    /// removes duplicates after merging the other sources.
    private static func localArtists(from origin: String, style: MusicStyle) -> [String] {
        let local = ArtistHomes.artists(from: origin, style: style)
        guard local.count > 5, let id = StyleBook.index(style.name) else { return local }
        let family = StyleBook.family(id)
        var specialists = Set(local.prefix(24))
        for (index, other) in StyleBook.all.enumerated() {
            let otherFamily = StyleBook.family(index)
            guard !family.contains(index), !otherFamily.contains(id),
                  other.parents.isEmpty || !family.isDisjoint(with: otherFamily) else { continue }
            specialists.subtract(ArtistHomes.artists(from: origin, style: other))
            if specialists.isEmpty { return local }
        }
        let favourites = style.parents.isEmpty ? [] : Array(local.prefix(2))
        return favourites + local.prefix(24).filter(specialists.contains) + local
    }

    private static func description(of direction: Direction, genre: String, styles: [MusicStyle]) -> String {
        let q = Set(direction.qualities)
        let usualVoice = styles.flatMap(\.traits).first { $0.kind == .instrumental && $0.strength >= 0.6 }
        let languages = ["Danish": "på dansk", "Swedish": "på svenska", "Norwegian": "på norsk",
                         "Spanish": "en español", "French": "en français", "German": "auf deutsch",
                         "Italian": "in italiano", "English": "in English"]
        var terms = [direction.era].compactMap { $0 }
        if let origin = direction.origin, !direction.isSung || languages[origin] == nil { terms.append(origin) }
        if direction.sound == "string quartet" { return (terms + ["string quartets"]).joined(separator: " ") }
        if direction.sound == "guitar riffs" { terms.append("classic") }
        if genre == "lo-fi" && direction.voice != .vocal {
            terms.append("lofi")
            if direction.occasion == "focus" { terms.append("study beats") }
        }
        if direction.exclusions.contains(.screaming) { return (terms + [genre, "without screaming"]).joined(separator: " ") }
        if genre == "chillhop", q.isEmpty { return (terms + [genre, "music"]).joined(separator: " ") }
        if let voice = direction.voice {
            if (voice != .vocal || direction.origin == nil) && !genre.hasPrefix(voice.rawValue + " ") {
                terms.append(voice.rawValue)
            }
        } else if !genre.hasPrefix("instrumental ") && (usualVoice != nil || direction.exclusions.contains(.rapping)) {
            terms.append("instrumental")
        }
        if q.contains(.old) { terms.append("classic") }
        if q.contains(.new) { terms.append("modern") }
        if direction.occasion == "discovery" { terms.append("deep cuts") }
        for quality in direction.qualities {
            switch quality {
            case .calm: terms.append("chill")
            case .lively: terms.append("upbeat")
            case .old, .new, .instrumental, .vocal: break
            default: terms.append(quality.rawValue)
            }
        }
        if direction.exclusions.contains(.ballads) { terms.append("high energy") }
        if genre != "lo-fi" || direction.voice == .vocal { terms.append(genre) }
        if let sound = direction.sound, !(sound == "guitar" && q.contains(.acoustic)) { terms.append(sound) }
        if direction.isSung, let language = direction.origin.flatMap({ languages[$0] }) { terms.append(language) }
        if direction.era != nil && terms.count == 2 { terms.append("classics") }
        if terms == ["vocal", "jazz"] { terms.append("standards") }
        if terms.count == 1 { return Self.sounds[genre]?.0 ?? genre + " classics" }
        return terms.joined(separator: " ")
    }

    private static let sounds: [String: (String, [String])] = [
        "soul pop": ("soul pop", ["Amy Winehouse", "Olivia Dean", "Alicia Keys", "Joss Stone"]),
        "jazz rap": ("jazz rap", ["A Tribe Called Quest", "Digable Planets", "Guru", "Nujabes"]),
        "disco funk": ("disco funk", ["Chic", "Kool & The Gang", "Sister Sledge", "Earth, Wind & Fire"]),
        "funky house": ("funky house", ["Purple Disco Machine", "The Shapeshifters", "Junior Jack", "Armand Van Helden"]),
        "folk rock": ("folk rock", ["Simon & Garfunkel", "Crosby, Stills & Nash", "The Byrds", "The Band"]),
        "soul jazz": ("soul jazz", ["Gregory Porter", "Nina Simone", "José James", "Donny Hathaway"]),
        "pop rock": ("pop rock", ["The Police", "Fleetwood Mac", "Paramore", "No Doubt"]),
        "pop": ("pop hits", ["Dua Lipa", "Harry Styles", "Michael Jackson", "Lorde"]),
        "rock": ("rock classics", ["Fleetwood Mac", "Arctic Monkeys", "Queen", "The Rolling Stones"]),
        "rock and roll": ("rock and roll classics", ["Chuck Berry", "Little Richard", "Elvis Presley", "Buddy Holly"]),
        "UK garage": ("uk garage classics", ["Artful Dodger", "MJ Cole", "Sweet Female Attitude", "Interplanetary Criminal"]),
        "garage": ("uk garage classics", ["Artful Dodger", "MJ Cole", "Sweet Female Attitude", "Interplanetary Criminal"]),
        "trance": ("trance classics", ["Above & Beyond", "Paul van Dyk", "ATB", "Chicane"]),
        "amapiano": ("amapiano hits", ["Tyla", "Kabza De Small", "Uncle Waffles", "Focalistic"]),
        "dub": ("dub reggae classics", ["King Tubby", "Lee \"Scratch\" Perry", "Augustus Pablo", "Scientist"]),
        "gospel": ("gospel classics", ["Mahalia Jackson", "Kirk Franklin", "The Staple Singers", "Aretha Franklin"]),
        "opera": ("opera arias", ["Luciano Pavarotti", "Maria Callas", "Andrea Bocelli", "Jessye Norman"]),
        "jùjú": ("juju music nigeria", ["King Sunny Adé", "Ebenezer Obey", "I.K. Dairo", "Sir Shina Peters"]),
        "guitar": ("instrumental acoustic guitar", ["Tommy Emmanuel", "Andy McKee", "Sungha Jung", "Antoine Dufour"]),
        "saxophone": ("saxophone jazz", ["Stan Getz", "John Coltrane", "Sonny Rollins", "Cannonball Adderley"]),
        "basslines": ("funk basslines", ["Vulfpeck", "Thundercat", "Marcus Miller", "Bootsy Collins"]),
        "whistling": ("songs with whistling", ["Peter Bjorn and John", "Foster The People", "Edward Sharpe & The Magnetic Zeros", "Flo Rida"]),
        "handclaps": ("songs with handclaps", ["Fitz and The Tantrums", "OutKast", "Pharrell Williams", "The Lumineers"])
    ]
}

extension MoodShelf {
    /// These sounds belong to recordings. An artist who once whistled isn't enough.
    private var titles: [String] {
        switch direction.style {
        case "whistling": ["Young Folks", "Pumped Up Kicks", "Home", "Whistle"]
        case "handclaps": ["HandClap", "Hey Ya!", "Happy", "Ho Hey"]
        default: []
        }
    }

    private struct Batch: Sendable {
        let index: Int
        let tracks: [Track]?
    }

    /// Suggested recordings have to earn their place like the rest. No trust
    /// in an outside source is inherited by a search result.
    func plan(in context: DJContext, tools: DJTools, reason: SetPlanReason, line: String, queue: Bool,
              suggestions: [Track] = []) async -> DJPlan {
        if let limits = context.direction?.limits, limits.active, limits != direction.limits {
            var request = direction
            request.limits = limits
            if let shelf = MoodShelf(request) {
                return await shelf.plan(in: context, tools: tools, reason: reason, line: line, queue: queue, suggestions: suggestions)
            }
        }
        var scene = context
        scene.direction = direction
        if let limits = context.direction?.limits, limits.active { scene.direction?.limits = limits }
        if let prior = context.direction, !prior.rejected.isEmpty {
            scene.direction?.rejected.merge(prior.rejected) { $0.union($1) }
        }
        scene.activeDirection = direction.text
        let count = queue ? 4 : context.songCount
        let blocked = DJCandidateRanker.BanFilter(context.taste.bannedArtists)
        let provider = context.provider
        let familiar = scene.direction?.limits.familiarity == .familiar
        let refill = reason == .refill
        let pages = (context.knowledge as? RecordShop)?.pages ?? PublicPlaylists()
        let live = direction.limits.rules.contains(.live) ? " live" : ""
        let key = query + live
        let lookInside = provider?.service.hasPublicLists != false && presetMood == nil && !familiar
        let page = lookInside ? await pages.page(for: key, refill: refill) : 0
        let suffix = ["", " essentials", " mix", " favorites", " classics", " playlist", " hits"][page]
        let main = key + (page > 0 && key.hasSuffix(suffix) ? " collection" : suffix)
        let secondary = alternative(page: page) + live
        let needsList = direction.exclusions.contains(.screaming)
        let opening = !refill && !queue && titles.isEmpty && !currentYear
        // A mood has fewer artists to its name than a style, but never just the one who answers first.
        let variety = !opening ? 0 : min(!styles.isEmpty || direction.origin != nil ? 5 : min(3, seeds.count), count)
        let order = searchOrder(context, reason: reason, page: page, blocked: blocked)
        let favourite = order.first.flatMap { index in
            (context.taste.artistLoveAffinities[seeds[index].lowercased()] ?? 0) > 0 ? index : nil
        }
        var waiting: [Batch] = []
        if lookInside && refill {
            waiting.append(Batch(index: -1, tracks: await pages.take(key)))
            waiting.append(Batch(index: -4, tracks: await pages.take(key + " #2")))
        }
        let local = familiar ? context.taste.likedTracks + context.taste.recentTracks + direction.limits.recent : []
        if !suggestions.isEmpty || !local.isEmpty { waiting.append(Batch(index: -3, tracks: suggestions + local)) }

        // Review the actual admitted recordings, not raw hit counts. Keep one
        // deadline across all searches. Each source is issued at most once.
        var candidates = [CandidateTrack](), playlists = Set<String>(), seen = Set<String>()
        var ranked = RankedSetResult(tracks: [], discoveryTrackIDs: [])
        let languages = language == nil ? nil : RecordingCheck.TitleLanguages()
        var failed = false
        func review(exhausted: Bool) async {
            let start = candidates.count
            for batch in waiting.sorted(by: { $0.index < $1.index }) {
                guard let tracks = batch.tracks else { failed = true; continue }
                for (position, track) in tracks.enumerated() {
                    guard track.id != context.currentTrack?.id, !blocked.matches(track),
                          let hit = candidate(track, from: batch.index, position: position, context: context) else { continue }
                    if batch.index == -1 || batch.index == -4 { playlists.insert(track.id) }
                    let name = styles.isEmpty ? SongTitle(track.title).base : track.id
                    if !name.isEmpty, seen.insert(name).inserted { candidates.append(hit) }
                }
            }
            waiting.removeAll(keepingCapacity: true)
            if let ear = context.knowledge as? any SongEar, let style = styles.first {
                let songs = candidates.dropFirst(start).map(\.track).filter { $0.provider.allowsLearning }
                if !songs.isEmpty, !Task.isCancelled {
                    await ear.learn(about: songs, for: style, within: .milliseconds(100))
                }
            }
            ranked = DJCandidateRanker.rankAndMix(candidates: candidates, context: scene, reason: reason,
                                                   targetCount: count, playlistIDs: playlists, seedArtists: seeds,
                                                   exhausted: exhausted, languages: languages)
        }
        var lists = [PublicPlaylists.Request]()
        defer { if Task.isCancelled { for request in lists { request.cancel() } } }
        let answered = await withTaskGroup(of: Event.self, returning: Bool.self) { group in
            defer { group.cancelAll() }
            var active = 0, artists = 0, cursor = 0
            func searchList(_ terms: String, index: Int) {
                let request = PublicPlaylists.Request(terms, key: index == -1 ? key : key + " #2", in: pages, tools: tools)
                lists.append(request)
                active += 1
                group.addTask { .answer(Batch(index: index, tracks: await request.answer())) }
            }
            func searchArtists(_ number: Int) {
                for index in order.dropFirst(cursor).prefix(number) {
                    let text = (titles.isEmpty ? seeds[index] : titles[index] + " " + seeds[index]) + live
                    cursor += 1
                    active += 1
                    artists += 1
                    // A plain opener needs one or two of the best cuts per
                    // artist. Save the deeper searches for refills and dates.
                    let limit = refill || decade != nil ? 12 : (opening && direction.isPlain ? 5 : 8)
                    group.addTask { .answer(Batch(index: index, tracks: try? await tools.searchCatalog(text, limit))) }
                }
            }
            if currentYear && !familiar {
                active += 1
                group.addTask { .answer(Batch(index: -2, tracks: try? await tools.fetchNewReleases(15))) }
            } else if !familiar && !needsList {
                // A public list can be slow. It never takes an artist's place.
                // Decades reject many undated releases and reissues. Start
                // one spare search so a single miss needn't cost a full wave.
                let spare = variety == 5 && decade != nil && direction.origin == nil
                searchArtists(spare ? 6 : max(4, variety))
            }
            // On a shared connection an unused playlist can hold up the
            // next artist. Give a well-stocked style a head start unless
            // the list is needed to corroborate a recording constraint.
            let specificList = needsList || direction.isSung || (decade != nil && direction.origin != nil)
            var listPending = lookInside && opening && artists >= 5 && favourite == nil && !specificList
                && direction.exclusions.isEmpty && direction.voice == nil && direction.sound == nil
                && decade == nil && !styles.isEmpty
            if lookInside && !listPending { searchList(main, index: -1) }
            if opening && specificList && lookInside && secondary != main { searchList(secondary, index: -4) }
            guard active > 0 else { await review(exhausted: true); return true }

            let ceiling = refill ? 1_350 : !titles.isEmpty ? 2_100 : 4_000
            group.addTask {
                try? await Task.sleep(for: .milliseconds(ceiling))
                return .deadline
            }
            let reviewAfter = refill ? 850 : 1_200
            group.addTask {
                try? await Task.sleep(for: .milliseconds(reviewAfter))
                return .review
            }
            // Return a playable opening while slow lists finish in the shop.
            // If nothing qualifies, keep the full budget for the only source.
            if opening {
                group.addTask {
                    try? await Task.sleep(for: .milliseconds(2_000))
                    return .start
                }
            }
            let spare = max(0, artists - 5)
            var expanded = false, pastReview = false, startWhenReady = false
            var awaitFavourite = opening && artists > 0 && favourite != nil
            var hasOtherSongs = waiting.contains { $0.tracks?.isEmpty == false }
            while let event = await group.next(), !Task.isCancelled {
                switch event {
                case .deadline:
                    await review(exhausted: true)
                    return false
                case .review:
                    pastReview = true
                case .start:
                    startWhenReady = true
                case .answer(let batch):
                    active -= 1
                    if batch.index >= 0 { artists -= 1 }
                    if batch.index == favourite { awaitFavourite = false }
                    if batch.index < 0 && batch.tracks?.isEmpty == false { hasOtherSongs = true }
                    waiting.append(batch)
                    // Give equally fast artists (including favourites) a fair
                    // shot. Once the target time passes, use each new answer.
                    if !pastReview && (awaitFavourite || (batch.index >= 0 && artists > spare)) { continue }
                }
                // Until the fifth artist or a playlist answers, the first
                // wave alone cannot make five leads. Avoid scoring it afresh
                // on each of four concurrent arrivals.
                if !startWhenReady && variety == 5 && !expanded && artists > spare && !hasOtherSongs {
                    if listPending {
                        listPending = false
                        searchList(main, index: -1)
                    }
                    continue
                }
                let exhausted = active == 0 && expanded
                if !waiting.isEmpty { await review(exhausted: exhausted) }
                let leads = Set(ranked.tracks.map(\.leadKey)).count
                if ranked.tracks.count >= count && leads >= variety { return active == 0 }
                if startWhenReady && ranked.tracks.count >= min(count, 4) && leads >= min(variety, 3) {
                    return false
                }
                if listPending {
                    listPending = false
                    searchList(main, index: -1)
                }
                // A slow first wave is not a failed one. Only fill the gap
                // after the artist replies, rather than doubling bridge load.
                if !expanded && artists == 0 {
                    expanded = true
                    if opening && !needsList {
                        let gap = max(variety - leads, (count - ranked.tracks.count + 1) / 2)
                        if !styles.isEmpty { searchArtists(min(5, gap + 1)) }
                        if !specificList && lookInside && secondary != main &&
                            (active == 0 || language != nil || decade != nil || direction.voice != nil) {
                            searchList(secondary, index: -4)
                        }
                    }
                }
                if active == 0 {
                    if !exhausted { await review(exhausted: true) }
                    return true
                }
            }
            return false
        }
        var plan = DJPlan(tracks: ranked.tracks, spokenIntro: line, mood: presetMood ?? DJLine.mood(in: direction.text) ?? .golden,
                          updatedDirection: queue ? context.activeDirection : direction.text, discoveryTrackIDs: ranked.discoveryTrackIDs)
        plan.isShort = answered && !failed && !Task.isCancelled && ranked.tracks.count < count
        plan.isLate = !answered || failed
        return plan
    }

    private enum Event: Sendable {
        case answer(Batch), review, start, deadline
    }

    private func alternative(page: Int) -> String {
        if direction.exclusions.contains(.screaming), let style = direction.style {
            // Clean singing can share a recording with growls. Keep the
            // negative explicit on the second list as well.
            return style + " no screaming"
        }
        let suffix = ["", " mix", " classics", " playlist", " hits", " essentials", " favorites"][page]
        if direction.sound == "string quartet" { return "string quartet chamber music" + suffix }
        if let lang = language, let native = ["sv":"svensk", "da":"dansk", "no":"norsk", "fr":"français",
                                                "it":"italiano", "es":"español", "de":"deutsch"][lang] {
            return [direction.era, native, direction.style ?? "hits"].compactMap { $0 }.joined(separator: " ") + suffix
        }
        if let decade, let style = direction.style {
            return "\(decade % 100)s \(style)" + suffix
        }
        if direction.voice == .instrumental, let style = direction.style {
            if style.hasPrefix("instrumental ") { return style + (page == 0 ? " beats" : suffix) }
            return style + " instrumental" + suffix
        }
        if direction.sound != nil || direction.voice != nil { return query + (page == 0 ? " mix" : suffix) }
        return styles.count == 1 && direction.isPlain ? styles[0].name : query
    }

    private func searchOrder(_ context: DJContext, reason: SetPlanReason, page: Int,
                             blocked: DJCandidateRanker.BanFilter) -> [Int] {
        var allowed = seeds.indices.filter { !blocked.matches(seeds[$0]) }
        if direction.limits.rules.contains(.distinctArtists) {
            allowed.removeAll { direction.limits.hasPlayed(artist: seeds[$0]) }
        }
        // An artist already filed under this style may be far down its
        // list. Reserve a search for the listener's best match.
        if !styles.isEmpty, titles.isEmpty, !context.taste.artistLoveAffinities.isEmpty {
            let love = context.taste.artistLoveAffinities
            let favourite = allowed.compactMap { index -> (Int, Double)? in
                let score = love[seeds[index].lowercased()] ?? 0
                return score > 0 ? (index, score) : nil
            }.max { $0.1 < $1.1 }
            if let (index, _) = favourite {
                allowed.removeAll { $0 == index }
                allowed.insert(index, at: 0)
            }
        }
        if reason == .refill || !styles.isEmpty && reason != .autonomous {
            let history = context.recentQueueHistory.map(\.leadKey)
            let heard = Set(history)
            // Rotate past names which returned nothing last time. Put the
            // least-played leads first, preserving their source order on ties.
            if !allowed.isEmpty, reason == .refill {
                let offset = (page > 0 ? (page - 1) * 7 : history.count / 2) % allowed.count
                allowed = Array(allowed.dropFirst(offset)) + allowed.prefix(offset)
            }
            let fresh = allowed.filter { !heard.contains(SongTitle.fold(seeds[$0])) }
            let proven = allowed.filter { heard.contains(SongTitle.fold(seeds[$0])) }
            if reason == .refill && !direction.limits.rules.contains(.distinctArtists) {
                // A long directory of untried artists used to starve the
                // performers who still had several good recordings left.
                let exposure = Dictionary(grouping: history, by: { $0 }).mapValues(\.count)
                // Rotate within a band. Always choosing the least-played
                // lead retries the same empty catalogue page indefinitely.
                func band(_ index: Int) -> Int { exposure[SongTitle.fold(seeds[index]), default: 0] / 3 }
                let returning = proven.sorted { band($0) < band($1) }
                allowed = Array(fresh.prefix(2))
                allowed += returning.prefix(2)
                allowed += fresh.dropFirst(2)
                allowed += returning.dropFirst(2)
            } else {
                allowed = fresh + proven
            }
        }
        return allowed
    }

    func candidate(_ track: Track, from seed: Int, position: Int, context: DJContext) -> CandidateTrack? {
        guard (track.durationSeconds ?? 180) >= 45, !LocalHeuristicAgent.isLongFormOrMixSpam(track),
              !track.isChristmas || styles.contains(where: { $0.name == "christmas" || $0.parents.contains("christmas") }),
              !LocalHeuristicAgent.isHardUnofficialVariant(track) else { return nil }
        let artist = SongTitle.fold(track.primaryArtistNormalized)
        let fromList = seed < 0
        if seed == -1 || seed == -4, !track.provider.service.hasPublicLists { return nil }
        if !fromList {
            guard seeds.indices.contains(seed) else { return nil }
            let requested = SongTitle.fold(seeds[seed])
            let credits = SongTitle.credits(track.artist)
            guard artist == requested || Crate.credits(credits, include: [requested]) else { return nil }
            if !titles.isEmpty, SongTitle(track.title).base != SongTitle.fold(titles[seed]) { return nil }
        }
        let facts = track.provider.allowsLearning ? context.knowledge?.facts(for: track) : nil
        let year = facts?.year ?? track.releaseYear
        // A list of this year's songs always has a few older ones. Mai knows most of those.
        if currentYear, let year, year != Int(direction.era ?? "") { return nil }
        if let decade, let year, !(decade..<(decade+10)).contains(year) { return nil }
        let local = !direction.isSung && direction.origin.map { RecordingCheck.home(of: track.leadArtist, includes: $0) } == true
        if let language, let known = facts?.language, language != known && !local { return nil }
        if styles.isEmpty && (direction.origin != nil || decade != nil || !direction.exclusions.isEmpty || direction.voice == .instrumental) {
            let ear = track.provider.allowsLearning ? context.knowledge as? any SongEar : nil
            guard RecordingCheck.fit(track, title: SongTitle(track.title), facts: facts, voice: ear?.vocals(in: track), direction: direction) != nil else { return nil }
        }

        var fit = fromList ? 0.94 : 0.80
        if seed == -3 { fit = 0.65 }
        if !fromList, !titles.isEmpty { fit = 1 }
        if let language {
            if facts?.language == language || local { fit += 0.12 }
            if !local && facts?.language == nil {
                if !Self.plausible(track.title, in: language) { return nil }
            }
        }
        if let decade, year == nil {
            if !fromList, let era = direction.era, Crate.entry(for: track.leadArtist)?.eras.contains(era) != true { return nil }
            if !fromList, position >= 4 { return nil }
            fit -= decade < 1970 ? 0.04 : 0.1
        }
        if obscure {
            // Search prominence and coverage in our well-known catalog are
            // proxies. Never equate missing play counts with zero plays.
            if Crate.styles(of: track.primaryArtistNormalized) != nil { return nil }
            if !fromList && position == 0 { return nil }
            if facts?.year != nil { fit -= 0.21 }
            if fromList { fit -= 0.17 } else { fit += 0.04 }
        } else {
            fit -= 0.018 * Double(position)
        }
        let q = Set(direction.qualities)
        if direction.artist != nil, fromList {
            // A "fast" playlist can include half-time cuts. Prefer known
            // neighbours until the song itself corroborates the change.
            fit -= 0.26
        }
        let sounds = Set(facts?.sounds.map(\.name) ?? [])
        if q.contains(.instrumental), sounds.contains("vocals") { return nil }
        if q.contains(.vocal), sounds.contains("instrumental") { return nil }
        if direction.artist != nil, let pace = facts?.pace?.value, let current = context.currentTrack,
           current.provider.allowsLearning, let previous = context.knowledge?.facts(for: current)?.pace?.value {
            if q.contains(.fast), pace > previous { fit += 0.1 }
            if q.contains(.slow), pace < previous { fit += 0.1 }
        }
        return CandidateTrack(track: track, source: obscure || seed > 0 ? .discoveryBridge : .core, tasteProximity: fit)
    }

    static func plausible(_ title: String, in language: String) -> Bool {
        guard language != "en" else { return true }
        let words = Set(SongTitle(title).base.split(separator: " "))
        if language == "da", !words.isDisjoint(with: ["jeg", "du", "dig", "og", "den", "det", "mig", "min", "på", "er"]) { return true }
        return words.isDisjoint(with: ["you", "your", "we", "the", "of", "my", "love", "with", "is", "it", "let", "when", "this", "that", "im", "summer", "baby", "tonight", "coming", "dreams", "sleeping", "little", "child", "out", "only", "all", "heart"])
    }
}
