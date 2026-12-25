import Foundation
import JavaScriptCore
import SQLite3

/// One request, carried out by Pi inside the conversation. Swift owns the account, the network, the catalogue and the
/// queue. Pi checks the calls, puts them in order and writes down what was said and done.
final class PhonePi {
    enum Step: Equatable {
        /// Ask the model this: the conversation so far and this request, ready as `input` for the Responses API.
        case model([JSON])
        case tool(OpenAIResponses.Call)
        /// Done. The model's words for the listener, which can be empty.
        case finished(String)
    }

    /// Never says what was wrong with the arguments, because that would quote them.
    static let refusal = "That call needs other arguments."

    private let conversation: ConversationStore
    private let tools: [JSON]
    private var engine: PiEngine?
    /// What the model gets next. The songs it looked up and its sealed reasoning are only here and never in the file.
    private var input: [JSON] = []
    private var reply = OpenAIResponses.Reply(items: [])
    private var results: [String: String] = [:]
    private var running: OpenAIResponses.Call?

    init(in conversation: ConversationStore, tools: [JSON]) throws {
        self.conversation = conversation
        self.tools = tools
    }

    func ask(_ said: String, at date: Date) throws -> Step {
        try conversation.lock.withLock {
            // A request that's already over must not take the conversation away from the one after it.
            try Task.checkCancellation()
            let (engine, before) = try conversation.open(for: self, tools: tools)
            self.engine = engine
            input = Self.remembered(before) + [["role": "user", "content": .string(said)]]
            return try next("ask", ["said": .string(said), "at": .number(date.timeIntervalSinceReferenceDate)])
        }
    }

    func answer(_ reply: OpenAIResponses.Reply) throws -> Step {
        self.reply = reply
        results = [:]
        input += reply.items
        return try next("go", ["calls": .array(reply.calls.map { ["id": .string($0.id), "name": .string($0.name), "arguments": $0.arguments] }),
                               "answer": .string(reply.text)])
    }

    /// Only this request sees the text. What the model did stays in the conversation, unless nothing came of it.
    func result(_ text: String, isDone: Bool = true) throws -> Step {
        guard let running else { throw ChatGPTProblem.unexpected }
        results[running.id] = text
        return try next("go", isDone ? ["done": .string(Self.line(for: running))] : [:])
    }

    /// They went on to something else, or the connection broke. Their words stay, and next time the model reads that it was cut off.
    func stop() {
        // The file is as if the app had been killed here, and the next request deals with that.
        conversation.lock.withLock { engine = nil }
    }

    private func next(_ function: String, _ value: JSON) throws -> Step {
        try conversation.lock.withLock {
            do {
                try Task.checkCancellation()
                // Without an engine a newer request has the conversation.
                guard let engine else { throw CancellationError() }
                let event = try engine.run(function, value)
                if event["model"] == true {
                    input += reply.calls.map { ["type": "function_call_output", "call_id": .string($0.id), "output": .string(results[$0.id] ?? Self.refusal)] }
                    return .model(input)
                }
                if let id = event["tool"]?.text, let call = reply.calls.first(where: { $0.id == id }) {
                    running = call
                    return .tool(call)
                }
                guard event["done"] == true else { throw ChatGPTProblem.unexpected }
                stop()
                return .finished(reply.text)
            } catch {
                stop()
                throw error
            }
        }
    }

    // MARK: - What was said before

    /// About 12,000 tokens. The oldest go first.
    private static let limit = 48_000

    private static func remembered(_ turns: [ConversationStore.Turn]) -> [JSON] {
        var items: [[JSON]] = [], size = 0
        for turn in turns.reversed() {
            let item = self.items(turn)
            size += (try? JSONEncoder().encode(item).count) ?? limit
            guard size < limit else { break }
            items.append(item)
        }
        return Array(items.reversed().joined())
    }

