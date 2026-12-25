"""Wires ChatGPT into MaiOrchestrator.swift by its words, for when the lines in wiring.patch have moved.

    python3 research/chatgpt/wire.py Mai/Services/Agent/MaiOrchestrator.swift
"""
import sys
p = sys.argv[1]; s = open(p).read(); missing = []
def r(a, b, n=1):
    global s
    if s.count(a) != n: missing.append((s.count(a), a.strip()[:110])); return
    s = s.replace(a, b)
r('''    let spotify: SpotifyAccount?
''', '''    let spotify: SpotifyAccount?
    let chatGPT: ChatGPTAccount?
''')
r('''        let neuralVoice = NeuralVoice()

''', '''        let neuralVoice = NeuralVoice()
        let chatGPT = ChatGPTAccount()

''')
r('''            cloudAgent: CloudAPIAgent(apiKeyProvider: { await MainActor.run { settings.cloudAPIKey } }),
''', '''            chatGPT: chatGPT,
            cloudAgent: CloudAPIAgent(apiKeyProvider: { await MainActor.run { settings.cloudAPIKey } }, chatGPT: chatGPT,
                                      playsSpotify: { await MainActor.run { settings.musicProvider == .spotify } }),
''')
r('''        cloudAgent: any AgentEngine? = nil,
''', '''        chatGPT: ChatGPTAccount? = nil,
        cloudAgent: any AgentEngine? = nil,
''')
r('''        self.cloudAgent = cloudAgent ?? CloudAPIAgent(apiKeyProvider: { await MainActor.run { settings.cloudAPIKey } })
''', '''        self.chatGPT = chatGPT
        self.cloudAgent = cloudAgent ?? CloudAPIAgent(apiKeyProvider: { await MainActor.run { settings.cloudAPIKey } }, chatGPT: chatGPT,
                                                      playsSpotify: { await MainActor.run { settings.musicProvider == .spotify } })
''')
r("activeDirection == nil, !settings.hasCloudAPIKey {", "activeDirection == nil, !usesCloudKey {")
r("            if settings.hasCloudAPIKey && primary is OnDeviceFoundationAgent {", "            if usesCloudKey && primary is OnDeviceFoundationAgent {", 2)
r("        if settings.hasCloudAPIKey { return cloudAgent }", "        if usesCloudKey { return cloudAgent }")
r("for engine in settings.hasCloudAPIKey && isKept", "for engine in usesCloudKey && isKept")
r("            if await playKnown(request, utterance: request, isQuestion: true, gen: gen) { return }\n",
  "            if !asksChatGPT || Direction.plain(request).count < 6, await playKnown(request, utterance: request, isQuestion: true, gen: gen) { return }\n")
