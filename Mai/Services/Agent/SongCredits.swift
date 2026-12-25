import Foundation
import FoundationModels

/// Who sang, wrote and produced a song, and what is written about the artist. It
/// comes from the music source, for the very recording that is on.
struct SongCredits: Decodable, Equatable, Sendable {
    struct Role: Decodable, Equatable, Sendable {
        let role: String
        let names: [String]
    }
    struct Artist: Decodable, Equatable, Sendable {
        var name: String?
        var about: String?
        var songs: [String] = []
    }

    var performers: [String] = []
    var writers: [String] = []
    var producers: [String] = []
    var others: [Role] = []
    var label: String?
    var artist: Artist?

    /// “Coldplay are a British rock band formed in London in 1997.” Some artists have
    /// an advertisement there instead, and that isn't an answer.
    var introduction: String? {
        guard let about = artist?.about, let first = about.firstMatch(of: /^(?:[^.!?]|\.(?!\s+[A-Z])|\.(?=\S))+[.!?]/).map({ String($0.output) }),
              (20...320).contains(first.count), first.firstMatch(of: /^[^,]{2,70}?(?:, [^,]{3,60},)? (?:is|are|was|were) (?:an?|the|one of)\b/) != nil else { return nil }
        return first
    }

    /// Nil when nothing says so. Someone who has died, and a band that has split up, are written about in the past tense.
    var isPast: Bool? {
        introduction?.firstMatch(of: #/ (is|are|was|were) (?:an?|the|one of)\b/#).map { $0.1 == "was" || $0.1 == "were" }
    }

    var isGroup: Bool {
        introduction?.firstMatch(of: /(?i)\b(?:band|duo|superduo|trio|group|supergroup|quartet|quintet|orchestra|ensemble|collective)\b/) != nil
    }
}

/// Questions about the people behind the song that is on. What isn't known is said out loud, never filled in.
enum CreditQuestion: Equatable {
    case writer, producer, singer, label, cover
    case who, alive, origin, knownFor
    /// “Who's on the saxophone?”
    case player(String)
    /// “What did she just sing?”
    case line
    case meaning
    /// Tempo, key and the like. Nobody has measured them.
    case measure
    /// Films, prizes, samples: true answers exist, but not here.
    case elsewhere

    init?(field: String) {
        switch field {
        case "writer", "composer": self = .writer
        case "producer": self = .producer
        case "singer": self = .singer
        case "label": self = .label
        case "cover": self = .cover
        case "who", "artist": self = .who
        case "origin": self = .origin
        case "alive": self = .alive
        case "knownFor": self = .knownFor
        case "line": self = .line
        case "meaning": self = .meaning
        case "measure", "tempo", "key": self = .measure
        case "elsewhere": self = .elsewhere
        case "saxophone", "guitar", "drums", "piano", "bass", "keyboard", "trumpet", "violin", "flute", "synth": self = .player(field)
        default: return nil
        }
    }

    init?(_ utterance: String) {
        let text = Direction.plain(utterance).joined(separator: " ")
        if let instrument = Self.instrument.capture(text) {
            self = .player(Self.players[instrument] ?? instrument)
            return
        }
        guard let question = Self.phrases.first(where: { $0.phrase.matches(text) })?.question else { return nil }
        self = question
    }

