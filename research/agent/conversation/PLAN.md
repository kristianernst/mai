# Juju remembers what you talked about

The owner, on 25 December 2026:

> Doesn't seem like we are storing the conversation when I write follow-ups. We should!! Pi durable is good for this make it work in iPhone too. Swarm it. Not that we have to display conversations but more that it can use it to remember past things. It wasn't able to remember what preferences I just told it I had and it didn't add it to memories so I asked it to after but it didn't understand what I wanted…

> It should also be able to reply compactly not just that it couldn't add or change songs!

And earlier, about the same agent:

> Important to make the harness elegant, simple and easy. If it's easy for us it's easy for the agent! Bitter lesson!!!

> I don't think the app should deterministically determine what to do based on a keyword such as skip. I'd rather it be an agent all the way.

Read `AGENTS.md` and `research/agent/harness.md` first. They're current, and the names in the code (Mai) are old.

## What goes wrong today

| They say | Without a connected model | With ChatGPT connected |
| --- | --- | --- |
| “i really like soul and 90s hip hop”, then “add that to your memories” | Plays Nas | The model may call `remember`, but `stage` only takes words from the sentence just said, so it's refused. Juju says “I'm not sure what to change.” |
| “i prefer the older stuff to be honest”, then “save that as a preference” | “I couldn't find anything to add.” | The same |
| “do you remember what i told you” | “I don't know that one, and I won't make it up.” | It sees four requests at most, and none after the app was closed |
| Anything where a tool was used | | What the model says is thrown away (`usedHands` in `CloudAPIAgent.work`), and a fixed line of the app stands in for it |
| Tells Juju what they like | Kept only in a few wordings | The prompt says to leave memory alone unless asked |

## Measured: Pi Durable runs on an iPhone

`@earendil-works/pi-durable` 1.11.0 (MIT) bundles to 0.41 MB and runs in JavaScriptCore on Apple's SQLite. On this Mac: loading 15 to 32 ms, opening 7 to 22 ms, a turn with one tool call 6 to 23 ms, still so after a hundred turns, with 0.4 MB on disk. Killed in the middle of a tool call and opened again, everything said was there, and Pi knew the call had been cut off. The trial is in `/tmp/juju-pi-spike` (`spike.js`, `shim.js` with what the engine lacks, `main.swift`). The package's manual lies next to it.

**It can't delete anything.** Entries never change, compacting only hides them. So what's forgotten, too old or deleted leaves by writing the file anew without it.

## How it will work

1. **One conversation, in one file on this iPhone.** Pi Durable writes it. Swift owns the file and the database connection. A request opens Pi on it, carries out the turn and closes it again, as today.
2. **What's in it:** what somebody said to their connected model, what it did and what it answered, with the time. **What never is:** anything from a private session, anything `Care` caught, requests the phone handled without a connection, song titles from the player, the queue, likes or history, and the lines the app says by itself.
3. **What the model sees of an earlier turn:** when it was, what they said, what was done in a word or two, what it answered. Lists of songs it had looked up are gone from the next request on. The whole conversation it sees stays under about 12,000 tokens, oldest out first. What's older can be looked up.
4. **How long:** as long as the listening history (`RecallRetention`, 14 days unless they chose otherwise). With the history off only until the app closes. What they asked Juju to remember stays until they say “forget that”.
5. **What Juju says is what the model said**, short and in the listener's language. The app only steps in with a line of its own when something didn't happen, and it says which song comes on, because only the app knows.
6. **What they like is kept without asking**, in their own words, as a note they can see and delete under Profile, What Juju remembers. Never rewritten.
7. A request that was cut off isn't carried out later by itself. Nobody wants music to start hours after they asked.

## The interface between the parts

```swift
/// What somebody and their AI said to each other, in a file of its own on this iPhone. Pi Durable writes it.
final class ConversationStore: @unchecked Sendable {          // Mai/Services/Agent/ConversationStore.swift
    /// `done` is a short line for each call that did something, with its value: “remember: I love soul”.
    struct Turn: Equatable, Sendable { let at: Date; let said: String; let done: [String]; let answer: String? }
    static func onThisPhone() -> ConversationStore
    /// Gone with the app. Also what's used when the file can't be opened.
    static func inMemory() -> ConversationStore
    /// Oldest first.
    func turns() -> [Turn]
    /// Writes a new file with only the turns that may stay, and takes the old one away for good.
    func keep(_ isKept: (Turn) -> Bool) throws
    func deleteAll() throws
}

/// One request, carried out by Pi inside that conversation.
final class PhonePi {                                          // Mai/Services/Agent/PhonePi.swift
    enum Step: Equatable {
        /// Ask the model this: the conversation so far and this request, ready as `input` for the Responses API.
        case model([JSON])
        case tool(OpenAIResponses.Call)
        /// Done. The model's words for the listener, which can be empty.
        case finished(String)
    }
    init(in conversation: ConversationStore, tools: [JSON]) throws
    func ask(_ said: String, at date: Date) throws -> Step
    func answer(_ reply: OpenAIResponses.Reply) throws -> Step
    func result(_ text: String) throws -> Step
    /// They went on to something else, or the connection broke. Their words stay, and next time the model reads that it was cut off.
    func stop()
}
```

