# How Juju handles a request

With a ChatGPT plan or an OpenAI API key, [Pi runs inside Juju](phone/README.md). The model runs at OpenAI. Swift keeps the credentials, makes the network requests, checks tool calls against the music service’s rules and controls the player. No Mac is needed for the agent.

## Connected requests

1. `submitSteeringUtterance` checks for distress and requests for privacy on the phone. Taps, selected recordings and fixed shortcuts go straight to their intended actions.
2. Every other sentence, including “skip” or “don’t skip it”, goes to `connectedRequest` before local command matching. Only the model decides which tools to call. It can also answer a question in words.
3. `PhonePi` creates a fresh JavaScriptCore context for that turn. Pi validates calls and runs them in order. Swift gives the model the results. A search can lead to another search.
4. `perform` takes a `DJAction` and its argument. Juju stages changes to the queue and defers controls, settings and memory changes. Where allowed, nine catalogue tools return numbered songs. `put_songs` accepts those numbers or names, which the app checks. Numbers expire at the end of the turn.
5. The model gets up to 30 calls and 60 seconds. A new request or a privacy change cancels unfinished work. A completed request with only rejected actions leaves playback alone. A connection failure discards the draft and hands the original request to local handling.

The model sees the date, this request, playback status, queue size and up to four previous connected requests. When the service allows it, the prompt can also include the model’s own answers and public search results. The app keeps local replies, current and queued titles and private library results out of the conversation. A listener can still type a song name.

Automatic mixes use a separate path. A ChatGPT plan answers only listener requests. With an API key the app can also ask for a mix when the service allows sharing taste. That planner has read-only catalogue tools. After private listening it stays local for the rest of that service session.

## Local requests

Without an AI connection, during private listening or after a provider failure, `take` uses the existing phone path. The earlier [small-model experiment](HANDOVER.md) explains why that path still handles ordinary controls directly.

| Step | For example | Who does it | In the code |
| --- | --- | --- | --- |
| 1. Somebody may be in trouble | Answered on the phone with who to call. Never saved, never sent to a model | The app | `Care` |
| 2. Words with one meaning | "skip", "a bit louder", "forget that", "open my liked songs" | The app | `PlayerCommand` `MemoryCommand` `SettingCommand` |
| 3. The queue, or a long evening | "another hour", "swap the last three for ABBA", "a playlist for a wedding" | **An agent with tools** | `QueueTool.concerns(_:)` opens the door to `letAgent(handle:)` |
| 4. Shapes the app can take apart | "songs from when I was 16", "half jazz, half soul", "dinner, then dancing" | The app | `Years` `Occasion` `SongList` `SetPlan` |
| 5. A question | "Who wrote this?" is answered from the credits. Juju says when it doesn’t know | The app | `CreditQuestion` `Question` |
| 6. A style, artist, album or song it knows | "some hard rock", "the new Adele", "rainy day" | The app | `Direction` `NamedMusic` `Topic` |
| 7. Everything else | "like that one, but the way my mum would have danced to it" | **A model reads it** next to what was said and played before | `handleSteering(utterance:)` |

## The local queue agent

Apple’s model gets the time and, where allowed, a numbered queue with song lengths. It has four tools for adding, playing, removing and controlling the player. The app checks its arguments against the listener’s request. It stops after four calls, 15 seconds or three seconds without progress after making a change. Long orders can keep filling for three minutes once the first songs are ready.

## One request on the small model

These calls are from a real run on the Mac with a practice queue. It took 2.6 seconds, and it shows why the app holds the reins: the model picked up the time and got the music wrong, twice.

| Who | What |
| --- | --- |
| Listener | "make it last until 2" |
| Model | `add_songs(what: "I Feel Love by Donna Summer", howMuch: "until 2", place: end)` |
| App | Nobody said that title. It's only the song that's on, so this means more of the same. "Until 2" is what they said, so the app works out how many songs that takes, finds them and answers how long the queue is now |
| Model | `play_something_else(what: "I Feel Love by Donna Summer", howMuch: "")` |
| App | "They didn't ask for other music." Nothing changes, and the model stops |
| Juju | "Okay, enough until 2:00." |

## What the app does, whichever model is on

