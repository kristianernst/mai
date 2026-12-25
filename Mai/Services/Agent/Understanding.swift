import Foundation
import FoundationModels

/// Works out what a loose, spoken request means with Apple's on-device model,
/// given everything said and played before it. Clear follow-ups never get here.
/// `FollowUp` answers those at once.
struct Understanding: Sendable {
    enum Kind: Equatable, Sendable { case play, queue, answer, pause, resume, other(FollowUp) }
    let kind: Kind
    /// A complete request, or the words of an answer.
    let request: String
    /// True for a particular artist, song or album.
    let isNamed: Bool
    /// Artists who fit, for requests no shelf in the crate covers.
    let artists: [String]
    /// The request in terms of sound, when that is what it is about.
    let direction: Direction?

    /// Read the rules and examples while the listener is still talking.
    static func prepare() -> LanguageModelSession {
        let session = LanguageModelSession(transcript: opening)
        session.prewarm()
        return session
    }

    static func of(_ utterance: String, after history: ConversationHistory, in scene: FollowUp.Scene,
                   using prepared: LanguageModelSession? = nil) async throws -> Understanding {
        let session = prepared ?? LanguageModelSession(transcript: opening)
        // A small model can get stuck on a phrase and repeat it for minutes. Everyone after it would have to wait.
        let answer = session.streamResponse(to: prompt(utterance, after: history, in: scene), generating: Notes.self,
                                            options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 180))
        for try await notes in answer {
            // Act on the request as soon as it is whole. The artists only matter
            // when nobody in the crate fits.
            guard let action = notes.content.action, let request = notes.content.request, let isNamed = notes.content.isNamed else { continue }
            let understood = Understanding(action, request, isNamed: isNamed, artists: notes.content.artists ?? [], from: utterance, in: scene)
            if understood.isComplete || (notes.content.artists?.count ?? 0) == artistCount { return understood }
        }
        let notes = try await answer.collect().content
        return Understanding(notes.action, notes.request, isNamed: notes.isNamed, artists: notes.artists, from: utterance, in: scene)
    }

    private init(_ action: Action, _ request: String, isNamed: Bool, artists: [String], from utterance: String, in scene: FollowUp.Scene) {
        // “Aw, we had this at our wedding” can come back as a request for the very
        // song that is on. Never restart it because someone likes it.
        let said = Direction.plain(utterance).joined(separator: " ")
        let isPraise = action == .play && !Phrase.asksForMusic(said) && scene.playing.map { song in
            Set(Direction.plain(request)).subtracting(["something", "song", "songs", "music", "by", "play"])
                .isSubset(of: Direction.plain(song.title + " " + song.artist))
        } ?? false
        let action = isPraise || (action == .repeatSong && !Phrase.asksToRepeat(said)) ? .enjoy : action
        self.request = request.trimmingCharacters(in: .whitespacesAndNewlines)
        self.isNamed = isNamed
        self.artists = artists.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        // “Livelier” on its own still means livelier lo-fi.
        if isNamed {
            direction = nil
        } else if let shelf = MoodShelf.request(utterance) {
            direction = shelf.direction
        } else if let steer = Direction.understand(self.request) {
            var direction = steer.style == nil ? (scene.direction ?? Direction()).following(steer) : Direction(steer)
            direction.suggestions = self.artists
            self.direction = direction
        } else {
            var direction = Direction(style: self.request)
            direction.suggestions = self.artists
            self.direction = direction
        }
        kind = switch action {
        case .play: .play
        case .queue: .queue
        case .answer: .answer
        case .pause: .pause
        case .resume: .resume
        case .repeatSong: scene.playing.map { .other(.replay($0)) } ?? .play
        case .undo: .other(.undo)
        case .nameEarlierSong: scene.before.map { .other(.name($0)) } ?? .answer
        case .sayWhatIsNext: .other(.nameNext)
        case .skip: .other(.skip)
        case .enjoy: .other(.thanks)
        }
    }

    /// Whether there is enough to act on without waiting for names of artists.
    private var isComplete: Bool {
        guard kind == .play || kind == .queue else { return true }
        return isNamed || direction?.hasNamedStyle == true || direction.flatMap { Crate.artists(for: $0) } != nil
    }

    /// Real artists for a kind of music the crate doesn't cover.
    static func artists(for music: String) async -> [String] {
        let session = LanguageModelSession(instructions: "You know recorded music well. Name only real artists with released songs.")
        let names = try? await session.respond(to: "Which artists are known for \(music)?", generating: Names.self,
                                               options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 90)).content.artists
        return names ?? []
    }

    @Generable
    fileprivate struct Names {
        @Guide(description: "Artists, best known first.", .count(5)) var artists: [String]
    }

    // MARK: - Prompt

    fileprivate static let artistCount = 4

    @Generable
    fileprivate enum Action: String {
        case play, queue, repeatSong, undo, nameEarlierSong, sayWhatIsNext, skip, enjoy, answer, pause, resume
    }

    @Generable
    fileprivate struct Notes {
        @Guide(description: "What the listener means, in one short sentence that names the music, artist or song they are talking about.")
        var meaning: String
        @Guide(description: "What to do about it.")
        var action: Action
        @Guide(description: "For play and queue, what to look for in 2 to 10 words. For answer, one short sentence to say. Otherwise empty.")
        var request: String
        @Guide(description: "True only when the request names a particular artist, song or album.")
        var isNamed: Bool
        @Guide(description: "For play and queue, real artists whose music fits the request.", .count(Understanding.artistCount))
        var artists: [String]
    }

    private static let rules = """
    You are the ears of a music DJ. People talk to the DJ while music plays, in short and messy sentences. Work out what their newest words mean, given what was said and played before, and turn it into a request that makes sense without the conversation.

    - They comment on the sound, such as too fast, too loud, sadder, another language or no singing: they still want the same style of music with that one thing changed. Write the style and the change, not the song.
    - They point at a song or an artist without the name, such as him, her, that one, the original or another version: write the real name.
    - They name a different artist, song, style or occasion: write only that. What they wanted before no longer counts.
    - play is for all of these, or queue when they want it later, next, too, or after this song.
    - repeatSong: hear a song again. undo: the last request was a mistake and the earlier music should come back. nameEarlierSong: what was that earlier song. sayWhatIsNext: what comes next. skip: they dislike this song and name nothing better. enjoy: they are happy with what plays and want nothing else. answer: any other question.
    Never add wishes they did not express.
    """

    static func prompt(_ utterance: String, after history: ConversationHistory, in scene: FollowUp.Scene) -> String {
        /// Some services' songs may not reach a model, so there it only gets the words.
        func describe(_ song: Track) -> String? {
            guard song.provider.service.terms.models else { return nil }
            let known = song.artist.components(separatedBy: ", ").lazy.compactMap(Crate.styles(of:)).first
            return "\(song.plainTitle) by \(song.artist)" + (known.map { " (\($0.joined(separator: ", ")))" } ?? "")
        }
        var lines: [String] = []
        for turn in history.exchanges.suffix(6) where turn.song != nil || turn.said != utterance {
            lines.append("- They said \"\(turn.said)\"" + (turn.song.flatMap(describe).map { ", so you \(turn.isQueued ? "queued" : "played") \($0)" } ?? ""))
        }
        if !lines.isEmpty { lines.insert("Earlier:", at: 0) }
        if let direction = scene.direction, !direction.isVague, direction.artist == nil || scene.playing?.provider.service.terms.models != false { lines.append("Kind of music now: \(direction.text)") }
        lines.append("Playing now: \(scene.playing.map { describe($0) ?? "a song" } ?? "nothing")")
        if let before = scene.before.flatMap(describe) { lines.append("Before that: \(before)") }
        return lines.joined(separator: "\n") + "\n\nNow they say: \"\(utterance)\""
    }

    /// Worked examples read as earlier turns. In the rules, a small model copies
    /// their words into its answers.
    private static let opening: Transcript = {
        func song(_ title: String, _ artist: String) -> Track {
            Track(named: title, by: artist, id: title)
        }
        func example(_ before: [(said: String, song: Track)], earlier: Track, says: String, _ notes: Notes) -> [Transcript.Entry] {
            var history = ConversationHistory()
            for turn in before {
                history.begin(turn.said)
                history.note { $0.song = turn.song }
            }
            let direction = before.last.flatMap { Direction.understand($0.said) }.map(Direction.init)
            let scene = FollowUp.Scene(playing: before.last?.song, before: earlier, direction: direction)
            return [
                .prompt(.init(segments: [.text(.init(content: prompt(says, after: history, in: scene)))])),
                .response(.init(assetIDs: [], segments: [.structure(.init(source: "Notes", content: notes.generatedContent))]))
            ]
        }
        let entries = [
            example([("some reggae for the garden", song("Is This Love", "Bob Marley & The Wailers"))], earlier: song("Clair de Lune", "Claude Debussy"),
                    says: "bit sleepy this isn't it",
                    Notes(meaning: "They find this reggae too sleepy and want livelier reggae.", action: .play, request: "lively reggae", isNamed: false,
                          artists: ["Toots & The Maytals", "Koffee", "Jimmy Cliff", "Steel Pulse"])),
            example([("play valerie", song("Valerie", "The Zutons"))], earlier: song("Africa", "Toto"), says: "no the woman who sang it",
                    Notes(meaning: "They want Valerie sung by Amy Winehouse.", action: .play, request: "Valerie by Amy Winehouse", isNamed: true,
                          artists: ["Amy Winehouse", "Duffy", "Adele", "Sharon Jones & The Dap-Kings"])),
            example([("opera please", song("Nessun dorma", "Luciano Pavarotti"))], earlier: song("Creep", "Radiohead"),
                    says: "right the kids are here so something from a disney film",
                    Notes(meaning: "They want songs from Disney films now, not opera.", action: .play, request: "songs from Disney films", isNamed: false,
                          artists: ["Idina Menzel", "Elton John", "Phil Collins", "Auli'i Cravalho"])),
            example([("play dancing in the moonlight", song("Dancing in the Moonlight", "Toploader"))], earlier: song("Yellow", "Coldplay"),
                    says: "aw we had this at our wedding",
                    Notes(meaning: "They are happy to hear this song and ask for nothing.", action: .enjoy, request: "", isNamed: false,
                          artists: ["Toploader", "Coldplay", "Keane", "Travis"])),
            example([("some country", song("Jolene", "Dolly Parton"))], earlier: song("Hurt", "Johnny Cash"), says: "wait what did we have on a minute ago, the sad one",
                    Notes(meaning: "They ask what the earlier song, Hurt, was.", action: .nameEarlierSong, request: "", isNamed: false,
                          artists: ["Johnny Cash", "Dolly Parton", "Willie Nelson", "Townes Van Zandt"])),
            example([("play uptown funk", song("Uptown Funk", "Mark Ronson, Bruno Mars"))], earlier: song("Lovely Day", "Bill Withers"),
                    says: "everyone's getting tired, slow things down a bit would you",
                    Notes(meaning: "They want slower funk and soul to wind down, not this song.", action: .play, request: "slow mellow funk and soul", isNamed: false,
                          artists: ["Bill Withers", "Khruangbin", "Al Green", "D'Angelo"]))
        ]
        return Transcript(entries: [.instructions(.init(segments: [.text(.init(content: rules))], toolDefinitions: []))] + entries.flatMap(\.self))
    }()
}

