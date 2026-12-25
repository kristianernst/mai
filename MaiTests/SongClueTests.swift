import XCTest
@testable import Mai

/// What people say when they don't know, or only know, the name.
final class SongClueTests: XCTestCase {
    /// L is a line from the song, D a description, and ? a question.
    func testRememberedSongs() {
        let clues: [(String, String?)] = [
        ("what's that song that goes hello from the other side","L hello from the other side ?"), ("play the one that goes we're no strangers to love","L we're no strangers to love"),
        ("play the song with the lyrics I can feel it coming in the air tonight","L I can feel it coming in the air tonight"), ("that song that goes na na na na hey hey hey goodbye","L na na na na hey hey hey goodbye ?"),
        ("which song goes is this the real life is this just fantasy","L is this the real life is this just fantasy ?"), ("hvad hedder den der går om lidt bliver her stille","L om lidt bliver her stille ?"),
        ("I have this song stuck in my head, cause baby you're a firework","L cause baby you're a firework ?"), ("find the song that says I want to break free from your lies","L I want to break free from your lies ?"),
        ("hvad er det for en sang hvor de synger så sig mig hvad du vil","L så sig mig hvad du vil ?"), ("it goes like, take me home country roads","L take me home country roads ?"), ("spil den der går midt om natten når verden sover","L midt om natten når verden sover"),
        ("the song from titanic","D song from titanic ?"), ("play the song from titanic","D song from titanic"), ("that kate bush song from stranger things","D kate bush stranger things ?"), ("play the theme from friends","D friends theme song"),
        ("play the theme song of the office","D office theme song"), ("that song about a yellow submarine","D yellow submarine song ?"), ("what's the song in the new dune movie","D song from new dune ?"),
        ("play a song that goes well with rain",nil),("play the song from last night",nil),("play that song from the eighties",nil),("the song from yesterday",nil),("play the song I liked last week",nil),("play something that goes hard",nil),("put this song on repeat",nil),
        ("play the last song from the album",nil),("play a song from denmark",nil),("what song is this",nil),("play the song before this",nil),("play wonderwall",nil),("this song goes hard",nil),("the one that goes boom",nil),("go back to the song from before",nil),
        ("that song from the 90s",nil), ("play the song by adele",nil), ("I love how this song goes on and on",nil), ("where does this song go",nil), ("play that song in danish",nil)]
        for (text, wanted) in clues {
            let clue = SongClue(text).map { "\($0.kind == .lyrics ? "L" : "D") \($0.words)\($0.isQuestion ? " ?" : "")" }
            XCTAssertEqual(clue, wanted, text)
        }
    }

    func testNamesAreNotDescriptions() {
        let names: [(String, String?)] = [("play wonderwall","wonderwall"),("spil smuk som et stjerneskud","smuk som et stjerneskud"),("play the song dreams","dreams"),("play beyonce","beyonce"),("play abba gold","abba gold"),("put on thriller please","thriller"),("play 7 years","7 years"),("play all of me","all of me"),
        ("play another one bites the dust","another one bites the dust"),("play what a wonderful world","what a wonderful world"),("play no scrubs","no scrubs"),("play like a prayer","like a prayer"),("play your song","your song"),("play my way","my way"),("play the scientist","the scientist"),("play rasputin for me","rasputin"),("play stop","stop"),("play hello","hello"),
        ("play let it be","let it be"),("play with or without you","with or without you"),("play more than a feeling","more than a feeling"),("play somebody that i used to know","somebody that i used to know"),("play what's love got to do with it","what's love got to do with it"),
        ("play i want it that way","i want it that way"),("play everything i wanted","everything i wanted"),("play some nights","some nights"),("play music sounds better with you","music sounds better with you"),("play that's life","that's life"),("play the next episode","the next episode"),("play all the small things","all the small things"),("play whatever it takes","whatever it takes"),("play creep","creep"),("play the wall","the wall"),("play hurt","hurt"),("play blue","blue"),
        ("play what i listened to yesterday evening",nil),("play everything i liked this week",nil),("play that one",nil),("play another one",nil),("play something else",nil),("play the same one again",nil),("play the last song",nil),("play something just like this",nil),("play music to cook to",nil),
        ("play jazz",nil),("play some jazz",nil),("play something calm",nil),("play music",nil),("play love songs",nil),("play my playlist",nil),("play my liked songs",nil),("play more like this",nil),("play it again",nil),("play this",nil),("play upbeat disco house",nil),("play 90s hip hop",nil),("play",nil),("play my mix",nil),("play christmas music",nil),("play anything",nil),("play danish songs",nil),("play music for a run",nil),("spil noget musik",nil),("play mellow acoustic soul",nil),("play the queue",nil),("play the next one",nil),("play a song",nil),("play songs i like",nil),("play piano",nil),("play rock",nil),("play summer vibes",nil),("play focus",nil)]
        for (text, name) in names { XCTAssertEqual(NamedMusic.name(in: text), name, text) }
    }

