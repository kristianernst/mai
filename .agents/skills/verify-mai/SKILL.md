---
name: verify-mai
description: "Drive and verify the Juju native iOS music agent (SwiftUI Liquid Glass app on iOS Simulator, with Apple Music, or Spotify and the local YouTube Music bridge in a personal build) the way a user does. Reach for this skill to prove UI flows, gestures, folding, discovery, synced lyrics, background audio or bridge streaming before claiming changes work. For builds, tests, requests and screenshots without driving, run ./verify."
---

# Verify Juju

Scripted end-to-end verification playbook for **Juju** (`com.mai.agent`, native iOS 26/27 SwiftUI app + local Python FastAPI YouTube Music bridge at `bridge/server.py`). Read [`features/README.md`](features/README.md) before driving a feature.

## Surface & Isolation

- **Primary surface:** Native iOS app `Juju` (`com.mai.agent`) on a booted iOS 26+ Simulator (`iPhone Duo`, UDID `D009F5A1-5D9D-4A35-BA67-5C7E4F184768`, or any booted iOS 26+ Simulator from `device_list`).
- **Secondary surface:** Local FastAPI bridge (`bridge/server.py`), for personal builds only, providing YouTube Music `/health`, `/search`, `/related`, `/explore/new`, `/prefetch`, and Range-capable `/stream`.
- **Isolation rules:**
  - **Never double-drive a single Simulator:** only one verification run may drive a given Simulator UDID at a time.
  - **Never collide with the user's live bridge on port `8765`:** start verification bridges on an isolated port (`MAI_VERIFY_PORT`, default `18765`) with a run-scoped `RUN_ID` and PID file at `build/verify-scratch/$RUN_ID/bridge.pid`.
  - **Always mute Mac audio before launching Simulator playback:** `osascript -e 'set volume with output muted'`.

## Launch

The companion's shaders require Xcode’s **Metal Toolchain**. Check with `xcrun metal --version` before building. If missing, install Metal Toolchain in Xcode Settings → Components or run `xcodebuild -downloadComponent MetalToolchain`. Use the iOS 27.1+ SDK and a Duo Simulator for the system sidebar and fold checks.

1. Pick a run ID and mute Mac audio:
   ```bash
   export RUN_ID="verify-$(date +%Y%m%d-%H%M%S)"
   export MAI_VERIFY_PORT="${MAI_VERIFY_PORT:-18765}"
   export EVIDENCE_DIR="build/verify-artifacts/$RUN_ID"
   export SCRATCH_DIR="build/verify-scratch/$RUN_ID"
   mkdir -p "$EVIDENCE_DIR" "$SCRATCH_DIR"
   osascript -e 'set volume with output muted'
   ```
2. Start the isolated verification bridge (with startup warm-up for `/explore/new`):
   ```bash
   .agents/skills/verify-mai/scripts/start-verify-bridge.sh "$RUN_ID" "$MAI_VERIFY_PORT"
   ```
   **Ready condition:** `GET http://127.0.0.1:$MAI_VERIFY_PORT/health` returns `200 {"status":"ok",...}` AND `GET /explore/new?limit=3` returns `200` with JSON `tracks`.
3. Call `device_list` to identify the Simulator if needed, then `device_open(hostId, deviceId)`. Set `SIM_UDID` to the chosen device ID and `AD` to the exact bound command path returned by T3 Code.
4. Generate, build and install on that Simulator. Most recipes play from the test bridge, which only a personal build has. To see what people get, leave out `--spec project-personal.yml`. That build has only Apple Music, which plays without a sound in the Simulator.
   ```bash
   set -o pipefail
   /opt/homebrew/bin/xcodegen generate --spec project-personal.yml
   xcodebuild build -project Mai.xcodeproj -scheme Mai -configuration Debug \
     -destination "id=$SIM_UDID" -derivedDataPath build/DerivedData | tail -n 20
   xcrun simctl install "$SIM_UDID" build/DerivedData/Build/Products/Debug-iphonesimulator/Mai.app
   ```
