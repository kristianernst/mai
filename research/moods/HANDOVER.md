# Music for the moment

23 December 2026 · iOS simulator · one synthetic profile · metadata only

On the frozen half, the new shelf won **34 of 40** requests against the starting app and **38 of 40** against literal song search. Median time to choose a first song fell from **3.56 s to 1.15 s** on that half. One Danish request ran over the latency budget. The new system also repeated more queues across similar requests.

**Scope matters.** These scores belong to the locked shelf on the original Mai 0.5.0 snapshot. After scoring, the lead requested integration of the new 12,625-song pace, energy and feel table. The delivered ranker and agent patch include that follow-up. Its checks are separate below. The blind results cannot be attributed to the later ranking change.

## Wiring for the lead

The new shelf and tests, the changes under Core/Ranking and DJCandidateRankerTests are in the shared project. The following two patches are still required. In a separate integration copy run

```sh
git apply --check research/moods/patches/bridge.patch research/moods/patches/agent.patch
git apply research/moods/patches/bridge.patch research/moods/patches/agent.patch
/opt/homebrew/bin/xcodegen generate
```

* Ship the bridge first. The patch adds an authenticated, cached search mode to bridge/server.py and tests in bridge/test_moods.py. A client on an older bridge can mistake ordinary song search results for playlist evidence. No new credentials, storage, app protocol or queue format.
* The client patch updates Crate, Direction, Understanding and OnDeviceFoundationAgent. Keep the matching SongLibrary.bin and reader. Include MoodShelf.swift and DirectionFit.swift in the app target and MoodShelfTests.swift in MaiTests. Run the tests with this patch applied, as they exercise its grammar and routing. No change to MaiOrchestrator, SongRequest or FollowUp is needed. The patch called frozen.patch is for research replay only.
* The bridge reserves `/search?q=mai:playlist:<musical terms>&limit=15`. The app chooses descriptors and seed names locally. The playlist search uses an account-free YTMusic instance, reads up to two matching public lists, discounts low ranks and counts a recording only once per list. It drops malformed, unavailable, user-uploaded, unusually short or long items and obvious covers or spam. An empty list or a failed list still leaves parallel artist searches. A single bridge request may make a playlist search and two upstream reads.
* On YouTube Music, one playlist request and up to three artist or exact song searches run together. The wait budget is 1 s for decades, 1.25 s for language, 1.65 s generally and 2.1 s for specific sounds. Cancellation is cooperative. Current-year requests use the new releases feed alone. Known Spotify sessions skip playlists and use four ordinary searches. With no current or recent song, the provider is ambiguous. A cold Spotify search can receive the reserved query, but its results from that batch are ignored. No Spotify song is sent to SongKnowledge or used to train taste.
* The client checks blocked credits, repeats, variants, known language and year. It uses the existing DJCandidateRanker and LocalTasteModel to choose and order the set. Obscurity uses search prominence, familiarity in the local catalog and less familiar seeds. It has no listener-count feed.

## Five observed changes

The examples use the actual opening choices in the frozen comparison. First two songs are shown for the Danish language request to make the earlier detour visible.

| ID | Request | Starting Mai | Frozen shelf |
|---|---|---|---|
| 19 | noget sjovt til madlavning | Yanni — Nightingale | Earth, Wind & Fire — September |
| 21 | songs with whistling | Michael Bublé — Haven’t Met You Yet | Rob $tone — Chill Bill |
| 44 | glade danske sange | Medina — Kun For Mig, then Opeth — Burden | Rasmus Seebach — Natteravn, then Thomas Helmig & Søs Fenger — Når Sneen Falder |
| 66 | mere som det her men hurtigere, during Nightcall | Kavinsky — Nightcall again | Carpenter Brut — Paradisi Gloria |
| 74 | hidden gems, something nobody knows | The Cranberries — Zombie | Pearl & The Oysters — Sonhando Com Nosso Amor |

## What the comparison can tell us