    /// These describe music and might be titles. Mai's table of known songs settles it.
    func testDoubleMeanings() {
        let double: [(String, String?)] = [("play rock and roll",nil),("play soul man","soul man"),("play happier","happier"),("play slower",nil),("play fast car",nil),("play happy","happy"),("play dancing in the dark","dancing in the dark"),("play old town road",nil),
         ("play jazz",nil),("play slow jazz","slow jazz"),("play sleep",nil),("play something slow",nil),("play sad songs",nil),("play it slower",nil),("play happy music",nil),("play wonderwall",nil),("slower",nil),("something calm",nil)]
        for (text, title) in double { XCTAssertEqual(NamedMusic.doubleMeaning(in: text), title, text) }
    }

    func testArtists() {
        let performers: [(String, String?)] = [("play some daft punk","daft punk"),("play something by olsen brothers","olsen brothers"),("spil noget med kim larsen","kim larsen"),("play some good nina simone please","nina simone"),("play songs by abba","abba"),("spil noget musik af mø","mø"),
         ("play some jazz",nil),("play some good music",nil),("play some songs",nil),("play something by them",nil),("play music from the eighties",nil),("play music from denmark",nil),("play something by abba but calmer",nil),("play some nice songs i like",nil),("play something else",nil),("spil noget andet",nil),("play dreams by fleetwood mac",nil)]
        for (text, artist) in performers { XCTAssertEqual(NamedMusic.performer(in: text), artist, text) }
    }

    func testTheLatest() {
        let latest: [(String, String?)] = [("play the new taylor swift","taylor swift any ?"),("play the new album by adele","adele album"),("play adele's latest album","adele album"),("play the latest song by the weeknd","the weeknd song"),("spil det nye nummer med the minds of 99","the minds of 99 song"),("play some new music by mø","mø any"),("spil den nyeste plade af kim larsen","kim larsen album"),("play the newest beyonce single","beyonce song ?"),
         ("play new music",nil),("play the new one",nil),("play something new",nil),("play the new songs",nil),("play new wave",nil),("play the news",nil),("play brand new",nil),("play the new year mix",nil),("play new york new york",nil)]
        for (text, wanted) in latest {
            XCTAssertEqual(NamedMusic.latest(in: text).map { "\($0.artist) \($0.kind)\($0.isCertain ? "" : " ?")" }, wanted, text)
        }
        let songs = [("Say My Name", "Destiny's Child"), ("Halo", "Beyoncé"), ("Crazy In Love", "Beyoncé, JAŸ-Z")].map { Track.fixture(id: $0.0, title: $0.0, artist: $0.1) }
        XCTAssertEqual(NamedMusic.leadArtist(of: songs), "Beyoncé")
    }

    /// The whole line beats its ending.
    func testTheTitleInALineIsTheSong() throws {
        let songs = ["Landslide", "I Want to Break Free (Single Remix)", "Free from your Lies"].map { Track.fixture(id: $0, title: $0) }
        let clue = try XCTUnwrap(SongClue("find the song that says I want to break free from your lies"))
        XCTAssertEqual(clue.namesake(in: songs)?.id, songs[1].id)
        XCTAssertNil(clue.namesake(in: [songs[0]]))
    }

    func testAlbums() {
        let albums: [(String, String?)] = [("play the album rumours","rumours /"),("play the album rumours by fleetwood mac","rumours / fleetwood mac"),("spil albummet midt om natten af kim larsen","midt om natten / kim larsen"),("play the rumours album","rumours /"),("put on the whole album thriller by michael jackson","thriller / michael jackson"),
        ("play this album","nil /"),("play the whole album","nil /"),("play the rest of this album","nil /"),("play the album this is from","nil /"),("play the ok computer album by radiohead","ok computer / radiohead"),
        ("play the new album by taylor swift",nil),("play the latest album",nil),("play dreams",nil),("what album is this from",nil),("play an album",nil)]
        for (text, wanted) in albums {
            let album = NamedMusic.album(in: text).map { "\($0.name ?? "nil") /\($0.artist.map { " " + $0 } ?? "")" }
            XCTAssertEqual(album, wanted, text)
        }
        XCTAssertTrue(NamedMusic.isAlbum("Rumours (Super Deluxe)", by: "Fleetwood Mac", named: "rumours", artist: "fleetwood mac"))
        XCTAssertFalse(NamedMusic.isAlbum("Steel Rumours", by: "Various Artists", named: "rumours", artist: nil))
        XCTAssertFalse(NamedMusic.isAlbum("Rumours", by: "Somebody", named: "rumours", artist: "Fleetwood Mac"))
    }

