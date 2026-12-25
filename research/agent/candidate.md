# How Juju hears a request

This is the agent candidate. The comparison and its limits are in [HANDOVER.md](HANDOVER.md).

Say “skip” or “what does skip mean?” and the same agent listens. It chooses the action. The app can still refuse a bad instruction. It can’t turn a word in your sentence into a different command.

Two things happen first. Someone in trouble gets help on the phone without a model or a record. A private session or a recognised request for privacy keeps the words on the phone. Buttons, headphones, the lock screen and fixed Siri shortcuts go straight to the player. A free-form Siri request goes to the agent.

## What the agent can do

Both models use [the same actions](agent.patch). They can find a recording, build a set, change the queue, control the player, ask about a song, remember or forget a preference, and open parts of the app.

- With ChatGPT or an API key, the model can look through the catalogue, inspect the results and search again. It can choose songs by number. A general question can get a written answer.
- Apple’s model makes one plan of up to four calls. It sees playback status. Relative actions such as “more like this” use the actual song on the phone. Giving this model old requests made it repeat them. Follow-ups that need the exact conversation are still weak.
- If neither answers, Juju explains once and searches the catalogue for the words. It has no list of emergency shortcuts for words like “pause”.

Juju checks real recordings, blocked artists, repetitions and listening limits. Queue edits wait on a draft. If a replacement turns up nothing, the original stays. A new request cancels the unfinished one. The app says what happened. It gets credits from the music service.

## What leaves the phone

Every connected request can now go to OpenAI, including “skip”, likes, settings and memory requests once handled locally. The request includes the date, playback status, queue count, up to four recent listener turns and earlier model replies where allowed. A listener can name a song or preference in those words. The app doesn’t attach current or queued titles, the listening diary, lists of likes or its own answers. Catalogue searches can return permitted song details. Spotify provides no songs to the model. Apple Music likes and history stay local.

With a separate API key, automatic mixes and voice have their own permissions. Only services that allow taste sharing can supply recent and liked recordings for those mixes. Block lists stay local. After private listening, key-based planning and speech stay local for that playback session.

## Try it

Run `./verify ask "play some disco >> add 20 more songs" "play jazz >> who wrote this"`. It uses the real Apple model and catalogue with a silent player. `./verify all` checks the app with scripted model decisions. Passing that suite says nothing about whether the model chose the right action.