r('''    /// About Juju, about nothing much, or about something it can't do.
    private func chat(_ talk: SmallTalk, said: String, gen: UInt64) async {
''', '''    /// About Juju, about nothing much, or about something it can't do.
    private func chat(_ talk: SmallTalk, said: String, gen: UInt64) async {
        // These it can do, with someone to ask.
        if asksChatGPT, [.concerts, .news, .sums].contains(talk) { return await answer(question: said, gen: gen) }
''')
r('''        case .microphone where settings.hasCloudAPIKey:
''', '''        case .microphone where asksChatGPT:
            line = "No. The microphone is only on while you talk to me. The sound stays here, and what you ask can go to ChatGPT, because you signed in."
        case .microphone where settings.hasCloudAPIKey:
''')
r('''    /// A question never starts music. What Juju doesn't know, it says.
    private func answer(question: String, gen: UInt64) async {
        history.begin(question)
        await reply(Question.shrug(at: question), gen: gen)
    }
''', '''    /// A question never starts music. What Juju doesn't know, it asks ChatGPT or says so.
    private func answer(question: String, gen: UInt64) async {
        history.begin(question)
        await ask(question, otherwise: Question.shrug(at: question), gen: gen)
    }

    private func ask(_ question: String, otherwise shrug: String, gen: UInt64) async {
        guard asksCloud else { return await reply(shrug, gen: gen) }
        state = .thinking
        let response = try? await cloudAgent.handleUserRequest(question, context: makeContext(library: ([], [])), tools: makeTools())
        guard isCurrent(gen) else { return }
        guard case .say(let words)? = response else { return await reply(shrug, gen: gen) }
        await deliver(words, gen: gen)
    }

    private func deliver(_ words: String, gen: UInt64) async {
        let answer = chatGPT?.answer.flatMap { $0.text == words ? $0 : nil }
        if answer?.isEnglish == false { return acknowledge(words) }
        await speakWithDucking(words, gen: gen)
        guard isCurrent(gen) else { return }
        // Time to look at the source.
        lingers = answer?.sources.isEmpty == false
        restorePreInterruptState()
    }
''')
r("        if told == nil, question == .meaning, forceAgentOverride == nil {", """        // With Spotify, nobody else may know which song this is.
        let canAsk = asksCloud && song.provider != .spotify
        if told == nil, question == .meaning, forceAgentOverride == nil, !canAsk {""")
r('''        if told == nil, question == .who {''', '''        // What the credits don't say, somebody else may know.
        if told == nil || question == .measure, canAsk { return await ask(said, otherwise: question.shrug, gen: gen) }
        if told == nil, question == .who {''')
r('''            case .say(let spoken):
                await speakWithDucking(spoken, gen: gen)
                guard isCurrent(gen) else { return }
                restorePreInterruptState()
''', '''            case .say(let spoken):
                await deliver(spoken, gen: gen)
''')
r('''        let followUp = standsAlone ? nil : FollowUp(trimmed, after: history, in: scene)
''', '''        var followUp = standsAlone ? nil : FollowUp(trimmed, after: history, in: scene)
        // “How old is the singer?” is no wish for older songs, but “a bit slower?” is one.
        if case .steer = followUp, Question.wantsAnswer(Direction.plain(trimmed).joined(separator: " ")) { followUp = nil }
''')
r('''        found = nil
        diary.setPrivate(isPrivate)
''', '''        found = nil
        // What was said in private doesn't go along with the next question.
        if memory.isPrivate, !isPrivate { history.clear() }
        diary.setPrivate(isPrivate)
''')
r('''        let engine = activeProviderKind == .spotify && OnDevice''', '''        let engine = asksChatGPT ? cloudAgent : activeProviderKind == .spotify && OnDevice''')
r('''            if primary is LocalHeuristicAgent { throw error }
            if usesCloudKey && primary is OnDeviceFoundationAgent {
                if let cloudResp''', '''            if primary is LocalHeuristicAgent { throw error }
            // Without ChatGPT, Mai understands as much as before signing in.
            if asksChatGPT, OnDeviceFoundationAgent.isSystemModelAvailable,
               let understood = try? await onDeviceAgent.handleUserRequest(utterance, context: context, tools: tools) { return understood }
            if usesCloudKey && primary is OnDeviceFoundationAgent {
                if let cloudResp''')
r('''    /// Implicit intelligence rule: Cloud API when a key''', '''    /// Nothing goes to the cloud in a private session.
    private var usesCloudKey: Bool { settings.hasCloudAPIKey && !memory.isPrivate }
    /// The listener's own plan answers what they say. It never plans music by itself.
    private var asksChatGPT: Bool { chatGPT?.stage == .signedIn && !memory.isPrivate }
    private var asksCloud: Bool { asksChatGPT || usesCloudKey }

    /// Implicit intelligence rule: Cloud API when a key''')
if missing:
    sys.exit("Nothing written. These passages have changed:\n" + "\n".join(f"  found {n}x: {text}" for n, text in missing))
open(p, "w").write(s)
print("wired")
