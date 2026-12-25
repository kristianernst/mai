# Connecting your own DJ

[Juju runs Pi on iPhone](phone/README.md). The connected model still needs internet. Swift talks directly to OpenAI using the listener’s ChatGPT plan or OpenAI API key. The sign-in callback runs on the phone. There is no separate AI server to install.

## Music without a Mac

Apple Music is the standard build’s only music service. MusicKit runs on the iPhone, so listening needs no Mac or bridge. You need a Mac to build the app. Enable MusicKit for the App ID and check playback with an Apple Music subscription on a real iPhone. See [setup](../../README.md#build--install-on-iphone).

Other services are only in [personal builds](../../README.md#other-services-for-personal-builds). There, Spotify connects to the Spotify app while the service is open, and YouTube Music search opens outside Juju. Juju cannot control that queue. Playing YouTube Music inside Juju still needs the bridge. [YouTube’s API policies](https://developers.google.com/youtube/terms/developer-policies) prohibit separating audio from video and using a background player. The phone search does neither.

## What a connection gives you

- [Pi’s subscription list](https://pi.dev/docs/latest/subscriptions) describes what users can connect in Pi. Embedding the [agent core](https://github.com/earendil-works/pi/blob/main/packages/agent/README.md) gives Juju a tool loop. Each provider needs a supported mobile connection of its own.
- Use [Juju’s existing ChatGPT sign-in](../../Mai/Services/ChatGPT/ChatGPTSignIn.swift). It asks separately for ChatGPT plan permission and calls the Responses API directly. A Codex app-server process is unnecessary. Check [eligibility](https://developers.openai.com/siwc/token-sharing-open-source/) and verify an actual inference request before promising access.
- Claude: only with an API key. [Anthropic doesn’t let other apps](https://code.claude.com/docs/en/legal-and-compliance) offer Claude login or use somebody’s Pro, Max or Ultra plan. [Signing in with Claude](https://platform.claude.com/docs/en/manage-claude/oauth-apps/sign-in-with-claude) shares a name and email and nothing more. [Linked billing](https://platform.claude.com/docs/en/manage-claude/oauth-apps/linked-billing) needs a server and excludes those plans.
- Gemini: only with an API key. [Google’s pilot](https://aistudio.google.com/docs/google-ai-plan-in-other-apps) lets AI Ultra subscribers use their plan in seven named apps until 9 January 2027. Pi is one, Juju isn’t. [The API terms](https://aistudio.google.com/docs/terms) require billing for people in the EEA, Switzerland and the UK, and exclude apps that under-18s are likely to use.
- Apple’s larger model: no sign-in, key or cost to the developer, from iOS 27. [`PrivateCloudComputeLanguageModel`](https://developer.apple.com/documentation/foundationmodels/adding-server-side-intelligence-with-private-cloud-compute) takes tools, and each person has a daily limit. It needs the [Small Business Program and Apple’s permission](https://developer.apple.com/private-cloud-compute/). Without that it refused Juju on 24 December 2026, so nobody has measured it on our requests yet.

These were checked on 25 December 2026. Whichever is used, ask before the first request goes there, show which account pays, and name the provider in the privacy notice.

## A trace worth saving

[This run](pi.json) uses Pi’s real agent loop, a scripted model and made-up songs. It records only the authored turns, ordered calls with arguments, synthetic observations, expected player order and a flag for rejected actions. The first turn selects two songs, the Danish correction inserts a third, and an expired reference must leave the order intact. The Swift test replays the calls through a fake provider and checks the actual app queue. It caught an erroneous fallback to a title search. This tests tool handling. It establishes nothing about model quality or real login.

For development with Node, Bun and the global npm installation of Pi 1.4.0, run these from the project root.

```sh
node research/agent/pi.mjs | cmp - research/agent/pi.json
research/agent/try-agent pi ChatGPTRoutingTests/testPiReplayChecksTheQueueAfterEachTurn
python3 research/agent/examples.py > /tmp/juju-examples.jsonl
```

[The exporter](examples.py) uses authored labels only. The 438 distinct examples decode as 17 actions. It skips exact normalized overlap with the three evaluation lists. The replay, rejected calls, benchmark outputs and real conversations stay outside that export. Review for paraphrases and incorrect labels and reserve a fresh blind set before training.

If listener examples become useful, ask separately before capture. Keep them local, time-limited, inspectable and deletable. Exclude private and Care turns, credentials, audio, hidden reasoning, account details, library data and catalogue payloads. Treat free text as sensitive even without a name. Save minimal state, the tool version, decisions, observed effects and later corrections. A staged change is never proof of success. Keep failures for evaluation. Check [OpenAI](https://openai.com/policies/services-agreement/) and [Anthropic](https://www.anthropic.com/legal/commercial-terms) terms for the actual account and task before any reuse of model output. A supervisor could grade permitted examples offline in the future. No production capture or training is enabled.
