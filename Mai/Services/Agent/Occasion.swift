import Foundation

/// Moments people describe at length, and what others have called their playlists for
/// them. “My boss is coming over” is a dinner party, and “white noise for the baby”
/// isn't a song at all.
struct Occasion: Equatable {
    /// Playlist names to try, the best first. Only these leave the phone.
    let lists: [String]
    /// What Juju calls it.
    let label: String
    /// Rain may go on for an hour.
    var isSound = false
    var isForKids = false
    /// Everybody sings, so the words come up.
    var showsLyrics = false
    /// What Juju says, when there's more to it than the name.
    var line: String?
    /// The first two lists in turns.
    var alternates = false

    /// Without a list about dinosaurs, it's songs for kids, and Juju says so.
    func label(for list: String) -> String { ["disney songs", "danske børnesange"].contains(list) ? "songs for kids" : label }

    private init(_ label: String, _ lists: [String], isSound: Bool = false, isForKids: Bool = false, showsLyrics: Bool = false) {
        (self.label, self.lists, self.isSound, self.isForKids, self.showsLyrics) = (label, lists, isSound, isForKids, showsLyrics)
    }

    init?(_ utterance: String, on date: Date = Date()) {
        let words = Direction.plain(utterance), text = words.joined(separator: " ")
        // “White Noise by Disclosure” is a song.
        guard !words.isEmpty, words.count <= 24, Set(words).isDisjoint(with: ["by", "called", "titled", "hedder", "album", "remix"]) else { return nil }
        func says(_ pattern: String) -> Bool { text.range(of: "\\b(?:" + pattern + ")(?![\\p{L}\\p{N}])", options: .regularExpression) != nil }
        // “Rockin' Around the Christmas Tree” is a song. A shorter title, such as “Birthday”, may well be the occasion.
        if words.count > 4, NamedMusic.isKnownTitle(utterance), !NamedMusic.isWishFirst(words.dropFirst().joined(separator: " ")) { return nil }
        let isDanish = !Set(words).isDisjoint(with: Self.danish) || text.contains(where: { "æøå".contains($0) })

        for (pattern, label, lists) in Self.sounds where says(pattern) {
            self.init(label, lists, isSound: true)
            return
        }
        if let kids = Self.forKids(text, words, isDanish: isDanish) { self = kids; return }
        if says(Self.pets), says("alone|lonely|scared|afraid|frightened|anxious|nervous|stressed|calm|relax|sleep|fireworks?|thunder|alene|ensom|bange|nervøs|urolig|slappe af|berolige|ro|sove|fyrværkeri|torden")
            || text.range(of: "^(?:(?:play|put on|find|spil|sæt|i need|some|something|noget|music|musik|songs|sange|calming|relaxing|rolig) )+(?:for|to|til) (?:\\w+ )?(?:\\w+ )?\(Self.pet)$", options: .regularExpression) != nil {
            // Bowman et al. 2017: heart rates in a shelter were calmest with these two.
            let isDog = says("dogs?|dog ?gy|puppy|puppies|hund(?:en|e|ene)?|hvalp(?:en|e|ene)?")
            self.init(isDog ? "soft rock and reggae" : "something calm for company", isDog ? ["soft rock", "reggae"] : ["calm songs"])
            if isDog { (line, alternates) = ("Soft rock and reggae, then. One study found that calms dogs a little better than the rest.", true) }
            return
        }
        // “90s party”, “80er fest”: people make those by the dozen.
        if let match = text.wholeMatch(of: /(?:(?:play|put on|give me|we want|lets have|i want|spil|sæt|vi skal have|some|a|an|noget|en|musik til en|music for a|music for an) )*(?:19|20)?([0-9]0)(?:s|er|erne|ernes) (?:themed |dance )?(?:party|disco|club|fest|temafest)(?: music| songs| hits| bangers| musik| hits)?(?: please| tak)?/) {
            let decade = String(match.output.1), isNew = ["00", "10", "20"].contains(decade)
            self.init(isNew ? "a 20\(decade)s party" : decade == "80" ? "an 80s party" : "a \(decade)s party", isDanish ? ["\(decade)er fest", "\(decade)s party"] : isNew ? ["20\(decade)s party", Years.hits(of: 2000 + (Int(decade) ?? 0))] : ["\(decade)s party", "\(decade)s hits"])
            return
        }
        for (pattern, label, lists) in Self.moments where says(pattern) {
            // The first list that fits the language they asked in.
            self.init(label, isDanish ? lists.danish + lists.english : lists.english + lists.danish, showsLyrics: label == Self.singing)
            return
        }
        // On its own it says everything. “90s Danish pop for a party” says more than that.
        let core = words.drop { Self.asking.contains($0) }.reversed().drop { Self.asking.contains($0) }.reversed().joined(separator: " ")
        for (pattern, label, lists) in Self.alone where core.range(of: "^(?:" + pattern + ")$", options: .regularExpression) != nil {
            self.init(label, isDanish ? lists.danish + lists.english : lists.english + lists.danish)
            return
        }
        // Roast pork is Sunday dinner, except in December.
        if says("flæskesteg|andesteg|brune kartofler|rødkål") {
            let isChristmas = [11, 12].contains(Calendar.current.component(.month, from: date))
            self = isChristmas ? Occasion("something Christmassy", ["julemusik", "danske julesange"]) : Occasion("dinner music", ["dinner party"])
            return
        }
        return nil
    }

