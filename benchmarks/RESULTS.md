# Mai local DJ benchmarks

Measured December 21–22, 2026 on an M2 Ultra Mac Studio with Xcode 27.2 and the iPhone Duo 27.2 simulator. The app ran in Debug. The original build used the working tree at the start of this pass, including the previous Duo changes on top of `f8da33f`. The bridge baseline matches `f8da33f` exactly. Both app builds used the same request timers. No personal listening data was used for training or scoring these benchmarks.

## Final regression check, December 22

The later accent-aware block checks introduced a planning regression. A full Debug rerun before the fix measured 40.60 ms per ordinary mix and 264.40 ms under stress. Compiling the same block list once for artist selection brought those medians back to 5.12 and 22.59 ms. All nine `PlanningBenchmarks` workloads retained their output-quality and call-count metrics. The local agent passed all 16 scripted cases. These measurements exclude real network delays.

| Workload, median / p95 in ms | Before fix | After fix | Final rerun |
| --- | ---: | ---: | ---: |
| Local mix, 25 trials | 40.60 / 42.13 | 5.12 / 5.91 | 5.13 / 5.73 |
| Stressed mix, 15 trials | 264.40 / 270.54 | 22.59 / 22.94 | 22.62 / 23.36 |
| Stressed discovery ranking alone, 15 trials | 19.58 / 19.98 | 20.25 / 21.03 | 20.50 / 21.56 |
| Main-actor snapshot of 200 plays, 20 trials | 6.43 / 6.60 | 5.13 / 5.33 | 5.32 / 5.72 |

The history comparison uses the start of this checkpoint. The snapshot now reads the ledger once. The ranking-only result went up slightly. The 64-seed reversal and random-label results below were unchanged. Simulated repeat handoff reached 6.11 ms at p95 in one batch of 12, then 1.37, 1.26 and 1.25 ms across three more batches and 1.40 ms in the final suite. Each of these p95 values is the largest sample in its batch.

On the unfolded landscape Duo, the generated HLS fixture stalled at 0:35 in each of two runs and resumed automatically. Typing during the following song change initially lost focus. After the fix the same draft stayed editable and closing it showed the next track at 0:13. See `testEmptyPlayerQueueLoadsNextSongWithoutClosingDraft` for the case where the player must reload the queue.

The final live playback check repeated the half-open Duo sequence described under “When does the music actually start?” With an empty index, Instant Crush took 2,091 ms to first observed audio. Repeats took 590, 592 and 592 ms (median 592 ms, down 44% from the overnight baseline of 1,049 ms). Next took 490, 563, 457 and 465 ms (median 477.5 ms, up 12.5 ms). Nightcall took 1,972 ms. No current-item stalls were logged during the live sequence.

Stopping the guest bridge left the typed request visible. After a bridge restart, Retry played the indexed song in 1,607 ms and requesting it again took 580 ms. Neither replay required a search. The timer starts inside request submission and excludes time spent offline. Each cold result is a single observation. Network conditions and the tracks selected for Next varied. These live measurements precede a Settings-only change to keep reset confirmation visible in landscape.

## How long does a named song take?

| Measurement | Before | Updated |
| --- | ---: | ---: |
| Simulated provider, first handoff, median / p95 | 94.54 / 107.94 ms | 23.30 / 24.06 ms |
| Simulated provider, repeat handoff, median / p95 | 77.64 / 82.97 ms | 1.19 / 1.30 ms |
| Searches / related reads / library reads before handoff, 24 requests | 24 / 48 / 12 | 12 / 0 / 0 |
| Live first request to player running, one trial per build | 7.702 s | 2.103 s |
| Live repeat to player running, one trial per build | 3.932 s | 0.698 s |

**Controlled test.** `RequestBenchmarks` sends the public steering action to a local DJ and a synthetic music provider. There are 12 fresh instances, each with a first request and a repeat. Search, library, related and new-release calls sleep for 20, 15, 25 and 30 ms. The timer stops at `playSet`. No audio or HTTP runs. With 12 observations the nearest-rank p95 is the maximum. Queue generation after playback is outside this measurement.

