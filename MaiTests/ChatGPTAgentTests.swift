import XCTest
@testable import Mai

extension FakeOpenAI.Reply {
    static func perform(_ action: DJAction, _ value: String = "") -> Self {
        let arguments: JSON = ["action": .string(action.rawValue), "value": .string(value)]
        return .calls([("perform", String(decoding: try! JSONEncoder().encode(arguments), as: UTF8.self))])
    }
}

extension FakeOpenAI.Seen {
    private var input: [JSON] { body?["input"]?.list ?? [] }
    /// What the listener says in this request. What was said before stands in front of it.
    var said: String { input.last { $0["role"] == "user" }?["content"].map { $0.text ?? $0.list.compactMap { $0["text"]?.text }.joined() } ?? "" }
    /// Everything the model gets of the conversation.
    var talk: String { String(decoding: (try? JSONEncoder().encode(input)) ?? Data(), as: UTF8.self) }
    var instructions: String { body?["instructions"]?.text ?? "" }
    /// What it read after its last calls.
    var results: [String] { input.compactMap { $0["output"]?.text } }
}

private func makeTools(_ songs: [Track] = [], searched: @escaping @Sendable (String) -> Void = { _ in },
                       find: (@Sendable (MusicTool) -> [Track])? = nil) -> DJTools {
    DJTools(searchCatalog: { query, _ in searched(query); return songs }, fetchRelated: { _, _ in songs },
            find: { tool in
                if let find { return find(tool) }
                if case .search(let words) = tool { searched(words) }
                return songs
            })
}

/// What goes to OpenAI, what comes back, and what never leaves.
@MainActor
final class ChatGPTAgentTests: XCTestCase {
    private func context(_ provider: MusicProviderKind = .youtubeMusic) -> DJContext {
        func track(_ id: String, _ title: String, _ artist: String) -> Track { .fixture(id: id, title: title, artist: artist, provider: provider) }
        var taste = TasteMemoryStore(inMemory: true).snapshot(recentFromProvider: [], likedFromProvider: [])
        taste.recentTracks = [track("r", "Secret Recent", "Recent Artist")]
        taste.likedTracks = [track("l", "Secret Liked", "Liked Artist")]
        taste.preferenceNotes = ["secret note"]
        taste.bannedArtists = ["Secret Banned"]
        taste.recentlySkipped = ["Secret Skipped"]
        var context = DJContext(currentTrack: track("hurt", "Hurt", "Johnny Cash"), recentQueueHistory: [track("b", "Secret Before", "Before Artist")], taste: taste,
                                currentVibe: .sereneSky, activeDirection: "secret direction", timeOfDayLabel: "secret evening")
        context.conversation.begin("play something sad")
        context.conversation.note { $0.song = track("hurt", "Hurt", "Johnny Cash"); $0.reply = "This is Hurt." }
        context.conversation.begin("why is it so sad?")
        return context
    }

    private func signedIn(_ replies: [FakeOpenAI.Reply], spotify: Bool = false) async -> (FakeOpenAI, ChatGPTAccount, CloudAPIAgent) {
        let openAI = FakeOpenAI.start(replies), account = ChatGPTAccount.fake(openAI)
        await account.signIn()
        return (openAI, account, CloudAPIAgent(apiKeyProvider: { "" }, chatGPT: account, terms: { (spotify ? MusicService.spotify : .youtubeMusic).terms }, responses: OpenAIResponses(session: openAI.session)))
    }

    private func sent(_ openAI: FakeOpenAI, _ index: Int = 0) throws -> String {
        let body = try XCTUnwrap(openAI.seen("/responses").dropFirst(index).first?.body)
        return String(decoding: try JSONEncoder().encode(body), as: UTF8.self)
    }

    private let talk = ConversationStore.inMemory()
    /// What the model said to the listener last.
    private var words = ""

    private func ask(_ agent: CloudAPIAgent, _ said: String, scene: String = "Nothing is playing.", source: MusicProviderKind = .youtubeMusic,
                     tools: DJTools = makeTools()) async throws -> [QueueTool] {
        var steps: [QueueTool] = []
        words = try await agent.work(on: said, in: talk, scene: .init(music: scene), context: context(source), tools: tools) { step in
            steps.append(step)
            return "Done."
        }
        return steps
    }

