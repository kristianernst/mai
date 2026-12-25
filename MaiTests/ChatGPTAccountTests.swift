import XCTest
@testable import Mai

/// The address the browser comes back to.
@MainActor
final class ChatGPTCallbackTests: XCTestCase {
    private func knock(_ address: String, method: String = "GET") async throws -> Int {
        var request = URLRequest(url: URL(string: address)!)
        request.httpMethod = method
        request.timeoutInterval = 3
        let (_, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        return (response as? HTTPURLResponse)?.statusCode ?? 0
    }

    func testOnlyOurOwnAnswerIsTakenAndThenTheDoorIsShut() async throws {
        let callback = LoopbackCallback(state: "ours")
        try await callback.open()
        let door = "http://127.0.0.1:\(callback.port)"
        for wrong in ["/favicon.ico", "/callback?code=x&state=ours", "/auth/callback", "/auth/callback?code=x&state=theirs", "/auth/callback?code=x&state=ours&state=ours"] {
            let status = try await knock(door + wrong)
            XCTAssertEqual(status, 404, wrong)
        }
        let posted = try await knock(door + "/auth/callback?code=x&state=ours", method: "POST")
        XCTAssertEqual(posted, 404)
        // The redirect to mai:// can't be followed here, which is the proof that it's there.
        do { _ = try await knock(callback.address + "?code=a%2Bb&state=ours"); XCTFail("No way back to the app") } catch let error as URLError { XCTAssertEqual(error.code, .unsupportedURL) }
        let answer = try await callback.value()
        XCTAssertEqual(answer, ["code": "a+b", "state": "ours"])
        do { _ = try await knock(door); XCTFail("Still open") } catch let error as URLError { XCTAssertEqual(error.code, .cannotConnectToHost) }
    }

    func testTheSameAddressComesBackAfterAnInterruption() async throws {
        let callback = LoopbackCallback(state: "ours")
        try await callback.open()
        let address = callback.address
        for _ in 0..<3 { await callback.reopen() }
        XCTAssertEqual(callback.address, address)
        let status = try await knock(address + "?state=theirs")
        XCTAssertEqual(status, 404)
        callback.close()
        await callback.reopen()
        do { _ = try await knock(address); XCTFail("Open again after closing") } catch {}
        do { _ = try await callback.value(); XCTFail("No answer came") } catch { XCTAssertTrue(error is CancellationError) }
    }
}

@MainActor
final class ChatGPTSignInTests: XCTestCase {
    func testTheFirstSignInAsksForWhatOpenAIWantsAndRemembersTheAccount() async throws {
        let openAI = FakeOpenAI.start(), secrets = InMemorySecretStore(), defaults = UserDefaults(suiteName: "mai.chatgpt.\(UUID().uuidString)")!
        let account = ChatGPTAccount.fake(openAI, secrets: secrets, defaults: defaults)
        XCTAssertEqual(account.stage, .signedOut)
        await account.signIn()

        XCTAssertEqual(account.stage, .signedIn)
        XCTAssertNil(account.problem)
        XCTAssertEqual(account.name, "Robin Example")
        XCTAssertTrue(account.showsWelcome)
        let page = try XCTUnwrap(openAI.seen("/authorize").first?.fields)
        XCTAssertEqual(page["client_id"], "dynamic_agent_client")
        XCTAssertEqual(page["agent_name_hint"], "Juju")
        XCTAssertEqual(page["scope"], "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct")
        XCTAssertEqual(page["resource"], "https://api.openai.com/v1")
        XCTAssertNotNil(page["ext_agent_host_id"]?.wholeMatch(of: /urn:uuid:[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/))
        XCTAssertNotNil(page["redirect_uri"]?.wholeMatch(of: /http:\/\/127\.0\.0\.1:\d+\/auth\/callback/))
        XCTAssertNil(page["prompt"])
        XCTAssertNil(page["id_token_hint"])

        let later = ChatGPTAccount.fake(openAI, secrets: secrets, defaults: defaults)
        XCTAssertEqual(later.stage, .signedIn)
        XCTAssertFalse(later.showsWelcome)
        XCTAssertEqual(later.email, "robin@example.com")
    }

    func testSigningOutForgetsThePersonAndSigningInAgainKeepsTheRegistration() async throws {
        let openAI = FakeOpenAI.start(), secrets = InMemorySecretStore()
        let account = ChatGPTAccount.fake(openAI, secrets: secrets)
        await account.signIn()
        account.showsWelcome = false
        await account.signOut()
        XCTAssertEqual(account.stage, .signedOut)
        XCTAssertNil(account.problem)
        XCTAssertEqual(account.name, "")
        XCTAssertEqual(secrets.load(for: "record"), "")
        let revoked = try XCTUnwrap(openAI.seen("/revoke").first?.fields)
        XCTAssertEqual(revoked["token"], "refresh-1")
        XCTAssertEqual(revoked["token_type_hint"], "refresh_token")

        await account.signIn()
        XCTAssertEqual(account.stage, .signedIn)
        XCTAssertFalse(account.showsWelcome)
        let pages = openAI.seen("/authorize").map(\.fields)
        XCTAssertEqual(pages[1]["client_id"], revoked["client_id"])
        XCTAssertNil(pages[1]["agent_name_hint"])
        XCTAssertNil(pages[1]["login_hint"], "The email was meant to be gone")
        XCTAssertEqual(pages[1]["ext_agent_host_id"], pages[0]["ext_agent_host_id"])
        XCTAssertNotEqual(pages[1]["state"], pages[0]["state"])

        await account.signOut()
        await account.signIn(fresh: true)
        XCTAssertEqual(openAI.seen("/authorize").last?.fields["client_id"], "dynamic_agent_client")
    }

    func testSigningOutWithoutAnAnswerFromOpenAIIsSaidHonestly() async {
        let openAI = FakeOpenAI.start(), secrets = InMemorySecretStore()
        let account = ChatGPTAccount.fake(openAI, secrets: secrets)
        await account.signIn()
        openAI.revocation = 503
        await account.signOut()
        XCTAssertEqual(openAI.seen("/revoke").count, 3)
        XCTAssertEqual(account.problem, .notRevoked)
        XCTAssertEqual(secrets.load(for: "record"), "")
    }

    /// The page can be answered by whoever is signed in to the browser.
    func testGivingPermissionAgainNeverSwapsThePerson() async throws {
        let openAI = FakeOpenAI.start(), secrets = InMemorySecretStore()
        let account = ChatGPTAccount.fake(openAI, secrets: secrets)
        await account.signIn()
        let before = secrets.load(for: "record")
        openAI.claims = ["sub": "user-2", "name": "Somebody Else"]
        await account.signIn()
        XCTAssertEqual(account.name, "Robin Example")
        XCTAssertEqual(secrets.load(for: "record"), before)
        await account.signIn(fresh: true)
        XCTAssertEqual(account.name, "Robin Example", "Signing in as somebody else starts with signing out")
        await account.signOut()
        await account.signIn(fresh: true)
        XCTAssertEqual(account.name, "Somebody Else")
    }

    func testTurningItDownOrClosingThePageConnectsNothing() async {
        let openAI = FakeOpenAI.start(), account = ChatGPTAccount.fake(openAI)
        openAI.pageAnswer = ["error": "access_denied"]
        await account.signIn()
        XCTAssertEqual(account.stage, .signedOut)
        XCTAssertEqual(account.problem, .refused)
        // An answer with someone else's state never arrives, so it's the same as closing the page.
        openAI.pageAnswer = ["code": "the-code", "state": "theirs"]
        await account.signIn()
        XCTAssertEqual(account.stage, .signedOut)
        XCTAssertTrue(openAI.seen("/token").isEmpty)
    }

    func testWithoutThePlanPermissionNothingIsAskedUntilItIsGiven() async throws {
        let openAI = FakeOpenAI.start([.says("Hello.")])
        openAI.scope = "openid profile email"
        let account = ChatGPTAccount.fake(openAI)
        await account.signIn()
        XCTAssertEqual(account.stage, .signedIn)
        XCTAssertEqual(account.problem, .planOff)
        XCTAssertFalse(account.showsWelcome)
        do { _ = try await account.respond(to: [["role": "user", "content": "Hi"]], instructions: "", tools: []); XCTFail() } catch { XCTAssertEqual(error as? ChatGPTProblem, .planOff) }
        XCTAssertTrue(openAI.seen("/responses").isEmpty)

        openAI.scope = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"
        await account.signIn()
        XCTAssertNil(account.problem)
        let page = try XCTUnwrap(openAI.seen("/authorize").last?.fields)
        XCTAssertEqual(page["prompt"], "consent")
        XCTAssertEqual(page["login_hint"], "robin@example.com")
        XCTAssertNotNil(page["id_token_hint"])
        let reply = try await account.respond(to: [["role": "user", "content": "Hi"]], instructions: "", tools: [])
        XCTAssertEqual(reply.text, "Hello.")
    }

    func testAnIDTokenThatDoesntAddUpIsTurnedAway() async {
        let bad: [(String, (FakeOpenAI) -> Void)] = [
            ("another key", { $0.signsWithAnotherKey = true }), ("no signature", { $0.algorithm = "none" }),
            ("another issuer", { $0.claims = ["iss": "https://example.com"] }), ("another app", { $0.claims = ["aud": "oaiapp_other"] }),
            ("two apps, not for us", { $0.claims = ["aud": ["oaiapp_other", "oaiapp_more"]] }), ("an old one", { $0.claims = ["exp": 1_000_000] }),
            ("another attempt", { $0.claims = ["nonce": "old"] }), ("nobody", { $0.claims = ["sub": ""] })
        ]
        for (name, change) in bad {
            let openAI = FakeOpenAI.start(), secrets = InMemorySecretStore()
            change(openAI)
            let account = ChatGPTAccount.fake(openAI, secrets: secrets)
            await account.signIn()
            XCTAssertEqual(account.stage, .signedOut, name)
            XCTAssertEqual(account.problem, .unexpected, name)
            XCTAssertEqual(secrets.load(for: "record"), "", name)
        }
    }

    func testDeletingTheAppMeansTheSignInToo() async {
        let openAI = FakeOpenAI.start(), secrets = InMemorySecretStore()
        await ChatGPTAccount.fake(openAI, secrets: secrets).signIn()
        XCTAssertNotEqual(secrets.load(for: "record"), "")
        let reinstalled = ChatGPTAccount.fake(openAI, secrets: secrets)
        XCTAssertEqual(reinstalled.stage, .signedOut)
        XCTAssertEqual(secrets.load(for: "record"), "")
    }

    func testTheRealKeychainKeepsReplacesAndDeletes() {
        let vault = ChatGPTVault(), key = "test-\(UUID().uuidString)"
        XCTAssertEqual(vault.load(for: key), "")
        vault.save("one", for: key)
        vault.save("two", for: key)
        XCTAssertEqual(vault.load(for: key), "two")
        vault.delete(for: key)
        XCTAssertEqual(vault.load(for: key), "")
    }
}

@MainActor
final class ChatGPTAskingTests: XCTestCase {
    private func signedIn(_ replies: [FakeOpenAI.Reply] = []) async -> (FakeOpenAI, ChatGPTAccount) {
        let openAI = FakeOpenAI.start(replies), account = ChatGPTAccount.fake(openAI)
        await account.signIn()
        return (openAI, account)
    }

