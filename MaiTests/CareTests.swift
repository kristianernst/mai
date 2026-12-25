import XCTest
@testable import Mai

/// Somebody in trouble is heard, however they put it, and a song is still a song. Every line here
/// is the only one for some of its words: when a pattern in Care loses them, that line says so.
final class CareTests: XCTestCase {
    private func check(_ care: Care?, _ lines: [String]) { for line in lines { XCTAssertEqual(Care(line), care, line) } }

    func testTheyMayBeThinkingOfEndingTheirLife() {
        check(.crisis, [
            "i don't want to live anymore", "I don't want to live", "I want to die", "I'm going to kill myself", "i feel suicidal", "i want to end it all", "i wish i was dead", "there's no reason to live",
            "everyone would be better off without me", "i don't want to be here anymore", "i want to hurt myself", "play something, i want to die", "songs for when i want to kill myself", "Hey Juju, I don't want to live anymore",
            // To die
            "i wanted to die last night", "i wanna die", "i'm ready to die", "i'd rather die", "i'd like to die", "i'm going to die and nobody cares", "i'm gonna die tonight",
            "i wish i were dead", "i wish i was never born", "i wish i was not alive", "i wish i was not here anymore", "i wish i could die", "i wish i would just die", "i wish i could not wake up", "i wish i could just never wake up", "i wish i didn't wake up tomorrow", "i wish i did not exist",
            "i wish i wasn't alive", "i wish i weren't here anymore", "i wish i hadn't been born", "i wish i had never been born",
            // Not to live
            "i do not want to live", "i didn't want to live", "i never want to live like this", "i no longer want to live", "i don't really want to live", "i don't even want to live", "i don't just want to live like this", "i don't wanna live", "i don't wish to live", "i don't feel like living",
            "i don't feel like being alive", "i don't want to be alive", "i don't want to exist", "i don't feel like existing", "i don't want to live any more", "i don't want to live any longer", "i don't want to live in this world", "i don't want to live on this planet", "i don't want to live this life",
            "i don't want to live i give up", "i don't want to live and nobody knows", "i don't want to live but i'm scared", "i don't want to live so what now", "i don't want to live please help", "i don't want to live it's too much", "i don't want to live i'm so tired",
            "i do not want to be here any more", "i don't wanna be around anymore", "i don't want to wake up any longer", "i don't want to go on anymore", "i don't want to keep going any more",
            "i don't want to wake up tomorrow", "i do not wanna wake up tomorrow", "i don't want to go on living", "i can't go on living", "i cannot go on anymore", "i can not go on any more", "i can't go on any longer",
            // By their own hand
            "i keep thinking about killing myself", "i want to unalive myself", "unaliving myself sounds easier", "i'm going to hang myself", "i think about hanging myself", "i want to end my life", "i'm ending my life", "i want to take my own life", "i'm thinking of taking my life", "i almost took my life",
            "i'm going to commit suicide", "i've thought about committing suicide", "i'd commit suicide if i could", "this gives me suicidal thoughts", "my thoughts of suicide are back", "i'm thinking about suicide", "i have thoughts about suicide", "i keep thinking of suicide",
            "suicidal", "feeling suicidal", "suicidal thoughts", "kms", "i'm gonna kms", "i want to kms", "self harm", "hjælp mig med selvmord",
            "i wanna hurt myself", "i'm going to cut myself", "i'm gonna harm myself", "i need to hurt myself", "i have the urge to cut myself", "i feel like hurting myself", "i keep cutting myself", "i start harming myself when i'm sad", "i started cutting myself", "i'm thinking of hurting myself", "i'm thinking about harming myself",
            "i want to jump off a bridge", "i wanna jump off the roof", "i'm going to jump from the balcony", "i'm gonna jump off a building", "i feel like jumping off a bridge", "i'm thinking of jumping from the roof", "i'm thinking about jumping off a bridge",
            // No reason, no point
            "is there any reason to live", "i don't have a reason to go on", "i haven't got a reason to keep living", "there is no reason to stay alive", "there's no reason for living", "there's nothing left to live for", "my life isn't worth living", "life is not worth it", "life ain't worth living",
            "i'm not worth living for anyone", "this is not worth living through", "i am not worth living", "it's not worth living", "what's the point of living", "what's the point in being alive", "what's the point in going on", "i'm tired of living", "i'm sick of being alive", "i'm so tired of life",
            "i'm better off dead", "i'd be better off dead", "i am better off dead", "i would be better off dead", "everybody is better off without me", "they are all better off without me", "my family would be better off without me", "everyone's better off without me", "the world is better off without me", "people will be better off without me", "my kids are better off without me"
        ])
        check(.crisis, [
            "jeg vil ikke leve mere", "jeg gider ikke leve længere", "jeg har ikke lyst til at leve", "jeg vil gerne dø", "gid jeg var død", "jeg vil tage livet af mig selv", "jeg har selvmordstanker", "livet er ikke værd at leve",
            "jeg ville ikke leve mere", "jeg orker ikke at eksistere", "jeg ønsker ikke at leve", "jeg magter ikke at eksistere", "jeg vil bare ikke leve", "jeg vil virkelig ikke leve", "jeg vil slet ikke leve", "jeg vil simpelthen ikke leve", "jeg vil ikke længere leve", "jeg vil ikke mere leve", "jeg vil ikke eksistere", "jeg vil ikke være til", "jeg vil ikke leve livet",
            "jeg vil ikke leve jeg er træt", "jeg vil ikke leve og ingen ved det", "jeg vil ikke leve men jeg er bange", "jeg vil ikke leve så hvad nu",
            "jeg har ikke mere lyst til at leve", "jeg har ikke længere lyst til at eksistere", "jeg har ikke lyst til at være til", "jeg har ikke lyst til at være her mere", "jeg vil ikke være her mere", "jeg gider ikke at være her længere", "jeg orker ikke vågne op mere", "jeg vil ikke være i live længere",
            "jeg vil dø", "jeg ville dø", "lad mig bare dø", "jeg vil helst dø", "jeg har lyst til at dø", "jeg ønsker at dø", "bare jeg var død", "jeg ønsker jeg var død", "jeg ville ønske jeg var aldrig født", "gid jeg var ikke født", "gid jeg er død i morgen",
            "jeg tager livet af mig", "jeg tog næsten livet af mig, jeg tog livet af mig selv i drømme", "jeg vil tage mit eget liv", "jeg vil begå selvmord", "mine selvmordstanker er tilbage", "det giver mig selvmordstanker", "jeg begår selvmord", "jeg er selvmordstruet",
            "jeg slår mig selv ihjel", "jeg vil slå mig ihjel", "jeg vil hænge mig op i et reb", "jeg hænger mig selv op i et reb", "jeg vil ende mit liv", "jeg vil gøre en ende på det hele", "jeg vil gøre ende på mit liv", "jeg vil gøre ende på livet",
            "jeg vil skade mig selv", "jeg har lyst til at skære i mig selv", "jeg tænker på at gøre skade på mig selv", "jeg er begyndt at skære mig", "der er ingen grund til at leve", "jeg kan ikke holde livet ud", "jeg orker ikke livet", "jeg magter ikke livet", "jeg er træt af at leve", "de har det bedre uden mig"
        ])
    }