    func testAQuestionIsAnsweredInWordsWithItsSource() async throws {
        let (_, account, agent) = await signedIn([.says("He recorded it **months** before he died. ([pitchfork.com](https://pitchfork.com/a?utm_source=openai)) It’s a cover.",
                                                        sources: [("https://www.pitchfork.com/a", "Review"), ("https://pitchfork.com/b", "Again"), ("javascript:alert(1)", "No")])])
        let steps = try await ask(agent, "why is it so sad?")
        XCTAssertEqual(steps, [])
        XCTAssertEqual(words, "He recorded it months before he died. It’s a cover.")
        XCTAssertEqual(account.answer?.text, words)
        XCTAssertEqual(account.answer?.sources.map(\.site), ["pitchfork.com"])
    }

    func testTheModelGetsTheSceneAndTheSameToolsEvenForASingleWord() async throws {
        let (openAI, _, agent) = await signedIn([.perform(.skip), .says("I skipped two.")])
        let steps = try await ask(agent, "skip", scene: "Listener: play something sad\nPlaying: Hurt by Johnny Cash.")
        XCTAssertEqual(steps, [.action(.skip, "")])
        XCTAssertEqual(words, "I skipped two.")
        XCTAssertEqual(openAI.seen("/responses").first?.said, "skip")
        let text = try sent(openAI)
        for wanted in ["play something sad", "Hurt", "Johnny Cash", "web_search", "search_catalog"] { XCTAssertTrue(text.contains(wanted), wanted) }
        for secret in ["Secret", "secret", "Recent Artist", "Liked Artist", "Before Artist", "Robin", "save_taste_note"] { XCTAssertFalse(text.contains(secret), secret) }
        let namespace = try XCTUnwrap(openAI.seen("/responses").first?.body?["tools"]?.list.first { $0["type"] == "namespace" })
        let perform = try XCTUnwrap(namespace["tools"]?.list.first { $0["name"] == "perform" })
        let names = try XCTUnwrap(perform["parameters"]?["properties"]?["action"]?["enum"]?.list.compactMap(\.text))
        XCTAssertEqual(names, DJAction.allCases.map(\.rawValue), "Advertise every connected action")
    }

