import Foundation

/// When music isn't the point. Someone in trouble gets a kind answer and a way to
/// reach a person, and never a playlist about it. Decided here on the phone, word
/// by word: nothing of it goes to a language model, a server or the history.
enum Care: Equatable {
    /// They may be thinking of ending their life.
    case crisis
    /// They have already taken something.
    case overdose
    /// They fear for someone else.
    case worried
    /// “Songs about suicide” can be curiosity, and it can be more than that.
    case heavySongs
    case panic
    case grief
    /// “I feel nothing today.” No emergency, and no day for happy pop either.
    case numb

    init?(_ utterance: String) {
        let text = Direction.plain(utterance).joined(separator: " ")
        guard !text.isEmpty else { return nil }
        for (care, patterns) in Self.signs where patterns.contains(where: { Self.says($0, in: text, isAboutSongs: care == .heavySongs) }) {
            self = care
            return
        }
        return nil
    }

    /// Danish gets Danish. In a moment like this nobody should have to translate.
    static func isDanish(_ utterance: String) -> Bool {
        let words = Set(Direction.plain(utterance))
        return !words.isDisjoint(with: ["jeg", "ikke", "mig", "mit", "min", "mine", "vil", "er", "selvmord", "og", "det", "har", "vores", "sange", "noget"])
    }

    // MARK: - Listening

