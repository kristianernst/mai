import Foundation
import NaturalLanguage
import Observation

/// What can go wrong with ChatGPT, in words that say what to do about it. Juju says them out loud too.
enum ChatGPTProblem: LocalizedError, Equatable, Sendable {
    case refused, planOff, rejected, signedOut, notEligible, limitReached, restricted, busy, offline, notRevoked, unexpected

    var errorDescription: String? {
        switch self {
        case .refused: "Nothing was connected, because access was turned down at ChatGPT."
        case .planOff: "You’re signed in, but Juju isn’t allowed to use your plan yet."
        case .rejected: "ChatGPT didn’t accept this sign-in. Continue with ChatGPT to renew it."
        case .signedOut: "ChatGPT signed you out. Sign in again to use your plan."
        case .notEligible: "Your ChatGPT plan or workspace doesn’t allow this."
        case .limitReached: "You’ve reached a usage limit. ChatGPT’s settings show which one."
        case .restricted: "ChatGPT turned this down. It may not be available where you are."
        case .busy: "ChatGPT can’t answer right now. Try again in a moment."
        case .offline: "I can’t reach ChatGPT. Check your connection and try again."
        case .notRevoked: "You’re signed out on this iPhone, but ChatGPT didn’t confirm it. You can also disconnect Juju in ChatGPT’s settings."
        case .unexpected: "ChatGPT didn’t answer as expected. Try again in a moment."
        }
    }

    /// Problems that only a new permission can solve.
    var needsPermission: Bool { self == .planOff || self == .rejected }

    /// How long to leave ChatGPT alone. Nobody says when a limit ends, so this doesn't guess either.
    fileprivate var pause: TimeInterval {
        switch self {
        case .notEligible, .restricted, .planOff, .rejected: .infinity
        case .limitReached: 10 * 60
        default: 0
        }
    }

    init(_ error: any Error) {
        switch error {
        case let problem as ChatGPTProblem: self = problem
        case let failure as OpenAIFailure: self.init(failure)
        case is URLError: self = .offline
        default: self = .unexpected
        }
    }

    /// https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery
    private init(_ failure: OpenAIFailure) {
        self = switch (failure.code, failure.status ?? 0) {
        case ("subscription_sharing_user_not_eligible", _): .notEligible
        case ("subscription_sharing_usage_limit_exceeded", _): .limitReached
        case ("subscription_sharing_usage_unavailable", _), ("subscription_sharing_user_unavailable", _): .busy
        case ("chatpass_v2_scope_not_authorized", _), ("chatpass_v2_invalid_authorization_context", _): .rejected
        case ("subscription_sharing_route_not_supported", _): .unexpected
        case (_, 401): .rejected
        case (_, 403): .restricted
        case (_, 429), (_, 500...): .busy
        default: .unexpected
        }
    }
}

/// Keeps the sign-in in this iPhone's Keychain. It never moves to a backup or another device.
struct ChatGPTVault: SecretStore {
    private func item(_ key: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.mai.agent.chatgpt", kSecAttrAccount: key]
    }

