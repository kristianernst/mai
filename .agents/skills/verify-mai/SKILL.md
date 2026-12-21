---
name: verify-mai
description: "Drive and verify the Mai native iOS music agent (SwiftUI Liquid Glass app on iOS Simulator + local YouTube Music FastAPI bridge) the way a user does. Reach for this skill to prove UI flows, Wave 2 X-Algo discovery/newness, LRCLIB synced lyrics, background audio, or bridge streaming before claiming changes work."
---

# Verify Mai

Scripted end-to-end verification playbook for **Mai** (`com.mai.agent`, native iOS 26/27 SwiftUI app + local Python FastAPI YouTube Music bridge at `bridge/server.py`). Read [`features/README.md`](features/README.md) before driving a feature.

## Surface & Isolation

- **Primary surface:** Native iOS app `Mai` (`com.mai.agent`) on a booted iOS 26+ Simulator (`iPhone Duo`, UDID `D009F5A1-5D9D-4A35-BA67-5C7E4F184768`, or any booted iOS 26+ Simulator from `device_list`).
- **Secondary surface:** Local FastAPI bridge (`bridge/server.py`) providing YouTube Music `/health`, `/search`, `/related`, `/explore/new`, `/prefetch`, and Range-capable `/stream`.
- **Isolation rules:**
  - **Never double-drive a single Simulator:** only one verification run may drive a given Simulator UDID at a time.
  - **Never collide with the user's live bridge on port `8765`:** start verification bridges on an isolated port (`MAI_VERIFY_PORT`, default `18765`) with a run-scoped `RUN_ID` and PID file at `build/verify-scratch/$RUN_ID/bridge.pid`.
  - **Always mute Mac audio before launching Simulator playback:** `osascript -e 'set volume with output muted'`.

## Launch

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
3. Generate, build, and install `Mai.app` onto the booted Simulator:
   ```bash
   set -o pipefail
   /opt/homebrew/bin/xcodegen generate
   xcodebuild build -project Mai.xcodeproj -scheme Mai -configuration Debug \
     -destination "id=$SIM_UDID" -derivedDataPath build/DerivedData | tail -n 20
   xcrun simctl install "$SIM_UDID" build/DerivedData/Build/Products/Debug-iphonesimulator/Mai.app
   ```
4. Open the Simulator in T3 Code's Device panel so UI actions and screenshots go through the bound `agent-device` wrapper:
   - Call `device_list` (if `hostId`/`deviceId` unknown), then `device_open(hostId, deviceId)`.
   - Save the returned command path as `AD`.
   - Launch fresh: `"$AD" open com.mai.agent --relaunch`

## Doctor

Run the read-only health check before driving (and whenever anything looks off):

```bash
.agents/skills/verify-mai/scripts/doctor.sh "$MAI_VERIFY_PORT" "$SIM_UDID"
```

Confirms: Mac output muted, git HEAD revision, `xcodegen` + `xcodebuild` + `bridge/.venv` present, Simulator booted, and isolated bridge `/health` + `/explore/new` returning `200`.

## Automated Unit & Build Suite

Run the full Swift (`SWIFT_STRICT_CONCURRENCY: complete`) + Python `pytest` + Release/`arm64` verification suite and save transcripts into `$EVIDENCE_DIR`:

```bash
.agents/skills/verify-mai/scripts/run-tests.sh "$SIM_UDID" "$EVIDENCE_DIR"
```

## Drive

Always drive iOS UI through the `agent-device` CLI returned by `device_open` — never `xcrun simctl` for taps, text entry, app launches, or screenshots.

- Inspect interactive controls by accessibility label:
  ```bash
  "$AD" snapshot -i
  ```
- Stable accessibility labels across Mai:
  - **Companion (Home):** `"Settings"`, `"Mai"` (tap = boop/love, hold = voice steer), `"Play"` / `"Pause"`, `"Speak to Mai"`, `"Next"`, `"Lyrics"`, and the floating Now Playing pill (`"<Title>, <Artist>"`).
  - **Keyboard Steer Dock:** `"Steer the vibe…"` (text field), `"Up"` (send button), `"Close"`.
  - **Now Playing:** `"Back to Mai"`, `"Love track"`, `"Show lyrics"` / `"Hide lyrics"`, `"Up Next"`.
  - **Settings:** `"Spotify"`, `"YouTube Music"`, `"Preview"`, `"Test Connection"`, `"Mai talks between songs"`, `"Reset Taste Memory"`, `"Selected"` (checkmark dismiss).
- **Important:** While music is playing, the elapsed/remaining timecode updates every `0.5s`, which can cause `--settle` to hit its 10s budget. Omit `--settle` on taps during active playback and follow with `sleep 1 && "$AD" snapshot -i`.
- Configure Mai to use the isolated verification bridge in one tap via deep link (no typing in Settings):
  ```bash
  "$AD" open com.mai.agent "mai://configure?url=http://127.0.0.1:$MAI_VERIFY_PORT"
  ```
  iOS presents a SpringBoard `"Open in “Mai”?"` confirmation alert; run `"$AD" snapshot -i` and press the `"Open"` button ref (`"$AD" press "@e_open"`) instead of `"$AD" alert accept` (which can fail with an HID display-size error on SpringBoard alerts).
- After starting playback, wait `~1s` for the floating Now Playing pill's bottom slide-in animation to settle before pressing it (pressing mid-animation can report `[covered]` by `"Speak to Mai"`).
- On compact/folded displays (such as `iPhone Duo`), the `Up Next` sheet's `"Selected"` checkmark button can report `[covered]` by the navigation bar; dismiss the sheet by tapping a queued track row or dragging `"Sheet Grabber"` downward.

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
- `.agents/skills/verify-mai/scripts/run-tests.sh <SIM_UDID> <EVIDENCE_DIR>` — runs `xcodebuild test` (35+ Swift tests), `pytest` (20+ bridge tests), and saves logs into `<EVIDENCE_DIR>`.
- `.agents/skills/verify-mai/scripts/cleanup.sh <RUN_ID>` — kills only the PID in `build/verify-scratch/<RUN_ID>/bridge.pid`, deletes `build/verify-scratch/<RUN_ID>`, preserves `build/verify-artifacts/<RUN_ID>`.
