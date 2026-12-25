import Foundation

/// “Forget what I said about techno”, “I've gone off Coldplay”, “you can play Nickelback again”:
/// what Juju remembers belongs to the listener, so saying it is enough.
enum MemoryCommand: Equatable {
    enum Depth: Equatable {
        /// “Forget about techno” only counts when there's something written down about it.
        case maybe
        /// Their own words about it.
        case said
        /// What they liked and played as well.
        case everything
    }
    case forget(String, Depth)
    /// They don't like it any more, or never did.
    case unlearn(String)
    case allow(String)
    /// They can't stand somebody, or something that isn't music at all.
    case block(String)

    init?(_ utterance: String) {
        let text = Direction.plain(utterance).joined(separator: " ")
        func name(_ phrase: Phrase) -> String? {
            guard let name = phrase.capture(text)?.trimmingCharacters(in: .whitespaces), !Self.nobody.contains(name) else { return nil }
            // “Forget all about that, play some jazz” is about the music.
            let words = name.split(separator: " ").map(String.init)
            return words.count > 1 && Self.nobody.contains(words[0]) || !Self.actions.isDisjoint(with: words) ? nil : name
        }
        if let about = name(Self.everything) { self = .forget(about, .everything) }
        else if let about = name(Self.said) { self = .forget(about, .said) }
        else if let hated = name(Self.unhating) { self = .allow(hated) }
        else if let liked = name(Self.unlearning) { self = .unlearn(liked) }
        else if let blocked = name(Self.allowing) { self = .allow(blocked) }
        else if let about = name(Self.dropping) { self = .forget(about, .maybe) }
        else if let hated = Self.hating.capture(text), !Self.nobody.contains(hated), !Phrase.pronouns.contains(hated) { self = .block(hated) }
        else { return nil }
    }

    // MARK: - Right after something was written down or forgotten

    static let forgetting = Phrase("(?:please )?(?:forget|delete|remove|erase|scratch|undo|clear|drop|unlearn|lose) (?:(?:that|this|the|my|your|it)(?: (?:last|new))?(?: (?:note|one|memory|thing|part))?|(?:that )?(?:i|we) (?:(?:ever|just) )?(?:said|told you|mentioned) (?:that|it|this|anything|so))"
        + "|(?:dont|do not|no need to|you dont (?:have|need) to|please dont|stop) (?:remember|remembering|save|keep|write down|note|store)(?: (?:that|it|this))?(?: down)?|(?:dont|do not) write (?:that|it|this) down|unremember (?:that|it)|(?:thats|that was|its) (?:private|not true|wrong|a joke|a lie)|i was (?:joking|kidding|only joking|just kidding)|just kidding"
        + "|(?:glem|slet|fjern) (?:det|den|noten|det igen|det sidste|at jeg sagde det)(?: igen)?|(?:husk|gem|skriv) (?:det|den) ikke(?: ned)?|det skal du ikke (?:huske|gemme|skrive ned)|det passer ikke|det var for sjov")
    static let keeping = Phrase("(?:no )?(?:wait )?(?:please )?(?:keep|restore|bring back|get back|put back|remember|save) (?:it|that|them|those|the note)(?: (?:back|after all|anyway|please))*|(?:bring|get|put|take) (?:it|that|them) back|(?:dont|do not) (?:forget|delete|remove) (?:it|that|them)|i changed my mind"
        + "|(?:behold|gendan|husk) (?:det|den|dem)(?: (?:alligevel|igen))*|(?:glem|slet) (?:det|den) ikke|jeg har ombestemt mig")

    // MARK: - Words

    private static let forget = "(?:forget|delete|remove|erase|clear|wipe|drop|scratch|unlearn|get rid of|lose|throw (?:away|out))"
    private static let glem = "(?:glem|slet|fjern|ryd)"
    private static let who = "(?: (?:that|which))?(?: (?:i|we|you|youve|ive|weve)(?: (?:have|had|ever|just|already|once))*"
    private static let about = "(?:about|on|regarding)"
    private static let name = "(.{2,50})"

    private static let everything = Phrase("\(forget) (?:everything|anything|all|all of it|whatever|every (?:single )?thing)\(who)(?: (?:know|learned|learnt|remember|have|saved|stored|kept|think|figured out))?)? \(about) \(name)"
        + "|\(forget) what (?:you|youve)(?: (?:have|ever|already))* (?:know|learned|learnt|remember|have|saved|stored|kept|think|figured out) \(about) \(name)"
        + "|\(glem) (?:alt|alting)(?: (?:hvad|det))?(?: du (?:ved|husker|har (?:gemt|lært)))? om \(name)")
    private static let said = Phrase("\(forget) (?:what(?:ever)?|everything|anything|all|the (?:bit|part|thing|things|stuff)|that)\(who) (?:said|say|told|mentioned|wrote|noted|saved|wrote down|noted down)(?: (?:to )?you)?(?: before| earlier)?)? \(about) \(name)"
        + "|\(forget) (?:(?:the|my|your|that|any|all|those|every|all my|all your|all the) )?(?:notes?|memor(?:y|ies)|facts?|info|information)(?:\(who) (?:have|saved|wrote|made|kept))?)? \(about) \(name)"
        + "|\(glem) (?:hvad|det|alt hvad|alt det|noten|noterne|notatet)(?: som)?(?: (?:jeg|vi|du)(?: har)? (?:sagde|sagt|fortalte|fortalt|skrev|skrevet|nævnte|nævnt|har))?(?: (?:dig|til dig|ned))? om \(name)")
    private static let dropping = Phrase("forget (?:all )?about \(name)|glem (?:alt )?(?:om )?\(name)")