**Live check.** Two clean simulator profiles requested “play instant crush by daft punk” twice each. Both builds played the recording with Julian Casablancas. Each started with an empty app index and a fresh unauthenticated bridge process. The Debug `Startup` timer ends when the new AVPlayerItem reports playing. The media portion alone took 2.738 / 0.629 s before and 1.634 / 0.646 s after. The visualizer also measured nonzero PCM on the requested recording. The host was muted. Network and upstream caches vary. These individual observations cannot establish a typical startup time on a phone.

The pre-existing simulator profile had Daft Punk blocked. It reproduced a separate bug where the older build substituted other music, including a cover. The updated path reports the block. The comparison above uses independent unblocked profiles.

## When does the music actually start?

On December 22 we took the preceding updated build as a **new baseline**. The endpoint for this comparison is the first nonzero audio sample bin observed at the current song's playback position. The earlier player-status figures above use a different endpoint. A queued item could report `.playing` within a few milliseconds while it was still loading.

Both Debug builds ran on the muted Studio's Duo simulator with Orbit visible in half-open portrait. We typed the same requests into separate disposable profiles and used fresh, unauthenticated loopback bridges. Each timer starts inside the submit or Next handler. It includes lookup, player setup, any quiet intro and the delay before the visualizer observes a 25 ms PCM bin on the new item. It excludes typing, process launch, audio output hardware and Bluetooth.

| Action to first observed audio | Before | Updated |
| --- | ---: | ---: |
| First request, empty index and cold bridge, Instant Crush | 2,624 ms | 1,939 ms |
| Request it again after Next, median of 3 | 1,049 ms | 585 ms |
| Next, median of 4 | 465 ms | 465 ms |
| Different request, Nightcall | 2,184 ms | 2,232 ms |
| Instant Crush indexed, bridge restarted | 2,221 ms | 1,518 ms |
| Same request again without restarting | 1,048 ms | 538 ms |

Repeat samples in ms were 1,048 / 1,049 / 1,051 before and 584 / 585 / 585 after. Next took 462 / 552 / 465 / 465 before and 464 / 465 / 465 / 465 after. The DJ chose different tracks for three of the four skips. Each other row is one observation per build. Live network conditions varied. Nightcall took 48 ms longer and the median skip was unchanged. No current-item stall notifications appeared in these runs.

**Where the time went.** On the first request, media setup through observed audio accounted for 2,147 of 2,624 ms before and 1,566 of 1,939 ms after. With the index populated, the two plays after a bridge restart triggered 138 upstream media reads for Instant Crush alone. AVPlayer probed the header, opened overlapping ranges and fetched gaps. Sharing one in-progress read per eligible song reduced those two plays to eight local requests and four upstream reads, including two header probes. The bridge keeps bounded bytes in RAM. The device index stores metadata. Playback still needs the bridge and an upstream connection.

In a separate check, changing only the bridge while keeping the earlier app gave 1,568 ms after restart and 585 ms on repeat. The cold signed-URL lookup still took 947 ms on the updated pair, down from 1,183 ms on the earlier pair. That variation contributes to the cold result. The repeat improvement of about 44% is the most consistent finding.

**Interruptions and song changes.** Holding a generated AAC stream after 128 KiB until 24 seconds elapsed delayed startup to 24,423 ms before and 24,421 ms after. Both recovered. Mai now shows “Buffering…” after one second and clears it on playback. Tapping Next during the wait produced audio for a different song in 370 ms. Its progress advanced from 0:02 to 0:21 across the old stream's release. In the live lyrics view, Next from paused replaced Instant Crush with Too Sweet, updated the lines and resumed playback.