    private func ask(_ account: ChatGPTAccount) async throws -> OpenAIResponses.Reply {
        try await account.respond(to: [["role": "user", "content": "Why?"]], instructions: "Be brief.", tools: [])
    }

    private func problem(_ account: ChatGPTAccount) async -> ChatGPTProblem? {
        do { _ = try await ask(account); return nil } catch { return error as? ChatGPTProblem }
    }

    func testTheQuickestModelOfTheAccountAnswers() async throws {
        let (openAI, account) = await signedIn([.says("Because.")])
        let reply = try await ask(account)
        XCTAssertEqual(reply.text, "Because.")
        let request = try XCTUnwrap(openAI.seen("/responses").first)
        XCTAssertEqual(request.token, "access-1")
        XCTAssertEqual(request.body?["model"], "gpt-6.1-terra")
        XCTAssertEqual(request.body?["reasoning"]?["effort"], "low")
        XCTAssertEqual(openAI.seen("/models").count, 1, "The models are found while signing in")
        XCTAssertEqual(ChatGPTAccount.quickest([["slug": "b", "visibility": "list"], ["slug": "a", "visibility": "list"], ["slug": "c", "visibility": "none"]]), ["b", "a"])
    }

    /// Every row of https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery
    func testEveryErrorHasItsOwnWordsAndNoneIsRepeatedInVain() async {
        func code(_ code: String) -> String { #"{"error":{"code":"\#(code)","message":"…"}}"# }
        let rows: [(Int, String, ChatGPTProblem, requests: Int)] = [
            (403, code("subscription_sharing_user_not_eligible"), .notEligible, 1),
            (429, code("subscription_sharing_usage_limit_exceeded"), .limitReached, 1),
            (503, code("subscription_sharing_usage_unavailable"), .busy, 2),
            (400, code("subscription_sharing_unsupported_capability"), .unexpected, 2),
            (403, code("subscription_sharing_route_not_supported"), .unexpected, 1),
            (401, code("subscription_sharing_invalid_user"), .rejected, 2),
            (403, code("chatpass_v2_scope_not_authorized"), .rejected, 1),
            (403, code("chatpass_v2_invalid_authorization_context"), .rejected, 1),
            (503, code("subscription_sharing_user_unavailable"), .busy, 2),
            (401, #"{"detail":"No."}"#, .rejected, 2), (403, #"{"detail":"Not here."}"#, .restricted, 1), (503, #"{"detail":"Later."}"#, .busy, 2),
            (429, "", .busy, 2), (500, "<html>", .busy, 2)
        ]
        for (status, body, expected, requests) in rows {
            let (openAI, account) = await signedIn([.refuses(status, body), .refuses(status, body), .says("Too late.")])
            let found = await problem(account)
            XCTAssertEqual(found, expected, body)
            XCTAssertEqual(openAI.seen("/responses").count, requests, body)
            XCTAssertEqual(account.stage, .signedIn, "Only OpenAI ending the session ends it: \(body)")
        }
    }

    func testAnAnswerThatBreaksOffIsNoAnswer() async {
        let limit = #"{"type":"response.failed","response":{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}}"#
        let busy = #"{"type":"error","code":"subscription_sharing_usage_unavailable"}"#
        for (last, expected) in [(limit, ChatGPTProblem.limitReached), (busy, .busy), (#"{"type":"response.incomplete"}"#, .unexpected), (nil, .offline)] as [(String?, ChatGPTProblem)] {
            let (_, account) = await signedIn([.breaks(last), .breaks(last)])
            let found = await problem(account)
            XCTAssertEqual(found, expected, last ?? "cut off")
        }
    }

    func testALimitStopsTheRequestsAndNotJustTheAnswer() async {
        let (openAI, account) = await signedIn([.refuses(429, #"{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}"#), .says("Hello.")])
        for _ in 0..<3 {
            let found = await problem(account)
            XCTAssertEqual(found, .limitReached)
        }
        XCTAssertEqual(openAI.seen("/responses").count, 1)
        XCTAssertEqual(account.problem, .limitReached)
    }

    func testAHiccupIsForgottenByTheNextQuestion() async {
        let (_, account) = await signedIn([.refuses(503, ""), .refuses(503, ""), .says("Hello.")])
        let first = await problem(account)
        XCTAssertEqual(first, .busy)
        XCTAssertNil(account.problem)
        let second = await problem(account)
        XCTAssertNil(second)
    }

    func testWhatAnAccountMayNotUseIsLeftOut() async throws {
        let refusal = #"{"error":{"code":"subscription_sharing_unsupported_capability","param":"tools[0].type"}}"#
        let (openAI, account) = await signedIn([.refuses(400, refusal), .says("One."), .says("Two.")])
        _ = try await ask(account)
        _ = try await ask(account)
        XCTAssertEqual(openAI.seen("/responses").map { $0.body?["tools"]?.list.count ?? 0 }, [1, 0, 0], "Web search is tried once")

        let (again, other) = await signedIn([.refuses(400, #"{"error":{"code":"subscription_sharing_unsupported_capability","param":"reasoning.effort"}}"#),
                                             .refuses(400, #"{"error":{"code":"subscription_sharing_unsupported_capability","param":"model"}}"#), .says("Yes.")])
        _ = try await ask(other)
        XCTAssertEqual(again.seen("/responses").map { $0.body?["model"]?.text }, ["gpt-6.1-terra", "gpt-6.1-terra", "gpt-6-luna"])
        XCTAssertNil(again.seen("/responses").last?.body?["reasoning"])
    }

    func testARetiredModelIsReplacedByWhateverThereIsNow() async throws {
        let gone = FakeOpenAI.Reply.refuses(404, #"{"error":{"code":"model_not_found"}}"#)
        let openAI = FakeOpenAI.start([gone, .says("Hello.")])
        openAI.models = [("gpt-6.1-terra", "list")]
        let account = ChatGPTAccount.fake(openAI)
        await account.signIn()
        openAI.models = [("gpt-7-terra", "list")]
        let reply = try await ask(account)
        XCTAssertEqual(reply.text, "Hello.")
        XCTAssertEqual(openAI.seen("/responses").map { $0.body?["model"]?.text }, ["gpt-6.1-terra", "gpt-7-terra"])
        openAI.answer([gone, gone, gone, gone])
        let found = await problem(account)
        XCTAssertEqual(found, .unexpected)
        XCTAssertLessThanOrEqual(openAI.seen("/responses").count, 4, "It has to give up")
    }

    // MARK: - Tokens

    func testTokensAreRenewedOnceForEveryoneAndTheNewOneIsKept() async throws {
        let openAI = FakeOpenAI.start([.says("One."), .says("Two."), .says("Three.")]), secrets = InMemorySecretStore()
        openAI.lifetime = 60
        let account = ChatGPTAccount.fake(openAI, secrets: secrets)
        await account.signIn()
        openAI.lifetime = 3600
        let renewals = openAI.seen("/token").count
        let questions = (0..<3).map { _ in Task { try await account.respond(to: [["role": "user", "content": "Why?"]], instructions: "", tools: []).text } }
        var answers: Set<String> = []
        for question in questions { answers.insert(try await question.value) }
        XCTAssertEqual(answers, ["One.", "Two.", "Three."])
        XCTAssertEqual(openAI.seen("/token").count, renewals + 1)
        XCTAssertTrue(openAI.seen("/token").dropFirst().allSatisfy { $0.fields["scope"] == nil && $0.fields["client_id"]?.hasPrefix("oaiapp_") == true })
        XCTAssertTrue(secrets.load(for: "record").contains("refresh-\(openAI.seen("/token").count)"))
    }

    /// The new token arrives just after they signed out. It's no use to anybody, and has to end at OpenAI too.
    func testSigningOutDuringARenewalLeavesNothingBehind() async throws {
        let openAI = FakeOpenAI.start([.says("Too late.")]), secrets = InMemorySecretStore()
        openAI.lifetime = 60
        let account = ChatGPTAccount.fake(openAI, secrets: secrets)
        await account.signIn()
        let tokens = openAI.seen("/token").count
        openAI.delay = 0.4
        let question = Task { try await self.ask(account) }
        for _ in 0..<100 where openAI.seen("/token").count == tokens { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(openAI.seen("/token").count, tokens + 1, "The renewal is on its way")
        await account.signOut()
        let answer = try? await question.value
        XCTAssertNil(answer)
        XCTAssertEqual(account.stage, .signedOut)
        XCTAssertEqual(secrets.load(for: "record"), "")
        XCTAssertTrue(openAI.seen("/revoke").contains { $0.fields["token"] == "refresh-\(tokens + 1)" }, "\(openAI.seen("/revoke").map(\.fields))")
        XCTAssertTrue(openAI.seen("/responses").isEmpty)
    }

    func testARefusedTokenIsRenewedAndTheQuestionAskedAgain() async throws {
        let (openAI, account) = await signedIn([.refuses(401, ""), .says("Hello.")])
        let reply = try await ask(account)
        XCTAssertEqual(reply.text, "Hello.")
        XCTAssertEqual(openAI.seen("/responses").map(\.token), ["access-1", "access-2"])
    }

    func testAnEndedSessionIsForgottenAndATemporaryProblemIsNot() async {
        for code in ["invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired", "refresh_token_invalidated", "refresh_token_reused", "invalid_client"] {
            let openAI = FakeOpenAI.start([.refuses(401, "")]), secrets = InMemorySecretStore()
            let account = ChatGPTAccount.fake(openAI, secrets: secrets)
            await account.signIn()
            openAI.renewal = (400, code)
            let found = await problem(account)
            XCTAssertEqual(found, .signedOut, code)
            XCTAssertEqual(account.stage, .signedOut, code)
            XCTAssertEqual(account.problem, .signedOut, code)
            XCTAssertEqual(secrets.load(for: "record"), "", code)
            XCTAssertEqual(account.isKnown, code != "invalid_client", code)
        }
        let openAI = FakeOpenAI.start([.says("Still here.")])
        openAI.lifetime = 60
        openAI.renewal = (503, "server_error")
        let account = ChatGPTAccount.fake(openAI)
        await account.signIn()
        let found = await problem(account)
        XCTAssertNil(found, "The old token had a minute left")
        XCTAssertEqual(account.stage, .signedIn)
    }
}