5. Launch with `"$AD" open com.mai.agent --relaunch`. Keep the same session through all posture changes.

## Doctor

Run the read-only health check before driving (and whenever anything looks off):

```bash
.agents/skills/verify-mai/scripts/doctor.sh "$MAI_VERIFY_PORT" "$SIM_UDID"
```

Confirms: Mac output muted, git HEAD revision, `xcodegen` + `xcodebuild` + `bridge/.venv` present, Simulator booted, and isolated bridge `/health` + `/explore/new` returning `200`.

## Without driving anything

Most claims don't need a finger on the screen. [`./verify`](../../../verify) builds and runs the tests, says something to the whole app and prints what it did, and takes pictures of the screens. [AGENTS.md](../../../AGENTS.md) lists its commands. Use it first, and drive the app for what's left: gestures, animation, folding, and anything somebody would feel.

## Drive

Always drive iOS UI through the `agent-device` CLI returned by `device_open` — never `xcrun simctl` for taps, text entry, app launches, or screenshots.

- Inspect interactive controls by accessibility label:
  ```bash
  "$AD" snapshot -i
  ```
- Use the latest snapshot to resolve refs such as `@e_play` in the recipes. Refresh refs after each interaction, rotation or fold.
- **Home** shows `Play my mix` (accessibility label `Play`), the music source (`Music from YouTube Music`, opens the `Music` tab of Profile), `Profile` and the companion, labeled `Juju`. With Apple Music only, the source line is there just while the account needs something, such as `Connect Apple Music`. Tap Juju to talk, tap again to send, or hold it to talk until release.
- **Duo sidebar** usually sits on the right and can move left after rotation. In open portrait and tabletop layouts, look near the lower right. `Profile` is on top. With a track loaded, `Up Next`, `Lyrics` and `Dance with me` sit at the bottom, on one line with `Ask anything`. Earlier iPhones have `Profile` at the top right and `Lyrics` and `Up Next` on either side of the transport controls.
- **Requests** go into the text view `Ask anything`, which is always on screen, or through `Speak to Juju`. Tap the field, enter text, then use `Send request` or `Close`. `Send request` appears with the first character. Return sends too. While listening, use `Send speech` or `Cancel`, or tap the waveform (`Type instead`) to edit the words Juju heard. While Juju thinks or speaks, `Stop` returns to the music. The transport controls come back when the exchange ends.
- **Speech without a microphone:** The Simulator can't transcribe speech. In Debug builds, set the words Juju should hear before launching, with `|` between requests: `xcrun simctl spawn "$SIM_UDID" defaults write com.mai.agent MAI_SPEECH_SCRIPT "play too sweet by hozier|I love this song"`. This covers the interface, turn ending and routing. It doesn't cover the microphone or recognition. Run real recordings through `SpeechTranscription` on a Mac for those, and say plainly which parts only a phone can confirm.
- **Siri** uses the same actions as the Shortcuts app. Launch Juju once, run `"$AD" open com.apple.shortcuts`, go back to `Library` and pick `Juju` under `Apps`. Tap the tiles by position. A result banner covers them until you press `OK` or `Done`. `Mellow` should start music without opening Juju, `Love This Song` names the song it added, and `Talk to Juju` opens Juju already listening. This doesn't test how Siri hears a phrase.
- **Playback** includes `Previous`, `Play` / `Pause`, `Next`, `Like` and `Playback position`. Tap the title and artist beside the thumbnail to see the record. Use `Back to Juju` to return.
- **Panels** replace the artwork on compact screens. Tap the selected sidebar button again or use `Close panel`. Expanded playback defaults to `Up Next` except on the half-open Duo in portrait, where the waveform opens `Visualizer`. Follow [the Duo journey](features/now-playing-and-lyrics.md) for all postures.
- **Cost on a real phone:** with the phone unlocked, run `DEVICECTL_CHILD_MAI_METER=1 xcrun devicectl device process launch --console --terminate-existing --device "$PHONE_UDID" com.mai.agent`. Once a second it prints frames per second, GPU time and heat for drawing the companion. A 120 Hz frame lasts 8.3 ms. The renderer thins the fur above 6 ms.
- **Spotify**, in a personal build and without an account: set `xcrun simctl spawn "$SIM_UDID" defaults write com.mai.agent MAI_SPOTIFY_STUB -bool true` before launching to see the connected account under `Music` in Profile. It can't play. Everything up to Spotify's own sign-in page works without the stub. `Connect Spotify` has to go straight there, because `SPOTIFY_APP_ID` in `project-personal.yml` is filled in.
- **Profile** has the tabs `Juju`, `Memory` and `Music`, a `Close` button and a `Privacy` line at the bottom of each tab. [Its guide](features/profile.md) covers all of them.
- **Important:** While music is playing, the elapsed/remaining timecode updates every `0.5s`, which can cause `--settle` to hit its 10s budget. Omit `--settle` on taps during active playback and follow with `sleep 1 && "$AD" snapshot -i`.
- Open a setup link to the isolated verification bridge.
  ```bash
  "$AD" open com.mai.agent "mai://configure?url=http://127.0.0.1:$MAI_VERIFY_PORT"
  ```
  If SpringBoard asks to open Juju, take a fresh snapshot and press the `Open` button ref. Verify Juju shows the intended loopback address, then press `Connect` using a fresh snapshot.