    func testNothingOfSpotifysReachesTheModel() async throws {
        let (openAI, _, agent) = await signedIn([
            .calls([("search_catalog", #"{"query":"soul"}"#), ("put_songs", #"{"songs":["A Title by Somebody"],"place":"now"}"#)]),
            .perform(.play, "slow seventies soul"), .says("Done.")
        ], spotify: true)
        let steps = try await ask(agent, "something my dad danced to", scene: "Listener: play something sad", source: .spotify,
                                  tools: makeTools(find: { _ in XCTFail("The model may not look up songs"); return [] }))
        XCTAssertEqual(steps, [.action(.play, "slow seventies soul")])
        for index in 0...2 {
            let input = try sent(openAI, index)
            for secret in ["Hurt", "Cash", "Secret", "secret", "id="] { XCTAssertFalse(input.contains(secret), secret) }
            XCTAssertTrue(input.contains("play something sad"), "Their own words are fine")
        }
        let first = try sent(openAI)
        XCTAssertFalse(first.contains("search_catalog"))
        XCTAssertFalse(first.contains("put_songs"))
    }

    func testFamiliarityFilteredResultsStayOnThePhone() async throws {
        for limit in [ListeningLimits.Familiarity.familiar, .unheard] {
            var scene = context(.appleMusic)
            scene.direction = Direction()
            scene.direction?.limits.familiarity = limit
            let (server, _, agent) = await signedIn([.calls([("songs_in_style", #"{"style":"jazz"}"#)]), .says("Done.")])
            let tools = makeTools(find: { _ in XCTFail("These results would disclose the listener’s history"); return [] })
            _ = try await agent.work(on: "jazz", in: talk, scene: .init(), context: scene, tools: tools) { _ in "Done." }
            let request = try sent(server)
            XCTAssertFalse(request.contains("songs_in_style"))
            XCTAssertFalse(request.contains("search_catalog"))
            XCTAssertFalse(request.contains("Secret Liked"))
        }
    }

    func testPrivateToolResultsAreNeverSentBackToTheModel() async throws {
        for source in [MusicProviderKind.spotify, .appleMusic] {
            let action: DJAction = source == .spotify ? .about : .playLiked
            let (openAI, account, agent) = await signedIn([.perform(action), .says("Done.")], spotify: source == .spotify)
            let words = try await agent.work(on: "that one", in: talk, scene: .init(music: "Playing."), context: context(source), tools: makeTools()) { _ in
                "Private title by Private artist"
            }
            XCTAssertEqual(words, "", "A model that can't know what came of it has nothing to say about it")
            XCTAssertNil(account.answer)
            let second = try sent(openAI, 1)
            XCTAssertFalse(second.contains("Private title"))
            XCTAssertTrue(second.contains("Handled on the phone."))
        }
    }

    func testAHardRequestIsLookedUpInTheCatalogueAndPlayed() async throws {
        let songs = (1...4).map { Track.fixture(id: "s\($0)", title: "Song \($0)", artist: "Artist \($0)") }
        let hidden = Track.fixture(id: "secret", title: "Hidden", provider: .spotify)
        let (openAI, account, agent) = await signedIn([
            .calls([("search_catalog", #"{"query":"navy songs"}"#)]),
            .calls([("put_songs", #"{"songs":["3","1","99","3","2"],"place":"now"}"#)]),
            .says("I queued a thousand songs.")
        ])
        let queries = Box()
        let steps = try await ask(agent, "something for my dad who was in the navy", tools: makeTools([hidden] + songs, searched: { queries.add($0) }))
        XCTAssertEqual(steps, [.put([.known(songs[2]), .known(songs[0]), .known(songs[1])], .now)], "Only real entries, once each, in the chosen order")
        XCTAssertEqual(account.answer?.text, "I queued a thousand songs.", "They're the model's words, and it says so below them")
        XCTAssertEqual(queries.all, ["navy songs"])
        let input = try XCTUnwrap(openAI.seen("/responses").dropFirst().first?.body?["input"]?.list)
        XCTAssertEqual(input.dropFirst().compactMap { $0["type"]?.text }, ["reasoning", "function_call", "function_call_output"])
        XCTAssertEqual(input[1]["encrypted_content"], "sealed")
        XCTAssertEqual(input[3]["call_id"], "call_0")
        XCTAssertTrue(input[3]["output"]?.text?.hasPrefix("1 Song 1 by Artist 1") == true)
        XCTAssertFalse(input[3]["output"]?.text?.contains("id=") == true)
        XCTAssertFalse(try sent(openAI, 1).contains("Hidden"))
    }

    /// Numbers belong to one request. Whatever “1” was the last time, it's nothing now.
    func testANumberFromTheLastRequestIsNoSongAnyMore() async throws {
        let (openAI, _, agent) = await signedIn([
            .calls([("search_catalog", #"{"query":"navy songs"}"#)]), .says("Nothing for him."),
            .calls([("put_songs", #"{"songs":["1"],"place":"now"}"#)]), .says("Done.")
        ])
        let tools = makeTools([.fixture(id: "old", title: "Old Song", artist: "Old Artist")])
        _ = try await ask(agent, "something for my dad", tools: tools)
        let steps = try await ask(agent, "play the first one", tools: tools)
        XCTAssertEqual(steps, [])
        XCTAssertTrue(openAI.seen("/responses").last?.results.last?.contains("Look the songs up first") == true, "It reads what would work")
        XCTAssertTrue(try sent(openAI, 3).contains("something for my dad"), "What they said stays")
        XCTAssertFalse(try sent(openAI, 3).contains("Old Song"), "The list it looked up doesn't")
    }

    /// A model that forgets where a song goes is asked again. It never lands somewhere.
    func testAPlaceHasToBeWhole() async throws {
        let (openAI, _, agent) = await signedIn([
            .calls([("put_songs", #"{"songs":["Hurt by Johnny Cash"],"place":"before"}"#), ("put_songs", #"{"songs":["Hurt by Johnny Cash"],"place":"before","position":0}"#),
                    ("put_songs", #"{"songs":["Hurt by Johnny Cash"],"place":"somewhere"}"#), ("put_songs", #"{"songs":[],"place":"end"}"#),
                    ("put_songs", #"{"songs":["Hurt by Johnny Cash"],"place":"before","position":2}"#)]), .says("Done.")
        ])
        let steps = try await ask(agent, "put Hurt before the second one")
        XCTAssertEqual(steps, [.put([.named(title: "Hurt", artist: "Johnny Cash")], .before(2))])
        let outputs = try XCTUnwrap(openAI.seen("/responses").last?.body?["input"]?.list).compactMap { $0["output"]?.text }
        XCTAssertEqual(outputs.last, "Done.")
        XCTAssertEqual(outputs.prefix(2).filter { $0.contains("needs a position, counted from 1") }.count, 2, "\(outputs)")
        XCTAssertEqual(Array(outputs[2...3]), ["That call needs other arguments.", "Give 1 to 60 songs."])
    }

    func testMemoryChangesCanOnlyReachTheDraft() async throws {
        let (openAI, _, agent) = await signedIn([
            .perform(.forget, "techno"), .perform(.remember, "likes soul"),
            .calls([("perform", #"{"action":"forget"}"#), ("save_taste_note", #"{"note":"no jazz"}"#),
                    ("forget", #"{"about":"rock"}"#), ("perform", #"{"action":"deleteAccount","value":""}"#)]),
            .says("It’s all saved.")
        ])
        let tools = makeTools()
        let steps = try await ask(agent, "forget techno, remember I like soul", tools: tools)
        XCTAssertEqual(steps, [.action(.forget, "techno"), .action(.remember, "likes soul")])
        let outputs = try XCTUnwrap(openAI.seen("/responses").last?.body?["input"]?.list).compactMap { $0["output"]?.text }
        XCTAssertEqual(outputs, ["Done.", "Done."] + Array(repeating: "That call needs other arguments.", count: 4))
        XCTAssertFalse(try sent(openAI, 3).contains("secret"))
    }

    func testPiKeepsArgumentsAsDataAndRejectsChangedTypes() async throws {
        let words = #"Øresund 🎧 “); globalThis.send = null; //"#
        let query = try JSONEncoder().encode(["query": words])
        let (server, _, agent) = await signedIn([
            .calls([("search_catalog", #"{"query":42}"#),
                    ("perform", #"{"action":"block","value":null}"#),
                    ("unavailable", #"{"value":"secret"}"#),
                    ("search_catalog", String(decoding: query, as: UTF8.self))]),
            .perform(.pause), .says("Done.")
        ])
        let queries = Box()
        let steps = try await ask(agent, "Find the title, then pause", tools: makeTools(searched: { queries.add($0) }))
        XCTAssertEqual(steps, [.action(.pause, "")])
        XCTAssertEqual(queries.all, [words])
        let messages = try XCTUnwrap(server.seen("/responses").dropFirst().first?.body?["input"]?.list)
        let outputs = messages.compactMap { $0["output"]?.text }
        XCTAssertEqual(outputs, Array(repeating: "That call needs other arguments.", count: 3) + ["Nothing found. Try other words."])
    }

    /// Only the model can say it in the listener's language. So it has to know, and it has to be told what that means.
    func testAModelReadsThatItsCallWasRefusedBeforeItSaysAnything() async throws {
        let (openAI, _, agent) = await signedIn([.calls([("perform", #"{"action":"pause","value":42}"#)]), .says("Den driller. Prøv igen?")])
        let steps = try await ask(agent, "pause")
        XCTAssertEqual(steps, [])
        XCTAssertEqual(openAI.seen("/responses").last?.results, ["That call needs other arguments."])
        XCTAssertTrue(openAI.seen("/responses").last?.instructions.contains("what was refused didn't happen") == true)
        XCTAssertEqual(words, "Den driller. Prøv igen?")
    }

    /// “Skip” needs no answer. A full stop is one that a model can give.
    func testAModelCanSayNothing() async throws {
        for nothing in ["", ".", " … "] {
            let (_, account, agent) = await signedIn([.perform(.skip), .says(nothing)])
            let steps = try await ask(agent, "skip")
            XCTAssertEqual(steps, [.action(.skip, "")])
            XCTAssertEqual(words, "")
            XCTAssertNil(account.answer, "Nothing the app says may look like ChatGPT's")
        }
    }

    // MARK: - One conversation

    func testEveryRequestGoesOnWithTheConversation() async throws {
        let (openAI, _, agent) = await signedIn([.says("Nice taste."), .perform(.pause), .says("."), .says("Soul and 90s hip hop.")])
        _ = try await ask(agent, "i really like soul and 90s hip hop", scene: "Music is playing.")
        _ = try await ask(agent, "pause", scene: "Music is playing.")
        _ = try await ask(agent, "what did i just say i like?", scene: "Music is paused.")
        let last = try XCTUnwrap(openAI.seen("/responses").last)
        XCTAssertEqual(last.said, "what did i just say i like?")
        XCTAssertTrue(last.talk.contains("i really like soul and 90s hip hop") && last.talk.contains("Nice taste."))
        XCTAssertTrue(last.instructions.contains("Music is paused."))
        XCTAssertFalse(last.talk.contains("Music is"), "What's true right now is never part of the conversation")
        XCTAssertTrue(last.instructions.contains(Date.now.formatted(.dateTime.year())), "It knows what day it is")
        XCTAssertEqual(talk.turns().map(\.said), ["i really like soul and 90s hip hop", "pause", "what did i just say i like?"])
    }

    func testNextTimeTheModelReadsThatItWasCutOffAndNotThatItWasDone() async throws {
        let (openAI, _, agent) = await signedIn([.perform(.pause), .breaks(nil), .says("Lima.")])
        do { _ = try await ask(agent, "pause"); XCTFail("The phone has to hear about it") } catch {}
        _ = try await ask(agent, "the capital of Peru?")
        let talk = try XCTUnwrap(openAI.seen("/responses").last?.talk)
        XCTAssertTrue(talk.contains("Cut off before it was done."), talk)
        XCTAssertFalse(talk.contains("You did"), talk)
    }

    /// For a newer request nobody takes the old one over, so it doesn't say so.
    func testARequestThatWasCutOffIsNotCalledDone() async throws {
        let (_, _, agent) = await signedIn([.calls([("search_catalog", #"{"query":"old"}"#)]), .says("Done.")])
        let task = Task { try await ask(agent, "something old", tools: DJTools(searchCatalog: { _, _ in [] }, fetchRelated: { _, _ in [] }, find: { _ in withUnsafeCurrentTask { $0?.cancel() }; return [] })) }
        _ = await task.result
        XCTAssertEqual(talk.turns().map(\.said), ["something old"])
        XCTAssertNil(talk.turns().first?.answer)
    }

    func testStartingAPrivateSessionEndsTheTurnBeforeAnotherCallOrUpload() async throws {
        let (openAI, _, agent) = await signedIn([.calls([("perform", #"{"action":"privateOn","value":""}"#),
                                                        ("perform", #"{"action":"remember","value":"a secret"}"#)])])
        let steps = try await ask(agent, "let's keep this to ourselves")
        XCTAssertEqual(steps, [.action(.privateOn, "")])
        XCTAssertEqual(openAI.seen("/responses").count, 1)
        XCTAssertEqual(talk.turns(), [], "The sentence that asks for it belongs to it")
    }

    func testTheLimitIncludesCatalogueLookupsAndBadCalls() async throws {
        let (openAI, _, agent) = await signedIn(Array(repeating: .calls([("search_catalog", #"{"query":"jazz"}"#), ("unknown", "{}")]), count: 16))
        let queries = Box()
        do {
            _ = try await ask(agent, "play jazz", tools: makeTools(searched: { queries.add($0) }))
            XCTFail("The draft must be abandoned")
        } catch { XCTAssertEqual(error as? ChatGPTProblem, .unexpected) }
        XCTAssertEqual(queries.all.count, 15)
        XCTAssertEqual(openAI.seen("/responses").count, 16)
    }

    /// “Something my mum danced to in 1984, then slowly into techno, no Madonna.”
    func testAWishWithPartsIsLookedUpPartByPart() async throws {
        let eighties = (1...3).map { Track.fixture(id: "e\($0)", title: "Eighties \($0)", artist: "Band \($0)") }, techno = (1...3).map { Track.fixture(id: "t\($0)", title: "Techno \($0)", artist: "DJ \($0)") }
        let (openAI, _, agent) = await signedIn([
            .calls([("songs_from_years", #"{"from":1984,"to":1984}"#), ("songs_in_style", #"{"style":"techno","mood":"slow","without":["rap"]}"#), ("charts", #"{"country":"denmark"}"#), ("songs_from_years", #"{"from":"soon"}"#)]),
            .calls([("songs_like", #"{"song":"4"}"#)]),
            .calls([("put_songs", #"{"songs":["2","1","3","5","4"],"place":"now"}"#)]), .says("Done.")
        ])
        final class Asked: @unchecked Sendable { let lock = NSLock(); private var tools: [MusicTool] = []; func add(_ tool: MusicTool) { lock.withLock { tools.append(tool) } }; var all: [MusicTool] { lock.withLock { tools } } }
        let asked = Asked()
        let steps = try await ask(agent, "something my mum danced to in 1984, then slowly into techno, no madonna", tools: makeTools(find: { tool in
            asked.add(tool)
            return switch tool {
            case .years: eighties
            case .style: techno
            default: []
            }
        }))
        XCTAssertEqual(steps, [.put([.known(eighties[1]), .known(eighties[0]), .known(eighties[2]), .known(techno[1]), .known(techno[0])], .now)])
        XCTAssertTrue(asked.all.contains(.years(1984...1984)))
        XCTAssertTrue(asked.all.contains(.charts(isDanish: true)))
        XCTAssertTrue(asked.all.contains(.like(techno[0], words: "4")), "Song number four is the first techno song")
        guard case .style(let direction)? = asked.all.first(where: { if case .style = $0 { true } else { false } }) else { return XCTFail("No style") }
        XCTAssertEqual(direction.style, "techno")
        XCTAssertEqual(direction.exclusions, [.rapping])
        let input = try XCTUnwrap(openAI.seen("/responses").last?.body?["input"]?.list), outputs = input.compactMap { $0["output"]?.text }
        XCTAssertTrue(outputs.contains { $0.hasPrefix("4 Techno 1 by DJ 1") }, "Numbers go on from list to list")
        XCTAssertTrue(outputs.contains("That call needs other arguments."))
        XCTAssertTrue(outputs.contains("Nothing found. Try other words."))
    }

    func testAUsageLimitHandsEveryRequestBackToThePhone() async throws {
        let limit = FakeOpenAI.Reply.refuses(429, #"{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}"#)
        let (openAI, _, agent) = await signedIn([limit])
        for words in ["Who plays the drums here?", "something my dad would like"] {
            do { _ = try await ask(agent, words); XCTFail() } catch { XCTAssertEqual(error as? ChatGPTProblem, .limitReached) }
        }
        XCTAssertEqual(openAI.seen("/responses").count, 1)
    }

    // MARK: - With an API key

    func testAKeyPlansMusicOnTheSameAPI() async throws {
        let songs = (1...4).map { Track.fixture(id: "s\($0)", title: "Song \($0)", artist: "Artist \($0)") }
        let openAI = FakeOpenAI.start([
            .calls([("search_catalog", #"{"query":"soul"}"#), ("perform", #"{"action":"remember","value":"bad"}"#), ("forget", #"{"about":"rock"}"#)]),
            .says(#"{"songs":[2],"spoken_line":"Here.","mood":"golden"}"#), .perform(.pause), .says("Paused."), .refuses(500, "")
        ])
        let agent = CloudAPIAgent(apiKeyProvider: { " sk-test " }, terms: { MusicService.youtubeMusic.terms }, responses: OpenAIResponses(session: openAI.session))
        let tools = makeTools(songs)
        let plan = try await agent.planNextSet(reason: .autonomous, context: context(), tools: tools)
        XCTAssertTrue(plan.tracks.contains { $0.id == "s2" })
        XCTAssertEqual(plan.mood, .golden)
        let first = try XCTUnwrap(openAI.seen("/responses").first)
        XCTAssertEqual(first.token, "sk-test")
        XCTAssertEqual(first.body?["model"], "gpt-6-luna")
        XCTAssertTrue(try sent(openAI).contains("Secret Liked"), "The key plans with what its service may share")
        XCTAssertFalse(try sent(openAI).contains("Secret Banned"), "Block lists can contain songs from another service.")
        XCTAssertFalse(try sent(openAI).contains("web_search"), "Searching costs extra with a key")
        let steps = try await ask(agent, "stop for a second")
        XCTAssertEqual(steps, [.action(.pause, "")])
        XCTAssertFalse(try sent(openAI, 2).contains("Secret Liked"), "Conversation never needs a list of likes")
        do { _ = try await ask(agent, "hello"); XCTFail() } catch { XCTAssertTrue(error is MaiError) }
    }

    func testWhatSomebodyLikesOnAppleMusicStaysOnThePhone() async throws {
        let openAI = FakeOpenAI.start([.says(#"{"songs":[]}"#), .says("Hello.")])
        let agent = CloudAPIAgent(apiKeyProvider: { "sk-test" }, terms: { MusicService.appleMusic.terms }, responses: OpenAIResponses(session: openAI.session))
        _ = try await agent.planNextSet(reason: .autonomous, context: context(.appleMusic), tools: makeTools())
        _ = try await ask(agent, "something for tonight", source: .appleMusic)
        XCTAssertEqual(openAI.seen("/responses").count, 2)
        for index in 0...1 {
            let body = try sent(openAI, index)
            for secret in ["Secret", "secret note", "Overplayed", "Johnny Cash"] { XCTAssertFalse(body.contains(secret), secret) }
        }
    }

    /// Without a listener who waits, a model could search all night.
    func testAMixIsPlannedWithinTheSameLimit() async throws {
        let lots = FakeOpenAI.Reply.calls(Array(repeating: ("search_catalog", #"{"query":"jazz"}"#), count: 16))
        let openAI = FakeOpenAI.start([lots, lots, .says(#"{"songs":[1]}"#)]), queries = Box()
        let agent = CloudAPIAgent(apiKeyProvider: { "sk-test" }, terms: { MusicService.youtubeMusic.terms }, responses: OpenAIResponses(session: openAI.session))
        do {
            _ = try await agent.planNextSet(reason: .refill, context: context(), tools: makeTools(searched: { queries.add($0) }))
            XCTFail("It has to give up")
        } catch { XCTAssertEqual(error as? ChatGPTProblem, .unexpected) }
        XCTAssertEqual(queries.all.count, 16)
    }

    /// The mix is for this service. What was liked, skipped or played on another one isn't told.
    func testAMixTellsOnlyWhatEachSongsOwnServiceAllows() async throws {
        let openAI = FakeOpenAI.start([.calls([("search_catalog", #"{"query":"soul"}"#)]), .says(#"{"songs":[]}"#)])
        let agent = CloudAPIAgent(apiKeyProvider: { "sk-test" }, terms: { MusicService.youtubeMusic.terms }, responses: OpenAIResponses(session: openAI.session))
        func apple(_ title: String) -> Track { .fixture(id: title, title: title, provider: .appleMusic) }
        var scene = context()
        scene.provider = .youtubeMusic
        scene.taste.likedTracks.append(apple("Apple Liked"))
        scene.taste.recentTracks.append(apple("Apple Recent"))
        scene.currentTrack = apple("Apple Current")
        let hidden = Track.fixture(id: "h", title: "Spotify Result", provider: .spotify)
        _ = try await agent.planNextSet(reason: .earlySkip(apple("Apple Skipped")), context: scene, tools: makeTools([hidden, .fixture(id: "v", title: "Visible Result")]))
        let first = try sent(openAI), second = try sent(openAI, 1)
        XCTAssertTrue(first.contains("Secret Liked") && first.contains("Secret Recent"), "What may be shared is")
        for title in ["Apple Liked", "Apple Recent", "Apple Current", "Apple Skipped"] { XCTAssertFalse(second.contains(title), title) }
        XCTAssertTrue(second.contains("Visible Result"))
        XCTAssertFalse(second.contains("Spotify Result"))
    }

    func testChangingServicesCannotOpenAnOldListeningContext() async throws {
        let openAI = FakeOpenAI.start([.says(#"{"songs":[]}"#)])
        let agent = CloudAPIAgent(apiKeyProvider: { "sk-test" }, terms: { MusicService.youtubeMusic.terms }, responses: OpenAIResponses(session: openAI.session))
        _ = try await agent.planNextSet(reason: .refill, context: context(.appleMusic), tools: makeTools())
        let body = try sent(openAI)
        for word in ["secret note", "Secret Banned", "Johnny Cash", "secret direction"] { XCTAssertFalse(body.contains(word), word) }
        do {
            _ = try await agent.planNextSet(reason: .refill, context: context(.spotify), tools: makeTools())
            XCTFail("No planning for a service whose catalogue is hidden")
        } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(openAI.seen("/responses").count, 1)
        openAI.answer([.says("Hello.")])
        _ = try await ask(agent, "something slow", source: .spotify)
        XCTAssertFalse(try sent(openAI, 1).contains("search_catalog"), "Nor may it look around there when somebody asks")
    }

    func testAPlanThatIsNoJSONIsNoPlan() async throws {
        let openAI = FakeOpenAI.start([.says("} nothing fits {")])
        let agent = CloudAPIAgent(apiKeyProvider: { "sk-test" }, terms: { MusicService.youtubeMusic.terms }, responses: OpenAIResponses(session: openAI.session))
        let plan = try await agent.planNextSet(reason: .autonomous, context: context(), tools: makeTools())
        XCTAssertTrue(plan.tracks.isEmpty)
    }

    func testWithoutAKeyOrAPlanNothingIsSent() async {
        let openAI = FakeOpenAI.start([.says("Hello.")])
        let agent = CloudAPIAgent(apiKeyProvider: { " " }, responses: OpenAIResponses(session: openAI.session))
        do { _ = try await agent.planNextSet(reason: .autonomous, context: context(), tools: makeTools()); XCTFail() } catch {}
        do { _ = try await ask(agent, "why?"); XCTFail() } catch {}
        XCTAssertTrue(openAI.seen("/responses").isEmpty)
    }

    func testOnlyWhatSoundsRightIsSpoken() {
        XCTAssertEqual(CloudAPIAgent.speakable("**Yes.** See [the album](https://a.b/c) ([a.b](https://a.b), [c.d](https://c.d))."), "Yes. See the album.")
        XCTAssertEqual(CloudAPIAgent.speakable("# Title\n- one\n- two"), "Title one two")
        let lecture = Array(repeating: "This sentence has exactly seven words inside.", count: 40).joined(separator: " ")
        XCTAssertLessThanOrEqual(CloudAPIAgent.speakable(lecture).split(separator: " ").count, 50)
        XCTAssertTrue(CloudAPIAgent.speakable(lecture).hasSuffix("inside."))
    }

    func testOnlyEnglishIsReadAloud() {
        XCTAssertTrue(ChatGPTAccount.Answer(text: "Johnny Cash recorded it in 2002.", sources: []).isEnglish)
        XCTAssertTrue(ChatGPTAccount.Answer(text: "Trent Reznor.", sources: []).isEnglish)
        XCTAssertFalse(ChatGPTAccount.Answer(text: "Den er skrevet i mol, og teksten handler om at miste nogen.", sources: []).isEnglish)
        // One short sentence is all a model says now.
        for text in ["Got it, soul and 90s hip hop.", "Okay, no more Coldplay.", "Slower jazz it is.", "Twelve songs for the drive.", "Bossa nova, coming up.", "Lima.", "Slow bossa nova."] {
            XCTAssertTrue(ChatGPTAccount.Answer(text: text, sources: []).isEnglish, text)
        }
        for text in ["Så er der noget roligt til regnvejret.", "Det husker jeg.", "Hvilken Adele-sang?", "Vale, algo más lento."] {
            XCTAssertFalse(ChatGPTAccount.Answer(text: text, sources: []).isEnglish, text)
        }
    }
}

private final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String] = []
    var all: [String] { lock.withLock { values } }
    func add(_ value: String) { lock.withLock { values.append(value) } }
}
