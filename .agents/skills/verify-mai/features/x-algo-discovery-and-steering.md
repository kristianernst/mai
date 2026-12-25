# X-Algo discovery and steering

Listeners can type or speak a request, ask for a new set, extend the queue with related music, ban artists or skip to another track.

## Sub-features

- `steer-direct-song` checks the requested song and artist against what actually plays.
- `steer-name` plays a bare title, an artist or an album: `play wonderwall`, `play beyonce`, `play the album rumours`.
- `steer-clue` finds a song by a line of its lyrics or by where it was heard, and only starts it when asked to play.
- `steer-player` covers seeking, the sleep timer, the last song, repeat, shuffle, volume and questions about the song, in English and Danish.
- `steer-index` checks a suggestion after relaunch and a tap-to-play without submitting a query.
- `steer-radio` checks the first queue after a named song for covers and duplicates.
- `steer-memory` checks the blocked list, Allow and local reset on a disposable profile.
- `steer-surprise-me` starts fresh discovery.
- `steer-more-like-this` adds related tracks to Up Next.
- `steer-ban-artist` removes matches for a banned artist from the queue.
- `steer-skip` checks that a skip plays the next song in Up Next and changes nothing else in it.
- `steer-new-songs` swaps the songs that wait for others while the current one plays on.
- `duo-draft` retains an unsent request through folds and rotation.
- `steer-long-draft` lets a long request grow to five lines and turns pasted lines into one request.
- `steer-heard-words` moves the words Juju heard into the field for editing.
- `steer-timed-set` makes the music last as long as asked and refits it after a skip.
- `duo-empty-send` closes the keyboard and restores the player when Send is pressed with an empty request.

## How to get to it (user POV)

- Tap the field `Ask anything` or tap `Speak to Juju`. Tapping or holding Juju also starts voice input.
- Ask for a mood, `surprise me` or `more like this` in the same field. There are no buttons for them.
- Tap `Next` to skip.
- Open `Profile` → `Memory` → `What Juju remembers` for blocked music. [Profile](profile.md) covers liked songs and `Clear everything`.

## Driving it with agent-device

Preconditions:

- Baseline preconditions met. For the draft journey start idle on Duo with `"$AD" fold closed`, then `"$AD" snapshot -i`. Refresh refs after every interaction.

1. **Type.** Press `"$AD" press "@e_field"` for `Ask anything`. Confirm that the keyboard opens, the microphone stays and there is no `Send request` yet. Run `"$AD" fill "@e_field" "play instant crush by daft punk"` and take a fresh snapshot. Verify the draft and that `Send request` took the microphone’s place. Fill in a request of a few sentences and check that the field grows upwards and keeps the cursor in view.
2. **Keep the draft unsent.** On Duo run `"$AD" fold open`, `"$AD" orientation landscape-left`, `"$AD" fold half-open`, `"$AD" orientation portrait` and `"$AD" fold closed` individually. After each command save `"$AD" snapshot -i > "$EVIDENCE_DIR/draft-<pose>.aria.txt"` and `"$AD" screenshot "$EVIDENCE_DIR/draft-<pose>.png"` with unique names. Check the exact text, visibility of the composer and send button, and absence of an unintended submission. Record focus separately. If the keyboard closes, tap the field again and verify the draft still matches.
3. **Send once.** Tap `"$AD" press "@e_send"` using the current `Send request` button ref. Once playing, run `"$AD" snapshot -i > "$EVIDENCE_DIR/steer-direct.aria.txt"`. Confirm both title and artist. A different artist performing the same song is a mismatch. Record exactly what played.
4. **Skip and new songs.** Open `Up Next` and note the songs. Run `"$AD" press "@e_next"` three times, a second apart, then `sleep 3 && "$AD" snapshot -i > "$EVIDENCE_DIR/skip.aria.txt"`. The songs came in that order, and the rest of the list is the same. Tap `New songs`. The song plays on, `Finding songs…` shows until the list has other songs, and none of the old ones is among them.
5. **Moods and more of the same.** Send `play something mellow` and verify playback. Send `more like this`, then compare Up Next before and after the request.
6. **Discovery.** Submit `surprise me` from idle and again during playback. Save `"$AD" snapshot -i > "$EVIDENCE_DIR/steer-surprise.aria.txt"` and correlate the new set with `/explore/new`, `/search`, `/related`, `/prefetch` and stream responses in the bridge log.

