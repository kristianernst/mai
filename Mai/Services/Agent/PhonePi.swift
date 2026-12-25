import Foundation
import JavaScriptCore

/// One isolated Pi agent loop per listener request. Swift owns the account,
/// network, catalogue and queue. Pi can only ask Swift for one step at a time.
final class PhonePi {
    enum Step: Equatable {
        case model([JSON], rejected: Bool)
        case tool(OpenAIResponses.Call)
        case finished
    }

    private let context: JSContext

    init() throws {
        guard let context = JSContext(), let url = Bundle.main.url(forResource: "PhonePi", withExtension: "txt") else {
            throw ChatGPTProblem.unexpected
        }
        self.context = context
        context.evaluateScript(try String(contentsOf: url, encoding: .utf8))
        guard context.exception == nil else { throw ChatGPTProblem.unexpected }
    }

    func reply(_ calls: [OpenAIResponses.Call]) throws -> Step {
        try send(.array(calls.map { ["type": "toolCall", "id": .string($0.id), "name": .string($0.name), "arguments": $0.arguments] }))
    }

    /// Calls to JSContext drain promise jobs before returning. Nothing in JS
    /// waits on a timer or the network. A missing next step aborts the draft.
    func send(_ value: JSON) throws -> Step {
        try Task.checkCancellation()
        let json = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
        _ = context.objectForKeyedSubscript("send")?.call(withArguments: [json])
        guard context.exception == nil,
              let next = context.objectForKeyedSubscript("read")?.call(withArguments: []),
              next.isString, let data = next.toString() else { throw ChatGPTProblem.unexpected }
        let event = try JSON(parsing: data)
        if let model = event["model"] {
            let results: [JSON] = try model.list.map { item in
                guard let id = item["id"], let text = item["text"] else { throw ChatGPTProblem.unexpected }
                return ["type": "function_call_output", "call_id": id, "output": text]
            }
            return .model(results, rejected: model.list.contains { $0["error"] == true })
        }
        if let name = event["tool"]?.text, let id = event["id"]?.text, let args = event["args"] {
            return .tool(.init(id: id, name: name, arguments: args))
        }
        if event["done"] == true { return .finished }
        throw ChatGPTProblem.unexpected
    }
}