    private static let that = "(?: the fact)?(?: (?:that|at))?(?: (?:i|jeg|we|vi) (?:(?:ever|once) )?(?:said|told you|mentioned|sagde|fortalte)(?: (?:that|at))?)?"
    private static let liking = "(?:likes?|liked|loves?|loved|listen to|listened to|enjoy|enjoyed|prefer|preferred|adore|adored|(?:(?:am|was|were) )?(?:in ?to|fond of|crazy about|a fan of)|kan (?:(?:godt|bedst) )?lide|elsker|hører|hørte|foretrækker|er vild med)"
    private static let unlearning = Phrase("(?:forget|ignore|unlearn|delete|glem)\(that) (?:i|jeg|we|vi|im|ive)(?: (?:used to|ever|once|really|always|also))* \(liking) \(name)"
        + "|(?:i|jeg|we|vi) (?:dont|do not|no longer|kan ikke|gider ikke)(?: (?:really|længere|mere))? (?:like|love|enjoy|listen to|lide|høre|høre på) (.{2,50}?) (?:any ?more|any longer|mere|længere)"
        + "|(?:im|i am|we are) (?:no longer into|not into (?=.* any ?more$)|not a fan of (?=.* any ?more$)) ?(.{2,50}?)(?: any ?more)?"
        + "|(?:i|we)(?:ve| have)? (?:gone off|went off|grown out of|outgrown) \(name)|jeg er (?:holdt op med at (?:kunne lide|høre)|vokset fra) \(name)|(?:jeg|vi) kan ikke længere lide \(name)")
    private static let hate = "(?:hate|dislike|despise|detest|loathe|(?:dont|do not|cant|cannot|can not) (?:like|stand|bear)|hader|kan (?:(?:virkelig|simpelthen|slet) )?ikke (?:lide|fordrage|udstå|holde ud))"
    private static let hating = Phrase("(?:(?:remember|keep in mind|husk)(?: (?:that|at))? )?(?:i|we|jeg|vi)(?: (?:really|just|absolutely|still|also))* \(hate) (?:(?:listening to|hearing|anything by|everything by|the band|at høre|bandet) )*(.{2,50}?)(?: any ?more| længere| mere)?"
        + "|(?:jeg|vi) kan (?:(?:virkelig|simpelthen|slet) )?ikke holde (.{2,50}?) ud"
        + "|(?:i|we) never(?: ever)? want to (?:hear|listen to) (?:(?:anything by|the band) )?(.{2,50}?)(?: ever)?(?: again)?|(?:jeg|vi) vil aldrig (?:høre|høre på) (.{2,50}?)(?: igen| mere)?"
        + "|spil aldrig (?:noget (?:med|af) )?((?!(?:den|det|denne|dette)\\b).{2,50}?)(?: igen| mere)?")
    private static let unhating = Phrase("(?:forget|ignore|unlearn|delete|glem)\(that) (?:i|jeg|we|vi)(?: (?:used to|ever|once|really))* (?:\(hate)|hated|disliked|(?:didnt|did not|couldnt) (?:like|stand|bear)|hadede) \(name)")

    private static let allowing = Phrase("(?:un ?block|un ?ban|un ?mute|allow|permit)(?: (?:the )?(?:artist|band|singer|group|song))? (.{2,50}?)(?: to (?:play|be played))?"
        + "|(?:you (?:can|may|could|are allowed to)|youre allowed to|its (?:ok|okay|fine|alright)(?: (?:if you|for you))?(?: to)?|feel free to|i dont mind if you) (?:play|playing|put on|bring back) (.{2,50}?) (?:again|once more|after all)"
        + "|(.{2,50}?) (?:is|are) (?:(?:ok|okay|fine|alright|allowed|welcome|good|cool|back) )+(?:again|now|after all)"
        + "|(?:take|remove|delete|get|cross|strike) (.{2,50}?) (?:off|from|out of|of) (?:the |my |your )?(?:block|blocked|ban|banned|black)(?: ?list| music| artists?| ones| songs)*"
        + "|(?:stop|quit) blocking (.{2,50})|(?:dont|do not) block (.{2,50}?)(?: any ?more)?|bring (.{2,50}?) back"
        + "|(?:fjern|ophæv|drop) (?:blokeringen|blokering|forbuddet) (?:af|på|for|mod) (.{2,50})|(?:af ?blok[eé]r|tillad) (.{2,50})|du må (?:(?:godt|gerne) )*(?:spille|afspille) (.{2,50}?) igen|(.{2,50}?) er (?:ok|okay|i orden|fin|velkommen)(?: igen| nu)+")

    private static let actions: Set<String> = ["play", "queue", "skip", "stop", "pause", "put", "spil", "afspil"]
    /// Words that name nobody. They're about what's on, or about everything.
    private static let nobody: Set<String> = [
        "me", "us", "myself", "ourselves", "it", "that", "this", "it all", "that one", "this one", "this song", "that song", "the song", "the last one", "the last song", "the music", "music", "songs", "everything", "anything", "all", "you", "yourself",
        "the queue", "the timer", "the lyrics", "the rest", "what", "work", "school", "today", "tomorrow", "mig", "os", "det", "den", "det her", "den her", "sangen", "musikken", "musik", "alt", "dig", "arbejde", "arbejdet"
    ]
}