    private static let danish: Set<String> = ["noget", "nogle", "til", "med", "vi", "jeg", "det", "der", "en", "et", "og", "spil", "sæt", "afspil", "musik", "sange", "fest", "festen", "jul", "børn", "børnene", "min", "mit", "mine", "vores", "skal", "hvad"]
    /// What people say around the thing itself.
    private static let asking: Set<String> = [
        "play", "put", "on", "give", "me", "us", "i", "we", "want", "need", "some", "something", "a", "an", "the", "music", "songs", "for", "to", "please", "lets", "have", "start", "mix", "playlist", "vibes", "vibe", "time", "tonight", "now", "at", "while", "and", "can", "you",
        "in", "having", "good", "nice", "it", "its", "my", "our", "spil", "sæt", "på", "noget", "til", "musik", "sange", "en", "et", "lidt", "vi", "skal", "jeg", "vil", "tak", "nu", "i", "aften", "giv", "mig", "os", "at", "god"
    ]

    /// A long evening needs more than one list. These go on in the same mood when the first has run out.
    static func others(like topic: String) -> [String] { evening(topic)?.lists.filter { $0 != topic } ?? [] }

    /// What it's made of where nobody's playlists can be read: a block of each in turn.
    static func styles(for topic: String) -> [String] { evening(topic)?.styles ?? [] }

    /// Whether these words name an occasion rather than somebody or a song.
    static func isEvent(_ words: String) -> Bool { evening(words) != nil }

    /// What to search for when the Christmas lists are through.
    static let carols = ["christmas songs", "last christmas", "santa claus", "white christmas", "jingle bells", "merry christmas", "christmas time", "winter wonderland", "let it snow", "julesange", "silent night", "christmas tree", "rudolph", "jul", "christmas love"]

