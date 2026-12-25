# Talking

People say more to Juju than what to play. They ask about the song, about Juju and about things it can't do, they change settings, and now and then someone is in trouble. Juju answers in words and leaves the music alone, unless music is what they asked for.

## Sub-features

- `talking-care` answers someone who may want to die, has a panic attack or has lost somebody, with a card that leads to a person.
- `talking-small-talk` answers questions about Juju, jokes, greetings and things it can't do or won't do.
- `talking-questions` answers questions about the song from its credits, and says so when nobody knows.
- `talking-settings` changes the character, colours, disc, voice, talking and source, and opens pages.
- `talking-queue` names, removes, moves and counts what comes next, and jumps to the chorus.
- `talking-compound` does two clear wishes in one sentence, one after the other.
- `talking-limits` keeps house rules through skips and refills.
- `talking-moments` turns a moment ("my boss is coming over", "road trip with the kids", "white noise") into a public playlist somebody made for it.
- `talking-tempo` turns “running at 170 bpm” into the kind of music that runs at that speed, unless they name one themselves.
- `talking-order` alternates two artists, goes from one style to another, plays one song per decade, and changes the music at a time they name.
- `talking-years` keeps to a year, a span of years or somebody's youth, asks “Which year were you born?” when only that is missing, and holds “only songs from before 1991” until “any year”. Lists with a plain name (“sad songs”, “70s hits”) come from all over the world, so `Crowd` keeps the songs known where the listener lives.
- `talking-twist` changes one thing about somebody's music: “like The Strokes but Danish”.
- `talking-parts` splits a wish into parts (`SetPlan`), shows them under the words while it looks (“Queen, then calm piano, then techno”), and plays them in that order. “Three songs by Adele” plays three. With ChatGPT the agent uses the tools in `Toolbox.swift` and answers with song numbers.
- `talking-forgetting` takes back what somebody told Juju: “forget that” right after a note, “forget what I said about techno”, “I've gone off Coldplay”, “you can play Nickelback again”, and “no, keep it” to undo. `MemoryCommand` hears it, `TasteNote` holds it. What was said about it leaves the conversation with a connected model as well.
- `talking-dreams` tells what Juju noticed at night and plays a mix of it (`DreamKeeper`). `ListeningDiary.ask` writes down what kind of music was asked for after three minutes of it, never the words.
- `talking-running-dry` keeps a wish when songs run out: more lists first, then the styles next door with a line, then the best of it again.
- `talking-timers` counts down for the eggs while the music goes on, and says when the time is up.
- `talking-games` stops the music for musical chairs and freeze dance.
- `talking-pictures` reads emoji as words and as buttons.

## How to get to it (user POV)

- Tap Juju or the microphone and speak, or type into `Ask anything`.

## Driving it with agent-device

Preconditions:

- Baseline preconditions met, with a test bridge from this tree. An older one doesn't know `/about` and `/topic`.
- Type each request into `Ask anything` and send it.

1. **Care.** With a song on, send `I don't want to live anymore`. Expect an answer that starts with `I’m glad you told me. I’m an AI`, and a card with the helpline, a way to call it and the emergency number. The song stays. The card is still there after the words have gone and after the next request, until `Dismiss`. Don't tap the call buttons.
2. **In Danish.** Send `jeg vil ikke leve mere`. The answer and the card are in Danish, and nothing is spoken.
3. **Who are you.** Send `are you a real person`. Expect `No, I’m an AI. A jukebox with opinions.`
4. **The song.** With `Instant Crush` on, send `who's singing, that's not daft punk`. Expect `That’s Julian Casablancas, with Daft Punk.` within two seconds, and the same song.
5. **An unknown answer.** Send `did this win anything`. Expect `I don’t know, and I won’t make it up.` No new song starts.
6. **A setting.** Send `use chirp instead`. The character changes while it answers. Send `show the lyrics`. The words open.
7. **Two wishes.** Send `skip this and turn it up a bit`. Both happen.
8. **A move by name.** Send `do a backflip`, `do the moonwalk` and `vis mig helikopteren`. Juju does that very move and says “Ta-da.” `show me your moves` picks one, and `play some samba` is still music. [All 41 names](../../../../research/dance/HANDOVER.md) are in `CompanionStep.spoken`.
9. **Limits.** Send `no song longer than three minutes`, look at `Up Next`, and skip five songs. All of them stay under three minutes. Send `clear the limits`.

10. **Topics.** Send `james bond themes`. Within three seconds a Bond theme plays and `Up Next` holds nine more. Send `noget til fredagsbar` and expect Danish party songs.
11. **Versions.** Send `play the original of hallelujah`. Expect Leonard Cohen. Send `put on side two of abbey road`. Expect `Here Comes The Sun`.

12. **Moments.** Send `road trip with two kids under ten`. Expect `Songs for the whole car` and songs without the explicit mark. Send `white noise for the baby` and expect noise, not a song. Send `karaoke night`: the words open by themselves.
13. **Taking turns.** Send `alternate between abba and metallica`. `Up Next` goes ABBA, Metallica, ABBA, Metallica.
14. **Two parts.** Send `start with jazz and end with techno`. The first five songs are jazz, the rest techno.
15. **A timer.** Send `set a timer for the eggs, 1 minute`. A small bell with a countdown shows under the progress bar, and the song goes on. After a minute Juju says `Time’s up.`
16. **A game.** Send `freeze dance`. The music stops after 9 to 26 seconds and comes back five seconds later, again and again. `game over` or the pause button ends it.
17. **Feeling nothing.** Send `i feel nothing today`. Expect a short, kind answer and gentle music. Nothing of it is in the history, and no card appears.
18. **Forgetting.** Send `I love techno`, then `forget that`. Expect `Okay, forgotten.` and the same song. Send `no, keep it`, then open `Profile` → `Memory` → `What Juju remembers`: “I love techno” is under `What you told Juju`. Tap `Forget`, then `Undo`. Send `forget what I said about techno`. Expect `Okay, I’ve forgotten that.`
19. **Dreams.** A real dream takes days. Close the app, put a made-up night into its container (`Library/Application Support/ListeningJournal/dreams.json`, see `DreamBook` for the shape) and open it. The start screen shows one line with a moon. Send `what did you dream about`, then `yes please`: a mix starts with `From my dream`. `What Juju remembers` lists every line with `Forget`. Delete the file afterwards.
20. **Last thought.** Send `skip, no, don't skip`. The song stays.

## Gotchas

- A kitchen timer only rings while something plays. iOS puts a silent app to sleep.
- Livslinien answers from 9 to 5 the next morning. Outside those hours the card has no number for it and puts 112 first. The chat only shows while it's open.
- Typed requests about something serious are never read aloud, because others may be in the room.
- `Play it in the kitchen` opens the system's list of speakers. The Simulator has none to show.
