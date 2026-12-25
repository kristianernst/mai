/// The tools available in a connected request.
enum DJAction: String, CaseIterable, Sendable {
    case play, playArtist, playAlbum, latest, playSimilar, adjust, mix, surprise
    case identify = "findByLyric", playLyrics, savePlaylist, dreamMix, playLiked, playHistory, history
    case add, addNext, spread, remove, swap, undo
    case skip, previous, restart, pause, resume, louder, quieter, player
    case about = "songFacts", likeSong, unlikeSong, dislike, limits
    case remember, rememberContext, forget, unlearn, allow, block, exclude, lookBack
    case privateOn, privateOff, app, game, trick = "danceMove", schedule, timed, playYears, playSequence

    var hint: String {
        switch self {
        case .play: "Start music: title by artist, or a description with every constraint, occasion, duration or count."
        case .playArtist: "Artist name for their top songs."
        case .playAlbum: "Album title by artist. Empty for the current album."
        case .latest: "Newest music. Artist name or album by artist."
        case .playSimilar: "Songs like a named song. Empty for more like this."
        case .adjust: "Change the current style. All of the change at once in plain English: calmer, without singing."
        case .savePlaylist: "Save this queue as a playlist with the supplied name."
        case .dreamMix: "Play the dream mix."
        case .mix: "Play the listener’s personal mix."
        case .surprise: "Discover new music."
        case .identify: "Find a song without playing it. Give the lyric or clue."
        case .playLyrics: "Play a song from a line of lyrics. Give the line."
        case .playLiked: "Play liked songs locally. Optional starting title."
        case .playHistory: "Replay a listening session. Give the period."
        case .history: "Show a past listen on the screen, or select one that’s shown."
        case .add: "Extend the queue at the end. Music and amount, or same for more."
        case .addNext: "Queue immediately after this song. Music and amount."
        case .spread: "Mix into the queue. Music and amount."
        case .remove: "Remove from queue. Numbers from the queue, a title, an artist, or places such as next, last 3, all except first 2."
        case .swap: "Replace queued songs. Give target | replacement, the target as for remove."
        case .undo: "Undo the last change."
        case .skip: "Next track."
        case .previous: "Go back one song."
        case .restart: "From the beginning of this track."
        case .pause: "Pause or stop now."
        case .resume: "Continue playing."
        case .louder: "Volume up."
        case .quieter: "Volume down."
        case .player: "shuffle, repeatSong true/false, lastFirst, swapNext, clearQueue, removeArtist for whoever plays now, playNumber index, removeNumber index, chorus, skip signedSeconds, jump seconds, advance count, back count, volumeAt fraction, stop seconds, stopAfter count, stopAfterSong, stopAfterQueue, keepGoing, timer seconds, addTime seconds, timeLeft until the music or the timer ends."
        case .about: "Current music facts. Choose title, writer, producer, singer, year, genre, album, length, story, label, cover, instrument name, meaning, origin, previous, next or reason."
        case .likeSong: "Heart this track."
        case .unlikeSong: "Remove the heart."
        case .dislike: "Dislike this song and move on."
        case .remember: "Their own lasting musical likes. Quote exactly, including the subject."
        case .rememberContext: "Other lasting notes, including dislikes and how to DJ. Quote exactly."
        case .forget: "Erase a note and its conversation. Exact old note or topic, empty for the last, * only to explicitly forget everything discussed. Use undo for ‘no, keep it’."
        case .unlearn: "Discard learned taste including hearts for a named artist or style. Only when explicitly requested."
        case .allow: "Lift a block by name."
        case .block: "Only a permanent ban on a real artist or genre by name. Use rememberContext for descriptions like songs with screaming. Empty for current artist, song for current track."
        case .exclude: "Avoid a named artist or style for now."
        case .lookBack: "Find what was said and what played here. For a day, calculate and send YYYY-MM-DD, for several days the first and the last. Other words are searched literally."
        case .limits: "A restriction for this session, such as no swearing or no Christmas music."
        case .privateOn: "Start private listening."
        case .privateOff: "End private listening."
        case .app: "dance, lyrics true/false, queue, liked, played, profile, speakers, accounts, delete, share, character name, pads colour, disc name, voice name, talks true/false, source name, whichSource."
        case .game: "chairs, freeze or stop."
        case .trick: "Juju does one for them, such as backflip, moonwalk or robot. Empty for a surprise."
        case .schedule: "Music change later. Copy the schedule."
        case .timed: "Music with a hard stop, such as jazz until 23:00. Just until 23:00 for what plays now."
        case .playYears: "Music from specific years or ages. Copy the period."
        case .playSequence: "An ordered list, alternating artists or sets in stages. Copy the musical parts."
        }
    }
}

struct DJStep: Sendable {
    let action: DJAction
    let value: String
    /// The song behind “number four”, as the queue was when the request began.
    var song: Track?

    /// What it is for the player, if it's about the player at all.
    var command: PlayerCommand? {
        switch action {
        case .skip: .next
        case .previous: .back(1)
        case .restart: .jump(to: 0)
        case .pause: .pause
        case .resume: .resume
        case .louder: .volume(up: true)
        case .quieter: .volume(up: false)
        case .player: PlayerCommand(value: value)
        default: nil
        }
    }

    /// They hear or see for themselves that it happened. Nobody wants a word about it.
    var isObvious: Bool {
        if action == .app { return if case .show = SettingCommand(value: value) { true } else { false } }
        return switch command {
        case .volume, .volumeAt: true
        default: isMove || action == .dislike
        }
    }

    /// Only about where the music is, so other music makes it pointless.
    var isMove: Bool {
        switch command {
        case .next, .back, .advance, .playNumber, .jump, .skip, .fromEnd, .share, .chorus, .pause, .resume: true
        default: false
        }
    }

    /// Other music, whatever is on.
    var startsOver: Bool {
        switch action {
        case .play, .playArtist, .playAlbum, .latest, .adjust, .mix, .surprise, .playLyrics, .dreamMix, .playLiked, .playHistory, .playYears, .playSequence: true
        default: false
        }
    }

    /// “Shuffle” before an album is about the album, and a song that comes next would go with the old queue.
    var isForNewMusic: Bool {
        switch command {
        case .shuffle, .repeatSong, .stopAfterQueue: true
        default: [.game, .addNext].contains(action)
        }
    }

    /// What they want kept, forgotten or never played.
    var isNote: Bool { [.remember, .rememberContext, .forget, .unlearn, .allow, .block].contains(action) }

    /// What comes of it is about their own music, or about songs a model may not see. So the phone says it.
    func isToldHere(hidesSongs: Bool) -> Bool {
        switch command {
        case .names, .queueLength, .songLeft: return hidesSongs
        // How long the music plays or their timer runs isn't in what a model sees.
        case .timeLeft: return true
        default: break
        }
        return switch action {
        case .about: hidesSongs || value == "reason"
        case .identify, .history, .playHistory, .playLiked, .dreamMix: true
        case .app: value == "whichSource"
        default: false
        }
    }
}
