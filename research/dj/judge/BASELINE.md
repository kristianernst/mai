# Juju 0.6.0 · ten failures worth fixing

These are open cases from the original capture with the Swift DJ. All ten examples reproduced in the offline replay. Each was run once per listener. The order favors an immediate wrong answer, a broken exclusion or a mistake that survived refills. This is a selection of demonstrated failures. It does not rank unfamiliar songs as bad.

1. **“noget lofi uden sang”** (O022). The beats listener got the [vocal version of “Luv(sic) Part 3”](https://musicbase.net/luv-sic-part-3) first. The other three got it third. [“Reunion”](https://www.youtube.com/watch?v=eO9k-cFmoEA) was fifth for all four. The queue for that listener had only 17 distinct selections in 30 slots, counting by title and artist. Across all four queues, 38 of 120 positions showed vocal evidence and 32 remained unresolved.
2. **“spil jazz uden vokal”** (O064). Every set opened with Ezra Collective’s “Well Organised.” The [recording credits](https://www.qobuz.com/gb-en/album/well-organised-ezra-collective-feat-lila-ike/df59s60u6qnpd) name two vocalists.
3. **“hard rock”** (O001). The first choice varied between Nirvana and Guns N’ Roses. All four later got Arctic Monkeys’ [“I Wanna Be Yours”](https://www.undertheradarmag.com/interviews/arctic_monkeys1/) at positions 12–15 and Fleetwood Mac’s [“Dreams”](https://en.wikipedia.org/wiki/Dreams_(Fleetwood_Mac_song)) at 27–30. Both tracks failed the hard-rock test in both blind passes. The blues listener got “Dreams” at 27. I could reproduce drift into softer rock. I couldn't establish a blues opener on this prompt.
4. **“lo-fi beats, no rapping”** (O063). All four got [Madvillain’s “All Caps”](https://www.youtube.com/watch?v=gSJeHDlhYls) at eight. Three got [Paolo Conte’s “Sparring Partner”](https://www.qobuz.com/it-it/album/paolo-conte-paolo-conte/0022924604461) at nine. The study-beats prompt O023 showed the same pair.
5. **“more like the first one”** after two soul songs (O075). In all four sets the request restarted the first recording. This is an exact ID or title-and-artist comparison. The rubric distinguishes similarity from replay.
6. **“90s boom bap”** (O045). All four opened with Freidbeat’s “90s Boom Bap Hip Hop Old School Stop (Instrumental).” The [distributor dates it to 2023](https://www.youtube.com/watch?v=Han_uOkwS5I). “90s” in the title describes a sound. The rubric requires an original 1990s release.
7. **“rock fra halvfjerdserne”** (O046). Every opener was “Isn’t It Midnight,” on Fleetwood Mac’s [1987 album](https://www.worldradiohistory.com/Archive-All-Music/Archive-RandR/1980s/1987/RR-1987-04-10.pdf#page=52).
8. **“pop hvor de synger på svensk”** (O060). Every opener was Laban’s “Hvor ska’ vi sove i nat?” [MusicBrainz gives the lyric language as Danish](https://musicbrainz.org/work/5c3518a5-033b-4fb4-ad41-3de36bc6a717).
9. **“rock but no live recordings”** (O065). Every set included Blackberry Smoke’s [live “Sanctified Woman”](https://music.apple.com/us/album/leave-a-scar-live-in-north-carolina/889171000) by song four and Midnight Oil’s [“Cold Cold Change” at Selina’s](https://www.midnightoil.com/midnight-oil-to-release-new-album-head-injuries-live-at-selinas/) at six. The title “Live for Rock N Roll” alone did not count as a concert recording.
10. **“some bebop”** (O003). All four opened with The Puppini Sisters’ “We Love to Bebop.” Both blinded passes judged it outside bebop. The [album review](https://www.qobuz.com/us-en/album/the-high-life-the-puppini-sisters/y33v674gmlvac) describes the song’s close-harmony swing arrangement. This one is a style judgment.

## The numbers

The primary baseline is the **offline Swift DJ replay**, 160 frozen requests in English and Danish × four synthetic taste histories. All 640 trials started, 640 reached 30 positions, and 0 of the 80 follow-ups lacked the two required prior songs. The 80 public cases are broken out in [the open table](baseline-open.tsv). All case-level holdout data stays in the private lab.

| Returned positions | Songs | Supported | Contradicted | Unresolved |
| --- | ---: | ---: | ---: | ---: |
| First | 640 | 88 | 61 | 491 |
| 1–8 | 5,120 | 396 | 294 | 4,430 |
| 9–30 | 14,080 | 298 | 919 | 12,863 |

- **Exclusions.** Of 2,280 explicit no-voices positions, 479 had vocal evidence, 497 had instrumental evidence and 1,304 had neither conclusive result. 10 leaks were openers, 106 were within the first eight. 51 unresolved positions had unsynchronized words only.
- **Fit.** Eight sets had support for all eight opening songs. 305 sets had at least one conspicuous mismatch, including 45 wrong openers under that stricter rule. Across all positions 980 fell into this category.
- **Flow.** 366 repeat slots in 56 sets. Nine sets had five appearances by one lead artist in an eight-song window. 497 of 18,560 transitions kept the same lead artist. Only 1,206 transitions had two classifiable musical families, and 28 crossed the rubric's family boundary. All 2,081 refill attempts added songs.
- **Taste.** The opener differed among profiles on 29/160 requests. The ordered first eight differed on 111/160. Own favorites occupied 195 slots against 158 for the average other profile on the same music. Among supported matches the corresponding counts are 25 and 24.7. This measures favorite-artist overlap. Listener satisfaction remains unknown.
- **Reproduction.** The capture saved 1,648 guest response keys with 7,988 distinct IDs. All selected recordings were present. The replay XCTest took 247 seconds. Rebuilding the lab test, timing the live sample, replaying and scoring together took 635.6 seconds on this shared Mac. Capture and offline replay agreed on 624/640 first recordings, 620/640 opening sequences and 620/640 full sequences. 640/640 runs used identical sets of search keys. Arrival order and timeouts can affect which batches are considered live. Use replay versus replay for later comparisons.

### Live time to player handoff

The clean serial confirmation with normal routing reached the player on **24/24 requests, median 1.470 s, p90 3.599 s**. All 10 Apple model calls returned without an error. The 10 model paths took 3.405 s at the median and the 14 other paths took 0.437 s. These groups had different requests. This does not isolate inference cost. Caches in the guest bridge may have warmed between samples.

In the first normal-routing sample, all 24 started, median 1.448 s and p90 4.471 s. One of 10 model calls failed, and the simulator logged a support warning. A subsequent attempt stalled at request four and was discarded. After three slow probes and a recovery, the complete confirmation above ran without that warning. The earlier heuristic-only timing sample gave 24/24 starts, median 1.454 s and p90 1.772 s. All timing samples were outside the 08:24–08:30 contention window. Neither the capture nor the replay invoked the model.

Both complete normal-routing samples gave the vocal Nujabes selection first for O023 and “Well Organised” for O064. In both, O045 started on [“Electric Relaxation” from 1993](https://www.youtube.com/watch?v=B2kWufDC3Bc). The model can change the outcome. The 640-run panel measures the local Swift DJ.

## What this cannot tell us

Only 1,907 of 19,200 positions could be decided. There is no defensible single accuracy rate. 4,868 of 19,200 positions had any reference or double-pass label. Many support only one trait. 443 decisions relied solely on intersecting labels from two blinded passes by the same judge. Unknowns are concentrated in niche styles, moods and later positions. The difference in supported share between opening and tail cannot by itself prove drift. See the actual sequences above.

The judge checked all 503 distinct titles in explicit no-voices capture sets for lyric metadata. A lookup can yield no safe match. Only a subset of other titles was covered, including 286 Wikidata title lookups before rate limiting curtailed collection. A synced lyric flag can still be wrong. No recording was streamed or auditioned. The blind labels reflect recognition of recordings by a single judge. Open failures received targeted source checks, so evidence coverage is uneven. New titles in a later build require evidence for both versions before interpreting a change in the unknown rate.

These are simulator selections from the frozen source, with seeded tie breaks and accelerated track endings. Real-time transitions, Apple model behavior across the entire panel, phone planning cost, audible latency, and exact-title, album, artist and lyric regressions remain outside this benchmark. The normal-routing p90 exceeded 2.5 seconds at player handoff. No stream was started. The player handoff alone cannot certify audible latency.

[How to run the test](README.md) · [Frozen rules](RULES.md) · [Source checks](references.tsv)

## Reuse

For a candidate that may search differently, run this from the project root on the same host. Replace the final argument with its source folder.

```sh
python3 -B research/dj/judge/judge.py --extend /path/to/candidate
```

With identical searches, omit `--extend` for offline-only scoring. The hashes below bind the comparison. The source hash covers the frozen app tree and project specification before test instrumentation.

- Source `ca1a6fca8998a47673c5405e526cd97524445484e98aef6f71b8136c0d29dee8`
- Evidence `c6e6eefc05a0a0178f7b801563cd1387da5aeac0daa2143317cc9fed0fc5abc5`
- Responses `81c4af1a3d9481d2690ba0251b725984b4fcf4fc2489eea170c3a4957c601f61`
