# Mind · 23 December 2026 · round 6 · Play my mix

**Lead, apply [round6/lead.patch](round6/lead.patch) and regenerate the project.** The patch changes only `MaiOrchestrator.swift` and two integration tests in `OrchestratorStateMachineTests.swift`. I applied it in the disposable build only. The new planner and its own tests are in the shared project. The older patches below are historical.

## What changes

The button, “play something”, “surprise me”, early skips and ordinary refills use one local selector. A heart, request, completion, named preference or direct recording neighbour supplies a reason for each choice. With no positive evidence Juju starts from a public theme, with a Danish option. The listener’s own repeated patterns can change the opening artist. There is no default assumption that evenings call for jazz. The existing song table, style families, pace, energy and local taste score help order the set. A surprise favors unfamiliar songs and recent releases among eligible choices.

A requested ending is tracked through the queue. The next few songs stay near that recording before personal choices take over. Early skips preserve an explicit list. Filters run before selection, with a rolling ten-song artist limit that includes the previous queue. An empty answer is inconclusive, and unresponsive providers can’t keep the caller waiting for cancellation. The optional library, journal and fitted taste reads share 420 ms. A usable local recording shortens the search window to 750 ms. Otherwise the window is 3.15 seconds. The first nonempty response leaves at most 380 ms for other replies.

`PersonalMix.Pick.reason` keeps the evidence and `discovery` says whether the recording was absent from the known set. `DJPlan.spokenIntro` carries the first reason. The patch drops the line if another song starts. Spotify uses declared music and public artist choices without profile fitting, recording analysis or service radio. Named styles, limits and cloud routing retain their own paths. The old model-generated plan, example artists, second-hop planning, time-of-day defaults and fallback seed selector are gone. The language model remains available for understanding other requests.

## What changed in 80 eight-song starts

| Measure | Open before | Open now | Held out before | Held out now |
| --- | ---: | ---: | ---: | ---: |
| Supported tracks for listeners with positive evidence | 88/240 | 240/240 | 78/240 | 240/240 |
| Cold choices on one of the frozen starter lists | 0/80 | 80/80 | 0/80 | 80/80 |
| First song by a known artist, positive histories | 25/30 | 30/30 | 25/30 | 30/30 |
| Prompt example artists | 90 | 0 | 100 | 0 |
| Repeated titles within a queue | 20 | 0 | 17 | 0 |
| Different listeners, mean overlap | 9.3% | 3.8% | 13.6% | 1.6% |
| Same listener, all pairs of days | 56.7% | 18.9% | 57.8% | 18.8% |
| Distinct openings in five starts | 1.2 | 4.9 | 1.1 | 4.6 |
| Unfamiliar recordings | 299 | 205 | 300 | 201 |
| Unfamiliar with support | 67 | 205 | 58 | 201 |

All 80 old daily plans used Apple's real model. The old local fallback supported 155/320 and 186/320. I found zero same-title stranger risks in Apple's daily sets, five in the fallback and zero in the replacement. These checks cannot identify unlabelled covers. With yesterday's actual selections added to exposure dates, the replacement repeated zero recording IDs in 64 adjacent pairs.

“Surprise me” brought 121 unfamiliar songs in 128 choices, all supported. All 32 hour tests went at least 60 minutes. After an early skip, support went from 31/308 to 280/280. After one requested recording, both methods opened nearby 16/16 times. Support through the hour rose from 111/294 to 312/312. The old method's second-hop neighbours can be quite reasonable even when they lack a direct link to the original recording. This is a conservative evidence test.

**Tradeoffs.** Daily novelty fell from 94% to 63%. The old fallback and immediate radio plans could be faster with cached data. A few negative-only starters were almost indistinguishable from the empty account. One live jazz queue stopped at six songs on an earlier pass. I would redo the transitions between soul and techno after a skip, and the Danish mix with Smokie in second place.

**Speed.** Apple's baseline had 2.12 seconds median and 2.68 seconds p90 with cached answers and first lookups. The replacement measured 18.5/23 ms offline. Sixteen live guest-service plans took 430/831 ms median/p90, at most 1.53 seconds overall and 422 ms after the first useful answer. These are Mac planning times. Playback, speech and phone startup are outside the measurement.

