import XCTest
@testable import Mai

final class PlayerCommandTests: XCTestCase {
    func testCommandsAreUnderstood() {
        let cases: [(PlayerCommand, [String])] = [
            (.skip(by: 60), ["fast forward a minute", "skip ahead one minute", "Mai, jump forward 60 seconds please", "spol et minut frem", "spol frem et minut"]),
            (.skip(by: 30), ["fast forward", "skip ahead", "skip 30 seconds", "skip forward a bit", "spol frem", "fast forward half a minute"]),
            (.skip(by: -20), ["rewind 20 seconds", "go back twenty seconds", "go 20 seconds back", "spol tyve sekunder tilbage"]),
            (.skip(by: -15), ["rewind", "skip back a bit", "go back a little", "spol lidt tilbage"]),
            (.jump(to: 90), ["go to 1:30", "skip to 1:30", "play it from 1:30", "spol til 1:30"]),
            (.jump(to: 120), ["go to two minutes", "skip to 2 minutes in"]),
            (.stop(in: 1800), ["stop the music in 30 minutes", "stop in half an hour", "sleep timer 30 minutes", "set a sleep timer for half an hour",
                               "turn off the music in thirty minutes", "stop musikken om en halv time", "sluk om 30 minutter"]),
            (.stop(in: 3600), ["stop in an hour", "stop after 1 hour", "stop om en time"]),
            (.stop(in: 5400), ["turn it off in an hour and a half", "sluk om halvanden time"]),
            (.stop(in: 2700), ["sleep in forty five minutes", "stop in 45 min"]),
            (.stop(in: 900), ["stop om et kvarter", "stop in a quarter of an hour"]),
            (.stopAfterSong, ["stop after this song", "stop when this song ends", "stop the music after this one", "make this the last one",
                              "stop efter denne sang", "stop når den er slut"]),
            (.keepGoing, ["cancel the timer", "turn off the sleep timer", "don't stop", "slå timeren fra"]),
            (.repeatSong(true), ["put this on repeat", "repeat this song", "loop it", "play this song on repeat", "turn on repeat", "sæt den på repeat", "gentag sangen"]),
            (.repeatSong(false), ["stop repeating", "turn off repeat", "repeat off", "stop looping this song"]),
            (.shuffle, ["shuffle", "shuffle the queue", "shuffle up next", "bland køen"]),
            (.volume(up: true), ["louder", "turn it up", "turn the music up a bit", "a bit louder please", "skru op", "skru lidt op for musikken", "too quiet"]),
            (.volume(up: false), ["quieter", "turn it down", "turn down the volume", "this is too loud", "skru ned", "turn the music down a little"]),
        ]
        for (command, phrases) in cases {
            for phrase in phrases { XCTAssertEqual(PlayerCommand(phrase), command, phrase) }
        }
    }

    /// A player that mistakes music for a command is worse than one that asks.
    func testMusicIsNotACommand() {
        for text in ["play stop by spice girls", "stop", "pause", "skip", "next", "go back", "something quieter", "play something louder", "last song",
                     "I need to focus for an hour", "play one more time by daft punk", "play again", "play 7 years", "play music for a run",
                     "play some jazz for an hour long dinner", "play repeat by grimm grimm", "play turn it up by pink", "play five minutes to midnight",
                     "play sleep by max richter", "music for sleeping", "stop playing coldplay", "never stop", "play me something for the next track",
                     "another one", "the last one", "play the last song again", "what time is it", "spil noget musik", "spil tre små kinesere",
                     "why is this on repeat again", "play shuffle by bombay bicycle club", "play loud places", "go to sleep music"] {
            XCTAssertNil(PlayerCommand(text), text)
        }
    }

    func testTimeInWords() {
        for (text, seconds) in ["a minute": 60.0, "90 seconds": 90, "two hours": 7200, "half an hour": 1800, "et par minutter": 120, "a couple of minutes": 120,
                                "a few minutes": 180, "tre timer": 10800, "an hour and ten minutes": 4200, "two and a half hours": 9000, "femogtyve minutter": 1500, "minutes": nil, "one time": nil, "zero minutes": nil, "banana minutes": nil] as [String: Double?] {
            XCTAssertEqual(PlayerCommand.seconds(text), seconds, text)
        }
    }

    func testQuestionsAboutTheSong() {
        let cases: [(SongQuestion, [String])] = [
            (.album, ["what album is this from", "which album is it on", "what's the album called", "hvilket album er den fra"]),
            (.year, ["when did this come out", "when was this song released", "what year is this from", "how old is this song", "hvornår er den her sang fra", "hvor gammel er sangen"]),
            (.genre, ["what genre is this", "what kind of music is this", "hvilken genre er det"]),
            (.length, ["how long is this song", "hvor lang er sangen"]),
            (.story, ["tell me about this song", "tell me more", "fortæl mere", "tell me more about the artist", "what do you know about this song", "what's the story behind this song", "fortæl mig om sangen"]),
        ]
        for (question, phrases) in cases {
            for phrase in phrases { XCTAssertEqual(SongQuestion(phrase), question, phrase) }
        }
        for text in ["what's playing", "when is my next meeting", "play the album rumours", "tell me a joke", "what year is it", "how long until the next song"] {
            XCTAssertNil(SongQuestion(text), text)
        }
    }

    func testAnswersNeverGuess() {
        let song = Track(id: "n", uri: "n", title: "Nightcall (2013 Remaster)", artist: "Kavinsky, Lovefoxxx", album: "OutRun", durationSeconds: 258,
                         provider: .youtubeMusic, artworkURL: nil, releaseYear: nil)
        let facts = SongFacts(genres: [.init(name: "synthwave", weight: 0.9, source: .catalogue), .init(name: "house", weight: 0.4, source: .artist)], year: 2010)
        XCTAssertEqual(SongQuestion.album.answer(about: song, facts: nil), "It’s from OutRun.")
        XCTAssertEqual(SongQuestion.year.answer(about: song, facts: facts), "It’s from 2010.")
        XCTAssertEqual(SongQuestion.genre.answer(about: song, facts: facts), "I’d call it synthwave.")
        XCTAssertEqual(SongQuestion.length.answer(about: song, facts: nil), "It’s 4 minutes, 18 seconds long.")
        XCTAssertEqual(SongQuestion.story.answer(about: song, facts: facts), "That’s Nightcall, by Kavinsky, from 2010. It’s on OutRun. I’d call it synthwave.")
        let bare = Track(id: "b", uri: "b", title: "Unknown", artist: "Nobody", album: nil, durationSeconds: nil, provider: .youtubeMusic, artworkURL: nil, releaseYear: nil)
        XCTAssertEqual(SongQuestion.album.answer(about: bare, facts: nil), "I don’t know which album it’s from.")
        XCTAssertEqual(SongQuestion.year.answer(about: bare, facts: nil), "I don’t know when it came out.")
        XCTAssertEqual(SongQuestion.story.answer(about: bare, facts: nil), "That’s Unknown, by Nobody.")
    }
}
