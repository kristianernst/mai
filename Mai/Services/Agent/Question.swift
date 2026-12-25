import Foundation

/// A question wants an answer. It never starts music, unless music is what it asks for.
enum Question {
    /// “When does Tame Impala release something new?”, but not “do you have any Kim
    /// Larsen?” or “what should we listen to?”
    static func wantsAnswer(_ utterance: String) -> Bool {
        let words = Direction.plain(utterance)
        guard let first = words.first(where: { !manners.contains($0) }), words.count > 1 else { return false }
        let text = words.joined(separator: " ")
        return starters.contains(first) && text.range(of: wish, options: .regularExpression) == nil
    }

    /// “Does he play the guitar himself?”, “tell me about Miles Davis”. “Let It Be” starts like
    /// this as well, so only a song people know counts as a title here.
    static func opensLikeOne(_ utterance: String) -> Bool {
        guard let first = Direction.plain(utterance).first(where: { !manners.contains($0) || ["tell", "sig"].contains($0) }) else { return false }
        return starters.contains(first) || ["tell", "explain", "show", "describe", "sig", "fortæl", "forklar", "vis", "beskriv", "give", "giv", "make", "lav", "let", "lets", "set", "sæt", "turn", "skru"].contains(first)
    }

    /// “Is this jazz?” and “did he write it himself?” are about what is on, whatever
    /// the other words mean.
    static func isAboutThis(_ utterance: String) -> Bool {
        let text = Direction.plain(utterance).joined(separator: " ")
        return text.range(of: about, options: .regularExpression) != nil && text.range(of: wish, options: .regularExpression) == nil
    }

    /// “What is shoegaze?” names a style without asking to hear it.
    static func asksToExplain(_ utterance: String) -> Bool {
        let text = Direction.plain(utterance).joined(separator: " ")
        return text.range(of: explain, options: .regularExpression) != nil && text.range(of: wish, options: .regularExpression) == nil && !styles(in: utterance).isEmpty
    }

    /// Styles that are easier to hear than to explain.
    static func styles(in utterance: String) -> [String] {
        let text = " " + Direction.plain(utterance).joined(separator: " ") + " "
        var found: [(at: String.Index, name: String)] = [], rest = text
        for (heard, name) in Direction.styles.sorted(by: { $0.heard.count > $1.heard.count }) {
            guard let range = rest.range(of: " \(heard) ") else { continue }
            if !found.contains(where: { $0.name == name }) { found.append((range.lowerBound, name)) }
            // “Deep house” isn't house as well.
            rest.replaceSubrange(range, with: " " + String(repeating: "_", count: heard.count) + " ")
        }
        return found.sorted { $0.at < $1.at }.map(\.name)
    }

    /// Without anyone to ask, Juju says so. Making something up is worse.
    static func shrug(at utterance: String) -> String {
        let styles = styles(in: utterance)
        let text = Direction.plain(utterance).joined(separator: " ")
        if !styles.isEmpty, styles.count < 3, text.range(of: #"\b(?:what|whats|difference|mean|define|explain|sound like|hvad|forskellen|betyder|forklar)\b"#, options: .regularExpression) != nil {
            return "It’s easier to hear than to explain. " + (styles.count == 1 ? "Say “play \(styles[0])”." : "Say “play \(styles[0])”, and then “play \(styles[1])”.")
        }
        return unknown[abs(text.hashValue) % unknown.count]
    }

    static let unknown = ["I don’t know that one, and I won’t make it up.", "That one’s beyond me. I’m better with music than with facts."]

    private static let manners: Set<String> = ["hey", "hi", "ok", "okay", "so", "and", "but", "well", "um", "uh", "hmm", "juju", "mai", "wait", "tell", "me", "please", "oh", "og", "men", "så", "øh", "sig", "mig"]
    private static let starters: Set<String> = [
        "who", "whos", "what", "whats", "when", "whens", "where", "wheres", "why", "how", "hows", "which", "whose", "is", "isnt", "are", "arent", "was", "wasnt", "were", "did", "didnt",
        "does", "doesnt", "do", "has", "have", "am", "can", "could", "will", "would", "should",
        "hvem", "hvad", "hvornår", "hvor", "hvorfor", "hvordan", "hvilken", "hvilket", "hvilke", "er", "var", "har", "kan", "lever", "findes", "blev", "bliver", "må", "skal"
    ]
    /// Anything that asks for music in the shape of a question.
    private static let wish = [
        #"\b(?:play|put on|queue|spin|hear|listen to|recommend|suggest|turn|skip|stop|pause|spille|spil|høre|sætte|sæt|anbefale|foreslå|skrue|springe)\b"#,
        #"^(?:\w+ )?(?:what|how|hvad) (?:about|med|if|hvis|som)\b"#, #"\b(?:do you have|have you got|got|is there|are there|har du|har vi|er der|findes der) (?:any|some|something|anything|more|a|an|noget|nogle|mere|en|et)\b"#,
        #"\b(?:can|could|may|shall|lets|let us|kan|må|skal) (?:i|we|you|jeg|vi|du) (?:please |have |get |do |give |make |find |få |have |give |lave |finde )*(?:have|get|some|something|a|more|find|give|make|change|go|do|få|noget|lidt|mere|finde|lave|give)\b"#,
        #"\b(?:what|which|hvad|hvilken)(?:s| is| goes| er)? (?:good|great|nice|best|fits|goes|works|godt|passer|dur)\b"#, #"\bwho(?:s| is| are|re)?(?: else)? (?:similar|like|sounds?|good)\b"#
    ].joined(separator: "|")
    private static let explain = #"^(?:(?:so|and|but|wait|og|men|okay|ok) )*(?:what (?:is|are|does)|whats|what kind of music is|what exactly is|define|explain|hvad er|hvad betyder|forklar)\b|\b(?:difference between|forskellen (?:på|mellem|er))\b"#
    private static let about = #"^(?:(?:hey|ok|okay|so|and|but|wait|oh|og|men) )*(?:is|isnt|are|arent|was|wasnt|were|did|didnt|does|doesnt|do|has|have|er|var|har|blev|lever|synger|spiller) (?:this|it|that|these|they|he|she|the (?:song|singer|band|artist|guy|drummer|album)|den|det|de|han|hun|sangen|bandet|sangeren)\b(?! (?:possible|okay|ok|time|muligt|tid))"#
}
