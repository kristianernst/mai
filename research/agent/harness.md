# How Juju handles a request

With a ChatGPT plan or an OpenAI API key, [Pi runs inside Juju](phone/README.md). The model runs at OpenAI. Swift keeps the credentials, makes the network requests, checks tool calls against the music service’s rules and controls the player. No Mac is needed for the agent.

## Connected requests

1. `submitSteeringUtterance` checks for distress and requests for privacy on the phone. Taps, selected recordings and fixed shortcuts go straight to their intended actions. Then whatever is too old leaves the conversation, before a model can read it.
2. Every other sentence, including “skip” or “don’t skip it”, goes to `connectedRequest` before local command matching. Only the model decides which tools to call. It can also answer a question in words.
3. `PhonePi` opens [Pi Durable](phone/README.md) on the conversation for that one turn, in a fresh JavaScriptCore context, and closes it again. Pi writes down what was said as soon as it's said, checks calls and runs them in order. Swift gives the model the results. A search can lead to another search.
4. When somebody describes music, the model chooses the songs itself. Where allowed, nine catalogue tools return numbered songs, and `put_songs` takes those numbers, or names that the app checks. Numbers expire at the end of the turn. `perform` takes a `DJAction` and its argument, for a song or an artist by name and for everything that isn’t music.
5. Music is looked for while the model waits. It reads “12 songs, 48 minutes, ready” or “Nothing found, nothing changed”, and can try something else. A step that changes nothing isn’t remembered as done. All of it waits in a draft, and nothing plays or changes before the turn is over. Only a limit like “only women” counts from the moment it's set, and goes back when the turn breaks off.
6. Then `commit` carries it out. What they want kept, forgotten or blocked comes before any music, because a tap while Juju announces the music cancels the rest. So does what the model did before it found the music, since that's about the song that was on. A skip or a pause before new music is dropped.
7. What the model says at the end is what Juju says. The app adds which song comes on, because only the app knows. It only speaks for itself when something didn’t work, or about what a model may not see. After “skip” or “pause” nobody says anything. Before new music everything goes into one line.
8. The model gets up to 30 calls and 60 seconds. A new request or a privacy change cancels unfinished work. A completed request with only rejected actions leaves playback alone. A connection failure discards the draft and hands the original request to local handling. The words stay in the conversation, and the next turn says that it was cut off. Nobody carries it out later.

**New songs**, the button in Up Next, is a request as well. It’s the next turn of the same conversation, in which only `put_songs` works. When that brings nothing, or the AI may not see the songs, the phone picks.

## What the model sees

| Part of the request | What's in it |
| --- | --- |
| `input` | The conversation so far, under about 12,000 tokens, oldest out first. Of each earlier turn: when it was, what they said, what was done in a word or two and what the model answered. Lists of songs it had looked up are gone from the next request on |
| `instructions` | The rules, what the listener told Juju to remember or never to play, the date and time, the song that's on and how far it is, up to five that played in the last six hours, and the first 40 songs of the queue. None of it is written into the conversation, so a forgotten note is gone everywhere |
| `lookBack` | When the model asks: older turns, and what played in Juju, by words, a day or several days. Hour by hour, with what was skipped, 100 songs at most |
| `songFacts` | When the model asks: who wrote it, the year, what it's about. It says so in its own words |

The queue has the first numbers, and every list the model looks up goes on from there. So a number is enough to take a song out, swap it or bring the queue into another order.

What played comes from the diary. A private session isn't in it, and what somebody deletes is gone from the next request on. The model never reads what somebody likes, what's in their library or why the phone chose a song. A block that got its title from the player stays on the phone, too.

It sees no songs at all with a service whose terms say so and with “only songs I know”. The same goes as long as one song plays or waits that isn't for everybody. Every song carries who may know about it from the moment it's chosen (`Audience`, kept in `MaiOrchestrator`), so it makes no difference when it starts, what gets cancelled meanwhile or how somebody comes back to it:

