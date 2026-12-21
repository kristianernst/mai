# X-Algo discovery and steering

Steering lets the listener ask for a specific song/artist, trigger a fresh-release discovery burst, expand related radio, ban an artist on word boundaries, or skip early with 0 ms delay while Mai pivots the upcoming tail in the background.

## Sub-features

- `steer-direct-song` honors explicit song/artist requests (Slot 0 pinned) and builds a diverse related radio arc.
- `steer-surprise-me` triggers `.discoverFresh` via fast path, pulling taste-gated 2026 releases and 2-hop out-of-network artists.
- `steer-more-like-this` inserts related tracks at the front of Up Next and syncs `AVQueuePlayer` without duplicating existing IDs.
- `steer-ban-artist` persists a word-boundary artist ban, purges matching queued tracks, and skips immediately if playing.
- `steer-instant-early-skip` advances in 0 ms when skipping under 28 s with a queued track and splices a freshly pivoted tail in the background.

## How to get to it (user POV)

- Tap `Speak to Mai` (mic button) on the bottom dock (falls back to `"Steer the vibe…"` keyboard field on Simulator without mic hardware).
- Press and hold `Mai` to speak on a physical iPhone.
- Tap `Next` (`forward.fill`) on the dock or Lock Screen to skip.

## Driving it with agent-device

Preconditions:

- Baseline preconditions met (`doctor.sh` passes, Mai pointed at `http://127.0.0.1:$MAI_VERIFY_PORT`).

- **Direct song request.** Tap `[button] "Speak to Mai"`, run `"$AD" snapshot -i`, fill `[text-field]` (`"Steer the vibe…"`) with `"play instant crush by daft punk"`, tap `[button] "Up"`, wait `6s`, then `"$AD" snapshot -i > "$EVIDENCE_DIR/steer-direct.aria.txt"`. Floating pill shows `"Instant Crush (feat. Julian Casablancas), Daft Punk, Julian Casablancas"` and `"Pause"`.
- **0 ms early skip + background tail pivot.** Within 28 s of track start, tap `[button] "Next"`. Run `"$AD" press "@e_next" && sleep 1 && "$AD" snapshot -i > "$EVIDENCE_DIR/early-skip.aria.txt"`. The active track switches immediately (does not stall 5–12 s on `"Play"`/`thinking`), and `$SCRATCH_DIR/bridge.log` shows follow-up background pivot searches/related calls.
- **Fresh discovery burst (`surprise me`).** Tap `[button] "Speak to Mai"`, fill `"surprise me"`, tap `[button] "Up"`, wait `6s`, then `"$AD" snapshot -i > "$EVIDENCE_DIR/steer-surprise.aria.txt"`. A fresh track plays and `$SCRATCH_DIR/bridge.log` records `GET /explore/new` (`200`) plus `GET /search` / `GET /related`.
- **Proof.** Save accessibility snapshots, bridge log excerpt showing `/search`, `/related`, `/explore/new`, `/prefetch`, and `/stream/... 206`, plus screenshots in `$EVIDENCE_DIR/`.

## Gotchas

- After `"$AD" fill "@e_field" "..." --settle`, the `"Up"` send button transitions from `[disabled]` to enabled with a new ref; either take a fresh `snapshot -i` or omit `--settle` on `fill` and snapshot before pressing `"Up"`.
- Unrelated global `/explore/new` tracks (e.g. movie soundtracks) are scored below the `0.45` taste floor by design; verify they do not hijack a Daft Punk / electronic set.
