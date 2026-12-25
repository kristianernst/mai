# Juju verification map

This directory is the maintained source for verifying the user-facing behavior of Juju (`com.mai.agent`). Read this index before driving the app, then follow the matching feature file as the literal recipe.

## Baseline preconditions

- Check the [Xcode Metal Toolchain prerequisite](../SKILL.md) before building.
- Mute the Mac host before driving Simulator audio: `osascript -e 'set volume with output muted'`.
- Start an isolated verification bridge on `http://127.0.0.1:$MAI_VERIFY_PORT` (default `18765`, never port `8765`) with `.agents/skills/verify-mai/scripts/start-verify-bridge.sh "$RUN_ID" "$MAI_VERIFY_PORT"`.
- Call T3 Code `device_open(hostId, deviceId)` and bind `AD` to the returned `agent-device` command.
- Build and install `Mai.app` (`Debug`, from `project-personal.yml` for anything that plays from the bridge) on the chosen Simulator (`$SIM_UDID`). Launch with `"$AD" open com.mai.agent --relaunch`.
- Run `.agents/skills/verify-mai/scripts/doctor.sh "$MAI_VERIFY_PORT" "$SIM_UDID"` and require `Bridge` healthy, `ExploreNew: HTTP 200`, and `Mac Muted: true`.
- Point Juju at the isolated bridge once via deep link: `"$AD" open com.mai.agent "mai://configure?url=http://127.0.0.1:$MAI_VERIFY_PORT"`.
- Never drive a Simulator concurrently with another verification run.

## Driving conventions

- Start every recipe from the baseline state unless its preconditions say otherwise.
- Prefer accessibility labels from `"$AD" snapshot -i` (`"Play"`, `"Pause"`, `"Speak to Juju"`, `"Next"`, `"Lyrics"` / `"Show lyrics"`, `"Up Next"`, `"Ask anything"`, `"Profile"`) over screen coordinates. Replace each example ref with the current one. After each action or posture change, take another snapshot before targeting a control.
- Omit `--settle` while live playback is running because elapsed/remaining timecodes update every `0.5s`; use `sleep 1 && "$AD" snapshot -i` instead.
- Capture visual proof via `device_screenshot` or `"$AD" screenshot "$EVIDENCE_DIR/<name>.png"`.
- Run `.agents/skills/verify-mai/scripts/cleanup.sh "$RUN_ID"` after every run (and after failed runs). Never remove `$EVIDENCE_DIR` during cleanup.

## Proof and skip reporting

- Capture both the user action and the resulting state, not only the final screen.
- UI proof includes an accessibility snapshot (`snapshot -i`) and a screenshot with the active song or surface visible.
- Bridge proof includes the HTTP response status/body or `$EVIDENCE_DIR/bridge.log` showing `200`/`206 Partial Content`.
- Test proof includes exit code `0` and logs under `$EVIDENCE_DIR/`.
- Record the feature ID and entry point with every proof artifact.
- Report any unreachable path (e.g. signing in to Spotify, which needs the owner’s account, or real microphone capture on Simulator without audio input hardware) honestly with the unmet precondition — never claim it verified through a stand-in.

## Feature entry contract

Each feature file starts with an H1 title and one paragraph describing the user-visible behavior, followed by exactly four H2 sections in this order:

1. `Sub-features` lists short IDs with one line for each behavior.
2. `How to get to it (user POV)` lists every user entry point.
3. `Driving it with agent-device` starts with `Preconditions:` and pairs each user action with an exact command and observable result.
4. `Gotchas` lists traps that can waste or invalidate a verification run.

## Features

- [Companion and playback](./companion-and-playback.md) covers Juju, the love reaction, playback controls and the track thumbnail.
- [Now Playing and synced lyrics](./now-playing-and-lyrics.md) covers the vinyl sleeve, scrubber, swipe-to-remove in Up Next, synced lyrics and playback across Duo folds.
- [X-Algo discovery and steering](./x-algo-discovery-and-steering.md) covers typing and editing requests, natural requests (`"play instant crush by daft punk"`), `"surprise me"` fresh discovery, asking for `"more like this"`, `"never play <artist or style>"` bans, `"no jazz"` for now, early skips and unsent drafts across folds.
- [Dance with me](./dance-with-me.md) covers the camera mode, its first screen, the countdown, videos and folding in the middle of a dance.
- [Find it again](./find-it-again.md) covers questions about songs played before, the history page, private sessions and what Juju has learned.
- [Talking](./talking.md) covers questions, small talk, settings and queue requests by voice, house rules, and what happens when someone is in trouble.
- [Profile](./profile.md) covers making Juju yours, liked songs, music sources, privacy and deleting, on every posture.
- [Apple Music](./apple-music.md) covers connecting, playing, the shared queue, hearts, saving a playlist, and what only a phone can show.
- [YouTube Music bridge](./youtube-music-bridge.md) covers setting up the address, `mai://configure` deep link, `Test Connection`, `/explore/new`, `/search`, `/related`, and `206 Partial Content` streaming.
- [Background and Lock Screen](./background-and-lockscreen.md) covers continuous playback on the Home Screen, Dynamic Island live artwork, and runtime checks for audio hang warnings.
