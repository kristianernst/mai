# Find it again

Listeners ask for a song they played before, in their own words. Juju answers from a history kept on the device and shows up to three songs with reasons. They can review, share and delete that history, switch it off, or listen in private.

## Sub-features

- `recall-ask` answers “what was that Beatles song I heard today?” with songs and reasons, and starts nothing.
- `recall-choose` plays or queues a found song by tap, “the second one”, “play that” or “play it next”.
- `recall-history` lists plays by day, with swipe to delete, `Delete day`, `Delete all` and sharing.
- `recall-retention` keeps 14 days, 90 days or a year, or turns the history off and deletes it.
- `recall-private` starts and ends a private session from Profile or in words.
- `taste-learned` shows what Juju has learned, with `That’s wrong`, `Only…` and `Undo`.

## How to get to it (user POV)

- Type or say a question about something you played.
- Open `Profile` → `Memory` for `What you played`, `What Juju remembers` and `Private session`. How long the history is kept is under `Privacy`, at the bottom of each tab. The conversation with a connected model is kept just as long.
- Say “private session” to start one and “turn off private session” to end it.

## Driving it with agent-device

Preconditions:

- Baseline preconditions met, and a few songs already played in this profile. Use a disposable profile for anything that deletes.

1. **Ask.** From idle, press the `Ask anything` field, fill it with `what was that beatles song I heard today?` and run `"$AD" keyboard enter`. Run `"$AD" snapshot -i > "$EVIDENCE_DIR/recall.aria.txt"`. Expect `From your history`, one to three `Play <title> by <artist>` buttons with a day in their value, and no `Pause` button. Take a screenshot and check for covers.
2. **Choose.** Send `the second one`, then `play that`. Confirm that the second song’s title and artist play. Ask again while it plays and press `Play <title> next`. The current song keeps playing and the found one tops `Up Next`.
3. **Miss.** Ask for something never played, such as `what was that polka song I loved last week?`. Expect a plain “no” in words and no songs.
4. **History.** Open `Profile`, press `Memory`, then `What you played`. Compare the newest rows with what just played.
5. **Private session.** Send `private session`. Expect a spoken confirmation, a dashed outline and an eye with a line through it on the request field, and `Ask anything. Private session` as its new label. Play a song, send `turn off private session`, and confirm that the song isn’t under `What you played`.
6. **Learned.** Like three songs of one genre and skip a few others within seconds. Open `Profile` → `Memory` → `What Juju remembers`. A row names a pattern and counts its evidence. Choose `That’s wrong`, check that the row turns into a correction, and press `Undo`.

## Gotchas

- Plays from before version 0.5.0 have no length and sometimes no cover, so those rows show only a time.
- The label of the request field changes in a private session. Match its beginning, not the whole label.
- `Send request` keeps moving with the companion, so selector presses can time out. Use `"$AD" keyboard enter`.
- Songs from Spotify are never written down. Finding none of them is correct.
- Answers depend on the clock. “Last night” and “this morning” follow the device’s time zone.