A longer progressive stream with 1 MiB delivered still waited at 0:00 until the hold ended. First observed audio came at 85,420 ms for an 85-second hold. We left automatic buffering enabled. For a separate mid-song test, the fixture withheld HLS segments from 36 seconds onward until 54 seconds of wall time. AVPlayer reported one stall. Two snapshots showed “Buffering…” at 0:35, then 0:39 and 0:42 with the label gone. This tests the player's recovery with a generated segmented stream. The live bridge normally serves progressive audio.

**Rejected recording.** In an additional live check, a queued song returned HTTP 403 twice. About 1.4 seconds separated queue advancement and the next playable song's first observed audio. That run exposed “unknown error” over the replacement song and a canceled Next timer. A local replay now shows “Skipped an unavailable song.” and records the full Next action through recovery. The generated replacement started in 482 ms. The local fixture has no upstream network delay. Recovery samples stay separate from ordinary skips.

After the recovery changes, a final fresh-profile live check measured 1,838 ms for Instant Crush, 465 ms for Next and 596 ms for the repeat. A queued range request returned 403, then 206 on retry. Both requested plays and the selected next track produced audio. This separate check is excluded from the paired results.

With three uninterrupted 20-second test tones, the updated player advanced twice on its own. First nonzero readings were 20.468 s and 20.332 s apart. This includes meter scheduling and cannot establish a gapless transition. The earlier profile had a stale 90-second catalog entry for the first tone and an extra start during the second tone, so it was unsuitable for a paired comparison.

### Repeating the playback measurements

1. Use the [Duo steering guide](../.agents/skills/verify-mai/features/x-algo-discovery-and-steering.md), a fresh Debug profile and a separate local bridge. Set `MAI_STREAM_TIMINGS=1` before starting the bridge. Verify that health reports unauthenticated and leave the normal release warm-up enabled.
2. Keep the visualizer active. Request “play instant crush by daft punk”, confirm the performer and tap Next after playback starts. Repeat that pair three more times, then request “play nightcall by kavinsky”. Pause, restart only the isolated bridge, return to Orbit and request the first song twice without a skip. Confirm there is no fresh search for the indexed song. Inspect `Request to PCM`, `media ms` and `Current stream stalled` in the `Startup` category of `com.mai.agent`.
3. For the controlled delay, run `bridge/.venv/bin/python benchmarks/stall_fixture.py` with ffmpeg available. Point a disposable profile at `http://127.0.0.1:18770` and request “play signal by test tone”. Capture the wait, recovery and progress. Restart the fixture for a separate skip during the wait. Use a fresh profile when changing durations so catalog entries match.
4. For the longer startup wait add `--duration 300 --cut-kib 1024 --hold 85`. For mid-song recovery use `--stall-at 36 --hold 54` and check the stall notification and advancing time. This HLS case did not produce PCM observations. For automatic transitions use `--duration 20 --hold 0` and compare the timestamps of successive visualizer readings.
5. To test a rejected recording use `--hold 0 --fail-next`. Wait for the first song and a queued request to return HTTP 403. Tap Next. Verify that another recording plays, the message clears, and `action=next-recovery` includes the elapsed time since the original skip.

## Does the local DJ make better choices?

The same 16 scripted prompts and synthetic catalog went through the real Swift local agent on both builds. A case passes at its scenario-specific score of 0.85 or higher. These are development fixtures for common intents, including mood, queue, ban, transport and discovery. They are unsuitable for estimating natural-language accuracy in the wild.

| Metric | Before | Updated |
| --- | ---: | ---: |
| Scenarios passing | 2 / 16 | 16 / 16 |
| Long videos selected across all results | 19 | 0 |
| Banned results | 0 | 0 |
| Tool calls | 65 | 73 |
| Local mix planning, 25 trials, median / p95 | 2.82 / 3.04 ms | 4.98 / 5.57 ms |
| Stressed mix planning, 15 trials, median / p95 | 12.28 / 12.61 ms | 23.88 / 24.52 ms |
| Ranking 56 candidates, 30 trials, median / p95 | 3.43 / 3.57 ms | 2.95 / 3.19 ms |

