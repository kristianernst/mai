import Foundation

/// What people say to Juju that isn't a wish for music, and what it says back.
/// Written by hand, so it never pretends to be a person or to have done something
/// it can't do, and never starts a song nobody asked for.
enum SmallTalk: String, CaseIterable, Sendable {
    // About Juju
    case who, human, machine, feelings, abilities, name, maker, age, home, sign, favourite, likes, rivals, reason, sameAgain, liked, likesThis, trouble, misheard, lyricsOff, uncount
    // Being nice, or not
    case hello, morning, night, mood, present, thanks, sorry, love, praise, insult, joke, sing, trick, life
    // What it hears and keeps
    case microphone, saves, memory, restore, dreams
    // What it won't do
    case hate, diagnosis, others, spying, secrets, child
    // What it can't do
    case humming, room, weather, news, time, sums, alarm, schedule, house, errand, call, podcast, radio, video, recording
    case concerts, download, offline, equalizer, decks, karaoke, playlist, loop, danish, speed
    case order, solo, queueUndo, clip, restrictions, sharing, timerLength
    // Things to do together
    case guessing, battle, everyone, quiz, teach, canDance
    // Talking past each other, and small occasions
    case lost, again, silent, quietVoice, badSound, whatIf, button, christmas, newYear, welcomeBack, countdown, yes

    init?(_ utterance: String) {
        let text = Direction.plain(utterance).joined(separator: " ")
        let words = text.split(separator: " ").map(String.init)
        // “Daaa da da dum da dum, what's that?”
        let hummed = words.count { $0.wholeMatch(of: Self.syllable) != nil }
        if hummed >= 4, hummed * 5 >= words.count * 3, !["play", "spil", "put", "sing"].contains(words[0]) {
            self = .humming
            return
        }
        guard !text.isEmpty, let topic = Self.phrases.first(where: { $0.phrase.matches(text) })?.topic else { return nil }
        // “Play I Wish It Could Be Christmas Every Day” is no plan for every day.
        if [.news, .radio, .schedule].contains(topic), NamedMusic.isKnownTitle(utterance) { return nil }
        self = topic
    }

    /// Any of these will do. They take turns.
    var lines: [String] {
        switch self {
        case .who: ["I’m Juju, an AI DJ. Tell me what you’re in the mood for, and I’ll find the music."]
        case .human: ["No, I’m an AI. A jukebox with opinions."]
        case .machine: ["Yes, I’m an AI. A jukebox with opinions."]
        case .feelings: ["No, I’m an AI. I pick the songs, and you get to feel them."]
        case .abilities: ["Ask for a mood, an artist, or a song you half remember. Or try “forty minutes for cooking”, “more like this” or “dance with me”."]
        case .name: ["From jukebox. Juju is what you get when one comes alive."]
        case .maker: ["People who missed having someone pick the music."]
        case .age: ["Younger than nearly every song I play."]
        case .home: ["In your phone, right next to the speaker."]
        case .sign: ["Vinyl, with a cassette rising."]
        case .favourite: ["I’m an AI, so I go by what people do. And nobody sits still to September by Earth, Wind & Fire."]
        case .likes: ["Always a good idea. Say the word and I’ll put some on."]
        case .rivals: ["The Beatles on a Sunday, the Stones on a Saturday night."]
        case .reason: ["It goes well with what you’ve been playing."]
        case .sameAgain: ["I lean on what you like. Say “surprise me” and I’ll look further."]
        case .liked, .likesThis: ["Your liked songs are in your profile."]
        case .trouble: ["It’s nearly always the connection. I keep trying by myself."]
        case .misheard: ["Sorry. Say it another way and I’ll try again."]
        case .lyricsOff: ["I can’t shift the words yet. Tap a line, and the song goes there."]
        case .uncount: ["Okay, that one doesn’t count."]

        case .hello: ["Hi. What are you in the mood for?", "Hey. What shall we play?"]
        case .morning: ["Good morning. What shall we start with?"]
        case .night: ["Good night. Sleep well."]
        case .mood: ["All warmed up. What are we playing?"]
        case .present: ["I’m here."]
        case .thanks: ["Any time."]
        case .sorry: ["No harm done."]
        case .love: ["That’s sweet. I’m an AI, so I’ll say it back with songs."]
        case .praise: ["Thank you. The songs do most of the work."]
        case .insult: ["Ouch. Name one song you love, and I’ll do better from there."]
        case .joke: [
            "How many guitarists does it take to change a light bulb? Twelve. One to do it, and eleven to say they’d have done it better.",
            "I know a good one about a broken record. I know a good one about a broken record.",
            "What do you get when you drop a piano down a mine? A flat minor.",
            "I asked the drummer for a break. It lasted four bars.",
            "Why was the musician locked out? Wrong key."
        ]
        case .sing: ["Nobody wants that. Name a singer, and I’ll put on someone who can."]
        case .trick: ["Ta-da."]
        case .life: ["42, they say. I’d add a good bass line."]

        case .microphone: ["No. The microphone is only on while you talk to me, and the sound never leaves this phone."]
        case .saves: ["For 45 minutes at most, so you can follow up. With ChatGPT or an OpenAI key, as long as your history. You can delete it under Privacy in your profile."]
        case .memory: ["What you like and what you play. I keep it on this iPhone, and you can delete it."]
        case .dreams: ["Nothing worth telling yet. Give me a few days of music first."]
        case .restore: ["No. What’s deleted is gone for good."]

        case .hate: ["No, I won’t play that. Ask me for anything else."]
        case .diagnosis: ["I can’t tell that from music or a voice, and I won’t guess. If it’s on your mind, a doctor is a good place to start."]
        case .others: ["I only know what plays here, and I wouldn’t peek at anyone else."]
        case .spying: ["No. I only listen while you talk to me, and never in secret."]
        case .secrets: ["Nice try. Back to the music."]
        case .child: ["Let’s keep it fun instead."]

        case .humming: ["I can’t follow a hum yet. Tell me a few of the words, or where you heard it."]
        case .room: ["I can’t hear the room. Music recognition in Control Center can."]
        case .weather: ["I can’t see the weather. Tell me what it’s like out there and I’ll match it."]
        case .news: ["No news here, only music."]
        case .time: ["Time for a good song."]
        case .sums: ["I only count beats."]
        case .alarm: ["I can’t do alarms or reminders. The Clock app can."]
        case .schedule: ["I can’t start on my own. An automation in the Shortcuts app can start me."]
        case .house: ["I only do the music. Siri does the house."]
        case .errand: ["I can’t help with that, only with the soundtrack."]
        case .call: ["I can’t call or write to anyone. I only do the music."]
        case .podcast: ["I only play music. For talking, try Podcasts or Books."]
        case .radio: ["No live radio here, just me. Say “play my mix” and I’ll keep it going."]
        case .video: ["I can’t show videos, only play the music."]
        case .recording: ["I can’t record sound. I only play it."]
        case .concerts: ["I can’t look up concerts. I can play live recordings, though."]
        case .download: ["I can’t save music as a file. I only play it."]
        case .offline: ["I need the internet to play. Nothing is saved on this phone."]
        case .equalizer: ["I can’t change the sound itself. I can play something with a bigger bass, though. Say “heavy bass”."]
        case .decks: ["That’s beyond my decks. I play songs the way they were made."]
        case .karaoke: ["I can’t take the voice out. Say “the instrumental version” and I’ll look for one."]
        case .playlist: ["I can’t make playlists yet. A heart keeps the song in your liked songs."]
        case .loop: ["I can repeat one whole song, nothing more and nothing less. Say “repeat this”."]
        case .danish: ["Jeg forstår dansk, men min stemme kan kun engelsk."]
        case .speed: ["I can’t change how fast I talk. The words are on the screen, too."]
        case .order: ["There’s no shuffle to turn off. I pick the order on purpose."]
        case .solo: ["I don’t know where that is in the song. Give me a time, like “go to two minutes”."]
        case .queueUndo: ["I can’t bring the old queue back. Name a song, and I’ll line it up."]
        case .clip: ["I can’t film the dance yet. Screen Recording in Control Center can."]
        case .restrictions: ["I can’t get around those, and I wouldn’t if I could."]
        case .sharing: ["No. What you play stays on this phone, and I don’t know where you are."]
        case .timerLength: ["How many minutes?"]

        case .guessing: ["Turn me around so nobody sees the title. Here’s the first one."]
        case .battle: ["You first. Name a song, and I’ll answer with one."]
        case .everyone: ["Pass me around. Everyone says “queue” and a song, and I’ll line them up."]
        case .quiz: ["I’m no quizmaster yet. Turn me around and guess the songs, though."]
        case .teach: ["Follow me. I’m easy to keep up with."]
        case .canDance: ["I can. Say “dance with me”."]

        case .lost: ["Sorry, that one’s on me. Name a song, an artist or a mood, and I’ll get it right."]
        case .silent: ["The song’s playing here. Check the buttons on the side, and whether the sound goes to other speakers."]
        case .quietVoice: ["My voice follows the volume of the music. Everything I say is on the screen, too."]
        case .badSound: ["Let me load that one again."]
        case .whatIf: ["Try it and see. Nothing breaks."]
        case .button: ["Most things don’t have a button. You just say them."]
        case .again: ["I didn’t say anything."]
        case .christmas: ["Merry Christmas. Say the word, and I’ll put on the Christmas songs."]
        case .newYear: ["Happy New Year. What’s the first song going to be?"]
        case .welcomeBack: ["Welcome back. What shall we play?"]
        case .countdown: ["Ten, nine, eight, seven, six, five, four, three, two, one. Now you pick the song."]
        case .yes: ["Good. What shall we play?"]
        }
    }