## Evidence

Save all proof artifacts in `$EVIDENCE_DIR` (`build/verify-artifacts/$RUN_ID/`, gitignored so it never dirties the repo):

- **Proof standards:**
  - Exercise the real user path (deep link / button taps / keyboard steering / live bridge HTTP), never internal setters.
  - Capture the **action and resulting state** (pre-action + post-action `snapshot -i`, screenshots via `device_screenshot` or `"$AD" screenshot "$EVIDENCE_DIR/<name>.png"`, bridge request log `$SCRATCH_DIR/bridge.log` copied into `$EVIDENCE_DIR/`, and test transcripts).
  - Verify side effects: bridge logs show `GET /search`, `GET /related`, `GET /explore/new`, `POST /prefetch`, and `GET /stream/... 206 Partial Content`; background test confirms elapsed time advances while on Home Screen.
  - Record feature ID and entry point in `$EVIDENCE_DIR/summary.txt`.

## Cleanup

Tear down ONLY what this verification run started — **never** `pkill` by process name (the user may have a live Mac Studio bridge on port `8765` + `cloudflared` tunnel running):

```bash
.agents/skills/verify-mai/scripts/cleanup.sh "$RUN_ID"
```

After cleanup, verify proof artifacts survive in `build/verify-artifacts/$RUN_ID/`:

```bash
ls -la "$EVIDENCE_DIR"
```

## Helpers

All helper scripts are executable under `.agents/skills/verify-mai/scripts/`:

- `.agents/skills/verify-mai/scripts/start-verify-bridge.sh <RUN_ID> [PORT]` — starts an isolated `uvicorn` bridge for verification, writes PID to `build/verify-scratch/<RUN_ID>/bridge.pid`, waits for `/health` readiness.
- `.agents/skills/verify-mai/scripts/doctor.sh [PORT] [SIM_UDID]` — read-only preflight check (mute state, toolchain, git SHA, Simulator state, bridge health & `/explore/new`).
- `.agents/skills/verify-mai/scripts/cleanup.sh <RUN_ID>` — kills only the PID in `build/verify-scratch/<RUN_ID>/bridge.pid`, deletes `build/verify-scratch/<RUN_ID>`, preserves `build/verify-artifacts/<RUN_ID>`.
