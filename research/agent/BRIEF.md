# One agent for everything somebody says

Juju is a native iOS AI DJ (SwiftUI, Swift 6 strict concurrency, iOS 26 target). The code still calls it Mai. Start with [AGENTS.md](../../AGENTS.md) and [the page about the harness](harness.md). They're current, and that page is what the owner read before writing this, on the evening of 24 December:

> Just read through. I don't think the app should deterministically determine what to do based on a keyword such as skip. I'd rather it be an agent all the way. Tools for searching, finding and stuff needs to be built ofc.

> Get Astra subagent to work on this

What they said earlier about the same thing:

> No don't build a loop. The agent itself should be smart enough to use the tool as much as it likes no? If we give it powerful basic tools then it should be able to perform very well on many open ended tasks! And perform well ood

> Important to make the harness elegant, simple and easy. If it's easy for us it's easy for the agent! Bitter lesson!!!

> Really make it compact and elegant. Fully optimize the codebase to be verifiable agentically.

## What that means

Today a sentence goes down a long chain in `MaiOrchestrator.take(_:)`, and word lists and regular expressions decide what it's about. A model only sees what's left. That chain goes. **Every sentence, typed or spoken, goes to the agent, and the agent decides, with tools.** The agent is ChatGPT when the listener has connected it, and Apple's model on the phone otherwise.

**Take away more than you add.** About 5,000 of the 16,000 lines in `Mai/Services/Agent` are there to guess what a sentence wants: `PlayerCommand`, `SmallTalk`, `FollowUp`, `MemoryCommand`, `SettingCommand`, `SetPlan`, `Sequence`, `Compound`, `Years`, `Question`, `Twist`, `Ceremony`, `Emoji`, `Understanding`, much of `Occasion`, `SongRequest`, `SongClue`, `OnDeviceFoundationAgent`, and long stretches of `MaiOrchestrator`. Count the lines before and after.

What stays outside the agent:

- **`Care` comes first.** Somebody in trouble never depends on a model and never reaches one. Nothing of it is kept.
- **Buttons, the lock screen, headphones and Siri's shortcuts** act at once. They aren't language.
- **The app's checks**, whichever model asks: only real songs, limits and blocked artists, nothing twice, the draft that becomes the queue once, what a service's terms allow, a private session. They stop things. They don't guess what somebody meant.

Knowing music isn't guessing what somebody wants. A tool may use everything the app knows (`StyleBook`, `Topic`, `Direction`, playlists by name, Apple's search, which finds songs by a line of their lyrics) to turn the agent's “what” into songs. It just never gets to read the whole sentence and decide something else.

## The tools

Few, and each does a whole job. One list, written once, for both models. Today it's written twice. Names and arguments that a small model can't get wrong: fixed choices where there are choices, the listener's own words where there are words. A draft to argue with, not a specification:

| Tool | For |
| --- | --- |
| find | Look for songs and say what there is: style, artist, album, year, a line of lyrics, songs like this one, liked songs, what played last Saturday |
| play, add, remove | What plays now and what waits: how much, where, which |
| player | Pause, go on, next, back, louder, repeat, shuffle, stop at a time |
| about | Facts on a song: who wrote it, when, whose cover. A small model must not make these up |
| remember, forget | What they tell Juju about themselves, hearts, blocked artists |
| app | Everything on the screen: lyrics, dancing, Juju's looks, the voice, the music source, a private session |

Answers in plain sentences that a model can act on. An answer never shows a model what it may not see, see below.

## What I measured before writing this

Apple's model on this Mac (M2 Ultra), greedy, with only `player` (a fixed list of actions) and `play`:

| They say | It does | Right? |
| --- | --- | --- |
| skip | previous song, three times out of three | no |
| skip this and turn it up a bit | louder, previous song | half |
| næste | next song | yes |
| pause, louder please, stop in 20 minutes, can you go back a song | as asked | yes |
| who wrote this | plays Dave Brubeck, then says he wrote it | no |
| i love this one | plays it again | no |
| start forfra | plays “forfra” | no |
| what's the capital of peru | plays “Lima”, and answers Lima | half |

The first call after a while took 10 seconds, because the model has to be loaded. After that a tool call came after 1.3 to 1.8 seconds, and the closing sentence took another 1.2, which nobody needs when the app says what happened. The Mac was very busy at that moment, so measure the times again before you rely on them. So how good this gets on the phone is a question of tools, words and what you leave out. If that isn't enough, Apple lets apps train an adapter for its model, and the tests below are thousands of labelled sentences. Say what that would cost before you do it.

What earlier work found out about Apple's model:

- It uses tools well when they're few and each does the whole job. Look-ups that return long lists confuse it.
- It's bad at several steps in a row, at counting places in a list, and at stopping when it's done.
- Every extra field in a tool gets filled in, needed or not, and numbers in an example get copied into the answer. So: few fields, and no numbers in descriptions.
- More about it is in `research/dj/mind/HANDOVER.md`. Files and ownership have changed since, so this brief counts wherever they differ.

