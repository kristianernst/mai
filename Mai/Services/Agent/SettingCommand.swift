import Foundation

/// Something the stage should show because someone asked for it.
enum StageWish: Equatable {
    case dance, queue, speakers
    case lyrics(Bool)
    case page(ProfilePlace)
    case share(Track)
}

/// “Use Chirp instead”, “talk less”, “open my liked songs”: what else can be changed
/// or opened by saying it, in English and Danish.
enum SettingCommand: Equatable {
    /// Nil is the other one.
    case character(CompanionLook.Character?)
    /// Nil when it's a colour Juju doesn't have.
    case pads(CompanionLook.Pads?)
    case disc(PlayerItem.ID)
    case talks(Bool)
    case voice(DJVoice?)
    /// Nil is a service Juju can't play from.
    case source(MusicProviderKind?)
    case whichSource
    case show(StageWish)
    /// The buttons that delete ask once more, so this only leads there.
    case delete
    case share
    /// “Disconnect my music account” leads to where that is.
    case accounts

    init?(value: String) {
        let parts = value.split(separator: " ", maxSplits: 1)
        guard let action = parts.first else { return nil }
        let name = parts.count == 2 ? parts[1].lowercased() : ""
        switch action {
        case "dance": self = .show(.dance)
        case "lyrics": self = .show(.lyrics(Bool(name) ?? true))
        case "queue": self = .show(.queue)
        case "liked": self = .show(.page(.liked))
        case "played": self = .show(.page(.played))
        case "icon": self = .show(.page(.icon))
        case "profile": self = .show(.page(.mai))
        case "speakers": self = .show(.speakers)
        case "share": self = .share
        case "accounts": self = .accounts
        case "delete": self = .delete
        case "talks": guard let flag = Bool(name) else { return nil }; self = .talks(flag)
        case "source": self = .source(MusicProviderKind.choices.first { $0.service.spokenNames.contains(name) })
        case "whichSource": self = .whichSource
        case "voice": self = .voice(Self.voice(like: name))
        case "character": self = .character(name == "chirp" ? .chirp : name == "stereo" ? .stereo : nil)
        case "disc": guard let disc = Self.discs[name] else { return nil }; self = .disc(disc)
        case "pads": self = .pads(Self.colours[name])
        default: return nil
        }
    }

    init?(_ utterance: String) {
        let text = Direction.plain(utterance).joined(separator: " ")
        if Self.lyrics.matches(text) { self = .show(.lyrics(true)); return }
        if Self.noLyrics.matches(text) { self = .show(.lyrics(false)); return }
        if Self.queue.matches(text) { self = .show(.queue); return }
        if Self.liked.matches(text) { self = .show(.page(.liked)); return }
        if Self.played.matches(text) { self = .show(.page(.played)); return }
        if Self.icon.matches(text) { self = .show(.page(.icon)); return }
        if Self.profile.matches(text) { self = .show(.page(.mai)); return }
        if Self.speakers.matches(text) { self = .show(.speakers); return }
        if Self.sharing.matches(text) { self = .share; return }
        if Self.accountWords.matches(text) { self = .accounts; return }
        if Self.deleting.matches(text) { self = .delete; return }
        if Self.quiet.matches(text) { self = .talks(false); return }
        if Self.chatty.matches(text) { self = .talks(true); return }
        if Self.sourceQuestion.matches(text) { self = .whichSource; return }
        if let name = Self.namedSource.capture(text) {
            self = .source(MusicProviderKind.choices.first { $0.service.spokenNames.contains(name) })
            return
        }
        if let name = Self.namedVoice.capture(text) { self = .voice(Self.voice(like: name)); return }
        if Self.anotherVoice.matches(text) { self = .voice(nil); return }
        if let name = Self.namedCharacter.capture(text) {
            self = .character(["chirp", "bird", "fugl", "fuglen"].contains(name) ? .chirp : .stereo)
            return
        }
        if Self.otherCharacter.matches(text) { self = .character(nil); return }
        if let name = Self.namedDisc.capture(text), let disc = Self.discs[name] { self = .disc(disc); return }
        if let name = Self.namedColour.capture(text) { self = .pads(Self.colours[name]); return }
        return nil
    }

    // MARK: - Words