    /// Nobody gets married to “How Can You Mend a Broken Heart”.
    static func clashes(_ title: String, with topic: String) -> Bool {
        topic.range(of: "wedding|bryllup|anniversary", options: .regularExpression) != nil
            && title.range(of: #"(?i)\b(?:broken|heartbreak\w*|break ?up|goodbye|divorce|cheat\w*|lonely|alone|cry\w*|tears|leaving|without you|over you|hate|die|funeral|used to know|jolene|white flag|someone like you)\b"#, options: .regularExpression) != nil
    }

    private typealias Evening = (pattern: String, lists: [String], styles: [String])
    private static func evening(_ topic: String) -> Evening? {
        let words = " " + topic.lowercased() + " "
        return evenings.first { words.range(of: "\\b(?:" + $0.pattern + ")\\b", options: .regularExpression) != nil }
    }

    private static let evenings: [Evening] = [
        ("christmas|xmas|jul|julemusik|julesange", ["christmas party", "christmas songs", "christmas classics"], ["christmas"]),
        ("dansk fest|fest|festen|firmafest|sommerfest|julefrokost|fødselsdag|bryllup|konfirmation|polterabend", ["dansk fest", "fest", "danske klassikere", "danske hits", "party", "party classics", "90s party"],
         ["Danish pop", "Danish rock", "dance pop", "disco", "Danish hip hop", "eurodance"]),
        ("new years?(?: eve)?(?: party)?|nytår\\w*", ["new years eve party", "party", "party classics", "80s party", "90s party", "2000s party", "dance hits"], ["dance pop", "disco", "eurodance", "funk", "house", "synth pop"]),
        ("wedding|reception|engagement|anniversary|bridal", ["wedding party", "wedding reception", "party classics", "80s party", "90s party", "dance hits"], ["soul", "disco", "dance pop", "pop rock", "funk", "synth pop"]),
        ("kids|children|toddler|børn\\w*", ["kids disco", "kids party", "disney songs"], ["children's music"]),
        ("dinner|brunch|lunch|guests|company|middag|cocktail|wine|café|cafe|restaurant", ["dinner party", "dinner music", "dinner party jazz", "bossa nova", "soul classics", "acoustic covers"], ["vocal jazz", "bossa nova", "soul", "soft rock"]),
        ("road ?trips?|trips?|driving|drive|car|køretur|biltur|tur", ["road trip", "road trip songs", "road trip rock", "sing along songs", "classic rock", "80s hits"], ["classic rock", "pop rock", "indie rock", "new wave", "country rock"]),
        ("bbq|barbecue|garden|summer|sommer\\w*|grill\\w*", ["summer bbq", "bbq classics", "summer hits", "reggae", "party classics"], ["reggae", "funk", "soul", "pop rock", "disco"]),
        ("workout|gym|running|run|training|træning", ["workout", "workout rock", "workout hip hop", "running music", "dance hits"], ["electro house", "hard rock", "dance pop", "hip hop"]),
        ("study|studying|focus|work|working|office|arbejde", ["study beats", "focus music", "chill beats", "lofi hip hop", "calm music"], ["lo-fi", "solo piano", "ambient"]),
        ("rainy|rain|cozy|cosy|sunday|calm|relax\\w*|chill\\w*|hygge\\w*", ["rainy day", "calm songs", "acoustic", "sunday morning", "chill"], ["indie folk", "acoustic", "neo soul", "soft rock"]),
        ("part(?:y|ies)|birthday|celebration|festival|confirmation|graduation|retirement|reunion|club|bar|pub|opening|dance|dancing", ["party", "party classics", "party hits", "dance party", "80s party", "90s party", "2000s party", "dance hits"],
         ["dance pop", "disco", "funk", "eurodance", "pop rock", "house", "synth pop"])
    ]

    // MARK: - Not songs

    private static let sounds: [(pattern: String, label: String, lists: [String])] = [
        ("white noise|hvid støj", "white noise", ["white noise"]),
        ("brown noise|brun støj", "brown noise", ["brown noise"]),
        ("pink noise|lyserød støj", "pink noise", ["pink noise"]),
        ("(?:fan|vacuum|vacuum cleaner|hair ?dryer|air ?plane) (?:noise|sounds?)|støvsuger ?lyde?", "a fan", ["fan noise", "fan sounds"]),
        ("thunder ?storms?(?: sounds?)?|thunder sounds?|tordenvejr|torden ?lyde?", "a thunderstorm", ["thunderstorm sounds"]),
        ("rain ?(?:sounds?|noise|fall)|(?:sounds?|noise) of (?:the )?rain|regn ?lyde?n?|lyden? af regn(?:vejr)?", "rain", ["rain sounds"]),
        ("(?:ocean|sea|beach) (?:waves?|sounds?)|waves sounds?|sounds? of (?:the )?(?:sea|ocean|waves|beach)|(?:hav|bølge) ?(?:lyde?n?|brus)|lyden? af (?:havet|bølger(?:ne)?)", "the sea", ["ocean sounds"]),
        ("whales?(?: (?:sounds?|songs?|noises?))|hval ?(?:sang|lyde?)", "whales", ["whale sounds"]),
        ("(?:forest|nature|jungle|cricket|night|bird|birds) (?:sounds?|noises?)|bird ?song|birds singing|sounds? of (?:nature|the forest|birds)|(?:natur|skov|fugle) ?(?:lyde?|sang)", "the forest", ["forest sounds", "nature sounds"]),
        ("binaural(?: beats)?", "binaural beats", ["binaural beats"])
    ]

    // MARK: - Children

    private static let kids = "(?:kids?|children|toddlers?|little ones|preschoolers?|(?:\\w+ )?year olds?|børn|børnene|ungerne|poderne|(?:\\w+ )?årige?)"
    private static let kidsNearby = "(?:for|with|to|til|med|af) (?:\\w+ ){0,3}?\(kids)|(?:kids?|children ?s|childrens) (?:songs?|music|party|disco|dance|playlist|stuff)|børne ?(?:fødselsdag|fest|disko|sange?|musik)|(?:kids?|children|børn|børnene) (?:are|er|kommer|coming|in the|i bilen|elsker|love|loves)|year old (?:who|that) (?:loves|likes)|(?:my|our|min|mit|vores) (?:\\w+ )?(?:kid|child|son|daughter|boy|girl|niece|nephew|grandson|granddaughter|grandchild|barn|søn|datter|niece|nevø|barnebarn) (?:is|turns|turned|er|fylder|bliver)(?: \\w+)? (?:\\d{1,2}|one|two|three|four|five|six|seven|eight|nine|ten|en|to|tre|fire|fem|seks|syv|otte|ni|ti)"

    /// “My kid is turning five, play something.” The first half says for whom.
    static func isForChild(_ utterance: String) -> Bool { Occasion(utterance)?.isForKids == true }

    private static func forKids(_ text: String, _ words: [String], isDanish: Bool) -> Occasion? {
        guard text.range(of: "\\b(?:" + kidsNearby + ")(?![\\p{L}\\p{N}])", options: .regularExpression) != nil else { return nil }
        // “Something my kids won't hate” is about the grown-ups, too. And a teenager is no child.
        guard Set(words).isDisjoint(with: ["teenager", "teenagers", "teens", "teenage", "without", "uden", "asleep", "sover", "hate", "hader"]) else { return nil }
        if let age = words.enumerated().first(where: { ["year", "years", "årige", "årig", "år"].contains($0.element) && $0.offset > 0 }).flatMap({ PlayerCommand.number(words[$0.offset - 1]) }), age > 12 { return nil }
        let party = Occasion("a party for the kids", isDanish ? ["børnedisko", "børnefødselsdag", "kids disco"] : ["kids disco", "kids party"], isForKids: true)
        if let turn = words.firstIndex(where: { ["turning", "turns", "turned", "fylder", "bliver", "is", "er"].contains($0) }), turn + 1 < words.count, let age = PlayerCommand.number(words[turn + 1]) {
            guard age <= 12 else { return nil }
            if !["is", "er"].contains(words[turn]) { return party }
        }
        func says(_ pattern: String) -> Bool { text.range(of: "\\b(?:" + pattern + ")", options: .regularExpression) != nil }
        if says("christmas|xmas|santa|jul(?:e\\p{L}*)?\\b") { return Occasion("Christmas songs for kids", isDanish ? ["danske julesange", "christmas for kids"] : ["christmas for kids", "kids christmas songs"], isForKids: true) }
        if says("road ?trips?|drive|driving|car\\b|bil|bilen|køretur|bilferie|kører") { return Occasion("songs for the whole car", isDanish ? ["børnedisko", "family road trip"] : ["family road trip", "kids road trip"], isForKids: true) }
        if says("sleep|bed|bedtime|lullab|nap|sove|sover|godnat|putte|vugge|drift off") { return Occasion("lullabies", isDanish ? ["danske børnesange", "lullabies"] : ["lullabies"], isForKids: true) }
        if says("birthday|part(?:y|ies)|bangers|disco|disko|dance|dancing|danse|fødselsdag|fest|jump|hoppe|børnefødselsdag|børnefest|børnedisko|børnedisco") { return party }
        // “A six year old who loves dinosaurs”: what they love is the point.
        if let love = words.firstIndex(where: { ["loves", "likes", "love", "like", "elsker", "about", "om"].contains($0) }), love + 1 < words.count {
            let topic = words[(love + 1)...].filter { !["the", "a", "an", "all", "kids", "songs", "and", "og", "de", "den"].contains($0) }.prefix(2).joined(separator: " ")
            if topic.count > 2 {
                let one = topic.hasSuffix("s") && !topic.hasSuffix("ss") ? String(topic.dropLast()) : topic
                return Occasion("\(one) songs", ["kids \(one) songs", "\(one) songs for kids", isDanish ? "danske børnesange" : "disney songs"], isForKids: true)
            }
        }
        // “Kids songs” are what parents like to remember.
        let isSmall = says("toddlers?|bab(?:y|ies)|preschoolers?|(?:one|two|three|four|1|2|3|4) year")
        return Occasion("songs for kids", isDanish ? ["danske børnesange", "børnesange"] : isSmall ? ["toddler songs", "nursery rhymes"] : ["disney songs", "kids sing along"], isForKids: true)
    }

    private static let pet = "(?:dogs?|puppy|puppies|cats?|kittens?|pets?|hund(?:en|e|ene)?|hvalp(?:en|e|ene)?|kat(?:ten|te|tene)?|killing(?:en|er)?|kæledyr(?:et|ene)?)"
    private static let pets = "(?:my|our|the|for|min|mit|mine|vores|til) (?:\\w+ )?\(pet)"

    // MARK: - Moments

    private typealias Lists = (english: [String], danish: [String])
    private static let singing = "songs to sing along to"
    private static let company = "(?:boss|in ?laws?|parents|guests?|colleagues?|neighbou?rs?|chef|svigerforældre|svigermor|svigerfar|forældre|gæster|naboer(?:ne)?|naboen|kolleger)"

    private static let moments: [(pattern: String, label: String, lists: Lists)] = [
        ("(?:popular|hot|big|trending|hitting|number one|no 1|charting)(?: right now| now| today| these days| this week| at the moment)? in denmark|(?:populært|populær|hitter|hittet|nummer et|hot)(?: lige nu| nu| i øjeblikket)? i danmark|danish charts?|danske? hitliste[rn]?|dansk top ?\\d+",
         "what Denmark’s playing", (["danske hits", "nye danske hits"], ["danske hits", "nye danske hits"])),
        ("(?:whats|what is|whos|who is|hvad er|hvem er) (?:so )?(?:popular|hot|big|trending|viral|charting|on the charts|number one|no 1|populært|populær|hot|nummer et|oppe i tiden)(?: right now| now| today| these days| this week| at the moment| lige nu| nu| i øjeblikket| for tiden)?$|(?:whats|what is) everyone (?:playing|listening to)(?: right now| now| today| these days)?|hvad (?:hitter|lytter folk til|hører folk)(?: lige nu| nu| for tiden)?|^(?:(?:play|put on|give me|i want|lets hear|can you play|kan du spille|spil|sæt|some|the|me) )*(?:(?:popular|trending|viral) (?:songs|music|hits|tracks)(?: right now| now| today| these days)?|(?:(?:todays|current|latest|biggest|top) )+(?:hits|charts)|charts|(?:popular )?hits|top (?:40|50|100|ten|10)(?: hits| songs)?)$|^(?:(?:spil|sæt|kan du spille) )*hitlisten|(?:populære|aktuelle) (?:sange|hits)",
         "what everyone’s playing", (["charts", "top 40", "new hits"], [])),
        ("(?:songs?|music|hits|sange|musik|noget) (?:that )?(?:everyone|everybody|we all|alle|the whole room|people) (?:knows?|kender|can sing|recogni[sz]es?)|^(?:(?:play|put on|give me|spil|sæt|some|the|de|me) )*(?:best|greatest|bedste) (?:songs|hits|music|tracks|sange|hits)(?: ever(?: made)?| of all time| nogensinde)?$|(?:crowd ?pleasers?|well known (?:songs|hits)|kendte sange|sikre hits)",
         "songs everyone knows", (["classic hits", "sing along songs"], [])),
        ("(?:go|going|walk|walking|gå) on ?stage|på scenen|before (?:a|an|the|my|our|this) (?:\\w+ )?(?:match|game|fight|race|show|gig|concert|presentation|interview|exam|meeting|speech|pitch)|(?:hype|pump|psych|fire|amp) (?:me|us) up|get (?:me|us) (?:hyped|pumped|fired up)|pre ?game|jobsamtale|(?:til|før|inden) (?:min |en )?(?:eksamen|kamp|kampen|prøve)|få mig op at køre",
         "something to get you going", (["pump up songs", "walk out songs", "pump up"], [])),
        ("(?:my|our|the|some|min|mit|mine|vores) (?:\\w+ )?\(company) (?:is|are|er|kommer|coming|comes?|will be|skal) .*(?:over|round|visit|visiting|dinner|here|besøg|middag|spise|soon)|(?:min|mit|mine|vores) (?:\\w+ )?\(company) kommer|(?:dinner|evening|lunch|brunch|middag|aften|frokost) (?:with|for|med|til) (?:my|our|the|some|min|mit|mine|vores) (?:\\w+ )?\(company)|(?:people|friends|guests|company|gæster|venner) (?:are |is )?(?:coming over|coming round|on their way|på besøg|på vej)|having (?:people|friends|guests) (?:over|round)|får gæster",
         "music for company", (["dinner party"], [])),
        ("bar ?b ?(?:e|q)cues?|bbq|cook ?out|grill(?:aften|fest|en|mad)?|grille", "a barbecue", (["summer bbq", "bbq classics"], ["grill", "dansk sommer"])),
        ("karaoke(?! version)|sing ?alongs?|fælles ?sang|syng med|skråle ?sange?|skråle", singing, (["sing along songs", "sing along"], ["danske klassikere", "dansk fest"])),
        ("lullab(?:y|ies)|bedtime songs?|godnat ?sange?|vuggeviser?|putte ?sange?|sove ?sange?", "lullabies", (["lullabies"], ["danske børnesange"])),
        ("new ?years?(?! day| resolution)(?: eve)?(?: party)?|nytårs?(?: ?aften| ?fest)?", "New Year’s Eve", (["new years eve party", "new years eve"], ["nytårsaften", "nytårsfest"])),
        ("(?:danse?|dans|gå|synge|sange) (?:rundt )?om (?:jule)?træet|juletræsfest", "songs for around the tree", (["dans om juletræet"], ["dans om juletræet"])),
        ("juleaften(?:sdag)?|julemiddag|julemad(?:en)?|gløgg|æbleskiver|pakkeleg|julegaver(?:ne)?|pynte (?:op|træet|juletræet|til jul)|risalamande|julestemning|julehygge", "something Christmassy", (["christmas party"], ["julemusik", "danske julesange"])),
        ("christmas (?:dinner|eve|morning|tree|lunch)|(?:wrap|wrapping)(?: \\w+)? (?:presents|gifts)|mulled wine|decorating the tree", "something Christmassy", (["christmas dinner", "christmas party"], [])),
        ("melodi ?grand ?prix|dansk mgp", "Melodi Grand Prix", (["dansk mgp"], ["dansk mgp", "mgp"])),
        ("(?:late )?(?:night|midnight) (?:drive|driving)|(?:drive|driving)(?: home)?(?: late)? (?:at|by|through the) night|(?:køre|køretur|køring) om natten|natkørsel", "a night drive", (["night drive", "late night drive"], [])),
        ("(?:hot |yin |morning |power )?yoga|vinyasa|pilates", "yoga", (["yoga flow", "yoga"], [])),
        ("last dance", "the last dance", (["last dance", "wedding last dance"], [])),
        ("date night|(?:on|have|got|for) a date|første date|på date", "date night", (["date night"], []))
    ]

    /// Only when it's all they said.
    private static let alone: [(pattern: String, label: String, lists: Lists)] = [
        ("sex|sexy|sexy ?time|sensual|love ?making|making love|make love|getting (?:laid|it on|frisky|intimate)|get (?:laid|it on|frisky|intimate)|(?:the )?bedroom|netflix and chill|have sex|sex med .+|baby ?making|sexet(?: stemning)?|sensuelt?|fræk(?:t|ke)?(?: stemning)?|elskov|dyrke sex|elske",
         "slow jams", (["slow jams", "sexy r b"], [])),
        ("party|house party|a party|the party|(?:birthday|graduation|retirement|confirmation|office|garden|staff|surprise|farewell|leaving|engagement|reunion) party|a? ?birthday|fødselsdag(?:sfest)?|konfirmation(?:sfest)?|firmafest|sommerfest|fest|festen|fyr op for festen|gang i (?:den|festen|dansegulvet)|festmusik|forfest|efterfest|druk", "a party", (["party"], ["dansk fest", "fest"])),
        ("(?:im |i am |jeg er )?(?:so |really |fucking |absolutely |så |virkelig )*(?:furious|angry|livid|raging|pissed off|pissed|rasende|vred|gal|hidsig)|er (?:så |virkelig )?(?:rasende|vred|hidsig)|rage|let it (?:all )?out|blow off steam|something to smash things to|angry|jeg er sur", "something to let it out", (["rage", "rage music"], [])),
        ("(?:my |our |min |mine |vores )?(?:teenagers?|teens|teenage (?:son|daughter|kids|party|girls?|boys?)|teenageren?|teenage(?:søn|datter|fest)|unge|de unge)", "teenagers", (["teen party", "teen hits", "charts"], [])),
        ("(?:(?:im|i am|were|we are|jeg er|vi er) )?(?:(?:so|very|really|still|a bit|a little|lidt|ret|så|stadig) )*hung ?over|(?:(?:have|got|ive got|har) )*(?:(?:a|the|my|such|lidt|store) )*(?:hang ?over|tømmermænd)|(?:the )?(?:day|morning) after(?: the party)?|dagen derpå|(?:a |en )?(?:lazy|slow|doven|langsom|stille) (?:sunday|saturday|morning|søndag|lørdag|morgen)(?: morning| morgen)?|sunday mornings?|søndag(?: morgen| formiddag)",
         "a slow morning", (["lazy sunday"], [])),
        ("wedding|a wedding|the wedding|bryllup|et bryllup", "a wedding", (["wedding party"], ["bryllup", "wedding party"])),
        ("(?:a |this |another |en |sådan en )?(?:rainy|grey|gray|gloomy|stormy) (?:day|days|sunday|monday|saturday|morning|afternoon|evening|night|weather)|(?:raining|pouring)(?: outside| down)?|(?:the )?rain (?:outside|on the windows?)|(?:en |sådan en )?(?:regnvejr(?:s ?dage?|s ?søndag|s ?aften)?|grå dag)|regner(?: udenfor)?",
         "a rainy day", (["rainy day", "rainy day songs"], []))
    ]
}

/// “Running at 170 bpm.” Nobody writes down how fast a song is, but every kind of music has its own speed.
enum Tempo {
    /// The same wish, with that music in it. Nil when they name some music themselves.
    static func wish(in utterance: String) -> String? {
        let text = Direction.plain(utterance).joined(separator: " ")
        guard !["how", "what", "whats", "which", "is", "hvor", "hvad", "hvilken"].contains(text.prefix { $0 != " " }), let match = text.firstMatch(of: pattern), let speed = Int(match.output.1), let style = styles.first(where: { $0.speeds.contains(speed) })?.name else { return nil }
        // Everything else they said has to make sense with it.
        let rest = text.replacingCharacters(in: match.range, with: " ")
        guard let wanted = Direction.understand(rest + " " + style).map({ Direction($0) }), wanted.style == style, wanted.artist == nil else { return nil }
        return "play " + wanted.text
    }

