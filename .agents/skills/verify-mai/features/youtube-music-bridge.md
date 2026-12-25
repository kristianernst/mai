# YouTube Music bridge

The local Python FastAPI bridge (`bridge/server.py`) exposes YouTube Music search, native watch-playlist radio, cached 2026 new releases, URL prefetching, and HTTP `HEAD` + `Range`/`206` audio streaming for `AVQueuePlayer`.

## Sub-features

- `bridge-configure-deeplink` configures Juju's bridge URL and switches provider to YouTube Music via `mai://configure`.
- `bridge-settings-test` verifies connectivity from the YouTube Music page (`Test connection` → `"Your Mac answers."`).
- `bridge-honest-length` checks that songs end when their sound does. YouTube writes a song's length in the header and again in the pieces that follow. Apple's player adds the two, so `mp4_header.py` clears the first.
- `bridge-explore-new` returns parallelized, warmed 2026 releases with Retina `544x544` thumbnails and `release_year`.
- `bridge-range-stream` serves `HEAD` and `Range: bytes=0-4095` (`206 Partial Content`, `audio/mp4`) with transparent `403` URL re-resolution.

## How to get to it (user POV)

- Open `Profile` → `Music` → `YouTube Music` → enter URL (and optional token) → tap `Test connection`. The source line on Home opens the same tab.
- Or open a `mai://configure?url=...` link and confirm the server in Juju.

## Driving it with agent-device

Preconditions:

- Isolated verification bridge is running on `http://127.0.0.1:$MAI_VERIFY_PORT` (`doctor.sh` reports `HEALTHY`).

- **Configure via deep link.** Run `"$AD" open com.mai.agent "mai://configure?url=http://127.0.0.1:$MAI_VERIFY_PORT"`. If iOS presents the SpringBoard `"Open in “Juju”?"` alert, run `"$AD" snapshot -i` and press the `"Open"` button ref (`"$AD" press "@e_open"`) from that snapshot. In Juju, check the loopback address and press the `Connect` button from a fresh snapshot.
- **Verify in Profile.** Tap `[button] "Profile"`, then `[button] "Music"`, and run `"$AD" snapshot -i`. Confirm `[button] "YouTube Music, Juju plays from here"` and tap it. Confirm `[text-field] "http://127.0.0.1:$MAI_VERIFY_PORT"`. Tap `Test connection` (full-row button), wait `1s`, then `"$AD" snapshot -i > "$EVIDENCE_DIR/settings-online.aria.txt"`. Snapshot shows `"Your Mac answers."`. Go `back`, then tap `[button] "Close"` to dismiss.
- **HTTP smoke check.** Probe `/explore/new` and `/stream` directly and record output in `$EVIDENCE_DIR/bridge-http.txt`:
  ```bash
  curl -sf "http://127.0.0.1:$MAI_VERIFY_PORT/explore/new?limit=3" | tee "$EVIDENCE_DIR/explore-new.json"
  TRACK_ID="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["tracks"][0]["id"])' < "$EVIDENCE_DIR/explore-new.json")"
  curl -s -o /dev/null -w "HEAD:%{http_code} %{content_type}\n" -I "http://127.0.0.1:$MAI_VERIFY_PORT/stream/$TRACK_ID"
  curl -s -o /dev/null -w "RANGE:%{http_code} %{size_download}B %{content_type}\n" -H "Range: bytes=0-4095" "http://127.0.0.1:$MAI_VERIFY_PORT/stream/$TRACK_ID"
  ```
  Output shows `HEAD:200 audio/mp4` (or valid audio MIME) and `RANGE:206 4096B`.

## Gotchas

- Never start a verification bridge on port `8765` if the user's persistent Mac Studio Cloudflare tunnel bridge is running there.
- Keep `MAI_BRIDGE_TOKEN` unset on the isolated local-only verification port (`127.0.0.1:$MAI_VERIFY_PORT`). Use a guest profile without a browser auth file.
