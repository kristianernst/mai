import Foundation
import Synchronization

/// What Mai says around the music. These are written by hand. A small model
/// asked to improvise turns poetic or oddly familiar, and it can't know which
/// song the search will find.
enum DJLine {
    /// Answers in the listener's own terms: the style they named, then the
    /// mood, then a plain yes. Leave out the request when Mai chose by itself,
    /// and the mood when it's only a guess.
    static func opener(answering request: String? = nil, mood: MoodVibe?, reason: SetPlanReason) -> String {
        let lines: [String]
        switch reason {
        case .earlySkip:
            lines = ["Not that one, then. Try this.", "Fair enough. How about this?", "Okay, changing direction.", "Let’s try something else."]
        case .discoverFresh:
            lines = ["Okay, something you might not know.", "Let’s try something new.", "Here’s one I think you’ll like.", "Bit of a wildcard, this."]
        case .refill:
            lines = ["Let’s keep this going.", "A few more for you.", "More where that came from.", "Okay, on we go."]
        case .autonomous:
            if let genre = request.flatMap(genre(in:)) {
                lines = ["\(genre.prefix(1).uppercased() + genre.dropFirst()) it is.", "Some \(genre), then.", "Okay, a bit of \(genre)."]
            } else if let mood = request == nil ? mood : request.flatMap(Self.mood(in:)) {
                lines = switch mood {
                case .serene: ["Okay, slowing it right down.", "Nice and easy, then.", "Let’s keep it gentle.", "Taking it down a notch."]
                case .twilight: ["Something for the late hours.", "Keeping it low and warm.", "One for the night, then.", "Okay, lights down."]
                case .golden: ["Something warm, then.", "This should brighten things up.", "Easy, sunny stuff coming up.", "Good one for right now."]
                case .focus: ["Okay, heads down.", "Something steady to work to.", "I’ll keep out of your way.", "Nice and steady, then."]
                case .upbeat: ["Alright, let’s wake things up.", "Turning it up a bit.", "Okay, this one moves.", "Let’s get going."]
                }
            } else if request != nil {
                lines = ["Sure, coming right up.", "Good call.", "Okay, let’s do that.", "I’ve got something for that."]
            } else {
                lines = ["Here’s one for you.", "Let’s start here.", "I think you’ll like this.", "Okay, here we go."]
            }
        }
        return turn.withLock { turn in
            turn.opener += 1
            return lines[turn.opener % lines.count]
        }
    }

    static let missed = "Not sure about that one. How about this?"

    /// Say back the change, so the listener knows the jazz is still jazz.
    static func steering(to direction: Direction, change: String?) -> String {
        let music = direction.text
        guard music.contains(where: \.isLetter) else { return opener(answering: "", mood: nil, reason: .autonomous) }
        let short = music.split(separator: " ").count <= 4 && direction.artist == nil
        let whole = music.prefix(1).uppercased() + music.dropFirst()
        var lines = change.map { ["Okay, \($0).", "Sure, \($0)."] } ?? []
        if short { lines += ["\(whole) it is."] }
        if short, change == nil { lines += ["Okay, \(music).", "Some \(music), then."] }
        return lines.isEmpty ? opener(answering: "", mood: nil, reason: .autonomous) : nextWay(lines)
    }

