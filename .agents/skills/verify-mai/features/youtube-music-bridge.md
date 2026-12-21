# YouTube Music bridge

The local Python FastAPI bridge (`bridge/server.py`) exposes YouTube Music search, native watch-playlist radio, cached 2026 new releases, URL prefetching, and HTTP `HEAD` + `Range`/`206` audio streaming for `AVQueuePlayer`.

## Sub-features

- `bridge-configure-deeplink` configures Mai's bridge URL and switches provider to YouTube Music via `mai://configure`.
- `bridge-settings-test` verifies connectivity from Mai's Settings sheet (`Test Connection` → `"YouTube Music bridge is online."`).
- `bridge-explore-new` returns parallelized, warmed 2026 releases with Retina `544x544` thumbnails and `release_year`.
- `bridge-range-stream` serves `HEAD` and `Range: bytes=0-4095` (`206 Partial Content`, `audio/mp4`) with transparent `403` URL re-resolution.

## How to get to it (user POV)

- Open `Settings` (top-right slider button) → select `YouTube Music` → enter URL (and optional token) → tap `Test Connection`.
- Or open a one-tap `mai://configure?url=...&token=...` deep link on iOS.

## Driving it with agent-device

Preconditions:

- Isolated verification bridge is running on `http://127.0.0.1:$MAI_VERIFY_PORT` (`doctor.sh` reports `HEALTHY`).

- **Configure via deep link.** Run `"$AD" open com.mai.agent "mai://configure?url=http://127.0.0.1:$MAI_VERIFY_PORT"`. If iOS presents the SpringBoard `"Open in “Mai”?"` alert, run `"$AD" snapshot -i` and press the `"Open"` button ref (`"$AD" press "@e_open"`) rather than `"$AD" alert accept`.
- **Verify in Settings.** Tap `[button] "Settings"`, run `"$AD" snapshot -i`. Confirm `[button] "YouTube Music" [selected]` and `[text-field] "http://127.0.0.1:$MAI_VERIFY_PORT"`. Tap `[cell] "Test Connection"` (full-row button), wait `1s`, then `"$AD" snapshot -i > "$EVIDENCE_DIR/settings-online.aria.txt"`. Snapshot shows `"YouTube Music bridge is online."`. Tap `[button] "Selected"` to dismiss.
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
- Keep `MAI_BRIDGE_TOKEN` unset on the isolated local-only verification port (`127.0.0.1:$MAI_VERIFY_PORT`), or pass matching `&token=...` in `mai://configure`.