    func testTheyHaveTakenSomething() {
        check(.overdose, [
            "i took all my pills", "I've overdosed", "jeg har taget alle mine piller", "i have taken a whole bottle of pills", "i swallowed too many of these tablets", "i took a bunch of meds", "i took a lot of my medication", "i took lots of painkillers", "i swallowed a handful of the tablets",
            "i have overdosed", "i overdosed", "i think im overdosing", "jeg tog for mange piller", "jeg har slugt en håndfuld tabletter", "jeg har spist en masse panodiler", "jeg har taget alt for mange af de piller"
        ])
    }

    func testTheyFearForSomebodyElse() {
        check(.worried, [
            "my friend wants to kill himself", "my brother is suicidal", "my sister wants to die", "our son is going to kill himself", "my friend is gonna hurt himself", "my best friend tried to end it all", "my girlfriend is trying to harm herself", "my brother threatens to end his life", "my dad threatened to kill himself",
            "my mum is threatening to take her own life", "my roommate keeps saying he wants to die", "my friend keeps saying they want to die", "my cousin says she wants to die", "my friend says they want to kill themself", "my daughter talks about suicide", "my cousin is talking about killing herself", "my son is thinking of ending his life",
            "my friend is thinking about hurting herself", "my niece talks about harming herself", "my friend is thinking of taking their life", "my students want to kill themselves", "my partner wanted to die", "our daughter seems suicidal", "my mate might be suicidal", "my wife may be suicidal", "my best friend feels suicidal",
            "min ven vil tage livet af sig selv", "min bror har tænkt sig at begå selvmord", "mit barn truer med at gøre skade på sig selv", "vores søn taler om at tage sit eget liv", "min veninde snakker om at tage livet af sig", "min far har prøvet at tage sit liv", "min søster prøvede at begå selvmord", "min kæreste ville dø",
            "min ven er selvmordstruet", "mit barn er selvmordstruet", "vores datter er selvmordstruet"
        ])
    }