    private static let open = "(?:(?:show|open|see|display|bring up|pull up|go to|take me to|let me see|vis|åbn|gå til|lad mig se)(?: me| us| mig| os)?(?: (?:the|my|its|this songs|mine|min|mit))? )"
    private static let lyrics = Phrase("\(open)(?:lyrics?|words|text|subtitles|teksten|sangteksten|tekst)(?: (?:for|to|on|of|til|på) .+)?|lyrics|(?:turn on|put on|give me) (?:the )?(?:lyrics|subtitles|words)|sangtekst(?:en)?|teksten"
        + "|(?:i want to|let me|let us|can i|can we) sing along(?: .+)?|(?:må jeg|kan jeg|vi vil) (?:få (?:teksten|undertekster)(?: på)?|synge med)(?: .+)?|what are the (?:lyrics|words)(?: .+)?")
    private static let noLyrics = Phrase("(?:hide|close|remove|turn off|put away|skjul|luk|fjern|sluk)(?: for)? (?:the |its )?(?:lyrics|words|text|subtitles|teksten|sangteksten)")
    private static let queue = Phrase("\(open)(?:queue|up next|play ?list|list|køen|listen)")
    private static let liked = Phrase("\(open)(?:liked songs?|likes|loved songs|favou?rites?|hearts|hearted songs|saved songs|favoritter|yndlingssange|gemte sange|hjerter)")
    private static let played = Phrase("\(open)(?:(?:listening |play )?history|what (?:i|we) (?:played|listened to)|(?:recently )?played(?: songs)?|historik|lyttehistorik|hvad jeg har (?:hørt|spillet))"
        + "|(?:show me |list |whats |what are |what were |vis mig |vis )(?:the |my |our |de )?(?:last|latest|recent|previous|sidste|seneste) (?:\\w+ )?(?:tracks|songs|ones|sange|numre)(?: (?:i|we|you|jeg|vi|du) (?:played|heard|listened to|had on|spillede|hørte|har hørt))?|what have (?:i|we|you) (?:played|listened to|heard)(?: (?:so far|today|tonight|lately|recently))*|hvad har (?:jeg|vi|du) (?:hørt|spillet)(?: (?:i dag|i aften|på det seneste))?")
    private static let icon = Phrase("(?:(?:change|pick|choose|switch) |\(open))(?:(?:the|your|my|to|a|an|new|another|different|app) )*(?:app ?)?icons?(?: .+)?|(?:skift|vælg|vis) (?:app ?)?ikon(?:et)?")
    private static let profile = Phrase("\(open)(?:profile|settings|preferences|options|privacy|privacy settings|account|profil|indstillinger|indstillingerne)")

    private static let sharing = Phrase("(?:send|share|del)(?: (?:this|it|that|the|den|denne|det|sangen))?(?: (?:song|track|one|link|her|sang|nummer))*(?: (?:with|to|til|med) .+)?(?<!send)(?<!share)|(?:give me|copy|get) (?:the |a )?link(?: (?:to|for) (?:this|it)(?: song)?)?")
    private static let place = "(?:kitchen|living ?room|bed ?room|bath ?room|office|garden|speakers?|sonos|home ?pods?|tv|apple tv|air ?pods|head ?phones|ear ?phones|car|stereo system|køkkenet|stuen|soveværelset|badeværelset|højttaler(?:en|ne)?|hovedtelefoner(?:ne)?|bilen)"
    private static let speakers = Phrase("(?:play|send|move|put|switch|cast|stream|afspil|spil|flyt|sæt) (?:it|this|that|the music|the sound|sound|music|audio|den|det|musikken|lyden)(?: song)?(?: over)? (?:in|on|to|through|from|i|på|til|over)(?: over)? (?:(?:the|my|a|mine|min) )?(?:\\w+ )?\(place)(?: speakers?)?(?: .+)?"
        + "|(?:air ?play|cast|connect to (?:my |the |a )?(?:\\w+ )?(?:speakers?|sonos|home ?pods?|air ?pods|bluetooth|headphones|tv))(?: .+)?|(?:change|switch|choose|pick) (?:the )?(?:speakers?|output)|skift højttaler|where does the sound come out")

