import Foundation

/// “Happy birthday for Sofie”, “den danske nationalsang”: songs people know by what they are for.
enum Ceremony: Equatable {
    case birthday(name: String?, isDanish: Bool)
    /// Nil when they didn't say whose.
    case anthem(String?)

    init?(_ utterance: String) {
        let text = Direction.plain(utterance).joined(separator: " ")
        if let match = text.wholeMatch(of: Self.birthday) {
            self = .birthday(name: [match.output.1, match.output.2, match.output.3].compactMap(\.self).first.flatMap(Self.name), isDanish: false)
        } else if let match = text.wholeMatch(of: Self.fødselsdag) {
            self = .birthday(name: [match.output.1, match.output.2, match.output.3, match.output.4].compactMap(\.self).first.flatMap(Self.name), isDanish: true)
        } else if let match = text.wholeMatch(of: Self.anthem) {
            self = .anthem([match.output.1, match.output.2, match.output.3, match.output.4].compactMap(\.self).first.map(String.init))
        } else { return nil }
    }

    nonisolated(unsafe) private static let birthday = /(?:(?:please|can you|could you|play|sing|put on|start|give me|give us|we need|i need|me|us|the|a) )*(?:happy birthday|birthday song)(?: song)?(?: (?:to|for) (?:(?:my|our) (?:\w+ )?)?(\p{L}+))?(?: (?:who|whos|she|he|shes|hes|theyre|turning) .+)?(?: please)?|(?:its|it is|today is|today its) (?:my|our (?:\w+ )?(\p{L}+?)s|(\p{L}+?)s) birthday(?: today)?/
    nonisolated(unsafe) private static let fødselsdag = /(?:(?:kan du|vil du|spil|syng|spille|synge|sæt|afspil|vi skal have|en|den) )*fødselsdags ?sang(?:en)?(?: (?:til|for) (?:(?:min|vores|mit) (?:\w+ )?)?(\p{L}+))?(?: på)?|(?:(?:i dag er det|det er) )(?:min|vores|(\p{L}+?)s) fødselsdag(?: i dag)?|(\p{L}+) har fødselsdag(?: i dag)?|(?:tillykke|hip hurra)(?: med fødselsdagen)?(?: til)?(?: (\p{L}+))?/
    nonisolated(unsafe) private static let anthem = /(?:(?:please|can you|kan du|play|put on|spil|sæt|afspil|syng|the|den|a|an|en|some|me|give|giv|mig|any) )*(?:national anthem|nationalsang(?:en)?)(?: (?:of|for|from|af|fra|for) (?:the )?(.+?))?(?: på)?|(?:(?:please|can you|play|put on|the) )*(\p{L}+(?: \p{L}+)?) national anthem|(?:(?:kan du|spil|sæt|afspil|syng|den) )*(\p{L}+) nationalsang(?:en)?(?: på)?|(?:(?:please|can you|play|put on|the) )*anthem of (?:the )?(.+)/

    private static func name(_ word: Substring) -> String? {
        ["me", "us", "him", "her", "them", "mig", "os", "ham", "hende", "dem", "jeg", "du", "today", "everyone", "alle", "dig", "you", "someone", "nogen"].contains(word) ? nil : word.prefix(1).uppercased() + word.dropFirst()
    }

    /// What to look for, and a word the title has to have.
    var search: (words: String, title: String)? {
        switch self {
        case .birthday(_, let isDanish): isDanish ? ("fødselsdagssangen", "fødselsdag") : ("happy birthday stevie wonder", "happy birthday")
        case .anthem(nil): nil
        case .anthem(let nation?):
            Self.anthems.first { $0.names.contains(nation) }.map { ($0.search, $0.title) } ?? (nation + " national anthem", "anthem")
        }
    }

