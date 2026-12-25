# A memory the agent can use, in the smallest harness that does it

Juju is a native iOS AI DJ (SwiftUI, Swift 6 strict concurrency, iOS 26 target). The code still calls it Mai. An earlier Astra built its dreaming, and `research/dreaming/HANDOVER.md` says how that works. Today its agent can change the queue, but it can't look into the memory: “make a playlist like what I listened to last saturday” searched for songs called “last saturday”. You give it that memory.

The owner, on 24 December:

> yes give the agent access to the memory. We talked about analyzing how Claude code and others do this “dreaming” and such for memorization.

> Use astra for this. Important to make the harness elegant, simple and easy. If it’s easy for us it’s easy for the agent! Bitter lesson!!!

> No don’t build a loop. The agent itself should be smart enough to use the tool as much as it likes no? If we give it powerful basic tools then it should be able to perform very well on many open ended tasks! And perform well ood

So the measure is not only whether it works. It's whether somebody who has never seen this code understands the whole harness in five minutes, and whether it handles what nobody thought of. **Take away more than you add.** No new grammar, no list of phrases, no special case for a weekday. The model does the language. The app holds the facts, checks the result and does exactly what it was told.

## How others do it (primary sources, read today)

- **Claude Code**: plain files that a person can open and edit. One index, `MEMORY.md`, “one line per memory”, is in every session, up to 200 lines or 25 KB. Everything else is read on demand with the ordinary tools. The agent writes notes itself while it works. https://code.claude.com/docs/en/memory
- **Anthropic's layers**: transcripts as the ground truth, notes, structures made from both, and a small layer that's loaded into every session. Dreaming is the offline pass that corrects notes and moves the important ones up. Rigid rules hurt (“record only failures” cost 0.234 of reward), and more notes weren't better: 413 files did worse than 10. https://www.anthropic.com/research/components-of-agent-memory
- **ChatGPT**: memory is synthesised in the background and relevant parts go into each chat, with a summary page to see and change it. https://openai.com/index/chatgpt-memory-dreaming/
- **pi**: four tools and a prompt under 1,000 tokens. “if I don't need it, it won't be built.” State lives in files both sides can read. https://mariozechner.at/posts/2025-11-30-pi-coding-agent/

## The idea to start from

**One page, read by the person and the agent alike.** Plain lines, the newest first, worked out from what's stored and never stored a second time:

```
They told you: “my sister can't stand country”. Never play Nickelback.
You noticed: lo-fi on 6 evenings.
Sat 19 Dec, 20:10 to 21:50: 24 songs, disco and dance pop. ABBA, Chic, Robyn. Liked Dancing Queen, September.
Thu 17 Dec, 18:30: 10 songs, jazz. Miles Davis, Chet Baker. Liked Blue in Green.
```

The page is in front of the model with every request, like the queue is today. A model that reads “last saturday”, “i lørdags” or “the party the other day” finds the line and writes “Sat 19 Dec” where a tool asks **what**. The app takes that at its word and has the songs. “like Sat 19 Dec” is that evening and more of its kind. That's the whole lookup. Dreams already write the “you noticed” lines, counted and never rewritten.

Writing is one more small tool: remember this, in their words. Forgetting takes a line away. Everything else stays the four tools there are (add songs, play something else, remove songs, player).

**Start small.** Get the page and the lookup working end to end with Apple's model and measure it on `requests.txt`. Only then look at what can be taken away. If you find something simpler that measures better, do that instead and say why. Do the work yourself, without subagents.

## What I'd like you to question

- **Two sets of tools.** `QueueTools.swift` describes them for Apple's model in `Tool` structs, `CloudAPIAgent.swift` again as JSON for ChatGPT. One list, written once, would do for both.
- **The gate.** `QueueTool.concerns` and its neighbours are a page of regular expressions that decide who gets to see the agent. An honest rule could be: the app answers what it has understood to the last word, and the agent gets everything else. Measure it on the 202 everyday requests before you believe it.
- **The checks after the small model** (`isSaid`, `placed(as:)`, `wantsLess`, `named`, `places`). Each was added because of a measured slip. Keep those that still earn their place, and show which don't.
- `RecallIntent` finds one song somebody half remembers and does that well. Leave it, unless the page makes it unnecessary and you can show it.

## What Apple's model on the phone can and can't do (measured)

