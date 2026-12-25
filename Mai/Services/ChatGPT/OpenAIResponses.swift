import Foundation
import os

/// Loose JSON, for building requests and for handing items back exactly as they came.
enum JSON: Codable, Equatable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([JSON]), object([String: JSON])

    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        self = if value.decodeNil() { .null }
            else if let bool = try? value.decode(Bool.self) { .bool(bool) }
            else if let number = try? value.decode(Double.self) { .number(number) }
            else if let string = try? value.decode(String.self) { .string(string) }
            else if let array = try? value.decode([JSON].self) { .array(array) }
            else { .object(try value.decode([String: JSON].self)) }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    init(parsing text: String) throws { self = try JSONDecoder().decode(JSON.self, from: Data(text.utf8)) }

    subscript(key: String) -> JSON? { if case .object(let fields) = self { fields[key] } else { nil } }
    var text: String? { if case .string(let value) = self { value } else { nil } }
    var int: Int? { if case .number(let value) = self { Int(exactly: value.rounded()) } else { nil } }
    var bool: Bool? { if case .bool(let value) = self { value } else { nil } }
    var list: [JSON] { if case .array(let items) = self { items } else { [] } }
}

extension JSON: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    init(stringLiteral value: String) { self = .string(value) }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(arrayLiteral elements: JSON...) { self = .array(elements) }
    init(dictionaryLiteral elements: (String, JSON)...) { self = .object(Dictionary(elements) { $1 }) }
}

/// A page an answer leans on.
struct WebSource: Hashable, Sendable {
    let title: String
    let url: URL
    /// “pitchfork.com”
    var site: String { (url.host() ?? title).replacing(/^www\./, with: "") }
}

/// Why OpenAI didn't answer. Only what helps to find the cause: never the question or a token.
struct OpenAIFailure: Error, Equatable {
    var status: Int?
    var code: String?
    var param: String?

    init(status: Int?, code: String? = nil, param: String? = nil) {
        self.status = status
        self.code = code
        self.param = param
    }

    /// Errors come as `{"error": {"code": …}}`, `{"error": "invalid_grant"}` or `{"detail": …}`.
    init(status: Int?, body: JSON?) {
        let error = body?["error"]
        self.init(status: status, code: error?["code"]?.text ?? error?.text ?? body?["code"]?.text, param: error?["param"]?.text ?? body?["param"]?.text)
    }
}

/// OpenAI's Responses API, the same for an API key and a ChatGPT plan.
struct OpenAIResponses: Sendable {
    struct Call: Equatable, Sendable {
        let id: String
        let name: String
        let arguments: JSON
    }

    struct Reply: Equatable, Sendable {
        /// Everything the model did. The next request has to repeat it, since nothing is stored at OpenAI.
        let items: [JSON]

        var calls: [Call] {
            items.filter { $0["type"]?.text == "function_call" }.map {
                Call(id: $0["call_id"]?.text ?? "", name: $0["name"]?.text ?? "",
                     arguments: (try? JSON(parsing: $0["arguments"]?.text ?? "")) ?? [:])
            }
        }

        /// Models can think out loud before the message that counts, which is the last one.
        private var parts: [JSON] { items.last { $0["type"]?.text == "message" }?["content"]?.list ?? [] }
        var text: String { parts.compactMap { $0["text"]?.text ?? $0["refusal"]?.text }.joined() }

        var sources: [WebSource] {
            var seen = Set<String>()
            return parts.flatMap { $0["annotations"]?.list ?? [] }.compactMap { note in
                guard note["type"]?.text == "url_citation", let url = note["url"]?.text.flatMap(URL.init(string:)),
                      url.scheme == "https" || url.scheme == "http" else { return nil }
                let source = WebSource(title: note["title"]?.text ?? "", url: url)
                return seen.insert(source.site).inserted ? source : nil
            }
        }
    }

    static let log = Logger(subsystem: "com.mai.agent", category: "OpenAI")
    var session = URLSession.shared
    var url = URL(string: "https://api.openai.com/v1/responses")!

    func send(_ body: [String: JSON], token: String) async throws -> Reply {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(body.merging(["store": false, "stream": true]) { $1 })

        let start = ContinuousClock.now
        let (bytes, response) = try await session.bytes(for: request)
        let http = response as? HTTPURLResponse
        let id = http?.value(forHTTPHeaderField: "x-request-id") ?? "none"
        func failure(_ status: Int?, _ body: JSON?) -> OpenAIFailure {
            let failure = OpenAIFailure(status: status, body: body)
            Self.log.error("refused status=\(status ?? 0) code=\(failure.code ?? "none", privacy: .public) param=\(failure.param ?? "none", privacy: .public) request=\(id, privacy: .public)")
            return failure
        }
        guard http?.statusCode == 200 else {
            var text = ""
            for try await line in bytes.lines where text.count < 16_384 { text += line }
            throw failure(http?.statusCode, try? JSON(parsing: text))
        }

        var items: [JSON] = []
        for try await line in bytes.lines where line.hasPrefix("data:") {
            guard let event = try? JSON(parsing: String(line.dropFirst(5))) else { continue }
            switch event["type"]?.text {
            case "response.output_item.done":
                if let item = event["item"] { items.append(item) }
            case "response.completed":
                Self.log.info("answered model=\(body["model"]?.text ?? "", privacy: .public) after=\(start.duration(to: .now) / .seconds(1), format: .fixed(precision: 2))s request=\(id, privacy: .public)")
                return Reply(items: items.isEmpty ? event["response"]?["output"]?.list ?? [] : items)
            case "response.failed": throw failure(nil, event["response"])
            case "response.incomplete": throw failure(nil, ["code": "incomplete"])
            case "error": throw failure(nil, event)
            default: break
            }
        }
        // Without its last event an answer isn't an answer.
        throw URLError(.networkConnectionLost)
    }
}