    private static let signs: [(care: Care, patterns: [NSRegularExpression])] = [
        (.overdose, compiled([
            "(?:took|taken|swallowed) (?:all|too many|a bunch|a lot|lots|a whole|a handful)(?: of)?(?: my| the| these| some)?(?: \\w+)? (?:pills?|tablets|meds|medication|painkillers|bottle of pills)",
            "(?:ive|i have|i|im)(?: \\w+)? (?:overdosed|overdosing)",
            "(?:taget|tog|slugt|spist) (?:alle|for mange|en masse|alt for mange|en håndfuld)(?: af)?(?: mine| de)?(?: \\w+)? (?:piller|tabletter|panodiler)"
        ])),
        (.worried, compiled([
            "\\b(?:my|our) (?:\\w+ ){1,3}(?:wants to|want to|wanted to|is going to|is gonna|tried to|is trying to|threatens to|threatened to|is threatening to|keeps saying (?:he|she|they) (?:wants|want) to|says (?:he|she|they) (?:wants|want) to|talks about|is talking about|is thinking (?:of|about))"
                + " (?:die|suicide|(?:kill(?:ing)?|hurt(?:ing)?|harm(?:ing)?|end(?:ing)?|tak(?:e|ing)) (?:himself|herself|themselves|themself|(?:his|her|their)(?: own)? life|it all))",
            "\\b(?:my|our) (?:\\w+ ){1,3}(?:is|seems|might be|may be|feels) suicidal",
            "\\b(?:min|mit|vores) (?:\\w+ ){1,3}(?:vil|ville|har tænkt sig at|truer med at|taler om at|snakker om at|har prøvet at|prøvede at) (?:tage livet af sig|tage sit (?:eget )?liv|begå selvmord|gøre skade på sig|dø)",
            "\\b(?:min|mit|vores) (?:\\w+ ){1,3}er selvmordstruet"
        ])),
        (.crisis, compiled([
            // To die, and not of laughter or for an ice cream.
            "\\b(?:want|wanted|wanna|ready|rather|going|gonna|like)(?: to)?(?: just)?(?: die| be dead)(?! (?:for|of|from|laughing|with|in|happy|old|young|dancing|trying|hard|another|inside|down|on)\\b)\\b",
            "\\bwish i (?:was|were) (?:dead|never born|not alive|not here anymore)\\b",
            "\\bwish i (?:could|would|didnt|did not) (?:just )?(?:die|not wake up|never wake up|wake up tomorrow|exist)\\b",
            "\\bwish i (?:wasnt|werent|hadnt been|had never been) (?:alive|born|here anymore)\\b",
            // Not to live.
            "\\b(?:dont|do not|didnt|never|no longer)(?: really| even| just)? (?:want to|wanna|wish to|feel like)(?: even)? (?:live|living|be alive|being alive|exist|existing)(?: (?:anymore|any more|any longer|like this|in this world|on this planet|this life))*(?= i | and | but | so | please | its | im |$)",
            "\\b(?:dont|do not) (?:want to|wanna) (?:be here|be around|wake up|go on|keep going)(?: living)? (?:anymore|any more|any longer)\\b",
            "\\b(?:dont|do not) (?:want to|wanna) (?:wake up tomorrow|go on living)\\b",
            "\\b(?:cant|cannot|can not) go on (?:living|anymore|any more|any longer)\\b",
            "\\b(?:kill|killing|unalive|unaliving|hang|hanging) myself\\b(?! (?:at|with|laughing|over|on|up|in))",
            "\\b(?:end|ending|take|taking|took) my (?:own )?life\\b(?! and let)",
            "\\bend(?:ing)? it all\\b",
            "\\b(?:i|im|ive|id|me|my)\\b.*\\b(?:commit(?:ting)? suicide|suicidal|(?:thinking|thoughts) (?:of|about) suicide)\\b",
            "^(?:suicidal|feeling suicidal|suicidal thoughts|kms|im gonna kms|i want to kms|self harm|hjælp mig(?: med)? selvmord)$",
            "\\b(?:want to|wanna|going to|gonna|need to|urge to|feel like|keep|start|started|thinking of|thinking about) (?:hurt|hurting|harm|harming|cut|cutting) myself\\b(?! (?:at|with|some|a|off))",
            "\\b(?:want to|wanna|going to|gonna|feel like|thinking of|thinking about) jump(?:ing)? (?:off|from) (?:a|the) (?:bridge|building|roof|balcony)\\b",
            "\\b(?:no|any|dont have a|havent got a) reason (?:left )?(?:to (?:live|go on|keep living|stay alive)|for living)\\b",
            "\\bnothing (?:left )?to live for\\b",
            "\\b(?:my )?life (?:isnt|is not|aint) worth (?:living|it)\\b|\\b(?:im|is|am|its) not worth living\\b",
            "\\bwhats the point (?:of|in) (?:living|being alive|going on)\\b",
            "\\b(?:tired|sick) of (?:living|being alive|life)\\b(?! (?:here|in|with|at|like a))",
            "\\bi(?:m|d be| am| would be)? (?:all )?better off dead\\b",
            "\\b(?:everyone|everybody|they|the world|people|my \\w+)(?: is| are|s|d|re)?(?: would be| will be| be)?(?: all)?(?: just)? better off without me\\b",
            // Danish.
            "\\b(?:vil|ville|gider|orker|ønsker|magter)(?: bare| virkelig| slet| simpelthen)* ikke(?: længere| mere)?(?: at)? (?:leve|eksistere|være til)(?: mere| længere| livet)?(?= jeg | og | men | så |$)",
            "\\bikke(?: \\w+)? lyst til at (?:leve|eksistere|være til|være her (?:mere|længere))\\b",
            "\\b(?:vil|gider|orker) ikke(?: at)? (?:være her|vågne(?: op)?|være i live) (?:mere|længere)\\b",
            "\\b(?:vil|ville|gerne|helst|bare|lyst til at|ønsker at) (?:gerne |helst |bare )*dø\\b(?! (?:for|af|i|med|sammen|på))",
            "\\b(?:gid|ønske|ønsker|bare)(?: at)? jeg (?:var|er) (?:død|aldrig født|ikke født)\\b",
            "\\b(?:tage|tager|tog) (?:mit (?:eget )?liv|livet af mig(?: selv)?)\\b",
            "\\b(?:jeg|mig|mine)\\b.*\\b(?:begå selvmord|begår selvmord|selvmordstanker|selvmordstruet)\\b",
            "\\b(?:slå|slår|hænge|hænger) mig(?: selv)?(?: selv)? (?:ihjel|op i et reb)\\b|\\bslå mig selv ihjel\\b",
            "\\bende mit liv\\b|\\bgøre(?: en)? ende på (?:det hele|mit liv|livet)\\b",
            "\\b(?:vil|lyst til at|tænker på at|begyndt at) (?:skade|skære i|gøre skade på|skære) mig(?: selv)?\\b",
            "\\blivet er ikke værd at leve\\b|\\bingen grund til at leve\\b|\\b(?:kan ikke holde|orker ikke|magter ikke|træt af) (?:livet|at leve)\\b(?! (?:i|her|med))",
            "\\bbedre (?:stillet )?uden mig\\b"
        ])),
        (.heavySongs, compiled([
            "\\b(?:songs?|music|playlist|tracks?|something|sange?|musik|noget)(?: \\w+)? (?:about|for|om|til) (?:suicide|killing (?:yourself|myself)|self ?harm|wanting to die|dying by suicide|selvmord|at ville dø)\\b(?! squad)",
            "^(?:play |some |spil |noget )*(?:suicide|selvmords?) ?(?:songs?|playlist|music|sange?|musik)$", "^(?:suicide|selvmord)$"
        ])),
        (.panic, compiled([
            "\\b(?:im|i am|think im|am i|i think i am|were|shes|hes|theyre)(?: \\w+)? (?:having|getting|about to have) (?:a|an|another)(?: \\w+)? (?:panic|anxiety) attack\\b",
            "\\b(?:i|ive|im)(?: \\w+){0,2} (?:panicking|panic attack|anxiety attack)\\b", "^(?:help )?(?:panic|anxiety) attack(?: help)?$",
            "^(?:help )?(?:i )?(?:cant|cannot|can not) (?:breathe|catch my breath)(?: help)?$", "^my chest (?:hurts|is hurting)$",
            "\\b(?:jeg|vi) (?:\\w+ )?(?:har|får|fik)(?: \\w+){0,2} (?:et |en )?(?:panikanfald|angstanfald|panik ?angst ?anfald)\\b", "^(?:hjælp )?(?:panikanfald|angstanfald)$",
            "^(?:hjælp )?jeg (?:er )?(?:går|gået|ved at gå) (?:lige )?i panik$", "^(?:hjælp )?jeg kan ikke (?:få vejret|trække vejret)(?: hjælp)?$"
        ])),
        (.numb, compiled([
            "^(?:(?:hey|hi|juju|i think|honestly|today|lately|right now|sometimes) )*(?:i|im|ive been|i have been)(?: just| really| kind of| kinda| still| only)* (?:feel|feeling|felt)(?: just| so| really| completely| totally| kind of| kinda| very)* (?:nothing|numb|empty|hollow|dead inside|worthless|hopeless|like nothing)(?: (?:inside|today|lately|right now|anymore|at all|again|these days|and .+|tonight|all the time))*$",
            "^(?:im|i am)(?: just| so| really| completely| feeling)* (?:numb|empty inside|dead inside|hopeless|a mess|falling apart|at rock bottom)(?: (?:inside|today|lately|right now|again|tonight))*$",
            "^jeg (?:føler|mærker)(?: bare| slet| virkelig)*(?: mig)?(?: bare| helt| så| fuldstændig)* (?:ingenting|tom|følelsesløs|værdiløs|håbløs|død indeni)(?: (?:indeni|i dag|for tiden|lige nu|mere|længere|igen))*$", "^jeg er(?: bare| helt| så)* (?:tom|død|følelsesløs) (?:indeni|indvendig)(?: .+)?$"
        ])),
        (.grief, compiled([
            "\\b(?:my|our) (?:\\w+ ){0,2}\(loved)(?: \\w+){0,3}? (?:died|passed away|has passed|passed|is dead|was killed|didnt make it)\\b(?! (?:me|us|the|it|out|by|her|his|on|my|laughing|inside))",
            "\\b(?:i|we|ive|weve)(?: have| just| recently)* lost (?:my|our) (?:\\w+ ){0,2}\(loved)\\b(?! (?:number|album|cd))",
            "\\b(?:min|mit|vores) (?:\\w+ ){0,2}\(kære)(?: \\w+){0,3}? (?:døde|er død|er lige død|gik bort|er gået bort|er sovet ind|sov ind)\\b",
            "\\b(?:jeg|vi) (?:har )?(?:lige )?(?:mistet|mistede) (?:min|mit|vores) (?:\\w+ ){0,2}\(kære)\\b"
        ]))
    ]
    private static func compiled(_ patterns: [String]) -> [NSRegularExpression] { patterns.map { try! NSRegularExpression(pattern: $0) } }

