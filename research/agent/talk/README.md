# Talking to Juju with a real large model

```sh
./verify talk "i'm into soul these days >> add that to your memories >> what do you know about me"
./verify talk --file research/agent/talk/conversations.txt
./verify talk --model gpt-6.1-terra "play some jazz >> slower"
```

` >> ` goes between the turns. What you expect goes behind ` => ` and is printed next to the result. For every turn it shows what the model called, with what, and what it got back, what's on, what Juju said, and the notes when they changed. Nothing judges the answers: read them. It only fails when a conversation didn't get through or the model didn't answer. Then the phone takes over without a word, as in the app, and the turn says NO ANSWER.

A dozen conversations take a bit over a minute and some 250,000 tokens, nearly all of them Juju's instructions and tools, again with every answer.

It uses the plan of whoever is signed in to Codex on this Mac. So it's never part of `./verify all`, only one runs at a time, and no more than four answers are under way at once. Don't put anything personal in a conversation.

What it did with the app of 25 December 2026, before the conversation was remembered, is in [before.md](before.md).

## How it works

`TalkTests` starts the whole app in a simulator with Apple Music's real catalogue and a silent player. The app is signed in to ChatGPT as nobody, at an address on this Mac. That's [relay.py](relay.py), which `./verify talk` starts and stops. It listens on 127.0.0.1 only, on any free port, behind a random path.

For each request the relay runs `codex exec` once. The app's `instructions` replace Codex's own (`model_instructions_file`), and an output schema made from the app's tools allows only calls or a message. Codex's own tools, web search, project files, memories, plugins, skills and the owner's settings are off, it runs in an empty folder, and nothing of the session is saved. `--strict-config` makes it fail when a newer Codex no longer knows one of these settings.

Nothing in it knows how `CloudAPIAgent` works inside. The steps come from the requests themselves.

## How close it is to the real thing

The same: the model and its effort, Juju's instructions word for word, every tool with its description, the conversation, the app's 20 seconds for an answer and 60 for a turn, and everything the app does with it.

| Different | What it means |
| --- | --- |
| Tools are described in the instructions, and calls are written as JSON | A model is trained to call tools natively. It may do better in the app. Around the tools stand some 70 words of the relay's own |
| The schema is strict | The model can't give a wrong argument name or an action that doesn't exist. In the app it can, and Pi turns it down |
| Either calls or a message | In the app a model can say something and call a tool in one answer |
| From the second request of a turn on, the input is one text with the calls and results marked | OpenAI gets them as separate items |
| No reasoning items | In the app the model gets its own sealed reasoning back within a turn. At low effort that's little: 931 tokens in 286 answers |
| No streaming | The answer comes at once. The app waits for the end anyway |
| No web search | With a ChatGPT plan the app offers it, so questions about news can't be judged here |
| About 3.5 seconds an answer, one of them for starting Codex | Seconds say nothing about the app. A long turn can run into the 60 seconds here and not in the app |
| `gpt-6-luna` | That's what the app asks for with an API key. With a ChatGPT plan it takes Terra first: `--model gpt-6.1-terra` |

Codex also puts `~/.codex/AGENTS.md` in front of the model if there is one. On this Mac it's empty.