    func save(_ value: String, for key: String) {
        let content = [kSecValueData: Data(value.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly] as [CFString: Any]
        if SecItemUpdate(item(key) as CFDictionary, content as CFDictionary) == errSecItemNotFound {
            SecItemAdd(item(key).merging(content) { $1 } as CFDictionary, nil)
        }
    }

    func load(for key: String) -> String {
        var result: AnyObject?
        SecItemCopyMatching(item(key).merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
        return (result as? Data).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    func delete(for key: String) { SecItemDelete(item(key) as CFDictionary) }
}

/// The listener's ChatGPT account, from signing in to forgetting it, and the one way to ask it something.
@MainActor
@Observable
final class ChatGPTAccount {
    enum Stage: Equatable { case signedOut, signingIn, signedIn }

    /// What ChatGPT said last and the pages it named, for the line below the words.
    struct Answer: Equatable, Sendable {
        let text: String
        let sources: [WebSource]

        /// Juju's voice only speaks English. Other answers are for reading.
        var isEnglish: Bool {
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(text)
            // A name like “Lima.” could be anything, so it can be English, too. “Det husker jeg.” can't.
            let guesses = recognizer.languageHypotheses(withMaximum: 40)
            return guesses.isEmpty || guesses[.english, default: 0] > 0.005
        }
    }

    /// Everything that goes when someone signs out.
    private struct Record: Codable {
        var client: String
        var subject: String
        var name: String
        var email: String
        var idToken: String
        var accessToken: String
        var refreshToken: String
        var expiry: Date
        var mayUsePlan: Bool
        /// The account's own models, the best one for a quick answer first.
        var models: [String] = []
    }

    static let usage = URL(string: "https://chatgpt.com/settings/usage")!

    private(set) var stage = Stage.signedOut
    private(set) var problem: ChatGPTProblem?
    private(set) var answer: Answer?
    /// OpenAI asks for one short confirmation, after the first sign-in only.
    var showsWelcome = false
    /// Called when somebody signs out, or signs in as another person. A sign-in that expires isn't that.
    @ObservationIgnored var onLeave: (() -> Void)?

    private var record: Record?
    private var pausedUntil = Date.distantPast
    private var renewal: Task<String, any Error>?
    /// Some workspaces don't allow web search.
    private var maySearch = true
    /// Some models can't be told to.
    private var thinksBriefly = true
    /// Models come and go, so the list is read again once after every start.
    private var knowsModels = false

    private let secrets: any SecretStore
    private let defaults: UserDefaults
    private let openAI: ChatGPTSignIn
    private let responses: OpenAIResponses
    private let openPage: @MainActor (URL, LoopbackCallback) async throws -> Void

    var name: String { record.map { $0.name.isEmpty ? $0.email : $0.name } ?? "" }
    var email: String { record?.email ?? "" }
    /// Someone signed in here before, so the next sign-in continues with that account.
    var isKnown: Bool { !secrets.load(for: "client").isEmpty }

    init(secrets: any SecretStore = ChatGPTVault(), defaults: UserDefaults = .standard, session: URLSession = .shared,
         servers: ChatGPTSignIn.Servers? = nil, openPage: (@MainActor (URL, LoopbackCallback) async throws -> Void)? = nil) {
        let servers = servers ?? Self.servers
        self.secrets = secrets
        self.defaults = defaults
        openAI = ChatGPTSignIn(servers: servers, session: session)
        responses = OpenAIResponses(session: session, url: URL(string: servers.api + "/responses")!)
        let page = ChatGPTPage()
        self.openPage = openPage ?? { try await page.open($0, callback: $1) }
        // The Keychain outlives the app. Whoever deleted Juju meant the sign-in too.
        if !defaults.bool(forKey: "mai.chatGPT") { forget(); secrets.delete(for: "subject") }
        record = try? JSONDecoder().decode(Record.self, from: Data(secrets.load(for: "record").utf8))
        if let record {
            stage = .signedIn
            if !record.mayUsePlan { note(.planOff) }
        }
        #if DEBUG
        stub()
        #endif
    }

    // MARK: - Signing in and out

    /// - Parameter fresh: Leaves the account that was used here before, so another one can sign in.
    func signIn(fresh: Bool = false) async {
        guard stage != .signingIn else { return }
        let current = record, before = (stage, problem)
        let client = fresh ? "" : secrets.load(for: "client")
        problem = nil
        stage = .signingIn
        do {
            let new = try await authorize(client: client.isEmpty ? nil : client, current: current)
            // After an expired sign-in anybody can continue. Nobody gets what somebody else talked about.
            if ![new.subject, ""].contains(secrets.load(for: "subject")) { onLeave?() }
            record = new
            save()
            defaults.set(true, forKey: "mai.chatGPT")
            defaults.set(true, forKey: AppSettings.sharing)
            stage = .signedIn
            pausedUntil = .distantPast
            maySearch = true
            guard new.mayUsePlan else { return note(.planOff) }
            if !defaults.bool(forKey: "mai.chatGPTWelcomed") {
                defaults.set(true, forKey: "mai.chatGPTWelcomed")
                showsWelcome = true
            }
            // The first question shouldn't have to wait for this.
            _ = try? await findModels()
        } catch is CancellationError {
            // They closed the page. That needs no comment.
            (stage, problem) = before
        } catch {
            stage = current == nil ? .signedOut : .signedIn
            note(ChatGPTProblem(error))
            // A registration that no longer works shouldn't be in the way of a new one.
            if problem == .unexpected, current == nil { secrets.delete(for: "client") }
        }
    }

    private func authorize(client: String?, current: Record?) async throws -> Record {
        let attempt = ChatGPTSignIn.Attempt()
        let callback = LoopbackCallback(state: attempt.state)
        try await callback.open()
        defer { callback.close() }
        let page = openAI.page(for: attempt, client: client, host: host, address: callback.address,
                               hint: current.map { ($0.idToken, $0.email) }, asksAgain: current != nil)
        try await openPage(page, callback)
        // The page is gone. Either it came by with an answer or it never will.
        callback.close()
        let reply = try await callback.value()

        if let issuer = reply["iss"], issuer != openAI.servers.issuer { throw ChatGPTProblem.unexpected }
        if let error = reply["error"] { throw error == "access_denied" ? ChatGPTProblem.refused : .unexpected }
        guard let code = reply["code"], let issued = reply["client_id"] ?? client, issued != ChatGPTSignIn.newClient,
              client == nil || issued == client else { throw ChatGPTProblem.unexpected }
        secrets.save(issued, for: "client")

        let tokens = try await openAI.trade(code: code, attempt: attempt, client: issued, address: callback.address)
        guard let idToken = tokens.id_token else { throw ChatGPTProblem.unexpected }
        let identity = try await openAI.identity(in: idToken, client: issued, nonce: attempt.nonce)
        guard current == nil || current?.subject == identity.subject else { throw ChatGPTProblem.unexpected }
        return Record(client: issued, subject: identity.subject, name: identity.name, email: identity.email, idToken: idToken,
                      accessToken: tokens.access_token, refreshToken: tokens.refresh_token ?? "", expiry: Date(timeIntervalSinceNow: tokens.expires_in ?? 3600),
                      mayUsePlan: tokens.scope?.split(separator: " ").contains(Substring(ChatGPTSignIn.planScope)) == true)
    }

    /// Forgets the account at once, then tells OpenAI to end it there too.
    func signOut() async {
        guard let old = record else { return }
        forget()
        secrets.delete(for: "subject")
        onLeave?()
        await revoke(old.refreshToken, client: old.client)
    }

    private func revoke(_ token: String, client: String) async {
        guard !token.isEmpty else { return }
        for pause in [0.0, 1, 3] {
            try? await Task.sleep(for: .seconds(pause))
            if (try? await openAI.revoke(token, client: client)) != nil { return }
        }
        if stage == .signedOut { problem = .notRevoked }
    }

    /// The tokens, the name and the email. What stays is the ID of the registration, which says nothing about anyone,
    /// and until they sign out a number that tells whether the same person comes back.
    private func forget() {
        secrets.delete(for: "record")
        record = nil
        answer = nil
        problem = nil
        pausedUntil = .distantPast
        stage = .signedOut
    }

    /// OpenAI wants to tell devices apart. This is a random number and nothing else.
    private var host: String {
        let saved = secrets.load(for: "host")
        guard saved.isEmpty else { return saved }
        let new = "urn:uuid:" + UUID().uuidString.lowercased()
        secrets.save(new, for: "host")
        return new
    }

    private func save() {
        guard let record, let data = try? JSONEncoder().encode(record) else { return }
        secrets.save(String(decoding: data, as: UTF8.self), for: "record")
        secrets.save(record.subject, for: "subject")
    }

    private func note(_ found: ChatGPTProblem) {
        problem = found
        pausedUntil = Date(timeIntervalSinceNow: found.pause)
    }

    // MARK: - Tokens

    private func token() async throws -> String {
        guard let record else { throw ChatGPTProblem.signedOut }
        guard record.expiry.timeIntervalSinceNow < 120 else { return record.accessToken }
        do { return try await renew() } catch {
            // A little early on purpose, so a hiccup at OpenAI doesn't matter yet.
            guard let record = self.record, record.expiry > Date() else { throw error }
            return record.accessToken
        }
    }

    /// Every renewal replaces the refresh token, so two at once would end the session.
    private func renew() async throws -> String {
        if let renewal { return try await renewal.value }
        guard let old = record else { throw ChatGPTProblem.signedOut }
        let task = Task {
            defer { renewal = nil }
            do {
                let new = try await openAI.renew(old.refreshToken, client: old.client)
                guard record?.refreshToken == old.refreshToken else {
                    // They signed out meanwhile. This one has to go as well.
                    await revoke(new.refresh_token ?? "", client: old.client)
                    throw CancellationError()
                }
                record?.accessToken = new.access_token
                if let refresh = new.refresh_token { record?.refreshToken = refresh }
                record?.expiry = Date(timeIntervalSinceNow: new.expires_in ?? 3600)
                if let scope = new.scope { record?.mayUsePlan = scope.contains(ChatGPTSignIn.planScope) }
                save()
                return new.access_token
            } catch let failure as OpenAIFailure where Self.isFinal(failure) {
                if failure.code == "invalid_client" { secrets.delete(for: "client") }
                if record?.refreshToken == old.refreshToken { forget() }
                throw ChatGPTProblem.signedOut
            }
        }
        renewal = task
        return try await task.value
    }

    private static func isFinal(_ failure: OpenAIFailure) -> Bool {
        ["invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired", "refresh_token_invalidated",
         "refresh_token_reused", "invalid_client"].contains(failure.code)
    }

    // MARK: - Asking

    /// Asks the listener's own plan. Nothing else in Juju may use it, and nothing is stored at OpenAI.
    func respond(to input: [JSON], instructions: String, tools: [JSON]) async throws -> OpenAIResponses.Reply {
        #if DEBUG
        if let stubbed { return try await stubbed() }
        #endif
        guard record != nil else { throw ChatGPTProblem.signedOut }
        if let problem, pausedUntil > Date() { throw problem }
        do {
            let reply = try await withThrowingTaskGroup(of: OpenAIResponses.Reply.self) { group in
                group.addTask { try await self.attempt(input, instructions, tools) }
                group.addTask {
                    // Nobody waits longer than this for a DJ.
                    try await Task.sleep(for: .seconds(20))
                    throw ChatGPTProblem.busy
                }
                defer { group.cancelAll() }
                return try await group.next()!
            }
            problem = nil
            if !knowsModels { Task { try? await findModels() } }
            return reply
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled || Task.isCancelled { throw CancellationError() }
            let found = ChatGPTProblem(error)
            // A hiccup is over by the next question. The rest belongs on the card.
            if found.pause > 0 || found == .signedOut { note(found) }
            throw found
        }
    }

    private func attempt(_ input: [JSON], _ instructions: String, _ tools: [JSON]) async throws -> OpenAIResponses.Reply {
        var hasRenewed = false, hasWaited = false, hasLookedAgain = false
        while true {
            do {
                let models = if let known = record?.models, !known.isEmpty { known } else { try await findModels() }
                guard let model = models.first else { throw ChatGPTProblem.notEligible }
                var body: [String: JSON] = ["model": .string(model), "instructions": .string(instructions), "input": .array(input)]
                let tools = tools + (maySearch ? [["type": "web_search", "search_context_size": "low"]] : [])
                if !tools.isEmpty { body["tools"] = .array(tools) }
                if thinksBriefly { body["reasoning"] = ["effort": "low"] }
                return try await responses.send(body, token: await token())
            } catch let failure as OpenAIFailure {
                // Each way out can be taken once, so this always ends.
                let param = failure.param ?? ""
                if failure.status == 401, !hasRenewed {
                    hasRenewed = true
                    _ = try await renew()
                } else if param == "model" || failure.code == "model_not_found", let known = record?.models, known.count > 1 || !hasLookedAgain {
                    // After the last one, the list is read once more.
                    if known.count <= 1 { hasLookedAgain = true }
                    record?.models = Array(known.dropFirst())
                    save()
                } else if failure.status == 400, param.hasPrefix("reasoning"), thinksBriefly {
                    thinksBriefly = false
                } else if failure.status == 400, maySearch {
                    maySearch = false
                } else if ChatGPTProblem(failure) == .busy, !hasWaited {
                    hasWaited = true
                    try await Task.sleep(for: .milliseconds(700))
                } else {
                    throw failure
                }
            }
        }
    }

    func credit(_ answer: Answer) { self.answer = answer }

    // MARK: - Models

    @discardableResult
    private func findModels() async throws -> [String] {
        var request = URLRequest(url: URL(string: openAI.servers.api + "/models")!)
        request.timeoutInterval = 10
        request.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        let (data, response) = try await openAI.session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode
        let body = try? JSONDecoder().decode(JSON.self, from: data)
        guard status == 200 else { throw OpenAIFailure(status: status, body: body) }
        let models = Self.quickest(body?["models"]?.list ?? [])
        record?.models = models
        knowsModels = true
        save()
        return models
    }

    /// Terra answers fast and writes well, and Luna is the next best thing. Without either, OpenAI's own order counts.
    static func quickest(_ list: [JSON]) -> [String] {
        let names = list.filter { $0["visibility"]?.text == "list" }.compactMap { $0["slug"]?.text }
        let quick = ["terra", "luna", "instant", "mini"].flatMap { family in names.filter { $0.contains(family) } }
        return quick + names.filter { !quick.contains($0) }
    }

    // MARK: - Debugging

    #if DEBUG
    @ObservationIgnored private var stubbed: (() async throws -> OpenAIResponses.Reply)?

    /// `MAI_CHATGPT_SERVER` sends everything to the fake OpenAI in `research/chatgpt`.
    private static var servers: ChatGPTSignIn.Servers {
        UserDefaults.standard.string(forKey: "MAI_CHATGPT_SERVER").map { .init(issuer: $0, api: $0 + "/v1") } ?? .init()
    }

    /// See the signed-in screens without anyone's account: `MAI_CHATGPT_STUB` is `on`, `off`, `limit`, `plan`, `welcome` or `before`,
    /// for somebody who connected when OpenAI got less.
    private func stub() {
        guard let kind = defaults.string(forKey: "MAI_CHATGPT_STUB") else { return }
        record = Record(client: "", subject: "", name: "Robin", email: "robin@example.com", idToken: "", accessToken: "", refreshToken: "",
                        expiry: .distantFuture, mayUsePlan: true)
        defaults.set(kind != "before", forKey: AppSettings.sharing)
        stage = .signedIn
        switch kind {
        case "off": forget()
        case "limit": note(.limitReached)
        case "plan": note(.planOff)
        case "welcome": showsWelcome = true
        default: break
        }
        stubbed = { [weak self] in
            try await Task.sleep(for: .seconds(1))
            if let problem = self?.problem { throw problem }
            return .init(items: [["type": "message", "content": [[
                "type": "output_text", "text": "It’s in a minor key and hardly moves, so it feels like someone thinking out loud. The words are about missing a person.",
                "annotations": [["type": "url_citation", "url": "https://pitchfork.com/reviews", "title": "Pitchfork"]]
            ]]]])
        }
    }
    #else
    private static let servers = ChatGPTSignIn.Servers()
    #endif
}