    nonisolated(unsafe) private static let pattern = /(?:\b(?:at|around|about|roughly|exactly|with|of|omkring|cirka|ca|på|med) )*\b([0-9]{2,3}) ?(?:bpm|beats (?:per|a) minute|slag i minuttet)\b/
    private static let styles: [(speeds: Range<Int>, name: String)] = [
        (60..<80, "trip hop"), (80..<100, "hip hop"), (100..<112, "funk"), (112..<121, "disco"), (121..<130, "house"), (130..<138, "techno"),
        (138..<146, "trance"), (146..<166, "pop punk"), (166..<184, "drum and bass"), (184..<221, "punk")
    ]
}

/// “I'm in Lisbon, play something local”: a town stands for its music.
enum Places {
    /// The same wish, with the music in it. Nil unless the place is the point.
    static func wish(in utterance: String) -> String? {
        let text = Direction.plain(utterance).joined(separator: " ")
        if let match = text.firstMatch(of: here) {
            // “Lisbon play” is one word too many.
            let name = String(match.output.1)
            if let music = towns[name] ?? name.split(separator: " ").first.flatMap({ towns[String($0)] }) { return "play " + music }
        }
        return text.firstMatch(of: from).flatMap { towns[String($0.output.1)] }.map { "play " + $0 }
    }