The planning tests use in-process tools with no simulated network delay. New artist searches and checks for long mixes cost extra time. An intermediate implementation took 146 ms at the median on the normal mix workload. Reusing compiled filters removed most of that overhead. The remaining increase in request volume matters on slow connections. The ranker scale test uses a neutral learned component.

## Can feedback teach a preference?

Mai fits a regularized online logistic ranker (FTRL-Proximal) locally from up to 200 labeled plays over 14 days. A heart outweighs a completion. Early skips are negative. One play contributes one outcome. Starts alone never train the model. Features include artist, title, version, album, era, length and discovery source. Decay, regularization and a ±0.35 limit constrain its influence. Explicit requests, bans and diversity rules remain outside that adjustment. A 200-outcome fit took 16.1 ms including the ledger read. Repeated reads reuse the in-memory fit until feedback, expiry, reset or the ten-minute refresh. Model fitting runs off the main actor. No language-model weights were updated.

The original `testRankingWithOnlyOnePredictiveCue` run used 24 seeds per condition. For each seed, 48 synthetic outcomes train the ranker with 20% label noise. The next 32 songs have unseen artists and titles. Which version, era or length is preferred alternates by seed. The other fields, retrieval order and proximity vary independently. NDCG@8 measures how early preferred songs appear in the first eight, on a 0–1 scale.

| Only predictive feature | Neutral NDCG@8 | Learned NDCG@8 | Better / worse / tied |
| --- | ---: | ---: | ---: |
| Acoustic or remix | 0.522 | 0.981 | 24 / 0 / 0 |
| Earlier or later release | 0.496 | 0.763 | 24 / 0 / 0 |
| Short or long recording | 0.467 | 0.781 | 24 / 0 / 0 |
| Random preference | 0.509 | 0.548 | 13 / 10 / 1 |

Random feedback was worse on ten seeds. The small mean difference in that control provides no evidence of useful learning. In a separate five-seed permutation check, the model's mean pairwise AUC was 0.472, near chance. The synthetic cues are deliberately separable. Real listening is noisier and can reflect context, availability and shared devices. A genuine listener benefit would require future sessions scored chronologically against a frozen baseline.

## Does the DJ notice a change of taste?

**December 22, 2026 · Duo simulator · synthetic listeners.** The earlier column uses the complete checkout at 02:45 UTC, including the playback changes above. We chose the update on 16 development listeners (seeds 2000–2015), then evaluated both versions on 64 disjoint seeds (40000–40063) from the same generator. The same seeds recur across rows. We kept the replay file identical in both builds. A subsequent optimization to ledger reads reproduced every aggregate score and count.

| History | Neutral NDCG@8 | Earlier | Updated | Paired lift ± SE | Wins / losses / ties |
| --- | ---: | ---: | ---: | ---: | ---: |
| Stable tastes | .5355 | .9188 | .9175 | +.3819 ± .0211 | 64 / 0 / 0 |
| Preferences reversed for last 18 plays | .5355 | .2416 | .7011 | +.1656 ± .0277 | 56 / 7 / 1 |
| Opposite tastes for only the last four | .5355 | .8987 | .8990 | +.3635 ± .0197 | 63 / 0 / 1 |
| Three completions | .5355 | .5366 | .5355 | 0 | 0 / 0 / 64 |
| 90 completions | .5355 | .5369 | .5355 | 0 | 0 / 0 / 64 |
| Random labels | .5355 | .4613 | .4766 | −.0590 ± .0237 | 21 / 38 / 5 |
| Starts alone | .5355 | .5355 | .5355 | 0 | 0 / 0 / 64 |

Lift, standard error and wins compare the updated score with neutral within listener. Scores use binary relevance with higher weight near the top. Each full history has 72 older plays over six days followed by 18 plays four minutes apart. Relevance requires two of three matching cues (piano vs live, era, length). Labels flip with 15% probability. Positive labels become hearts 40% of the time and completions otherwise. Negative labels become early skips.

