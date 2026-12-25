# Juju 0.7.1 · The sets last longer, but some lose the request

## Regressions to fix first

1. **Lo-fi drifted into folk without a warning.** On “play lofi” (O021), all four listeners got [The Crane Wives’ “Take Me to War”](https://thecranewives.bandcamp.com/track/take-me-to-war) at 26. The blues listener previously got Tomppabeats’ “Fade Into Sleep” there. The new song came from the related-song fallback. No run-dry warning was queued. The old set also had a miss elsewhere.
2. **A correction to Danish lasted eight songs.** On “spil noget pop” followed by “på dansk i stedet” (O076), blues and beats went from Medina’s “Kun For Mig” to Michael Jackson’s “Billie Jean” at nine. ABBA replaced Rasmus Seebach at ten. All four hit a warning transition at nine. The older build played 20 songs each with no verified language error. This one played 30 each with **25** verified errors.
3. **A tail miss became the opener.** For “quiet ambient for sleep” (O043), blues, rock and pop lost Brian Eno’s “An Ending (Ascent)” to Sigur Rós’ [“Svefn-g-englar”](https://pitchfork.com/reviews/albums/7147-svefn-g-englar-ep/), previously at 11. All three got another Sigur Rós song at six. The frozen evidence puts both in rock. The boundary with ambient is a judgment call.
4. **A vocal flag displaced a verified instrumental.** For the beats listener, Idealism’s “sweven” replaced Jinsang’s “herewego” at six on “noget lofi uden sang” (O022) and four on “instrumental hip hop please” (O025). The flag comes from synchronized lyric metadata. Across all four listeners the two requests together improved from 20 opening flags to eight.
5. **All 16 short sets are new.** On “no vocals, just techno” (O067), the pop listener stopped after Briello’s “Future - Trapped In The Sun (Instrumental)” at 22. On O022, “lo-fi beats, no rapping” (O063) and “no, no vocals at all” after lo-fi (O077), the blues listener stopped after noda yuki’s “虹 - rainbow” at 23. All 16 used to reach 30.
6. **A burst of one artist got through.** On “lofi med lidt mere gang i” (O024) every listener got Saib in six of positions 9–16, including “Summer in Rio”, “in your arms” and “Mojito”. The previous maximum was three in any eight. The display credits alternate between “saib.” and “Saib”. The judge normalizes both.
7. **Bebop lost its specificity at five.** Every listener asking for “some bebop” (O003) went from Charlie Parker’s “Parker’s Mood” to Miles Davis’ [modal “So What”](https://www.allmusic.com/song/so-what-mt0015548706). It fits instrumental jazz. The narrower request fails the two blind judgments.
8. **A warning still costs the requested decade.** On “give me 2000s pop punk” (O049), all four reached a warning and [Green Day’s 1994 “Basket Case”](https://music.apple.com/us/song/1160082180) at 22, then The Offspring’s “The Kids Aren’t Alright” at 30. Errors rose from zero to eight. On “rock fra halvfjerdserne” (O046), blues, pop and beats traded Queen’s “Somebody to Love” for Coldplay’s “Viva La Vida” at 29. That set improved overall, from 24 errors to eight.

**Two fixes I would prioritize.** Keep explicit language and voice rules through refills unless the listener releases them. Apply the same recording checks to related songs and trigger the warning before changing musical direction. A warning can explain a change without making the new recording match the original request.

## Same 160 requests, four listeners, three releases

Every cell reads **right / wrong / undecided / gaps**. Right requires evidence for every condition. Wrong requires a contradiction. An unfilled slot counts only as a gap. Song one is part of 1–8. All 640 sets started on each build. All 80 two-turn setups completed. These are repeated measurements of 160 requests.

| Window | 0.6.0 | 0.7.0 | 0.7.1 build 18 |
| --- | ---: | ---: | ---: |
| First | 96 / 69 / 475 / 0 | 223 / 28 / 389 / 0 | 219 / 38 / 383 / 0 |
| 1–8 | 652 / 433 / 4,035 / 0 | 1,336 / 248 / 3,516 / 20 | 1,167 / 118 / 3,835 / 0 |
| 9–30 | 412 / 993 / 12,675 / 0 | 1,372 / 379 / 11,317 / 1,012 | 708 / 182 / 13,075 / 115 |
| 1–30 | 1,064 / 1,426 / 16,710 / 0 | 2,708 / 627 / 14,833 / 1,032 | 1,875 / 300 / 16,910 / 115 |

**The opener got riskier.** At the same request, listener and position, six right openers became wrong and no wrong opener became right. Another 12 undecided became wrong and eight wrong became undecided. English requests went from eight to 22 wrong starts. Danish requests improved from 20 to 16. One set had evidence for all eight opening songs, down from eight.

**The tail almost always fills.** All 1,012 former gaps at 9–30 filled. Of those, 35 were right, 24 wrong and 953 undecided. The 115 new gaps displaced two right, seven wrong and 106 undecided. All 68 previously short sets reached 30. This includes all 64 language trials, up from 36.

**The evidence cannot show an equally large improvement in fit.** At 1–8, 28 wrong became right and 26 right became wrong. At 9–30 that balance reversed to 13 fixes against **29 regressions**. Of the 379 former tail errors, 352 became undecided. Of the 1,372 former tail hits, 1,155 became undecided. Only 235 tail positions had a definite verdict on both builds. Among 9,006 tail positions whose title and artist were absent from both earlier builds, 8,998 were undecided.

**Warnings and related songs.** The app reached the scheduled change of direction in 53 sets. Of 681 songs from those transitions onward at 9–30, three fit, 79 failed and 599 were undecided. Twenty of the 24 misses filling old gaps followed a transition. A separate path in `songsNearTheLast()` returns up to five related songs without setting `drySpell`. Its selections reached playback in 48 sets. I counted **28 contradictions in 28 sets** on related selections without an earlier run-dry transition. The lab records warning scheduling and the native transition callback. It cannot verify audible speech.

**Holdout.** In 320 hidden starts, right / wrong / undecided went from 72 / 12 / 236 to 105 / 19 / 196. Wrong counts at 1–8 and 9–30 fell from 163 and 281 to 66 and 104. All 320 reached 30, up from 308. On the [public half](result-2-open.tsv), supported openers fell from 151 to 114 and errors rose from 16 to 19. Only public examples appear here.

## No vocals

Each cell gives **flagged / played / voice unknown**. The first eight cover 76 sets on each build.

| Window | 0.6.0 | 0.7.0 | 0.7.1 |
| --- | ---: | ---: | ---: |
| First | 10 / 76 / 46 | 12 / 76 / 23 | 8 / 76 / 29 |
| 1–8 | 106 / 608 / 349 | 112 / 608 / 261 | 41 / 608 / 391 |
| 9–30 | 373 / 1,672 / 943 | 179 / 1,588 / 877 | 49 / 1,584 / 1,379 |
| 1–30 | 479 / 2,280 / 1,292 | 291 / 2,196 / 1,138 | 90 / 2,192 / 1,770 |

- **Opening flags fell from 18.4% to 6.7%.** Sets with an opening flag fell from 44 to 29. The public count fell from 40 to 17 and the hidden count from 72 to 24. Across the 121 positions with known status on both releases, 17 leaks became instrumental and eight went the other way. Another 85 leaks became unknown. On O070, “rolig elektronisk musik uden sang”, all four still open with a voice flag, now [sampled dialogue on “Julie and Candy”](https://bocpages.org/w/index.php?title=Julie_And_Candy).
- **Tail evidence is much weaker.** Of 91 positions with known status on both sides, five leaks became instrumental and 12 went the other way. Seven former flags disappeared into gaps and 163 into unknowns. Across the full sets, 33 of 76 had a flag, down from 60.
- **Separate coverage check.** I copied the evidence and added title-only [LRCLIB metadata](https://lrclib.net/docs) for the 231 previously unqueried titles in the new no-voice queues. On the same expanded cache across all three versions, the two older counts stayed unchanged. 0.7.1 rose to **53 / 608** opening flags in 37 sets, with 326 unknown. The tail rose to 93 / 1,584 with 1,055 unknown. That gives 146 / 2,192 overall. This check changes none of the frozen scores.

## Length, repetition and artist range

| Measure | 0.6.0 | 0.7.0 | 0.7.1 |
| --- | ---: | ---: | ---: |
| Reached eight | 640 | 636 | 640 |
| Reached 30 | 640 | 572 | 624 |
| Short sets | 0 | 68 | 16 |
| Empty refills / attempts | 0 / 2,081 | 152 / 1,991 | 32 / 2,186 |
| Median lead artists in the 556 sets full on all builds | 21 | 15 | 22 |
| One lead with at least eight songs in those sets | 29 | 139 | 0 |
| Sets with at least five leads in the opening eight | 624 | 615 | 632 |
| Two leads alternating for six songs or more | 0 | 8 | 0 |
| One lead at least five times in any eight | 9 | 0 | 4 |
| Repeated recordings or normalized title and artist pairs | 366 | 9 | 0 |
| Consecutive same lead / transitions | 497 / 18,560 | 170 / 17,528 | 154 / 18,445 |
| Unrelated styles / classifiable transitions | 64 / 2,003 | 25 / 2,929 | 18 / 1,251 |
| Sets with conspicuous mismatches | 339 | 208 | 140 |

Of the 16 short sets, four stopped at 22, eleven at 23 and one at 24. Each saw two empty refill attempts. Unrelated transitions rose from 0.85% to 1.44% of those I could classify, with less than half the previous coverage.

## Whose taste comes through?

The 0.7.1 opening plan put 137 requests through the mind, one through a direct public list and 22 through other paths. Those 22 stay separate. A DJ using a playlist as evidence still counts as a DJ start. Each request took the same path for all four listeners. I compared the same requests on every build, truncating each to the shortest window all four listeners filled on all three builds.

**Mind.** Entries count songs by a listener’s six favourite lead artists in their own set versus the average for those favourites in the other three sets. Changes in membership count different songs, ignoring order.

| Mind starts | 0.6.0 | 0.7.0 | 0.7.1 |
| --- | ---: | ---: | ---: |
| Own / peers at one, 548 slots | 17 / 7 | 26 / 15 | 43 / 22 |
| Own / peers through eight, 4,364 slots | 64 / 46.7 | 125 / 98.7 | 196 / 153.3 |
| Own / peers through 30, 15,292 slots | 168 / 135.7 | 436 / 354.3 | 286 / 241 |
| Within supported hits through 30 | 28 / 28 | 181 / 175 | 127 / 113.7 |
| Different opener by listener | 29 / 137 | 21 / 137 | 51 / 137 |
| Different membership through eight | 78 / 136 | 60 / 136 | 88 / 136 |
| Different membership through 30 | 95 / 116 | 83 / 116 | 104 / 116 |

Taste shows earlier and the advantage fades later. Across the matched mind sets, the beats listener’s margin fell from 142 versus 86.3 to 104 versus 98.7. Rock went from 274 versus 255.3 to 149 versus 129.3. Pop improved from 12 versus 7.3 to 26 versus eight. Blues went from eight versus 5.3 to seven versus five. On O031, rock got Led Zeppelin’s “Black Dog”, blues got Stevie Ray Vaughan’s “Pride and Joy”, pop got Metallica’s “Enter Sandman” and beats got The White Stripes’ “Seven Nation Army”. These choices demonstrate different openings. They cannot establish enjoyment.

**Public playlists.** One request is too little for a general conclusion. I ran [20 separate public requests](list-probes.tsv) about moods, occasions, decades, years, charts and Christmas on 0.7.1 only. They were chosen before measurement and never entered the main scores. All 80 trials started directly from lists, reached 30 and reproduced their entire sequences on replay. Each group of four received the same source lists and the same pool of arranged songs.

| List controls | First | 1–8 | 1–30 |
| --- | ---: | ---: | ---: |
| Own / average peer favourites | 6 / 1 | 18 / 10 | 33 / 31 |
| Requests with a different sequence | 5 / 20 | 10 / 20 | 13 / 20 |
| Requests with different songs | 5 / 20 | 8 / 20 | 2 / 20 |

**Playlists mostly personalize the order.** On the road trip, Guns N’ Roses’ “Paradise City” moved from fifth to first for rock. When cooking, Etta James’ “A Sunday Kind of Love” moved from 12 to six for blues. For “spil noget stille og roligt”, Billie Eilish moved from 11 to six for pop. **None** of the source lists offered a favourite for beats. The opening eight gave blues 1 versus 0, rock 4 versus 1, pop 13 versus 9 and beats 0 versus 0. By song 30, 18 requests had identical membership across listeners.

Across **all** routes and 18,052 matched positions, the own / peer counts were 185 / 151, 445 / 357.3 and 310 / 260. Within supported matches those counts were 32 / 29.3, 183 / 176.3 and 132 / 117. The 22 other requests contributed 24 / 19 in 0.7.1.

## Time until the player gets music

Same 24 public prompts and listeners, serial, normal routing. The shared model answered the readiness probe in 0.9 seconds. All builds started 24/24 with no agent errors. The 0.6.0 figures use the clean confirmation.

| Version | Median | 90th percentile | Apple agent calls | Right / wrong / undecided |
| --- | ---: | ---: | ---: | ---: |
| 0.6.0 | 1.470 s | 3.599 s | 10 | 6 / 3 / 15 |
| 0.7.0 | 1.423 s | 2.289 s | 0 | 14 / 0 / 10 |
| 0.7.1 | 1.002 s | 3.553 s | 0 | 9 / 0 / 15 |

The median beat the 1.5 s target. The slow end missed 2.5 s. Nine of 24 got slower, including the beats listener’s “lofi beats to study to” (1.393 → 4.765 s), rock’s “noget lofi uden sang” (0.912 → 4.036 s) and blues’ “90s boom bap” (1.900 → 3.553 s). The provider logged 13 unsuccessful subrequests of 154, versus 12 of 132 previously. Cancellations and service errors share a flag. Each start measures submit to silent-player handoff. No lab cache was used. The bridge could be warm. The lab caps guest metadata work at four concurrent lookups.

## What the judge could see

- I used the [same rules](RULES.md), questions, profiles, seeds and evidence as [round one](RESULT-1.md). Each app ran against its own version’s guest metadata. The 0.7.1 copy used Denmark as the region. All graded trials used local planning without the Apple or cloud agents. Live timing allowed the Apple agent. No account, audio or private library entered the test.
- The frozen evidence decided 2,490, 3,335 and 2,175 positions respectively. The two blind passes by one judge provided the only evidence for 891, 2,156 and 1,426 decisions. Dropping those passes leaves both newer builds with 12 right and 24 wrong openers each. Synchronized lyrics can misidentify a version or miss samples. Nobody listened to audio. The accelerated queue cannot show retries over real playback time, spoken delivery, phone latency or whether a listener likes the set.
- **Bridge correction.** The assigned service on 18766 returned HTTP 404 for `/topic` and its API description lacked that route. I set aside the entire first capture and its references. The accepted run used an isolated, credential-free copy of the exact 0.7.1 bridge on a private loopback port, a fresh response cache and a separate list cache. The release bridge returned 40 tracks for a public mood check. I left the shared service running. Bridge `server.py` SHA-256 is `fb7e4889a1a990fd8e957f1bdc95b1c8cd30760a4cf71c07a8a2f58b60216962`.
- **Reproduction.** The corrected capture and its supplemental lookups recorded 1,954 keys and 15,507 IDs. Of 247 keys shared with 0.7.0, 214 changed ordered IDs. Search results can change over time. One playlist request for O035 timed out. A successful retry in a copy kept all four openings, fill and grade totals intact while 69 tail positions changed. The main result retains the timeout.
- **Strict offline replay.** Ten attempts requested additional keys and were discarded. The accepted XCTest replay took 233 seconds and used 1,838 recorded keys. Every selection was present in that trial’s responses. The initial corrected capture and accepted replay agreed on 582 first songs, 544 opening eights and only 212 complete sequences out of 640. Concurrent response order and deadlines matter. A seeded tie break does not remove that variation. Sequence differences alone cannot prove personalization.
- The [runner and comparison commands](README.md) keep private trials outside the project. The [open table](result-2-open.tsv) has the 80 public cases and public totals for each release. The disposable simulator and private bridge were removed from service.

| SHA-256 | 0.6.0 | 0.7.0 | 0.7.1 |
| --- | --- | --- | --- |
| App | `ca1a6fca8998a47673c5405e526cd97524445484e98aef6f71b8136c0d29dee8` | `53255c430a7f021b10f5c4d4212b1509ce6d3f9842ff8d9dd7bfff29b72f0fe2` | `dc5480e699d3b24a0c0293e9c8e1709f2450b287f01a7e8a6e28f1d1fd0a5be4` |
| Responses | `81c4af1a3d9481d2690ba0251b725984b4fcf4fc2489eea170c3a4957c601f61` | `0bb9adf4950a8ebfe9f5d16d8f0bcaf88b464b4aee9765e9965273e1980a99be` | `58033f670b2d7954aa92a1a90da87f6949bb39beb2cab22d50033d6bc670a212` |

Shared evidence SHA-256 `69537982b66535992110f58aac600c255c3cfa36e6def7eae25fa696cf870db6`. The separate list response manifest is `b43012c42140dd08fdb1ab416aba6947a730c066452e1a75eef6f235306d3527`.

**Verdict.** 0.7.1 is better than 0.7.0 for keeping music playing, artist variety and avoiding voices early, but it has more wrong openers, slower worst-case starts and weaker evidence that later songs still fit the request.