    /// Nil when it takes someone who knows more.
    func answer(about song: Track, from credits: SongCredits?, lyrics: TrackLyrics? = nil, at elapsed: Double = 0) -> String? {
        func list(_ names: [String]) -> String { names.formatted(.list(type: .and).locale(Locale(identifier: "en_GB"))) }
        func same(_ a: String, _ b: String) -> Bool { SongRequest.likeness(a, b) >= 0.85 }
        let artists = song.artist.components(separatedBy: ", ")
        switch self {
        case .writer:
            guard let writers = credits?.writers, !writers.isEmpty else { return nil }
            return "\(list(writers)) wrote it."
        case .producer:
            guard let producers = credits?.producers, !producers.isEmpty else { return nil }
            return "\(list(producers)) produced it."
        case .singer:
            // “Instant Crush” is by Daft Punk, and somebody else sings it.
            let guests = (credits?.performers ?? []).filter { name in !artists.contains { same($0, name) } }
            if !guests.isEmpty { return "That’s \(list(guests)), with \(song.leadArtist)." }
            guard artists.count > 1 else { return nil }
            return "That’s \(list(Array(artists.dropFirst()))), with \(artists[0])."
        case .player(let instrument):
            let names = (credits?.others ?? []).filter { $0.role.lowercased().contains(instrument) }.flatMap(\.names)
            return names.isEmpty ? nil : "\(list(names)) on \(instrument)."
        case .label:
            return credits?.label.map { "It’s on \($0)." }
        case .cover:
            if let first = SongLibrary.shared.original(of: song) {
                return first.isThis ? "No, this is the original, from \(first.year)." : "Yes. \(first.artist.capitalized) did it first, in \(first.year)."
            }
            guard let credits, !credits.writers.isEmpty else { return nil }
            let own = credits.writers.filter { writer in (artists + credits.performers).contains { same($0, writer) } }
            return own.isEmpty ? "I can’t say for sure. \(list(credits.writers)) wrote it." : "I’d say it’s their own. \(list(credits.writers)) wrote it."
        case .who, .origin:
            return credits?.introduction
        case .alive:
            guard let credits, let isPast = credits.isPast, let introduction = credits.introduction else { return nil }
            if credits.isGroup { return isPast ? "Not any more, as far as I know. \(introduction)" : "Yes, as far as I know." }
            return isPast ? "No, I’m sorry to say. \(introduction)" : "Yes, as far as I know."
        case .knownFor:
            let known = (credits?.artist?.songs ?? []).map { SongTitle($0) }
            var seen: Set<String> = [SongTitle(song.title).base], names: [String] = []
            for (title, text) in zip(known, credits?.artist?.songs ?? []) where seen.insert(title.base).inserted { names.append(text.replacing(/\s*[\(\[].*$/, with: "")) }
            return names.isEmpty ? nil : "\(list(Array(names.prefix(3)))), to begin with."
        case .line:
            guard let line = lyrics?.line(at: elapsed) else { return "I don’t have the words to this one." }
            return "“\(line.trimmingCharacters(in: .whitespaces))”"
        case .meaning, .elsewhere: return nil
        case .measure: return "I can’t measure that yet."
        }
    }

    /// What to say when nobody can tell.
    var shrug: String {
        switch self {
        case .writer: "I don’t know who wrote it. The credits don’t say."
        case .producer: "I don’t know who produced it. The credits don’t say."
        case .singer: "I don’t know who that is. The credits don’t say."
        case .player(let instrument): "I don’t know who plays the \(instrument). The credits don’t say."
        case .label: "I don’t know which label it’s on."
        case .cover: "I can’t say for sure."
        case .who, .origin, .alive: "I don’t know enough about them to say."
        case .knownFor: "I don’t know. Say “more by them” and we’ll find out."
        case .meaning: "I can’t say what it’s about. The words are on screen if you say “show the lyrics”."
        case .line: "I don’t have the words to this one."
        case .measure: "I can’t measure that yet."
        case .elsewhere: "I don’t know, and I won’t make it up."
        }
    }

    /// Whether the music source has to be asked.
    var needsCredits: Bool {
        switch self {
        case .line, .meaning, .measure, .elsewhere: false
        default: true
        }
    }

    // MARK: - Listening

    private static let it = "(?:this|it|that|the (?:song|track|tune)|den|det|sangen|denne|nummeret)(?: (?:song|one|track|tune|her|sang|nummer))*"
    private static let they = "(?:he|she|they|him|her|them|the (?:singer|artist|band|guys?|girls?|woman|man|group)|(?:this|that) (?:artist|band|singer|guy|group|woman|man|dude)|(?:these|those) (?:guys|people|girls|boys|musicians)|han|hun|de|ham|hende|dem|sangeren|bandet|kunstneren)"

    private static let players = [
        "sax": "saxophone", "guitars": "guitar", "drum": "drums", "keys": "keyboard", "keyboards": "keyboard", "guitarist": "guitar", "drummer": "drums", "bassist": "bass", "bass player": "bass", "pianist": "piano",
        "saxophonist": "saxophone", "trumpeter": "trumpet", "saxofon": "saxophone", "saxofonen": "saxophone", "guitaren": "guitar", "trommer": "drums", "trommerne": "drums", "bas": "bass", "bassen": "bass", "klaver": "piano", "klaveret": "piano", "trompet": "trumpet"
    ]
    private static let instrument = Phrase("(?:who(?:s| is| are|) (?:the (?:guy |one |person )?)?(?:on|playing|plays|doing|played)(?: the)? (sax(?:ophone)?|guitars?|bass|drums?|piano|keys|keyboards?|synth|trumpet|violin|cello|flute|harmonica|percussion|organ|trombone)"
        + "|who(?:s| is|re| are) the (guitarist|drummer|bassist|bass player|pianist|saxophonist|trumpeter)|hvem (?:spiller|er)(?: på)? (saxofon(?:en)?|guitar(?:en)?|trommer(?:ne)?|bas(?:sen)?|klaver(?:et)?|trompet))(?: (?:here|on|in|her|på|i) ?.*)?")

    private static let phrases: [(question: CreditQuestion, phrase: Phrase)] = [
        (.writer, Phrase("who (?:wrote|composed|penned|has written|made up)(?: \(it))?|who(?:s| is| was) the (?:song)?(?:writer|composer)(?: (?:of|behind) \(it))?|did \(they) write \(it)(?: (?:himself|herself|themselves|themself))?|who wrote the (?:lyrics|words|music)(?: .+)?"
            + "|hvem (?:har )?(?:skrevet|skrev|komponeret|komponerede)(?: \(it))?|har \(they) (?:selv )?skrevet \(it)(?: selv)?")),
        (.producer, Phrase("who (?:produced|mixed)(?: \(it))?|who(?:s| is| was) the producer(?: (?:of|on|behind) \(it))?|hvem (?:har )?(?:produceret|producerede)(?: \(it))?")),
        (.singer, Phrase("who(?:s| is| are) (?:the )?(?:singing|singer|vocalist|lead singer|voice|rapper|guest|rapping|featured)(?: (?:here|on|in|with|of) ?(?:\(it))?)?(?: (?:thats|its|that is|isnt|because|surely|det er) .+)?|who(?:s| is) (?:that|the) (?:voice|other (?:voice|singer))(?: .+)?|hvem er det der (?:synger|rapper)(?: (?:med|her))?")),
        (.label, Phrase("(?:what|which) (?:record )?label (?:is|put|released|did|brought|has) .+|whos the label|hvilket (?:plade)?selskab .+")),
        (.cover, Phrase("(?:is|was|isnt) \(it) (?:a |an |the )?(?:cover|original|remake)(?: (?:version|song|one))?(?: .+)?|is \(it) by the original artist|who (?:did|sang|made|recorded|had) (?:it |this |that )?(?:first|originally)|who(?:s| is) the original(?: .+)?|whose song is \(it)|er \(it) (?:et |en )?(?:cover|original(?:en)?|kopi)(?: .+)?|hvem (?:lavede|sang|indspillede) \(it) først")),
        (.alive, Phrase("(?:is|are) \(they) (?:still )?(?:alive|around|dead|together|active|living|making music)(?: .+)?|did \(they) (?:die|pass away|break up|split up)|when did \(they) (?:die|break up|split up|pass away)|lever \(they)(?: (?:stadig|endnu))?|er \(they) (?:stadig )?(?:i live|død|døde|sammen|aktive?)")),
        (.origin, Phrase("where (?:is|are|was|were) \(they) from|where (?:do|does|did) \(they) come from|what country (?:is|are) \(they) from|hvor (?:er|kommer) \(they) fra")),
        (.knownFor, Phrase("what (?:else )?(?:is|are) \(they) (?:else )?(?:known|famous) for|what else (?:have|has|did|do|does) \(they) (?:done|made|make|do|sung|sing|got|have)|what(?:s| is| are) (?:his|her|their) (?:biggest|best|most famous|best known|top|other|greatest) (?:hits?|songs?|tracks?|one)|what (?:other )?(?:songs|hits) (?:do|does|did|have|has) \(they) (?:have|done|made|make|got|sing)"
            + "|hvad er \(they) (?:ellers )?kendt for|hvilke (?:andre )?(?:sange|hits|numre) har \(they)(?: .+)?")),
        (.who, Phrase("who (?:is|are|was|were|re) \(they)|whos (?:he|she|that guy|the band|the artist|this guy|this band)|tell me (?:something |more |a bit |a little )*about \(they)|what do you know about \(they)|hvem er \(they)|fortæl(?: mig)?(?: noget| lidt| mere)* om \(they)")),
        (.meaning, Phrase("what(?:s| is) \(it) about|what(?:s| is) (?:he|she|they) singing about|what does \(it) mean|(?:explain|whats|what is) the (?:meaning|story|message) (?:of|behind|in) \(it)|(?:explain|translate) (?:\(it)|the lyrics|the words)(?: (?:for|to) me)?|hvad handler \(it) om|hvad betyder (?:\(it)|teksten)|(?:oversæt|forklar) (?:\(it)|teksten)")),
        (.line, Phrase("what (?:did|does|was|is) (?:he|she|they|it|the singer) (?:just )?(?:sing|sang|say|said|singing|saying)(?: .+)?|what was that (?:line|lyric|word)|what were those words|hvad (?:synger|sang|sagde) (?:han|hun|de|den)(?: lige)?(?: nu| der)?")),
        (.measure, Phrase("(?:what|which) (?:is the |is |are the |the )*(?:key|tempo|bpm|time signature|meter|chords?|pitch|scale)(?: .+)?|whats the (?:key|tempo|bpm|time signature|meter|chords?|beat)(?: .+)?|how (?:fast|many (?:bpm|beats)) (?:is )?.*|why (?:does|is) \(it) (?:feel|sound)?(?: so)? ?(?:off balance|odd|strange|weird|uneven)(?: .+)?|hvad er tempoet(?: .+)?|hvilken (?:toneart|takt(?:art)?) .+|tæller de .+")),
        (.elsewhere, Phrase("(?:what|which) (?:movie|film|show|series|game|ad|commercial)(?: .+)?|(?:is|was) \(it) (?:in|from|used in|on) (?:a |an |the )?(?:movie|film|show|series|game|soundtrack|ad|commercial)(?: .+)?|where do i know \(it) from|did \(it) win .+|(?:did|has) \(it) (?:chart|been|get|reach) .+|(?:what|which) (?:other )?(?:track|song)s? (?:samples?|does \(it) sample) ?.*|is \(it) a sample|is \(it) better than .+"
            + "|hvilken (?:film|serie|reklame) .+|har \(it) vundet .+"))
    ]
}

/// What a song seems to be about, read from its words by the model on the phone.
/// The words stay here.
enum SongMeaning {
    static func sentence(for lyrics: TrackLyrics?, within limit: Duration = .seconds(9)) async -> String? {
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        guard let lyrics, case .available = model.availability else { return nil }
        let words = (lyrics.plainLines.isEmpty ? lyrics.syncedLines.map(\.text) : lyrics.plainLines).joined(separator: "\n")
        guard words.count > 80 else { return nil }
        return await withTaskGroup(of: String?.self) { group in
            group.addTask {
                let session = LanguageModelSession(model: model, instructions: "You read song lyrics and say in one plain English sentence of at most 25 words what the song is about. Use only the lyrics. Don't quote them, don't name the song, and don't praise it. Start with “It seems to be about”.")
                return try? await session.respond(to: "Lyrics:\n" + words.prefix(2400), options: GenerationOptions(temperature: 0.2, maximumResponseTokens: 70)).content
            }
            group.addTask { try? await Task.sleep(for: limit); return nil }
            defer { group.cancelAll() }
            guard let said = await group.next() ?? nil else { return nil }
            let line = said.trimmingCharacters(in: .whitespacesAndNewlines)
            return line.hasPrefix("It seems") && line.count < 260 ? line : nil
        }
    }
}