`ListenerReplayTests` inserts synthetic exposures directly in a fresh in-memory SwiftData store and runs the app's fit and mixer. Each pair gets the same 40 unseen artist and track IDs, metadata, retrieval order and proximity. Neutral keeps every hand-written rule with an empty fitted model. The replay holds curiosity at 0.30. Every arm returned four discovery or fresh tracks in eight slots. Retrieval and real listener satisfaction are outside this test.

**Change detection.** Before each update, Mai scores the next exposure. Over the last day of outcomes, capped at 24, it checks whether skipped tracks outranked hearts or completions in at least two thirds of cross-group pairs. With ten or more outcomes, at least three per group and older history available, a contradiction triggers another fit with older examples at 5% weight. Completions alone no longer move the fitted score. They still affect separate artist and exploration rules. On the development set, always discounting history reduced stable NDCG from .906 to .791. The conditional rule retained .906.

**Limits.** The earlier model lost to neutral on 59 of 64 reversals. The update still lost seven, with a tenth-percentile paired difference of −.100. On random feedback, 63 queues changed and 38 scored worse. Stable performance dipped .0013. This experiment provides no evidence of any person's preferences or of reliable learning from noise.

**Repeat, exploration and reset checks.** An alternate upload of a just-loved song resurfaced in both neutral and learned mixes and as a local opener. It now stays out when alternatives exist. Direct replay and last-resort playback remain possible unless blocked. Identity uses normalized title and primary artist, so variants can share a cooldown. With just one qualifying exploration source, 12 of 16 fixtures missed their target before the change. All 16 now fill 3, 4, 6 or 6 exploration slots at curiosity 0.15, 0.30, 0.55 and “Surprise me”, respectively. None used the below-floor candidates. These are supply-controlled tests.

A local heuristic DJ journey through the public action API reproduced a reset that left one track queued and two plays back in history after late callbacks. Reset now ends the session and leaves zero entries in both history and the song index, including when a pending skip finishes. It clears Mai's local data. External subscriptions retain their libraries.

**Live check.** On a disposable Duo profile with an unauthenticated bridge, we loved Instant Crush, queued Nightcall, advanced and blocked Daft Punk. Three visible matching entries disappeared. A replay request showed the block while Nightcall kept playing. Allow restored the indexed song without another search. Reset returned to idle. After relaunch, typing “insta” returned no old suggestion. “Surprise me” played Luvli by Shygirl and reached the first observed audio bin in 7.13 seconds. This single network-dependent trial shows that cold discovery can still be slow.

**Cost for 200 labeled plays.** `TasteReplayBenchmarks` measures 20 uncached fits per condition after one warm-up, moving beyond the ten-minute cache each time. Median / nearest-rank p95 in milliseconds on the Debug simulator follow. The fit includes fetching the ledger and training off the main actor. Snapshot timing is separate.

| Operation | Earlier | Updated |
| --- | ---: | ---: |
| Read history on the main actor, stable | 5.16 / 5.49 | 6.44 / 6.89 |
| Fit stable history | 14.64 / 15.40 | 13.69 / 14.47 |
| Fit after a reversal | 14.34 / 14.81 | 22.13 / 23.08 |

The extra fit costs about 8 ms in the reversal case. Reusing the stored artist key brought the first duplicate-aware snapshot implementation down from 8.32 ms to 6.44 ms median. The final cached-model check took 0.094 ms total for 100 reads. These timings exclude provider and playback latency.

## Metadata and inference budgets

