<img src="Mai/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="76" height="76" alt="Juju App Icon">

# Juju

**The living jukebox.** Juju is a little creature that knows your music, plays it, talks about it and dances with you. The app was called Mai until December 2026, and its code, folders and bundle ID still are.

It's a native iOS AI music agent built with Apple Liquid Glass, a plush, animated 3D companion, dynamic album-matched atmospheres, and tactile spinning vinyl Now Playing. Apple Music is the standard build’s only music service.

## Highlights

- **Companion** — Tap **Play my mix**, type into **Ask anything**, or talk to Juju. Choose **Stereo** or **Chirp** and the color of their pads in **Profile → Juju**. They dance in the style of the music, and holding up an emblem shows which genre Juju understood. **Profile → Juju → App icon** has six icons, and holding the icon on the Home Screen leads there, too. The background picks up colors from the album.
- **Your mix** — One tap on **Play my mix** builds a set from what you liked, asked for and played before, and puts something new next to it. Every song has a reason, and Juju gives you the first one. It's worked out on the phone in under a second, without a language model. An early skip counts against that song next time, and “surprise me” brings more you don't know yet.
- **Dance with me** — Stand the phone up, step back and move. Juju follows up to four dancers with a motion model that runs on the phone. It takes turns mirroring you and blends shuffled rolls, dips and sweeps into the beat. A jump gets a jump back. There are 41 moves, and you can lead: circle an arm overhead for the helicopter, glide sideways for the moonwalk, lean back for a limbo under a bar of fire, or put a hand on a pretend record. Big moves leave light, dust or confetti behind in the style of the music. Tap **Dance with me** or say it. “Do the robot” works any time. Pictures stay on the iPhone and are forgotten within milliseconds. Ask for a video before you start, and the dance is yours to save or share. With Apple Music it has no sound. See [how it works](research/dance/HANDOVER.md).
- **Talking to Juju** — Tap Juju or the microphone and speak. Your words appear as Juju hears them, and a pause ends the request. Hold Juju instead to keep talking until you let go. Juju steps in front of the record, thinks, answers out loud with captions and hands the stage back to the music. Ask “what song is this?” for an instant answer. Tap again to interrupt. Speech is recognized on the phone, with your artists and songs as hints. With English and Danish installed, Juju listens in both at once, and a misheard name is corrected as soon as the music search confirms it.
- **Following up** — Juju remembers the conversation. After “play some jazz”, say “slower”, “with a female singer” or “something from the fifties” and it stays jazz. “No, by Kavinsky”, “more by her”, “play the last one again” and “what was that before?” point at real songs. “Never mind” brings back the song that was on, where it was. Short follow-ups are understood instantly. Looser ones, such as “people are heading home so ease off a bit”, go to Apple’s on-device model with the conversation attached. The phone keeps this in memory for 45 minutes at most. With ChatGPT or an OpenAI key, Juju keeps the conversation on the iPhone as long as your history, so it still knows tomorrow what you said today. It also sees what’s on, what’s next and what just played, and can look up the rest: “take the third one out”, “calm ones first”, “what did we listen to on Christmas Eve?” **Privacy → Delete what you talked about** deletes it.
- **Juju’s voice** — Six natural voices run on the Neural Engine and CPU, so Juju can also introduce a song with the phone locked. Pick one in **Profile → Juju** and Juju says hello in it. Juju uses the standard iPhone voice until the first preparation finishes.
- **Liked songs** — Tap the heart, double-tap the cover or say “I love this song”. The line under the title says where the song went and opens your liked songs. Tap the heart again to take it back. Hearts stay until you remove them. They also go to your favourite songs in Apple Music.
- **Siri** — “Play my mix in Juju”, “Play mellow music in Juju”, “Ask Juju for a song”, “Like this song in Juju” and “Talk to Juju”, which also suits the Action button. On iOS 27, Siri can find songs in Juju and knows which one is playing. Siri needs no extra setup.
- **Now Playing** — Tap the cover thumbnail to reveal the record. Pick what spins behind the cover in **Profile → Juju**: black vinyl, a diamond, a pizza, a swimming pool, a storm or a sand garden. Drag the progress bar to seek. A tap on the bar does nothing, so a stray thumb can’t throw the song. What's in **Up Next** is what comes next, however often you skip. Tap a track to play it, swipe left to remove it, or tap **New songs** for others that fit what you asked for. With ChatGPT connected, it picks them. Playback controls stay visible while you browse.
- **iPhone Duo** — The vertical toolbar has Profile on top, with Up Next and Lyrics below it while a song is loaded. In book mode, the player sits opposite the record. In open portrait and tabletop mode, these buttons sit at the lower right alongside playback controls. The app reads reserved regions on iOS 27.1+ and adapts to the available window size on earlier versions.
- **Tabletop visualizer** — Half-fold Duo in portrait. Tap the stage to switch between Orbit, Bloom and Tide, or drag to tilt the scene. The waveform button restores the stage from Lyrics or Up Next. With Apple Music it uses ambient motion, because Juju has no audio samples to measure. Pause or Reduce Motion freezes the animation.
- **Song requests** — Try “play Wonderwall”, “play Instant Crush by Daft Punk”, “play the album Rumours”, “play Beyoncé”, “play the new single by Dua Lipa” or “queue Nightcall by Kavinsky next.” Juju looks for the named recording, then fills the queue with related music. Juju tells you when a song is queued. A miss or a block leaves the current song alone. When you type, suggestions come from the on-device index. Tap a result to play it.
- **Music for a mood** — “Something fun for cooking”, “songs with whistling”, “glade danske sange” or “same vibe but faster”. Juju looks for songs that people put in public playlists for that mood, adds artists you’re likely to enjoy and lets its own ranking choose the first song and the order. “This one’s for my mom, she likes it calmer” works too. Christmas songs only come when you ask. See [how it compares](benchmarks/RESULTS.md#does-a-mood-bring-the-right-songs).
- **A list of nearly everything** — “James Bond themes”, “all the number ones from 1994”, “breakup songs”, “noget til fredagsbar”, “dansktop”. When a wish is neither a style nor a name, Juju looks for public playlists that carry exactly that name and plays the best of them. Only those few words leave the phone.
- **Moments, not only music** — “My boss is coming over”, “road trip with two kids under ten”, “something before I go on stage”, “white noise for the baby”, “dans om juletræet” or “happy birthday for Sofie”. Juju knows what others call their playlists for these. With children around it leaves out songs marked explicit.
- **One after the other** — “Alternate between ABBA and Metallica”, “take me from jazz to techno”, “one song from every decade since the fifties”, “something calm now, and in half an hour something for the party”.
- **Years** — “Something from 1984”, “only songs from before 1991”, “music for my mum’s 60th”, “from the year I was born”. Juju asks for the year when nobody says it, and doesn’t keep it. “Only” and “nothing newer than” hold until you say “any year”.
- **Somebody’s music with a twist** — “Like The Strokes, but Danish”, “like Metallica but slower”.
- **Several wishes in one** — “Three Queen songs, then three by ABBA, then something by Prince”, “calm music while we eat, then something we can dance to”, “one of us loves ABBA and the other loves Metallica”. Apple’s model on the phone writes down the parts, and the app looks up songs for each of them. With ChatGPT signed in, the agent looks things up itself with the same tools: playlists by name, years, charts, styles, artists, albums and songs like another one. It gets real songs with numbers and answers with numbers, so it can’t make one up.
- **Around the house** — “Set a timer for the eggs, six minutes” counts down while the music goes on, and Juju says when the time is up. “Musical chairs” and “freeze dance” stop the music when nobody expects it. Emoji work as well: 🔥🎸, 🇩🇰 or ⏭️.
- **The right recording** — “The live version of Hotel California”, “All Too Well, the ten minute one”, “the clean version of HUMBLE”, “the original of Hallelujah”, “side two of Abbey Road”, “the soundtrack from Interstellar”, “something by the guy who sang Take On Me”, “the top 5 Queen songs”.
- **Songs without a name** — “What’s that song that goes hello from the other side?” Apple Music’s search knows the words of songs, and Juju tells you whether it’s sure. Misheard words are fine. “The song from Titanic”, “that Kate Bush song from Stranger Things” and “the James Bond song by Adele” work too, and so does “den der går om lidt bliver her stille”. A question shows the song. “Play the one that goes…” plays it.
- **Just say it** — “Fast forward a minute”, “go to 1:30”, “stop in 30 minutes”, “stop after this song”, “put this on repeat”, “shuffle the queue”, “turn it down”, “what album is this from?” and “when did this come out?” have one right answer, so Juju answers at once without a language model. English and Danish.
- **Ask anything** — A question gets an answer and never starts a song. “Who wrote this?”, “who's on the drums?”, “is this a cover?” and “are they still together?” are answered from the credits and the artist's page of your music source. “Why this one?” gets the real reason. When Juju doesn't know, it says so.
- **Say what should change** — “Use Chirp instead”, “make your headphones green”, “put the pizza behind the cover”, “talk less”, “use another voice”, “show the lyrics”, “open my liked songs”, “play it in the kitchen” and “send this song to Anna” all work. So do two wishes at once: “skip this and turn it up a bit”.
- **Running the queue** — “What are the next five?”, “remove the next song”, “after this, play Dreams and then Yellow”, “two more songs and then stop”, “skip to the chorus”, “take number three out”, “go back two songs”, “volume at thirty percent”.
- **House rules** — “Only women today”, “nothing with swearing, my kids are here”, “no song longer than three minutes”, “no remixes” or “only live recordings tonight” hold through skips and refills until you say “clear the limits”. “No more of this artist tonight” lasts for tonight, and so does “no jazz”, until you ask for jazz. The jazz leaves the queue, and the rest of your wish goes on. “Never play country”, “never play this again” and “I hate Coldplay” last, unless you say “never mind” right away or “you can play country again” later. With country blocked, Juju doesn't pick Johnny Cash any more, but he still plays when you ask for him by name.
- **When music isn't the point** — If someone says that they don't want to live, Juju doesn't pick a song. It says that it's an AI and that it's glad they told it, and shows how to reach a person: Livslinien in Denmark, a directory of helplines elsewhere, and the emergency number. That is decided on the phone, never written down, never sent anywhere, and answered in Danish or English. Juju also won't play hate music, guess at anyone's health or tell what others listen to.
- **Exactly this long** — “Something Italian, eleven minutes for the pasta”, “25 minutes of focus music”, “jazz until the bus at 8:10” or “rolig musik indtil jeg falder i søvn”. Juju plans songs to end near that time, plans again when you skip or take a break, and stops when the time is up. For something that really can’t wait, set a timer on the iPhone too.
- **Your own songs** — “Play my liked songs”, “play what I listened to last night” and “play that Daft Punk song from a few days ago” play from your likes and your history.
- **Find it again** — Ask “what was that soul song I kept playing last week?” or “hvad var den der sang i går aftes?”. Juju answers with up to three songs from what you played, each with the reason it fits. Nothing starts until you tap one or say “the second one”. **Profile → Memory → What you played** shows everything Juju wrote down, to share or delete. Choose 14 days, 90 days, a year or off under **Privacy**, which every tab links to. Say “private session” and Juju remembers and learns nothing until you turn it off or close the app. See [how well it finds songs](benchmarks/RESULTS.md#can-mai-find-a-song-again).
- **Listening memory** — Hearts and early skips teach Juju on this device, from the last 14 days. A song that just plays to its end counts for very little, because nobody may have been listening. **Play my mix** also looks at the rest of your history. Juju compares songs by genre, pace, energy and sound, and notices when a taste belongs to a time of day, to moving or to headphones. **Profile → Memory → What Juju remembers** lists it, with the reasons. Tap **That’s wrong** or **Only…** to correct it. The same page holds what you told Juju and blocked music. **Privacy → Clear everything** clears liked songs, preferences, feedback, history, what you talked about, what Juju learned and the local song index. It does not change likes in the music service.
- **It's yours to forget** — “Remember that I love brass” is written down in your words, and nothing else rewrites them. “Forget that”, “forget what I said about techno”, “I've gone off Coldplay” or “you can play Nickelback again” takes it back, and “no, keep it” right afterwards undoes that. “Forget everything about Coldplay” also deletes your likes and plays of theirs. Every note has a **Forget** button in Profile. In a private session nothing is written down. With ChatGPT or an OpenAI key the agent writes down what you like in your words, also when you just mention it, and gets these notes with every request. When a note goes, what you said about it leaves the conversation, too.
- **Dreaming** — Once a night, while the iPhone charges, or quietly the next time you open the app, Juju looks back at what you picked, liked and asked for. It counts, it doesn't guess: “You asked for lo-fi on 5 evenings.” It keeps up to six of these for two weeks at most, shows them with their dates in Profile, and once a week at most one of them greets you on the start screen with a mix. “What did you dream about?” and “play your dream mix” work too. Everything is worked out on the phone from the plays themselves, never from an earlier summary. Forgetting one keeps it away for good, and switching off **Dream at night** deletes them all. See [the design](research/dreaming/HANDOVER.md).
- **Knowing the songs** — A 1.6 MB table in the app holds the year, genre, language or sound of 29,057 songs, a second one of 3.1 MB says which of 367 styles 61,070 recordings and 13,713 artists belong to and whether anyone sings, and a third one of 0.35 MB says where 17,465 artists come from. Looking a song up needs no network. They're built from CC0 data by Wikidata, Discogs, MusicBrainz, ListenBrainz and AcousticBrainz, plus our own judgements. Danish songs are still thin. See [what the first covers](research/song-knowledge/COVERAGE.md) and [how good the second is](research/dj/ear/README.md).
- **A style is a promise** — “Hard rock” plays hard rock, from the first song through every refill. A song has to show that it belongs before taste gets a say, and lo-fi comes without vocals unless you ask for them. “That's not hard rock” takes the song out for this session and finds a better one. When nobody has more of it, Juju says so, goes on with the style next door and then plays the best of it again. The language, the years and “no vocals” never give way. See [the design](research/dj/mind/DESIGN.md).
- **Local by default** — Juju uses the Swift DJ and Apple Foundation Models when available. With a ChatGPT plan or an OpenAI key, [Pi runs inside Juju](research/agent/phone/README.md) and sends each request, even “pause”, directly to OpenAI, with the conversation so far, what you told Juju, what’s on, what’s next and what just played. Your list of likes and your library stay on the phone. Private sessions and detected distress stay on the phone. A key also enables automatic planning and speech where the service allows sharing taste. Playback, uncached searches, artwork and lyrics still need network services. No audio files are stored in the song index.
- **X-Algo Multi-Source Discovery & Multimodal Relevancy:** Combines 4 parallel retrieval pools (core taste, 2-hop out-of-network graph walks, LLM adjacent-scene bridges, and taste-gated fresh releases) scored by a pure-Swift heavy ranker with `0.55^k` author-diversity decay, persistent 14-day exposure cooldown, adaptive exploration bandit temperature, and on-device motion/route/temporal context.
- **Background & Lock Screen Built-In:** Apple’s player handles the queue and lock screen controls. Juju uses `beginBackgroundTask` to finish requests in progress when you lock the phone.

## Build & Install on iPhone

Juju runs on iOS 26 or later. You need a Mac to build and install it. After that, Apple Music works on the iPhone without a Mac or a server of your own. The companion uses Xcode’s Metal Toolchain, available in Settings → Components. For the Duo layouts, build with Xcode 27.2 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
scripts/fetch-voice.sh   # optional: Juju's natural voice, 134 MB
xcodegen generate
open Mai.xcodeproj
```

The voice is [Phonon 31m](https://huggingface.co/gradium/phonon-31m-en) by Gradium, under Apache-2.0. See the [notice](Mai/Resources/PhononVoice/NOTICE.md).

1. Select the **Mai** app target → **Signing & Capabilities**.
2. Choose your **Team**, and change the **Bundle Identifier** if `com.mai.agent` is already claimed.
3. [Enable MusicKit for your App ID](https://developer.apple.com/help/account/services/musickit) in the Apple developer portal.
4. Connect your iPhone over USB, enable **Developer Mode** on iOS if prompted, and press **Cmd+R**.
5. Tap **Play my mix** and allow Apple Music, or connect it in **Profile → Music**. Playing takes an Apple Music subscription.

Check real MusicKit access, the subscription and playback on an iPhone before you call them working. The simulator can’t show that.

## Where the music comes from

[`MusicService.swift`](Mai/Core/Music/MusicService.swift) describes each service once, with what it can do and what its terms allow, and the rest of the app only asks questions like “may Juju talk over a song?”. When terms change, that file changes.

### Apple Music

The standard build uses Apple Music. Juju searches Apple’s catalogue for songs, playlists and charts. Apple’s player handles the queue and lock screen controls. “Save this as a playlist” puts the queue into your library. What Juju reads from your library stays on the iPhone.

Juju pauses a song before it talks, opens Apple Music for the words to a song, and makes dance videos without sound.

### Other services, for personal builds

For your own copy, generate the personal project with the commands below.

```bash
xcodegen generate --spec project-personal.yml
open Mai.xcodeproj
```

`./verify` generates the normal project again each time. To check a personal build, put `JUJU_PERSONAL=1` in front, for example `JUJU_PERSONAL=1 ./verify all`. To go back in Xcode, run `xcodegen generate`.

#### YouTube Music

**Profile → Music → YouTube Music** can search without a Mac. The search opens in YouTube Music or a browser, you choose what plays there, and Juju has no control over that queue.

Playing YouTube Music inside Juju needs a bridge running on a Mac. [bridge/README.md](bridge/README.md) has the details:

```bash
cd bridge
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
ytmusicapi browser   # optional: connects your personal YouTube Music history & likes

# Local LAN:
uvicorn server:app --host 0.0.0.0 --port 8765

# Or remote 5G HTTPS via Cloudflare Quick Tunnel (generates a random X-Mai-Token in bridge/.env):
./start_tunnel.sh
```

In **Profile → Music → YouTube Music**, enter the address and token. You can also open a setup link, check the server address and tap **Connect**. Enter the token in Juju to keep it out of link history. The bridge sees your searches and the songs you ask for.

```text
mai://configure?url=https://<your-tunnel>.trycloudflare.com
```

#### Spotify

Open **Profile → Music → Spotify** and tap **Connect Spotify**. Juju signs in with the Spotify app whose Client ID is in `SPOTIFY_APP_ID` in `project-personal.yml`. It isn’t a secret, and Juju never needs the client secret. That app has to list `mai://spotify-callback` under **Redirect URIs**, and it only lets in its owner and the people added under **User Management**. Leave `SPOTIFY_APP_ID` empty and Juju walks you through getting your own ID. You need Spotify Premium, and Spotify has to be open on the device that should play.

[Spotify’s developer policy](https://developer.spotify.com/policy) doesn’t allow voice control, and from January 7, 2027 it doesn’t allow AI agents or assistants, so Juju closes Spotify that day. An app that streams Spotify can’t sell anything either. With Spotify, Juju pauses the song before talking, keeps its songs away from language models, doesn’t learn from what you play and deletes what it got from the account when you disconnect.

## Checking that it works

```bash
./verify            # builds, and runs the tests that know what changed
./verify all        # every test, side by side
./verify ask "play some hard rock" "a party until 2"   # what the whole app does with it
./verify screens    # pictures of the screens
```

[AGENTS.md](AGENTS.md) has the rest, and the rules of the code with what enforces each of them. See [local DJ benchmarks](benchmarks/RESULTS.md) for before-and-after timings, the on-device learning evaluation, and live playback limitations.

## Licence

Juju is open source under the [MIT licence](LICENSE). What others made keeps its own: [Pi and TypeBox](Mai/Resources/PhonePi-Licenses.txt) are MIT, the [voice](Mai/Resources/PhononVoice/NOTICE.md) is Apache-2.0, the song data is CC0, and the research notes name the source of what they use. The ChatGPT and Spotify logos belong to their owners.