Few tools that each do a whole job work: 21 of 21 long-playlist requests in the app. It copies words well, and that's what the page relies on. It fills in every field it sees, copies numbers from examples, slips when it counts places, repeats itself and doesn't know when it's done. Two steps are fine, five aren't. A request takes 2.6 to 5 seconds on this Mac. Look up `SystemLanguageModel.default.contextSize` and keep the page small enough for the queue to fit beside it.

`/tmp/mai-probe/agent` has the little command-line bench it was measured with (`build.sh`, `try.swift`, `score.py`). Copy it, don't change it there. The whole Mac shares one copy of that model, so ask it one thing at a time.

## Rules that stay (GDPR, EU AI Act, and the services' terms)

- The page and everything behind it stay on the phone. **ChatGPT only gets to see it when the listener has switched that on**: `AppSettings.sharesMemory`, false by default, in the project already. Without it, ChatGPT gets no line of the page, no song and no artist from it, and the person's wish should still work if you can do that simply, for example by letting the phone's own model find the line.
- **Spotify** teaches nothing: it's never in the journal, and no model sees its songs. Songs from the page can be looked up on Spotify by name.
- Private sessions leave no line. What's deleted, blocked, expired or forgotten is gone from the page at once, everywhere, and doesn't come back. No model ever rewrites what they said.
- Music only. Nothing on the page guesses at mood, health, beliefs, family or who was there. What they told Juju stands there in their own words, because they said it.
- What Juju says it did comes from what really happened, never from the small model.

## Files

- Everything in this project is uncommitted and shared. Never stash, reset or delete what you didn't make. Write code like the code around it: small, readable, short plain comments, no dead ends.
- **Yours**: `Mai/Services/Agent/QueueTools.swift`, `Mai/Services/Agent/CloudAPIAgent.swift`, `Mai/Services/Agent/MemoryCommand.swift`, in `MaiOrchestrator.swift` the section “An Agent's Hands” with the lines that lead to it, a new file or two under `Mai/Core/Memory/`, `Mai/Core/Memory/Dream/**`, their tests, and `research/memory/**`. I keep my hands off all of these until you're done.
- **Mine**: Profile, privacy texts, settings, `project.yml`, versions, releases. The page will be shown in Profile under Memory, so give me its lines with an id for each and a way to forget one.
- Work in a copy: `rsync -a --exclude build --exclude .git --exclude bridge` the project to `/tmp/juju-lab-memory`, `/opt/homebrew/bin/xcodegen generate` there, your own DerivedData there, `nice -n 10 xcodebuild -jobs 8`. Your simulator is “Juju Lab Dreams” (480E9078-FB7D-4E17-A5AF-DBFB16AB5043). Leave the other simulators, the phone, and ports 8765 and 18768 alone. For music data use `http://127.0.0.1:18766`.
- **What changed since this was written** (0.12.0, 24 December): Apple Music is in and the dance is done, so nobody else works in these files now. `QueueTools.swift`, `CloudAPIAgent.swift` and `MaiOrchestrator.swift` are newer than what's quoted here, and [the page about the harness](../agent/harness.md) is current. Each service says in `MusicService.swift` what may be learned from it and what a model may see. Only what a model said itself goes back to it with the next question (`Exchange.isFromModel`), because what Juju says can give away what somebody likes. `TermsTests` keeps both true. Before you copy a file back, compare it with the project again and merge.
- Copy your files back in one go when they build and pass together with the rest. Don't run XcodeGen in the project folder. Don't commit.
- The Mac stays muted. Commands should finish in about a minute. Split what takes longer and run the parts side by side.

## Showing that it works

- `requests.txt` here has 24 requests about the made-up fortnight in `fortnight.json` (real songs, weekdays relative to today, `fortnight.py` explains it). The last six have nothing to do with memory and must not touch it. I keep a second set that you won't see, with things people say that neither of us prepared for, and run it at the end.
- `research/dj/requests/queue.txt`: 51 requests about the queue, all right today, 4.5 seconds for the middle one. `research/dj/requests/release.txt`: 202 everyday ones, 1.2 seconds. Neither may get worse.
- `./verify ask --file FILE` says them to the real app with Apple Music's real catalogue and prints what it did, every step of the model included. `./verify` builds and runs the tests that know what you changed, `./verify all` runs every one in two minutes. It brings its own simulators and works in your copy, too. To load the fortnight, look at `MaiTests/AskTests.swift`.
- Tests like the ones around them: plain sentences as names, quick, no network.
- `research/memory/HANDOVER.md`, one page: the whole harness as it is now, the numbers before and after, lines of code added and taken away, what you tried and dropped, what's left.
- Last message, under 200 words, in plain language: what the agent can do now, the numbers, and what surprised you.
