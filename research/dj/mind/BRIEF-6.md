# Play my mix

Read `/Users/kristianernst/.t3/projects/mai/research/next/SHARED-2.md` first: ground rules and who owns which file. You are **the mind**. Start with a fresh copy in `/tmp/juju-lab-mind-6`. You don't need a simulator with a screen. For unit tests make your own and delete it afterwards.

Requests are in good shape after your last round. The biggest button in the app isn't. "Play my mix" on the start screen, "play something", "surprise me", what comes after a skip, and what plays on once a requested song is over all still run on the very first design. Neither you nor the judge has ever measured them.

## What's wrong

`MaiOrchestrator.curatePlan` asks `pickEngine()`, which is Apple's language model (`OnDeviceFoundationAgent.planNextSet`). Its instructions name a few artists as examples, and the model hands those back to everybody. A made-up listener had two weeks of Al Green, Smokey Robinson, Rufus, Silk Sonic, Fleetwood Mac, Dave Brubeck, Miles Davis, Coldplay and Kim Larsen. For "play my mix", "play something" and "carry on where we left off" the app looked up *Daft Punk Instant Crush, Nujabes, Men I Trust, Khruangbin* and *Bonobo*, again and again, all straight from the prompt, and then "Khruangbin – new release new release 2026".

That listener got songs by Urban Diversion, kim jinkoo and Dary Brazilian Soul, two covers of *Instant Crush* by strangers in one set, and a song that's merely *called* "Nujabes". It took 12 to 21 seconds on a busy Mac. `LocalHeuristicAgent.planNextSet` is the fallback, and is from the same time.

As a stopgap I now drop strangers' versions of songs the listener has played or liked (`DJCandidateRanker`), and hits by others for an "Artist – Title" search (`OnDeviceFoundationAgent`). Replace both if yours is better.

## What it has to be

The owner asked for "a truly nice experience" that knows what somebody likes "by category and various taxonomies such as slow, upbeat, fun, calm". Somebody who opens the app and taps the one big button should think: this knows me.

1. **Theirs.** Built from what they played to the end, liked, asked for and told Juju, and from what they skip. Every song needs a reason you could say out loud: they like it, it's by someone they like, or it's close to something they like. Use what you've built: the ear, the styles, the song table, related songs of recordings they really like, the journal, and the notes. No language model anywhere in it.
2. **A set, not a pile.** Start with something surely right, mix familiar with new, and keep neighbours close to each other in sound. Somebody who loves both soul and techno gets a good run of one and a good way over to the other, not both at once. Not the same songs as yesterday, and a different start each time.
3. **The moment, only where their own history shows it.** If they play jazz in the evening and rock at the gym, follow that. Otherwise leave it.
4. **What's new.** Some songs they don't know, more of them with "surprise me", each with a reason. An early skip leads away from what was skipped, and doesn't give up on everything else.
5. **What plays on.** After one requested song, an album or a list, go on with what surely belongs to it, then drift slowly to their mix.
6. **A new listener.** No history at all: songs most people know and like, varied, with a clear idea, and learning from the very first skip, like and request. Somebody whose phone is set to Danish may get some Danish songs.
7. **Never.** Strangers' covers of songs they like, the same title twice, songs called after an artist, karaoke, workout or sped-up versions, sound for sleeping, anything blocked or skipped lately, and more than two by one artist in ten.
8. **Fast.** First song planned within a second once the first answers are in, never more than four in all, and no waiting for stragglers. If the music service is slow, start with something they like that's already known.

Spotify's rules stay: nothing learnt from what plays there, nothing of its catalogue to a model. With Spotify, a mix can only follow what they've told Juju and asked for. ChatGPT and other cloud engines keep their own way.

Return a small reason with the plan (their favourite, close to one, new for them, their evenings, a first mix), so that I can word Juju's line honestly. Today it says things like "Keeping it low and warm" without knowing.

## Whose files

Yours as before, plus `planNextSet` and everything only it uses in `OnDeviceFoundationAgent.swift`, and new files in `Mai/Services/Agent/Mix/`. Delete what nobody needs any more. `MaiOrchestrator.swift` is mine: send an exact patch for `curatePlan`, for what plays on, and for the reason. I'm changing `Topic.swift`, `Occasion.swift`, `Direction.swift`, `Sequence.swift` and `SongEdition.swift` at the moment, so leave those alone. (Playlists called "rainy day classics" or "night drive classics" turned out to be eighties hits, so each mood now has its own partner lists.)

## Prove it

Make at least eight listeners with a history of 14 to 60 days: one narrow taste, two tastes that don't mix, one with lots of Danish music, a family sharing a phone, someone who only likes and never asks, someone who only skips, a brand-new one, and one who comes back after three weeks. Freeze them and the answers of the music service before you tune anything, and keep a hidden half. Compare with today's version:

- songs with a true reason, songs from the prompt's examples, strangers' covers, titles twice
- how much two different listeners' mixes overlap, and how much one listener's mixes on five days in a row do
- new songs, and how many of those have a reason
- first song right, time to the plan (median and slowest tenth)
- after a skip, and after one requested song: does the next hour still make sense?

Read ten whole sets yourself, song by song, and say honestly which you'd be ashamed of. Say plainly what got worse.

## Deliver

Files copied into the project once they compile together with the rest, with tests, `research/dj/mind/HANDOVER.md` brought up to date, the patch, and a final message in plain language, under 250 words: before and after, three mixes a listener would smile at, and what's still weak.