**It checks every song.** `fresh(_:next:)` `ListeningLimits`

- It exists on the listener's service.
- It isn't there already, and nobody blocked it.
- It isn't karaoke, a fake version or an hour-long mix.
- It fits limits like "clean only" or "no live versions".
- It's a Christmas song only when somebody wants Christmas.
- An artist who was just taken out stays out for three hours.

**It has a way out.**

- If the provider is unavailable, the phone can still handle a request.
- There's no model at all: "more" still means more of the same, and "take Chic out" still takes Chic out.
- Nothing is found: the model reads "Nothing found. Try other words." and can try again. When nothing comes in for a song that was to go, it stays.
- The listener says something new meanwhile: the draft is thrown away.

## Any music service

No model talks to a music service. It asks for a style, an artist or a list, the app passes that on to whichever service is connected, and songs come back in one shape. The app doesn't know services by name either. Each one is described once, in `MusicService.swift`, and everything else asks it these questions. When terms change, one line changes, and the harness, the player and the privacy page follow.

|  | Apple Music | Spotify | YouTube Music |
| --- | --- | --- | --- |
| Who makes the sound | Apple's player, inside Juju | The Spotify app | Juju through the optional Mac bridge |
| The queue while a song plays | Changes any way, without a gap | Only takes more songs at the end | Changes any way, without a gap |
| Playlists made by others | Yes, by Apple's editors first | No | Yes, anybody's |
| Finds a song by a line of its words | Yes | No | Yes, with the help of LRCLIB |
| May a model know its songs? | Yes | No, only the listener's words | Yes |
| May plays and likes teach Juju? | Yes, on the phone | No | Yes |
| May likes go to OpenAI, with an API key? | No | No | Yes, if the listener adds a key |
| When Juju talks | Between songs | Between songs | Over the song, which gets quieter |
| The words to a song | Opens Apple Music | Opens Spotify | Run along |
| Sound in a dance video | No | No | Yes |
| In an app everybody can get | Yes | No | No |
| Closes to an app like this |  | On 7 January 2027 |  |

A test fails as soon as any other file mentions a service by name, and tells whoever did it what to ask instead. A new service brings its catalogue, its player and its account (`MusicProvider`, `MusicAccount`) and has to pass the tests that every player passes (`MusicLayerTests`).

## Where to find it

| File | What's in it |
| --- | --- |
| `Agent/MaiOrchestrator.swift` | `connectedRequest` runs the connected turn. `take` handles local requests. Both use a queue draft |
| `Agent/QueueTools.swift` | `QueueTool`, what a step means, and `QueueAgent`, the small model with its four tools and a prompt of four sentences |
| `Agent/CloudAPIAgent.swift` | OpenAI requests, catalogue tools and the separate automatic planner |
| `Agent/PhonePi.swift` | Runs the bundled Pi loop in JavaScriptCore |
| `Agent/DJAction.swift` | The connected DJ’s actions and arguments |
| `Agent/Toolbox.swift` | `MusicTool`, everything that can be looked up, and `SongPile`, the songs by number |
| `Agent/Understanding.swift` | The form for the small model, with its rules and six worked examples |
| `Agent/Amount.swift` | "Another hour", "until 2", "about fifty songs", read from the listener's words |
| `Music/` | One folder for each service, and `MusicSources`, which has all of them |
| `ChatGPT/` | Signing in, picking a model from the plan, and the connection to OpenAI |

All of it is under `Mai/Services`. The descriptions of the services are in `Mai/Core/Music/MusicService.swift`.

## Checks

- `./verify ChatGPTAgentTests ChatGPTRoutingTests QueueAgentTests TermsTests` runs the bundled loop with a scripted provider, checks the queue and inspects outbound requests. No real account or model is involved.
- `./verify ask --offline "play some disco >> add another hour"` exercises the local route with a synthetic catalogue.
- `./verify all` runs the suite. `./verify phone` builds an unsigned Release without installing it. A physical phone is still needed for the real player, subscription, library, microphone and heat.

To extend the connected DJ, add the action and its argument to `DJAction`, validate it in `stage`, apply it in `perform` and exercise a real turn in `ChatGPTRoutingTests`. The [bundle instructions](phone/README.md) cover changes to Pi itself.
