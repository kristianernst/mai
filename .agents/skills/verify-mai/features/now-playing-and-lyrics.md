# Now Playing and synced lyrics

Now Playing combines the vinyl sleeve, an adjustable scrubber, a queue and synced lyrics. The available space and active fold determine which surfaces appear together.

## Sub-features

- `now-playing-vinyl` shows artwork, title, artist and elapsed and remaining times.
- `now-playing-lyrics` follows the active line and seeks on tap.
- `now-playing-up-next` supports jumping to a song and swiping to remove it.
- `now-playing-dismiss` returns to the companion.
- `duo-playback` keeps the selected panel, track and playback position through posture changes.
- `duo-visualizer` presents Orbit, Bloom and Tide above the active horizontal fold and reflects them on the player below. Before a song is loaded, Juju stands there instead.
- `now-playing-limit` shows a moon with the minutes left, or a repeat sign, between the two times while the music is set to stop or a song repeats. Tap it for `Keep playing` or `Stop repeating`.

## How to get to it (user POV)

- Tap the track thumbnail or title to open the record. Use `Back to Juju` or swipe down on the sleeve to return.
- On Duo, switch between `Up Next` and `Lyrics` in the sidebar. On compact screens, re-tap the selected button or use `Close panel` to restore the previous surface.
- In half-open portrait, tap the waveform for `Visualizer` or dismiss the active panel by tapping it again. Tap the upper screen to cycle scenes, drag to tilt or open the scene menu.
- On earlier iPhones, use `Lyrics` and `Up Next` on either side of the transport controls, or the tabs.

## Driving it with agent-device

Preconditions:

- A song with synced lyrics is playing via the isolated bridge. Record its title and artist and confirm it has enough time remaining for the journey. For the fold sequence, use an iPhone Duo Simulator with hinge support.

1. **Cover.** Run `"$AD" fold closed`, then `"$AD" snapshot -i`. Tap the track with `"$AD" press "@e_track"` if the sleeve is hidden. Verify the record, `Like`, `Playback position` and the sidebar buttons `Lyrics` and `Up Next`. Compare the displayed duration with the actual recording.
2. **Lyrics.** Press `"$AD" press "@e_lyrics"`. Run `"$AD" snapshot -i > "$EVIDENCE_DIR/lyrics.aria.txt"` and check for a selected line in the scroll area. Tap another visible line with `"$AD" press "@e_line"` and confirm the timecode and highlight follow the seek.
3. **Fold and rotate.** Keep lyrics selected. Run each command below separately. After **each** command, refresh with `"$AD" snapshot -i` and capture `"$AD" screenshot "$EVIDENCE_DIR/<pose>.png"` using a distinct filename. Confirm the same song, advancing time, correct active line and reachable controls clear of the hinge and status area.
   - `"$AD" fold open` then `"$AD" orientation landscape-left` shows the record and player alongside the selected lyrics. Rotate with `"$AD" orientation landscape-right` and locate the sidebar again. It can switch sides.
   - `"$AD" fold half-open` puts the record and controls on opposite sides in book mode.
   - `"$AD" orientation portrait` while half-open places the record and detail above the fold with the controls below. Check the lower-right actions, then run `"$AD" fold open` in portrait and confirm they stay within reach.
   - `"$AD" fold closed` then `"$AD" orientation portrait` returns to compact lyrics with `Close panel`.
4. **Queue.** Press `"$AD" press "@e_upnext"`, then `"$AD" snapshot -i > "$EVIDENCE_DIR/up-next.aria.txt"`. On the cover, tap the selected `Up Next` button again to dismiss, then reopen it using its fresh ref. Capture the upcoming tracks. Swipe left across a row using `"$AD" swipe <x1> <y> <x2> <y>` with points inside that row from the latest screen. Tap the delete action if prompted. Confirm only that row disappears. Press a remaining row with `"$AD" press "@e_song"` and verify the new title and artist.
5. **Return.** If the compact panel remains open, press `"$AD" press "@e_close_panel"`. Take another snapshot and press `"$AD" press "@e_back"` for `Back to Juju`. Confirm the companion and track thumbnail.
6. **Visualizer.** Run `"$AD" fold half-open`, then `"$AD" orientation portrait`. Refresh the snapshot. If necessary press `"$AD" press 'label="Visualizer"'`. Confirm `3D stage` and the selected waveform. Use the **button** ref for `3D stage` with `"$AD" press "@e_stage"`. Refresh after each tap and check the sequence Orbit → Bloom → Tide → Orbit. Use `"$AD" press 'label="Choose scene"'` to select a scene directly. Drag over the upper panel with `"$AD" gesture pan 230 250 190 85 1200` on a 669 × 951 pt window. Confirm the camera tilts and the playback time advances normally. Pause and compare two captures a second apart. Unfold and verify the ordinary panel returns. Half-fold again to restore the selected scene.

## Gotchas

- A fold invalidates all refs and may change orientation. Use the actual window for geometry. Check [draft retention](x-algo-discovery-and-steering.md) separately with the keyboard open.
- Motion alone does not establish audio reactivity. For a live Debug YouTube Music run, check for `Matched live PCM levels to playback` in the simulator log under category `Visualizer` after playback starts and after changing tracks. Spotify Connect and Preview use ambient movement. Reduce Motion stops continuous rendering.
- Plain lyrics, instrumental tracks and unavailable lyrics cannot prove synced seeking. Check both title and artist when choosing another recording.
- Let a short song play to its end, such as “play wild honey pie by the beatles” (53 s). The next song has to start within a second. The play log shows it: consecutive `ZPLAYEDAT` values in `default.store` differ by the song's length. Twice the length means an outdated bridge, and silence for the listener.
- Tap the progress bar once. The position must not jump. Dragging moves the song with the finger.
