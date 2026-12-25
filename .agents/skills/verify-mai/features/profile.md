# Profile

Profile is where someone makes Juju their own, finds the songs they liked, sees what Juju remembers and chooses where the music comes from. It has three tabs, `Juju`, `Memory` and `Music`, and a `Privacy` page that every tab links to.

## Sub-features

- `profile-mai` changes the character, colour, disc and voice, with Juju showing each change right away.
- `profile-liked` lists liked songs, plays all of them or from one onwards, and takes a heart back.
- `profile-memory` leads to what was played and what Juju learned, and holds the private session.
- `profile-sources` shows whether each source works, with one button to connect, fix or play from it.
- `profile-privacy` says what Juju is, what it keeps and what leaves the phone, and deletes it: what was talked about, what played, or everything.
- `profile-chatgpt` says what goes to OpenAI before somebody signs in, and signs out. Whoever connected when OpenAI got less is asked first: with `MAI_CHATGPT_STUB` set to `before`, `Let your AI see your music?` covers the start screen until somebody presses `Allow` or `Don’t allow`.
- `profile-postures` shows a sheet on a closed phone and the whole screen on an open Duo, with one half on each side of the fold.

## How to get to it (user POV)

- Tap `Profile` on the main screen. It opens at `Juju`.
- Tap the source line under the start screen’s title. It opens at `Music`.
- Tap the connection message when a source doesn’t answer. It opens that source’s own page, or `Music` when there’s only one source.

## Driving it with agent-device

Preconditions:

- Baseline preconditions met. Use a disposable profile for anything that deletes. Juju never stops moving on the first tab, so leave out `--settle`, wait a second and take a fresh snapshot.

1. **Make Juju blue.** Press `role=button label="Profile"`, then `role=button label="Blue"`. Expect `Stereo, Blue` as the name of the companion. Press `Chirp` and expect `Chirp, Blue`. Close Profile and confirm that the companion on the main screen has changed too.
2. **Disc.** Press `Margherita`. The disc behind Juju slips away, comes back as a pizza and runs down after a push. The line under the discs changes with it.
3. **Voice.** Open `Voice` and pick another name. Juju says a sentence in that voice, with a moving mouth, and `Hear this voice` turns into `Stop`. In the Simulator the voice may read `getting ready` for a while. Juju then speaks with the iPhone’s own voice.
4. **Liked songs.** Like two songs first. Press `Memory`. Expect `Liked songs`, their number and the newest song on top. Press `Like <title>`. The heart empties and the row stays. Press it again to undo. Press `Play <title> by <artist>`. Profile closes and that song plays, followed by the other liked songs.
5. **Connect Spotify**, in a personal build. Press `Music`, then `Connect Spotify`. Expect Spotify’s own sign-in page. Stop there without an account. Set `MAI_SPOTIFY_STUB` to see the connected state.
6. **A sleeping Mac**, in a personal build. Point Juju at a port where nothing runs and open `Music`. Expect `Your Mac doesn’t answer` and `Fix the connection`, which opens the page with the address.
7. **Delete the history.** Press `Privacy` at the bottom of any tab, then `Delete what you played` and `Delete all`. Expect `History deleted`, liked songs still under `Memory`, and nothing under `What you played`.
8. **Delete the conversation.** It takes a connected model, so start with `MAI_CHATGPT_STUB` set to `on`. Ask `why is this song so sad`, open `Privacy`, press `Delete what you talked about` and `Delete all`. Expect `Conversation deleted`, and `What Juju remembers` still has its notes. Under `Juju`, press `Account` and `Sign out`: the question names what you talked about.
9. **Clear everything.** On the same page, press `Clear everything` and confirm. The music stops, and `Memory` shows `Nothing liked yet`.
10. **Fold.** Open Profile on the closed Duo, go to `Memory` and open the phone. Profile fills the screen, still at `Memory`. Fold it halfway, upright and sideways, and confirm that nothing lies across the hinge. Close the phone and confirm that it’s a sheet again.

## Gotchas

- Songs liked on another source sit at the end of the list, dimmed. They can’t play until that source is chosen.
- `Play all` also includes likes from the connected music account, which the list doesn’t show.
- With the history off, and in a private session, Juju only learns from likes. `Privacy` says so. With it off, the conversation is gone when the app closes.
- `App icon` leads to a page with six icons. iOS confirms each change with an alert of its own, and `OK` may have to be tapped by position.
- The companion isn’t drawn while another tab or a page is open. A still picture there is correct.