    /// “Okay, villain era.” What people call their lists fits in few sentences.
    static func topic(_ name: String) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines).replacing("christmas", with: "Christmas")
        guard name.contains(where: \.isLetter) else { return opener(answering: "", mood: nil, reason: .autonomous) }
        let whole = name.prefix(1).uppercased() + name.dropFirst()
        return nextWay(["Okay, \(name).", "\(whole), coming up.", "\(whole). Got it."])
    }

    static func welcome() -> String { nextWay(["Glad you like it.", "Happy to hear it.", "Enjoy.", "Good, isn’t it?"]) }

    /// The next of several ways to say the same.
    static func pick(from lines: [String]) -> String { lines.count > 1 ? nextWay(lines) : lines.first ?? "" }

    /// Name the song in the same breath. After words in another language only the name fits.
    static func introduce(_ song: Track, after line: String, inEnglish: Bool = true) -> String {
        let artist = song.leadArtist
        let title = song.plainTitle
        guard inEnglish else { return "\(line) \(title), \(artist)." }
        guard canSay(artist), !line.localizedCaseInsensitiveContains(artist) else { return line }
        return line + " " + nextWay(canSay(title)
            ? ["Here’s \(title) by \(artist).", "This is \(artist), with \(title).", "This one’s \(title), by \(artist)."]
            : ["Here’s \(artist).", "This is \(artist)."])
    }

    static func queued(_ song: Track) -> String {
        let title = song.plainTitle
        return canSay(title)
            ? nextWay(["\(title) is up next.", "Okay, \(title) comes next.", "Got it. \(title) is next."])
            : "Okay, that one’s next."
    }

    /// “Feel Good Inc.” brings its own full stop, and so does “The Way The News Goes...”.
    static func tidy(_ line: String) -> String { line.replacing(/([^.]\.|\.{3}|[?!…])\.(?=\s|$)/) { String($0.output.1) } }

    static func name(_ song: Track) -> String { "This is \(song.plainTitle), by \(song.artist)." }

    static func ending(_ end: TimedRequest.End) -> String {
        switch end {
        case .after(let seconds): "I’ll stop in \(length(seconds))."
        case .clock: "I’ll stop at \(clock(end))."
        case .asleep: "I’ll stop in 45 minutes. Sleep well."
        }
    }

    /// How long a new set is going to be.
    static func size(_ amount: Amount) -> String {
        switch amount {
        case .songs(let count): count == 1 ? "One song of it." : "\(count) songs of it."
        case .seconds(let seconds): "\(length(seconds)) of it."
        case .until(let end): "Enough until \(clock(end))."
        case .times: "And plenty of it."
        }
    }

    /// “Okay, 20 more.” A part of a sentence.
    static func added(_ songs: [Track], what: String, amount: Amount?, whole: Amount?, count: Int, place: QueueTool.Place, isSwap: Bool = false) -> String {
        if let whole { return self.whole(whole) }
        if place == .instead { return count == 1 ? "one new song after this" : "\(count) new songs after this" }
        let artists = Set(songs.map(\.leadArtist)), isNext = place == .next
        if count == 1, let song = songs.first { return canSay(song.plainTitle) ? "\(song.plainTitle) \(isNext ? "comes next" : place == .end ? "comes last" : "is in")" : "that one’s in" }
        let much = if case .seconds(let seconds)? = amount { length(seconds) } else { "\(count)" }
        if what == "same" { return "\(much) more" }
        let isTime = if case .seconds? = amount { true } else { false }
        let name = artists.count == 1 && canSay(artists.first!) ? "by \(artists.first!)" : isTime ? "of \(what)" : what + (what.hasSuffix("s") ? "" : " songs")
        let spot = switch place { case .next: "next"; case .spread: "in between"; case .before: isSwap ? "in their place" : "right there"; default: "after that" }
        return "\(much) \(name) \(spot)"
    }

    static func whole(_ amount: Amount?) -> String {
        switch amount {
        case .songs(let count)?: "\(count) songs in all"
        case .seconds(let seconds)?: "\(length(seconds)) in all"
        case .until(let end)?: "enough until \(clock(end))"
        case .times(let times)?: times == 2 ? "twice as much" : "\(times) times as much"
        case nil: "done"
        }
    }

    static func removed(_ songs: [Track]) -> String {
        let names = songs.map(\.plainTitle)
        guard songs.count <= 2, names.allSatisfy(canSay) else { return "\(songs.count) songs are out" }
        return names.joined(separator: " and ") + (songs.count == 1 ? " is out" : " are out")
    }

    private static func clock(_ end: TimedRequest.End) -> String {
        guard case .clock(let hour, let minute, _) = end else { return "you’re asleep" }
        return "\(hour):\(minute < 10 ? "0" : "")\(minute)"
    }

    static func ending(songs: Int) -> String { songs == 1 ? "Just the one, then." : "I’ll stop after \(songs) songs." }

    /// “How long until the music stops?”
    static func end(at date: Date?, afterSong: Bool, songs: Int?, now: Date = Date()) -> String {
        if let date {
            let minutes = Int((date.timeIntervalSince(now) / 60).rounded())
            let clock = date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "en_GB")))
            return "I’ll stop at \(clock), " + (minutes < 1 ? "any moment now." : "in \(length(Double(minutes) * 60)).")
        }
        if afterSong { return "This is the last one." }
        if let songs { return songs == 1 ? "After one more song." : "After \(songs) more songs." }
        return "No end in sight. Say “stop in half an hour” if you want one."
    }

    /// In English like the rest, wherever the phone is from.
    static func length(_ seconds: Double) -> String {
        Duration.seconds(seconds.rounded()).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(Locale(identifier: "en_GB")))
    }

    static func blocked(_ name: String) -> String { "Okay, no more \(name)." }
    static let isBlocked = "This is in your blocked list. You can allow it again in Profile, under What Juju remembers."

    // MARK: - Listening for a style or a mood

    /// The style someone asked for by name, as in “some warm jazz for dinner”.
    /// “House of Balloons” is an album, so the words around it have to fit.
    static func genre(in request: String) -> String? {
        let text = " " + Direction.plain(request).joined(separator: " ") + " "
        for (heard, name) in Direction.styles {
            guard let found = text.range(of: " \(heard) ") else { continue }
            let before = text[..<found.lowerBound].split(separator: " ")
            let after = text[found.upperBound...].split(separator: " ").first
            if before.allSatisfy({ leadIns.contains(String($0)) }), after.map({ leadOuts.contains(String($0)) }) ?? true { return name }
        }
        return nil
    }

    /// The mood someone asked for in so many words.
    static func mood(in request: String) -> MoodVibe? {
        let words = Set(request.lowercased().split { !$0.isLetter }.map(String.init))
        let moods: [(MoodVibe, Set<String>)] = [
            (.upbeat, ["energy", "energetic", "upbeat", "dance", "dancing", "party", "faster", "louder", "hype", "workout",
                       "gym", "running", "run", "lively", "bouncy", "fun"]),
            (.focus, ["focus", "study", "studying", "work", "working", "concentrate", "coding", "reading"]),
            (.serene, ["mellow", "calm", "calmer", "chill", "slow", "slower", "relax", "relaxing", "sleep", "sleepy",
                       "quiet", "gentle", "soft", "softer", "peaceful", "rain", "rainy"]),
            (.golden, ["sunny", "sunshine", "summer", "warm", "happy", "morning", "cooking", "dinner"]),
            (.twilight, ["night", "late", "dark", "darker", "moody", "sad", "melancholy", "heartbreak"])
        ]
        return moods.first { !$0.1.isDisjoint(with: words) }?.0
    }

    private static let leadIns: Set<String> = [
        "hey", "hi", "ok", "okay", "mai", "please", "can", "could", "you", "we", "i", "im", "id", "lets", "just", "now", "maybe",
        "play", "put", "on", "queue", "up", "spin", "switch", "change", "listen", "to", "give", "get", "find", "start", "have", "hear",
        "do", "make", "it", "me", "us", "want", "wanna", "would", "like", "love", "need", "feel", "feeling", "fancy", "in", "the",
        "mood", "for", "how", "what", "about", "and", "some", "a", "an", "bit", "little", "of", "more", "any", "something", "anything",
        "nice", "good", "great", "best", "cool", "fun", "old", "new", "fresh", "classic", "modern", "warm", "smooth", "soft", "mellow",
        "chill", "calm", "relaxing", "slow", "upbeat", "fast", "happy", "sad", "dark", "moody", "deep", "late", "night", "sunday",
        "morning", "evening", "heavy", "light", "easy", "funky", "groovy", "soulful", "dreamy", "cozy", "instrumental", "acoustic",
        "french", "italian", "japanese", "brazilian", "latin", "nordic", "danish", "african", "american", "british"
    ]
    private static let leadOuts: Set<String> = [
        "music", "song", "songs", "track", "tracks", "tune", "tunes", "stuff", "vibe", "vibes", "beats", "groove", "grooves", "mix",
        "playlist", "set", "please", "for", "now", "tonight", "today", "while", "when", "instead", "again", "next", "thanks", "and",
        "or", "like"
    ]

    // MARK: - Saying it

    /// Going through the lines in turn keeps the same words far apart.
    private static let turn = Mutex((opener: Int.random(in: 0..<12), song: Int.random(in: 0..<6)))

    private static func nextWay(_ ways: [String]) -> String {
        turn.withLock { turn in
            turn.song += 1
            return ways[turn.song % ways.count]
        }
    }

    private static func canSay(_ name: String) -> Bool {
        (2...36).contains(name.count) && name.contains(where: \.isLetter) && isSpeakable(name)
    }

    /// The voice speaks English. Skip names it would only stumble over.
    static func isSpeakable(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { !$0.properties.isAlphabetic || $0.value < 0x250 }
    }
}