- The index holds up to 1,500 recordings for seven days, scoped by provider, with batched writes. A 1,500-track fixture used 492 KiB on disk, took 138 ms to ingest and 140 ms to reload on the catalog actor. Over 200 lookups each, exact matches took 0.050 ms median / 0.059 ms p95, and token searches took 0.44 / 1.35 ms. This excludes the composer's 90 ms debounce.
- The bridge benchmark ran 48 requests with stubbed upstream search and related delays of 25 and 30 ms. Identical responses required 48 upstream calls before and 13 after. Total time fell from 502 to 213 ms. Per-request p95 barely changed, from 40.81 to 40.47 ms. Uncached upstream work remains expensive. Search and related metadata use separate process-local 128-entry caches for five and ten minutes.
- The standalone Mac probe used the local Apple Foundation Models runtime with 16 synthetic prompts twice. Cold inference took 3.84 s. Warm median was 2.26 s and p95 was 2.58 s. All 32 outputs decoded. Only 23 matched the requested action, and 15 passed every rubric check. The model confused some queue and pause requests. Mai routes clear commands locally before model inference. This probe bypasses the app's routing, catalog, ranker and audio.

## Reproduce

From the repository root with a booted simulator UDID in `SIM_UDID`, XcodeGen, the Metal toolchain and the bridge virtual environment installed, run the following. Build output stays under `build/`.

```bash
mkdir -p build/benchmarks
xcodegen generate
set -o pipefail
xcodebuild test -project Mai.xcodeproj -scheme Mai -destination "id=$SIM_UDID" \
  -derivedDataPath build/DerivedData 2>&1 | tee build/benchmarks/suite.log
grep -E 'MAI_REPLAY|MAI_COST|MAI_GUARD|MAI_JOURNEY|MAI_BENCH|MAI_PLANNING_BENCHMARK_JSON|SUMMARY:|p50=|disk footprint' build/benchmarks/suite.log
git show f8da33f:bridge/server.py > build/benchmarks/before.py
bridge/.venv/bin/python bridge/bench_catalog.py --baseline build/benchmarks/before.py --json
xcrun swiftc -O -parse-as-library benchmarks/LocalModelProbe.swift -o build/benchmarks/probe
build/benchmarks/probe --rounds 2 --output-dir build/benchmarks
```

For the December 22 taste comparison, run the same `ListenerReplayTests.swift` and `TasteReplayBenchmarks.swift` in the saved pre-change tree and the updated tree. The first 16 seeds are for development. Treat the 64 published seeds as regression cases now. Use new listeners for any further tuning or validation.

For the earlier app comparisons, copy only `RequestBenchmarks.swift`, `PlanningBenchmarks.swift` and `LocalAgentEvaluationTests.swift` into the saved baseline test directory. Run the first two suites and only `LocalAgentEvaluationTests/testReferenceSteeringBenchmark` there. The stricter behavioral tests target the updated implementation. The standalone probe requires a Mac with a provisioned Apple model. For live checks, follow the [Duo steering verification guide](../.agents/skills/verify-mai/features/x-algo-discovery-and-steering.md), and check both artist and title before comparing times.

## Does Mai understand a follow-up?

Measured December 23, 2026 on an M2 Ultra with macOS 27.2.1, which runs Apple's smaller on-device model (`core3`). The iPhone Duo has the larger `coreAdvanced3`, so these numbers are a floor for that phone. Each case is a short conversation, the song that is playing and one follow-up. A strict check looks for required words in the complete request Mai arrives at, so some sensible answers fail it.

