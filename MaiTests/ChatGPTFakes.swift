import CryptoKit
import Foundation
import Security
@testable import Mai

/// A small OpenAI: the sign-in page, tokens, keys, models and streamed answers.
/// It refuses whatever the real one would refuse, so a wrong request fails the test.
final class FakeOpenAI: @unchecked Sendable {
    static let shared = FakeOpenAI()
    struct Seen: Sendable { let path: String; let fields: [String: String]; let body: JSON?; let token: String? }
    enum Reply: Sendable {
        case says(String, sources: [(String, String)] = [])
        case calls([(name: String, arguments: String)])
        case refuses(Int, String)
        /// The stream opens and then ends with this event, or with nothing.
        case breaks(String?)
    }

    private let lock = NSLock()
    nonisolated(unsafe) private static let key: SecKey = SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048] as CFDictionary, nil)!
    nonisolated(unsafe) private static let stranger: SecKey = SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048] as CFDictionary, nil)!
    static let issuer = "https://auth.openai.com"

    private var requests: [Seen] = []
    private var replies: [Reply] = []
    private var page: [String: String] = [:]
    private var refresh = "", count = 0
    // What a test can change.
    var scope = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"
    var pageAnswer: [String: String]?
    var claims: [String: Any] = [:]
    var signsWithAnotherKey = false, algorithm = "RS256"
    var lifetime = 3600
    var renewal: (Int, String)?
    var revocation = 200
    /// How long a token takes to arrive.
    var delay = 0.0
    var models: [(String, String)] = [("gpt-6.2-sol", "list"), ("gpt-hidden-terra", "hide"), ("gpt-6-luna", "list"), ("gpt-6.1-terra", "list")]

    static func start(_ replies: [Reply] = []) -> FakeOpenAI {
        let fake = shared
        fake.lock.withLock {
            (fake.requests, fake.replies, fake.page, fake.refresh, fake.count) = ([], replies, [:], "", 0)
            fake.scope = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"
            (fake.pageAnswer, fake.claims, fake.signsWithAnotherKey, fake.algorithm, fake.lifetime) = (nil, [:], false, "RS256", 3600)
            (fake.renewal, fake.revocation, fake.delay) = (nil, 200, 0)
            fake.models = [("gpt-6.2-sol", "list"), ("gpt-hidden-terra", "hide"), ("gpt-6-luna", "list"), ("gpt-6.1-terra", "list")]
        }
        return fake
    }

    func seen(_ path: String) -> [Seen] { lock.withLock { requests.filter { $0.path.hasSuffix(path) } } }
    func answer(_ more: [Reply]) { lock.withLock { replies = more } }

    var session: URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Wire.self]
        return URLSession(configuration: config)
    }

    /// Stands in for the browser: reads the address, then comes back to the app's own listener.
    @MainActor
    func browse(_ url: URL, _ callback: LoopbackCallback) async throws {
        let fields = Self.fields(url.query() ?? "")
        lock.withLock { requests.append(Seen(path: url.path(), fields: fields, body: nil, token: nil)); page = fields }
        let known = fields["client_id"] == "dynamic_agent_client" ? "oaiapp_\(lock.withLock { requests.count })" : fields["client_id"]!
        var answer = pageAnswer ?? ["code": "the-code", "client_id": known, "scope": scope]
        answer["state"] = answer["state"] ?? fields["state"]
        lock.withLock { page["issued"] = answer["client_id"] ?? known }
        var back = URLComponents(string: fields["redirect_uri"]!)!
        back.queryItems = answer.map { URLQueryItem(name: $0, value: $1) }
        let (_, response) = try await URLSession(configuration: .ephemeral, delegate: Stay(), delegateQueue: nil).data(from: back.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 302 else { throw CancellationError() }
    }

    private final class Stay: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    // MARK: - Answers

    fileprivate func respond(to request: URLRequest, body: Data) -> (Int, Data) {
        lock.withLock {
            let path = request.url!.path(), text = String(decoding: body, as: UTF8.self)
            let token = request.value(forHTTPHeaderField: "Authorization")?.replacing("Bearer ", with: "")
            let isForm = request.value(forHTTPHeaderField: "Content-Type")?.contains("form") == true
            let fields = isForm ? Self.fields(text) : [:]
            requests.append(Seen(path: path, fields: fields, body: try? JSON(parsing: text), token: token))
            switch path {
            case "/.well-known/openid-configuration":
                return ok(["issuer": Self.issuer, "jwks_uri": Self.issuer + "/.well-known/jwks.json", "revocation_endpoint": Self.issuer + "/api/accounts/oauth/revoke"])
            case "/.well-known/jwks.json": return ok(["keys": [Self.jwk]])
            case "/api/accounts/oauth/revoke": return (revocation, Data())
            case "/api/accounts/oauth/token": return tokens(fields)
            case "/v1/models":
                return ok(["models": models.map { ["slug": $0.0, "display_name": $0.0, "visibility": $0.1] }])
            case "/v1/responses": return stream(try? JSON(parsing: text))
            default: return (404, Data())
            }
        }
    }

    private func tokens(_ fields: [String: String]) -> (Int, Data) {
        guard fields["resource"] == "https://api.openai.com/v1", fields["client_id"] != "dynamic_agent_client" else { return fail(400, "invalid_request") }
        if fields["grant_type"] == "refresh_token" {
            if let renewal { return fail(renewal.0, renewal.1) }
            guard fields["refresh_token"] == refresh else { return fail(400, "refresh_token_reused") }
        } else {
            let challenge = Data(SHA256.hash(data: Data((fields["code_verifier"] ?? "").utf8))).base64URL
            guard fields["code"] == "the-code", challenge == page["code_challenge"], page["code_challenge_method"] == "S256",
                  fields["redirect_uri"] == page["redirect_uri"], fields["client_id"] == page["issued"] else { return fail(400, "invalid_grant") }
        }
        count += 1
        refresh = "refresh-\(count)"
        return ok(["access_token": "access-\(count)", "refresh_token": refresh, "id_token": idToken(for: fields["client_id"]!), "token_type": "Bearer",
                   "expires_in": lifetime, "scope": scope])
    }

    private func idToken(for client: String) -> String {
        var all: [String: Any] = ["iss": Self.issuer, "aud": client, "sub": "user-1", "exp": Int(Date().timeIntervalSince1970) + 600,
                                  "nonce": page["nonce"] ?? "", "name": "Robin Example", "email": "robin@example.com"]
        all.merge(claims) { $1 }
        func part(_ value: [String: Any]) -> String { try! JSONSerialization.data(withJSONObject: value).base64URL }
        let content = part(["alg": algorithm, "kid": "one"]) + "." + part(all)
        let signature = SecKeyCreateSignature(signsWithAnotherKey ? Self.stranger : Self.key, .rsaSignatureMessagePKCS1v15SHA256, Data(content.utf8) as CFData, nil)! as Data
        return content + "." + signature.base64URL
    }

    /// Takes the two numbers back out of the DER that Security gives.
    private static let jwk: [String: String] = {
        let der = [UInt8](SecKeyCopyExternalRepresentation(SecKeyCopyPublicKey(key)!, nil)! as Data)
        // 30 82 LL LL 02 82 LL LL 00 <256 bytes> 02 03 01 00 01
        return ["kty": "RSA", "kid": "one", "alg": "RS256", "use": "sig", "n": Data(der[9..<265]).base64URL, "e": Data(der.suffix(3)).base64URL]
    }()

    private static let forbidden = ["background", "conversation", "max_output_tokens", "max_tool_calls", "metadata", "moderation", "multi_agent", "prompt",
                                    "prompt_cache_retention", "safety_identifier", "temperature", "top_logprobs", "top_p", "truncation", "user", "previous_response_id"]

    private func stream(_ body: JSON?) -> (Int, Data) {
        guard let body, body["store"]?.bool == false, body["stream"]?.bool == true, !(body["input"]?.list ?? []).isEmpty,
              Self.forbidden.allSatisfy({ body[$0] == nil }),
              (body["tools"]?.list ?? []).allSatisfy({ ["namespace", "web_search"].contains($0["type"]?.text) }),
              (body["input"]?.list ?? []).allSatisfy({ $0["role"]?.text != "system" })
        else { return fail(400, "subscription_sharing_unsupported_capability") }
        guard !replies.isEmpty else { return fail(500, "nothing_left_to_say") }
        func events(_ list: [[String: Any]]) -> Data {
            Data(list.map { "event: \($0["type"]!)\ndata: \(String(decoding: try! JSONSerialization.data(withJSONObject: $0), as: UTF8.self))\n\n" }.joined().utf8)
        }
        func done(_ items: [[String: Any]]) -> (Int, Data) {
            (200, events([["type": "response.created"]] + items.map { ["type": "response.output_item.done", "item": $0] } + [["type": "response.completed", "response": ["status": "completed"]]]))
        }
        let thought: [String: Any] = ["type": "reasoning", "id": "rs_1", "encrypted_content": "sealed", "summary": []]
        switch replies.removeFirst() {
        case .says(let text, let sources):
            return done([thought, ["type": "message", "role": "assistant", "content": [["type": "output_text", "text": text, "annotations": sources.map {
                ["type": "url_citation", "url": $0.0, "title": $0.1, "start_index": 0, "end_index": 1]
            }]]]])
        case .calls(let calls):
            return done([thought] + calls.enumerated().map {
                ["type": "function_call", "call_id": "call_\($0.offset)", "namespace": "music", "name": $0.element.name, "arguments": $0.element.arguments]
            })
        case .refuses(let status, let body): return (status, Data(body.utf8))
        case .breaks(let last):
            let start = events([["type": "response.created"], ["type": "response.output_text.delta", "delta": "It’s"]])
            return (200, start + Data((last.map { "data: \($0)\n\n" } ?? "").utf8))
        }
    }

    private func ok(_ value: [String: Any]) -> (Int, Data) { (200, try! JSONSerialization.data(withJSONObject: value)) }
    private func fail(_ status: Int, _ code: String) -> (Int, Data) { (status, Data(#"{"error":"\#(code)"}"#.utf8)) }

    static func fields(_ form: String) -> [String: String] {
        var parts = URLComponents()
        parts.percentEncodedQuery = form
        return Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { $1 }
    }

    private final class Wire: URLProtocol, @unchecked Sendable {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            var body = request.httpBody ?? Data()
            if let stream = request.httpBodyStream {
                stream.open()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while case let size = stream.read(&buffer, maxLength: buffer.count), size > 0 { body.append(contentsOf: buffer[..<size]) }
                stream.close()
            }
            let (status, data) = FakeOpenAI.shared.respond(to: request, body: body)
            if FakeOpenAI.shared.delay > 0, request.url!.path().hasSuffix("/token") { Thread.sleep(forTimeInterval: FakeOpenAI.shared.delay) }
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["x-request-id": "req_1"])!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }
}

@MainActor
extension ChatGPTAccount {
    /// An account at the fake OpenAI, with nothing saved yet unless `secrets` says otherwise.
    static func fake(_ openAI: FakeOpenAI, secrets: any SecretStore = InMemorySecretStore(), defaults: UserDefaults? = nil) -> ChatGPTAccount {
        ChatGPTAccount(secrets: secrets, defaults: defaults ?? UserDefaults(suiteName: "mai.chatgpt.\(UUID().uuidString)")!,
                       session: openAI.session, servers: .init(), openPage: { try await openAI.browse($0, $1) })
    }
}