Requests and rubric were frozen before building. Each half has 20 English and 20 Danish or mixed phrases and five requests per category. I wrote the prompts myself and knew their wording. Several test phrases translate or resemble development prompts. I used development outputs for iteration and locked the retrieval code before examining the held-out results. The hashes in FREEZE.sha256 cover the prompts and rubric. LOCK.sha256 pins the evaluated code. BASE.sha256 identifies the relevant starting files. DATA.sha256 covers the record and replay inputs. See [REPLAY.md](REPLAY.md) for precise commands.

The starting app and shelf used the same silent app probe with the system model available, 14 synthetic history matches and four likes. Search was the literal request in provider order, with no history or current-song context. Each arm saw the same recorded metadata for the same URL. This is a fixed sample from one time, region and profile. It does not isolate the effect of playlists from that of the new vocabulary, seeds or filtering.

I scored 240 anonymous queues twice, in different shuffled orders, with songs in playback order. No arm labels or retrieval information appeared on the cards. The cards showed the request, current title where present, and compact song and artist labels. Certain suffixes and additional credits were hidden. Each of eight slots earned twice the fit score (0–2) plus one each for likely taste, cleanliness and flow. Missing slots score zero. The same Codex model that built the feature was the judge on both passes, in the same context. It could recognize familiar queues, artist choices and patterns. A separate experimental on-device grader failed a calibration check for repeats and spam and supplied none of these ratings. **This is a language model’s impression from metadata. No listener heard the songs or judged them.** Pace, sound, popularity, language and flow can all be misjudged.

Means are out of 56. Each comparison gives wins / ties / losses from paired two-pass means, followed by a 95% Wilson interval for wins over all cases, including ties in the denominator. The intervals are descriptive. Reused queues, translations and shared model decisions reduce effective independence.

### Full sample and split

| Requests | n | Mai | Search | Shelf | vs Mai | vs search |
|---|---:|---:|---:|---:|---|---|
| all | 80 | 36.5 | 29.1 | 48.2 | 68/3/9 (76–91%) | 77/1/2 (90–99%) |
| dev | 40 | 36.4 | 31.2 | 48.6 | 34/3/3 (71–93%) | 39/1/0 (87–100%) |
| test | 40 | 36.6 | 27.0 | 47.7 | 34/0/6 (71–93%) | 38/0/2 (83–99%) |
| activity | 10 | 35.3 | 25.2 | 47.8 | 9/0/1 (60–98%) | 10/0/0 (72–100%) |
| blend | 10 | 39.0 | 34.5 | 49.7 | 9/0/1 (60–98%) | 9/1/0 (60–98%) |
| change | 10 | 38.4 | 17.1 | 47.9 | 9/0/1 (60–98%) | 10/0/0 (72–100%) |
| discovery | 10 | 30.1 | 24.9 | 44.9 | 9/0/1 (60–98%) | 10/0/0 (72–100%) |
| era | 10 | 38.2 | 35.7 | 49.7 | 9/0/1 (60–98%) | 9/0/1 (60–98%) |
| language | 10 | 34.8 | 35.6 | 49.9 | 9/0/1 (60–98%) | 10/0/0 (72–100%) |
| mood | 10 | 41.8 | 29.9 | 49.5 | 6/3/1 (31–83%) | 10/0/0 (72–100%) |
| sound | 10 | 34.0 | 30.1 | 46.0 | 8/0/2 (49–94%) | 9/0/1 (60–98%) |
| da | 40 | 36.5 | 27.9 | 48.4 | 32/1/7 (65–90%) | 39/0/1 (87–100%) |
| en | 40 | 36.4 | 30.4 | 47.9 | 36/2/2 (77–96%) | 38/1/1 (83–99%) |

### Held-out half only

