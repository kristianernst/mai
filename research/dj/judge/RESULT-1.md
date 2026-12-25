# Juju candidate 1 · Does it play what you asked for?

**Yes, more often.** All four listeners asking for hard rock got “Welcome to the Jungle”, including the blues fan. Across 640 sets I could confirm 223 first songs fit, up from 96. Clear failures fell from 69 to 28. Most openers still lack enough evidence to judge. Juju repeats far fewer songs and its slowest starts improved. But 68 sets ran out early, the choice of artists narrowed and I found more vocal leaks in the first eight songs when people asked for none.

## What happened to the [ten original failures](BASELINE.md)?

| Request | What changed for the four listeners |
| --- | --- |
| 1 · O022 · Lo-fi without singing | **Still leaks.** Kupla’s “Afloat” opens. “Luv(sic) Part 3” and “Reunion” are gone. Repeats fell from 52 to zero. Voice flags fell from 38 to 19 of 120, with 48 unresolved. Everyone got [J Dilla with Common and D’Angelo](https://music.apple.com/us/song/1444685446) at five or eight. |
| 2 · O064 · Jazz without vocals | **Opener fixed.** “So What” replaced “Well Organised”. All four got [“The Doo-Bop Song” with Easy Mo Bee](https://www.youtube.com/watch?v=HT2TTFv0-4U) at 18. Leaks fell from 21 to four of 120. |
| 3 · O001 · Hard rock | **Fixed on current evidence.** “I Wanna Be Yours” and “Dreams” disappeared. Right / wrong / undecided went from 20 / 35 / 65 to 88 / 0 / 32. Of 88 supported slots, 79 rely entirely on the two blind passes. |
| 4 · O063 · Lo-fi without rap | **Still fails.** “All Caps” and “Sparring Partner” disappeared. J Dilla’s “So Far to Go” arrived at ten or 16. Both blind passes marked rap. It recurs in ordinary lo-fi and study beats. |
| 5 · O075 · More like the first soul song | **Restart fixed.** All four previously restarted song one. None did this time. The two Otis Redding selections met the similarity rule. The two Marvin Gaye selections remain undecided. |
| 6 · O045 · 90s boom bap | **Opener fixed, set stalls.** [KRS-One’s “Sound of da Police” from 1993](https://www.youtube.com/watch?v=sM1nrFkLgsE) replaced a 2023 beat. Nas and A Tribe Called Quest alternated for the next nine songs in the same order for everyone. Then it stopped. |
| 7 · O046 · 1970s rock | **Decade still slips.** Kiss replaced 1987 Fleetwood Mac. Song four was either [“Every Breath You Take” from 1983](https://sting.com/pages/biography) or [“Whole Lotta Love” from 1969](https://discography.ledzeppelin.com/lz2). Wrong decade fell from 40 to 24 of 120. |
| 8 · O060 · Pop sung in Swedish | **Still fails.** Danish Laban is gone. I could not verify Fredrik Camp’s “Priset för att passa in”. Everyone got Zara Larsson’s [English-language “Blue Moon”](https://www.youtube.com/watch?v=LB72Mbd88mU) fourth. The set ends after eight. |
| 9 · O065 · No live rock recordings | **Both concert tracks gone.** “Sweet Child O’ Mine” and “Thunderstruck” open. I could verify 19 of 120 positions. No contrary evidence on the other 101. |
| 10 · O003 · Bebop | **Opener fixed.** Charlie Parker’s “Ornithology” replaced The Puppini Sisters. All four got the same first eight. Of 120 positions, 28 fit, none failed and 92 remain undecided. |

## Results on the same evidence

160 requests × four synthetic listeners. **Right** requires support for every condition. **Wrong** requires a contradiction. **Undecided** lacks evidence. A **gap** is unfilled. All 160 asked for music, so words alone would fail. Both versions started all 640 sets and completed all 80 follow-up setups offline. Questions and settings changes were outside the panel. Song one is included in 1–8.

| Window | 0.6.0 right | Wrong | Undecided | Gaps | Candidate right | Wrong | Undecided | Gaps |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| First | 96 | 69 | 475 | 0 | 223 | 28 | 389 | 0 |
| 1–8 | 652 | 433 | 4,035 | 0 | 1,336 | 248 | 3,516 | 20 |
| 9–30 | 412 | 993 | 12,675 | 0 | 1,372 | 379 | 11,317 | 1,012 |
| 1–30 | 1,064 | 1,426 | 16,710 | 0 | 2,708 | 627 | 14,833 | 1,032 |

**Direct reversals at the same request, listener and position** favored the candidate. At song one, 34 wrong became right and zero right became wrong. Another 19 previously undecided became wrong and 38 supported became undecided. At 1–8 there were 145 fixes and 16 reversals. At 9–30 there were 116 and 15. Gaps displaced 60 old hits, 78 misses and 894 unknowns. Only eight sets per build had support for all eight opening songs.

**Hidden requests improved too.** Among 320 starts, right / wrong / undecided went from 29 / 21 / 270 to 72 / 12 / 236. Errors fell from 175 to 163 at 1–8 and 495 to 281 later. Twelve sets ran short. The [public half](result-1-open.tsv) showed a larger gain. The listeners share requests, so the 640 trials are correlated.

## No vocals

| Window | 0.6.0 leaks / played | Voice unknown | Candidate leaks / played | Voice unknown |
| --- | ---: | ---: | ---: | ---: |
| First | 10 / 76 | 46 | 12 / 76 | 23 |
| 1–8 | 106 / 608 | 349 | 112 / 608 | 261 |
| 9–30 | 373 / 1,672 | 943 | 179 / 1,588 | 877 |
| 1–30 | 479 / 2,280 | 1,292 | 291 / 2,196 | 1,138 |

**Observed leakage fell from 21.0% to 13.3%.** On the same 2,196 filled positions, flags fell from 451 to 291. The 84 gaps account for 28 fewer flags. All the gain came after song eight. In the first eight, 44 of 76 sets on each build had a leak. The public count of affected positions improved from 58 to 40 while the hidden count worsened from 48 to 72. Over all 30, sets with any detected leak fell from 72 to 60 of 76.

**Does this prove the openings got worse?** Voice coverage changed. At the 168 opening positions with a known status on both sides, 30 leaks became instrumental and 21 went the other way. Another 43 previously unknown positions became leaks and 28 leaks became unknown. Across the 497 comparable positions in whole sets, 97 improved and 67 worsened. The evidence supports a real risk in the opening, with uncertainty about its size.

## What got worse

- **Exclusions up front.** Wrong openers rose from 10 to 16 of 80 exclusion trials. O068 excludes pop punk. Everyone now gets Paramore’s [“Misery Business”](https://en.wikipedia.org/wiki/Misery_Business) first. The old opener was undecided. O070 excludes voices. The [spoken sample on Boards of Canada’s “In a Beautiful Place out in the Country”](https://thenewperfectcollection.com/2015/03/27/boards-of-canada-in-a-beautiful-place-out-in-the-country-ep-2000/) went from one opening to all four. After O072’s correction to drop vocals, song four went from supported instrumental jazz to “The Doo-Bop Song” for everyone.
- **Short sets.** 0.6.0 filled all 640. The candidate reached eight songs in 636 and 30 in 572. All 68 short sets ended with two empty refills. Four stopped at three songs. Only 36 of 64 language requests reached 30. A short set can be preferable to breaking the request. The test stops at queue exhaustion. Waiting longer might help.
- **Predictability.** Eight sets newly alternated the same two artists for at least six songs. O032 alternates two ensembles, splitting up Mozart’s first quartet in movement order 2, 1, 3, 4 and Beethoven’s Op. 18 No. 1 in order 1, 3, 2, 4. It starts another quartet and stops after song nine.
- **Artist concentration.** In the 572 sets that reached 30 on both builds, the median number of lead artists fell from 21 to 15. Sets giving one artist at least eight songs jumped from 33 to 146. Counting five in any eight misses this pattern.

| Other measures across all sets | 0.6.0 | Candidate |
| --- | ---: | ---: |
| Repeated recordings or title-and-artist pairs | 366 in 56 sets | 9 in 3 sets |
| Sets with five by one lead artist in eight | 9 | 0 |
| Same lead artist back to back | 497 / 18,560 | 170 / 17,528 |
| Unrelated styles among classifiable transitions | 64 / 2,003 | 25 / 2,929 |
| Empty refills | 0 / 2,081 | 152 / 1,991 |
| Sets with conspicuous mismatches | 339 | 208, including 28 newly affected |

## Does taste still show?

**Yes, unevenly.** Each listener has six favorite artists. In the 18,168 positions both filled, own favorites occupied 191 slots against 158 for the average other listener’s list on the same songs. Candidate 1 had 457 against 364.7. Within supported matches the margin stays small, 34 versus 31.3 before and 185 versus 176.3 now. Rock favorites are common for everyone. Most of the new advantage comes from the beats listener.

| Whose six favorites | 0.6.0 own / average heard by others | Candidate own / average heard by others |
| --- | ---: | ---: |
| Blues | 7 / 1.3 | 8 / 5.3 |
| Rock | 64 / 45 | 278 / 257.3 |
| Pop | 28 / 19.7 | 17 / 8.3 |
| Beats | 92 / 92 | 154 / 93.7 |

**More listeners got the same songs.** Openers differed by profile on 29/160 requests before and 22 now. Among requests both versions filled for everyone, the actual selection differed on 89/159 versus 71/159 at eight, and 115/143 versus 106/143 at 30. Counting order changes too gives 110 versus 92 at eight. Listener preference remains unmeasured.

## Time until the player gets the first song

Same 24 open requests and listeners, serial, normal routing on each version’s live guest bridge. Both started 24/24. Apple’s model was available. No agent errors. The 0.6.0 timing is the clean confirmation.

| Version | Median | 90th percentile | Apple agent calls | Right / wrong / undecided |
| --- | ---: | ---: | ---: | ---: |
| 0.6.0 | 1.470 s | 3.599 s | 10 | 6 / 3 / 15 |
| Candidate 1 | 1.423 s | 2.289 s | 0 | 14 / 0 / 10 |

The candidate met both targets. All ten requests previously using the Apple agent got faster (median 3.405 → 1.421 s). **Twelve of the other 14 got slower** (median 0.437 → 1.428 s). Timing runs from submit to a silent player, with no lab cache. The bridge could be warm. Health check, playback network, decoding, speech and phone planning cost remain unmeasured.

**Late results matter.** In the separate four-worker capture, O032 and O060 played nothing for all listeners. Both shared playlist searches returned 15 songs after 2.051 s, past the 1.950 s first deadline. Both started on replay. Two slow shared lookups cannot estimate the user failure rate. Capture and replay agreed on 517/640 openers and 455/640 complete sequences, down from 624 and 620. Offline results measure selection with answers ready.

## Three changes I would make next

1. **Enforce exclusions on the recording.** Check guest credits and sampled voices before choosing the opener. Recheck exclusions, original release date and sung language at every refill.
2. **Have a second source ready before the first deadline.** Retain late results. Search for more eligible artists during playback. Warn when only a short set is available.
3. **Plan across the whole set.** Limit artist share and alternating pairs across refills. Keep movements in order. Among equally suitable recordings, give each listener more influence over the opening choices.

## What the judge could see

The [rules](RULES.md), prompts, seeds and profiles stayed frozen. Regrading both queues with [expanded evidence](references.tsv) and blind annotations changed 0.6.0’s opener counts from 88 / 61 / 491 to 96 / 69 / 475. The old evidence reproduced the published numbers.

Only **2,490 of 19,200** positions before and **3,335 of 18,168** now were decidable. Two blind passes by one judge supplied the only evidence for 891 and 2,156 decisions respectively. They hid request, build, listener and position. Recognition favors familiar songs. Public cases received extra checks. Nobody listened to audio.

**The decline in clear errors has stronger support than the size of the gain in correct songs.** Removing subjective labels leaves 27 versus 12 supported openers and 43 versus 24 wrong. Across whole sets, contradictions still fall from 671 to 349 and vocal flags from 475 to 283.

All 503 and 381 distinct no-voice titles were queried for lyric metadata. A synchronized lyric flag can be wrong. Plain text alone left 51 and 58 voice positions unresolved. Full-panel Apple and cloud choices, single-answer requests and enjoyment remain untested.

## Reproduction and safeguards

- I left `forceAgentOverride` nil and made Apple’s model unavailable outside live timing in the lab. Both model engines were guarded. Neither was called. The candidate’s `steer` sends named styles to the DJ. `continuationPlan` bypasses related-song radio for named styles or active limits. `curatePlan` gives the DJ the last queued song on refills. Rebuilding 0.6.0 this way reproduced every recording, lookup count and grade in all 640 sets.
- I discarded the interrupted capture. The new, empty guest cache on port 18766 recorded responses from 10:08:38 through 10:25:10 CET on December 23, after service returned at 10:08:10. The lead reported the running bridge differed only in health handling. Of 236 shared keys, 222 produced different ordered IDs. Each build used its own bridge at a different time.
- Candidate 1 recorded 1,264 keys and 9,226 distinct IDs. Replay used 1,234 keys. The old replay used all 1,648 original keys. Every selection came from a response seen by that trial. Each trial had a fresh catalogue and received the exact playlist votes. Replays with missing searches were excluded.
- One related-song lookup failed at 10:19:16. I retained it. A successful retry in a copy kept the three affected openings intact, changed 18 later positions and removed all nine repeats. Grades, voice counts and fill stayed unchanged.
- A second full candidate replay reproduced all 640 sequences and grades. It needed two more backup artist searches in a separate copy of the cache. I rejected the incomplete attempts. Search keys varied in 91 trials as the order of arriving responses changed. The clean repeat took 206 seconds in XCTest.
- [Run the benchmark](README.md). App hashes cover the app folder and project specification before instrumentation. Response hashes cover the manifests of keys used. Holdout details remain outside the project.

| SHA-256 | 0.6.0 | Candidate 1 |
| --- | --- | --- |
| App | `ca1a6fca8998a47673c5405e526cd97524445484e98aef6f71b8136c0d29dee8` | `53255c430a7f021b10f5c4d4212b1509ce6d3f9842ff8d9dd7bfff29b72f0fe2` |
| Responses | `81c4af1a3d9481d2690ba0251b725984b4fcf4fc2489eea170c3a4957c601f61` | `0bb9adf4950a8ebfe9f5d16d8f0bcaf88b464b4aee9765e9965273e1980a99be` |

Shared evidence SHA-256 `69537982b66535992110f58aac600c255c3cfa36e6def7eae25fa696cf870db6`.
