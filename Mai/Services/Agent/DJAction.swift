/// The tools available in a connected request.
enum DJAction: String, CaseIterable, Sendable {
    case play, playArtist, playAlbum, latest, playSimilar, adjust, mix, surprise
    case identify = "findByLyric", playLyrics, savePlaylist, dreamMix, playLiked, playHistory, history
    case add, addNext, spread, remove, swap, undo
    case skip, previous, restart, pause, resume, louder, quieter, player
    case about = "songFacts", likeSong, unlikeSong, dislike, remember, forget, unlearn, allow, block, exclude, limits
    case privateOn, privateOff, app, chat, question, game, schedule, timed, playYears, playSequence

    var hint: String {
        switch self {
        case .play: "Start music. Copy the full musical description including every constraint, occasion, duration or count, or title by artist."
        case .playArtist: "Artist name for their top songs."
        case .playAlbum: "Album title by artist. Empty for the current album."
        case .latest: "Newest music. Artist name or album by artist."
        case .playSimilar: "Songs like a named song. Empty for more like this."
        case .adjust: "Change the current style. Give only the change."
        case .savePlaylist: "Save this queue as a playlist with the supplied name."
        case .dreamMix: "Play the dream mix."
        case .mix: "Play the listener’s personal mix."
        case .surprise: "Discover new music."
        case .identify: "Find a song without playing it. Give the lyric or clue."
        case .playLyrics: "Play a song from a line of lyrics. Give the line."
        case .playLiked: "Play liked songs locally. Optional starting title."
        case .playHistory: "Replay a listening session. Give the period."
        case .history: "Look up a past listen locally, or select a result."
        case .add: "Extend the queue at the end. Music and amount, or same for more."
        case .addNext: "Queue immediately after this song. Music and amount."
        case .spread: "Mix into the queue. Music and amount."
        case .remove: "Remove from queue. Copy the target name or positions including keep/except."
        case .swap: "Replace queued songs. Give target | replacement."
        case .undo: "Undo the last change."
        case .skip: "Next track."
        case .previous: "Go back one song."
        case .restart: "From the beginning of this track."
        case .pause: "Pause or stop now."
        case .resume: "Continue playing."
        case .louder: "Volume up."
        case .quieter: "Volume down."
        case .player: "shuffle, repeatSong true/false, queueLength, names count, lastFirst, swapNext, clearQueue, playNumber index, removeNumber index, chorus, skip signedSeconds, jump seconds, advance count, back count, volumeAt fraction, stop seconds, stopAfter count, stopAfterSong, stopAfterQueue, keepGoing, timeLeft, songLeft, timer seconds, addTime seconds."
        case .about: "Current music facts. Choose title, writer, producer, singer, year, genre, album, length, story, label, cover, instrument name, meaning, origin, previous, next or reason."
        case .likeSong: "Heart this track."
        case .unlikeSong: "Remove the heart."
        case .dislike: "Dislike this song and move on."
        case .remember: "Save a lasting preference. Quote exactly."
        case .forget: "Forget a note about this topic. Empty for last note."
        case .unlearn: "No longer like a named artist or style."
        case .allow: "Unblock an artist or a style by name."
        case .block: "Permanently block an artist or a style they hate or never want to hear, empty for current artist, song for current track."
        case .exclude: "Avoid this artist or style tonight."
        case .limits: "Set a listening restriction such as no swearing."
        case .privateOn: "Start private listening."
        case .privateOff: "End private listening."
        case .app: "dance, lyrics true/false, queue, liked, played, profile, speakers, accounts, delete, share, character name, pads colour, disc name, voice name, talks true/false, source name, whichSource."
        case .chat: "Social response. Choose hello, thanks, joke, time, human, abilities, praise, sorry, goodnight or misheard."
        case .question: "Other questions or conversation. Leave music alone."
        case .game: "chairs, freeze or stop."
        case .schedule: "Music change later. Copy the schedule."
        case .timed: "Music with a hard stop. Copy music and ending time."
        case .playYears: "Music from specific years or ages. Copy the period."
        case .playSequence: "An ordered list, alternating artists or sets in stages. Copy the musical parts."
        }
    }
}

struct DJStep: Sendable {
    let action: DJAction
    let value: String
}
