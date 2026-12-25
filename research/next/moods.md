# Music for the moment

Read `/Users/kristianernst/.t3/projects/mai/research/next/SHARED.md` first for the ground rules. You are the **Moods** agent. Your lab is `/tmp/mai-lab-moods`.

## The problem, measured
93 things people say were run through the real app with live search results on 23 December 2026: `benchmarks/usecases/baseline-0.5.0.json`, readable with `python3 benchmarks/usecases/show.py M benchmarks/usecases/baseline-0.5.0.json`. Requests that match one of Mai's own shelves (`Mai/Services/Agent/Crate.swift`) go well. The rest go badly:

| Request | What Mai played |
| --- | --- |
| something fun for cooking | A Day In The Life, My Sweet Lord, Let It Be |
| kinda soul, kinda pop | lovely (Billie Eilish), Secret (Madonna) |
| songs with whistling | Michael Bublé and Christmas songs |
| hidden gems, something nobody knows | Zombie, 1979, Smells Like Teen Spirit |
| glade danske sange (happy Danish songs) | Flying Away With You (andhim Remix), electronic club tracks |
| aggressive gym music | I'm the One (DJ Khaled), Favorite Song |
| latin music for dancing | Bailando, then Give Me Everything, Right Here Waiting, Westlife |
| same vibe but in danish (during Nightcall) | C.V. Jørgensen, then Creedence and Bob Dylan |
| more like this but faster (during Nightcall) | Titanium and other festival EDM |

The cause: when no shelf fits, Apple's small on-device model names four artists and Mai searches for those (`Understanding.swift`, `Direction.swift`, `OnDeviceFoundationAgent.swift`). The candidates are wrong before any ranking starts.

## Goal
A request by feeling, activity, sound, era or language brings songs that a person with good taste would nod at, in English and Danish, within the time it takes today, and still leaning towards what this listener likes.

## Ideas, not orders
- People have already made playlists for almost every moment. The bridge uses `ytmusicapi`, which can search playlists, list mood categories and read a playlist. Songs that turn up in several well-matching playlists are strong candidates. Work out how to read the request into good playlist searches, how to throw out spam, hour-long mixes, covers and wrong languages, and how to merge several lists.
- Rank what comes back with what Mai knows: song facts (`Mai/Core/Songs`, another agent is adding pace, energy and mood labels right now, so read them through the existing API), the listener's taste (`LocalTasteModel`), the current song, variety, and the flow from one song to the next.
- "Hidden gems" needs a sense of how well known a song is. "More like this but faster" needs the current song's neighbourhood first and the change second.
- Everything has to degrade well: slow network, no playlist found, a request in mixed languages, a blocked artist, and a provider without playlists such as Spotify.

## Prove it
- Freeze at least 80 requests before building: moods, activities, sounds, eras, languages, blends, "like X but Y", half of them Danish or mixed, split into a development and a held-out half. Record the live candidates once as metadata fixtures (at most 1,500 requests in total to the bridge, 4 at a time) so everything replays offline.
- Judge the first eight songs of each answer song by song, blind to which version made them and in random order, with a fixed rubric: fits the request, plausible for this listener, no duplicates, covers or spam, flows. Judge twice and report how often the two passes agree. Compare Mai today, the service's plain song search, and your version. Report wins, ties and losses with intervals, by category and language. Say clearly that a language model's judgement isn't a listener's.
- Time to the first song and number of network calls, before and after. Budget: no slower than today for requests that already work, and at most one extra second for the hard ones.

## Files
- Yours: `Mai/Core/Ranking/**`, `MaiTests/{DJCandidateRankerTests, LocalTasteModelTests}.swift`, new `Mai/Services/Agent/MoodShelf.swift` and `MaiTests/MoodShelfTests.swift`, `research/moods/**`.
- As exact patches for the lead, tested in your lab: `bridge/server.py` with tests (a small new endpoint is fine), `Crate.swift`, `Direction.swift`, `Understanding.swift`, `OnDeviceFoundationAgent.swift`. The lead is working in `MaiOrchestrator.swift`, `SongRequest.swift` and `FollowUp.swift` tonight.
- Run your own copy of the bridge from your lab on port 18777, without `.env` and without an account. The shared guest bridge on 18765 is for reading only. Never touch 8765.
- `PlanningBenchmarks` has to stay within 5% of its current numbers.

## Rules
Metadata only: no audio, no lyrics stored, no scraping outside `ytmusicapi`. Nothing about the owner or any real listener in requests or files. Spotify songs must never feed learning. Edit nothing else, no XcodeGen or builds in the project root, no phone.

## Deliver
Your files in place once they compile with the rest, the patches, `research/moods/HANDOVER.md` with tables and how to repeat them, and a final message in plain language: what got better in numbers, five examples before and after, what is still weak, and what the lead has to wire.
