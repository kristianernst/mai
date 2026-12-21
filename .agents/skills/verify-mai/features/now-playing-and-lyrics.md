# Now Playing and synced lyrics

Now Playing displays a spinning vinyl peeking behind the 544x544 Retina album sleeve, an interactive scrubber with accurate catalog duration, an Up Next sheet with swipe-to-remove, and in-place Apple Music-style synced lyrics powered by LRCLIB.

## Sub-features

- `now-playing-vinyl` displays real album cover, spinning disc, track title, artist, and accurate elapsed/remaining timecodes.
- `now-playing-lyrics` flips in-place to progressive-blur time-synced lyrics where tapping a line seeks playback.
- `now-playing-up-next` opens the curated upcoming radio queue, supports tap-to-jump and swipe-to-remove.
- `now-playing-dismiss` returns smoothly to Companion via `Back to Mai` or swipe-down gesture.

## How to get to it (user POV)

- Tap the floating Now Playing pill (`"<Title>, <Artist>"`) on Companion to open the vinyl stage.
- Tap `Lyrics` on the floating pill to open Now Playing with synced lyrics already expanded.
- Tap `Show lyrics` / `Hide lyrics` (`quote.bubble`) or `Up Next` (`list.bullet`) inside Now Playing.

## Driving it with agent-device

Preconditions:

- A vocal track with LRCLIB lyrics (such as `"Instant Crush (feat. Julian Casablancas)"` by Daft Punk) is actively playing via the isolated bridge.

- **Open vinyl stage.** Tap the floating pill ref (`[button] "Instant Crush..."`). Run `"$AD" press "@e_pill" && sleep 1 && "$AD" snapshot -i > "$EVIDENCE_DIR/now-playing.aria.txt"`. Snapshot displays track title, artist, `"Love track"`, `"Show lyrics"`, `"Up Next"`, elapsed time (`0:xx`), and remaining time consistent with real song duration (`-5:xx` for Instant Crush, never 2x `-10:xx`).
- **Open synced lyrics.** Tap `[button] "Show lyrics"`. Run `"$AD" press "@e_lyrics" && sleep 2 && "$AD" snapshot -i > "$EVIDENCE_DIR/lyrics.aria.txt"`. Snapshot contains a scrollable `[scroll-area]` of lyric line buttons and `[button] "Hide lyrics"`.
- **Open Up Next.** Tap `[button] "Up Next"`. Run `"$AD" press "@e_upnext" && sleep 1 && "$AD" snapshot -i > "$EVIDENCE_DIR/up-next.aria.txt"`. Snapshot shows `[navigation-bar] "Up Next"` and a list of upcoming tracks from distinct artists.
- **Dismiss sheets and return.** Tap `[button] "Selected"` (checkmark) to close Up Next (on compact/folded displays where `"Selected"` reports `[covered]` by the navigation bar, tap a queued track row to jump or drag `"Sheet Grabber"` downward), then `[button] "Back to Mai"` to return to Companion.
- **Proof.** Capture screenshots of the vinyl stage (`now-playing.png`), live synced lyrics (`lyrics.png`), and Up Next sheet (`up-next.png`) under `$EVIDENCE_DIR/`.

## Gotchas

- Instrumental or obscure tracks legitimately show `"Instrumental"` or `"Lyrics unavailable for this track"` from LRCLIB; use a known vocal track like Daft Punk's *Instant Crush* to prove synced scrolling.
- Remaining time for YouTube Music `/related` tracks must match catalog duration (parsed from ytmusicapi `"length"`), not AVFoundation's 2x DASH/SBR M4A estimate.