## Measure, then decide

- `./verify ask --file FILE` says sentences to the real app with Apple Music's real catalogue and prints what it did, with every step of the model. `./verify ask "skip" "who wrote this"` does it for a few. It brings its own simulators and works in your copy.
- `research/dj/requests/release.txt` has 202 everyday requests, `queue.txt` 51 about the queue. What today's app does with them is in `before/`, 1.2 and 4.5 seconds for the middle one. **Neither may get worse in what comes out.** Slower is fine where a model now decides, but say by how much.
- The tests know what thousands of sentences mean (`WordingTests`, `PlayerCommandTests`, `TalkingTests`, `EverydayRequestsTests`, `MoodShelfTests` and others). Where they pin words to a command, turn that knowledge into sentences for the agent before the tests go with the code.
- Write at least 100 sentences yourself that nobody prepared for: odd, long, half Danish, two wishes in one, corrections, mishearings. That's what the owner means by “ood”. The agent has to be better there than today's app. Run today's app on them first.
- This Mac has one copy of Apple's model, so requests that need it take turns, also between simulators. All 253 take well over ten minutes that way. Work with a few dozen that finish in a minute or two, and run everything at the milestones.
- There's no real ChatGPT account here. `FakeOpenAI` in the tests stands in for the connection. You are a large model yourself: read the prompt and the tools as if you had to work with them.

## Rules that must still hold

- **Terms**: `MusicService.terms` says what a model may see (`models`) and what may leave the phone (`sharingTaste`). With Spotify no model sees a song. With Apple Music and a ChatGPT login, likes and history never go to OpenAI, so “play my liked songs” is done by the app and the answer to the model has no titles in it. Only what a model said itself goes back to it with the next question (`Exchange.isFromModel`). `TermsTests`, `ChatGPTAgentTests` and `ChatGPTRoutingTests` keep this true.
- **A private session** sends nothing to OpenAI and leaves nothing behind.
- **Juju says what really happened**, never what a small model believes it did. A large model may answer questions in its own words.
- **Data protection and the EU AI Act** apply: send as little as the task needs, and tell me exactly what now goes to OpenAI that didn't before, so the privacy page can say it.
- **When there is no model** (Apple Intelligence off, a language it can't, or it refuses), the words are what to look for: `play(what: the sentence)`. No second router. Say plainly, once, what's missing.
- Danish and English both have to work, and short replies like “no, the other one” have to work with what was said before.
- While it thinks, the music goes on and the screen says so. What's said meanwhile replaces what was asked before.

## Files

- Everything in this project is uncommitted and shared. Never stash, reset or delete what somebody else made. Don't commit. Code like the code around it: small, readable, short plain comments that say why, no dead ends, no switches.
- **Yours**: `Mai/Services/Agent/**`, `Mai/Services/ChatGPT/**` where the tools need it, in `MaiOrchestrator.swift` everything from “Conversation” to “Timers and Games” and “Inline Implicit Intelligence Router”, the tests of all that, `MaiTests/AskTests.swift`, `research/agent/**`, and the rows about models in `AGENTS.md`. I keep my hands off these until you're done.
- **Mine**: the players and accounts (`Mai/Services/Music/**`, “Core Transport Handlers”, “Autonomous DJ Flow”, “Adaptive Background Playback Monitor”), `Mai/UI/**` with the privacy texts, `verify`, `project.yml`, releases. If you need a change there, make it small and tell me.
- **Not now**: the page that shows the agent what Juju remembers (`research/memory/BRIEF.md`). The owner wants that later. Leave room for it.
- Work in a copy: `rsync -a --exclude build --exclude .git --exclude bridge /Users/kristianernst/.t3/projects/mai/ /tmp/juju-lab-agent/`. `./verify` there builds in the copy. Leave other simulators, the phone, and ports 8765 and 18768 alone. The Mac stays muted. Never print what's in `bridge/.env`.
- Copy your files back in one go when `./verify all` is green in your copy. Compare each file with the project again first, and merge.
- Commands should finish in about a minute. Split what takes longer and run the parts side by side.
- You may start up to four helpers of your own for parts that don't depend on each other, each with its own files.

## When you're done

- `research/agent/harness.md` describes what's there now, as short as it can be. It's the page the owner reads in Sidekicks, so write it for them.
- `research/agent/HANDOVER.md`, one page: the numbers before and after (right answers, seconds, lines of code), what you tried and dropped, what the small model still gets wrong, and what now goes to OpenAI.
- Your last message, under 200 words, in plain language: what changed for somebody who talks to Juju, the numbers, what surprised you, and what only the owner's phone can show.
