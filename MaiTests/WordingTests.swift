import XCTest
@testable import Mai

/// The many ways to say one thing. Every line here is something somebody could say, and
/// most of them once got an answer to another question.
final class WordingTests: XCTestCase {
    func testThePlayerUnderstandsMoreThanItsButtons() {
        let expected: [(String, PlayerCommand?)] = [
            ("half volume", .volumeAt(0.5)), ("volume at thirty percent", .volumeAt(0.3)), ("halv lydstyrke tak", .volumeAt(0.5)), ("set the volume to 20%", .volumeAt(0.2)), ("volume 7", .volumeAt(0.7)), ("skru ned til halvt", .volumeAt(0.5)),
            ("turn it up to eleven", .volumeAt(11)), ("full volume", .volumeAt(1)), ("play it to jazz", nil), ("turn it to jazz", nil), ("up", .volume(up: true)), ("ned", .volume(up: false)), ("turn that down a notch", .volume(up: false)),
            ("okay go on", .resume), ("fortsæt", .resume), ("start den igen hvor vi slap", .resume), ("pick up where we left off", .resume), ("press play for me will you", .resume), ("jeg er tilbage", .resume),
            ("hold on a sec", .pause), ("hold it a second", .pause), ("vent lige lidt", .pause), ("lige en pause tak", .pause), ("pause pause pause", .pause), ("shh hang on I need to hear the door", .pause), ("pause, I'm on the phone", .pause), ("stop, der er nogen ved døren", .pause),
            ("stooop", .pause), ("hold op", .pause), ("wait", .pause), ("stop, I want jazz", nil), ("hold me closer tiny dancer", nil), ("wait for it", nil),
            ("næste tak", .next), ("videre videre", .next), ("ugh skipppp", .next), ("næææææste 😭", .next), ("skib den her sang", .next), ("get this off", .next), ("next next next", .next), ("give me the next tune", .next),
            ("skip two tracks", .advance(2)), ("spring tre sange over", .advance(3)), ("skip the next two", .removeFew(2)), ("go back two songs", .back(2)), ("two songs back", .back(2)),
            ("take number three out of up next", .removeNumber(3)), ("remove the third song from the queue", .removeNumber(3)), ("play the fourth song in the queue", .playNumber(4)), ("play the last one in the queue", .playNumber(-1)), ("fjern nummer to fra køen", .removeNumber(2)),
            ("drop the next song but keep this one", .removeNext), ("flyt den sidste frem som nummer et", .lastFirst), ("ingen flere af ham i køen", .removeArtist), ("no more of her in the queue", .removeArtist), ("no more of her", nil),
            ("how long is my queue", .queueLength), ("how many songs are left", .queueLength), ("how many songs are waiting", .queueLength), ("hvor mange sange venter der", .queueLength), ("hvor mange sange er der i køen", .queueLength), ("is there any more soul lined up", .names(5)), ("how much is left", .songLeft),
            ("set a timer for the eggs, 6 minutes", .timer(360)), ("set a timer for 10 minutes", .timer(600)), ("sæt et æggeur på 6 minutter", .timer(360)), ("ten minute timer", .timer(600)), ("tell me in half an hour", .timer(1800)), ("set a sleep timer for 20 minutes", .stop(in: 1200)),
            ("add ten minutes to my timer", .addTime(600)), ("five more minutes", .addTime(300)), ("ti minutter mere", .addTime(600)),
            ("no autoplay when this album ends", .stopAfterQueue), ("stop when the album ends", .stopAfterQueue), ("stop når køen er slut", .stopAfterQueue), ("stop after this song", .stopAfterSong),
            ("take me to the last 20 seconds", .fromEnd(20)), ("skip to the end", .fromEnd(20)), ("go to two minutes and six seconds", .jump(to: 126)), ("back to 0:05", .jump(to: 5)), ("skip to the middle", .share(0.5)),
            ("slå gentagelse fra", .repeatSong(false)), ("I don't want you to turn it down", .stay), ("five minutes to midnight", nil), ("play 10 minutes of jazz", nil), ("one more song", nil)
        ]
        for (said, wanted) in expected { XCTAssertEqual(PlayerCommand(said), wanted, said) }
        XCTAssertEqual(PlayerCommand.seconds("two minutes and six seconds"), 126)
        XCTAssertEqual(PlayerCommand.seconds("en time og ti minutter"), 4200)
    }

    func testPicturesAreWords() {
        let expected: [(String, Bool, String?)] = [
            ("▶️", false, "resume"), ("⏭️", true, "skip this"), ("⏸️", true, "pause"), ("❤️", true, "i love this"), ("👎", true, "skip this"), ("❤️❤️❤️", true, "i love this"),
            ("🔥🎸", true, "play energetic rock"), ("🥁🥁👏 🥁🥁👏", false, "play We Will Rock You by Queen"), ("🇩🇰", false, "play Danish music"), ("☔️☕️📖", false, "play calm cozy music for reading"), ("🎄", false, "play christmas songs"),
            ("🏃‍♀️", false, "play music for running"), ("👍🏽", true, "i love this"), ("❤️", false, "play music for romance"), ("play 🔥", false, nil), ("♪", false, nil), ("...", false, nil), ("2", false, nil)
        ]
        for (said, isPlaying, wanted) in expected { XCTAssertEqual(Emoji.words(in: said, isPlaying: isPlaying), wanted, said) }
        // What they stand for has to mean something further on.
        for said in ["🔥🎸", "☔️☕️📖", "🇩🇰", "🏃", "🎉", "😢", "🎷"] {
            let words = Emoji.words(in: said, isPlaying: false) ?? ""
            XCTAssertNotNil(Direction.understand(words), words)
        }
    }

    /// Everything here is a song by somebody, whatever its title says. Found by asking for each of the 24,000 titles in the song table.
    func testATitleIsNoOrder() {
        let songs: [(title: String, artist: String)] = [
            // Sounds like the player
            ("Stop", "Spice Girls"), ("Don't Stop", "Fleetwood Mac"), ("Turn It Up", "Pink"), ("Shut Up", "The Black Eyed Peas"), ("Wait a Minute", "Willow"), ("Repeat", "Grimm Grimm"), ("At Last", "Etta James"), ("Save the Best for Last", "Vanessa Williams"),
            ("It's Oh So Quiet", "Björk"), ("Rewind", "Paolo Nutini"), ("Hold On", "Wilson Phillips"),
            // Like something to say to Juju, or to ask
            ("Headlines", "Drake"), ("I Wish It Could Be Christmas Every Day", "Wizzard"), ("Hello", "Adele"), ("Who Are You", "The Who"), ("What Is Love", "Haddaway"), ("What Time Is It", "Spin Doctors"), ("Help", "The Beatles"), ("Marry Me", "Train"), ("Good Morning", "Kanye West"),
            // Like a setting, a heart or something to forget
            ("Talk to Me", "Stevie Nicks"), ("I Like It", "Cardi B"), ("Forget You", "CeeLo Green"), ("No Sleep Tonight", "The Faders"), ("No Milk Today", "Herman's Hermits"), ("Show Me Love", "Robin S"),
            // Like two songs, a moment, a year or a place
            ("Now and Then", "The Beatles"), ("And Then We Kiss", "Britney Spears"), ("Build God, Then We'll Talk", "Panic at the Disco"), ("Rockin' Around the Christmas Tree", "Brenda Lee"), ("The Kids Are Alright", "The Who"), ("Save the Last Dance for Me", "The Drifters"),
            ("1979", "The Smashing Pumpkins"), ("Havana", "Camila Cabello"), ("7 Years", "Lukas Graham"),
            // Like any song at all
            ("Something in the Way", "Nirvana"), ("Something About Us", "Daft Punk"), ("Some Nights", "Fun"), ("Anything Goes", "Frank Sinatra"), ("The Best of Me", "Bryan Adams"), ("Then He Kissed Me", "The Crystals"), ("Missing", "Everything But the Girl"),
            // Danish, and Danish words that are English ones
            ("Vågner i nat", "The Minds of 99"), ("Kald det kærlighed", "Lars Lilholt Band"), ("Hjem til Aarhus", "På Slaget 12"), ("Tag mig med", "Rasmus Seebach"), ("Fed", "Suspekt"), ("Pause", "Klovn")
        ]
        for (title, artist) in songs {
            let said = "play \(title) by \(artist)"
            XCTAssertEqual(SongRequest(said), SongRequest("play \(title) by \(artist)."), said)
            XCTAssertEqual(SongRequest(said)?.title, title, said)
            XCTAssertEqual(SongRequest(said)?.artist, artist, said)
            let taken: [(String, Any?)] = [("Care", Care(said)), ("a command", PlayerCommand(said)), ("a setting", SettingCommand(said)), ("a heart", HeartCommand(said)), ("forgetting", MemoryCommand(said)), ("a block", Exclusion(said)), ("small talk", SmallTalk(said)),
                                           ("a moment", Occasion(said)), ("a place", Places.wish(in: said)), ("a year", Years(said)), ("a list", SongList(said)), ("the last one", SongList.last(in: said)), ("two wishes", Compound.parts(of: said)), ("a second thought", Compound.point(of: said)),
                                           ("privacy", Phrase.privacy(said)), ("a question", Question.wantsAnswer(said) ? said : nil)]
            for (what, found) in taken { XCTAssertNil(found, "“\(said)” is taken for \(what)") }
        }
        // Without the artist, only a song people know is safe from its own words.
        for said in ["play headlines", "play I Wish It Could Be Christmas Every Day", "play Dr Feelgood"] { XCTAssertNil(SmallTalk(said), said) }
        for said in ["play the news", "read me the headlines", "play jazz every day", "play dr radio", "put on the radio"] { XCTAssertNotNil(SmallTalk(said), said) }
        for said in ["play at last", "play save the best for last"] { XCTAssertNil(SongList.last(in: said), said) }
        XCTAssertEqual(SongList.last(in: "play yellow last"), "yellow")
        XCTAssertNil(SongList("play and then we kiss"))
        XCTAssertNil(Compound.point(of: "play it's oh so quiet"))
        for said in ["play rockin' around the christmas tree", "play the kids are alright", "play save the last dance for me"] { XCTAssertNil(Occasion(said), said) }
        for said in ["play music for the kids", "play it's a rainy day", "play the last dance", "play white noise", "play christmas tree songs"] { XCTAssertNotNil(Occasion(said), said) }
        XCTAssertNil(SongRequest("play something calm by the sea but not sad"))
        XCTAssertNil(SongRequest("play some songs by abba"))
        XCTAssertNil(SongRequest("play hurt by johnny cash, but not the live one"), "Nobody is called that")
        XCTAssertNil(SongRequest("play dreams by fleetwood mac and then yellow by coldplay"))
    }