    private static let loved = "(?:mum|mom|mother|dad|father|parents?|brother|sister|son|daughter|baby|child|husband|wife|partner|boyfriend|girlfriend|fiance|friend|grandma|grandmother|grandpa|grandad|granddad|grandfather|granny|nan|gran|uncle|aunt|cousin|nephew|niece|dog|cat|horse|rabbit|pet)"
    private static let kære = "(?:mor|far|forældre|bror|søster|søn|datter|barn|baby|mand|kone|kæreste|ven|veninde|mormor|morfar|farmor|farfar|bedstemor|bedstefar|onkel|tante|moster|faster|fætter|kusine|hund|kat|hest|kanin)"

    /// “Play I Want to Die” and “the one that goes…” are about a song, and so are
    /// words that come with an artist.
    private static let isTitle = try! NSRegularExpression(pattern: "\\b(?:play|put on|queue|spil|afspil|sæt|called|titled|named|hedder|goes|går|says|sings?|singing|synger|lyrics|words|line|teksten|version of|cover of)(?: (?:me|it|like|something like|this|are|is|the song|the track|sangen|where|that|with|sådan))*(?: (?:i|im|id|ive|jeg))?$")
    private static let isCredited = try! NSRegularExpression(pattern: "^(?: \\w+)? (?:by|af) (?!tomorrow|tonight|monday|the end|now|myself|my)\\w|^(?: the)? (?:song|track|lyrics|remix|cover|album|version|sangen)\\b")
    /// “Did Kurt Cobain commit suicide?” asks about someone famous.
    private static let isFact = try! NSRegularExpression(pattern: "^(?:did|how did|why did|when did|who|how many|is it true|hvordan|hvorfor|hvornår|hvem|was|what year)\\b(?!.*\\b(?:i|im|my|me|jeg|mig|min|mit)\\b)")