The instructions (rules, what they told Juju to remember, the time, whether music plays) travel beside the conversation in the request's `instructions` and are never written into it. So a forgotten note is gone everywhere.

## Who does what

| Part | Files |
| --- | --- |
| **1 Engine** | `PhonePi.swift`, `ConversationStore.swift`, `Mai/Resources/PhonePi*`, `research/agent/phone/**`, `MaiTests/ConversationStoreTests.swift` |
| **2 Turn** | `CloudAPIAgent.swift` and in `MaiOrchestrator.swift` `submitSteeringUtterance` to `commit`, `connectedScene`, `reply` and its neighbours. `ChatGPTAgentTests`, `ChatGPTRoutingTests` |
| **3 Memory with a connected model** | New `AgentMemory.swift`, the memory cases of `stage` and `perform`, their hints in `DJAction.swift`, `TasteNote.swift`, the notes in `TasteMemory.swift`, new `AgentMemoryTests` |
| **4 Memory without one** | `MemoryCommand.swift`, `FollowUp.swift`, `Understanding.swift`, `OnDeviceFoundationAgent.swift`, `QueueTools.swift`, `SmallTalk.swift`, and in `MaiOrchestrator.swift` what `take` does with them |
| **5 A bench with a real model** | `verify` (a new `talk`), new `MaiTests/TalkTests.swift`, `research/agent/talk/**` |
| **6 Privacy** | `PrivacyView.swift`, `ChatGPTCard.swift`, `MemoryRows.swift`, where things are deleted in `MaiOrchestrator.swift` (`deleteHistory`, `resetTasteMemory`, `keepHistory`, `changePrivacy`, `endPlaybackSession`), `README.md`, `harness.md`, `AGENTS.md`, `TermsTests`, new `PRIVACY.md` beside this |
| **The main thread** | Skipping and the queue in `MaiOrchestrator.swift` (it has changes there that aren't committed), `UpNextView`, putting it all together |

`MaiOrchestrator.swift` is shared. Touch only your lines there, move nothing around, and it merges.
If you need the store or the new `PhonePi` before part 1 is done, write the smallest stand-in with the same interface in your own copy. It's thrown away when the parts come together, so say in your last message which files are only that.

## Rules for everybody

- You have a copy of your own, on a branch of your own. Commit there in small steps, so nothing is lost if you're stopped. Commit messages end with a `Co-Authored-By` line for your model. **Never push**, never touch the branches `juju` and `main` or the folder `/Users/kristianernst/.t3/projects/mai`, except to read it.
- Do the work yourself, without subagents and without new threads.
- **Take away more than you add.** Small, readable code with short plain comments that say why. No switches nobody uses, no new word lists that decide what somebody meant.
- Every test catches a mistake somebody would care about, and you've seen it fail: break the code on purpose once.
- `./verify ClassName` for the tests of what you change, `./verify all` before you're done. Read the result line, not only the exit code. It shares eight simulators with everybody else, so waiting is normal.
- What must still hold: GDPR and the EU AI Act, the terms of the music services (Apple Music: a model may see catalogue songs, never likes, plays or what's derived from them. Since that evening it sees what's on, what waits and what played in Juju, after a yes: [PRIVACY.md](PRIVACY.md)), `Care` before everything, private sessions leave nothing, and what's forgotten is gone.
- Never print keys, tokens or `bridge/.env`. Leave port 8765, the tunnel, the owner's phone and other people's simulators alone. No real account is available, and nobody signs in anywhere.
- Your last message, under 250 words, in plain language: what works now and how you know, what doesn't, which files are stand-ins, what you'd decide differently, and the name of your branch.

## Agreed while working

- The orchestrator owns the store: `let conversationStore: ConversationStore`, an `init` parameter that is `.inMemory()` unless given. Only the app's own `convenience init` passes `.onThisPhone()`, so no test ever writes to the phone's file. Part 2 adds it, parts 3 and 6 use the name.
- Part 3 delivers `AgentMemory.instructions(_ memory: TasteMemoryStore) -> String`: the rules about remembering, the notes and the blocked names. Part 2 puts it behind its own instructions with every request and takes “Leave … memory alone unless asked to change them” out. It's empty in a private session.
- Looking back is a `DJAction`, `lookBack`, answered in `stage` straight away. Part 2 lets its answer through to the model also with a service whose songs are hidden: it only holds what was said in this conversation.
- Pi has let go of the file before `commit` carries anything out, so forgetting can write it anew. The turn that says “forget that” is in the file by then and goes as well.
- `AgentMemory.forget(_ words: String, in conversation: ConversationStore) throws` takes the turns about something out, with what Juju answered about it. Part 6 calls it with the note's text when somebody deletes a note under What Juju remembers.
- A block that names nobody (“never play this song”) gets its title from the player, so its line stays on the phone.
- `Turn` got `done`, because “save that” and “Done.” say nothing about what was saved. What's stored of a turn after `keep` is all in `said`, `done` and `answer`. Tool results are never copied.