7. **Index and radio.** After a successful direct request, press `"$AD" press "@e_queue"` for Up Next. Save `"$AD" snapshot -i > "$EVIDENCE_DIR/radio.txt"`. Check that the current title does not recur in the next tracks. A healthy radio path uses `/related/<id>?limit=16`. If the results are sparse, the planner can make more requests. Pause, wait for the batched index write, and run `"$AD" open com.mai.agent --relaunch`. Tap the composer and run `"$AD" fill "@e_field" "insta"`. Check the bridge log for absence of searches during typing. Capture each Duo pose, then use `"$AD" press "@e_result"` for the exact performer. Confirm the title, artist, advancing time and stream response. A refill after playback can issue new requests.
8. **Memory.** Only on a disposable profile, send `never play Daft Punk` through the composer, then submit the named request again. Capture `"$AD" snapshot -i > "$EVIDENCE_DIR/blocked.txt"` immediately. Expect a blocked message and no cover substitution. Open `Profile` → `Memory` → `What Juju remembers` and use `"$AD" press "@e_allow"` on the exact Allow button. Repeat the request and verify the original plays. On a disposable profile, open `Privacy` at the bottom of a tab, confirm `Clear everything` and open the composer again. Verify previous matches no longer appear before any new playback or catalog fetch.

9. **Replies.** Play something, then submit `what song is this?`. Expect the title and artist within a second and no `/search` in the bridge log. Submit `queue Nightcall by Kavinsky` and check that Juju names the song, the current one keeps playing and Nightcall tops Up Next. `play some jazz` should be answered with the word jazz. Every planner takes its lines from `DJLine.swift`.

10. **Follow-ups.** Send these in a row and note the song and reply after each: `play some jazz`, `something slower`, `with a female singer`, `people are heading home so ease off a bit`, `never mind`, `who was that just before`. The second and third must stay jazz. `never mind` must bring back the earlier song at its earlier position. The fourth needs Apple’s on-device model and takes a second or two. Everything else is instant. `FollowUp.swift` handles clear wording and `Understanding.swift` the rest.

11. **Names, clues and the player.** Send these and check the result each time: `play wonderwall` (Oasis), `spil smuk som et stjerneskud` (Brødrene Olsen), `play the album rumours` (eleven songs in order), `what's that song that goes hello from the other side` (a strip with Hello by Adele, nothing starts), `play it`, `what's playing`, `what album is this from`, `fast forward a minute`, `put this on repeat` (the same song tops Up Next), `stop repeating`, `stop in 30 minutes`, `cancel the timer`, `play my liked songs`. None of them should take longer than about a second. All 93 requests of `benchmarks/usecases/cases.txt` can be run at once, see [Results](../../../../benchmarks/RESULTS.md#what-people-really-say).

12. **Music that ends on time.** Send `something italian, eleven minutes for the pasta`. Expect a normal set, the words `I’ll stop in 11 minutes.` and the time left under the progress bar. Add up the lengths of the current song and Up Next: they must come within ten seconds of eleven minutes. Press Next, wait two seconds and add up again. To see the end without waiting, send `stop in 2 minutes`, drag the bar to two minutes before the end of the song and check that it stops with the last note and nothing follows. `play 4 minutes` and `7 minutes in heaven` are songs and must set no timer.

13. **Empty Send.** With the Duo unfolded in landscape, open Lyrics and note the current song, position and play state. Tap `Ask anything` and leave it blank. Confirm that the microphone is still there instead of the arrow. Run `"$AD" keyboard enter` to exercise the system Send key, then `"$AD" snapshot -i`. Check that Lyrics, the player, sidebar and request bar return with the same song. Repeat while paused and verify that the position stays put. From idle, the same action should return to `What’s the mood?`.

12. **Heard words.** With a [scripted request](../SKILL.md#drive), press `Speak to Juju` and tap the waveform while words appear. The keyboard opens with those words in the field and nothing is sent. Change them and send.

## Gotchas

- An existing local ban can block an otherwise available recording. Preserve existing profiles. Use a fresh test bundle ID and the same isolated bridge for an unblocked comparison.
- Debug timing is in the `com.mai.agent` subsystem under `Startup`. `Request to playing` requires the current item to be ready and the player running. For [playback benchmarks](../../../../benchmarks/RESULTS.md#when-does-the-music-actually-start), keep Orbit visible in half-open portrait and use `Request to PCM`. It records the first nonzero audio levels observed at the new item's playback position.
- Voice fallback to the keyboard tests text entry only. Artist bans persist, so use a disposable test profile for those checks.