    /// When it was, what they said, what was done and what it answered. Only the listener's side has notes, or the model
    /// would start to say them, too.
    private static func items(_ turn: ConversationStore.Turn) -> [JSON] {
        let time = turn.at.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute().locale(Locale(identifier: "en_GB")))
        let note = turn.answer == nil ? "Cut off before it was done." : turn.done.isEmpty ? "" : "You did \(turn.done.joined(separator: "; "))"
        let said: JSON = ["role": "user", "content": .string("[\(time)]\n\(turn.said)" + (note.isEmpty ? "" : "\n[\(note)]"))]
        guard let answer = turn.answer, !answer.isEmpty else { return [said] }
        return [said, ["role": "assistant", "content": .string(answer)]]
    }

    /// “remember: I love soul”. In a list of songs a number means nothing after its request.
    private static func line(for call: OpenAIResponses.Call) -> String {
        func words(_ value: JSON) -> [String] {
            switch value {
            case .string(let text): text.isEmpty ? [] : [text]
            case .number(let number): [number.formatted(.number.grouping(.never).locale(Locale(identifier: "en_GB")))]
            case .bool(let flag): ["\(flag)"]
            case .array(let values): Array(values.flatMap(words).filter { Int($0) == nil }.prefix(5))
            case .null, .object: []
            }
        }
        var parts: [String] = []
        if case .object(let arguments) = call.arguments { parts = arguments.sorted { $0.key < $1.key }.flatMap { words($0.value) } }
        // “perform” says nothing its action doesn't.
        let name = call.name == "perform" && !parts.isEmpty ? parts.removeFirst() : call.name
        return parts.isEmpty ? name : "\(name): \(parts.joined(separator: ", "))"
    }
}

/// Pi Durable in JavaScriptCore, on one database. It has no network, no timers and no account, and only does something
/// while Swift waits for it.
final class PiEngine {
    /// The database is whole, and Pi can't make sense of what's in it.
    struct Unreadable: Error {}

    private let context: JSContext
    private let database: JournalDatabase
    private var failure: (any Error)?

    init(on database: JournalDatabase, tools: [JSON] = []) throws {
        guard let context = JSContext(), let url = Bundle.main.url(forResource: "PhonePi", withExtension: "txt") else { throw ChatGPTProblem.unexpected }
        self.context = context
        self.database = database
        let query: @convention(block) (String, [Any]) -> [[String: Any]] = { [weak self] in self?.query($0, $1) ?? [] }
        let random: @convention(block) (Int) -> [UInt8] = { count in (0..<count).map { _ in .random(in: 0...255) } }
        let failed: @convention(block) (String) -> Void = { OpenAIResponses.log.error("Pi: \($0, privacy: .private)") }
        let script = try String(contentsOf: url, encoding: .utf8)
        autoreleasepool {
            for (name, function) in ["query": query as Any, "random": random, "failed": failed] {
                context.setObject(function, forKeyedSubscript: name as NSString)
            }
            _ = context.evaluateScript(script)
        }
        guard context.exception == nil else { throw ChatGPTProblem.unexpected }
        _ = try run("open", .array(tools))
    }

    func write(_ turns: [ConversationStore.Turn]) throws {
        _ = try run("write", .array(turns.map { turn in
            ["said": .string(turn.said), "at": .number(turn.at.timeIntervalSinceReferenceDate),
             "done": .array(turn.done.map { .string($0) }), "answer": turn.answer.map { .string($0) } ?? .null]
        }))
    }

    /// A call into JSContext carries out every promise before it returns. Without an event at the end something went
    /// wrong, and nothing of it is stored.
    func run(_ function: String, _ value: JSON) throws -> JSON {
        var event = JSON.null
        try database.transaction {
            try autoreleasepool {
                let json = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
                context.objectForKeyedSubscript(function)?.call(withArguments: [json])
                while context.objectForKeyedSubscript("later")?.call(withArguments: [])?.toBool() == true {}
                if let failure { throw failure }
                guard context.exception == nil, let read = context.objectForKeyedSubscript("read")?.call(withArguments: []),
                      read.isString, let text = read.toString() else { throw ChatGPTProblem.unexpected }
                event = try JSON(parsing: text)
            }
            if event["unreadable"] == true { throw Unreadable() }
        }
        return event
    }

    private func query(_ sql: String, _ values: [Any]) -> [[String: Any]] {
        do {
            var rows: [[String: Any]] = []
            try database.rows(sql, values.map { ($0 as? String).map { .text($0) } ?? ($0 as? Double).map { .number($0) } ?? .null }) { row in
                rows.append(Dictionary(uniqueKeysWithValues: (0..<sqlite3_column_count(row)).map { column in
                    let value: Any = switch sqlite3_column_type(row, column) {
                    case SQLITE_INTEGER, SQLITE_FLOAT: sqlite3_column_double(row, column)
                    case SQLITE_NULL: NSNull()
                    default: String(cString: sqlite3_column_text(row, column))
                    }
                    return (String(cString: sqlite3_column_name(row, column)), value)
                }))
            }
            return rows
        } catch {
            failure = error
            JSContext.current()?.exception = JSValue(newErrorFromMessage: "The database failed", in: .current())
            return []
        }
    }
}
