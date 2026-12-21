# Companion and playback

Companion is Mai's home stage: an expressive headphone companion floating over a cover-harmonized Liquid Glass atmosphere with transport controls and a floating Now Playing pill once music begins.

## Sub-features

- `companion-play` starts an autonomous curated set from idle and reveals the floating Now Playing pill.
- `companion-pause-resume` toggles active playback cleanly between playing and paused states.
- `companion-boop-love` taps Mai directly to trigger the love pulse and persist a loved listening signal.
- `companion-pill-nav` opens Now Playing (pill body) or jumps directly to Synced Lyrics (`Lyrics` button).

## How to get to it (user POV)

- Launch Mai (`com.mai.agent`) to land on Companion.
- Tap `Play` on the bottom Liquid Glass dock to start autonomous playback.
- Tap `Mai` in the center of the canvas to love the playing track.
- Tap the floating Now Playing pill or its `Lyrics` quote button once a track is active.

## Driving it with agent-device

Preconditions:

- Baseline preconditions met (`doctor.sh` passes, Mai launched with `--relaunch`, configured for `http://127.0.0.1:$MAI_VERIFY_PORT`).

- **Start autonomous playback.** Tap `Play`. Run `"$AD" press "@e_play"` (ref for `[button] "Play"`), wait `6s`, then `"$AD" snapshot -i > "$EVIDENCE_DIR/companion-playing.aria.txt"`. The dock button changes from `"Play"` to `"Pause"` and a floating pill `[button] "<Title>, <Artist>"` plus `[button] "Lyrics"` appear.
- **Boop to love.** Tap Mai. Run `"$AD" press "@e_mai"` (ref for `[button] "Mai"`). Playback continues uninterrupted and the companion plays the blush/hop animation.
- **Pause and resume.** Tap `Pause`, then tap `Play`. Run `"$AD" press "@e_pause" && sleep 1 && "$AD" snapshot -i` (shows `[button] "Play"`), then `"$AD" press "@e_play" && sleep 1 && "$AD" snapshot -i` (returns to `[button] "Pause"`).
- **Proof.** Capture screenshot `"$AD" screenshot "$EVIDENCE_DIR/companion-playing.png"` (or `device_screenshot`). Companion shows happy `^ ^` eyes, dynamic cover-tinted mesh, real album artwork in the floating pill, and `Pause` active.

## Gotchas

- First autonomous play invokes on-device Apple `FoundationModels` plus parallel bridge searches (`~3–6s`); wait before snapshotting instead of immediately asserting failure.
- Hold-to-speak on `"Mai"` requires microphone hardware; on Simulator it falls back cleanly to keyboard steering.
- Do not use `--settle` while playing; the pill progress bar updates every `0.5s`.
- After playback begins, wait `~1s` and re-snapshot before tapping the floating Now Playing pill so its bottom slide-in transition finishes and it is no longer transiently `[covered]` by `"Speak to Mai"`.