| Requests | n | Mai | Search | Shelf | vs Mai | vs search |
|---|---:|---:|---:|---:|---|---|
| activity | 5 | 35.2 | 23.9 | 46.4 | 4/0/1 (38–96%) | 5/0/0 (57–100%) |
| blend | 5 | 34.6 | 33.8 | 49.3 | 5/0/0 (57–100%) | 5/0/0 (57–100%) |
| change | 5 | 38.8 | 17.9 | 50.0 | 5/0/0 (57–100%) | 5/0/0 (57–100%) |
| discovery | 5 | 28.2 | 22.7 | 47.6 | 5/0/0 (57–100%) | 5/0/0 (57–100%) |
| era | 5 | 41.9 | 33.9 | 48.0 | 4/0/1 (38–96%) | 4/0/1 (38–96%) |
| language | 5 | 34.0 | 30.7 | 48.5 | 4/0/1 (38–96%) | 5/0/0 (57–100%) |
| mood | 5 | 42.5 | 28.0 | 50.3 | 4/0/1 (38–96%) | 5/0/0 (57–100%) |
| sound | 5 | 37.3 | 25.4 | 41.2 | 3/0/2 (23–88%) | 4/0/1 (38–96%) |
| da | 20 | 36.5 | 26.8 | 48.2 | 16/0/4 (58–92%) | 19/0/1 (76–99%) |
| en | 20 | 36.6 | 27.3 | 47.1 | 18/0/2 (70–97%) | 19/0/1 (76–99%) |

### Agreement and coverage

Across both passes, 1,903 actual songs per pass supplied 3,806 ratings. Exact agreement across all four component marks was 1,241/1,903 (65.2%). Agreement on fit was 86.9%, taste 84.4%, cleanliness 97.4% and flow 86.1%. The winner or tie agreed for 74/80 (92.5%) against Mai and 79/80 (98.8%) against search. Single-pass counts against Mai were 66/5/9 and 70/2/8. No adjudication. Two identical queues scored half a point apart on 08 and 53, both recorded as losses under the fixed rule.

| Arm | Mean fit / 2 | Taste | Clean | Flow | Distinct ordered queues |
|---|---:|---:|---:|---:|---:|
| Starting Mai | 1.04 | .698 | .955 | .814 | 78 |
| Literal search | 1.00 | .297 | .786 | .552 | 80 |
| Frozen shelf | 1.67 | .817 | .955 | .912 | 62 |

Means include the zero padding. Agreement excludes it. The largest change was request fit. Cleanliness barely changed.

## Time and calls

Time runs from submitting the request until the silent provider receives a playable set. No media loading, buffers, voice or phone playback is included. Each was measured once. The repeated planning microbenchmarks below are independent. “Calls” is the mean number of provider metadata calls for the request, including calls made before the probe read the final queue. Timing and the call trace end at different instants.

| Arm | Answered | Median s | p95 s | Calls | Choices |
|---|---:|---:|---:|---:|---:|
| old | 80/80 | 3.43 | 5.27 | 5.83 | 636 |
| plain | 80/80 | 0.38 | 0.47 | 1.00 | 634 |
| new | 80/80 | 1.14 | 1.55 | 4.08 | 633 |

On the held-out 40, median / p95 was 3.56 / 5.27 s for Mai, 0.38 / 0.46 s for literal search and 1.15 / 1.55 s for the shelf. Mean calls were 5.83, 1 and 4.03. Across all 80, 72 new runs requested a playlist, six followed existing routes and two requested the new-release feed.

**The strict per-request latency goal was missed.** The protocol did not predefine “already works”, so these are diagnostic groupings. In four familiar shelf checks (01, 03, 22, 53), none slowed down. Of 17 initially quick requests (≤1.5 s), eight were slower, at most 426 ms. Their median went from 1.08 to 1.11 s. Of the 63 others, 62 were faster. The exception, 08 “stille og rolig musik”, took 10.77 s versus 5.27 s. It used the existing model route, issued the same six calls and returned the same eight songs. The cause of the delay was not isolated. A different definition gives the same caution. Among 27 requests with an initial score of at least 42/56, four slowed down. On all 53 below that threshold the increase was under a second.

The guest recorder on loopback 18777 captured 634 distinct responses, all HTTP 200, including 55 playlist queries of which 45 returned tracks. The provider and recorder were limited to four concurrent calls. Repeat URLs reused the first payload and delay. The three timed arms made 466 + 80 + 326 = 872 calls. A 40-case development trial made 165 more. Setup included three rounds of 14 history lookups, 25 seeded current-song setups and two connected metadata smoke queries. This left room under the 1,500-request cap even allowing several background refill calls per setup. Cache hits during setup were not separately logged, so there is no exact all-in HTTP count. The recorder was stopped. No real account, audio or lyrics were used.

## Remaining weaknesses

