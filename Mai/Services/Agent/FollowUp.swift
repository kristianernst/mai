import Foundation

/// One thing the listener said and what came of it.
struct Exchange: Equatable, Sendable {
    let said: String
    var reply: String?
    /// Only a listener's own words can become a note later. A deleted note stays deleted.
    enum Note: Equatable, Sendable { case offered, saved(TasteNote.ID) }
    var note: Note?
    /// The song that started or was queued because of it.
    var song: Track?
    var isQueued = false
    /// Where the music was heading afterwards.
    var direction: Direction?
    var at = Date()
}

/// The conversation so far, so “slower” can mean slower jazz and “that” can mean
/// a song. It lives in memory only and is never written down.
struct ConversationHistory: Sendable {
    private(set) var exchanges: [Exchange] = []
    private static let limit = 12
    private static let lifetime: TimeInterval = 45 * 60

    var last: Exchange? { exchanges.last }

    mutating func trim(at date: Date = Date()) {
        exchanges.removeAll { date.timeIntervalSince($0.at) > Self.lifetime }
    }

    mutating func begin(_ said: String, at date: Date = Date()) {
        trim(at: date)
        exchanges.append(Exchange(said: said, at: date))
        if exchanges.count > Self.limit { exchanges.removeFirst() }
    }

    mutating func note(_ change: (inout Exchange) -> Void) {
        guard !exchanges.isEmpty else { return }
        change(&exchanges[exchanges.count - 1])
    }

    mutating func clear() { exchanges = [] }

    /// The last few turns, for a language model.
    var transcript: String {
        exchanges.suffix(7).compactMap { turn in
            turn.song.map { "Listener: “\(turn.said)”\nYou \(turn.isQueued ? "queued" : "played"): \($0.playerTitle) by \($0.artist)" }
        }.joined(separator: "\n")
    }
}

/// What a short follow-up means once the conversation is taken into account.
enum FollowUp: Equatable {
    /// “Slower”
    case steer(Direction, change: String?)
    /// The complete request, with what it referred to filled in.
    case request(String)
    /// “More by them”
    case more(artist: String)
    /// “Play that again”
    case replay(Track)
    /// “Never mind”
    case undo
    /// “What was that last one?”
    case name(Track)
    case nameNext
    case skip
    case thanks

    /// The songs around the listener.
    struct Scene {
        var playing: Track?
        var before: Track?
        var direction: Direction?
        var now = Date()
    }

