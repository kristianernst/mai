import XCTest
@testable import Mai

/// `./verify talk "i'm into soul these days >> what do you know about me"`: a conversation with the whole app, with ChatGPT connected.
/// The app believes it's signed in, and its requests go to `research/agent/talk/relay.py` on this Mac, which asks a real model.
@MainActor
final class TalkTests: XCTestCase {
    private struct Turn: Encodable {
        var said = "", state = "", song = "", queue: [String] = [], minutes = 0, reply = "", steps: [String] = [], notes: [String] = [], seconds = 0.0
    }
    private struct Talk: Encodable { let said: String, turns: [Turn] }
    private var waiting: ArraySlice<(offset: Int, element: String)> = [], talks: [Talk] = []

    func testWhatWasSaid() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let lines = environment["TALK"]?.components(separatedBy: "\n").filter({ !$0.isEmpty }), let out = environment["TALK_OUT"],
              let relay = environment["TALK_RELAY"].flatMap(URL.init(string:)) else { throw XCTSkip("./verify talk") }
        let catalogue = AppleCatalogue()
        do { _ = try await catalogue.search("abba", limit: 1) } catch { return XCTFail("Apple Music’s catalogue doesn’t answer: \(error)") }
        waiting = Array(lines.enumerated())[...]
        // Four at once, because the relay asks for no more than four answers at a time.
        let workers = (0..<4).map { _ in
            Task {
                while let (number, line) = waiting.popFirst() {
                    talks.append(await talk(line, at: relay.appending(path: "\(number)"), with: catalogue))
                    try JSONEncoder().encode(talks).write(to: URL(filePath: out))
                }
            }
        }
        for worker in workers { try await worker.value }
    }

    private func talk(_ line: String, at relay: URL, with catalogue: AppleCatalogue) async -> Talk {
        let rehearsal = Rehearsal(with: AppleMusicProvider(catalogue: catalogue, player: SilentJukebox()), chatGPT: Self.account(at: relay)), app = rehearsal.app
        app.settings.knowsWhatIsShared = true
        var turns: [Turn] = []
        for words in line.components(separatedBy: " >> ") {
            let before = await rehearsal.voice.said.count, began = Date.now
            // The way somebody types: with the text field open, Juju also shows what it doesn't say out loud.
            app.send(.toggleKeyboardSteer)
            await app.waitForCurrentAction()
            app.send(.submitSteering(words))
            await app.waitForCurrentAction()
            var turn = Turn(said: words, seconds: Date.now.timeIntervalSince(began))
            var heard = Array(await rehearsal.voice.said.dropFirst(before))
            for shown in [app.conversation?.reply, app.lastError, app.careCard?.title].compactMap(\.self) where !heard.contains(shown) { heard.append(shown) }
            turn.reply = heard.joined(separator: " | ")
            await app.waitForOrders()
            (turn.state, turn.song, turn.queue, turn.minutes) = ("\(app.state)", rehearsal.song, rehearsal.queue, rehearsal.minutes)
            turn.notes = app.memory.notes.map(\.text) + app.memory.bannedArtists().map { "never: \($0)" }
            turn.steps = await Self.steps(at: relay)
            turns.append(turn)
        }
        return Talk(said: line, turns: turns)
    }

    /// Signed in as nobody, at the relay. Nothing here is anybody's account, and nothing is kept.
    private static func account(at relay: URL) -> ChatGPTAccount {
        let secrets = InMemorySecretStore(), defaults = UserDefaults(suiteName: "mai.talk.\(UUID().uuidString)")!
        secrets.save(#"{"client":"","subject":"","name":"Robin","email":"","idToken":"","accessToken":"none","refreshToken":"","expiry":9999999999,"mayUsePlan":true,"models":[]}"#, for: "record")
        defaults.set(true, forKey: "mai.chatGPT")
        let account = ChatGPTAccount(secrets: secrets, defaults: defaults, servers: .init(issuer: relay.absoluteString, api: relay.absoluteString))
        XCTAssertEqual(account.stage, .signedIn, "The app no longer reads this record, so nothing would reach the model.")
        return account
    }

    /// What the model did since the last time, as the relay saw it.
    private static func steps(at relay: URL) async -> [String] {
        guard let (data, _) = try? await URLSession.shared.data(from: relay.appending(path: "steps")) else { return ["the relay is gone"] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }
}