/// A short paraphrase helps this model distinguish asking for music from telling us about it.
/// Only the choice comes back to the app. A paraphrase can never become a note.
@Generable
enum NoteIntent: String, Sendable {
    case preference, savePrevious, recall, correction, unclear, musicNow

    @Generable
    fileprivate struct Form {
        @Guide(description: "What do they mean? Explain briefly without inventing anything.")
        var meaning: String
        var action: NoteIntent
    }

    static func read(_ words: String) async -> Self? {
        guard SystemLanguageModel.default.isAvailable else { return nil }
        let session = LanguageModelSession(instructions: """
        You are a DJ. Someone speaks in English or Danish. Which action fits?
        preference: they tell you someone's lasting musical tastes, dislikes or habits.
        savePrevious: they ask you to remember what they said earlier, even politely as a question or a figure of speech.
        recall: they ask what they said or what's in your notes. “Do you remember what we talked about?”
        correction: they correct their earlier statement of taste.
        unclear: they are joking, sarcastic or stating a non-musical preference.
        musicNow: everything else. A request to play songs, a mood or a wish for now or tonight. “I want rock” means musicNow, “I love rock” means preference.
        """)
        return try? await session.respond(to: "Classify: \"\(words)\"", generating: Form.self,
                                          options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 75)).content.action
    }
}