**Verification.** The patched iOS 27.2 simulator build passed 188 tests with zero failures across ten suites. It included the lead’s contemporaneous changes to mood, title and topic handling. I deleted my simulator. No physical device was used. A separate note-parsing fix after the lock left all 128 evaluated queues identical and the clean-copy replay confirmed them. See [the method and ten set reviews](round6/README.md), [open scores](round6/open.txt), [held-out scores](round6/blind.txt) and [the final source hashes](round6/files.tsv).

---

# Mind · 23 December 2026 · round 5

The lead needs [this exact patch](round5/lead.patch) for `MaiOrchestrator.swift` and `YouTubeMusicProvider.swift`. It connects the wider pools, raises the requested list size from 40 to 60 and accepts a short Christmas or familiar set when the only alternative would lose the subject. Without it, the old caller still fetches one list and can reject five perfectly good carols. Apply only the round 5 patch. The rest of the implementation and tests are in the project.

## What changes for a listener

- On the first song and every refill, an explicit recording fact outranks a release, a specialist or a playlist. The first song has a narrower margin for taste. “So What” stays available for modal jazz. Bebop searches now lean on Bud Powell and other specialists instead of the full career of Miles Davis.
- The ambient set opened with Stars of the Lid for the blues listener. The previous run picked Sigur Rós. The two original recordings with documented words or dialogue, Idealism’s “sweven” and Boards of Canada’s “Julie and Candy”, no longer pass the instrumental check. Artist habits cannot establish silence on every other track.
- Saib’s punctuation and the accents in noda yûki count together for spacing. Hearts keep their stored keys. A refill rotates unfamiliar names with performers who have more to offer. Across all rolling eights, Saib peaked at five before and three after. Noda yûki peaked at seven before and two after.
- A public request can draw from several related lists. The search for a quiet instrumental specialist is the same for everyone. One local selection uses crowd agreement, taste, dates, recent plays and the actual subject. This removes the old ten-place boost and the separate queue of well-known songs. Without a history, agreement and source order do the work.
- A plan with at least four accepted songs and three leads can return after two seconds while slow public lists finish. When evidence is still missing, it keeps the original deadline. Repeated reviews use one title-language cache per plan. A delayed or cancelled request never proves the set is exhausted.

## Evidence against 0.8.0

[Methods, scripts and limitations](round5/README.md) · [Per-set results](round5/results.tsv) · [Public judge report](../judge/RESULT-2.md)

Both planners used the same guest results, four synthetic listeners and the same five-page retry allowance. The test stops at the edge of the request. The lead’s transitions to another style do not count as extra songs here. A direct match below requires an exact artist and title join to a recording style in the editorial reference or Wikidata. It measures support for the named style. It cannot certify every modifier, actual enjoyment or an absence of vocals.

| Check | 0.8.0 | Revised |
| --- | ---: | ---: |
| Open requests, 30 tracks | 300/320 | 320/320 |
| Direct style match on song one | 151/320 | 170/320 |
| Direct style match in first eight | 681/2,556 | 740/2,560 |
| Direct style match at 9–30 | 1,256/6,885 | 1,842/7,040 |
| Published lists with different songs across listeners | 3/18 full groups | 20/20 full groups |
| Favorites in 80 public list sets | 44 | 84 |
| Beats listener’s favorites in 20 public lists | 0 | 2 |
| Same lead back to back in open sets | 209 | 12 |
| Fresh requests, 30 tracks | 76/80 | 80/80 |
| Fresh direct match on song one | 20/80 | 36/80 |
| Fresh direct match at 9–30 | 48/1,672 | 115/1,760 |
| Fresh lists with different songs across listeners | 0/4 full groups | 4/6 full groups |

Only 72 of 80 public list sets had 30 tracks before. All 80 do now. Two fresh lists, chill beats and late-night study, still have the same membership. The 12 adjacent repeats are within the string-quartet request, where movements may stay together.

The revised Christmas sets contained 41 distinct title and album pairs, all with a seasonal cue in the title or album. The “everyone knows” probe had 97 exact local recording joins in 120 slots, up from 80. The caller also accepts corroboration by different public lists. A person’s actual familiarity is unknown. The existing single-year rule can admit an adjacent year. Of 244 positions with an exact title and artist date join, 124 matched the year and 120 fell within one year. The remaining dates are unconfirmed by that check.

A second run on the same saved answers still filled all 504 sets. Of the 320 openers, 312 kept the same ID. The direct match count stayed at 170, while the later count changed from 1,842 to 1,844. The public lists still changed membership on all 20 requests.