    nonisolated(unsafe) private static let here = /\b(?:i ?a?m|we ?a?re|jeg er|vi er|back|here|landed|holiday|ferie) (?:in|i|på) (\p{L}+(?: \p{L}+)?)\b(?=.*\b(?:local|lokalt?|here|her|fits?|passer|native|typical|typisk|something|noget)\b)/
    nonisolated(unsafe) private static let from = /^(?:(?:play|put on|spil|sæt|some|something|music|songs|sounds|noget|musik|sange|a|local|the|vibes?|lidt) )+(?:from|of|in|fra|i) (\p{L}+(?: \p{L}+)?)$/

    private static let towns: [String: String] = {
        var towns: [String: String] = [:]
        for (names, music) in [
            ("lisbon,lissabon,porto", "fado"), ("paris,marseille,lyon,nice", "French music"), ("rome,rom,milan,milano,naples,napoli,venice,venedig,florence,firenze,sicily,sicilien", "Italian music"),
            ("madrid,barcelona,malaga,mallorca,valencia", "Spanish music"), ("seville,sevilla,granada,andalusia", "flamenco"), ("berlin", "techno"), ("munich,münchen,hamburg,cologne", "German music"),
            ("vienna,wien,salzburg", "classical music"), ("london,manchester,liverpool", "British music"), ("dublin,galway", "Irish music"), ("amsterdam", "Dutch music"), ("athens,athen,crete,kreta", "Greek music"),
            ("istanbul", "Turkish music"), ("stockholm,malmö,gothenburg,göteborg", "Swedish music"), ("oslo,bergen", "Norwegian music"), ("helsinki", "Finnish music"), ("reykjavik,iceland,island", "Icelandic music"),
            ("copenhagen,københavn,aarhus,århus,odense,aalborg,skagen,bornholm", "Danish music"), ("tokyo,kyoto,osaka", "city pop"), ("seoul", "k-pop"), ("havana", "Cuban music"), ("rio,rio de,brasil", "bossa nova"),
            ("kingston,jamaica", "reggae"), ("lagos", "afrobeats"), ("buenos aires", "tango"), ("nashville", "country"), ("new orleans", "dixieland"), ("detroit", "techno"), ("chicago", "blues"), ("memphis", "soul"), ("ibiza", "house"), ("hawaii", "hawaiian music")
        ] { for name in names.split(separator: ",") { towns[String(name)] = music } }
        return towns
    }()
}