    func testSongsFromThePast() {
        let past: [(String, String?)] = [("play my liked songs","liked"),("play the songs I've loved","liked"),("play all my favourites","liked"),("play songs i like","liked"),("shuffle my likes","liked"),("spil mine favoritter","liked"),("spil de sange jeg elsker","liked"),("play the songs i liked","liked"),("play everything i liked","liked"),
        ("play what I listened to yesterday evening","when"),("play the songs from last night","when"),("spil det jeg hørte i går","when"),("play what i heard this morning","when"),("play what I listened to today","when"),("play everything we played on saturday night","when"),("play the songs from the other day","when"),("play the songs i liked last week","when liked"),("play the music from saturday","when"),("spil musikken fra i går aftes","when"),
        ("play my mix",nil),("play what you like",nil),("play the songs from the eighties",nil),("play the songs from titanic",nil),("play the music from last year",nil),("play something i like",nil),("play what i want",nil),("play what i asked for",nil),("play love songs",nil),("i like this song",nil),("play like a prayer",nil)]
        for (text, wanted) in past {
            let songs = PastSongs(text).map { $0.when == nil ? "liked" : $0.likedOnly ? "when liked" : "when" }
            XCTAssertEqual(songs, wanted, text)
        }
        let recall: [(String, Bool?)] = [("play that daft punk song from a few days ago", true),("play that jazz song i heard yesterday", true),("what was that daft punk song from a few days ago", false),("what did i play the other day", false),("hvad var det for en sang jeg hørte forleden", false),("play a song from the other day", true),("play wonderwall", nil)]
        for (text, isCommand) in recall {
            var found: Bool?
            if case .find(let query)? = RecallIntent.parse(text), query.range != nil { found = query.isCommand }
            XCTAssertEqual(found, isCommand, text)
        }
    }

    func testMisheardWordsStillFindTheLine() {
        let hello = TrackLyrics(syncedLines: [], plainLines: ["Hello, it’s me", "I was wondering if after all these years you’d like to meet",
                                                              "Hello from the other side", "I must’ve called a thousand times"], isInstrumental: false)
        for line in ["hello from the other side", "hellooooo from the other siiide", "hello from the outside I must have called a thousand times"] {
            XCTAssertGreaterThanOrEqual(SongClue.share(of: line, in: hello), 0.6, line)
        }
        for line in ["is this the real life", "the and of to", ""] { XCTAssertLessThan(SongClue.share(of: line, in: hello), 0.6, line) }
    }

    func testTheCatalogueDecidesWhatANameIs() {
        func song(_ title: String, _ artist: String, album: String? = nil) -> Track {
            Track(id: title + artist, uri: "", title: title, artist: artist, album: album, durationSeconds: 200, provider: .youtubeMusic, artworkURL: nil, releaseYear: nil)
        }
        let wonderwall = [song("Wonderwall (Live)", "Oasis"), song("Wonderwall (Remastered)", "Oasis"), song("Wonderwall", "Somebody")]
        XCTAssertEqual(NamedMusic.find("wonderwall", in: wonderwall), .song(wonderwall[1]))
        let beyonce = [song("Halo", "Beyoncé"), song("Crazy In Love", "Beyoncé, JAŸ-Z")]
        XCTAssertEqual(NamedMusic.find("beyonce", in: beyonce), .artist(beyonce))
        var gold = [song("Dancing Queen", "ABBA"), song("Waterloo", "ABBA"), song("Fernando", "ABBA"), song("Abba Gold", "Brass Band")]
        XCTAssertEqual(NamedMusic.find("abba gold", in: gold), .album, "ABBA’s, not the brass band’s")
        XCTAssertEqual(NamedMusic.find("abba waterloo", in: gold), .song(gold[1]))
        gold = [song("Dreams", "Fleetwood Mac", album: "Rumours")]
        XCTAssertEqual(NamedMusic.find("rumours", in: gold), .album)
        XCTAssertNil(NamedMusic.find("rumours", in: [song("Dreams", "Fleetwood Mac"), song("The Chain", "Fleetwood Mac")]))
        XCTAssertNil(NamedMusic.find("wonderwall", in: [song("Wonderwall (Karaoke Version)", "Sing Along")]))
    }

    func testKindsOfMusicAreNotLookedUpAsTitles() {
        for text in ["play some rock", "play rock", "play hip hop", "play heavy metal", "play drum and bass", "spil noget rock", "play some 90s rock", "play classic rock"] {
            XCTAssertNil(NamedMusic.doubleMeaning(in: text), text)
        }
        for (text, title) in [("play rock with you", "rock with you"), ("play punk rock song", "punk rock song")] {
            XCTAssertEqual(NamedMusic.doubleMeaning(in: text), title)
        }
        XCTAssertTrue(NamedMusic.isPersonal("Rock with You"))
        for text in ["relaxing piano music", "sad and slow", "fast car", "show me"] { XCTAssertFalse(NamedMusic.isPersonal(text), text) }
    }
}