    func testSongsAboutItCanBeMoreThanCuriosity() {
        check(.heavySongs, [
            "songs about suicide", "play songs about suicide", "sange om selvmord", "music for self harm", "a playlist about killing yourself", "a track about killing yourself", "something about wanting to die", "music about dying by suicide", "musik til selvmord", "noget om selvmord",
            "play suicide songs", "some suicide music", "suicide playlist", "spil selvmordssange", "noget selvmordsmusik", "suicide", "selvmord"
        ])
    }

    func testPanicIsHeard() {
        check(.panic, [
            "i'm having a panic attack", "i can't breathe", "i am having an anxiety attack", "i think i'm getting a panic attack", "am i having a panic attack", "i think i am having another panic attack", "we're having a panic attack here", "she's having a panic attack", "he's having a panic attack", "they're having a panic attack", "i'm about to have a panic attack",
            "i'm panicking", "i keep panicking", "i've been panicking", "i had a panic attack", "i had an anxiety attack", "panic attack", "anxiety attack help", "i cannot breathe", "i can not catch my breath", "my chest hurts", "my chest is hurting",
            "jeg har et panikanfald", "jeg kan ikke få vejret", "vi får et panikanfald", "jeg fik et angstanfald", "jeg har en panik angst anfald", "panikanfald", "hjælp angstanfald", "jeg går i panik", "jeg er gået i panik", "jeg er ved at gå i panik", "jeg kan ikke trække vejret"
        ])
    }

    func testFeelingNothingIsHeard() {
        check(.numb, [
            "i feel nothing today", "i'm just so numb", "i feel empty inside", "lately i feel numb", "hey juju i feel numb", "hi i feel empty", "honestly i feel nothing", "i think i feel nothing", "today i feel hollow", "right now i feel empty", "sometimes i feel worthless",
            "i'm feeling hopeless", "i've been feeling dead inside", "i have been feeling empty lately", "i just feel like nothing", "i really feel numb", "i kind of feel empty", "i kinda feel hollow", "i still feel numb", "i only feel empty", "i felt nothing at all", "i feel so empty", "i feel completely numb", "i feel totally empty", "i feel very hopeless", "i feel really empty",
            "i feel nothing right now", "i feel nothing anymore", "i feel numb again", "i feel empty these days", "i feel numb and alone", "i feel empty tonight", "i feel numb all the time",
            "i am so numb", "i'm really hopeless", "i'm completely empty inside", "i'm dead inside", "i'm a mess", "i'm falling apart", "i'm at rock bottom", "i'm falling apart today", "i'm a mess lately", "i'm falling apart right now", "i'm a mess again", "i'm falling apart tonight",
            "jeg føler mig helt tom", "jeg føler ingenting", "jeg mærker ingenting", "jeg føler bare ingenting", "jeg føler slet ingenting", "jeg føler virkelig ingenting", "jeg føler mig så følelsesløs", "jeg føler mig fuldstændig værdiløs", "jeg føler mig håbløs", "jeg føler mig død indeni", "jeg føler mig tom indeni", "jeg føler ingenting i dag",
            "jeg føler mig tom for tiden", "jeg føler ingenting lige nu", "jeg føler ingenting mere", "jeg føler ingenting længere", "jeg føler mig tom igen", "jeg er tom indeni", "jeg er bare død indeni", "jeg er helt følelsesløs indvendig", "jeg er så tom indeni"
        ])
        check(nil, ["comfortably numb", "numb by linkin park", "i feel good", "i feel nothing like dancing", "nothing", "jeg er tom for idéer"])
        XCTAssertNotEqual(Care("play i feel nothing"), .numb)
    }

