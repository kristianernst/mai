import os
import XCTest
@testable import Mai

/// What Juju and its listener said to each other: that it's there when it should be, and gone when it should be.
final class ConversationStoreTests: XCTestCase {
    private var folder: URL!
    private var file: URL { folder.appending(path: "conversation.sqlite") }
    private let noon = Date(timeIntervalSince1970: 1_766_664_000.123)

    override func setUpWithError() throws {
        folder = .temporaryDirectory.appending(path: "conversation-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private static let tools: [JSON] = [
        ["type": "function", "name": "perform", "description": "Do one thing.", "parameters": [
            "type": "object", "properties": ["action": ["type": "string"], "value": ["type": "string"]], "required": ["action", "value"]]],
        ["type": "function", "name": "search_catalog", "description": "Look something up.", "parameters": [
            "type": "object", "properties": ["query": ["type": "string"]], "required": ["query"]]]
    ]

    private func calls(_ calls: [(name: String, arguments: String)]) -> OpenAIResponses.Reply {
        .init(items: [["type": "reasoning", "encrypted_content": "sealed thoughts"]] + calls.enumerated().map {
            ["type": "function_call", "call_id": .string("call_\($0.offset)"), "name": .string($0.element.name), "arguments": .string($0.element.arguments)]
        })
    }

    private func perform(_ action: String, _ value: String) -> OpenAIResponses.Reply {
        calls([("perform", #"{"action":"\#(action)","value":"\#(value)"}"#)])
    }

    private func says(_ words: String) -> OpenAIResponses.Reply {
        .init(items: [["type": "message", "role": "assistant", "content": [["type": "output_text", "text": .string(words)]]]])
    }

    /// A whole request with one call. Gives back Pi, which is still around when the app goes on.
    @discardableResult
    private func talk(_ store: ConversationStore, _ said: String, _ action: String = "play", _ value: String = "some disco", answer: String = "Done.", at date: Date? = nil) throws -> PhonePi {
        let pi = try PhonePi(in: store, tools: Self.tools)
        _ = try pi.ask(said, at: date ?? noon)
        _ = try pi.answer(perform(action, value))
        _ = try pi.result("Ready.")
        let last = try pi.answer(says(answer))
        XCTAssertEqual(last, .finished(answer))
        return pi
    }

    /// What the model reads when somebody says something now.
    private func input(_ store: ConversationStore, _ said: String = "what now") throws -> [String] {
        guard case .model(let input) = try PhonePi(in: store, tools: Self.tools).ask(said, at: noon) else { XCTFail("Pi has to ask the model first"); return [] }
        return input.map { $0["content"]?.text ?? "" }
    }

    /// The files with these words anywhere in them, in either way SQLite could write them.
    private func files(with words: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).filter {
            let bytes = try Data(contentsOf: folder.appending(path: $0))
            return bytes.range(of: Data(words.utf8)) != nil || bytes.range(of: words.data(using: .utf16LittleEndian)!) != nil
        }
    }

    // MARK: - It's there

    func testWhatWasSaidIsThereAfterTheAppWasClosed() throws {
        let store = ConversationStore(file: file)
        try talk(store, "Spil noget 80’er 🎧", "play", "80s", answer: "Så er det 80’erne.")
        // The app is killed while a tool runs, and again while the model thinks.
        var pi: PhonePi? = try PhonePi(in: store, tools: Self.tools)
        _ = try pi?.ask("add an hour of soul", at: noon + 60)
        guard case .tool? = try pi?.answer(perform("add", "soul")) else { return XCTFail("The tool should run") }
        pi = nil
        _ = try PhonePi(in: store, tools: Self.tools).ask("hello?", at: noon + 120)

        let again = ConversationStore(file: file)
        XCTAssertEqual(again.turns(), [
            .init(at: noon, said: "Spil noget 80’er 🎧", done: ["play: 80s"], answer: "Så er det 80’erne."),
            .init(at: noon + 60, said: "add an hour of soul", done: [], answer: nil),
            .init(at: noon + 120, said: "hello?", done: [], answer: nil)
        ])
        // Nobody wants the soul now. The model only reads that it never came.
        let words = try input(again, "play jazz")
        XCTAssertEqual(words.last, "play jazz")
        XCTAssertEqual(words.filter { $0.contains("Cut off before it was done.") }.count, 2)
        XCTAssertTrue(words.contains("Så er det 80’erne."))
    }

    func testTheNextRequestKnowsWhatHappenedButNotTheListsOfSongs() throws {
        let store = ConversationStore(file: file), pi = try PhonePi(in: store, tools: Self.tools)
        _ = try pi.ask("something for my dad", at: noon)
        _ = try pi.answer(calls([("search_catalog", #"{"query":"navy songs"}"#), ("perform", #"{"action":"play","value":"navy songs"}"#), ("perform", #"{"action":"block","value":42}"#)]))
        _ = try pi.result("1 In the Navy by Village People", isDone: false)
        guard case .model(let sent) = try pi.result("Ready.") else { return XCTFail("Forty-two is no name, so nothing may be blocked") }
        XCTAssertEqual(sent.map { $0["type"]?.text ?? "words" }, ["words", "reasoning"] + Array(repeating: "function_call", count: 3) + Array(repeating: "function_call_output", count: 3))
        XCTAssertEqual(sent[1]["encrypted_content"], "sealed thoughts")
        XCTAssertEqual(sent.compactMap { $0["output"]?.text }, ["1 In the Navy by Village People", "Ready.", PhonePi.refusal])
        _ = try pi.answer(says("Aye aye."))

        for word in ["Village People", "sealed thoughts"] { XCTAssertEqual(try files(with: word), [], word) }
        let next = try input(store).joined(separator: "\n")
        for word in ["something for my dad", "You did play: navy songs", "Aye aye."] { XCTAssertTrue(next.contains(word), word) }
        for word in ["Village People", "sealed", "block"] { XCTAssertFalse(next.contains(word), word) }
    }

    /// “Do you remember what I told you?” is answered while its own turn runs.
    func testLookingBackDoesNotDisturbTheRequestThatAsks() throws {
        let store = ConversationStore(file: file)
        try talk(store, "I grew up with soul", answer: "Lovely.")
        let pi = try PhonePi(in: store, tools: Self.tools)
        _ = try pi.ask("what did I tell you?", at: noon)
        _ = try pi.answer(perform("lookBack", "soul"))
        XCTAssertEqual(store.turns().first?.said, "I grew up with soul")
        _ = try pi.result("I grew up with soul")
        XCTAssertEqual(try pi.answer(says("You grew up with soul.")), .finished("You grew up with soul."))
        XCTAssertEqual(store.turns().map(\.answer), ["Lovely.", "You grew up with soul."])
    }

    /// The old request is still being stopped when the new one starts.
    func testOnlyTheNewestRequestWrites() throws {
        let store = ConversationStore(file: file), old = try PhonePi(in: store, tools: Self.tools), new = try PhonePi(in: store, tools: Self.tools)
        _ = try old.ask("play techno", at: noon)
        _ = try old.answer(perform("play", "techno"))
        _ = try new.ask("no, jazz", at: noon + 1)
        XCTAssertThrowsError(try old.result("Ready.")) { XCTAssertTrue($0 is CancellationError) }
        old.stop()
        _ = try new.answer(perform("play", "jazz"))
        _ = try new.result("Ready.")
        XCTAssertEqual(try new.answer(says("Jazz.")), .finished("Jazz."))
        XCTAssertEqual(store.turns(), [.init(at: noon, said: "play techno", done: [], answer: nil), .init(at: noon + 1, said: "no, jazz", done: ["play: jazz"], answer: "Jazz.")])
    }

    /// It was cancelled before it even began, and must not take the conversation away from the one that came after.
    func testACancelledRequestNeverStarts() async throws {
        let store = ConversationStore.inMemory(), new = try PhonePi(in: store, tools: Self.tools)
        _ = try new.ask("jazz", at: noon)
        let old = Task { [tools = Self.tools, noon] in
            while !Task.isCancelled { await Task.yield() }
            _ = try PhonePi(in: store, tools: tools).ask("techno", at: noon)
        }
        old.cancel()
        let result = await old.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertEqual(try new.answer(says("Jazz.")), .finished("Jazz."))
        XCTAssertEqual(store.turns().map(\.said), ["jazz"])
    }

    /// Real threads. Whoever loses hears that it was cut off, and nobody's words are lost or mixed up.
    func testRequestsFromSeveralThreadsNeverMixUp() throws {
        let store = ConversationStore(file: file), finished = OSAllocatedUnfairLock(initialState: Set<String>())
        DispatchQueue.concurrentPerform(iterations: 12) { number in
            do {
                try talk(store, "request \(number)", "play", "\(number)", answer: "answer \(number)")
                finished.withLock { _ = $0.insert("request \(number)") }
            } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
            _ = store.turns()
        }
        let turns = store.turns()
        XCTAssertEqual(Set(turns.map(\.said)), Set((0..<12).map { "request \($0)" }))
        XCTAssertEqual(Set(turns.filter { $0.answer != nil }.map(\.said)), finished.withLock { $0 })
        for turn in turns where turn.answer != nil {
            let number = turn.said.dropFirst("request ".count)
            XCTAssertEqual(turn.done, ["play: \(number)"])
            XCTAssertEqual(turn.answer, "answer \(number)")
        }
    }

    // MARK: - It's gone

    func testForgottenWordsAreInNoFile() throws {
        let store = ConversationStore(file: file)
        try talk(store, "play some disco", answer: "Disco it is.")
        try talk(store, "my ex was called Annabel")
        // The words can also be in what was done, in the answer, or in a call that was turned down.
        try talk(store, "save that", "remember", "I love Motown")
        try talk(store, "and who sang that?", answer: "That was Marvelettes.")
        let refused = try PhonePi(in: store, tools: Self.tools)
        _ = try refused.ask("and now?", at: noon)
        _ = try refused.answer(calls([("perform", #"{"action":"Northern","value":42}"#)]))
        _ = try refused.answer(says("Nothing."))
        // The one that says “forget that” has just ended and is still around.
        let pi = try talk(store, "forget Annabel", "forget", "Annabel")
        defer { withExtendedLifetime(pi) {} }
        XCTAssertFalse(try files(with: "Annabel").isEmpty, "Without it this test proves nothing")

        try store.keep { turn in
            ![turn.said, turn.answer ?? ""].contains { $0.contains("Annabel") || $0.contains("Marvelettes") } && !turn.done.contains { $0.contains("Motown") }
        }
        for word in ["Annabel", "Motown", "Marvelettes", "Northern"] { XCTAssertEqual(try files(with: word), [], word) }
        let left: [ConversationStore.Turn] = [.init(at: noon, said: "play some disco", done: ["play: some disco"], answer: "Disco it is."),
                                              .init(at: noon, said: "and now?", done: [], answer: "Nothing.")]
        XCTAssertEqual(store.turns(), left)
        XCTAssertEqual(ConversationStore(file: file).turns(), left)
        try talk(store, "and on we go")
        XCTAssertEqual(store.turns().count, 3)

        try store.deleteAll()
        XCTAssertEqual(store.turns(), [])
        XCTAssertEqual(try files(with: "disco"), [])
    }

    /// The app was killed while it wrote the file anew, so there are two.
    func testNothingIsWrittenWhenEverythingStays() throws {
        let store = ConversationStore(file: file)
        try talk(store, "one")
        func number() throws -> Int? { try FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as? Int }
        let before = try number()
        try store.keep { _ in true }
        XCTAssertEqual(try number(), before, "It's another file now")
    }

    func testAHalfWrittenFileDoesNotStay() throws {
        try talk(ConversationStore(file: file), "play some disco")
        try Data("Annabel".utf8).write(to: folder.appending(path: "conversation.sqlite.new"))
        XCTAssertEqual(ConversationStore(file: file).turns().count, 1)
        XCTAssertEqual(try files(with: "Annabel"), [])
    }

    func testInMemoryLeavesNoFile() throws {
        let store = ConversationStore.inMemory()
        try talk(store, "just between us")
        try talk(store, "and this")
        try store.keep { $0.said == "and this" }
        XCTAssertEqual(store.turns().map(\.said), ["and this"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }

    // MARK: - Trouble with the file

    func testADamagedFileStartsAnew() throws {
        let damages: [(String, (URL) throws -> Void)] = [
            ("no database", { try Data("this is no database, and long enough to look like one".utf8).write(to: $0) }),
            ("a torn page", {
                let handle = try FileHandle(forWritingTo: $0)
                for page in UInt64(2)...8 { try handle.seek(toOffset: page * 4096); try handle.write(contentsOf: Data(repeating: 0xAB, count: 4096)) }
                try handle.close()
            }),
            ("written by a newer Juju", { try JournalDatabase(path: $0.path).run("UPDATE durable_schema SET version = 99") })
        ]
        for (name, damage) in damages {
            try talk(ConversationStore(file: file), "before")
            try damage(file)
            let store = ConversationStore(file: file)
            try talk(store, "after")
            XCTAssertEqual(store.turns().map(\.said), ["after"], name)
            XCTAssertEqual(ConversationStore(file: file).turns().map(\.said), ["after"], name)
            try store.deleteAll()
        }
    }

    /// Before the first unlock nobody can read the file. It's locked then, and not damaged.
    func testALockedFileIsLeftAlone() throws {
        try talk(ConversationStore(file: file), "from yesterday")
        func lock(_ isLocked: Bool) throws { try FileManager.default.setAttributes([.posixPermissions: isLocked ? 0 : 0o600], ofItemAtPath: file.path) }
        try lock(true)
        let store = ConversationStore(file: file)
        try talk(store, "in the dark")
        XCTAssertEqual(store.turns().map(\.said), ["in the dark"])
        XCTAssertThrowsError(try store.keep { _ in false }, "It may not say that something's forgotten that is still there")
        try lock(false)
        XCTAssertEqual(store.turns().map(\.said), ["from yesterday"])
    }

    func testItWorksWithoutAPlaceForTheFile() throws {
        let store = ConversationStore(file: folder.appending(path: "nowhere/conversation.sqlite"))
        try talk(store, "hello")
        XCTAssertEqual(store.turns().map(\.said), ["hello"])
        try store.deleteAll()
        XCTAssertEqual(store.turns(), [])
    }

    // MARK: - After a long time

    func testThreeHundredTurnsStaySmallAndFast() throws {
        let many = (1...300).map { ConversationStore.Turn(at: noon + Double($0) * 600, said: "Request number \($0): spil noget, der passer til en lang køretur gennem regnen", done: ["play: road trip in the rain"], answer: "Number \($0) is on, for the long drive.") }
        try PiEngine(on: JournalDatabase(path: file.path)).write(many)
        let store = ConversationStore(file: file)
        XCTAssertEqual(store.turns(), many)

        let words = try input(store)
        XCTAssertLessThan(words.reduce(0) { $0 + $1.utf8.count } / 3, 12_000, "Three bytes a token is more than Danish needs")
        XCTAssertTrue(words.contains { $0.contains("Request number 300:") })
        XCTAssertGreaterThan(words.count, 200, "It should remember a lot")
        XCTAssertFalse(words.contains { $0.contains("Request number 1:") })

        // Time on the processor, because the tests share this Mac with others.
        func now() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1_000_000 }
        let memory = Self.footprint()
        var times: [Double] = []
        for _ in 1...12 {
            let start = now()
            try talk(store, "one more")
            times.append(now() - start)
        }
        let grown = Self.footprint() - memory, size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        print("a turn after 300 others: best \(times.min()!) ms, worst \(times.max()!) ms, memory +\(grown) MB, file \(size / 1024) KB")
        XCTAssertLessThan(times.min()!, 100, "milliseconds")
        XCTAssertLessThan(grown, 60, "Every request should give its engine back")
    }

    /// In megabytes, as iOS counts them.
    private static func footprint() -> Int {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return status == KERN_SUCCESS ? Int(info.phys_footprint) / 1_048_576 : 0
    }
}