    private static let accountWords = Phrase("(?:disconnect|unlink|log out of|sign out of|log out|sign out|remove|switch|change|connect|link|manage)(?: (?:my|the|a|from))* (?:(?:music|spotify|youtube|youtube music|chat ?gpt|openai|streaming) )*(?:accounts?|login|service|spotify|chat ?gpt)|(?:log|frakobl|afbryd|skift|forbind)(?: (?:af|ud|min|mit|fra|til))* (?:(?:musik|spotify|youtube|chat ?gpt) ?)*(?:konto|spotify|chat ?gpt)")
    private static let deleting = Phrase("(?:delete|erase|clear|wipe|forget|remove|destroy) (?:(?:everything|all)(?: (?:of it|my data|my history|you know|that you know|you have|you saved|you remember))?|(?:all )?my (?:listening |whole |entire )?(?:history|data|likes|liked songs|account)|what you (?:know|remember|have))(?: (?:about|on) me)?"
        + "|(?:slet|glem|ryd) (?:alt(?: hvad)?(?: (?:om mig|du ved|du husker|du ved om mig))?|(?:min|hele min) (?:lytte)?historik|mine data)")

    private static let quiet = Phrase("(?:talk|speak|say|chat|comment) (?:less|a bit less|a little less)|less (?:talk|talking|chat|chatter)(?: more music)?|(?:stop|quit|no more|no|dont|do not|without)(?: (?:your|the|all|this|that|so much|any))* (?:talking|speaking|chatting|commenting|announcing|announcements?|talk|speak|comments?|commentary|chatter|chat|voice)(?: .+)?"
        + "|(?:dont|do not|stop) say(?:ing)? (?:anything|so much|things|stuff)(?: .+)?|(?:be|stay|keep) (?:quiet|silent) (?:between|while|when|during) .+|just (?:play )?(?:the )?music(?: and)? no talking|(?:can you )?just (?:type|write)(?: (?:your|the) answers?| it| back)?|you (?:talk|speak) too much"
        + "|(?:snak|tal) mindre|hold op med at (?:snakke|tale)|(?:ikke mere|ingen|uden) snak(?: .+)?|(?:lad være med at|du skal ikke) (?:snakke|tale|sige noget)(?: .+)?|sig ikke noget(?: .+)?|du (?:snakker|taler) for meget")
    private static let chatty = Phrase("(?:talk|speak|chat) (?:more|again|to me(?: again)?|between (?:the )?songs)|(?:you can|you may|start|please start) (?:talk|talking|speak|speaking)(?: again| now)?|(?:turn|switch) (?:on )?your voice(?: back)?(?: on)?|(?:tal|snak) (?:igen|mere|med mig)|du må gerne (?:tale|snakke|sige noget)(?: .+)?")

    private static let change = "(?:use|try|get|switch(?: over)? to|change(?: over)? to|go to|i want|i prefer|give me|pick|choose|show me|bring back|become|turn into|be|brug|prøv|skift til|vælg|vis mig|jeg vil have|vær)"
    private static let namedSource = Phrase("(?:(?:\(change)|play (?:from|on|with|through)|connect(?: to)?|spil fra|forbind(?: til)?)(?: (?:my|the|mit|min))? )(spotify|youtube music|youtube|apple music|tidal|deezer|sound ?cloud|amazon music|qobuz|band ?camp)(?: (?:instead|account|music|i stedet|now))*")
    private static let sourceQuestion = Phrase("where (?:is|are|does) (?:this|the music|it|the song|you)(?: song| music)? (?:playing from|come from|coming from|from|getting (?:this|the music|the songs) from)|what (?:service|source|app) is this(?: (?:from|on))?|hvor (?:kommer|spiller) (?:musikken|den|det|sangen)(?: her)? fra|which (?:service|source) (?:is this|are you using)")

    private static let names = DJVoice.allCases.map(\.rawValue).joined(separator: "|")
    private static let namedVoice = Phrase("(?:\(change)|have)(?: (?:a|an|the|your|en))* (female|male|womans|mans|woman s|man s|british|american|english|\(names)|deeper|kvindelig|mandlig|britisk|amerikansk)(?: (?:british|american|female|male))?(?:(?: (?:voice|accent|stemme))|(?<=\(names)))(?: .+)?")
    private static let anotherVoice = Phrase("(?:\(change)|change|switch)(?: (?:a|an|the|your|to|to a|en|din))* (?:(?:different|other|another|new|better|nicer|anden|ny) )?(?:voice|stemme)(?: .+)?|i (?:dont|do not) like your voice")
    /// “British” and “a man's voice” each leave a few to choose from.
    private static func voice(like words: String) -> DJVoice? {
        switch words {
        case "female", "womans", "woman s", "kvindelig": .zoey
        case "male", "mans", "man s", "mandlig": .easton
        case "deeper": .hugh
        case "british", "english", "britisk": .maeve
        case "american", "amerikansk": .juniper
        default: DJVoice(rawValue: words)
        }
    }