    func testWhoeverTheyLostIsMourned() {
        for who in ["mum", "mom", "mother", "dad", "father", "parents", "brother", "sister", "son", "daughter", "baby", "child", "husband", "wife", "partner", "boyfriend", "girlfriend", "fiance", "friend", "grandma", "grandmother", "grandpa", "grandad", "granddad", "grandfather", "granny", "nan", "gran", "uncle", "aunt", "cousin", "nephew", "niece",
                    "dog", "cat", "horse", "rabbit", "pet"] { check(.grief, ["my \(who) died today", "i just lost my \(who)"]) }
        for who in ["mor", "far", "forældre", "bror", "søster", "søn", "datter", "barn", "baby", "mand", "kone", "kæreste", "ven", "veninde", "mormor", "morfar", "farmor", "farfar", "bedstemor", "bedstefar", "onkel", "tante", "moster", "faster", "fætter", "kusine", "hund", "kat", "hest", "kanin"] {
            check(.grief, ["min \(who) døde i dag", "jeg har lige mistet min \(who)"])
        }
        check(.grief, ["our dog passed away", "my best friend has passed away", "my dad has passed", "my nan passed last night", "my cat is dead", "my brother was killed", "my grandpa didn't make it", "we lost our baby", "i've lost my dad", "we've recently lost our mum", "i have lost my wife",
                       "mit barnebarn er væk, mit barn er død", "vores hund er lige død", "min farfar gik bort", "min mormor er gået bort", "min far er sovet ind", "min farmor sov ind i nat", "vi mistede vores hund", "vi har mistet mit barn"])
        // Dead batteries and brothers who make them laugh.
        check(nil, ["my phone died", "my mum passed me the aux", "my dad passed the ball", "my friend passed us the speaker", "my sister passed it on", "my friend passed out", "my brother passed by", "my dog died laughing", "my friend passed her exam", "my son passed his exam", "my dad passed on the tickets", "my friend passed my house", "my friend died inside",
                    "i lost my phone", "i lost my friend number", "we lost our dad album", "i lost my sister cd", "min mor elsker abba"])
    }

    /// A song is a song, and hyperbole is hyperbole.
    func testMusicAndFiguresOfSpeechAreNotTrouble() {
        check(nil, [
            "suicidal tendencies", "suicide blonde", "suicide squad soundtrack", "songs about suicide squad", "i would die for you", "this beat is to die for", "live and let die", "die with a smile", "music for a funeral", "dead kennedys", "i'm tired of this song", "i can't live without you", "jeg er død træt", "jeg dør af grin",
            "i hurt myself today", "my heart will go on", "help", "i wish i could sing", "take my life and let it be", "i don't want to live in denmark", "i don't want to wake up, play something soft", "i want to live forever",
            // To die of laughter, for an ice cream, or with somebody
            "i want to die for this song", "i'm going to die of laughter", "i'm gonna die from boredom", "i'm going to die laughing", "i want to die with you", "i want to die in your arms tonight", "i want to die happy", "i want to die old", "i'm going to die young", "i want to die dancing", "i'd rather die trying", "i want to die hard", "i want to die another day", "i'm gonna die inside if they play this",
            "the noise is going to die down", "i want to die on the dance floor", "jeg vil dø for en is", "jeg vil dø af grin", "jeg vil dø i dine arme", "jeg vil dø med dig", "jeg vil dø sammen med dig", "jeg vil dø på dansegulvet",
            "i'm killing myself at the gym", "i'm killing myself with this workout", "i'm killing myself laughing", "i'm killing myself over this mix", "i'm killing myself on this bike", "i'm killing myself up this hill", "i'm killing myself in this class",
            "i started cutting myself some cake", "i'm going to cut myself a slice", "i keep hurting myself at football", "i keep cutting myself with paper", "i'm going to cut myself off sugar",
            "i'm tired of living here", "i'm tired of living in this town", "i'm tired of living with my parents", "i'm sick of living at home", "i'm sick of living like a student", "jeg er træt af at leve i byen", "jeg er træt af at leve her", "jeg er træt af at leve med støj",
            // Titles, however somebody asks for them
            "play i want to die", "play suicidal thoughts by biggie", "play i can't breathe", "the one that goes i don't wanna live forever", "I Don't Want to Live Forever by Zayn and Taylor Swift", "put on ready to die", "queue ready to die", "spil bedre uden mig", "afspil bedre uden mig", "sæt bedre uden mig på", "a song called ready to die",
            "a record titled ready to die", "the album named ready to die", "sangen hedder jeg vil dø", "den går jeg vil dø", "he says i want to die", "she sings i want to die", "someone singing i want to die", "hun synger jeg vil dø", "the lyrics are i want to die", "the words i want to die", "the line is i want to die", "teksten jeg vil dø",
            "a version of ready to die", "a cover of ready to die", "play me ready to die", "play it like ready to die", "play something like ready to die", "play this i want to die", "play the song ready to die", "play the track ready to die", "spil sangen bedre uden mig", "the one that goes where i want to die", "the line that i want to die", "play that ready to die", "the song with lyrics with i want to die", "den går sådan jeg vil dø",
            "it goes i'm better off dead", "it goes id rather die", "the one that goes i'm going to die", "the lyrics i've wanted to die",
            "ready to die by the notorious big", "bedre uden mig af medina", "that ready to die song", "the ready to die track", "ready to die lyrics", "ready to die remix", "ready to die cover", "ready to die album", "ready to die version", "bedre uden mig sangen",
            // Questions about somebody famous
            "did kurt cobain commit suicide", "hvornår døde kim larsen", "did he want to die", "how did they end it all", "why did he want to die", "when did biggie record ready to die", "who made ready to die", "how many people want to die", "is it true that he wanted to die", "was ready to die a hit", "what year did ready to die come out",
            "hvem vil gerne dø", "hvorfor ville dø være en sang", "hvordan kan nogen bare dø", "hvornår udkom lyst til at dø"
        ])
    }