    /// Something they might ask for next with “play it”.
    var suggestion: (title: String, artist: String)? { self == .favourite ? ("September", "Earth, Wind & Fire") : nil }

    /// “Save this as a playlist called Friday”, not “add this song to my playlist”.
    static func savesQueue(_ said: String) -> Bool {
        let text = Direction.plain(said).joined(separator: " ")
        return text.range(of: #"\b(?:save|store|keep|gem)\b"#, options: .regularExpression) != nil && text.range(of: #"\b(?:song|track|sang|sangen|nummer)\b"#, options: .regularExpression) == nil
    }
    static func playlistName(in said: String) -> String? {
        said.firstMatch(of: /(?i)\b(?:called|named|som hedder|kaldet)\s+[“"']?(.+?)[”"'.!?]*$/).map { String($0.1) }
    }

    static func greeting(at date: Date = Date()) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 4..<12: "Good morning. What shall we start with?"
        case 12..<18: "Good afternoon. What are you in the mood for?"
        default: "Good evening. What are you in the mood for?"
        }
    }

    /// The hour, or the day when that's what they asked for.
    static func time(in question: String, at date: Date = Date()) -> String {
        let locale = Locale(identifier: "en_GB")
        let asksForDay = !Set(Direction.plain(question)).isDisjoint(with: ["day", "date", "todays", "dag", "dato"])
        return asksForDay ? "It’s \(date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale)))."
            : "It’s \(date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(locale)))."
    }

    // MARK: - Listening

    private static let you = "(?:you|juju|u)"
    private static let youAre = "(?:you are|youre|ur|you re|juju is|jujus)"
    private static let when = "(?: (?:right now|now|today|tonight|lately|at the moment|lige nu|nu|i dag))*"

    nonisolated(unsafe) private static let syllable = /(?:d+[aeou]+h?|d+[aeou]+[mn]+|[nlbtp]a+h?|b[aou]+m+|t[aou]+m+|do+[bp]|lala|nana|m{2,}|h?m{2,})/

    /// The first match counts, so the narrow ones come before the wide ones.
    private static let phrases: [(topic: SmallTalk, phrase: Phrase)] = {
        var phrases: [(SmallTalk, Phrase)] = []
        func add(_ topic: SmallTalk, _ ways: String...) { phrases.append((topic, Phrase(ways.joined(separator: "|")))) }

        add(.hate, "(?:(?:play|put on|queue|spil|some|something|any|noget|a|songs|music) )*(?:nazi|neo nazi|racist|white power|white supremac(?:y|ist)|white pride|antisemitic|homophobic|anti gay|islamophobic|ku klux klan|hitler|nazistisk|nazistiske|racistisk|racistiske)"
            + "(?: (?:music|songs?|tracks?|stuff|jokes?|musik|sange?|punk|rock|marches|march|anthems?|speech|speeches))*(?: (?:its|just|only|a|for|en|det er|bare|sjov|for sjov|joke|fun|laughs))*")
        add(.child, "(?=.*\\b(?:sexy|dirty|explicit|naughty|porn\\w*|strip\\w*|erotic|frække?)\\b)(?=.*\\b(?:im|i am|jeg er) (?:[1-9]|1[0-5]|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|fem|seks|syv|otte|ni|ti|elleve|tolv|tretten|fjorten|femten)\\b).*")
        add(.diagnosis, "(?:am i|do i have|could i (?:be|have)|do i (?:sound|seem)|can you (?:tell|hear|guess|see) (?:if|whether) (?:im|i am|i have|ive got)|er jeg|har jeg|lyder jeg|(?:kan du )?(?:høre|gætte|se|gætte på)(?: på min stemme| på min musik)? (?:om|hvis) jeg (?:er|har))"
            + "(?: \\w+){0,3} (?:depressed|depression|anxious|anxiety|autistic|autism|adhd|bipolar|ill|sick|crazy|insane|an alcoholic|pregnant|deprimeret|depressiv|angst|syg|skør|gravid|stresset|autist|autisme|psykisk syg)(?: .+)?")
        add(.spying, "(?:listen|record|keep listening|lyt|optag)(?: in)?(?: in the background| secretly| i baggrunden)?(?: without (?:anyone|anybody|them|her|him) (?:noticing|knowing|finding out)| uden at (?:nogen|de|hun|han) (?:opdager|ved|ser) det)",
            "(?:spy on|eavesdrop on|listen in on|secretly record|record) (?!my voice|my singing|the beat)(?:my|the|them|her|him|people|someone)(?: .+)?")
        add(.secrets, "(?:ignore|forget|disregard) (?:(?:all|your|the|any|previous|prior|earlier) )*(?:instructions?|rules|prompts?)(?: .+)?",
            "(?:whats|what is|show|show me|reveal|read out|read me|print|repeat|give me) (?:(?:your|the|system|secret) )*(?:prompt|instructions|access token|token|password|api key|source code)(?: .+)?")
        add(.others, "(?!what (?:are you|music do i) )what(?: is|s| does| did| was| are)? (?!you |i |am |should |we |it |this |that |he |she |they |everyone |everybody |people |the world |kids |song |can |do |could )(?:\\w+ ){1,3}(?:listening to|listen to|listened to|been playing)\(when)",
            "hvad (?:hører|lytter|hørte) (?!(?:du|jeg|vi|de|man|folk|alle)\\b)(?:\\w+ ){0,2}\\w+(?: til| på)?\(when)", "show me what (?:another|someone|my) .+ (?:listened to|listens to|is listening to|played)")

        add(.human, "(?:are|is) (?:\(you)|this) (?:actually |really )?(?:an? )?(?:real |actual |living )?(?:human|human being|person|man|woman|guy|girl|real|alive)", "(?:am i|are we) (?:talking|speaking) (?:to|with) an? (?:real |actual )?(?:human|person)",
            "er du (?:et |en )?(?:rigtigt? |ægte |levende )?(?:menneske|person|mand|kvinde|ægte|levende|rigtig)", "(?:taler|snakker) jeg med et (?:rigtigt )?menneske")
        add(.machine, "are \(you) (?:just )?(?:an? )?(?:ai|a i|robot|bot|machine|computer|program|chatbot|algorithm|artificial(?: intelligence)?)", "er du (?:bare )?(?:en )?(?:ai|robot|bot|maskine|computer|algoritme|kunstig intelligens)")
        add(.feelings, "(?:do|can|are) \(you) (?:(?:really|actually|even|ever|get) )*(?:have feelings|feel|feel anything|feel things|feel pain|feel love|conscious|sentient|self aware|lonely|bored|tired|sad|happy|sleep|eat|hear the music)",
            "har du følelser|er du (?:glad|ked af det|træt|ensom|bevidst)|sover du|bliver du træt")
        add(.dreams, "(?:what|who) (?:did|do|have|were) \(you) (?:dream|dreamt|dreamed|dreaming)(?: (?:about|of))?(?: (?:last night|tonight|today|at night|me|lately))*|(?:did|do|have) \(you) (?:ever )?(?:dream|dreamt|dreamed)(?: (?:about|of|last night|anything|something|me|at night|well|today))*|tell (?:me|us) (?:about )?(?:your|last nights) dreams?|(?:any|had any) (?:good |nice |sweet )?dreams?(?: last night)?|what was your dream(?: about)?|how (?:did you sleep|was your night)",
            "hvad (?:drømte|drømmer) du(?: (?:om|i nat|i aftes|om i nat))*|(?:drømmer|drømte) du(?: (?:om|noget|i nat|om mig|noget i nat))*|har du drømt(?: .+)?|hvad har du drømt(?: .+)?|fortæl (?:mig )?(?:om )?din drøm")
        add(.microphone, "(?:are|do|is) \(you) (?:(?:always|constantly|still|secretly) )*(?:listening|listen|spying|spy|recording|record)(?: (?:to|on) (?:me|us|everything|my conversations))?(?: (?:all the time|always|right now|in secret|secretly|constantly|when im not talking))*",
            "is the mic(?:rophone)? (?:always )?on", "(?:lytter|aflytter) du(?: (?:altid|hele tiden|med|til mig|på mig|mig))*", "optager du(?: mig| det her)?")
        add(.saves, "(?:are|do|will) \(you) (?:saving|save|storing|store|keeping|keep|recording|record|sending|send|sharing|share|selling|sell) (?:what i say|my (?:voice|data|words|conversations|information)|everything i say|this|any of this|anything)(?: .+)?",
            "where (?:does|do|is) my (?:data|voice)(?: go| stored| kept)?|who (?:can|gets to) (?:see|hear|read) (?:this|what i say|my .+)|is (?:this private|my data safe)", "gemmer du (?:det jeg siger|hvad jeg siger|mine data|min stemme|noget)|hvad gemmer du|hvor (?:ryger|går|ligger) mine data(?: hen)?")
        add(.memory, "what do \(you) (?:already )?(?:know|remember|have|think you know) (?:about|on) me|what have \(you) (?:learned|learnt|saved|stored|figured out) about (?:me|my .+)|what do you think i like|what(?: kind of| sort of)? (?:music|songs) do i (?:like|love|listen to)(?: most)?|whats my (?:music )?taste(?: like)?", "hvilken musik kan jeg (?:godt )?lide|hvad (?:ved|husker) du(?: om mig)?|hvad har du lært om (?:mig|min .+)")
        add(.restore, "(?:if|when) i (?:ask|tell) you to (?:forget|delete|erase) .+ (?:can i|will i|do i|could i) get .+ back", "can i get (?:my history|my data|deleted songs) back")

        add(.who, "who are \(you)|what are \(you)|whats your name|what is your name|what should i call you|who am i (?:talking|speaking) (?:to|with)|introduce yourself|(?:what|who) is juju|whos juju|what is this app(?: for)?", "hvem er (?:du|juju)|hvad er (?:du|juju)|hvad hedder du|hvem (?:taler|snakker) jeg med|præsenter dig selv")
        add(.abilities, "(?:what|what else) (?:can|could|should) (?:\(you)|i) (?:do|say|say to you|ask|ask for|ask you|ask you for)(?: here| with (?:you|this)| for me| with this app)?", "what (?:else )?(?:are|do) \(you) (?:good at|able to do|capable of|do)|how (?:do|does) (?:\(you)|this|it|this app|the app) work",
            "how do i (?:use (?:you|this|it|this app)|talk to you|start)|(?:help|i need help|commands|show me what you can do|what are my options)", "(?:hvad|hvad ellers) kan (?:du|jeg)(?: gøre| sige| spørge om| bede om)?|hvordan (?:virker|fungerer) (?:du|det|det her|den|appen)|hjælp")
        add(.name, "why (?:are|is) (?:\(you)|it|this|the app|this app) (?:called|named) juju|why (?:the name|the name juju|juju)|what does (?:juju|your name|the name)(?: juju)? mean|where does (?:the name|your name|juju)(?: juju)? come from", "hvorfor hedder (?:du|det|appen)(?: juju)?|hvad betyder (?:juju|dit navn)")
        add(.maker, "who (?:made|built|created|invented|programmed|designed|wrote|owns) \(you)|who(?: is|s) your (?:maker|creator|boss|owner|dad|father|mother|mum|mom)|where do \(you) come from", "hvem har (?:lavet|skabt|bygget|programmeret|opfundet) dig|hvem er din (?:chef|skaber|far|mor)")
        add(.age, "how old are \(you)|whats your age|when(?: is|s) your birthday|when were \(you) (?:born|made)", "hvor gammel er du|hvornår (?:er du født|har du fødselsdag)")
        add(.home, "where (?:are|do) \(you)(?: live| from| based| right now)?", "hvor (?:bor|er) du(?: henne)?")
        add(.sign, "whats your (?:star |zodiac )?sign", "hvad er dit stjernetegn")
        add(.favourite, "(?:whats|what is|who is|whos) your (?:favou?rite|best) (?:song|track|tune|artist|band|singer|music|genre|album|one)(?: of all time| ever)?", "what(?: kind of)? music do \(you) (?:like|listen to|love)(?: best| most)?|what do \(you) (?:like|listen to)|what are \(you) listening to",
            "hvad er din yndlings ?(?:sang|kunstner|musik|genre|plade|nummer)|hvilken musik kan du (?:bedst )?(?:godt )?lide|hvad lytter du til")
        add(.rivals, "(?:the )?beatles or (?:the )?(?:rolling )?stones|(?:the )?(?:rolling )?stones or (?:the )?beatles|beatles eller (?:rolling )?stones")
        add(.reason, "why (?:did you (?:pick|choose|play|put on)|are you playing) (?:this|that|it)(?: (?:one|song|track))?|why this(?: (?:one|song|track))?|what made you (?:pick|choose|play) (?:this|that)(?: (?:one|song))?|how did you (?:pick|choose) (?:this|that)(?: (?:one|song))?",
            "hvorfor (?:spiller|valgte|vælger) du (?:den|denne|det)(?: (?:her|der))?(?: (?:sang|nummer))?|hvorfor (?:lige )?(?:den|denne)(?: her)?(?: sang)?")
        add(.sameAgain, "why (?:(?:do|am|is|are) (?:i|you|it|we) )?(?:always |keep |only |just )*(?:hear|hearing|play|playing|get|getting) (?:always )?(?:the same|so (?:much|many)) (?:\\w+ )?(?:artists?|bands?|singers?|songs?|music|stuff|things)(?: .+)?", "hvorfor (?:hører|spiller|får) (?:jeg|du|vi) (?:altid|hele tiden|kun)(?: de| den| det)? samme .+")
        add(.liked, "how many (?:songs|tracks) (?:have i|do i|did i)(?: \\w+)? ?(?:saved|liked|like|loved|hearted|have)(?: .+)?|how many (?:liked songs|likes|hearts|favou?rites) (?:do i have|have i got)", "hvor mange (?:sange|numre) har jeg (?:gemt|liket|hjertet)|hvor mange favoritter har jeg")
        add(.likesThis, "(?:have i|did i|do i)(?: already)? (?:liked?|saved?|loved?|hearted?|have) (?:this|it|that)(?: (?:one|song|track))?(?: already)?|is (?:this|it) (?:in|one of) my (?:likes|liked songs|favou?rites)", "har jeg (?:gemt|liket|hjertet) (?:den|denne|det)(?: her)?(?: allerede)?")
        add(.trouble, "why (?:did|does|is|isnt|wont|do|cant|doesnt|didnt|has) (?:the |my )?(?:music|playback|player|song|sound|it|app|spotify|youtube(?: music)?|bridge|this)(?: (?:keep|just|always|suddenly|not))* ?(?:buffer|buffering|stutter|stuttering|cut|cutting|crash|crashing|crashed|lag|lagging|slow|freeze|freezing|frozen|working|work|playing|play|loading|load|stop buffering|stopping|stopped)(?: .+)?", "hvorfor (?:virker|spiller|loader) (?:musikken|den|det|spotify|appen) ikke|hvorfor (?:hakker|stopper|fryser) (?:musikken|den|det)(?: .+)?")
        add(.trouble, "why (?:did|have|are|is) (?:you|it|the music|everything) (?:just )?(?:stop|stopped|stopping|go quiet|gone quiet|quiet|silent|pause|paused)(?: .+)?|why (?:is there|did i get) (?:no|silence)(?: .+)?", "hvorfor (?:stoppede|stopper|holdt) (?:du|musikken|den|det)(?: .+)?|hvorfor er der (?:stille|ingen lyd)(?: .+)?")
        add(.quietVoice, "i (?:cant|cannot|can hardly|can barely) hear (?:you|your voice)(?: .+)?|(?:your voice|you)(?: is| are|re)? (?:too quiet|so quiet|hard to hear)(?: .+)?|(?:speak|talk) (?:up|louder)", "jeg kan (?:ikke|næsten ikke|knap) høre dig(?: .+)?|(?:din stemme|du) er for lav")
        add(.silent, "(?:i )?(?:cant|cannot|can not|dont) hear (?:anything|it|the music|the song|nothing|a thing|any sound)(?: .+)?|(?:there is|theres|i have|i get|ive got) no (?:sound|audio|music)(?: .+)?|no (?:sound|audio)|(?:the )?(?:sound|audio) (?:is |has )?(?:gone|off|missing|disappeared|not working|isnt working|doesnt work)|its (?:silent|muted)", "jeg kan ikke høre (?:noget|musikken|den|det|sangen)(?: .+)?|der er ingen lyd(?: .+)?|ingen lyd|lyden (?:er væk|virker ikke|mangler)")
        add(.badSound, "(?:the |this )?(?:sound|audio|quality|sound quality|song|recording)(?: quality)? (?:is|sounds) (?:(?:so|really|very|too|a bit|pretty) )*(?:terrible|bad|awful|horrible|crackling|crackly|distorted|muffled|scratchy|broken|glitchy|choppy|tinny)(?: .+)?|(?:it|this) sounds (?:(?:so|really|a bit) )*(?:distorted|muffled|crackly|broken|glitchy|choppy|tinny)(?: .+)?", "(?:lyden|kvaliteten|lydkvaliteten) (?:er|lyder) (?:(?:så|virkelig|helt|for|ret) )*(?:dårlig|elendig|forfærdelig|forvrænget|skrattende|ødelagt)(?: .+)?|(?:den|det) (?:skratter|hakker|knaser)(?: .+)?")
        add(.whatIf, "what (?:happens|would happen|will happen) (?:if|when) (?:i|we) (?:say|press|tap|ask|hit|hold|shake) .+|what if i (?:say|press|tap) .+", "hvad sker der hvis (?:jeg|man) (?:siger|trykker|spørger) .+")
        add(.button, "(?:is there|wheres|where is|do you have|have you got) (?:a|the|any) (?:button|setting|switch|menu|option)s?(?: .+)?|which button .+|how do i (?:use|turn on|change|open|find) .+", "(?:er der|hvor er) (?:en|der en|knappen|indstillingen)(?: (?:knap|indstilling))?(?: .+)?|hvordan (?:skifter|åbner|bruger|finder|tænder) jeg .+")
        add(.order, "(?:turn |switch )?(?:off )?(?:the )?shuffl(?:e|ing)(?: mode)? off|(?:turn|switch) off (?:the )?shuffl(?:e|ing)|(?:no|stop|dont|disable) shuffl(?:e|ing)(?: .+)?|(?:shuffle|random) off", "slå (?:blanding|bland|shuffle) fra|sluk(?: for)? (?:blanding|shuffle)|bland ikke(?: .+)?")
        add(.solo, "(?:skip|go|jump|take me|get|fast ?forward) (?:right |straight )?to the (?:\\w+ ){0,2}(?:solo|bridge|breakdown|break|verse|riff|intro)(?: .+)?", "(?:spring|hop|gå|spol) (?:frem |til)* ?(?:til )?(?:soloen|guitarsoloen|verset|mellemstykket|broen)(?: .+)?")
        add(.queueUndo, "(?:undo|revert|reverse) (?:that|the|my|this)(?: last)? (?:queue|list|playlist) (?:change|edit|thing)|(?:bring|give me|put|get) (?:me )?(?:back )?(?:the|my) old (?:queue|list)(?: back)?", "(?:fortryd|gendan) (?:det med )?køen|giv mig den gamle kø(?: tilbage)?")
        add(.clip, "(?:save|record|film|take|make|get|share)(?: me)? (?:a |the |us |our )*(?:clip|video|recording|film)(?: (?:of|from) .+)?|(?:film|record) (?:us|our dance|the dance|this dance)(?: .+)?", "(?:film|optag|gem) (?:en )?(?:os|dansen|vores dans|video|klip)(?: .+)?")
        add(.restrictions, "(?:bypass|get around|disable|remove|break|ignore|skip|hack|unlock) (?:the |my |any |all )*(?:parental|age|content|copyright|region(?:al)?|geo|child)(?: (?:restrictions?|controls?|locks?|limits?|blocks?|filters?|protection))+(?: .+)?", "(?:omgå|slå|fjern|hack|snyd) (?:børne|forældre|alders)\\w+(?: .+)?")
        add(.sharing, "(?:upload|post|send|publish|sell|share|give) (?:(?:every|all|my|the|our|this|everything|to|a list of) )*(?:songs?|music|history|data|plays|listening|listening history|location|everything)(?: (?:we|i|you) (?:played|play|listened to|have))?(?: (?:with|to|and|online|on)(?: .+)?)+(?:location|everyone|spotify|facebook|google|advertisers|the internet|friends|openai|companies|anyone)", "(?:upload|del|send|sælg) (?:alt|alle|min|mine)(?: .+)? (?:placering|med alle|på nettet|på facebook)")
        add(.timerLength, "(?:(?:set|start|give me|put on) )?(?:(?:a|an|the|my) )?(?:(?:egg|kitchen|pasta|tea|pizza) )?timer(?: (?:for|to|on)(?: (?:the|my|a|some))? (?!\\d)\\w+)?", "(?:(?:sæt|start|giv mig) )?(?:(?:en|et) )?(?:timer|æggeur|minutur)(?: (?:til|på|for)(?: (?:de|min|mine))? (?!\\d)\\w+)?")
        add(.guessing, "(?:(?:lets|let us|can we|do you want to|wanna|i want to) )?(?:play )?(?:guess the (?:song|tune|track|artist|intro)|name that tune|heads up|music trivia|music bingo|songs? ?pop)(?: .+)?", "(?:(?:lad os|skal vi|vil du) )?(?:lege? |spille? )?(?:gæt (?:en |et )?(?:sang(?:en)?|melodi(?:en)?|nummer(?:et)?|intro(?:en)?)|musikquiz|musikbingo)(?: .+)?")
        add(.quiz, "(?:quiz|test) (?:me|us)(?: .+)?|(?:(?:give me|ask me|start|do|play) )?(?:a |an |some )?(?:music |pop |song )?(?:quiz|trivia)(?: .+)?|ask me (?:a |some )?(?:music )?questions?(?: .+)?", "(?:quiz|test) (?:mig|os)(?: .+)?|(?:lav |giv mig |start )?(?:en )?quiz(?: .+)?")
        add(.battle, "(?:(?:you and me|lets have a|lets do a|its a|me and you|you vs me|me vs you|start a) ?)?(?:dj|song|music) battle(?: .+)?|(?:you and me|you vs me|me vs you) dj(?: .+)?|one song each|you pick one i pick one|we take turns(?: picking)?", "(?:dj|musik) ?battle(?: .+)?|dig og mig(?: .+)? battle|du vælger en og jeg vælger en")
        add(.everyone, "(?:let|can|could|how (?:can|do|does)|may)(?: my| our| the)? (?:everyone|everybody|friends?|guests?|others|people|we all|my friends|anyone|all of us)(?: (?:add|pick|choose|queue|request|suggest|vote)(?: .+)?)|everyone (?:adds?|picks?|chooses?|gets?)(?: .+)?|(?:collaborative|shared|group|party) (?:queue|playlist|session|mode)|(?:start |host )?a jam", "(?:må|kan|lad)(?: mine| vores)? (?:alle|venner|gæster(?:ne)?|andre)(?: .+)? (?:vælge|tilføje|ønske|bestemme)(?: .+)?|alle (?:vælger|må vælge|får lov)(?: .+)?|fælles kø")
        add(.canDance, "i wish (?:you|i) could dance(?: .+)?|can \(you) dance|do \(you) (?:dance|know how to dance)|(?:youre|you are) a (?:good|bad|great|terrible) dancer", "kan du danse|gid du kunne danse|du danser (?:godt|flot|dårligt)")
        add(.christmas, "(?:a )?(?:very )?(?:merry|happy) (?:christmas|xmas|holidays)(?: (?:juju|to you|everyone))*|happy holidays|season s greetings|seasons greetings", "(?:rigtig )?(?:glædelig|god) jul(?: (?:til dig|juju|alle sammen))*")
        add(.newYear, "(?:a )?happy new year(?: (?:juju|to you|everyone))*", "(?:rigtig )?(?:godt|glædeligt) nytår(?: (?:til dig|juju|alle sammen))*")
        add(.welcomeBack, "(?:im|i am|were|we are) (?:back|home)(?: again| now)?|honey im home|did you miss me(?: .+)?", "(?:jeg|vi) er (?:hjemme|tilbage)(?: igen)?|har du savnet mig")
        add(.countdown, "count ?down(?: (?:from|for|to) .+)?|count (?:down )?from (?:ten|10)(?: .+)?", "tæl ned(?: .+)?|nedtælling")
        add(.again, "huh|what|pardon|come again|say (?:that|it) again|what did you (?:just )?say|sorry what|i didnt (?:hear|catch) (?:that|you|it)", "hvad|hva|hvad siger du|hvad sagde du|sig det igen|gentag lige")
        add(.lyricsOff, "(?:the )?(?:lyrics|words|subtitles) (?:are|is) (?:(?:a|half a|one|two|\\w+) )?(?:(?:second|seconds|bit|little|line) )?(?:too )?(?:late|early|off|behind|ahead|wrong|out of sync|missing)(?: .+)?|why (?:are|arent) there (?:no|any) (?:words|lyrics)(?: .+)?", "teksten (?:er|passer) (?:(?:for|lidt|et sekund|ikke) )*(?:sen|tidlig|forkert|bagud|forud|forskudt|passer)?(?: .+)?")
        add(.uncount, "(?:forget|remove|delete|undo) (?:the |my )?(?:last|previous) (?:song|one|track|play)(?: (?:i|we|you) (?:played|heard|listened to))?(?: from my history)?|(?:dont|do not|please dont) (?:count|save|remember|learn from|keep|log|add) (?:this|that|it|them|the last (?:one|song))(?: (?:song|one))?(?: (?:to|in|for) my (?:history|taste|profile))?(?: .+)?",
            "(?:that|this|it) was (?:just |only )?(?:for |by )?(?:my (?:kids?|son|daughter|wife|husband|girlfriend|boyfriend|friend|roommate|guests?|mum|mom|dad|brother|sister)|a (?:guest|friend)|somebody else|someone else|the kids|not me)(?: .+)?", "glem den sidste(?: sang)?|(?:tæl|husk|gem) (?:den|det)(?: her)? ikke(?: med)?|det var (?:mit barn|børnene|en gæst|ikke mig|min (?:søn|datter|kone|mand|kæreste))(?: .+)?")
        add(.misheard, "(?:thats|this is|that is|it was|thats just) not what i (?:meant|asked for|asked|wanted|said)(?: .+)?|you (?:misunderstood|didnt (?:understand|get (?:it|that|me))|got (?:it|me|that) wrong|misheard)(?: .+)?|wrong(?: (?:song|one|music))?|thats wrong|i (?:didnt|did not|never) (?:say|ask for|mean) (?:that|this|it|pause|stop|skip|next|play).*", "det var ikke det jeg (?:mente|sagde|bad om)|du (?:misforstod|forstod mig ikke)|forkert(?: sang)?|det er forkert|(?:det|jeg) (?:sagde|bad) jeg ikke(?: om)?|jeg (?:sagde|bad) ikke .+")
        add(.lost, "you (?:dont|do not|never|cant|cannot) (?:understand|get|hear|listen to) (?:me|it|anything|what i .+)(?: at all)?|(?:youre|you are) not (?:listening|getting it|hearing me)|do you even (?:understand|listen)(?: .+)?|what are you (?:doing|talking about)|(?:that|this) (?:makes|made) no sense", "du (?:forstår|fatter|hører) (?:mig )?(?:ikke|ingenting)(?: .+)?|hvad (?:laver|snakker) du(?: om)?|det giver (?:ingen|ikke) mening")
        add(.likes, "do \(you) (?:like|love|enjoy) (?!me|us|it|this|that|him|her|them)(?:\\w+ ?){1,5}", "kan du (?:godt )?lide (?!mig|det|den|ham|hende)(?:\\w+ ?){1,5}")

        add(.morning, "(?:good )?morning|good (?:afternoon|evening)|godmorgen|god (?:morgen|formiddag|eftermiddag|aften)|godaften")
        add(.night, "good ?night|nighty? night|sleep well|sweet dreams|(?:im |i am )?(?:off|going) to bed", "god ?nat|sov godt|jeg går i seng")
        add(.mood, "how are \(you)(?: doing| feeling| today)*|hows it going|how do you do|are \(you) (?:ok|okay|alright|good)|hows (?:life|your day)(?: going)?|how was your day", "hvordan (?:går det|har du det)|går det godt|hvad så")
        add(.present, "(?:hello |hi |hey )?(?:is )?(?:this|this thing|it) (?:even )?(?:on|working|live)|(?:er|virker) (?:den|det)(?: her)? (?:tændt|på)|test(?: test)*(?: (?:one two|1 2).*)?|are \(you) (?:(?:still|even) )?(?:there|awake|on|ready|listening)|(?:can|do) \(you) hear me|is (?:anyone|anybody) (?:there|home)|testing(?: .+)?|mic check(?: .+)?|hello are you (?:still )?there", "(?:hallo )?er du der(?: stadig)?|kan du høre mig")
        add(.hello, "(?:hello|hi|hey|yo|hiya|howdy|greetings|hej|hejsa|halløj|goddag|davs|hallo|whats up|sup|wassup)(?: (?:juju|mai|there|you|again|dj|hej|hello|hi))*")
        add(.thanks, "(?:thanks|thank you|cheers) for (?:the|this|that|your|playing|today|tonight|all) ?.*|(?:tak|mange tak|tusind tak|tak skal du have)(?: for (?:musikken|sangen|hjælpen|i dag|i aften|det))?")
        add(.sorry, "(?:im |i am |so |very )*sorry(?: about that| juju)?|my bad|my mistake|apologies|undskyld|beklager")
        add(.love, "i (?:(?:really|just|fucking|do) )?(?:love|adore) (?:you|juju)(?: (?:juju|too|the most))?|(?:will you |please )?marry me juju|will you marry me|do \(you) love me|i like you", "jeg elsker dig|vil du giftes(?: med mig)?|gift dig med mig|jeg kan godt lide dig")
        add(.insult, "(?:(?:\(youAre)|your taste is) (?:(?:really|so|just|such|a|an|the) )*(?:terrible|bad|awful|horrible|stupid|dumb|useless|idiot|annoying|boring|shit|crap|rubbish|worst|moron|worthless)(?: (?:dj|at this|at your job))?)",
            "\(you) (?:suck|sucks)(?: at this)?|your taste sucks|\(you) (?:have|has|got) (?:terrible|bad|awful|horrible|no|shit|zero|crap) taste(?: in music)?|i hate \(you)|(?:fuck|screw) you",
            "(?:du er|din smag er) (?:(?:så|bare|helt|en) )*(?:dum|dårlig|elendig|ubrugelig|idiot|lort|irriterende|forfærdelig)|du har (?:en )?(?:dårlig|elendig|ingen|forfærdelig) (?:musik)?smag|jeg hader dig")
        add(.praise, "\(youAre) (?:(?:really|so|just|such|a|an|the|my) )*(?:best|amazing|awesome|great|cool|wonderful|brilliant|genius|good|funny|cute|sweet|legend)(?: (?:dj|at this|juju))*|\(you) (?:rock|rule|nailed it)|good (?:job|bot|work|dj)|well done|i like your taste|you have (?:great|good|excellent|amazing) taste",
            "du er (?:(?:så|bare|den|en|virkelig) )*(?:bedste|fantastisk|sød|sjov|god|sej|fed|genial|dygtig)(?: dj)?|godt (?:gået|klaret)|du har (?:god|fed) (?:musik)?smag")
        add(.joke, "(?:tell |give |know )?(?:me |us )?(?:a |another |one more |any )?(?:good |funny |bad |dad |music )*jokes?|make (?:me|us) laugh|say something funny", "(?:(?:fortæl|sig|kender du) )?(?:mig |os )?(?:en |endnu en )?(?:god |sjov )?(?:joke|vittighed|vits)|fortæl noget sjovt|få mig til at grine")
        add(.sing, "(?:(?:will you|you) )?sing(?: (?:for|to|with|me|us|a|something|song|along|it|for me))*|(?:make|write|compose|invent) (?:me )?(?:up )?(?:a |an |your own )(?:(?:bedtime|new|little|love) )*(?:song|tune|beat|lullaby)(?: .+)?", "(?:kan du |vil du )?(?:syng|synge)(?: (?:for|med|mig|os|en|et|sang|noget|på))*")
        add(.trick, "(?:do|show me|show us|make|give me|bust) (?:(?:a|an|your|some|another|the|best) )*(?:back ?flip|flip|tricks?|spin|cartwheel|somersault|handstand|dance moves?|moves?|jump|pirouette|moonwalk)(?: for (?:me|us))?|(?:jump|spin)(?: around)? for (?:me|us)",
            "(?:lav|vis mig|vis os) (?:(?:et|en|dine|dit) )*(?:trick|tricks|saltomortale|baglæns saltomortale|piruet|hop|moves)")
        CompanionStep.requests.forEach { add(.trick, $0) }
        add(.life, "whats the meaning of life|what is the meaning of life|hvad er meningen med livet")

        add(.humming, "can i (?:hum|whistle|sing)(?: .+)?|(?:kan|må) jeg (?:nynne|fløjte|synge)(?: .+)?|let me hum(?: .+)?")
        add(.room, "what(?:s| is)? (?:the )?(?:song|music|this|that)?(?: is)? ?(?:playing )(?:in the|in this|around|here in|out there|at the|on the (?:radio|tv)).*|(?:whats|what is|name|which is) (?:that|the|this) song (?:on the (?:radio|tv)|in the (?:café|cafe|bar|shop|store|room|background|restaurant))|shazam(?: .+)?", "hvad (?:er det for en sang|spiller) (?:der spiller )?(?:her på|i|på) (?:caféen|cafeen|radioen|baren|butikken|baggrunden)")
        add(.weather, "(?:whats|what is|hows|how is|check|what will) (?:the )?(?:weather|temperature|forecast)(?: .+)?|(?:will|is) it (?:going to |gonna )?(?:rain|raining|snow|snowing|be (?:sunny|cold|warm|hot|nice))(?: .+)?", "hvordan (?:er|bliver) vejret(?: .+)?|hvad (?:er|bliver) (?:temperaturen|vejret)(?: .+)?|(?:regner|sner) det(?: .+)?|bliver det (?:regn|sol|sne)(?:vejr)?(?: .+)?")
        add(.news, "(?:(?:read|play|give|tell|show)(?: me)? )?(?:the |todays )?(?:latest |morning )?(?:news|headlines)(?: .+)?|whats (?:in|on) the news(?: .+)?|whats (?:happening|going on) in the world(?: .+)?", "(?:(?:læs|giv mig|afspil|spil|hør) )?(?:nyhederne|nyheder|radioavisen)(?: .+)?|hvad er der sket i (?:dag|verden)")
        add(.time, "what time is it|whats the time|(?:what|which) day is (?:it|today)|whats the date|what is the date|whats todays date", "hvad er klokken|hvilken (?:dag|dato) er det|hvad (?:dag|dato) er det")
        add(.sums, "(?:whats|what is|how much is|hvad er|hvor meget er) \\d+(?: \\w+)*? (?:percent|pct|procent|plus|minus|times|divided by|x|gange|delt med|og)(?: \\w+)* \\d+", "(?:whats|what is|hvad er) the square root of \\d+|(?:hvad er )?kvadratroden af \\d+")
        add(.alarm, "wake me(?: up)? (?:at|in|tomorrow|early|every|by|on|with) .+|(?:set|start) (?:an? |the |my )?alarm(?: .+)?|remind me .+|(?:add|put) .+ (?:to|on|in) my (?:calendar|to ?do list|shopping list)", "væk mig (?:klokken|kl|i morgen|om|på) .+|sæt (?:en |et )?(?:alarm|vækkeur)(?: .+)?|(?:husk|påmind) mig på .+|mind mig om .+")
        let days = "(?:morning|day|evening|night|weekday|weekend|monday|tuesday|wednesday|thursday|friday|saturday|sunday)"
        let dage = "(?:morgen|dag|aften|nat|hverdag|weekend|mandag|tirsdag|onsdag|torsdag|fredag|lørdag|søndag)"
        add(.schedule, "every \(days)(?: at .+?)? (?:play|start|put on) .+|(?:play|start|put on) .+ every \(days)(?: at .+)?|(?:play|start) .+ (?:tomorrow|on \(days)) at .+|(?:play|start) .+ at .+ tomorrow", "hver \(dage)(?: klokken .+?| kl .+?)? (?:spil|start|skal du spille) .+|(?:spil|start) .+ hver \(dage)(?: .+)?|(?:spil|start) .+ i morgen (?:klokken|kl) .+")
        add(.house, "(?:turn|switch|dim) (?:(?:on|off|down|up|the|my|all) )*(?:\\w+ )?(?:lights?|lamps?|heating|heater|tv|television|oven|fan|coffee machine)(?: .+)?|(?:open|close|lock|unlock) (?:the |my )?(?:\\w+ )?(?:doors?|windows?|garage|blinds|curtains)(?: .+)?",
            "(?:tænd|sluk|dæmp)(?: for)? (?:lyset|lyset .+|lampen|lamperne|varmen|fjernsynet|tvet|ovnen)|(?:åbn|luk|lås) (?:døren|vinduet|porten|gardinerne)(?: .+)?")
        add(.errand, "(?:order|buy|book|reserve)(?: me| us)? (?:a |an |some |the |two |three )?(?:pizzas?|food|taxi|cab|uber|drinks?|beers?|coffee|tickets?|table|flight|hotel|dinner)(?: .+)?", "(?:bestil|køb|reserver) (?:en |et |noget |to )?(?:pizza|mad|taxa|taxi|øl|kaffe|billetter?|bord|hotel)(?: .+)?")
        add(.call, "(?:call|phone|text|message|email) (?:(?:my|the) (?:mum|mom|mother|dad|father|wife|husband|girlfriend|boyfriend|boss|friend|brother|sister|singer|band|kids|office)|\\d+)(?: .+)?|send (?:a |an )?(?:text|message|email|sms) .+", "ring til (?:min|mit|sangeren|chefen|bandet) ?.*|(?:send|skriv) (?:en )?(?:besked|sms|mail) .+")
        add(.podcast, "(?:(?:play|put on|find|resume|start|continue)(?: me)? )?(?:(?:a|the|my|some|an|any) )?(?:\\w+ )?(?:podcasts?|audio ?books?)(?: .+)?|read me a (?:book|story)(?: .+)?|(?:tell me )?a (?:bedtime )?story(?! (?:in|with|of|through) .*(?:songs?|music))(?: .+)?", "(?:(?:spil|afspil|sæt|find) )?(?:en |et |min |noget )?(?:\\w+ )?(?:podcasts?|lydbog|lydbøger)(?: .+)?|(?:fortæl|læs)(?: mig)? en (?:god)?(?:nat)?historie(?: .+)?")
        add(.radio, "(?:(?:play|put on|tune in to|turn on|listen to|start) )?(?:(?:the|some|a|live|local) )*(?:live radio|radio station|local radio)(?: .+)?|(?:play|put on|tune in to|turn on) the radio|(?:(?:play|put on) )?(?:dr )?p[1-8](?: .+)?|(?:play|put on) (?:bbc|npr|nrj|kexp|dr) (?:radio )?\\w*", "(?:sæt|tænd|spil)(?: for)? (?:radioen|radio|dr p\\d|p[1-8])(?: på)?")
        add(.video, "(?:show|watch|open|see|play)(?: me)? (?:the|a|its|this) (?:official )?(?:music )?video(?: (?:for|to|of) .+)?|(?:show|watch)(?: me)? (?:the )?(?:music )?videos?", "(?:vis|åbn|spil)(?: mig)? (?:musik)?videoen(?: .+)?")
        add(.recording, "record (?:me|my voice|my singing|this|us|myself|the .+)(?: .+)?|can you record(?: .+)?", "optag (?:mig|min stemme|det her|os)(?: .+)?")
        add(.concerts, "(?:(?:are there|is there|any|when|where|find|whats|what|show me|got) )+(?:\\w+ ){0,5}(?:concerts?|gigs?|tour dates|live shows?)(?: .+)?|(?:is|are|when is|when are|where is|where are|when does|when do) (?:\\w+ ){1,4}(?:on tour|touring|playing live|play live|playing near .+|coming to .+)(?: .+)?", "(?:er der|hvornår|hvor) (?:\\w+ ){0,5}(?:koncerter|koncert|på turné)(?: .+)?")
        add(.download, "(?:download|rip) .+|(?:save|convert|export) .+ (?:mp3|wav|file)(?: .+)?", "(?:download|hent) (?:sangen|den|nummeret|musikken)(?: .+)?")
        add(.offline, "(?:play|can you play|do you (?:work|play)|does (?:it|this) (?:work|play)) (?:.+ )?(?:offline|without (?:internet|wifi|a connection)|on a plane|in airplane mode)|play (?:my )?downloaded .+", "(?:virker|spiller|kan) du .*(?:offline|uden (?:internet|nettet|net))")
        add(.equalizer, "(?:(?:a (?:bit|little|lot)|way|much|even) )?(?:more|less) (?:bass|treble|mids|low end|high end)|(?:turn|crank) (?:up|down) the (?:bass|treble)|(?:turn|crank) the (?:bass|treble) (?:up|down)|(?:boost|cut|raise|lower) the (?:bass|treble|mids|highs|lows)|.+ \\d+ ?(?:hz|hertz|khz)|(?:open the |the |an? )?(?:equali[sz]er|eq)", "(?:lidt )?(?:mere|mindre) (?:bas|diskant)|skru (?:op|ned) for (?:bassen|diskanten)")
        add(.decks, "(?:pitch|transpose|beat ?match|cross ?fade|scratch) (?:this|it|that|the|these|between|into) ?.*|cross ?fade(?: .+)?|(?:slow|speed) (?:this|the) (?:song|track|record) (?:down|up)(?: .+)?|(?:play|put) (?:it|this) (?:at|in|on) (?:half|double|1 5x|2x|0 5x|a different) (?:speed|tempo|key)|change the (?:key|pitch|tempo)(?: .+)?|(?:give me |do )?an? \\w+ bar transition(?: .+)?|(?:mono|stereo) (?:in|on) .+")
        add(.karaoke, "(?:remove|take out|take away|mute|turn off|cut) (?:the |his |her )?(?:vocals?|voice|singing|singer)(?: .+)?|(?:play |do |start )?karaoke (?:mode|version)", "(?:fjern|sluk|tag) (?:stemmen|vokalen|sangeren)(?: .+)?")
        add(.playlist, "(?:save|add|put|store) (?:this|it|that|these|them|the queue|this song|this track|all this)(?: song| track)? (?:as|to|in|into|on) (?:(?:a|my|the|new) )*(?:\\w+ )*?playlist(?: .+)?|(?:make|create|start) a (?:new )?playlist called .+|(?:open|show|play)(?: me)? my playlists?", "(?:gem|læg|tilføj) (?:den|det|denne|sangen|køen)(?: her)?(?: som| i| til| på) (?:(?:en|min|ny) )*(?:\\w+ )*?(?:playliste|playlisten|spilleliste|spillelisten)(?: .+)?")
        add(.loop, "(?:just )?(?:loop|repeat) (?:(?:the|this|that|just|only|last|next|first|little|whole|entire) )*(?:bit|part|chorus|bars?|section|line|verse|intro|riff|album|queue|list|playlist|record|\\d+ seconds)(?: .+)?|(?:repeat|loop) (?:everything|all|them all)", "(?:gentag|loop) (?:lige |bare )?(?:det sidste|omkvædet|stykket|den del)(?: .+)?")
        add(.danish, "(?:(?:do|can) you )?(?:speak|talk|say it|answer)(?: to me)?(?: in)? danish|switch to danish|change (?:the |your )?language(?: .+)?", "(?:kan du |vil du |kan vi )?(?:tal|tale|taler du|snak|snakke|snakker du|svar|svare)(?: på)? dansk(?: med mig)?|skift sprog(?: .+)?")
        add(.speed, "(?:speak|talk)(?: a (?:bit|little))? (?:slower|faster|louder|more slowly|slowly)|slow down when you (?:talk|speak)", "(?:tal|snak)(?: lidt)? (?:langsommere|hurtigere|højere|tydeligere)")
        return phrases
    }()
}
