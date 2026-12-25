# Apple Music

Juju plays from the listener's own Apple Music: Apple's catalogue and playlists choose, Apple's player plays, and hearts go to the favourite songs.

## Sub-features

- **apple.connect** – the first song asks iOS for permission. Every obstacle (refused, no subscription, Music never opened) says what to do and has a button for it. What Juju chose waits meanwhile and starts once. After `Disconnect`, only `Connect Apple Music` brings it back.
- **apple.play** – requests, mixes, long queues, albums, latest releases and “songs like …” come from the catalogue.
- **apple.queue** – the queue changes while a song plays, without a gap. The lock screen and headphones move Juju along.
- **apple.turns** – Juju pauses the song before it talks, and goes on where it was. It never talks over a song.
- **apple.words** – the lyrics panel leads to the song in Apple Music. No words from elsewhere run along.
- **apple.library** – hearts become favourites, “save this as a playlist” puts the queue into the library, a private session leaves no trace in Apple's history.
- **apple.video** – a dance video has no sound, and says why.

## How to get to it (user POV)

`Profile → Music`, the first card. Or press `Play my mix` on a new installation, where Apple Music is the source from the start.

## Driving it with agent-device

Preconditions: none for the catalogue. The simulator has the real one, but no subscription and no library, and Apple's player doesn't work there. `SilentJukebox` stands in for it: songs start, end and follow each other on time, without a sound.

- Without driving: `./verify ask "play some hard rock"` for the real catalogue, `./verify MusicLayerTests AppleMusicTests` for the player and the account, `./verify screens` for every state of its page.
- In the app: open `Profile → Music`, tap `Connect Apple Music` and allow it. The card says `Connected`, and `Play my mix` starts a song. In a personal build, Apple Music has a page of its own behind its card.
- To see songs follow each other quickly: `xcrun simctl spawn "$SIM_UDID" defaults write com.mai.agent MAI_SPEED -float 20` before launching.

## Gotchas

- Only a real iPhone with a subscription shows whether Apple's player plays, how it mixes with Juju's voice, whether the lock screen works, and whether hearts and playlists arrive. Never claim these from the simulator.
- Right after MusicKit is switched on for an App ID, Apple answers some requests with nothing for a few minutes. Juju asks again by itself.
- Apple's lists have their own names. `./verify ask "find: wedding"` shows them, `"list: wedding party"` what Juju makes of it, and `AppleLists.swift` is where they're written down.