| What plays | Who knows which songs | Written down |
| --- | --- | --- |
| Their liked songs, a dream mix, what was chosen as “only songs I know” | Only this phone | Yes, like any other song |
| Songs for somebody who's struggling (`Care`), anything chosen in a private session, also when it comes later | Nobody | No, and nobody can go back to it |
| “More like this”, “more by them”, “calmer” or another version, while a song for nobody is on | Nobody | No |
| What Juju adds by itself | Everybody. Nobody, as long as something there is for nobody or continues a wish from a private session or a hard moment (`Direction.isKept`) | The same |

Then the phone answers what somebody asks about the music, and the model only has the listener's words. It can still change the queue by number. When the music or a timer ends is always for the phone to say (`timeLeft`). A listener can still type a song name.

Whoever connected their AI when it got less is asked once, when the app opens. Until they say yes, the phone handles everything (`asksToShare`).

## The conversation

`ConversationStore` is one SQLite file on this iPhone, outside backups. Pi Durable writes it and can't delete, so forgetting writes the file anew without what has to go.

| What happens | The conversation |
| --- | --- |
| The app opens, or a request comes | Loses what's older than the listening history may be (`RecallRetention`) |
| The history is turned off | Goes, and a new one lives in memory until the app closes |
| “Delete what you talked about”, “Clear everything”, signing out, another person signs in | Goes, with what's just being answered |
| A note is forgotten, or “forget everything about …” | Loses the turns about it (`AgentMemory.forget`), beside the screen. The next request waits for that |
| A block is lifted | Loses the turn that blocked, and nothing else about them |
| A sign-in expires, another music source, “Delete what you played” | Stays |
| A private session, or somebody in trouble (`Care`) | Is neither read nor written |

[PRIVACY.md](conversation/PRIVACY.md) says why, and what isn't settled.

Automatic mixes use a separate path. A ChatGPT plan answers only listener requests. With an API key the app can also ask for a mix when the service allows sharing taste. That planner has read-only catalogue tools. After private listening it stays local until somebody chooses new music in the open.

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
| `Agent/PhonePi.swift` | One request, carried out by Pi Durable in JavaScriptCore |
| `Agent/ConversationStore.swift` | The conversation, in its file or in memory |
| `Agent/AgentMemory.swift` | What the model is told about the listener, looking back and forgetting |
| `Agent/DJAction.swift` | The connected DJ’s actions and arguments |
| `Agent/Toolbox.swift` | `MusicTool`, everything that can be looked up, and `SongPile`, the songs by number |
| `Agent/Understanding.swift` | The form for the small model, with its rules and six worked examples |
| `Agent/Amount.swift` | "Another hour", "until 2", "about fifty songs", read from the listener's words |
| `Music/` | One folder for each service, and `MusicSources`, which has all of them |
| `ChatGPT/` | Signing in, picking a model from the plan, and the connection to OpenAI |

All of it is under `Mai/Services`. The descriptions of the services are in `Mai/Core/Music/MusicService.swift`.

## Checks

- `./verify ChatGPTAgentTests ChatGPTRoutingTests QueueAgentTests TermsTests` runs the bundled loop with a scripted provider, checks the queue and inspects outbound requests. No real account or model is involved.
- `./verify PrivacyTests` runs the whole app and reads what went to OpenAI, word by word, and what's left in the conversation's files.
- `./verify ask --offline "play some disco >> add another hour"` exercises the local route with a synthetic catalogue.
- `./verify all` runs the suite. `./verify phone` builds an unsigned Release without installing it. A physical phone is still needed for the real player, subscription, library, microphone and heat.

To extend the connected DJ, add the action and its argument to `DJAction`, validate it in `stage`, apply it in `perform` and exercise a real turn in `ChatGPTRoutingTests`. The [bundle instructions](phone/README.md) cover changes to Pi itself.