    /// Nil when the words stand on their own, or need a closer look.
    init?(_ utterance: String, after history: ConversationHistory, in scene: Scene) {
        let text = Direction.plain(utterance).joined(separator: " ")
        guard !text.isEmpty else { return nil }

        // “More upbeat, no sorry, I mean warmer.” Only the last thought counts.
        if let change = Phrase.changeOfMind.matches(in: utterance, range: NSRange(utterance.startIndex..., in: utterance)).last,
           change.range.location > 0, let after = Range(change.range, in: utterance)?.upperBound {
            let rest = String(utterance[after...])
            guard Direction.plain(rest).count > 0 else { return nil }
            self = FollowUp(rest, after: history, in: scene)
                ?? .request(rest.replacingOccurrences(of: #"^[\s\p{P}]*(?:(?:just|so|um|uh|okay|ok|and|well)\b[\s,]*)*"#, with: "", options: [.regularExpression, .caseInsensitive]))
            return
        }

        if Phrase.undo.matches(text) { self = .undo; return }
        if Phrase.next.matches(text) { self = .nameNext; return }
        if let before = scene.before, Phrase.earlierName.matches(text) || Phrase.asksAboutBefore(text) { self = .name(before); return }
        if scene.playing != nil, Phrase.isTiredOfRepeats(text) { self = .skip; return }
        if let before = scene.before, Phrase.replayEarlier.matches(text) { self = .replay(before); return }
        if let playing = scene.playing, Phrase.replay.matches(text) { self = .replay(playing); return }
        if scene.playing != nil, Phrase.thanks.matches(text) { self = .thanks; return }
        if scene.playing != nil, Phrase.skip.matches(text) { self = .skip; return }

        if let queued = history.last, queued.isQueued, let song = queued.song, Phrase.playNow.matches(text) {
            self = .request("play \(song.playerTitle) by \(song.artist)")
            return
        }
        if let first = history.exchanges.compactMap(\.song).first, Phrase.first.matches(text) {
            self = text.contains("like") ? .request("play something like \(first.playerTitle) by \(first.artist)") : .replay(first)
            return
        }
        // “Go back to the jazz”
        if let wanted = Phrase.back.capture(text) {
            if let steer = Direction.understand(wanted),
               let earlier = history.exchanges.reversed().compactMap(\.direction).first(where: { $0.has(steer) }) {
                self = .steer(earlier, change: nil)
            } else if !Phrase.isVague(wanted), wanted.split(separator: " ").count <= 4 {
                self = .request("play " + Self.asSaid(wanted, in: utterance))
            } else {
                return nil
            }
            return
        }

        if let about = scene.playing ?? history.last?.song {
            let artist = about.leadArtist
            if Phrase.moreByThem.matches(text) { self = .more(artist: artist); return }
            // “No, I said The Cure”
            if let meant = Phrase.meant.capture(text), !Phrase.isVague(meant), Direction.understand(meant) == nil {
                self = .request("play " + Self.asSaid(meant, in: utterance))
                return
            }
            // “The live version”, before anyone called Live gets the credit.
            if let edition = Phrase.edition.capture(text) {
                self = edition == "original"
                    ? .request("the original version of \(about.plainTitle), not the one by \(artist)")
                    : .request("play \(about.plainTitle) \(edition) by \(artist)")
                return
            }
            // “No, by Kavinsky”, “the London Grammar version”
            if let named = Phrase.byAnother.capture(text), !Phrase.pronouns.contains(named), Direction.understand(text) == nil {
                self = .request("play \(about.plainTitle) by \(Self.asSaid(named, in: utterance))")
                return
            }
        }

        if let then = Phrase.then.capture(text), !Phrase.isVague(then), then.split(separator: " ").count <= 6 {
            self = .request("queue " + Self.asSaid(then, in: utterance))
            return
        }
        if let instead = Phrase.whatAbout.capture(text), Direction.understand(instead) == nil, !Phrase.isVague(instead),
           instead.split(separator: " ").count <= 5 {
            self = .request("play " + Self.asSaid(instead, in: utterance))
            return
        }

        guard let steer = Direction.understand(utterance) ?? Phrase.wish.capture(text).flatMap(Direction.understand) else { return nil }
        // Within a minute or so they are still talking about the same thing.
        let isFresh = history.last.map { scene.now.timeIntervalSince($0.at) < 90 } ?? false
        // “From the 80s” is about the jazz that's on. “Music from the 80s” starts over.
        let startsOver = steer.style == nil && steer.era != nil && steer.qualities.isEmpty && !steer.isRelative && text.range(of: #"\b(?:music|hits|songs|musik|sange)\b"#, options: .regularExpression) != nil
        let continues = steer.isRelative || (steer.style == nil && isFresh && !startsOver)
        if continues, let direction = scene.direction {
            self = .steer(direction.following(steer), change: steer.change)
        } else if continues, steer.style == nil, let playing = scene.playing {
            self = .steer(Direction(artist: playing.leadArtist).following(steer), change: steer.change)
        } else if !Direction(steer).isPlain, steer.style != nil || steer.era != nil || steer.origin != nil || (steer.occasion != nil && !steer.qualities.isEmpty) {
            self = .steer(Direction(steer), change: nil)
        } else {
            return nil // “Play some jazz” already has a set of its own.
        }
    }

    /// Keep the listener's own capitals and accents.
    private static func asSaid(_ words: String, in utterance: String) -> String {
        let pattern = words.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"[^\p{L}\p{N}]+"#)
        guard let range = utterance.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { return words }
        return String(utterance[range])
    }
}

private extension Direction {
    /// Whether this is the direction someone means by “the jazz” or “the slow stuff”.
    func has(_ steer: Steer) -> Bool {
        (steer.style == nil || steer.style == style) && (steer.era == nil || steer.era == era)
            && (steer.origin == nil || steer.origin == origin) && steer.qualities.allSatisfy(qualities.contains)
    }
}

extension Track {
    /// Without “(2013 Remaster)” and the like.
    var plainTitle: String { playerTitle.replacing(/\s*[\(\[].*$/, with: "") }
}

/// A sentence someone might say, compiled once. Every word has to fit, apart
/// from the manners around it.
struct Phrase: Sendable {
    private let regex: NSRegularExpression

    /// “Hey Juju, something calm” and “thanks, Juju” without the name. “Play some
    /// juju music” keeps it, because there it's the music.
    static func withoutName(_ utterance: String) -> String {
        let name = "(?:ju[ -]?ju|mai)"
        for pattern in ["^\\s*(?:(?:hey|hi|hello|ok|okay|yo|hej|hallo)[\\s,]+)?\(name)\\b[\\s,.!:]+(?!by\\b|af\\b|music\\b|musik\\b|songs?\\b)(?=\\S)",
                        "(?:,\\s*|(?<!\\b(?:play|some|more|any|the|of|by|like|to|on|called|album|spil|noget|mere|af|hey|hi|hello|ok|okay|hej|hallo))\\s+)\(name)[\\s.!?]*$"] {
            guard let found = utterance.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { continue }
            let rest = utterance.replacingCharacters(in: found, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !rest.isEmpty { return rest }
        }
        return utterance
    }

    init(_ body: String) {
        regex = try! NSRegularExpression(pattern: "^(?:hey |hi |ok |okay |yo )?(?:mai |juju )?(?:please |can you |could you |would you |will you |tell me |do you know |actually |um |uh |hmm |no |oh |ugh |oi |sorry |wait |kan du |vil du |gider du |øh |nej |ja |yes )*"
            + "(?:\(body))(?: so much| a lot| right now| now| again| please| pls| plz| mai| juju| thanks| thank you| actually| instead| tak| nu| lige| venligst| for me| for mig| will you| would you| then| mate| dude| bro)*$")
    }

    func matches(_ text: String) -> Bool { match(text) != nil }

    /// What stood in the part of the sentence that varies.
    func capture(_ text: String) -> String? {
        guard let match = match(text), match.numberOfRanges > 1 else { return nil }
        return (1..<match.numberOfRanges).lazy.compactMap { Range(match.range(at: $0), in: text) }.first.map { String(text[$0]) }
    }

    private func match(_ text: String) -> NSTextCheckingResult? {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    }

    // MARK: - Following up

    private static let song = "(?:song|track|tune|one|record)"
    private static let them = "(?:him|her|them|this (?:artist|band|guy|singer|one|group)|that (?:artist|band|guy|singer|group)|the same (?:artist|band|guy|singer|person|group))"
    static let pronouns: Set<String> = ["him", "her", "them", "ham", "hende", "dem", "someone else", "somebody else", "another artist", "the same artist", "the same band"]

    static let undo = Phrase("never ?mind(?: go back)?|undo(?: that| it)?|(?:cancel|scratch|forget|take back) (?:that|it)|take (?:that|it) back|dont|do not"
        + "|(?:lets )?(?:go |switch |change |take me )?back to (?:what|whatever|the \(song)|the music|how it was|before).*"
        + "|(?:what|the \(song)|the music)(?: that)? (?:was|were|you had)(?: playing| on)?(?: before| earlier| previously)*(?: was| were)? (?:better|nicer|fine|good)"
        + "|(?:i )?(?:liked|preferred) (?:what|the|it).*(?:before|better|earlier)|put (?:the last|that|the other) \(song) back(?: on)?|as you were|put (?:it|everything|things) back(?: (?:how|the way|to how|like) (?:it|they) (?:was|were))?"
        + "|(?:(?:oops|whoops|sorry|hov|ups) )*(?:i (?:didnt|did not) mean to (?:skip|do that|change|press|touch|do).*|that was (?:a|an) (?:accident|mistake)|det var ikke meningen.*|det var en fejl)|glem det|fortryd(?: (?:det|det sidste|den|det der))?|lad være|annuller(?: det)?|tilbage til (?:det|den|musikken) (?:fra )?før|jeg mente ikke at .+")
    static let dreamMix = Phrase("(?:(?:play|start|put on|give me|i want|spil|sæt) )?(?:(?:me|us|my|your|the|a|that|last nights|min|din|en|mig) )*(?:dream ?mix|drømmemix|dream playlist)(?: på)?|(?:play|spil) (?:what|the songs|something from what|hvad|det) (?:you |du )(?:dreamt|dreamed|drømte)(?: (?:about|of|om))?|(?:play|spil) (?:your|din) (?:dream|drøm)")
    static let agreeing = Phrase("(?:(?:yes|yeah|yep|sure|ok|okay|please|absolutely|of course|go on|go ahead|do it|play it|play some|lets hear it|why not|ja|jep|jo|gerne|selvfølgelig|kør|spil det|spil noget|tak|do|the|it) ?)+")
    static let changeOfMind = try! NSRegularExpression(
        pattern: #"\b(?:no,? sorry|sorry,? i mean|no,? i mean|i mean|no,? wait|wait,? no|scratch that|or rather|no,? no|actually no|nej,? vent|vent,? nej|nej,? jeg mener|jeg mener)\b[,.]?\s+"#, options: .caseInsensitive
    )
    static let meant = Phrase("(?:i|we) (?:said|asked for|was asking for|wanted) (.{3,40})")
    static let next = Phrase("(?:whats|what is|what comes|whos|who is) (?:coming(?: up)?|up|next|playing (?:next|after)|after this)(?: next| after this| after| this| up)*"
        + "|whats the next \(song)|(?:what|which) \(song) (?:is|comes|plays) next|hvad (?:kommer(?: der)?|spiller du) (?:nu|bagefter|efter (?:den|den her|denne|det|det her|denne sang|den her sang|det her nummer))|hvad er (?:den |det )?næste(?: (?:sang|nummer))?|(?:is there |have you got |do you have )?(?:anything|what have you got|whats) (?:lined up|queued(?: up)?|coming)(?: next| after this)?")
    static let earlierName = Phrase("(?:what|who|which \(song)) (?:was|is|were) (?:that|the|it)(?: (?:last|previous|earlier|other))?(?: \(song))?(?: (?:before|called|just now|earlier|by|before this|before that|you played|playing))*"
        + "|what did you (?:just )?play(?: before| before this| earlier)?|what (?:was|were) (?:you )?playing (?:before|earlier|just now)|who (?:sang|sung|made) (?:that|the last one)|(?:what|which)(?: \(song))? (?:did|have) (?:i|we)(?: just)? skip(?:ped)?(?: just now)?|(?:what|which)(?: \(song))? was (?:that|it) (?:i|we)(?: just)? skipped|(?:hvad|hvilken sang) sprang (?:jeg|vi)(?: lige)? over"
        + "|hvad (?:hed|var|er) (?:den|det) (?:forrige|sidste)(?: (?:sang|nummer))?|hvad (?:hørte vi|spillede du) (?:lige )?før(?: (?:den|det)(?: her)?)?|hvem var det(?: lige)?(?: før)?")
    static let replayEarlier = Phrase("(?:play |put on )?(?:the |that )?(?:last|previous|earlier) \(song)(?: again| back on| one more time)?|(?:spil |sæt )?den (?:forrige|sidste)(?: (?:sang|en))?(?: (?:igen|på igen|en gang til))?|(?:play |put )(?:the )?\(song) before(?: this| that)?(?: again)?|(?:play |put on )?what you just played")
    /// “This one's for my mom, she likes it calmer”
    static let wish = Phrase("(?:.+ )?(?:she|he|they|we|i|hun|han|de|vi|jeg)(?:d)? (?:likes?|loves?|wants?|prefers?|needs?|would like|like|kan (?:bedst )?lide|vil(?: gerne)? have|foretrækker)(?: it| them| something| music| det| noget| musik)? (.+)")
    static let dance = Phrase("(?:teach|show) (?:me|us) (?:how )?(?:to|a) dance(?: (?:to|for) (?:this|it)(?: song)?)?|lær (?:mig|os) at danse(?: .+)?|(?:(?:lets|can we|shall we|will you|do you want to|wanna|i want to|come) )?dance(?: with (?:me|you|us)| together)?|(?:start |open )?(?:the )?dance (?:mode|party)"
        + "|(?:(?:lad os|skal vi|vil du|kom og) )?danse?(?: med (?:mig|dig|os)| sammen)?")
    /// “Play my mix”, “just put something on”, “du bestemmer”: anything will do.
    static let anything = Phrase("what should (?:i|we) (?:listen to|play|hear|put on)(?: today| tonight| next)?|hvad skal (?:vi|jeg) (?:høre|lytte til|spille)(?: i dag| i aften)?|(?:(?:any|got any|have you got any|do you have any) )(?:suggestions?|recommendations?|ideas?)|suggest (?:something|anything|a song|some music)|har du (?:et forslag|nogle forslag|noget godt)|(?:(?:just|simply|bare|lige) )*(?:play|start|put on|shuffle|spil|sæt|afspil)(?: (?:me|my|your|us|a|the|some|just|min|din|noget|lidt|bare|mig|os))* (?:mix|music|tunes|something|something good|anything|anything good|whatever|whatever you (?:like|want)|musik|noget|noget godt|et eller andet|hvad som helst|hvad du vil)(?: on| på)?"
        + "|(?:(?:just|bare) )?put (?:something|some music|anything|music) on(?: before .+)?|(?:my|min) mix|music|musik|(?:(?:some|noget|bare et eller andet|et eller andet) )(?:music|musik)|(?:you|du) (?:pick|choose|decide|bestemmer|vælger)|(?:dj )?do your thing|(?:its )?your (?:pick|choice|call|turn)|whatever(?: you (?:like|want))?|anything")
    /// “Play something similar next”, “noget der minder om den her”
    static let similar = Phrase("(?:play |queue |put on |spil |then |and )*(?:something|more|some|anything|songs|music|noget|mere)(?: songs| music| musik)? (?:similar|close|i samme stil)(?: (?:to|as) (?:this|it|that)(?: (?:one|song))?)?(?: (?:next|after this|bagefter))?|(?:play )?similar(?: (?:songs|music|stuff))?(?: next)?|(?:spil )?(?:noget|mere|musik|sange)(?: musik)? (?:der |som )?(?:minder om|ligner|som) (?:den|det|denne)(?: her)?(?: sang)?"
        + "|(?:play |give me |keep )?(?:the )?same (?:feel|feeling|vibe|vibes|style|energy|mood|thing|kind of thing|sound)(?: (?:but|and|just|with|by|from))*(?: (?:a|an))? (?:different|other|another|new)(?: (?:band|artist|singer|song|one|people|group)s?)?|samme (?:stil|stemning|følelse|lyd)(?: (?:men|bare|med|af))*(?: (?:et|en))? (?:andet|anden|andre)(?: (?:band|kunstner|sanger|sang)(?:e|er)?)?")
    static let previous = Phrase("(?:den )?forrige(?: (?:sang|nummer|en))?|sidste sang|en tilbage|previous(?: \(song))?|go back(?: (?:a|one) \(song)| to the (?:last|previous) \(song))?|(?:play |skip )?back to the (?:last|previous) \(song)|last song|forrige(?: sang| nummer)?|gå tilbage")
    static let replay = Phrase("(?:play |do |put )?(?:that|this|it)(?: \(song))?(?: on)? (?:again|one more time|once more)|again|one more time|once more|encore"
        + "|replay(?: that| it| this)?(?: \(song))?|(?:start|play) (?:it|this|that)(?: \(song))? (?:over|from the (?:top|start|beginning))(?: again)?|from the (?:top|start|beginning)"
        + "|(?:(?:can|could) (?:i|we) |let (?:me|us) |lets )?(?:hear|have|play|run|start|take) (?:it|this|that)(?: \(song))? (?:again|back|over|one more time|once more|from the (?:top|start|beginning))(?: for me)?"
        + "|restart(?: (?:it|this|that|the \(song)))?(?: \(song))?(?: from the (?:top|start|beginning))?"
        + "|(?:lets )?go back to the (?:top|start|beginning)(?: of (?:it|this|that|the song)(?: \(song))?)?|(?:spil (?:den|det)(?: her)? )?(?:igen|en gang til|forfra|fra starten|fra begyndelsen|fra toppen)(?: (?:fra starten|fra begyndelsen|forfra))?|start (?:den|det|sangen|nummeret)(?: her)? forfra")
    /// Praise, and nothing else that a small model may have taken for it.
    static func isKind(_ text: String) -> Bool {
        text.range(of: #"\b(?:love|loving|like|good|nice|great|perfect|thanks|thank|cheers|lovely|awesome|cool|brilliant|amazing|beautiful|excellent|wonderful|sweet|yes|yeah|yep|exactly|wow|banger|tune|fire|slaps|dope|sick|fan|favou?rite|happy|enjoy(?:ing)?|best|incredible|gorgeous|stunning|better|right|ja|tak|fed|fedt|lækker|lækkert|god|godt|dejlig|dejligt|elsker|skøn|skønt|smuk|smukt|perfekt|genial|genialt|vild|vildt|nice|præcis|sådan|bedre|yndlings\w*)\b"#, options: .regularExpression) != nil
            && text.range(of: #"\b(?:dont|not|no|isnt|wasnt|never|didnt|ikke|nej|understand|wrong|forkert)\b"#, options: .regularExpression) == nil
    }
    static let thanks = Phrase("(?:thanks|thank you|cheers|nice|great|perfect|lovely|awesome|cool|good|brilliant|amazing|beautiful|excellent|wonderful|sweet|yes|yeah|yep|exactly)(?: (?:one|choice|pick|song|stuff|thanks|thank you|yes|perfect|great))*"
        + "|(?:thats|this is|that is|its|much|yes|yeah)? ?(?:it|great|perfect|better|much better|good|the one|nice|lovely|more like it|exactly right|spot on|just right)"
        + "|(?:(?:det er|den er|hvor er den|sikke en|det var|ja|nej hvor|virkelig|rigtig|super|mega|så) )*(?:fedt?|lækkert?|dejligt?|perfekt|skønt?|genialt?|godt|godt valg|god sang|fed sang|smukt?|vildt?|præcis|sådan)(?: (?:sang|nummer|valg|musik|der|det der))*")
    private static let other = "(?:(?:play|put on|give me|put|spil|giv mig|sæt) )?(?:something|anything|noget) (?:else|different|andet)(?: on| på)?"
    /// There's a song called “Play Something Else”, and nobody means it.
    static let somethingElse = Phrase(other)
    static let skip = Phrase("(?:no|nope|nah|next|pass)|(?:i )?(?:dont|do not) (?:like|want) (?:this|that|it)(?: \(song))?|not (?:this|that|it)(?: \(song))?|\(other)|a?(?:nother| different) \(song)|another|try again|(?:im )?not feeling (?:it|this)(?: \(song))?")
    /// With nothing on and nothing shown, these point at nothing.
    static let which = Phrase("(?:(?:play|put on|spil|sæt|not|both of|ikke) )*(?:(?:the|den|nummer|number|nr|no) )*(?:first|second|third|fourth|last|other|anden|andet|første|tredje|fjerde|sidste|\\d|one|two|three|to|tre|other one)(?: (?:one|song|two|track|sang|en))?(?: (?:the|den) (?:first|second|third|last|sidste|første)(?: one)?)?"
        + "|(?:play |put on |spil )?(?:that|this|it|that one|this one|the song|the track|the one|sangen|den|den der|den her|den sang)|both(?: of (?:them|those|the .+))?|begge(?: to)?|the (?:acoustic|live|slow|fast|old|new|short|long) one")
    static let playNow = Phrase("(?:play |put )(?:it|that|this)(?: \(song))?(?: on)?|(?:just )?play it")
    static let first = Phrase("(?:play |put on |go back to |back to )?(?:something |more )?(?:like )?the (?:very )?first \(song)(?: you played| again)?")
    static let back = Phrase("(?:lets )?(?:go |switch |change |take me )?back to (?:the |some |that |more )?(.+?)(?: again| from before| from earlier| stuff| music| vibe| songs)*")
    static let moreByThem = Phrase("(?:play |put on |queue |lets hear |give me |i want )?(?:some )?(?:more|another(?: \(song))?|something else|anything else|something|other (?:songs|stuff)|one more) (?:by|from|of) \(them)"
        + "|(?:play |queue )?(?:another|more|another \(song)) of (?:his|hers|theirs|their songs|his songs|her songs)|more (?:from|by) the artist|(?:play |put on )?more of it")
    static let byAnother = Phrase("(?:jeg mente |spil )?(?:den|versionen|udgaven|den version|den udgave) (?:med|af|fra) (.+)|(?:i meant |i mean |play |i want )?(?:the one |the version |that one |it |that )?(?:by|from) (.+)|(?:i meant |i mean |play |i want )?the (.+?) (?:version|one|cover)")
    static let edition = Phrase("(?:i meant |i want |now |play |try |how about |what about |and )*(?:the |a |an |its )?(live|acoustic|original|remixed|remix|instrumental|unplugged|studio|extended|radio|demo)(?: (?:version|one|edit|mix|cut|recording|song))?")
    static let then = Phrase("(?:and )?(?:then|after (?:this|that)|afterwards|next)(?: play| put on| maybe)? (.{3,})|(?:and )?(?:play )?(.{3,}?) (?:after (?:this|that)|afterwards)")
    static let whatAbout = Phrase("(?:how about|what about|maybe|try|or|and|what if you played) (?:some |playing |the band |the singer )?(.{3,})")

    /// “Who was that just before, the one with the whistling?”
    static func asksAboutBefore(_ text: String) -> Bool {
        text.range(of: #"\b(?:what|who|which|name)\b.*\b(?:was|were|did)\b"#, options: .regularExpression) != nil
            && text.range(of: #"\b(?:before|just finished|last (?:one|song|track)|previous|earlier|ago|just played|just now)\b"#, options: .regularExpression) != nil
            && text.range(of: #"\b(?:play|put|go back|better|queue)\b"#, options: .regularExpression) == nil
    }

    /// “You played this already”, “why does it keep playing the same song”. The
    /// last thing they want is to hear it from the top.
    static func isTiredOfRepeats(_ text: String) -> Bool {
        if text.hasPrefix("why") || text.hasPrefix("how come"), !Set(text.split(separator: " ").map(String.init)).isDisjoint(with: trouble) { return false }
        return tired.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
    /// “Why did playback stop buffering again” isn't about hearing a song twice.
    private static let trouble = Set(["buffering", "buffer", "stuttering", "crash", "crashed", "crashing", "lagging", "loading", "working", "connection", "stop", "stopped", "stopping", "cutting", "paused", "pausing"])
    private static let tired: NSRegularExpression = {
        let it = "(?:this|that|it|the same)(?: (?:same )?(?:\(song)|thing|music))?"
        return try! NSRegularExpression(pattern: [
            "^(?:hey |mai |ugh |but |and |wait )*(?:why|how come|stop|dont|quit|enough)\\b.*\\b(?:same|again|repeat(?:ing)?|over and over|already)\\b",
            "\\b(?:you|youre|it|its|mai|song)(?: (?:just|only|always|are|is|has|have|keeps?))* (?:playing|played|repeating|repeated|looping|on repeat|on a loop)\\b.*\\b(?:the same|again|already|yourself|over and over)\\b",
            "\\b(?:it|song)(?: (?:just|has|keeps|kept))* (?:starts?|started|starting|restarts?|restarted|restarting|went|goes|going)(?: (?:over|again|back|from the (?:start|beginning|top)))+\\b",
            "\\b(?:didnt|havent|hasnt) (?:we|you|i|this|that|it) (?:just |already |been )*(?:hear|heard|play|played|playing|have|had)\\b",
            "\\b(?:we|i|you|weve|ive|youve) (?:just|already) (?:heard|had|played) \(it)\\b|\\b(?:heard|had|played) \(it) (?:already|just now|a (?:minute|second|moment) ago)\\b",
            "^(?:oh |hey |mai )*(?:ugh|argh|seriously|really|not|jeez|god|come on)\\b.*\\bagain\\b|\\bagain (?:really|seriously|ugh|come on)$|\\bagain with (?:this|that|the)\\b",
            "\\b(?:its|thats|this is|its on|this is on) (?:still |just )*(?:playing |on )?(?:the same (?:\(song)|thing|music)|repeat|a loop)\\b"
        ].joined(separator: "|"))
    }()

    /// Starting a song over throws them back to its first second, so it takes
    /// words that ask for it. “This never gets old” doesn't.
    static func asksToRepeat(_ text: String) -> Bool {
        text.range(of: #"\b(?:again|encore|rewind|repeat|loop|replay|restart|once more|one more time|another time|start over|(?:run|take|bring|play|wind|spin) (?:it|this|that)(?: one| song)? back|(?:start|play|do) (?:it|this|that|the song)(?: one| song)? over|(?:from|to) the (?:very )?(?:top|start|beginning))\b"#,
                   options: .regularExpression) != nil
    }

    /// “Private session”, and out of it again.
    static func privacy(_ text: String) -> Bool? {
        let plain = Direction.plain(text).joined(separator: " ")
        if privateOff.matches(plain) { return false }
        return privateOn.matches(plain) ? true : nil
    }
    private static let secret = "(?:private|privat|privately|incognito|inkognito|secret|hemmelig)(?: (?:session|mode|listening|lytning|tilstand|sessionen))?"
    private static let privateOff = Phrase("(?:stop|end|leave|exit|quit|turn off|switch off|disable|slå|sluk(?: for)?|afslut|stop med)(?: (?:the|a|my|den|det))* \(secret)(?: fra)?|(?:the )?\(secret) (?:off|fra)|(?:start|begin) (?:learning|remembering)(?: again)?|(?:you can|you may) (?:remember|learn)(?: things)?(?: again)?|(?:husk|lær) (?:gerne )?igen|no longer private|ikke længere privat")
    private static let privateOn = Phrase("(?:(?:start|go|turn on|switch on|enable|begin|make this|keep this|slå|tænd(?: for)?|gå|start)(?: (?:the|a|en|et))? )?(?:the |a |en )?\(secret)(?: (?:on|til|please))?|off the record|(?:dont|do not|stop) (?:learn|learning|remember|remembering|save|saving|log|logging|track|tracking|keep|write down)(?: (?:anything|me|what i play|what i listen to|things|any of this))?(?: (?:from|for|during|in))?(?: (?:the next|this|an|a|what comes|the rest of|now))?(?: (?:hour|session|while|evening|night|day|next|bit|on|half hour|minutes))*"
        + "|(?:(?:lad være med at|du skal ikke) (?:huske|lære|gemme|notere)|(?:husk|gem|lær|noter) ikke)(?: (?:noget|det her|hvad jeg hører|noget af det her|noget nu))?(?: (?:den næste time|i aften|fra nu af))?|(?:husk|gem) (?:det her|noget af det her) ikke")

    /// “Never mind” takes back what they were about to say, too.
    static func isDropped(_ text: String) -> Bool {
        text.range(of: #"(?i)^\W*(?:never ?mind|cancel|scratch|forget|glem|drop it|lad være|as you were|actually don.?t|don.?t|annuller)\b"#, options: .regularExpression) != nil
    }
    static func isAboutBefore(_ text: String) -> Bool {
        text.range(of: #"\b(?:back|before|undo|cancel|never|mind|return|previous|was|were|earlier|old|forget|revert|restore|tilbage|før|fortryd|glem|forrige|gamle)\b"#, options: .regularExpression) != nil
    }

    /// “Play jazz, and don't remember it”: the jazz, once nobody takes notes.
    static func unremembered(_ utterance: String) -> String? {
        // “Like this, but don't save it” is about one song.
        guard let request = privateRequest(utterance), Direction.plain(request).count > 1, HeartCommand(request) == nil, PlayerCommand(request) == nil else { return nil }
        return request
    }

    /// Handle privacy before sending even the other half of a compound request.
    static func privateRequest(_ utterance: String) -> String? {
        let text = utterance.trimmingCharacters(in: CharacterSet(charactersIn: " .!?…").union(.newlines))
        let joins = text.matches(of: /(?i)(?:[,;:]\s*(?:(?:and|then|og|så) )?|\s+(?:and then|and|then|og så|og|så) )/)
        if let first = joins.first, privacy(String(text[..<first.range.lowerBound])) == true {
            return String(text[first.range.upperBound...])
        }
        if let last = joins.last, privacy(String(text[last.range.upperBound...])) == true {
            return String(text[..<last.range.lowerBound])
        }
        guard let match = text.wholeMatch(of: /(?i)(.{3,}?),? (?:(?:and |but |og |men )?(?:please )?(?:don['’]?t|do not|never) (?:remember|save|learn from|keep|log|record) (?:it|this|that|any of (?:it|this))|(?:but )?(?:off the record|in private|privately|in secret)|(?:og |men )?(?:husk|gem) det ikke|uden at (?:huske|gemme) (?:det|noget))/) else { return nil }
        return String(match.1)
    }

    /// Whether any word asks for something, so “aw, I love this band” isn't
    /// answered by starting the song again.
    static func asksForMusic(_ text: String) -> Bool {
        text.range(of: #"\b(?:play|put|queue|give|gimme|hear|want|need|more|another|other|else|again|version|original|live|instead|can|could|next|meant|said|by|not|no)\b"#,
                   options: .regularExpression) != nil
    }

    /// Words that point somewhere without naming it.
    static func isVague(_ text: String) -> Bool {
        let words = Set(text.split(separator: " ").map(String.init))
        return !words.isDisjoint(with: ["his", "her", "their", "theirs", "him", "them", "it", "this", "that", "these", "those", "same", "similar",
                                        "something", "anything", "one", "ones", "else", "more", "less", "without", "with"])
    }
}