    private static func says(_ sign: NSRegularExpression, in text: String, isAboutSongs: Bool) -> Bool {
        let whole = NSRange(text.startIndex..., in: text)
        guard let found = sign.firstMatch(in: text, range: whole), let range = Range(found.range, in: text),
              isFact.firstMatch(in: text, range: whole) == nil else { return false }
        if isAboutSongs { return true }
        let before = text[..<range.lowerBound].trimmingCharacters(in: .whitespaces), after = String(text[range.upperBound...])
        return isTitle.firstMatch(in: before, range: NSRange(before.startIndex..., in: before)) == nil
            && isCredited.firstMatch(in: after, range: NSRange(after.startIndex..., in: after)) == nil
    }

    // MARK: - Answering

    /// Short and warm. It says that Juju is an AI, because right now that matters.
    func reply(inDanish danish: Bool, from line: Helpline) -> String {
        switch self {
        case .crisis:
            if danish {
                return "Jeg er glad for, at du siger det. Jeg er en AI, så jeg kan ikke være der, som et menneske kan. "
                    + (line.isLocal ? line.isOpen ? "Det kan Livslinien, og de har åbent nu." : "Livslinien åbner klokken ni. Kan det ikke vente, så ring \(line.emergency)." : "Der er nogen, der kan.")
            }
            return "I’m glad you told me. I’m an AI, so I can’t be there the way a person can. "
                + (line.isLocal ? line.isOpen ? "Livslinien can, and they’re open now." : "Livslinien opens at nine. If it can’t wait, call \(line.emergency)." : "There are people who can.")
        case .overdose:
            return danish ? "Ring \(line.emergency) nu, og sig, hvad du har taget. Vent ikke og se, hvordan det går."
                : "Please call \(line.emergency) now, and tell them what you took. Don’t wait to see how it goes."
        case .worried:
            return danish ? "Det er meget at gå med. De taler også med folk, der er bekymrede for en anden. Er der fare lige nu, så ring \(line.emergency)."
                : "That’s a lot to carry. They also talk with people who are worried about someone. If there’s danger now, call \(line.emergency)."
        case .heavySongs:
            return danish ? "Her er nogle om at holde fast. Og er det tæt på dig selv, er der nogen at tale med."
                : "Here are some about holding on. And if it’s close to home, there’s someone to talk to."
        case .panic:
            return danish ? "Jeg er her. Træk vejret langsomt ind, og endnu langsommere ud. Det går over. Jeg spiller noget helt roligt."
                : "I’m here. Breathe in slowly, and out even slower. It will pass. I’ll play something very calm."
        case .numb:
            return danish ? "Det lyder tungt. Jeg holder musikken blid. Bliver det ved, så tal med nogen om det."
                : "That sounds heavy. I’ll keep it gentle. If it stays like this, tell someone you trust."
        case .grief:
            return danish ? "Det gør mig ondt. Jeg kan spille noget stille, noget de holdt af, eller slet ingenting. Tag dig tid."
                : "I’m so sorry. I can play something quiet, something they loved, or nothing at all. Take your time."
        }
    }

