# Dreaming · 23 December 2026

**Use dreams for “What Juju noticed” and an optional mix. Keep the current ranking.** On day four the listener who only requests lo-fi gets “You asked for lo-fi on 4 evenings.” They can see the dates, correct it or forget it. Letting a queue run never adds choice days.

## Wiring for the lead

Use the single `RecallAsk` from `Mai/Core/Recall/RecallAsk.swift`. The lead owns the journal, switch, key, background task, voice, mix resolver and Profile. Regenerate the project with XcodeGen so it includes the new `DreamTopics.swift` and `DreamAskTests.swift` files. `DreamTopic.isOffLimits` is now a real check for typed requests. The engine checks it again on replay. The lead's same-day recount on `invalidate()` is preserved.

**One call-site change in `Mai/Services/Agent/DreamKeeper.swift`, inside `count`.** The current `replay` call already receives bans and corrections. Pass the same two values for the separate ask stream. Without these arguments, only typed note rules, exclusions and the catalogue filter protect asks. The defaults keep the existing call compiling.

```diff
-                                            enabled: true, isPrivate: false, notes: given.notes, plays: plays, asks: given.asks), privacy: privacy)
+                                            enabled: true, isPrivate: false, notes: given.notes, plays: plays, asks: given.asks,
+                                            banned: given.banned, corrections: given.corrections), privacy: privacy)
```