| Set | Without memory | First run | After general fixes |
| --- | ---: | ---: | ---: |
| 40 unseen conversations, scored once before looking | 7 | 27 | 32 |
| 40 unseen conversations used while tuning | not measured | 28 | 31 |
| 55 conversations written with the feature | 9 | 42 (Apple's model alone) | 49 |

A separate agent wrote the 80 unseen conversations without access to the code. Read by a person, 31 of the first 40 were right on the first run.

Clear wording is resolved in code in about 0.1 ms. The rest takes the model about 1.3 s when it was prepared while the listener talked, and 2.1 s when it wasn't. Shortening the model's reasoning didn't make it faster and lost three cases.

```bash
A=Mai/Services/Agent
xcrun swiftc -swift-version 6 -O -parse-as-library benchmarks/followups/FollowUpProbe.swift \
  $A/Direction.swift $A/FollowUp.swift $A/Crate.swift $A/Understanding.swift -o build/followup-probe
build/followup-probe benchmarks/followups/unseen-b.json build/answers.json
python3 benchmarks/followups/score.py build/answers.json benchmarks/followups/unseen-b.json
```


## Can Mai find a song again?

Measured December 23, 2026 with 108 questions about twelve invented two-week histories (3,001 plays), in English, Danish and a mix of both. Another 36 questions asked for songs that weren’t there. Questions and histories were frozen before the search was written. The same agent wrote both, so read this as a regression test, not as proof for other people’s wording.

| First run | Right song first | Right song in the top three |
| --- | ---: | ---: |
| The three latest songs | 0 | 5 |
| Matching genre and mood only | 48 | 67 |
| Mai | 90 | 95 of 108 |

All 36 impossible questions got an honest “no”. Mai never started a song by itself and gave no made-up reasons. After fixing what the first run showed, the same questions reach 107 in the top three.

A question about two weeks takes about 4 ms. With a full year (36,500 plays) most take 7 to 140 ms, and the broadest took 0.8 s. The [handover](../research/recall/HANDOVER.md) has every table and how to repeat it.

## Does Mai’s taste fit the listener?

Simulated listeners rate 40 recordings by artists they haven’t heard. The score is NDCG@8, where 1 means the best songs come first. 128 listeners per row, same candidates for both versions.

| Listener | Before | Now |
| --- | ---: | ---: |
| Steady taste | .51 | .87 |
| Taste depends on the situation | .50 | .75 |
| Taste changed recently | .49 | .69 |
| Likes two different genres | .24 | .74 |
| Only three songs known | .50 | .55 |
| Songs only played to the end | .50 | .50 |
| Random hearts and skips | .51 | .50 |

The last two rows should stay flat, since there is nothing to learn. These listeners are invented, and their taste follows the same labels Mai reads. Real people will gain less. The [handover](../research/taste/HANDOVER.md) lists the limits.

## How much does Mai know about songs?

| Check | Known | Facts that were right |
| --- | ---: | ---: |
| 97 songs chosen before the table was built | 76 | 396 of 397, after corrections |
| 56 songs chosen afterwards | 40 | 100 of 106 |

Genre and year cover most of the 29,057 songs. Since December 23, 12,625 also have a pace, an energy and a feel, up from 182. A separate judge who only saw artist, title and year agreed exactly on the pace of 89%, on the energy of 85%, and on the first feel of 76% of 295 songs neither had seen before. Both are language models of the same family, so they may share mistakes. Only 53 of 251 Danish songs have all three.

| 55 requests such as “something slow and calm”, each against 20 real songs | A fitting song came first |
| --- | ---: |
| Table before | 17 |
| Guessing from the genre | 17 |
| Table now | 36 |

This checks the order of songs that were already found. It doesn’t show how often a real request ends well. See [coverage and misses](../research/song-knowledge/COVERAGE.md).

## Does Mai find the song you name?

70 well-known songs, asked for as “play … by …”, against the live search results of December 23. 66 were found. Two misses named the wrong artist, one asked for Brødrene Olsen by their English name, and one goes to the DJ because its title contains “but”. Before version 0.5.0 shipped this check found that remastered songs and titles with brackets, such as “Sweet Dreams (Are Made of This)”, were being turned down. `ConversationTests.testSongsAnswerToTheNamePeopleUse` keeps that fixed.

## What people really say

`benchmarks/usecases/cases.txt` holds 93 things people say to a music app, in English and Danish. They ran through the whole app on December 23, 2026 with live search results, a made-up listener with two weeks of history, and no sound. The answers were judged by reading them, by the same hands that wrote the code.

| 58 requests with one right answer | Version 0.5.0 | Now |
| --- | ---: | ---: |
| A line from the lyrics, 8 | 3 | 7 |
| A description, 6 | 3 | 6 |
| A title, an artist or an album, 13 | 9 | 13 |
| Something from the past, 7 | 3 | 7 |
| The player and questions about the song, 24 | 9 | 23 |
| **Total** | **27** | **56** |

The two that still failed are a knock-off recording of “Firework” and “play this for my mom, she likes it calmer”, which is understood since. The median answer takes 0.4 s, measured with four requests at once. Before it was 7.8 s with six at once, because most needed Apple’s language model. The other 35 requests are about moods and small talk and are measured separately.

To repeat it, start a guest bridge on port 18766, copy `UseCaseProbe.swift` into `MaiTests`, put `cases.txt` in `/tmp/mai-probe/cases` and run only that test. `TEST_RUNNER_CASES=LDE` picks groups by their first letter. `show.py` prints the answers.

## Does a mood bring the right songs?

80 requests such as “something fun for cooking” or “stille og rolig musik”, half in English and half in Danish or mixed, frozen before the work began. The same recorded search results were used for every version. A language model scored each queue twice, blind and in shuffled order, for fit, taste, clean results and flow, with 56 as the best score.

| 40 requests kept aside until the end | Score | Median time to choose a song |
| --- | ---: | ---: |
| Mai 0.5.0 | 36.6 | 3.56 s |
| Plain search for the words | 27.0 | 0.38 s |
| Mai with playlists | 47.7 | 1.15 s |

The new version won 34 of the 40 against Mai 0.5.0 and lost 6. It looks for songs that turn up in people’s public playlists for that mood and lets Mai’s own ranking choose among them. The judge was the model that built it, reading titles, so this isn’t what listeners think. Exact sounds such as handclaps, and unknown songs, still bring the same few names. The [handover](../research/moods/HANDOVER.md) has every table, the losses and how to repeat it.

After that comparison Christmas songs were taken out of all moods, and “this year” now also looks through this year’s playlists.

Two things turned up when the app itself was tried on December 23, 2026.

- **Plain genres took a detour.** “Play some rock” went to the iPhone’s language model to find out what was meant. Now code settles it. One run each, with four requests at once on a busy Mac:

  | Request | Before | After | First song before | First song after |
  | --- | ---: | ---: | --- | --- |
  | play some rock | 5.1 s | 1.5 s | PJ Harvey, Good Fortune | Queen, Bohemian Rhapsody |
  | play some pop | 8.3 s | 1.8 s | Lucio Dalla, Caruso | Artemas, i like the way you kiss me |
  | play some metal | 6.7 s | 1.8 s | Volbeat, For Evigt | Rammstein, Deutschland |
  | play hip hop | 5.4 s | 1.1 s | Kendrick Lamar, Alright | The Notorious B.I.G., Dead Wrong |

- **A slow network found nothing.** The search for a mood stopped waiting after 1.25 to 2.1 seconds, even with empty hands. Now that limit only applies once there are songs to begin with.

## Does the music end on time?

“Something Italian, eleven minutes for the pasta.” On December 23, 2026 fifteen requests with a time ran through the whole app with live search results. Eleven minutes of Italian music, half an hour of jazz, 45 minutes to fall asleep, a full hour of disco: fourteen sets came within 7 seconds of the time asked for. The fifteenth, ten minutes of liked songs, had no song lengths in the test profile and would have faded out at the end instead. On YouTube Music, a skip or a break makes Juju choose the rest again.

With 20 made-up songs of 2:30 to 4:50, any time from 9 to 45 minutes works, 3 to 4 seconds off on average and never more than 8. Five minutes only work when two songs happen to add up. Choosing from 40 songs takes less than a millisecond in a release build.

## Can you hum it?

An experiment that isn’t in the app. A small matcher in Swift compared hummed melodies with ones it had been taught. With recordings of real people it put the right tune first for 8 of 16. It was sure enough to suggest five, and all five were right. It stayed quiet for eight tunes it had never heard, though one made-up melody did fool it. EmbeddingGemma 2, a 1.5 GB model, managed 4 of 16. It only works for tunes somebody has taught it. See the [report](../research/hum-to-find/REPORT.md).