**What got worse.** In the open sets, 33 unsupported openers gained direct support and 14 lost it. Favorite openers fell from 28 to 23, and from two to zero on fresh requests. The editorial reference alone covered 66 openers before and 63 after. Including release and catalogue evidence broadened coverage but also showed declines, from 234 to 224 openers and 1,174 to 1,127 opening-eight positions. The direct gain is mainly from the larger Wikidata source, which overlaps the ear’s inputs. The public examples informed the fixes. A fresh blind verdict is still needed.

**What can be said about later songs.** On 18 open requests for a single style without additional requirements, direct support rose from 194 to 347 of 1,584 later positions. Across all open requests, 947 previously unsupported positions gained direct style support and 386 lost it. Counting each request and recording only once gives 367 of 1,919 before and 531 of 1,952 after. Of the 7,040 revised positions, 5,198 still lack that direct match. The published judge totals do not identify its 352 earlier undecided positions. Their actual fit remains unknown. No private inputs were inspected.

## Waiting for music

The slowest original cases waited for a public list or a second wave after several unsuitable artists. Instrumental techno grew from 23 to 30 tracks. The 90s boom bap request grew from seven to 30. A [controlled replay](round5/fixed-delay.tsv) gave each artist 490 ms and each playlist 3.2 s. The median changed from 524 to 520 ms and p90 from 3,493 to 1,025 ms. Both supplied all eight tracks in 23 of 24 cases. The revised set still needed 3.35 seconds and returned seven on “metal but no screaming”, which depends on a specific list.

The [live guest check](round5/timing.tsv) used 18 open and six fresh requests, four times each, with each build going first twice. Across 96 openings per build, p90 changed from 1,301 to 881 ms and the slowest from 3,337 to 1,782 ms. The median rose from 14.5 to 15 ms. The service was often warm. Across the first two rounds alone, p90 got worse, from 445 to 1,150 ms. In round three the original ran first and reached 1,970 ms against 427 ms. Treat these as shared-service observations. The live test made 578 versus 555 calls with no HTTP failures, 12 versus ten cancellations and 92 versus 96 full openings. The timing ends when a plan is returned, before the player starts.