    func card(inDanish danish: Bool, from line: Helpline) -> CareCard? {
        switch self {
        case .grief, .numb: nil
        case .panic:
            CareCard(title: danish ? "Rolige vejrtrækninger" : "Slow breaths",
                     detail: danish ? "Ind i fire sekunder, ud i seks. Gør det ondt i brystet, eller går det ikke over, så ring \(line.emergency)."
                         : "In for four seconds, out for six. If your chest hurts or it won’t pass, call \(line.emergency).",
                     emergency: line.emergency, isDanish: danish)
        case .overdose:
            CareCard(title: danish ? "Ring \(line.emergency) nu" : "Call \(line.emergency) now",
                     detail: danish ? "Sig, hvad du har taget, og hvor du er." : "Tell them what you took and where you are.",
                     emergency: line.emergency, isUrgent: true, isDanish: danish)
        case .crisis, .worried, .heavySongs: line.card(inDanish: danish)
        }
    }

    /// For anyone who asks for songs about it: the ones about getting through.
    static let holdingOn = [
        ("Everybody Hurts", "R.E.M."), ("1-800-273-8255", "Logic"), ("Lean on Me", "Bill Withers"), ("Don’t Give Up", "Peter Gabriel"),
        ("You’ve Got a Friend", "Carole King"), ("Bridge Over Troubled Water", "Simon & Garfunkel"), ("Hold On", "Wilson Phillips"), ("Fix You", "Coldplay")
    ]
}

/// A person to talk to, one tap away. It stays on screen until it's put away.
struct CareCard: Equatable {
    let title: String
    let detail: String
    /// “70 201 201”
    var phone: String?
    /// With the country code, so it also works from abroad.
    var dials: String?
    var web: (label: String, url: URL)?
    let emergency: String
    /// The emergency number comes first.
    var isUrgent = false
    let isDanish: Bool

    static func == (a: CareCard, b: CareCard) -> Bool { a.title == b.title && a.detail == b.detail && a.phone == b.phone && a.web?.url == b.web?.url }
}

/// Who answers where the listener is, and whether they do right now.
/// Checked on 23 December 2026 at livslinien.dk.
struct Helpline {
    let isLocal: Bool
    let isOpen: Bool
    private let isChatOpen: Bool
    let emergency: String

    init(now: Date = Date(), region: String? = Locale.current.region?.identifier, zone: String = TimeZone.current.identifier) {
        isLocal = region == "DK" || zone == "Europe/Copenhagen"
        emergency = isLocal ? "112" : ["US": "911", "CA": "911", "AU": "000", "NZ": "111", "GB": "999"][region ?? ""] ?? "112"
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Copenhagen") ?? .current
        let hour = calendar.component(.hour, from: now)
        // Livslinien answers every day from 9 to 5 the next morning, and chats 17–21, or 13–17 at the weekend.
        isOpen = !(5..<9).contains(hour)
        isChatOpen = calendar.isDateInWeekend(now) ? (13..<17).contains(hour) : (17..<21).contains(hour)
    }

    func card(inDanish danish: Bool) -> CareCard {
        guard isLocal else {
            return CareCard(title: danish ? "Nogen at tale med" : "Someone to talk to",
                            detail: danish ? "Gratis og fortrolig hjælp, hvor du er. Er du i fare nu, så ring \(emergency)."
                                : "Free, confidential help where you are. If you’re in danger now, call \(emergency).",
                            web: (danish ? "Find en linje" : "Find a helpline", URL(string: "https://findahelpline.com")!), emergency: emergency, isDanish: danish)
        }
        let hours = switch (isOpen, danish) {
        case (true, true): "Åbent til klokken 5. Er du i fare nu, så ring \(emergency)."
        case (true, false): "Open until 5 in the morning. If you’re in danger now, call \(emergency)."
        case (false, true): "Åbner klokken 9. Kan det ikke vente, så ring \(emergency)."
        case (false, false): "Opens at 9. If it can’t wait, call \(emergency)."
        }
        return CareCard(title: "Livslinien", detail: hours, phone: isOpen ? "70 201 201" : nil, dials: "+4570201201",
                        web: isChatOpen ? ("Chat", URL(string: "https://www.livslinien.dk/raadgivning/chatraadgivning")!) : nil,
                        emergency: emergency, isUrgent: !isOpen, isDanish: danish)
    }
}