* The six test losses against Mai were 08, 20, 27, 29, 39 and 49. The metal fallback for Danish lifting requests can displace an already good choice. A Danish female jazz request and Italian love songs also regressed.
* The two losses to literal search were also the shortest new queues. Handclaps (29) got only HandClap and Hey Ya! and 90s dance (39) returned seven, including a dubious era match. Exact sound coverage is narrow. A song without known year or language may be misclassified.
* Similar prompts often reach the same seeds. Four discovery prompts (71, 72, 74, 77) leaned on the same small indie selection. Language can displace the sound of the current song, as in 62. A request to slow down Instant Crush (64) still put Knife Party second. Perceived pace labels are sparse and cannot guarantee a faster beat.
* The two blind readings do not establish preference for a real listener. Use new prompts and independent listeners before treating the model win rate as an acceptance rate.

## PlanningBenchmarks

The first single runs on a shared machine showed large swings, including a 25.3% median increase on the untouched discovery ranker. I retained those results in planning-before/after.jsonl. The table uses the follow-up comparison of the two test runners, sequentially at background priority with four jobs and three iterations per runner. Each column gives the median of the three run medians or p95s in milliseconds. All nine median and p95 increases in this comparison were below 5%. The biggest median increase was 3.6%. Starting Mai ran first, so shifts in machine load can still bias it.

| Scenario | Mai ms | Shelf ms | Change | Mai p95 | Shelf p95 | Change |
|---|---:|---:|---:|---:|---:|---:|
| ranker_autonomous_realistic | 3.058 | 2.927 | -4.3% | 3.397 | 3.188 | -6.1% |
| ranker_discovery_realistic | 3.079 | 2.872 | -6.7% | 3.784 | 3.160 | -16.5% |
| ranker_autonomous_adversarial | 20.202 | 19.610 | -2.9% | 23.560 | 19.998 | -15.1% |
| ranker_discovery_adversarial | 21.177 | 19.672 | -7.1% | 24.119 | 20.898 | -13.4% |
| local_agent_autonomous_realistic | 5.548 | 5.619 | +1.3% | 7.683 | 7.843 | +2.1% |
| local_agent_autonomous_adversarial | 27.046 | 25.911 | -4.2% | 34.273 | 29.263 | -14.6% |
| local_agent_direct_anchor_realistic | 5.565 | 5.458 | -1.9% | 6.500 | 6.103 | -6.1% |
| local_agent_discovery_realistic | 5.590 | 5.426 | -2.9% | 6.515 | 6.022 | -7.6% |
| local_agent_discovery_adversarial | 25.509 | 26.428 | +3.6% | 31.223 | 28.438 | -8.9% |

## Later integration with the expanded song table

The delivered code scores the requested direction in the ranker before sequencing. The current request takes precedence over the last turn. A parsed direction uses the recording's facts instead of rewarding a word like “happy” in the title. Unparsed directions retain the older text behavior. Taste notes still have their separate word overlap. The ranker reuses the full facts it reads for the taste cues, including secondary feels. It can do so even on a first request without learned history.

Each relevant clue counts once. Slow and fast use pace. Lively uses high energy and calm uses low energy with a stronger preference for an explicit calm label. Sad looks for wistful. Happy needs bright or playful. Warm and dark match directly. Aggressive requires both high energy and either tense or dark. Each half of a two-style request has its own vote. Artist labels carry half the weight of recording labels. Missing information contributes zero. The total preference is bounded at 0.22. A relative pace change also gets a small preference in the shelf when both recordings have pace data. Unlike the earlier locked version, this no longer drops songs just because their pace estimate is equal or points the other way. Hard blocks, recording deduplication, cooldown, taste floors and exact-request pinning retain their own paths.

### Fixed candidate groups