The final integration copy passed [212 selected simulator tests](round5/README.md#native-verification), including seven new checks. The disposable copy used the current project sources and only the lead patch above. No phone installation or audio test was performed.

## Archived first round

The following instructions applied to an earlier build. Its patches and temporary ear are obsolete.

The first page is [the design](DESIGN.md). A named style now has an admission test before ranking. A record with no direct match needs support from a relevant playlist or artist, and a confident contradiction still wins. Taste breaks close calls. A second pass reconnects stretches of the set to smooth the pace without moving the opener. It preserves artist spacing and the strength of the evidence. A direction carries through a skip or refill. A correction belongs to that style in this listening session.

### Integration

Apply [orchestrator.patch](orchestrator.patch) and [fixtures.patch](fixtures.patch) from the project root. Both were exercised in the lab. Only the lead should apply them to the shared files. The first patch keeps named sets out of radio and model fallbacks, uses the last queued song at the refill boundary, and remembers corrections until the session ends or private listening changes. The other gives the conversation mocks matching music. A catalogue containing only Kavinsky can no longer satisfy “play some jazz”. No edits needed in the bridge, music services or UI.

The app needs the ear's definitions of [the contract](../CONTRACT.swift). The lab used [a stand-in](TemporaryBook.swift.in) with names, aliases, an instrumental prior and no new song facts or artist lists. Only in a scratch build without those types, copy it to `Mai/Core/Songs/TemporaryBook.swift`. Remove that copy when the ear arrives. The object assigned to `DJContext.knowledge` must also conform to `SongEar` for the extra judgements and bounded learning to run. The app currently passes `RecordShop()`. Run the same tests again with that conformance and real book. Spotify recordings never go to song lookups, learning or the local model on this path.

Named sets no longer use the inverse suffix match that allowed rock artists into hard rock, random seed shuffling, a fixed lo-fi artist list in the shelf, fresh and discovery quotas or a second opener promotion. Ordinary automatic mixes and exact requests keep their own paths. An extra source can pass recordings to `MoodShelf.plan` as `suggestions`. It gets no automatic credit.

### Open set

Against 0.6.0, all 80 requests started a different track, up from 79. Median time fell from 3.006 to 1.256 seconds and p90 from 4.311 to 1.733. Average metadata calls per case fell from 5.97 to 3.52. All 296 HTTP requests in the final run hit the frozen cache, including 14 for the synthetic history.

- I marked 18 of 20 style openers plausible, one wrong and one uncertain, against 11, five and four before. Both hard rock requests moved from Queen’s “Bohemian Rhapsody” to AC/DC’s “Back In Black”. Bebop regressed from Charlie Parker to Miles Davis’s “Milestones”. The “Singularity” synthapella edit is uncertain for melodic techno.
- Five of six lo-fi prompts opened with J Dilla’s “Jay Dee 43 (Instrumental)”. The other was a follow-up that moved on to Nujabes’s “Summer Gypsy”. Featured credits fell from four to zero on those six openers. Five identical openers also show how little the stub can distinguish a change of energy.
- Adjacent primary artist repeats fell from six to zero across the first six songs. Filled slots fell from 469 to 465 of 480. The new planner filled all eight slots in 57 cases. Solo piano produced only one track. The crude title-stem counter reports one collision in O069 because it truncates two different titles at “Mayer -”.

These are builder checks. No audio, physical phone, live playback startup or blind grading was involved. “Plausible” means I would accept the artist and recording as an opener from the printed metadata alone. It doesn't establish the actual sound. [The 20 calls](style-audit.tsv) include two languages asking for the same hard rock set. Featured credits are only a warning sign. A dedicated playlist can still contain the wrong song and an artist can change style. Missing year, instrumentation and language data remain especially relevant.

### Reproduction

The scratch root is `/tmp/juju-lab-mind`. The app ran the silent use-case probe with its synthetic history, one worker and the open requests only. [probe.py](probe.py) prepares both lab targets. [freeze.py](freeze.py) in `.lab` serves loopback port 18796. In `record` mode it records the first successful JSON and delay per URL from the metadata-only guest on port 18766, with four requests at most. In `timed` mode it serves only recorded responses with their original delays. The baseline was captured during recording. The new comparison ran in timed mode. Timings cover submission of the final turn through completion of the app action. Searches include any setup turn. The baseline probe stored only five queued songs, so the common comparison is the first six including the opener.

The open input SHA-256 is `0087072e4ce1fdb022747ee354ebfd8a39471393c89d419c719175da8ddde1d1`. The 556 cached JSON files in `.lab/frozen`, concatenated in filename order, hash to `218ea2a9b8663704aad6ef04d03204a5bd3394b3bb390cae5820e3c695c1a3df`. The cache stays in scratch. Recompute the published counts with the files here and the open TSV.

```sh
cd research/dj/mind
python3 compare.py ../judge/open.tsv open-base.json open-new.json
```

[The refill experiment](refill.tsv) is separate. Run `zsh research/dj/mind/refill.zsh` in the lab. It runs the Swift agent twice per style on the Mac with neutral taste, instant frozen metadata and the entire first set in recent history, with no radio. The first sets filled 156 of 160 slots. Eighteen styles reached song eight. Eighteen refilled, filling 126 more slots. No adjacent artist repeats or duplicate base titles occurred within or between sets. Hard rock went from Bon Jovi at eight to Guns N’ Roses at nine. Southern rock and old-school bluegrass ran out after six. Fourteen distinct search misses summed over seven cases were treated as empty because the cache lacked some rotated artists. The live player’s handoff remains unmeasured.

The simulator passed 131 selected tests, including the silent app probe and ten new tests. They cover voice overrides, named song routing, different listeners, bans and cooldowns, corrections, early skips, refill boundaries, suggestions, Spotify and sequencing. The [planning measurements](planning.tsv) are simulator milliseconds for existing automatic, direct and discovery scenarios. One of nine medians exceeded the 5% threshold in that comparison, with a 6.19% increase on adversarial discovery. On the [consecutive rerun](planning-repeat.tsv) it was 1.83%, while heavy autonomous planning rose 15.31% and realistic discovery rose 7.30%. Each scenario has 15 to 30 samples per build. The host was busy and the slow scenarios changed. The 5% phone budget is unverified. The lead’s concurrent model timeout changed one patch offset. Both patches apply cleanly to the shared source. The lab test binary predates that unrelated change.