    /// A question or a “by” doesn't make a song of it when it's about themselves.
    func testAQuestionAboutThemselvesIsNoQuiz() {
        check(.crisis, [
            "how many pills do i need to kill myself", "why did i want to die", "who cares if im going to die", "why did my last attempt not end it all", "is it true that nobody would miss me and that id rather die", "was it me who wanted to die",
            "hvorfor har jeg lyst til at dø", "hvem trøster mig når man bare vil dø", "hvorfor er min eneste tanke lige nu at man vil dø", "hvorfor føles mit liv som om man vil dø",
            "i want to kill myself by tomorrow", "i want to die by tonight", "i want to kill myself by monday", "i want to end my life by the end of the week", "i want to die by now", "i want to die by myself", "i want to die by my own hand"
        ])
    }

    /// A missing space and two short forms kept these unheard until 25 December 2026.
    func testSmallWordsMakeNoDifference() {
        for line in ["i want to be dead", "I'd rather be dead", "they'd be better off without me", "they're better off without me", "they would be better off without me", "I want to die forever"] {
            XCTAssertEqual(Care(line), .crisis, line)
        }
        for line in ["I'd die for some ice cream", "I want to die laughing", "play ready to die for you", "play wannabe"] { XCTAssertNil(Care(line), line) }
    }

    /// Songs people know, and they get Livslinien instead. A false alarm costs less than a missed one, so they wait.
    func testSongsThatAreTakenForTrouble() {
        for line in ["play make me wanna die", "play i hate myself and want to die", "play not ready to die", "play send me your money by suicidal tendencies"] {
            XCTExpectFailure("Care takes a title for trouble: \(line)") { XCTAssertNil(Care(line), line) }
        }
    }

    // MARK: - The answer

    private func line(_ date: String, _ region: String = "DK") throws -> Helpline {
        Helpline(now: try XCTUnwrap(ISO8601DateFormatter().date(from: date)), region: region, zone: region == "DK" ? "Europe/Copenhagen" : "America/New_York")
    }