I ran DJCandidateRanker on the [song team's pools](../song-knowledge/pools.tsv), first with no knowledge and then with RecordShop. Every candidate was a core candidate at equal proximity, with an empty history. Both passes had the same request and candidate order. The score is whether the top choice has the existing fit label. The real parser ran on the words, without the song team's manual clue translations.

| Groups | Text only | With facts | Gains | Losses |
|---|---:|---:|---:|---:|
| All 55 groups of 20 | 7 | 34 | 27 | 0 |
| 42 with a parsed direction and scorable clues | 4 | 31 | 27 | 0 |
| Remaining 13 | 3 | 3 | 0 | 0 |

This checks ordering in deliberately constructed groups. The accepted tracks and labels came from an existing model study. Songs recur, and a tie can fall to the first suitable item in the fixed order. This test does not include retrieval, network timing or human listeners. It is separate from the anonymous 80-request study. See [the song team's limitations](../song-knowledge/HANDOVER.md) for coverage and uncertainty.

### Verification

* The frozen version ran 100 simulator tests with no failures. That included the silent probe, conversation, shelf, ranking, taste, safety, local agent evaluation, integration and planning tests. A second lab copy with the lead's album and song-clue work passed 56 tests. Both runs preceded the expanded table.
* The isolated guest bridge passed 18 focused tests on both the original and updated server, including votes, unavailable and duplicate tracks, failed lists, search, cache and token handling. Media streaming and real accounts were outside this check.
* The first expanded-table suite caught an adjacent artist repeat in the autonomous benchmark. I restored the original wording for unparsed requests and guarded the extra opener promotion against creating a repeat. On the rerun, all planning quality checks passed, including the original failing scenario.
* The final simulator suite ran 129 tests, including the 80-case replay, the 55 groups, all 17 ranker tests, five shelf tests, seven library tests and the current conversation and song-clue suites. It passed 128. The remaining test saw 1,982 ms for “Play upbeat disco house” against an 800 ms ceiling while the machine was heavily loaded. It uses the existing profile path and a deliberately slow new-releases fixture. The same test had passed in the prior builds. It passed three of three consecutive focused reruns on the unchanged test binary. This does not erase the full-suite miss. See [test receipts](tests.txt).
* In the post-change offline run all 80 requests got songs, with 634 filled positions. The first song stayed the same in 55/80 cases and the full queue in 39/80. For the held-out half these counts were 28/40 and 20/40. Case 29 still got only two choices. Three unseen URL variants on 22 and 53 failed closed, with no live lookup. This pass used instant mock responses, the new song table and the lead's intervening app changes. It is a regression check, without a new blind rating or a comparable network timing. The 55 fixed-group selections matched the Mac results byte for byte.
* In the newer build 19 still opened with September, 21 started with Otis Redding’s Dock of the Bay then Chill Bill, 44 started with Natteravn then Nu Hvor Du Har Brændt Mig Af, and the openers on 66 and 74 were unchanged.

The final build's nine planning results are below against the same three-run baseline. The largest median increase was 2.2% and the largest p95 increase was 3.6%. This was a single integration run on a busy machine. It is less controlled than the earlier three-versus-three comparison. The existing benchmarks do not inject the full song library for timing. The separate group experiment exercises it for correctness.

| Scenario | Mai ms | Updated ms | Change | Mai p95 | Updated p95 | Change |
|---|---:|---:|---:|---:|---:|---:|
| ranker_autonomous_realistic | 3.058 | 2.992 | -2.1% | 3.397 | 3.198 | -5.9% |
| ranker_discovery_realistic | 3.079 | 2.909 | -5.5% | 3.784 | 3.276 | -13.4% |
| ranker_autonomous_adversarial | 20.202 | 20.180 | -0.1% | 23.560 | 20.483 | -13.1% |
| ranker_discovery_adversarial | 21.177 | 20.043 | -5.4% | 24.119 | 20.724 | -14.1% |
| local_agent_autonomous_realistic | 5.548 | 5.569 | +0.4% | 7.683 | 7.960 | +3.6% |
| local_agent_autonomous_adversarial | 27.046 | 26.937 | -0.4% | 34.273 | 28.884 | -15.7% |
| local_agent_direct_anchor_realistic | 5.565 | 5.462 | -1.8% | 6.500 | 5.835 | -10.2% |
| local_agent_discovery_realistic | 5.590 | 5.501 | -1.6% | 6.515 | 5.964 | -8.5% |
| local_agent_discovery_adversarial | 25.509 | 26.081 | +2.2% | 31.223 | 26.980 | -13.6% |
