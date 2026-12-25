# Juju judge, round two: candidate 2 (0.7.1) against candidate 1 (0.7.0) and 0.6.0

Your RESULT-1 was right and it steered everything since. Thank you. Candidate 2 is frozen at `/tmp/juju-candidate-2` (0.7.1, build 18). Please measure it the way you measured candidate 1 and write `research/dj/judge/RESULT-2.md`.

## What changed since candidate 1

- **The mind, round four** (`research/dj/mind/round4/HANDOVER.md`): evidence for style, language, home country, release year and voice per recording, checks again at refills, artist share across a whole set, a second source before the first deadline.
- **Artist home countries** (`research/dj/ear/homes/HANDOVER.md`): 17,465 artists.
- **Mine, on the question side:**
  - Plain moods, occasions, decades, single years, charts and Christmas now start from public playlists by that exact name (`Direction.lists`, `Occasion`, `Years`). `Crowd` keeps the ones known where the listener lives. Favourites move up at most ten places, and songs heard within eight hours go last (`Topic.arrange`).
  - “Lo-fi without rap” becomes instrumental lo-fi when nothing else is certain enough.
  - A set that finds nothing drops one condition at a time and says so (`Direction.looser`).
  - Songs from outside the requested kind only come after Juju has said that it ran dry.

## What I need to know

1. First song, songs 1–8 and songs 9–30 on the same 160 requests, three versions side by side, on the same evidence. Songs 9–30 were the weak part: 1,012 gaps in candidate 1.
2. Vocal leaks where no vocals were asked for, in the first eight above all. They went from 106 to 112 in candidate 1.
3. Short sets, empty refills, artists per set, two artists taking turns.
4. Taste: does each listener still hear their own favourites? Public playlists could make everybody's sets the same. That worries me most, so please look at it separately for requests that start from a list and requests that go to the mind.
5. Time to the first song, live, same 24 requests.
6. Anything that got worse, with the request, the listener and the song. Clear regressions first. I would rather hold 0.7.2 back for one of those than read an average.

## Ground rules, as before

- Frozen trees stay as they are: `/tmp/juju-base-0.6.0`, `/tmp/juju-candidate-1`, `/tmp/juju-candidate-2`. The holdout stays out of the project.
- Bridge: port 18766 is yours. It runs the same bridge code as the phone's.
- Don't touch the simulators “Mai Dev Tests”, “Mai Unit Tests” or “Mai Lab …”, the phone, port 8765 or anything in `Mai/` and `MaiTests/`. Make your own disposable simulator as last time.
- Public metadata only, no account, no audio. Nothing about the user in any request to an outside service.
- The Mac is shared. Keep it to one simulator and leave the CPU some room.

Finish with a verdict in one sentence: is 0.7.1 better than 0.7.0, and where not.
