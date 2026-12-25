# Background and Lock Screen

Check whether playback continues in the background, system media controls show the current track and audio session changes produce runtime warnings.

## Sub-features

- `bg-home-continuity` continues streaming audio while Juju is backgrounded on the Home Screen and advances elapsed time accurately.
- `bg-dynamic-island` publishes real track title, artist, duration, and 544x544 artwork to `MPNowPlayingInfoCenter`.
- `bg-no-hang-risk` keeps all `AVAudioSession` category/activation IPC off the main thread (`0` `[AVAudioSession Hang Risk]` diagnostics).

## How to get to it (user POV)

- Start playing a track in Juju, then swipe up to the iOS Home Screen or switch to another app (or lock iPhone).
- Observe the Dynamic Island / Lock Screen Now Playing pill, wait several seconds, then reopen Juju.

## Driving it with agent-device

Preconditions:

- A YouTube Music track is actively playing in Now Playing (`0:xx` visible and advancing).

- **Record foreground timecode.** Run `"$AD" snapshot -i > "$EVIDENCE_DIR/bg-before.aria.txt"` and note elapsed time `T1` (e.g. `0:15`).
- **Background to Home Screen.** Run `"$AD" home && sleep 2`. Capture Home Screen screenshot via `device_screenshot` or `"$AD" screenshot "$EVIDENCE_DIR/bg-home.png"`. Record whether system playback artwork or a waveform is visible on the chosen display.
- **Wait and return to Juju.** Run `sleep 5 && "$AD" open com.mai.agent && sleep 1 && "$AD" snapshot -i > "$EVIDENCE_DIR/bg-after.aria.txt"`. Elapsed time `T2` has advanced by `~7+` seconds beyond `T1` while playback remained active (`"Pause"` button shown).
- **Inspect runtime logs.** Run:
  ```bash
  xcrun simctl spawn "$SIM_UDID" log show --last 2m --predicate 'process == "Juju"' --style compact \
    | grep -i -E "Hang Risk|CoreData: error|Assertion failed" > "$EVIDENCE_DIR/bg-runtime-errors.txt" || true
  ```
  Check that log collection succeeded and report any matching warnings or errors for this run.

## Gotchas

- Do not run `"$AD" snapshot -i` while on the Home Screen expecting Juju's UI; `agent-device` will foreground `com.mai.agent` if targeted while backgrounded. Capture the Home Screen visual with `device_screenshot` before reopening Juju.
- Report observed Home Screen continuity and any visible system artwork separately. Physical Lock Screen and AirPods route checks require hardware.
