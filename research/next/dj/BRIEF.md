# A DJ that plays what you asked for

Read this first, then your own page: [judge.md](judge.md), [ear.md](ear.md) or [mind.md](mind.md). The rules for working side by side are in [../SHARED.md](../SHARED.md). The app is called Juju since today, the code still says Mai.

## What the owner said, 23 December 2026

> another quest for astra is to make the dj more intelligent and more accurate. i feel like when i ask for hard rock fx i get blues right now. when i ask for lofi i get vocals and calm... so i feel its not good at selecting from the hit results and curating the queue right now.. want to have a better design for this than what we currently do

They want a better **design**, not a longer list of special cases.

## What I found in the code

Version 0.5.2 is what they were using. 0.6.0 is being released as I write and fixes a little of this.

1. **The words get lost.** “Hard rock” becomes `rock` plus `lively`. The artists that follow are Jimi Hendrix, Alabama Shakes, The White Stripes and Bruce Springsteen. That is the blues they heard. “Bebop”, “drill”, “thrash metal”, “yacht rock”, “southern rock”, “boom bap”, “chillhop”, “melodic techno” and “lofi beats to study to” aren't understood at all. Juju knows about 55 styles.
2. **What was asked for counts least.** In `DJCandidateRanker.scoreCandidate`, matching the style adds at most 0.22 (`DirectionFit.bonus`). An artist they love adds up to 0.68, a release from this year 0.52, an unheard artist about 0.4. A song that has nothing to do with the request can win.
3. **Nothing is ever turned down.** Missing facts weigh nothing, so a song nobody knows anything about passes as easily as a perfect match. `DirectionFit` says so in its first line: “a preference among eligible recordings”.
4. **What defines a style isn't written anywhere.** Lo-fi is mostly instrumental. Nothing knows that. In a live run with 0.6.0, “play lofi” opened with a Nujabes song that has a rapper on it.
5. **Most hits are strangers.** The table in the app knows 29,057 songs, 12,625 of them with pace, energy and feel. Many search results aren't in it, and its genres are coarse.
6. **The evidence exists.** The playlist search for “hard rock classics” brings AC/DC, Bon Jovi, Guns N' Roses, Led Zeppelin and Pearl Jam. A plain song search for “hard rock” brings an artist called Hardrock and cover versions. The playlist search for “lofi beats” brought nothing, because every hit was filtered out. Nobody has looked into why.
7. **I haven't measured what comes after the first eight songs.** Refills go through `MaiOrchestrator.continuationPlan`, which follows the song that's playing or the coarse direction. A queue that starts as hard rock may well end as something else.

These are my readings of the code and a handful of live runs. Check them, and tell me where I'm wrong.

## A direction, not an order

I think a request is a **specification** and not a mood: some things must be true, some must not, the rest is taste. Then the steps are to understand it in the listener's own words, collect candidates, collect evidence about each one, turn down what doesn't fit, and only then let taste and sequence decide. A song without evidence would have to earn its place. The queue would be built as a whole and keep its promise through every refill. And “that's not hard rock” would be the best evidence there is.

If you know a better design, make the case for it and build that.

## Who does what

| Agent | Owns | Delivers |
| --- | --- | --- |
| **The judge** | `research/dj/judge/**`, nothing in the app | Frozen requests, a way to score that doesn't depend on the builders, the baseline of 0.6.0, later the blind comparison |
| **The ear** | `Mai/Core/Songs/**`, the song table, `research/dj/ear/**`, their tests | What a song is: fine styles, sung or not, how sure we are, and a quick look-up for strangers |
| **The mind** | `Mai/Core/Ranking/**`, `Mai/Services/Agent/{Crate,Direction,MoodShelf,Understanding,OnDeviceFoundationAgent}.swift`, `research/dj/mind/**`, their tests | From the request to the queue, and through every refill |

`MaiOrchestrator.swift`, `bridge/**`, `Mai/Services/Music/**` and everything on screen are the lead's. Describe changes there as exact patches. `CloudAPIAgent.swift` belongs to the ChatGPT agent this morning.

The ear and the mind meet in [CONTRACT.swift](../../dj/CONTRACT.swift). Both start from it at once and don't wait for each other. If you have to change it, change the file, write one dated line on top, and check it for the other's changes before you finish.

## What has to stay true

- **Fast.** The first song within 1.5 s (median) and 2.5 s (90%) over the live bridge. What takes longer can be settled while the first song plays. Planning may get at most 5% slower on the phone.
- **Private.** Everything about the listener stays on the phone. A request to the outside may contain what was asked for, never the profile behind it.
- **Lawful data only.** CC0 or equally free sources in the app, with a note where each came from. Metadata only, no audio from streams. Read a source's terms before you use it. Never put personal details, a name or an email in a request.
- **Spotify** content must not feed any model or table. With Spotify as the source, Juju may use its own knowledge of names, nothing more.
- **Titles, artists, albums, lyrics, “play Fast Car”** and everything else with one right answer keep working. The tests say what that means.
- **No picking by hand for the test.** Whoever builds doesn't see the held-out half.
- **Honest.** When there are only five good songs, five are better than eight. Say what you couldn't measure.

## Practical

- Take your lab copy from the project now. The frozen 0.6.0 is in `/tmp/juju-base-0.6.0`. Read it, never change it.
- Guest bridge for live searches: `http://127.0.0.1:18766`, no token, newest code, `mai:playlist:` search included. Go easy on it: at most four requests at a time and a cache on your side. Never touch port 8765 or cloudflared.
- `benchmarks/usecases/UseCaseProbe.swift` runs requests through the whole app in the simulator without sound. Create your own simulator, named `Juju Lab <your part>`, and delete it when you're done.
- The Mac is shared: `taskpolicy -b nice -n 20 xcodebuild -jobs 4`, one build at a time. Pure Swift files compile on the Mac in seconds, so test there first.
- Finish with a short report: what you built, what you measured, what you're unsure about, and the exact patches for me.