    private static let namedCharacter = Phrase("(?:\(change)|dance with|let me have)(?: (?:the|you|a|an))* (chirp|stereo|bird|elephant|fugl|fuglen|elefant|elefanten)(?: (?:instead|back|character|one|i stedet|tilbage|now))*")
    private static let otherCharacter = Phrase("(?:change|switch|swap)(?: to)?(?: (?:the|your|my|another|a different|a new|a))* (?:character|companion|look|figure|avatar|costume|outfit|skin|buddy|friend|mascot)(?: .+)?|(?:be|become) (?:someone|somebody|something) else|(?:skift|byt)(?: din| til en anden)? figur")

    private static let colours: [String: CompanionLook.Pads] = [
        "pink": .pink, "lyserød": .pink, "lyserøde": .pink, "orange": .tangerine, "tangerine": .tangerine, "blue": .blue, "blå": .blue,
        "green": .mint, "mint": .mint, "turquoise": .mint, "teal": .mint, "grøn": .mint, "grønne": .mint, "like the cover": .album, "like the album": .album, "match the cover": .album, "match the album": .album
    ]
    private static let namedColour = Phrase("(?:make|change|turn|paint|colou?r|dye|i want|give me|farv|gør|lav)(?: (?:your|the|my|dine|hovedtelefonerne|headphones|head phones|pads|ear pads|ears|cushions|colou?r|puder|ørepuder|hovedtelefoner|to|til|be|with|a))*"
        + " (pink|orange|tangerine|blue|green|mint|turquoise|teal|red|yellow|purple|black|white|gold|silver|grey|gray|brown|lyserøde?|blå|grønne?|røde?|gule?|lilla|sorte?|hvide?|(?:like|match) the (?:cover|album))(?: (?:headphones|head phones|pads|ears|ear pads|hovedtelefoner|please))*(?<=headphones|pads|ears|hovedtelefoner| cover| album)"
        + "|(?:make|change|turn|paint|colou?r|dye|farv|gør|lav) (?:your|the|my|dine) (?:head ?phones|ear ?phones|(?:ear )?pads|ears|cushions|hovedtelefoner|ørepuder|puder)(?: (?:to|into|be|til))? (pink|orange|tangerine|blue|green|mint|turquoise|teal|red|yellow|purple|black|white|gold|silver|grey|gray|brown|lyserøde?|blå|grønne?|røde?|gule?|lilla|sorte?|hvide?|(?:like|match) the (?:cover|album))")

    private static let discs: [String: PlayerItem.ID] = [
        "pizza": "margherita", "margherita": "margherita", "diamond": "brilliant", "diamant": "brilliant", "brilliant": "brilliant", "pool": "deep-end", "swimming pool": "deep-end", "duck": "deep-end", "rubber duck": "deep-end", "and": "deep-end",
        "hurricane": "southerly", "storm": "southerly", "orkan": "southerly", "sand": "raked", "sand garden": "raked", "zen garden": "raked", "garden": "raked", "vinyl": "long-player", "black": "long-player", "normal": "long-player", "ordinary": "long-player", "plain": "long-player"
    ]
    private static let namedDisc = Phrase("(?:put|use|show|change to|switch to|set|spin|i want|give me|læg|brug|sæt)(?: (?:on|me|back|the|a|an|my|en|et|der))* (\(discs.keys.sorted { $0.count > $1.count }.joined(separator: "|")))(?: (?:disc|disk|record|vinyl|plade|pladen))?(?: (?:behind the cover|behind the sleeve|on the (?:player|record player|turntable|platter)|as (?:the|my) (?:disc|disk|record)|bag coveret|på (?:pladespilleren|spilleren)))"
        + "|(?:put|use|show|change to|switch to|set|spin|i want|give me|læg|brug|sæt)(?: (?:on|me|back|the|a|an|my|en|et|der))* (\(discs.keys.sorted { $0.count > $1.count }.joined(separator: "|"))) (?:disc|disk|record|plade)(?: (?:on|på))?")
}