- In `noteAsk()` use the typed topic only after a deliberate request leads to three minutes of audible music. Use the actual request time, including across midnight. Keep the same gates as plays at collection, completion and publication. Ignore private sessions, disabled history, temporary storage, automatic refills, dream playback and Spotify. An ask has no provider or transcript, so its origin cannot be checked later. Never supply arbitrary words as a style or artist field.
- Fetch journal rows, hearts and asks on one serial turn with retention enforced. Use newest-first plays, the current heart state, typed notes oldest first and unambiguous context matches. Let cancelled or failed reads abort. An ask insertion must advance the source revision. `DreamJournal.replay` uses the app's local song facts. Leave `approved` empty for ordinary use. The artist lookup runs automatically.
- Use one serial owner and one cancellable computation off the main actor. Gate by `isDue`, enabled, private state, idle playback, consent, key access and revision. [Apple's background scheduling guide](https://developer.apple.com/documentation/UIKit/using-background-tasks-to-update-your-app) covers registering the processing task at launch. Request external power, no network and the next local night. Let expiration cancel the same worker. Catch up on idle foregrounding. Never play or speak from the background task.
- `dreaming` returns an unpublished copy. Call `publish` with the captured original, live revision and a synchronous atomic writer for the complete book. Keep the revision durable across launches. Never replace unreadable data with an empty book. Keep the random CryptoKit key separately in a non-syncing device-only Keychain item. Fail closed if exclusions exist and the key is unavailable or changed. Call `expire` on open and retention changes. Skip dates in the future.
- Show `night(at:calendar:)?.memories` in place of inferred `TasteInsight` rows. Keep original notes, blocks and corrections. Display the sentence, first and last supporting dates and distinct day count. `evidence.askedDays` is optional for older snapshots. Show `earlierDays` for cooling and the heart date for rediscovery. Save `takeMorning` before speaking. Resolve `mix` only on demand and recheck all current limits and bans. Do not send derived memories or raw evidence to cloud planning.
- On a source edit, cancel and advance the revision before suspending. Invalidate both generations, drop visible reasons, queued speech and mix caches, and durably delete affected source rows, including asks. Use `forget` for a subject, with its typed canonical topic. A keyed exclusion prevents relearning it from a later import. Keep exact subject erasure and rollback separate. `undo` restores the previous night once, without re-announcing it. A full history reset also removes the key and derived data. Protect backups and keep ordinary deletion from repopulating the journal via imports.

## What counts

`DreamNote.current` projects the latest unexpired row per subject. Ties follow original insertion order. No input note is rewritten or saved into the book. Direct preferences suppress corresponding guesses. Blocks and corrections remove supporting evidence. The engine works offline with values and local catalogue tables. It never uses a language model to form memories.

A current heart made during a play or a named request with at least 90% audible completion counts. An early skip is under 28 seconds. A qualified ask is a separate choice. Same-day choices, hearts and asks for a topic count once, including in each matching setting. “Asked for” requires an ask on **every** day cited in that setting. Mixed evidence uses “picked”. No individual request or skip changes an explicit note.

- Four different local dates inside 14 days are required, with support inside four days. One later skip silences a suggestion. Three subsequent skip days can make a cooling row, never spoken or played. **Two newer choice days in the same setting without the topic now retire a suggestion.** Quiet days and choices in other settings do not count as contradictions.
- A setting must cover at least three quarters of the topic's choices and at least half the active days there. Evening begins at 19 local. Weekend mornings run from 06 to noon. Headphones and movement require an actual observation. Recounting uses the supplied calendar. Unscoped sounds need two thirds of active days.
- Requests rank first by days asked, then support, recency and stable key. Collapse aliases through `StyleBook` and suppress a parent whenever a more specific eligible descendant exists. A forgotten or blocked parent also suppresses descendants. Inferred pop or rock needs at least twice its usual share in a particular setting. A direct request still counts.
- At most six memories, three mix threads and one positive morning observation per seven days. The last announced topic is stored as a keyed digest so a rolling evidence window cannot repeatedly introduce the same thing. Invalidation clears the digest. The current and previous snapshots have no journal rows, words or plaintext exclusions.
- Named **artists** require the exact folded recording in `SongLibrary` or an artist in `StyleBook`, `Crate` or `CatalogueEar`. The engine uses the same checked memory-mapped row format and edition as the app, without a network or similarity lookup. Artist recognition alone never authorizes quoting a title. The optional exact `DreamCredit` path can still rediscover a reviewed recording after four choice days, a current heart and over 21 days since both the heart and latest play. A complete album needs verified numbering and uninterrupted completion in a single session on four days. No release index was added.
- Requests must be a known style, reviewed artist or one of four sound categories. Reject gospel, spiritual jazz, new age, choral, Christmas, political hip hop, children's music, lullabies and their descendants, including aliases. Any such association in the artist's seed, crate or catalogue styles disqualifies the artist. Recording styles are checked too. This deliberately loses some otherwise eligible songs by artists who also made those records. Wistful, dark, tense, sad and unrecognized feeling labels stay out. The only output is about the music. No text analysis of a listener, inferred emotions or family circumstances. A local catalogue cannot guarantee every cultural association is tagged.


## Coverage on the bundled music

`RealStudy.swift` reads all 29,057 `SongLibrary.bin` rows, with 21,385 carrying a genre. The three most common pace levels are 0.24, 0.50 and 0.76, accounting for 3,093, 6,563 and 2,892 of the 12,725 scored songs. Energy has the same three clusters, with 1,258, 5,860 and 5,431 of 12,722. The thresholds keep a middle band around 0.50 and agree with the app's pace vocabulary. Require finite values in [0, 1] from a recording or listener. Artist estimates never determine sound.

| Description | Rule | Rows before checks | Usable on replay |
|---|---|---:|---:|
| Slow | Pace ≤ 0.35 | 3,143 | 826 |
| Upbeat | Pace and energy both ≥ 0.65 | 2,783 | 1,564 |
| Calm | Energy ≤ 0.35 and pace ≤ 0.50, or explicit calm | 1,280 | 475 |
| Fun | Playful or fun label | 2,724 | 2,584 |
| Any sound | Distinct recordings | 8,038 | 4,254 |

Explicit matching labels also qualify at weight 0.6–1. Only 94 raw rows explicitly say calm. None say upbeat. Descriptions can overlap. The replay column feeds the table's folded credits back through the app lookup, with no listener blocks or corrections. Some titles normalize a second time. In all, 21,885 rows qualify for an artist, 15,870 for a style and 4,254 for a sound, compared with the lead's original 1,741 sounds. Eligible style examples include 279 of 402 soul and 551 of 1,148 metal recordings. Catalogue coverage measures what can supply evidence. It does not establish a preference.

## Six listeners using real recordings

The listeners and histories are synthetic. Six fixed seeds (27001–27006) draw songs from the two bundled tables. Each day has 18 plays, including an early skip on alternate days, with one additional children's recording for the family. The active listeners ask on six of seven days, or four of seven for adult jazz. Named completions and hearts are mixed with many passive plays. The lo-fi listener never picks a named track or hearts one. The passive listener makes just six requests. The hearts listener never asks. The family tries a children's request each day before the journal privacy gate.

The main table has no lo-fi or children's genre rows. The study draws 238 lo-fi and 12 children's recording keys from `SongEar.bin`. It checks that all 12 children's recordings are excluded, including songs with other styles. It also checks the distinction between an exact match for Ace's “How Long”, an unknown Ace song, a known artist on an unfamiliar song and a restricted artist.

Score one visible memory per topic per night against the profile's predetermined preference. True requires the intended current topic. Stale means the old one after a switch. Dull is incidental pop or rock. Other counts unsupported claims, even if the underlying sentence is factually accurate. First is the day of the first memory, which was also the first true memory in every case below. Counts are cumulative. Blank nights count as silence.

| Listener | First | True at 30 / 60 / 90 days | Stale at 90 | Dull | Other | First morning |
|---|---:|---:|---:|---:|---:|---|
| Soul, then folk on day 46 | 5 | 18 / 31 / 55 | 1 | 0 | 0 | You asked for soul on 5 evenings. |
| Metal, then country on day 61 | 4 | 20 / 45 / 49 | 2 | 0 | 0 | You asked for metal on 4 evenings. |
| Only asks for lo-fi | 4 | 27 / 57 / 87 | 0 | 0 | 0 | You asked for lo-fi on 4 evenings. |
| Jazz and children's songs | 7 | 11 / 18 / 35 | 0 | 0 | 2 | You asked for jazz on 4 evenings. |
| Mostly lets it run | — | 0 / 0 / 0 | 0 | 0 | 0 | None |
| Hearts for metal only | 22 | 7 / 20 / 29 | 0 | 0 | 0 | You picked metal on 6 evenings. |

The four regular requesters have a true memory by day seven. All six profiles combined yield 255 true, three stale, no dull and two other claims in 260 observations. The extras were a “fun songs” association from playful jazz on nights 21 and 31. One skip can silence a whole style, even after an explicit request. This conservative rule costs coverage. The hearts-only listener waited 22 days. The passive listener had 1,569 unattended plays and no memory. Neither extra was announced. Nothing about children reached output.

These are development profiles. They exposed six incidental pop or rock claims and weekly re-introductions of the same memory when the evidence window rolled. Those findings motivated the contrast check for broad styles and the digest for repeat announcements. When at least one habit has four days of requests, morning selection now favors those habits exclusively. The profile counts above use the final rules. They do not measure real listener satisfaction.

**Fresh song selections.** After freezing the rules I drew four more starting seeds (148368, 159435, 130209, 156183), each applied to all six profiles. All 16 regular requesters got a true first memory on days 4–7. All four passive listeners stayed blank. The four hearts-only listeners first saw metal on days 11, 4, 74 and 7. Across the 24 runs there were 984 true claims and 12 stale ones, with zero dull or unrelated claims. These use the same scripted requests and changes as above. Only the song selections are new, so this tests sensitivity to recordings. It leaves the range of human listening habits untested. See [the full output](runs/catalogue.txt).


## What informed it

- [Anthropic Dreams](https://platform.claude.com/docs/en/managed-agents/dreams) keeps the input separate from the proposed result. We keep one rollback generation. [The components of agent memory](https://www.anthropic.com/research/components-of-agent-memory) makes the case for checking against first-hand records and keeping the visible layer small. Here those records are the listener's chosen journal, never transcripts.
- [Kuber Mehta's public description of scheduling](https://kuber.studio/blog/AI/Claude-Codes-Entire-Source-Code-Got-Leaked-via-a-Sourcemap-in-npm-Lets-Talk-About-it) describes a time gate, a session gate and one writer. We use a local calendar day, a new revision and one owner. Five sessions could all be one party. No leaked implementation or prompts were used.
- [Useful Memories Become Faulty When Continuously Updated by LLMs](https://arxiv.org/html/2605.12978v2) reports degradation from repeated abstraction on other tasks. It motivated a music-specific comparison. The production engine recounts choices and formats facts directly.
- [OpenClaw's earlier design](https://github.com/openclaw/openclaw/blob/v2026.12.15/docs/concepts/dreaming.md) separated generated reports from searchable source material. [Its current docs](https://github.com/openclaw/docs/blob/main/docs/concepts/memory.md#existing-dreaming-data) describe removal. Skip phases, a diary of guesses and any feedback of generated text.
- [Mem0](https://docs.mem0.ai/platform/features/dream) separates duplicate handling, supersession and synthesis. Use a projection over the original notes and require separate listening days for inference. Its threshold of 20 memories is specific to its product.
- [Maximem](https://www.maximem.ai/blog/agent-memory-consolidation) emphasizes erasure across every layer. The engine drops both snapshots, mix and morning line together. A device-keyed exclusion can survive a journal reimport without storing the subject in that exclusion.

## Replay of the original comparison

Seeds 18146, 23674, 30682 and 42655 were originally hidden after development on 11 and 29. They are now a regression test. The Apple model arm reuses saved outputs from the original 360 calls. The new version recounts the same choice logs from scratch. No model is called on catalogue tracks. See [the replay output](runs/recency.txt).

Each day has a daytime headphone slot and an evening slot, shuffled music labels, 9–25% noise, a two-day guest takeover, a three-day holiday, an evening habit that changes then stops and restarts, repeated and contrary techno instructions and a permanent forget. The listener's intended preferences are hidden from every arm. The engine sees choices only. The comparison uses Apple's local Foundation Models with greedy structured generation, a fresh session per night, yesterday's short summary and today's changes. All 360 held-out model calls returned. One development update failed and kept yesterday's state. No personal data or provider content entered this comparison.

Each row is cumulative across four listeners. Count each claimed sound in each slot each night. A general claim applies to both. False includes stale, a previous preference for that slot. A return is a forgotten sound present in the summary even if the final picker filters it. Lost counts nights the active explicit rule differed. The benchmark scores the meaning of that instruction. XCTest separately checks the original words. No dream makes no claims and keeps the original instructions. Score tomorrow's first pick against the hidden preference on days when one exists. On day 90 there is no day 91 target.

| Days | Method | True | False | Stale | Returned | Lost | Next pick |
|---|---|---:|---:|---:|---:|---:|---:|
| 30 | No dream | 0 | 0 | 0 | 0 | 0 | 112/240 |
| 30 | Counted | 177 | 11 | 11 | 0 | 0 | 189/240 |
| 30 | Rewritten | 195 | 45 | 6 | 0 | 0 | 189/240 |
| 60 | No dream | 0 | 0 | 0 | 0 | 0 | 206/431 |
| 60 | Counted | 338 | 29 | 29 | 0 | 0 | 348/431 |
| 60 | Rewritten | 337 | 143 | 50 | 0 | 0 | 328/431 |
| 90 | No dream | 0 | 0 | 0 | 0 | 0 | 319/663 |
| 90 | Counted | 555 | 29 | 29 | 0 | 0 | 552/663 |
| 90 | Rewritten | 545 | 175 | 69 | 12 | 0 | 526/663 |

The toy picker scores four sounds by exponentially decayed choices over 14 days (five-day time constant). It adds 0.35 times the total weight for a matching claim. All arms exclude the erased sound from picks. The model's reported category is its claim even when it reports little support. Rewriting had no separate tombstone store. The comparison tests whole designs and does not isolate a causal effect of the model.

**Staleness.** The previous rule made 49 stale claims in 635 (7.72%). The new rule makes 29 in 584 (4.97%). It drops 20 stale claims, one other error and 30 true claims. With the toy unscoped picker this costs 22 correct picks. Time-specific recency alone still wins, with 220/240, 397/431 and 622/663, versus 217, 394 and 619 with the dream bonus. Most of the gain is from using context. These four correlated histories cannot measure the live ranker.

Day 90 books have two memories each and take 660–663 bytes as JSON, including undo, a mention digest and an exclusion. The largest observed book in this run was 1,050 bytes. Rewritten state took 32–34 bytes at day 90 with no evidence or undo. No dream adds no storage. Exclusions grow with distinct forgets. Notes, journal, the key and host overhead are separate.

## Checks and reproduction

23 XCTest cases passed on the Mac. The lab-only Swift package copies production engine files, real parsing, styles, ban matching and the app declarations used by these tests. It omits unrelated player, live sensor and agent methods. The standalone census checks the actual bundled tables. Tests cover each of six interruption checkpoints, competing and failed writes, key replacement, expiry, undo, privacy, same-day recount, aliases, parent styles, repeated mornings, mixed evidence, numeric limits and deliberate versus passive playback.

**iOS 27.2 simulator.** The app and test targets built together. Xcode's result bundle reports 32 passed, zero failed, zero skipped. These were the 23 tests in `DreamAskTests`, `DreamEngineTests` and `DreamJournalTests` plus all nine of the lead's `NightTests`. The T3 panel could not see the disposable simulator. The project test runner could, and the simulator was removed after testing. No physical phone, actual overnight scheduling, UI or live provider was exercised. The lead's two extra filter arguments above still need to be connected. Engine tests exercise those inputs directly.

Run the same selection in the lab after XcodeGen, using your test simulator's ID.

~~~sh
taskpolicy -b nice -n 20 xcodebuild -jobs 4 -project Mai.xcodeproj -scheme Mai -configuration Debug \
  -destination "id=$device" -derivedDataPath /tmp/juju-lab-dreams/DerivedData -parallel-testing-enabled NO \
  -only-testing:MaiTests/DreamAskTests -only-testing:MaiTests/DreamJournalTests \
  -only-testing:MaiTests/DreamEngineTests -only-testing:MaiTests/NightTests test
~~~

Seven optimized engine passes per row count ran at background priority on the shared Apple Silicon Mac. Each case had 50 synthetic plays per day, one typed request per day, one current heart per ten recordings and a keyed exclusion. Times exclude reading journal rows, the catalogue adapter, saving and UI. Real task cancellation during gathering was measured through receipt of `CancellationError`. Peak growth is the change in Darwin process high-water RSS after building the fixture.

| Plays | Asks | Median | Slowest | Process peak | Peak growth | Cancel |
|---:|---:|---:|---:|---:|---:|---:|
| 700 | 14 | 190 ms | 412 ms | 9,240,576 B | 1,343,488 B | 13.42 ms |
| 4,500 | 90 | 424 ms | 612 ms | 10,059,776 B | 1,277,952 B | 1.53 ms |
| 18,250 | 365 | 1,520 ms | 1,905 ms | 13,336,576 B | 1,359,872 B | 0.15 ms |

All cancellation observations were below one second. Host contention varies substantially. These timings do not predict phone performance. Check cancellation through the host reads and writer, phone energy use, locked-device access, recovery from interrupted writes and a real background wake before rollout.

Run in zsh from the refreshed lab root. Keep the two binary resources beside the standalone executable. Run each compilation after the Mac package copies are complete.

~~~sh
research/dreaming/check-mac.sh
mkdir -p round2
for name in SongLibrary SongEar; do ln -sf "$PWD/Mai/Resources/Songs/$name.bin" round2/; done
core=(Mac/Sources/Mai/*.swift)
taskpolicy -b nice -n 20 swiftc -swift-version 6 -O -whole-module-optimization "${core[@]}" research/dreaming/RealStudy.swift -o round2/real
taskpolicy -b nice -n 20 round2/real 27001 148368 159435 130209 156183
taskpolicy -b nice -n 20 swiftc -swift-version 6 -O -whole-module-optimization "${core[@]}" research/dreaming/{Fixture,Study}.swift -o round2/study
taskpolicy -b nice -n 20 round2/study 18146 23674 30682 42655
taskpolicy -b nice -n 20 swiftc -swift-version 6 -O -whole-module-optimization "${core[@]}" research/dreaming/Cost.swift -o round2/cost
for days in 14 90 365; do taskpolicy -b nice -n 20 round2/cost "$days" --hearts; done
~~~

For a new model run use an idle Mac with Apple's model already available. `Rewrite.swift` stops if the game process is present. Use separate files for reruns. Each of the 90 calls needs the previous answer. This is intentionally longer than a minute. Model versions and availability can change the outcome.

```sh
nice -n 20 swiftc -swift-version 6 research/dreaming/{Fixture,Rewrite}.swift -o rewrite
taskpolicy -b nice -n 20 ./rewrite 18146 > rerun-18146.jsonl
```

For half the scope I would keep requests, style and sound counts, corrections, evidence, undo, exclusions and the weekly sentence. Drop release tracking, named rediscovery and cooling first. Keep the existing ranker.