    /// Searching for “Swedish National Anthem” finds a metal band. The real ones have names of their own.
    private static let anthems: [(names: Set<String>, search: String, title: String)] = [
        (["danish", "denmark", "danske", "dansk", "danmark", "danmarks"], "der er et yndigt land", "yndigt land"),
        (["swedish", "sweden", "svenske", "svensk", "sverige", "sveriges"], "national anthem of sweden berliner philharmoniker", "gamla"),
        (["norwegian", "norway", "norske", "norsk", "norge", "norges"], "national anthem of norway berliner philharmoniker", "vi elsker"),
        (["finnish", "finland", "finske", "finsk", "finlands"], "maamme finnish national anthem", "maamme"),
        (["icelandic", "iceland", "islandske", "islandsk", "island", "islands"], "national anthem of iceland berliner philharmoniker", "lofsöngur"),
        (["faroese", "faroe islands", "faroe", "færøske", "færøsk", "færøerne", "færøernes"], "tú alfagra land mítt", "land mitt"),
        (["american", "usa", "us", "united states", "amerikanske", "america", "states"], "the star spangled banner", "star spangled"),
        (["british", "uk", "england", "english", "engelske", "britiske", "britain", "great britain"], "god save the king national anthem", "god save"),
        (["scottish", "scotland", "skotske", "skotland"], "flower of scotland the corries", "flower of scotland"), (["welsh", "wales"], "land of my fathers welsh national anthem", "land of my fathers"),
        (["irish", "ireland", "irske", "irland"], "national anthem of ireland berliner philharmoniker", "bhfiann"), (["french", "france", "franske", "frankrig"], "la marseillaise", "marseillaise"),
        // Germany sings the third verse, and only that.
        (["german", "germany", "tyske", "tyskland", "tysklands"], "national anthem of germany berliner philharmoniker", "einigkeit"),
        (["austrian", "austria", "østrigske", "østrig"], "national anthem of austria berliner philharmoniker", "land der berge"), (["swiss", "switzerland", "schweiziske", "schweiz"], "schweizerpsalm", "schweizer"),
        (["italian", "italy", "italienske", "italien"], "national anthem of italy berliner philharmoniker", "inno di mameli"), (["spanish", "spain", "spanske", "spanien"], "marcha real national anthem", "marcha real"),
        (["portuguese", "portugal", "portugisiske"], "a portuguesa hino nacional", "portuguesa"), (["dutch", "netherlands", "holland", "hollandske"], "het wilhelmus", "wilhelmus"),
        (["belgian", "belgium", "belgiske", "belgien"], "la brabançonne national anthem berliner philharmoniker", "brabanconne"), (["greek", "greece", "græske", "grækenland"], "national anthem of greece berliner philharmoniker", "eleftherian"),
        (["polish", "poland", "polske", "polen"], "mazurek dąbrowskiego", "mazurek"), (["ukrainian", "ukraine", "ukrainske"], "national anthem of ukraine", "anthem of ukraine"),
        (["turkish", "turkey", "tyrkiske", "tyrkiet"], "istiklal marşı", "istiklal"), (["canadian", "canada", "canadiske"], "o canada national anthem", "o canada"),
        (["australian", "australia", "australske", "australien"], "advance australia fair national anthem", "advance australia"), (["brazilian", "brazil", "brasilianske", "brasilien"], "hino nacional brasileiro", "hino nacional"),
        (["mexican", "mexico", "mexicanske"], "national anthem of mexico orchestra", "himno nacional mexicano"), (["japanese", "japan", "japanske"], "kimi ga yo", "kimi ga yo"),
        (["korean", "south korean", "south korea", "korea", "sydkorea"], "national anthem of south korea", "south korea"), (["indian", "india", "indiske", "indien"], "jana gana mana national anthem", "jana gana"),
        (["south african", "south africa", "sydafrikanske", "sydafrika"], "nkosi sikelel iafrika national anthem", "nkosi sikelel"), (["european", "europe", "eu", "europæiske", "europa"], "ode to joy european anthem", "ode to joy")
    ]

    var line: String? {
        switch self {
        case .birthday(let name?, _): "Happy birthday, \(name)!"
        case .birthday: "Happy birthday!"
        case .anthem: nil
        }
    }
}