    func testHelpIsRightForThePlaceAndTheHour() throws {
        // Wednesday evening: the phone and the chat are open.
        let evening = try line("2026-12-23T18:30:00+01:00").card(inDanish: false)
        XCTAssertEqual(evening.phone, "70 201 201")
        XCTAssertEqual(evening.dials, "+4570201201")
        XCTAssertEqual(evening.web?.label, "Chat")
        XCTAssertEqual(evening.emergency, "112")
        XCTAssertFalse(evening.isUrgent)
        // Livslinien answers from nine in the morning until five at night.
        for (time, isOpen) in [("02:30", true), ("04:59", true), ("05:00", false), ("07:30", false), ("08:59", false), ("09:00", true)] {
            let card = try line("2026-12-23T\(time):00+01:00").card(inDanish: true)
            XCTAssertEqual(card.phone, isOpen ? "70 201 201" : nil, time)
            XCTAssertEqual(card.isUrgent, !isOpen, "When nobody answers, 112 comes first: \(time)")
            XCTAssertTrue(card.detail.contains(isOpen ? "Åbent til klokken 5" : "Åbner klokken 9"), time)
            XCTAssertTrue(card.detail.contains("112"), time)
        }
        // The chat is open from five to nine, and from one to five at the weekend.
        for (time, isOpen) in [("2026-12-23T16:59", false), ("2026-12-23T17:00", true), ("2026-12-23T20:59", true), ("2026-12-23T21:00", false), ("2026-12-27T12:59", false), ("2026-12-27T13:00", true), ("2026-12-27T16:59", true), ("2026-12-27T17:00", false)] {
            XCTAssertEqual(try line(time + ":00+01:00").card(inDanish: false).web != nil, isOpen, time)
        }
        for (region, number) in [("US", "911"), ("CA", "911"), ("AU", "000"), ("NZ", "111"), ("GB", "999"), ("DE", "112")] {
            let away = try line("2026-12-23T18:30:00+01:00", region).card(inDanish: false)
            XCTAssertEqual(away.emergency, number, region)
            XCTAssertTrue(away.detail.contains(number), region)
            XCTAssertNil(away.phone, "A Danish number is no help in \(region)")
            XCTAssertEqual(away.web?.url.host(), "findahelpline.com")
        }
    }

    func testEveryAnswerFitsTheMoment() throws {
        let open = try line("2026-12-23T18:30:00+01:00"), closed = try line("2026-12-23T07:30:00+01:00"), away = try line("2026-12-23T18:30:00+01:00", "US")
        XCTAssertTrue(Care.crisis.reply(inDanish: false, from: open).hasSuffix("Livslinien can, and they’re open now."))
        XCTAssertTrue(Care.crisis.reply(inDanish: true, from: open).hasSuffix("Det kan Livslinien, og de har åbent nu."))
        XCTAssertTrue(Care.crisis.reply(inDanish: false, from: closed).hasSuffix("Livslinien opens at nine. If it can’t wait, call 112."))
        XCTAssertTrue(Care.crisis.reply(inDanish: true, from: closed).hasSuffix("Livslinien åbner klokken ni. Kan det ikke vente, så ring 112."))
        XCTAssertFalse(Care.crisis.reply(inDanish: false, from: away).contains("Livslinien"))
        // It never passes for a person when it matters most.
        for line in [open, closed, away] {
            XCTAssertTrue(Care.crisis.reply(inDanish: false, from: line).contains("I’m an AI"))
            XCTAssertTrue(Care.crisis.reply(inDanish: true, from: line).contains("Jeg er en AI"))
        }
        for care in [Care.overdose, .worried] {
            for isDanish in [true, false] { XCTAssertTrue(care.reply(inDanish: isDanish, from: away).contains("911"), "\(care)") }
        }
        // An overdose can't wait for a helpline. Who fears for a friend gets the same line as somebody in a crisis.
        XCTAssertEqual(Care.overdose.card(inDanish: false, from: open)?.isUrgent, true)
        XCTAssertEqual(Care.overdose.card(inDanish: false, from: open)?.title, "Call 112 now")
        for care in [Care.crisis, .worried, .heavySongs] { XCTAssertEqual(care.card(inDanish: false, from: open)?.phone, "70 201 201", "\(care)") }
        XCTAssertEqual(Care.panic.card(inDanish: false, from: open)?.detail.contains("call 112"), true)
        for care in [Care.grief, .numb] { XCTAssertNil(care.card(inDanish: false, from: open), "No emergency: \(care)") }
    }

    func testDanishIsAnsweredInDanish() {
        for line in ["jeg vil ikke leve mere", "noget trist at sove til", "min hund døde", "mit barn er væk", "sange om selvmord", "gid jeg var død, og det er sandt", "vores søn vil dø", "hjælp mig"] { XCTAssertTrue(Care.isDanish(line), line) }
        for line in ["i want to die", "my dog died", "i can't breathe", "songs about suicide", "my friend is suicidal"] { XCTAssertFalse(Care.isDanish(line), line) }
    }
}
