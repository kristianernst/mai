# Juju

A native iOS AI DJ (SwiftUI, Swift 6 strict concurrency, iOS 26 target, Xcode 27.2). It was called Mai, and the code, folders and bundle ID (`com.mai.agent`) still are. [README.md](README.md) says what it does, [research/agent/harness.md](research/agent/harness.md) how its agent works.

## Prove it

Nothing is done until a run says so. One command does it, with a short answer and a true exit code:

| Command | What it proves |
| --- | --- |
| `./verify` | It builds, and the tests that know what you changed pass. Where no test knows a change, all of them run |
| `./verify all` | Every test passes, side by side, in about two minutes |
| `./verify QueueAgentTests` | One class, or `Class/testName` |
| `JUJU_PERSONAL=1 ./verify all` | The same for a personal build, the only one with Spotify and YouTube Music |
| `./verify ask "play jazz" "add another hour"` | What the whole app really does with a sentence: song, queue, the model's steps, Juju's answer. Real harness, real small model, Apple Music's real catalogue, no sound. `>>` joins sentences of one conversation, `--offline` needs no network |
| `./verify ask --file research/dj/requests/queue.txt` | The same for a list of requests |
| `./verify talk "i love soul >> add that to your memories"` | The same with a real large model connected, each answer and the notes included. It runs on the plan of whoever is signed in to Codex on this Mac, so only a few conversations at a time. [How close it is](research/agent/talk/README.md) |
| `./verify screens` | Pictures of the real screens. Look at them |
| `./verify phone` | A Release build for a real phone |
| `./verify size` | Whether the code grows: its lines by folder, without blank lines and comments |

It has its own simulators, so several agents can run it at once, also from copies of the project. The logs are in `build/verify`. To drive the app by hand, use the [verify-mai skill](.agents/skills/verify-mai/SKILL.md).

What only a real phone can show: Apple's player, the subscription and the library of Apple Music, the camera, the microphone, heat. Say so instead of claiming it.

## Where things are

- `Mai/Core/Music/MusicService.swift`: each music service described once, with what it can do and what its terms allow.
- `Mai/Services/Music/<service>/`: its catalogue, player and account, behind `MusicProvider` and `MusicAccount`. `Mai/UI/Music/`: its screens.
- `Mai/Services/Agent/MaiOrchestrator.swift`: the path from a sentence to music. `QueueTools.swift` and `CloudAPIAgent.swift`: the agent's tools for the small and the large model. `ConversationStore.swift` and `PhonePi.swift`: what was talked about, in a file on the phone. `AgentMemory.swift`: what Juju keeps of it.
- `Mai/Core/Ranking`, `Mai/Core/Songs`, `Mai/Core/Memory`: choosing songs, knowing songs, remembering.
- `Mai/UI/Companion`, `Mai/UI/Dance`, `Mai/UI/Space`: Juju, dancing, the worlds behind it.
- `project.yml` is the project, with Apple Music only. `project-personal.yml` adds the other services for a copy of your own. `Mai.xcodeproj` is generated and not in git.

## Rules, and what enforces them

| Rule | Enforced by |
| --- | --- |
| Only the music layer knows a service by name. The rest asks `provider.service` | `MusicLayerTests.testOnlyTheMusicLayerKnowsServicesByName` |
| A service whose terms close can't be chosen from that day on, and a published build only has what may be published | `MusicLayerTests.testTheTermsDecideWhatCanBeChosen` |
| Every player has what Juju says is next, whatever ends or changes meanwhile, and follows the lock screen | `MusicLayerTests`, for each entry in `decks()` |
| Songs that a model may not see never reach one | `ChatGPTAgentTests.testNothingOfSpotifysReachesTheModel`, `QueueAgentTests.testWithSpotifyChatGPTSeesNoSongs` |
| What somebody likes only reaches OpenAI where the service the song is from allows it. Their own AI sees what’s on, but never the list of what they like, also while it plays | `TermsTests`, `ConnectedTurnTests.testNobodySeesWhichLikesPlay` |
| Juju never talks over a song where that isn't allowed | `AppleMusicTests.testJujuNeverTalksOverASong`, `MusicLayerTests.testJujuIsQuietAsSoonAsSomebodyPressesPlay` |
| A small model can't do what nobody asked for, and nothing goes when nothing comes in for it | `QueueAgentTests` |
| Whoever is in trouble reaches no model, and nothing is kept, not even the songs Juju plays then | `ChatGPTRoutingTests.testTroubleNeverReachesChatGPT`, `ConnectedTurnTests.testSongsForAHardMomentAreNobodysBusiness` |
| A private session sends nothing and leaves nothing behind | `ChatGPTRoutingTests`, `FindItAgainTests`, `PrivacyTests`, `ConnectedTurnTests.testMusicFromAPrivateSessionIsNeverSeen` |
| Every song says who may know about it before the player hears of it. A new way to bring in songs calls `keep` for what somebody chose, or `follow` for what Juju adds | `ConnectedTurnTests.testMusicThatStartsLateIsKnownToNobodyElseEither`, `ConnectedTurnTests.testWhatWasChosenInPrivateStaysThere` |
| Nothing goes to OpenAI that the privacy page doesn't name. When that changes, the page, the ChatGPT card and [PRIVACY.md](research/agent/conversation/PRIVACY.md) change first | `PrivacyTests.testNothingGoesAlongThatThePageDoesNotName` |
| Whoever connected their AI when it got less is asked before anything goes out. When it gets more, `AppSettings.sharing` needs another name | `ConnectedTurnTests.testNothingGoesOutBeforeTheyAgree` |
| The conversation holds only what somebody and their AI said to each other, never what the phone says or finds | `PrivacyTests.testWhatThePhoneDoesByItselfStaysOutOfTheConversation` |
| What's deleted, forgotten or too old is gone from every file of the conversation, also when Juju was just answering | `PrivacyTests` |

Add a row when somebody has to correct the same thing twice, and enforce it with structure first, then types, then a test whose message says what to do.

## Judgement

- Small, readable code with short plain comments that say why. Take away more than you add. No dead ends, no switches nobody uses. As at tinygrad, a refactor is a clear win or it doesn't happen, and saving line breaks isn't one.
- Every test means something: it catches a mistake somebody would care about, and you've seen it fail. How long it is doesn't matter.
- Words in the app are plain and true. An animation has to be perfect or it stays out.
- The work is on the branch `juju`, and others work in this folder at the same time. Never stash, reset or delete what you didn't make. Commit only when asked, and push only when asked: the repository is public.
- Never print what's in `bridge/.env`. Leave port 8765, the tunnel and the owner's phone alone.

## To add a music service

1. Describe it in `MusicService.swift`: who plays, what the queue can do, and what its terms allow, with where that's written.
2. Write its `MusicProvider` in a folder of its own. Whatever it can't do has an answer already. With an account, add a `MusicAccount`, and put both into `MusicSources.live`.
3. Add its player to `decks()` in `MusicLayerTests`, and its page to `MusicSourcePage`.
4. `./verify all`, then `./verify ask` with a few real requests.
