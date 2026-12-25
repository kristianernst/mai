# Companion and playback

Juju opens with the companion, mix controls and a request bar. When a song starts, the player shows artwork, title, artist, playback position and transport controls.

## Sub-features

- `companion-play` starts a curated set from idle.
- `companion-pause-resume` toggles playback.
- `companion-talk` taps Juju to speak, shows live captions, thinks, answers and returns to the record.
- `companion-like` likes a track with the heart, a double tap on the cover or “I love this song”, shows where it went, and removes it again.
- `companion-pill-nav` opens the record from the track thumbnail or goes directly to lyrics.

## How to get to it (user POV)

- Tap `Play my mix` to let Juju choose a set. Ask for `surprise me` to hear fresh music.
- Tap Juju to talk or hold until you have finished. From the record, use `Speak to Juju`.
- Tap the thumbnail and title for Now Playing, or tap `Lyrics` to follow along.

## Driving it with agent-device

Preconditions:

- Baseline preconditions met. For the compact journey, run `"$AD" fold closed` on Duo, then `"$AD" snapshot -i`. Use fresh refs from each snapshot. Confirm the companion is visible with its eyes open at idle.

1. Tap `Play my mix` via its `Play` button ref with `"$AD" press "@e_play"`. Once a song starts, run `"$AD" snapshot -i > "$EVIDENCE_DIR/companion-playing.aria.txt"`. Confirm the title and artist, `Pause`, `Previous`, `Next` and advancing elapsed time.
2. On a song without a heart, press `"$AD" press 'label="Like"'` and confirm the value `Liked` and `POST /like` in the bridge log. For about three seconds the artist makes way for `Added to Liked songs` and the face on `Profile` turns into a heart. Tap that line and expect Profile to open at Liked songs. Close it, press `Like` again and confirm `Not liked` and `DELETE /like`. Double-tap the cover and confirm `Liked`. With a [scripted request](../SKILL.md#drive) of “I love this song”, press `Speak to Juju` and check for heart eyes, “Added to your loved songs.” and the same song still playing. Record these changes and check them frame by frame.
3. Run `"$AD" press "@e_pause" && sleep 1 && "$AD" snapshot -i`. Expect `Play` and a stationary timecode. Press its new ref with `"$AD" press "@e_play" && sleep 1 && "$AD" snapshot -i`. Verify `Pause` and elapsed time advancing again.
4. Capture `"$AD" screenshot "$EVIDENCE_DIR/companion-playing.png"`. Press the title and artist with `"$AD" press "@e_track"`, then confirm `Back to Juju` in a fresh snapshot. Continue with [Now Playing](now-playing-and-lyrics.md).

## Gotchas

- The mix comes from this phone’s own likes, requests and history, and starts within about a second. Juju names the reason for the first song: “One you love.”, “Something close to “Nightcall”.” or “Let’s start here.” on a phone without any history. Verify elapsed time advances after the introduction.
- The open Duo may already show the record. Use `Back to Juju` for the companion check.
- Report microphone hardware coverage separately from keyboard fallback.
