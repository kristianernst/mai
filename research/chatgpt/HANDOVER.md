# Continue with ChatGPT: handover

23 December 2026. Built in `/tmp/mai-lab-chatgpt` and merged with the project as it was at 09:56.

Sign in with ChatGPT in Profile, and “Ask anything” means anything. Everything here ran against a fake OpenAI. **Nobody has tried it with a real account yet.** That is what the [phone checklist](#phone-checklist) is for.

## Wiring

The new files compile without touching anything else, so the project keeps building. One patch switches the feature on:

```bash
cd /Users/kristianernst/.t3/projects/mai
patch -p1 --dry-run < research/chatgpt/wiring.patch   # look first
patch -p1 < research/chatgpt/wiring.patch
/opt/homebrew/bin/xcodegen generate
```

If only `MaiOrchestrator.swift` no longer fits because it changed again, apply the rest and wire that file by its words. The script writes nothing unless every passage is there:

```bash
python3 research/chatgpt/wire.py Mai/Services/Agent/MaiOrchestrator.swift
```

| In the patch | What it does |
| --- | --- |
| `MaiOrchestrator.swift` | Owns `chatGPT`, sends questions and hard requests to it, keeps private sessions off the cloud |
| `ConversationView.swift` | One modifier for the line below an answer, and smaller type for long answers |
| `CompanionChoices.swift` | The card, below Voice |
| `PrivacyView.swift` | What goes to OpenAI, and one sentence that was no longer true |
| `ChatGPTRoutingTests.swift` | New. It needs the orchestrator's new parameter, so it comes with the patch |

| New file | What it is |
| --- | --- |
| `Mai/Services/ChatGPT/LoopbackCallback.swift` | The address at 127.0.0.1 that catches the sign-in |
| `Mai/Services/ChatGPT/ChatGPTSignIn.swift` | OAuth: page, PKCE, tokens, checking the ID token, revoking |
| `Mai/Services/ChatGPT/ChatGPTAccount.swift` | The account, the Keychain record, problems, choice of model |
| `Mai/Services/ChatGPT/OpenAIResponses.swift` | Streaming client, shared by the plan and the API key |
| `Mai/UI/Profile/ChatGPTCard.swift` | Card, button, first-time confirmation, the line below an answer |
| `ChatGPTLogo.imageset` | OpenAI's own files from the sign-in guide, unchanged |

`CloudAPIAgent.swift` is replaced. Its old initializer still works.

### Two things the lead has to know

1. **`Care` has to stay first in `take`.** Today it does, and nothing of it reaches ChatGPT, neither directly nor as an earlier exchange. `testTroubleNeverReachesChatGPT` watches over that. The instructions also tell the model to be kind and point to emergency help, in case something slips through.
2. **iOS still says “Mai” Wants to Use “openai.com” to Sign In.** That prompt uses `CFBundleName`, which is `$(PRODUCT_NAME)` in `project.yml`. Set it to `Juju`. Spotify's sign-in has the same prompt.

## How it decides

- Everything Juju's own code settles stays there. That still comes first.
- Song credits come first. ChatGPT is asked only when they say nothing, and never with Spotify, because it may not know which song is on.
- Your `answer(question:)` is where ChatGPT comes in. A question gets no music tools, so it can't start a song. Without ChatGPT, or when it stays silent, Juju shrugs as before.
- News, sums and concerts go to ChatGPT too. `SmallTalk` says it can't do those, and with a plan it can.
- A question of six words or more isn't looked up as a song title first. That saves a search, and the answer doesn't need the music bridge. Shorter ones, such as “What Is Love”, still are.
- A music request the code can't settle goes to ChatGPT with the catalogue tools. If that fails, the on-device model takes over, as before signing in.
- ChatGPT never plans music by itself in the background. OpenAI wants separate consent for that, and it would need the listening history.
- With an API key alone, questions go to OpenAI as they did before, without web search. With both a key and a plan, the plan answers and the key keeps planning and speaking. A plan that hits its limit never falls back to the key, because that would cost money without asking.
- Danish answers are shown, not spoken. Juju's voice only speaks English.

## What is sent

| | YouTube Music | Spotify |
| --- | --- | --- |
| The question, today's date | yes | yes |
| Earlier exchanges, at most four | both sides | only the listener's words |
| The song that's on | yes | no |
| The kind of music asked for, such as “slow jazz” | yes | yes, unless it names an artist |
| Songs found for a request | yes | no, the model only names what to look for |
| History, likes, notes, blocks, time of day, motion | no | no |

Nothing is sent in a private session. Leaving one now clears the conversation, because its words would otherwise have gone along with the next question.

Tokens, name and email sit in one Keychain record that stays on this iPhone and out of backups. Signing out deletes it first and revokes at OpenAI after that. A random device number and the registration's ID stay, because OpenAI asks for both at the next sign-in. Logs hold only the status, error code, model, time and request ID.

## Measured

| What | Result |
| --- | --- |
| Loopback listener opens | 7 and 8 ms |
| Code caught while the page is open, from an HTTPS page | yes, and the sheet closes by itself |
| Same after 45 s in the background | yes, on the same port |
| Reachable from the network or over IPv6 | no |
| Stray requests: icon, wrong path, wrong state, TLS | turned away, and the sign-in still works |
| Test questions that leave the song alone | 75 of 75: 70 go to ChatGPT, 5 Juju answers by heart |
| Requests sent while a limit lasts | 0 |
| Release build | succeeds, without the stub and the fake server |
| Longest answer, about 45 words | fits closed, half open and closed with large text |

Real speed is unknown. The fake answers in about 1.2 s, but most of that is its own pause. After 20 s Juju gives up.

**Tests.** 40 new ones in five classes, all green. They cover every row of OpenAI's error table, forged ID tokens, renewal, private sessions, Spotify and routing.

Around them, 7 existing tests fail, in `ConversationTests` and `TimedSetTests`: crates, vocals, timed sets, Siri and taking turns with Spotify. They fail the same way without the patch, so they come from the project as it is right now. At 08:55, before those changes, all 347 tests I ran were green. I left out the benchmarks and the tests of Apple's model.

## Look at it in the simulator

```bash
python3 research/chatgpt/fake_openai.py
xcrun simctl spawn "$SIM_UDID" defaults write com.mai.agent MAI_CHATGPT_SERVER http://127.0.0.1:18444
```

That gives the whole journey with a fake sign-in page. `curl http://127.0.0.1:18444/next/limit` spoils the next answer, and `busy`, `ineligible`, `ended` and `cut` work too. Without a server, set `MAI_CHATGPT_STUB` to `on`, `off`, `limit`, `plan`, `welcome` or `before`. Both exist only in debug builds.

Screenshots are in [screens](screens).

## Phone checklist

In this order. Stop at the first step that fails and note the message on the card.

1. Profile → Juju → **Continue with ChatGPT**. iOS asks once, then OpenAI's page opens.
2. Sign in and allow Juju to use the plan. The sheet closes by itself and “You’re using your ChatGPT plan” appears. **This is the step the simulator can't prove.**
3. Play a song and ask “Why is this song so sad?”. Count the seconds until Juju speaks. Under three is good, over five is too slow.
4. Ask “Who plays the drums here?”. Juju should say when it isn't sure.
5. Ask “Is this artist on tour this year?”. A source should appear below the answer. Tap it.
6. Ask for something hard: “something my dad would like, he was in the navy”. A new song should start.
7. Ask something in Danish. The answer is shown, not spoken.
8. Say “private session”, ask a question, then “end private session”.
9. Sign out in the card's menu, then sign in again. This time leave for Mail while OpenAI's page is open, wait a minute, and come back. It should still finish.
10. Look in ChatGPT → Settings → Usage. Juju should be listed there under that name.
11. If Spotify is connected, switch to it and ask “Why is this song so sad?”. ChatGPT should say it can't see which song it is.

To see why something failed: Console on the Mac, filter `subsystem:com.mai.agent category:OpenAI`.

## Open risks

- **Is Juju allowed to use this route?** OpenAI offers it for open-source and locally run apps. Juju runs on the listener's own phone, and since 25 December 2026 the code is open source under the MIT licence. That fits both words. OpenAI could still see an app from the store differently, so ask through its interest form before strangers get it.
- **General questions.** The terms allow the plan “only for the application they connected” and not for “unrelated requests”. I read that as a ban on passing access to other tools, not on asking a DJ about wine. OpenAI may see it differently.
- **One listener per plan.** Someone else's words must not use the owner's plan. Juju can't tell voices apart, so at a party that is up to the owner.
- **Web search and tools** depend on the model and the workspace. If OpenAI refuses web search or the reasoning setting, Juju leaves it out and asks again. If it refuses the music tools, hard requests go to the on-device model.
- **Which model.** The account's list decides: Terra first, then Luna, then OpenAI's own order. Juju reads it again after every start and when a model is gone. I couldn't see a real list.
- **Safari's “Not Secure Connection Warning”.** If that setting is on, iOS may warn before the page returns to 127.0.0.1. I couldn't test it.
- **GDPR and the EU AI Act.** Consent, purpose, data and deletion are covered in the app. If Juju is ever published, it also needs a privacy notice that names OpenAI as recipient, and an age limit. OpenAI doesn't allow data from children under 13 or the local age of consent.

## Found along the way

- **`gpt-4.1-mini` shuts down on 14 January 2027.** The API key used it. It now uses `gpt-6-luna`, which OpenAI names as the replacement. Not tried with a real key.
- **`gpt-4o-mini-tts` shuts down on 6 January 2027.** That is the voice with an API key, in `VoiceOutputEngines.swift`. After that Juju falls back to its own voice. Not mine, so not changed.
- With Spotify, an API key and a failing on-device model, Spotify's songs could reach OpenAI. That is closed now.
- “How old is the singer?” was taken for “older” and started Dolly Parton, signed in or not. The patch fixes that for everyone.
- “What is she singing about?” reads out the current line instead of the meaning, because `CreditQuestion.line` matches before `.meaning`. Not mine, so not changed.
- “Is the microphone on?” now also says that what you ask can go to ChatGPT, once someone has signed in.