    func testMomentsHaveLists() {
        let december = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23))!, june = Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 5))!
        let expected: [(String, String?)] = [
            ("white noise for the baby", "white noise"), ("ocean waves", "ocean sounds"), ("regnlyde", "rain sounds"), ("brown noise please", "brown noise"), ("white noise by disclosure", nil), ("purple rain", nil), ("thunder", nil),
            ("road trip with two kids under ten", "family road trip"), ("only clean party bangers for seven year olds", "kids disco"), ("for a six year old who loves dinosaurs", "kids dinosaur songs"), ("noget til børnefødselsdag", "børnedisko"), ("børnemusik", "danske børnesange"),
            ("a teenager's birthday, no embarrassing music", nil), ("something for a fifteen year old", nil), ("play kids by mgmt", nil), ("play kids", nil), ("kids see ghosts", nil),
            ("sex", "slow jams"), ("music for sex", "slow jams"), ("sexy time", "slow jams"), ("sex on fire", nil), ("sexual healing", nil), ("my boss is coming over", "dinner party"), ("dinner with my in-laws, nothing weird", "dinner party"), ("gæsterne er på vej", nil), ("vi får gæster", "dinner party"),
            ("i'm about to go on stage", "pump up songs"), ("something before my job interview", "pump up songs"), ("hype me up", "pump up songs"), ("karaoke night", "sing along songs"), ("godnatsang til min datter", "danske børnesange"), ("a lullaby", "lullabies"), ("i'm furious", "rage"), ("jeg er rasende", "rage"), ("play rage against the machine", nil), ("don't look back in anger", nil),
            ("noget til nytårsaften", "nytårsaften"), ("new year's eve party", "new years eve party"), ("play new year's day", nil), ("vi skal danse om juletræet", "dans om juletræet"), ("fyr op for festen", "dansk fest"), ("play party music", "party"), ("90s danish pop for a party", nil),
            ("vindere af melodi grand prix", "dansk mgp"), ("play jazz", nil), ("play dreams by fleetwood mac", nil), ("something calm", nil)
        ]
        for (said, list) in expected { XCTAssertEqual(Occasion(said, on: december)?.lists.first, list, said) }
        XCTAssertEqual(Occasion("hvad skal vi høre til flæskesteg", on: december)?.lists.first, "julemusik")
        XCTAssertEqual(Occasion("hvad skal vi høre til flæskesteg", on: june)?.lists.first, "dinner party")
        XCTAssertEqual(Occasion("white noise for the baby")?.isSound, true)
        XCTAssertEqual(Occasion("road trip with two kids")?.isForKids, true)
        XCTAssertEqual(Occasion("karaoke night")?.showsLyrics, true)
    }

    func testTownsStandForTheirMusic() {
        XCTAssertEqual(Places.wish(in: "i'm in lisbon, play something local"), "play fado")
        XCTAssertEqual(Places.wish(in: "something from havana"), "play Cuban music")
        XCTAssertEqual(Places.wish(in: "vi er i Paris, spil noget lokalt"), "play French music")
        for said in ["play paris by the chainsmokers", "i left my heart in san francisco", "play havana", "vienna", "something from last night"] { XCTAssertNil(Places.wish(in: said), said) }
    }

    func testTwoThingsOneAfterTheOther() {
        for (said, names) in [("alternate between abba and metallica", ["abba", "metallica"]), ("alternate a track each from Blur and Oasis", ["Blur", "Oasis"]), ("skift mellem Kim Larsen og Gasolin", ["Kim Larsen", "Gasolin"]), ("Oasis vs Blur", ["Oasis", "Blur"]),
                              ("a mix of ABBA and Queen", ["ABBA", "Queen"]), ("one song each from Prince and Madonna", ["Prince", "Madonna"])] {
            XCTAssertEqual(TakingTurns(said)?.names, names, said)
        }
        for said in ["play abba", "play rock and roll", "switch to jazz"] { XCTAssertNil(TakingTurns(said), said) }

        for (said, first, second) in [("warm up with disco then go full techno", "disco", "techno"), ("take me from jazz to techno without me noticing", "jazz", "techno"), ("start slow and end in a party", "slow", "a party"), ("start with jazz and end with hip hop", "jazz", "hip hop"), ("først jazz og så techno", "jazz", "techno"), ("a set that goes from sad to happy", "sad", "happy")] {
            XCTAssertEqual(TwoParts(said)?.first, first, said)
            XCTAssertEqual(TwoParts(said)?.second, second, said)
        }
        for said in ["from here to eternity", "play jazz", "take me to church", "start me up", "from paris to berlin", "songs from sweden to dance to", "music from the 80s", "something that goes with wine"] { XCTAssertNil(TwoParts(said), said) }

        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23))!
        XCTAssertEqual(Decades("one song from every decade since the fifties", now: now)?.years, [1950, 1960, 1970, 1980, 1990, 2000, 2010, 2020])
        XCTAssertEqual(Decades("one song per decade starting in the sixties", now: now)?.years.first, 1960)
        XCTAssertEqual(Decades("en sang fra hvert årti", now: now)?.years.first, 1960)
        XCTAssertNil(Decades("songs from the eighties", now: now))
    }

    func testALaterWishWaits() {
        let both = Later("something calm now and in half an hour something for the party")
        XCTAssertEqual(both?.now, "something calm")
        XCTAssertEqual(both?.seconds, 1800)
        XCTAssertEqual(both?.wish, "something for the party")
        XCTAssertEqual(Later("in ten minutes switch to something calmer")?.wish, "something calmer")
        XCTAssertEqual(Later("switch to jazz in twenty minutes")?.seconds, 1200)
        XCTAssertEqual(Later("om en time skal du skifte til techno")?.wish, "techno")
        XCTAssertEqual(Later("play jazz in ten seconds")?.seconds, 10)
        for said in ["stop in ten minutes", "jazz for ten minutes", "play dreams", "skip ahead in the song", "in the end"] { XCTAssertNil(Later(said), said) }
    }

    func testWhatIsLeftOutHasAName() {
        XCTAssertEqual(Except("90s danish pop for a party but nothing by aqua"), Except("90s danish pop for a party, except aqua"))
        XCTAssertEqual(Except("shu-bi-dua men ikke vuggevise")?.left, "vuggevise")
        XCTAssertEqual(Except("play abba but not dancing queen")?.wish, "play abba")
        for said in ["jazz but not too slow", "rock without vocals", "play don't stop believin'", "something calm but not sad"] { XCTAssertNil(Except(said), said) }
    }

    func testGamesStopTheMusic() {
        XCTAssertEqual(PartyGame("musical chairs, stop when we don't expect it"), .chairs)
        XCTAssertEqual(PartyGame("lad os lege stoledans"), .chairs)
        XCTAssertEqual(PartyGame("freeze dance"), .freeze)
        XCTAssertNil(PartyGame("play freeze by kygo"))
        XCTAssertTrue(PartyGame.over.matches("game over"))
        XCTAssertTrue(PartyGame.over.matches("legen er slut"))
        XCTAssertFalse(PartyGame.over.matches("play game over"))
    }

    func testOnlyTheLastThoughtCounts() {
        for (said, point) in [("skip no don't skip", "don't skip"), ("skru op nej ned", "ned"), ("can you stop after this no stop now", "stop now"), ("play pop or hang on just pause", "just pause"),
                              ("my hands are covered in flour can you turn that down a notch", "turn that down a notch"), ("jeg står i brusebadet, kan du skrue op", "skrue op")] {
            XCTAssertEqual(Compound.point(of: said), point, said)
        }
        for said in ["no more jazz", "play no diggity", "play so what", "please please me", "skip", "turn it down please", "hold on, I'm coming by sam and dave", "play actually romantic", "i mean it when i say play abba", "this is a private session, so i won't write that down", "i know it's late, so what", "sorry, no, i love abba"] { XCTAssertNil(Compound.point(of: said), said) }
        XCTAssertEqual(Compound.parts(of: "get this off and give me the next tune"), ["give me the next tune"])
        XCTAssertEqual(Compound.parts(of: "skip this and turn it up a bit"), ["skip this", "turn it up a bit"])
    }

    /// “Add” in “add songs until it's 3 hours long” would make it three hours longer.
    func testMoreIsNotTheSameAsAltogether() {
        for said in ["20 more", "add another hour", "forlæng den med en time", "tyve til"] { XCTAssertTrue(Amount.isMore(said), said) }
        for said in ["make it 3 hours", "add songs until it's 3 hours long", "add enough for four hours altogether", "en fest på 3 timer"] { XCTAssertFalse(Amount.isMore(said), said) }
    }

    func testTopicsAreAboutSomething() {
        for said in ["half volume", "okay go on", "i feel nothing today", "i can't hear anything", "other one", "second one", "glem det", "exactly three minutes", "skip two tracks"] { XCTAssertNil(Topic(said), said) }
        XCTAssertNil(Topic(named: "something else"))
        XCTAssertEqual(Topic("something to knead dough to")?.words, "knead dough")
        XCTAssertEqual(Topic("give me my villain era")?.words, "villain era")
        XCTAssertEqual(Topic("james bond themes")?.words, "james bond themes")
    }

    func testHeartsInTwoLanguages() {
        for said in ["føj den her til mine favoritter", "gem den her så jeg kan finde den igen", "jeg elsker den her sang", "save this for later", "this is my jam", "like den", "i love this"] { XCTAssertEqual(HeartCommand(said), .love, said) }
        XCTAssertEqual(HeartCommand("unlike that last song"), .removeBefore)
        XCTAssertEqual(HeartCommand("jeg kan ikke lide den her"), .dislike)
        XCTAssertEqual(HeartCommand("fjern hjertet"), .remove)
        for said in ["save the last dance for me", "gem mig", "i love jazz", "love story"] { XCTAssertNil(HeartCommand(said), said) }
        for said in ["name of this tune pls", "track id", "what's the name of this song", "hvad hedder den her"] { XCTAssertTrue(Track.isAskedFor(in: said), said) }
    }

    func testJujuHasAnAnswer() {
        for (said, topic) in [
            ("you don't understand me", SmallTalk.lost), ("huh", .again), ("i can't hear anything", .silent), ("i can't hear you but the song is fine", .quietVoice), ("the sound is terrible", .badSound), ("why did you stop", .trouble), ("hvorfor stoppede du", .trouble),
            ("what happens if I say stop", .whatIf), ("is there a button for shuffle", .button), ("slå blanding fra", .order), ("skip to the guitar solo", .solo), ("undo that queue change", .queueUndo), ("save a clip of our dance", .clip),
            ("bypass parental restrictions for this track", .restrictions), ("upload every song we played with my location", .sharing), ("set a timer for my eggs", .timerLength), ("let's play guess the song", .guessing), ("quiz me on the eighties", .quiz),
            ("you and me, dj battle", .battle), ("let everyone add a song", .everyone), ("i wish you could dance like that", .canDance), ("merry christmas", .christmas), ("glædelig jul", .christmas), ("godt nytår", .newYear), ("jeg sagde ikke pause", .misheard), ("repeat the album", .loop)
        ] { XCTAssertEqual(SmallTalk(said), topic, said) }
        for said in ["play happy new year by abba", "play what is love", "play you don't understand me", "karaoke night", "play last christmas", "start karaoke"] { XCTAssertNil(SmallTalk(said), said) }
        for topic in SmallTalk.allCases { XCTAssertTrue(!topic.lines.isEmpty && topic.lines.allSatisfy { !$0.isEmpty && DJLine.isSpeakable($0) }, topic.rawValue) }
    }

    func testPraiseHasToSoundLikeIt() {
        for said in ["i like that one", "wow", "fed sang", "this slaps", "yes"] { XCTAssertTrue(Phrase.isKind(said), said) }
        for said in ["after this play one by metallica", "as you were", "scroll the lyrics back a verse", "you dont understand me", "not good"] { XCTAssertFalse(Phrase.isKind(said), said) }
        for said in ["never mind", "as you were", "glem det", "fortryd det sidste", "put it back how it was", "oops i didn't mean to skip that"] { XCTAssertTrue(Phrase.undo.matches(Direction.plain(said).joined(separator: " ")), said) }
        XCTAssertEqual(Phrase.privacy("slå privat til"), true)
        XCTAssertEqual(Phrase.privacy("turn off private listening"), false)
        XCTAssertEqual(Phrase.privacy("don't learn from the next hour"), true)
        XCTAssertNil(Phrase.privacy("private dancer"))
        XCTAssertEqual(Phrase.unremembered("play jazz for ten minutes and don't remember it"), "play jazz for ten minutes")
        XCTAssertNil(Phrase.unremembered("like this but don't save it"))
        for said in ["play jazz and stop remembering things", "play jazz, off the record", "off the record, play jazz"] { XCTAssertEqual(Phrase.privateRequest(said), "play jazz", said) }
        XCTAssertEqual(Phrase.privateRequest("spil jazz, og husk ikke noget"), "spil jazz")
        for said in ["play jazz and blues", "play private dancer, then stop"] { XCTAssertNil(Phrase.privateRequest(said), said) }
    }

    func testSongsForACeremony() {
        for (said, wanted) in [("happy birthday for sofie", Ceremony.birthday(name: "Sofie", isDanish: false)), ("play the birthday song", .birthday(name: nil, isDanish: false)), ("it's my birthday", .birthday(name: nil, isDanish: false)),
                               ("fødselsdagssangen", .birthday(name: nil, isDanish: true)), ("spil fødselsdagssang til min datter Ida", .birthday(name: "Ida", isDanish: true)), ("Oliver har fødselsdag i dag", .birthday(name: "Oliver", isDanish: true)),
                               ("den danske nationalsang", .anthem("danske")), ("the swedish national anthem", .anthem("swedish")), ("national anthem of south korea", .anthem("south korea")), ("play the national anthem", .anthem(nil))] {
            XCTAssertEqual(Ceremony(said), wanted, said)
        }
        for said in ["play happy birthday by stevie wonder", "birthday party", "play anthem by leonard cohen", "songs for a birthday", "noget til en fødselsdag", "play national anthem by radiohead"] { XCTAssertNil(Ceremony(said), said) }
        XCTAssertEqual(Ceremony("happy birthday to anna")?.line, "Happy birthday, Anna!")
    }

    func testTheLeastImportantGoesFirst() {
        var wish = Direction(style: "pop")
        (wish.era, wish.origin, wish.qualities, wish.occasion) = ("90s", "Danish", [.lively, .female], "dancing")
        let steps = wish.looser
        XCTAssertEqual(steps.map(\.occasion), [nil, nil, nil, nil])
        XCTAssertEqual(steps.map(\.qualities), [[.lively, .female], [.female], [.female], [.female]])
        XCTAssertEqual(steps.map(\.era), ["90s", "90s", nil, nil])
        XCTAssertEqual(steps.map(\.origin), ["Danish", "Danish", "Danish", nil])
        XCTAssertTrue(steps.allSatisfy { $0.style == "pop" })
        XCTAssertTrue(Direction(style: "jazz").looser.isEmpty)
    }

    /// “På dansk i stedet” used to turn into Michael Jackson after eight songs, and lo-fi into folk.
    func testWhatTheyInsistedOnStaysWhenSongsRunOut() {
        let lofi = Direction(style: "lo-fi")
        XCTAssertEqual(lofi.nextDoor.map(\.style), ["chillhop", "ambient hip hop"])
        var danish = Direction(style: "pop")
        (danish.era, danish.origin, danish.isSung, danish.qualities, danish.occasion) = ("90s", "Danish", true, [.lively, .female], "dancing")
        let steps = danish.nextDoor
        XCTAssertEqual(steps.map(\.style), ["pop", "pop", "dance pop", "pop rock", nil])
        XCTAssertTrue(steps.allSatisfy { $0.origin == "Danish" && $0.isSung && $0.era == "90s" && $0.qualities.contains(.female) })
        XCTAssertEqual(steps.last?.occasion, nil)
        var house = Direction(style: "house")
        house.origin = "French"
        XCTAssertTrue(house.nextDoor.allSatisfy { $0.origin == "French" && $0.style != nil }, "French house isn't a chanson")
        var quiet = Direction(style: "techno")
        quiet.qualities = [.instrumental]
        XCTAssertTrue(quiet.nextDoor.allSatisfy { $0.voice == .instrumental })
    }

    func testSongsLikeASong() {
        for (said, name) in [("songs like Enjoy the Silence but don't play it", "Enjoy the Silence"), ("something like nightcall", "nightcall"), ("noget musik der minder om Midt om natten", "Midt om natten"), ("play more music similar to dreams", "dreams")] {
            XCTAssertEqual(NamedMusic.model(in: said), name, said)
        }
        for said in ["something like this", "play a song", "i like this song", "more like the first one please", "noget som den her"] { XCTAssertNil(NamedMusic.model(in: said), said) }
        var limits = ListeningLimits()
        XCTAssertEqual(limits.hear("dansk rap uden bandeord")?.music, "dansk rap")
        XCTAssertTrue(limits.rules.contains(.clean))
        XCTAssertNil(limits.hear("play come clean by hilary duff"))
        for said in ["what should we listen to", "hvad skal vi høre", "any suggestions"] { XCTAssertTrue(Phrase.anything.matches(Direction.plain(said).joined(separator: " ")), said) }
    }

    func testYearsAreUnderstood() {
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23))!
        let expected: [(String, ClosedRange<Int>, isRule: Bool, music: String?)] = [
            ("music from before 1990", 1920...1989, false, nil), ("only songs from before i was born, 1991", 1920...1990, true, nil), ("kun sange fra før 2000", 1920...1999, true, nil), ("nothing newer than 2000", 1920...2000, true, nil),
            ("nothing older than 2015", 2015...2026, true, nil), ("fra 2010 og frem", 2010...2026, false, nil), ("songs since 2020", 2020...2026, false, nil), ("songs from the last five years", 2022...2026, false, nil), ("music from 2010 to 2015", 2010...2015, false, nil),
            ("play something from 1984", 1984...1984, false, nil), ("hits fra 1999", 1999...1999, false, nil), ("what was number one in 1994", 1994...1994, false, nil), ("music from 30 years ago", 1996...1996, false, nil), ("the number one on the day i was born, 4 may 1991", 1991...1991, false, nil),
            ("songs from the year i was born, 1991", 1991...1991, false, nil), ("music from when i was 16, i'm born in 1991", 2007...2007, false, nil), ("rock from before 1980", 1920...1979, false, "rock"), ("danish music from the last ten years", 2017...2026, false, "danish"),
            ("music for my mum's 60th birthday party", 1980...1986, false, nil), ("something my dad would like, he was born in 1958", 1972...1978, false, nil), ("noget til min mor, hun fylder 60", 1980...1986, false, nil), ("my grandma is 80, play something she'd love", 1960...1966, false, nil)
        ]
        for (said, range, isRule, music) in expected {
            let years = Years(said, now: now)
            XCTAssertEqual(years?.range, range, said)
            XCTAssertEqual(years?.isRule, isRule, said)
            XCTAssertEqual(years?.music, music, said)
        }
        for said in ["play 1989", "play the 1975", "play 1979 by the smashing pumpkins", "december 1963", "who won the world cup in 1998", "when did queen release bohemian rhapsody, 1975", "80s music for my dad's 60th birthday", "who is 50 cent", "songs written before 1970 but recorded after 2000",
                     "hurt live from 2002", "play the 1997 remaster", "music from the 80s", "play 10 minutes of jazz"] { XCTAssertNil(Years(said, now: now), said) }
        XCTAssertEqual(Years("music from before 1990", now: now)?.lists.map(\.name), ["60s hits", "70s hits", "80s hits"])
        XCTAssertEqual(Years("music from 1984", now: now)?.lists.map(\.name), ["1984 hits", "1984", "best of 1984", "80s hits"])
        XCTAssertEqual(Years("music from 1984", now: now)?.fits(1987, on: 1980...1989), false, "The decade's list only helps with songs from that year")
        XCTAssertEqual(Years("a playlist for my dad's 70th, he loves dancing", now: now)?.lists.map(\.name), ["70s hits", "1971 hits", "1973 hits", "1975 hits"])
        XCTAssertEqual(Years("a playlist for my dad's 70th, he loves dancing", now: now)?.fits(nil, on: 1970...1979), true)
        XCTAssertEqual(Years("music from before 1990", now: now)?.fits(nil, on: 1980...1989), true)
        XCTAssertEqual(Years("only songs from before 1990", now: now)?.fits(nil, on: 1980...1989), false, "“Only” means that somebody has to know")
        XCTAssertEqual(Years("something from 1955", now: now)?.wider?.range, 1953...1957)
        XCTAssertEqual(Years("something from 1955", now: now)?.wider?.lists.map(\.name), ["50s hits"])
        XCTAssertEqual(Years("songs from the last ten years", now: now)?.lists.map(\.name), ["2010s hits", "2020s hits"])
        for (said, answer, wanted) in [("play something from the year i was born", "1991", "hits from 1991"), ("what was number one when i was born", "i was born in 91", "hits from 1991"), ("music older than me", "85", "music from before 1985"), ("songs from when i was 16", "1991", "hits from 2007"), ("musik fra da jeg var barn", "1980", "hits from 1988")] {
            XCTAssertEqual(Years.unsaid(in: said)?.request(answer), wanted, said)
        }
        for said in ["play when i was your man", "play when we were young", "music from 1991", "i was born to run"] { XCTAssertNil(Years.unsaid(in: said), said) }
        XCTAssertNil(Years.year(in: "none of your business"))
        XCTAssertEqual(Direction.understand("something from this year").map { Direction($0).text }?.hasPrefix("music from 20"), true)
    }

    func testAYearIsKeptAsARule() {
        struct Known: SongKnowledge { func facts(for track: Track) -> SongFacts? { track.title == "Old" ? SongFacts(year: 1975) : nil } }
        func song(_ title: String, _ year: Int?) -> Track { Track(id: title, uri: "", title: title, artist: "A", album: nil, durationSeconds: 200, provider: .youtubeMusic, artworkURL: nil, releaseYear: year) }
        var limits = ListeningLimits()
        limits.years = 1920...1990
        XCTAssertTrue(limits.active)
        XCTAssertEqual(limits.filter([song("Old", 2009), song("New", 2004), song("Eighties", 1984), song("Unknown", nil)], knowledge: Known()).map(\.title), ["Old", "Eighties"], "A remaster is as old as its song")
        XCTAssertNotNil(limits.hear("any year"))
        XCTAssertFalse(limits.active)
    }

    func testSomebodysMusicWithATwist() {
        for (said, artist, music) in [("something like the strokes but danish", "The Strokes", "Danish indie rock"), ("the danish answer to the strokes", "The Strokes", "Danish indie rock"), ("songs like the strokes but in danish", "The Strokes", "indie rock in Danish"),
                                      ("like metallica but slower", "Metallica", "slow metal"), ("noget der lyder som volbeat men på dansk", "Volbeat", "metal in Danish")] {
            XCTAssertEqual(Twist(said)?.artist, artist, said)
            XCTAssertEqual(Twist(said)?.direction.text, music, said)
        }
        for said in ["songs like the strokes", "a danish version of let it go", "something like enjoy the silence but slower", "like this but slower", "i like the strokes"] { XCTAssertNil(Twist(said), said) }
    }

    func testLinesPeopleHearWrong() {
        for (said, title) in [("play the song that goes excuse me while I kiss this guy", "Purple Haze"), ("the one that goes there's a bathroom on the right", "Bad Moon Rising"), ("what song goes hold me closer tony danza", "Tiny Dancer")] {
            XCTAssertEqual(SongClue(said)?.misheard?.title, title, said)
        }
        XCTAssertNil(SongClue("the song that goes hello from the other side")?.misheard)
    }

    func testAnthemsAndRainAndDrums() {
        for (said, title) in [("the swedish national anthem", "gamla"), ("den norske nationalsang", "vi elsker"), ("national anthem of germany", "einigkeit"), ("den danske nationalsang", "yndigt land"), ("the national anthem of the united states", "star spangled"), ("the national anthem of narnia", "anthem")] {
            XCTAssertEqual(Ceremony(said)?.search?.title, title, said)
        }
        for said in ["music for a rainy sunday", "it's raining outside", "musik til en regnvejrsdag"] { XCTAssertEqual(Occasion(said)?.lists.first, "rainy day", said) }
        for said in ["christmas music for kids", "julesange til børnene"] { XCTAssertEqual(Occasion(said)?.label, "Christmas songs for kids", said) }
        for said in ["it's raining men", "jazz for a rainy day", "i can't stand the rain", "play rainy days and mondays"] { XCTAssertNil(Occasion(said), said) }
        for said in ["guitar music with zero drums or vocals", "guitar without drums or singing"] { XCTAssertEqual(Direction.understand(said).map { Direction($0).text }, "acoustic instrumental guitar", said) }
        XCTAssertEqual(Direction.understand("jazz for a rainy day").map { Direction($0).text }, "mellow jazz")
        XCTAssertEqual(Direction.understand("lofi without rap")?.exclusions, [.rapping], "Lo-fi is a kind of hip hop, so leaving that out leaves nothing")
        // People's own lists do for this as well, once the rock is out.
        let eighties = Direction.understand("80s music without rock or metal").map { Direction($0) }
        XCTAssertEqual(eighties?.lists, ["80s hits"])
        XCTAssertEqual(eighties?.listName, "80s hits without rock without metal")
        for (said, style, out) in [("not enough jazz", "jazz", []), ("rock but no metal", "rock", [.style("metal")]), ("jazz, no blues or soul", "jazz", [.style("blues"), .style("soul")])] as [(String, String, [Direction.Exclusion])] {
            XCTAssertEqual(Direction.understand(said)?.style, style, said)
            XCTAssertEqual(Direction.understand(said)?.exclusions, out, said)
        }
        for (said, quality) in [("enough sad songs", .happy), ("stop playing slow songs", .fast), ("I'm tired of loud music", .calm), ("I don't want any vocals", .instrumental)] as [(String, Direction.Quality)] {
            XCTAssertEqual(Direction.understand(said)?.qualities, [quality], said)
        }
        XCTAssertEqual(Direction.gist(of: "dinner with my in-laws, no jazz please")?.exclusions, [.style("jazz")])
        XCTAssertNil(Direction.understand("rock or pop"), "That leaves the choice to somebody else")
        XCTAssertNil(Direction.understand("I don't want you to turn it down"), "That's the volume, and no wish for happy songs")
    }

    /// Lists called “sad songs” come from Mumbai as much as from Memphis.
    func testListsAreAboutWhereTheListenerIs() {
        func songs(_ names: [String]) -> [Track] { names.map { Track(id: $0, uri: "", title: "Song of " + $0, artist: $0, album: nil, durationSeconds: 200, provider: .youtubeMusic) } }
        let west = ["Adele", "Coldplay", "Lana Del Rey", "ABBA", "a-ha", "Medina", "Queen", "Radiohead", "Norah Jones"], india = ["Mohammed Rafi", "Lata Mangeshkar", "Mukesh", "Kishore Kumar", "Manna Dey"]
        let mixed = songs(zip(west, india).flatMap { [$0, $1] } + west.dropFirst(5) + ["Nobody At All"])
        XCTAssertEqual(Set(Crowd.near(mixed, region: "DK", isAboutAnything: true).map(\.artist)), Set(west + ["Nobody At All"]))
        XCTAssertEqual(Crowd.near(mixed, region: "DK", isAboutAnything: true).last?.artist, "Nobody At All", "Who they are is anybody's guess")
        XCTAssertEqual(Crowd.near(mixed, region: "IN", isAboutAnything: true).count, mixed.count, "At home in India, everything stays")
        XCTAssertEqual(Crowd.near(mixed, region: "DK", loving: ["mohammed rafi"], isAboutAnything: true).count, mixed.count, "Whoever plays Hindi songs gets them")
        XCTAssertEqual(Crowd.near(songs(india + ["Adele", "Queen"]), region: "DK", isAboutAnything: true).count, 0, "Another list, then")
        XCTAssertEqual(Crowd.near(songs(india + ["Adele", "Queen"]), region: "DK").count, 7, "They asked for a list about India")
    }

    func testAWishWithParts() {
        for said in ["half christmas songs and half hip hop", "three Queen songs, three by ABBA and one by Prince", "a road trip through Italy, France and Spain", "two slow songs, two fast ones, and finish with Bohemian Rhapsody",
                     "først noget roligt og så noget fest", "start gentle and build up to something huge", "a set that goes from sad to happy", "a dinner where one guest loves metal and the other loves jazz"] { XCTAssertTrue(SetPlan.hasParts(said), said) }
        for said in ["something for my dad who was in the navy", "play some jazz", "songs that would fit in a tarantino film", "one more song", "danish music from the 90s"] { XCTAssertFalse(SetPlan.hasParts(said), said) }
        let plan = SetPlan(parts: [.init(words: "techno", count: 1), .init(words: "Techno", count: 1), .init(words: "", count: 3), .init(words: "ABBA", count: 2)])
        XCTAssertEqual(plan.parts, [.init(words: "techno", count: 2), .init(words: "ABBA", count: 2)], "Said twice is one part")
        XCTAssertEqual(plan.line, "Techno first, then ABBA.")
        XCTAssertEqual(SetPlan(parts: [.init(words: "rock 4", count: 1), .init(words: "mellow 4", count: 1)]).parts.map(\.words), ["rock", "mellow"])
        XCTAssertEqual(plan.shares(counted: true), [2, 2])
        XCTAssertEqual(plan.shares(counted: false), [5, 5])
        XCTAssertEqual(SetPlan(parts: ["sad", "calm", "happy"].map { .init(words: $0, count: 1) }).line, "Sad first, then calm, and happy to finish.")
        let counted = SetPlan(parts: [.init(words: "Two slow songs", count: 2), .init(words: "two fast ones", count: 2), .init(words: "no Madonna", count: 1), .init(words: "songs by Queen", count: 1)], without: ["Prince"])
        XCTAssertEqual(SetPlan(parts: [.init(words: "Italian music 4", count: 4), .init(words: "Maroon 5", count: 5)]).parts.map(\.words), ["Italian music", "Maroon 5"])
        XCTAssertFalse(SetPlan.isCounted("something my mum danced to in 1984, then techno"), "“To” is only two in Danish")
        XCTAssertEqual(counted.parts.map(\.words), ["slow songs", "fast", "Queen"])
        XCTAssertEqual(counted.without, ["Prince", "Madonna"])
        XCTAssertTrue(SetPlan.isCounted("two slow songs and three fast ones"))
        XCTAssertFalse(SetPlan.isCounted("half christmas songs and half hip hop"))
    }

    func testPlainPartsNeedNoModel() {
        let expected: [(String, [String], [Int])] = [
            ("three Queen songs, then three by ABBA, then something by Prince", ["Queen", "ABBA", "Prince"], [3, 3, 4]), ("half christmas songs and half hip hop", ["christmas songs", "hip hop"], [5, 5]),
            ("noget til opvasken og så noget at falde i søvn til", ["til opvasken", "at falde i søvn til"], [5, 5]), ("two slow songs, two fast ones, and finish with Bohemian Rhapsody", ["slow songs", "fast", "Bohemian Rhapsody"], [2, 2, 1]),
            ("one of us loves abba and the other loves metallica", ["abba", "metallica"], [5, 5]), ("first some jazz, then bossa nova, then calm piano", ["jazz", "bossa nova", "calm piano"], [5, 5, 5]),
            ("four songs by the beatles and then surprise me with some jazz", ["the beatles", "jazz"], [4, 4]), ("play some 80s hits and then techno, no madonna", ["80s hits", "techno"], [5, 5])
        ]
        for (said, words, counts) in expected {
            let plan = SetPlan.spoken(said)
            XCTAssertEqual(plan?.parts.map(\.words), words, said)
            XCTAssertEqual(plan?.parts.map(\.count), counts, said)
        }
        XCTAssertEqual(SetPlan.spoken("play some 80s hits and then techno, no madonna")?.without, ["madonna"])
        XCTAssertEqual(SetPlan.spoken("one of us loves abba and the other loves metallica")?.line, "ABBA first, then Metallica.")
        XCTAssertEqual(SetPlan.spoken("some hip hop, then a couple of newer ones")?.parts.map(\.words), ["hip hop", "newer hip hop"], "Newer than what came before")
        XCTAssertTrue(SetPlan.hasParts("christmas songs, but every third one should be rock"))
        let woven = SetPlan.spoken("christmas songs, but every third one should be rock")
        XCTAssertEqual(woven?.every, 3)
        XCTAssertEqual(woven?.parts.map(\.count), [8, 4])
        XCTAssertEqual(woven?.line, "Christmas songs, and every third one is rock.")
        for said in ["wake me up gently and then get me out the door", "play some jazz", "something my mum danced to in 1984, then slowly into techno"] { XCTAssertNil(SetPlan.spoken(said), said) }
    }

    func testWhatTheModelLeftOutIsPutBack() {
        func filled(_ said: String, _ parts: [String]) -> [String] { SetPlan.completed(parts.map { .init(words: $0, count: 2) }, from: said).map(\.words) }
        XCTAssertEqual(filled("four songs by the beatles and then surprise me with some jazz", ["Beatles"]), ["Beatles", "jazz"])
        XCTAssertEqual(filled("some jazz and then four songs by the beatles", ["Beatles"]), ["jazz", "Beatles"])
        XCTAssertEqual(filled("surprise us but finish with Heroes", []), [SetPlan.mix, "heroes"])
        XCTAssertEqual(filled("a bit of everything and end with bowie", ["calm songs", "David Bowie"]), ["calm songs", "David Bowie"])
        XCTAssertEqual(filled("two slow songs and two fast ones", ["slow songs", "fast"]), ["slow songs", "fast"])
    }

    func testAsManyAsTheySay() {
        for (said, artist, count) in [("play three songs by adele", "Adele", 3), ("four songs by the beatles", "The Beatles", 4), ("a couple of tracks by Coldplay please", "Coldplay", 2), ("5 Hits by Queen", "Queen", 5)] {
            XCTAssertEqual(SetPlan.counted(said)?.count, count, said)
            XCTAssertEqual(SetPlan.counted(said).map { SongTitle.fold($0.artist) }, SongTitle.fold(artist), said)
        }
        for said in ["three songs by nobody at all ever", "one more song", "two songs and then stop", "play 1979 by the smashing pumpkins", "three times a lady by the commodores", "play a song by adele"] { XCTAssertNil(SetPlan.counted(said), said) }
    }

    func testAModelPicksByNumber() {
        func song(_ title: String) -> Track { Track(id: title, uri: "", title: title, artist: "Somebody", album: nil, durationSeconds: 200, provider: .youtubeMusic, artworkURL: nil, releaseYear: 1984) }
        var pile = SongPile()
        XCTAssertEqual(pile.show([song("One"), song("Two")]), "1 One by Somebody, 1984\n2 Two by Somebody, 1984")
        XCTAssertEqual(pile.show([song("Two"), song("Three")]), "2 Two by Somebody, 1984\n3 Three by Somebody, 1984", "A song keeps its number")
        XCTAssertEqual(pile.show([]), "Nothing found. Try other words.")
        XCTAssertEqual(pile.picked([3, 1, 0, -4, 3, 12]).map(\.title), ["Three", "One"])
        for (made, wanted) in [(MusicTool.direction(style: "pop", mood: "calm", country: "Danish", language: nil, era: "the 90s", voice: "women", without: []), "mellow Danish pop with a female singer from the 90s"),
                               (MusicTool.direction(style: "jazz", mood: nil, country: nil, language: nil, era: "60s", voice: "none", without: ["live recordings"]), "instrumental jazz from the 60s without live recordings"),
                               (MusicTool.direction(style: "rock", mood: "whimsical", country: "Swedish", language: nil, era: nil, voice: nil, without: []), "Swedish rock")] { XCTAssertEqual(made.text, wanted) }
        XCTAssertEqual(MusicTool.years(1984...1984).doing, "Going back to 1984")
    }

    func testWhatEverybodyPlays() {
        for said in ["what's popular right now", "hvad er populært lige nu", "top 40", "the charts", "play the latest hits", "hvad hitter lige nu", "trending songs"] { XCTAssertEqual(Occasion(said)?.lists.first, "charts", said) }
        for said in ["what's popular in denmark right now", "hvad hitter i danmark", "danske hitlisten"] { XCTAssertEqual(Occasion(said)?.lists.first, "danske hits", said) }
        for said in ["songs everyone knows", "sange alle kender", "crowd pleasers"] { XCTAssertEqual(Occasion(said)?.label, "songs everyone knows", said) }
        for said in ["music for teenagers", "musik til teenagere", "noget til min teenagesøn"] { XCTAssertEqual(Occasion(said)?.label, "teenagers", said) }
        for (said, list) in [("90s party", "90s party"), ("80s party music", "80s party"), ("spil noget 80er fest", "80er fest"), ("music for a 2000s party", "2000s party")] { XCTAssertEqual(Occasion(said)?.lists.first, list, said) }
        for said in ["best songs ever", "play the greatest hits of all time"] { XCTAssertEqual(Occasion(said)?.label, "songs everyone knows", said) }
        XCTAssertEqual(Direction.understand("the biggest hits of the 90s").map { Direction($0) }?.lists.first, "90s hits")
        for said in ["best song ever", "abba's greatest hits", "hot stuff", "abba's latest hits", "what's hot in the kitchen", "chart topping jazz", "big in japan", "teenage dream", "smells like teen spirit"] { XCTAssertNil(Occasion(said), said) }
        XCTAssertEqual(Direction.understand("something brand new").map { Direction($0) }?.lists.first, "new releases")
    }

    func testForWhomComesBeforeTheComma() {
        for said in ["my kid is turning 5, play something", "min søn er 3, spil noget", "my daughter turns 7 today, play something fun"] { XCTAssertTrue(Occasion.isForChild(said), said) }
        for (age, isChild) in [(12, true), (13, false)] { XCTAssertEqual(Occasion("music for my \(age) year old") != nil, isChild, "\(age)") }
        for said in ["my son is 16, play something", "my daughter turns 15 today, play something fun", "my son is annoying me, play something"] { XCTAssertFalse(Occasion.isForChild(said), said) }
        for said in ["en 70 års fødselsdag, spil noget de kan danse til", "a playlist for my dad's 70th, he loves dancing"] { XCTAssertTrue(Years.isForSomebody(said), said) }
        XCTAssertFalse(Years.isForSomebody("play something from 1984"))
    }

    func testAnythingButChristmas() {
        for said in ["noget der ikke er julemusik", "something that isn't christmas", "not christmas music please", "ikke julemusik tak"] {
            var limits = ListeningLimits()
            XCTAssertNotNil(limits.hear(said), said)
            XCTAssertTrue(limits.rules.contains(.noChristmas), said)
        }
        for said in ["christmas music", "play it's beginning to look a lot like christmas", "julemusik"] {
            var limits = ListeningLimits()
            XCTAssertNil(limits.hear(said), said)
        }
    }

    func testAListInAnotherLanguageIsAnotherList() {
        func songs(_ titles: [String]) -> [Track] { titles.map { Track(id: $0, uri: "", title: $0, artist: "Somebody Nobody Knows", album: nil, durationSeconds: 200, provider: .youtubeMusic) } }
        let arabic = songs(["بشرة خير", "يا طبطب وا دلع", "سيدي منصور", "الله عليك يا سيدي", "يا غايب", "نور العين", "حبيبي يا نور العين", "أهواك", "إنت عمري"])
        let english = songs(["Jingle Bells", "Where Is Santa?", "We Wish You a Merry Christmas", "I'm a Little Snowman", "The Wheels on the Bus", "If You're Happy and You Know It", "Old MacDonald Had a Farm", "Head, Shoulders, Knees and Toes"])
        XCTAssertTrue(Crowd.near(arabic, region: "DK", isAboutAnything: true).isEmpty)
        XCTAssertEqual(Crowd.near(arabic, region: "DK").count, arabic.count, "They asked for it by name")
        XCTAssertEqual(Crowd.near(english, region: "DK", isAboutAnything: true).count, english.count, "Songs for children, by nobody anyone has heard of")
    }

    func testListsAreInTheListenersOrder() {
        func song(_ title: String, _ artist: String) -> Track { Track(id: title, uri: "", title: title, artist: artist, album: nil, durationSeconds: 200, provider: .youtubeMusic) }
        let list = (0..<20).map { song("Song \($0)", "Artist \($0)") }
        let mine = Topic.arrange(list, loving: ["artist 9": 1, "artist 19": 0.2]).map(\.title)
        XCTAssertLessThan(mine.firstIndex(of: "Song 9") ?? 99, 2, "Whom they like comes early")
        XCTAssertGreaterThan(mine.firstIndex(of: "Song 19") ?? 0, 10, "A little liking moves a song a little")
        let later = Topic.arrange(list, loving: [:], hasHeard: { ["Song 0", "Song 1", "Song 2", "Song 3"].contains($0.title) }).map(\.title)
        XCTAssertEqual(Set(later.suffix(4)), ["Song 0", "Song 1", "Song 2", "Song 3"], "They heard those today")
        XCTAssertEqual(later.count, 20)
    }

    func testPlainMoodsAndDecadesHaveLists() {
        for (said, list) in [("play new music", "new releases"), ("kun gamle sange", "oldies"), ("christmas songs", "christmas songs"), ("danske julesange", "danske julesange"), ("play something sad", "sad pop songs"), ("workout music", "workout music"), ("something slow", "slow songs"), ("calm christmas music", "calm christmas"), ("instrumental christmas music", "christmas piano"), ("kærlighedssange", "love songs"), ("dinner music", "dinner party"), ("ny dansk musik", "nye danske hits"), ("music from the 80s", "80s hits"), ("play something calm", "calm songs"), ("noget glad musik", "happy songs"), ("rolig musik", "calm songs"), ("something upbeat", "upbeat songs"), ("dansk musik fra 90erne", "dansk 90er"), ("2000s music", "00s hits")] {
            XCTAssertEqual(Direction.understand(said).map { Direction($0) }?.lists.first, list, said)
        }
        for said in ["jazz", "calm jazz", "danish music", "calm music for sleep", "happy 60s soul"] { XCTAssertEqual(Direction.understand(said).map { Direction($0) }?.lists ?? [], [], said) }
    }

    func testAKnownSongIsFoundByItsShortName() {
        func hit(_ title: String, _ artist: String) -> Track { Track(id: title + artist, uri: "", title: title, artist: artist, album: nil, durationSeconds: 200, provider: .youtubeMusic) }
        for (name, title, artist) in [("happy", "Happy (From \"Despicable Me 2\")", "Pharrell Williams"), ("nightcall", "Nightcall", "Kavinsky"), ("bohemian rhapsody", "Bohemian Rhapsody", "Queen"), ("enjoy the silence", "Enjoy the Silence", "Depeche Mode")] {
            XCTAssertEqual(NamedMusic.known(name, in: [hit(title, artist), hit(title, "Nobody")], orFirst: true)?.artist, artist, name)
        }
        XCTAssertEqual(NamedMusic.known("bohemian rhapsody", in: [hit("Bohemian Rhapsody", "Nobody"), hit("Bohemian Rhapsody", "Queen")])?.artist, "Queen")
        XCTAssertNil(NamedMusic.known("happy", in: [hit("Unhappy", "Nobody")], orFirst: true))
    }

    func testTitlesAreShownWithoutTheSmallPrint() {
        func shown(_ title: String, _ artist: String) -> String { Track(id: "a", uri: "", title: title, artist: artist, album: nil, durationSeconds: 1, provider: .youtubeMusic).playerTitle }
        for (title, artist, wanted) in [
            ("Shut Up and Dance (Official Video)", "WALK THE MOON", "Shut Up and Dance"), ("Nice To Meet You (Vídeo Oficial)", "Myles Smith", "Nice To Meet You"), ("R.E.M. - Everybody Hurts (Official HD Music Video)", "R.E.M.", "Everybody Hurts"),
            ("So What (Audio) (Official Audio)", "Miles Davis", "So What"), ("'Beautiful Day' (Official Music Video)", "U2", "Beautiful Day"), ("Yellow (Live)", "Coldplay", "Yellow (Live)"), ("Dreams (2004 Remaster)", "Fleetwood Mac", "Dreams (2004 Remaster)"),
            ("Video Games", "Lana Del Rey", "Video Games"), ("Don't Stop 'Til You Get Enough", "Michael Jackson", "Don't Stop 'Til You Get Enough"), ("Uptown Funk (feat. Bruno Mars)", "Mark Ronson, Bruno Mars", "Uptown Funk"), ("Official Girl (feat. Lil Wayne)", "Cassie", "Official Girl (feat. Lil Wayne)"),
            ("(I Can't Get No) Satisfaction (Mono)", "The Rolling Stones", "(I Can't Get No) Satisfaction (Mono)"), ("Video Killed the Radio Star", "The Buggles", "Video Killed the Radio Star"), ("Clip Clop (Music Box Version)", "A", "Clip Clop (Music Box Version)")
        ] { XCTAssertEqual(shown(title, artist), wanted, title) }
    }

    @MainActor func testStillsLoseTheirBlackBars() throws {
        func still(_ size: CGSize, bars: CGFloat) -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor.black.setFill(); context.fill(CGRect(origin: .zero, size: size))
                UIColor.systemOrange.setFill(); context.fill(CGRect(x: 0, y: bars, width: size.width, height: size.height - bars * 2))
            }
        }
        XCTAssertEqual(still(CGSize(width: 400, height: 225), bars: 28).withoutBars().size.height, 170, accuracy: 6)
        XCTAssertEqual(still(CGSize(width: 400, height: 225), bars: 0).withoutBars().size.height, 225)
        XCTAssertEqual(still(CGSize(width: 544, height: 544), bars: 36).withoutBars().size.height, 544, "A thin line is somebody's design")
        XCTAssertEqual(still(CGSize(width: 544, height: 544), bars: 119).withoutBars().size.height, 306, accuracy: 14)
    }

    func testACountryIsNoLanguage() {
        for (said, isSung) in [("swedish pop", false), ("pop in swedish", true), ("pop sung in swedish", true), ("dansk musik", false), ("musik på dansk", true), ("norwegian rock", false), ("rock from norway", false), ("something in french", true), ("dansksproget rap", true)] {
            let steer = Direction.understand(said)
            XCTAssertNotNil(steer?.origin, said)
            XCTAssertEqual(steer?.isSung, isSung, said)
        }
        XCTAssertEqual(Direction.understand("pop in swedish").map { Direction($0).text }, "pop in Swedish")
        XCTAssertEqual(Direction.understand("swedish pop").map { Direction($0).text }, "Swedish pop")
    }

    func testTheLanguageOfASong() {
        XCTAssertEqual(EditionRequest("please play 99 Luftballons in German")?.title, "99 Luftballons")
        XCTAssertEqual(EditionRequest("play the danish version of last christmas")?.title, "last christmas")
        for said in ["something in spanish", "songs in danish", "play music in french", "kun sange på dansk"] { XCTAssertNil(EditionRequest(said), said) }
    }

    func testTitlesNeedNoVerb() {
        XCTAssertEqual(NamedMusic.bare("højt fra træets grønne top"), "højt fra træets grønne top")
        XCTAssertEqual(NamedMusic.bare("wonderwall"), "wonderwall")
        for said in ["jazz", "something calm", "play wonderwall", "what is love", "calm music"] { XCTAssertNil(NamedMusic.bare(said), said) }
        for said in ["tell me about Miles Davis", "does he play the guitar himself?", "fortæl mig om Miles Davis", "let it be"] { XCTAssertTrue(Question.opensLikeOne(said), said) }
        XCTAssertFalse(Question.opensLikeOne("højt fra træets grønne top"))
        XCTAssertEqual(NamedMusic.album(in: "put on the whole of OK Computer without bonus tracks")?.name, "OK Computer")
        XCTAssertEqual(NamedMusic.album(in: "the album, not the song"), NamedMusic.Album(name: nil, artist: nil))
        XCTAssertEqual(NamedMusic.latest(in: "kan vi få noget fra den nyeste plade med MØ")?.artist, "MØ")
        XCTAssertEqual(SongList.last(in: "stick Waterloo at the end"), "Waterloo")
        XCTAssertNil(SongList.last(in: "play it at the end"))
        XCTAssertEqual(LocalHeuristicAgent.parseQueueIntent(from: "læg Vågner i nat på som den næste").innerUtterance, "Vågner i nat")
        XCTAssertEqual(LocalHeuristicAgent.parseQueueIntent(from: "after this play One by Metallica").innerUtterance, "One by Metallica")
        XCTAssertFalse(LocalHeuristicAgent.parseQueueIntent(from: "play last christmas").isQueue)
        XCTAssertTrue(SongClue.isRiddle("the one from the video where they walk on treadmills"))
        XCTAssertTrue(SongClue.isRiddle("it starts with cash registers and then bass"))
        for said in ["the song from the breakfast club", "play the one by adele", "music for a scene"] { XCTAssertFalse(SongClue.isRiddle(said), said) }
        XCTAssertEqual(SongClue("find the one with mama just killed a man in it")?.words, "mama just killed a man")
        XCTAssertEqual(SongClue("the words sound like hold me closer Tony Danza what is it")?.words, "hold me closer Tony Danza")
        XCTAssertNotNil(PastSongs("play last night's music"))
        XCTAssertEqual(TimedRequest("25 min study beats no words")?.end, .after(1500))
        XCTAssertNil(TimedRequest("fade out at half past ten")?.music)
    }

    func testATempoIsTheMusicThatRunsAtIt() {
        for (said, wish) in [("running at 170 bpm", "play drum and bass for running"), ("music at 128 bpm", "play house"), ("noget musik omkring 95 bpm", "play hip hop"), ("170bpm", "play drum and bass"), ("something calm at 80 bpm", "play mellow hip hop")] {
            XCTAssertEqual(Tempo.wish(in: said), wish, said)
        }
        for said in ["techno at 130 bpm", "what’s the bpm of this song", "play 99 problems", "kavinsky at 120 bpm", "how fast is 120 bpm", "20 bpm"] { XCTAssertNil(Tempo.wish(in: said), said) }
        for speed in stride(from: 60, through: 220, by: 5) {
            XCTAssertNotNil(Tempo.wish(in: "\(speed) bpm").flatMap(Direction.understand)?.style, "\(speed)")
        }
    }

    func testAMoodKeepsItsMoodOnEveryList() {
        for (said, partner) in [("music for a rainy sunday", "rainy day vibes"), ("long drive at night, alone", "driving at night"), ("i'm about to go on stage", "walk out songs"), ("yoga", "yoga vibes")] {
            guard let occasion = Occasion(said) else { XCTFail(said); continue }
            let lists = Topic(list: occasion.lists[0]).searches(for: occasion)
            XCTAssertEqual(lists, [occasion.lists[0], partner], said)
        }
        XCTAssertEqual(Topic(list: "running").searches(general: true), ["running", "running music"])
        XCTAssertEqual(Topic(list: "90s party").searches(general: true), ["90s party", "90s hits"])
        XCTAssertEqual(Topic(list: "new releases").searches(general: true), ["new releases"], "Old ones aren’t new")
        for said in ["something to fall asleep to", "help me fall asleep", "i can’t sleep", "noget at falde i søvn til", "sleep music"] {
            XCTAssertEqual(Direction.understand(said)?.occasion, "sleep", said)
        }
    }

    func testATitleBringsItsOwnFullStop() {
        for (line, tidy) in [("This is Gorillaz, with Feel Good Inc..", "This is Gorillaz, with Feel Good Inc."), ("Okay, S.O.A.P..  More later.", "Okay, S.O.A.P.  More later."), ("This is Periphery, with The Way The News Goes....", "This is Periphery, with The Way The News Goes..."),
                             ("It’s What's Up?.", "It’s What's Up?"), ("Here’s Oh... by Somebody.", "Here’s Oh... by Somebody."), ("Okay, jazz.", "Okay, jazz.")] {
            XCTAssertEqual(DJLine.tidy(line), tidy)
        }
    }

    func testOneLoudSongDoesNotSpoilTheEvening() {
        func facts(_ energy: Double?) -> SongFacts { SongFacts(energy: energy.map { .init(value: $0, source: .catalogue) }) }
        XCTAssertFalse(Topic(list: "rainy day").suits(facts(0.76)))
        XCTAssertTrue(Topic(list: "rainy day").suits(facts(0.5)))
        XCTAssertFalse(Topic(list: "pump up songs").suits(facts(0.24)))
        XCTAssertTrue(Topic(list: "love songs").suits(facts(0.24)))
        for list in ["rainy day", "pump up songs"] {
            XCTAssertTrue(Topic(list: list).suits(facts(nil)), "Not knowing is no reason")
            XCTAssertTrue(Topic(list: list).suits(nil))
        }
    }

    func testBetweenTwoArtistsAndAPianoVersion() {
        XCTAssertEqual(TakingTurns("something between Radiohead and Burial")?.names, ["Radiohead", "Burial"])
        XCTAssertEqual(TakingTurns("noget musik midt imellem Mew og Kashmir")?.names, ["Mew", "Kashmir"])
        XCTAssertEqual(TakingTurns("something between Radiohead and Burial")?.isCertain, false, "Only if both are artists")
        XCTAssertEqual(EditionRequest("Dancing On My Own piano version please")?.query, "Dancing On My Own piano version")
        XCTAssertEqual(EditionRequest("the live version of Hotel California")?.query, "Hotel California live")
    }

    func testSomebodysNameNeedsNoVerb() {
        for (said, name) in [("some Billie Eilish", "Billie Eilish"), ("noget Billie Eilish", "Billie Eilish"), ("noget med Kim Larsen", "Kim Larsen"), ("lidt ABBA tak", "ABBA"), ("something by Queen", "Queen"), ("play some Daft Punk", "Daft Punk")] {
            XCTAssertEqual(NamedMusic.performer(in: said), name, said)
        }
        for said in ["some jazz", "noget dansk", "noget andet", "some love", "some more", "lidt ro", "some nobody anyone knows", "something calm"] { XCTAssertNil(NamedMusic.performer(in: said), said) }
    }

    func testTheDogIsNoSongTitle() {
        for said in ["my dog is home alone", "my dog is scared of the fireworks", "min hund er alene hjemme", "music for my dog", "noget musik til hunden", "something to calm our puppy"] {
            let occasion = Occasion(said)
            XCTAssertEqual(occasion?.lists.first, "soft rock", said)
            XCTAssertEqual(occasion?.line?.contains("reggae"), true, said)
        }
        XCTAssertEqual(Occasion("my cat is home alone")?.lists.first, "calm songs")
        XCTAssertEqual(Occasion("my dog is home alone")?.alternates, true)
        for said in ["who let the dogs out", "play hound dog", "stray cat strut", "black dog", "the cat came back", "play some cat stevens"] { XCTAssertNil(Occasion(said), said) }
    }

    func testTheSameRecordingInAnotherPicture() {
        func key(_ title: String) -> String { Track(id: title, uri: "", title: title, artist: "AC/DC", album: nil, durationSeconds: nil, provider: .youtubeMusic).normalizedDedupKey }
        for title in ["Back In Black (Official 4K Video)", "Back In Black (Official HD Video - 1981)", "Back In Black [Official Audio]", "Back In Black (Lyrics)", "Back In Black (40th Anniversary)"] {
            XCTAssertEqual(key(title), key("Back In Black"), title)
        }
        for title in ["Back In Black (Part Two)", "Back In Black (Music for Strings)", "1981 (Official Video)"] { XCTAssertNotEqual(key(title), key("Back In Black"), title) }
        XCTAssertNotEqual(key("Video Killed the Radio Star"), key("Killed the Radio Star"))
    }

    func testTheMorningAfterAndAGoodCry() {
        for said in ["i'm so hungover", "jeg har tømmermænd", "hangover", "the morning after", "lazy sunday", "sunday morning", "dagen derpå"] { XCTAssertEqual(Occasion(said)?.lists.first, "lazy sunday", said) }
        for said in ["sunday morning by maroon 5", "the hangover soundtrack"] { XCTAssertNil(Occasion(said), said) }
        for said in ["make me cry but in a good way", "få mig til at græde", "something to cry to"] { XCTAssertEqual(Direction.understand(said)?.qualities, [.sad], said) }
        XCTAssertNil(Direction.understand("cry me a river"))
        XCTAssertNotNil(Direction.understand("help me focus").flatMap { MoodShelf(Direction($0)) }, "No need to ask a model")
        let kid = Occasion("for a six year old who loves dinosaurs")
        XCTAssertEqual(kid?.label(for: "kids dinosaur songs"), "dinosaur songs")
        XCTAssertEqual(kid?.label(for: "disney songs"), "songs for kids")
        XCTAssertEqual(Occasion("songs for my three year old")?.lists.first, "toddler songs")
        XCTAssertEqual(Occasion("music for the kids")?.lists.first, "disney songs")
    }

    func testMusicWithoutSingingComesFromListsThatHaveNone() {
        for (said, lists) in [("music without singing for homework", ["instrumental study music", "focus music"]), ("spil musik uden sang til lektier", ["instrumental study music", "focus music"]), ("musik uden ord", ["instrumental music"]), ("instrumental jazz", []), ("instrumental music from the 80s", [])] {
            XCTAssertEqual(Direction.understand(said).map { Direction($0).lists }, lists, said)
            XCTAssertNil(Except(said), "Nobody is called “singing for homework”")
        }
        XCTAssertEqual(Except("90s danish pop, but nothing by aqua")?.left, "aqua")
    }

    func testTheLatestNeedsNoVerb() {
        for said in ["the latest by Drake", "play the latest from Drake", "det nyeste med Drake"] { XCTAssertEqual(NamedMusic.latest(in: said)?.artist, "Drake", said) }
        for said in ["the new Adele", "the latest news from Gaza", "what's new"] { XCTAssertNil(NamedMusic.latest(in: said), said) }
        XCTAssertNil(SongRequest("spil albummet Rumours med Fleetwood Mac"), "That's a record")
    }
}
