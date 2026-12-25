# Choosing songs with the real book

A singer can qualify on a known artist credit. An artist’s other styles can no longer disqualify an editorial filing. A recording-level contradiction still wins. Typical traits move a song up or down. Defining traits and explicit requests can rule it out.

Juju tries another set of artists when the first searches are sparse. If there are still too few acts, it can play a third song by one, with a different artist in between. “Never the same artist twice” disables that fallback. A refill looks for two new names, then goes deeper into artists who supplied good songs. The extra names in Crate are hand filings, independent of anyone’s Spotify catalogue.

## What changed

| Test | Full first set before | After | Full first refill before | After |
| --- | ---: | ---: | ---: | ---: |
| Guest catalogue, 367 styles | 302 | 367 | 239 | 367 |
| Names alone, 367 styles | 9 | 367 | 179 | 367 |
| Spoken variations, 11 requests | 4 | 11 | 3 | 11 |

All 367 canonical style requests parsed. Across each pair of sets the checks found no adjacent lead artist repeats and no duplicate base titles. Solo piano went from five songs and four on refill to eight and eight. Southern rock held eight and went from five to eight on refill. Old-school bluegrass went from five and four to eight and eight. Bebop already reached eight and eight here. The voice regression test checks that a typically instrumental style can still admit a sung song. The names-only test started with an empty player, which previously tried only three artist searches at a maximum of two songs each. Synthwave and hard rock went from six songs to eight and lo-fi from zero to eight.

[All 367 styles](survey.tsv) and [11 spoken variations](followups.tsv) show how many passed, why candidates failed and which recordings opened the set, closed it and began the refill. The comparison starts at the initial join of mind and ear. The judge’s blind comparison against 0.6.0 is separate.

The survey froze 2,429 guest searches. It used the real Swift planner, bundled song files, local RecordShop, YouTube Music DTOs and guest catalogue searches. For each canonical style it also parsed “play some …” independently. The 11 variations used the actual parse to choose songs. The first set became the next call’s recent history. In the artist-only comparison, the same search hits carried a Spotify provider tag. Playlists, song facts, learning and the ear were unavailable. No Spotify account or Spotify results were used.

Rejection columns count checks during initial planning. Retrying a sparse request can check the same candidate twice. “Style conflict” means the book contradicted the requested style. “Weak style evidence” means no source backed it strongly enough. “Format or seasonal” combines snippets, spam, unofficial versions and unrequested Christmas tracks. Deduplication, cooldown, sequencing and the artist cap are separate. A full set measures supply. For example, solo piano now rejects titles advertising a concerto or ensemble, but catalogue credits alone cannot guarantee an unaccompanied performance. It cannot certify every song’s genre or the singer on an uncredited recording.

## Session rules

The orchestrator owns the rules across requests, queue changes, refills and skips. They end on session reset or “clear the limits”. Opposite requests such as “any length”, “artists can repeat” and “any language” can individually lift restrictions. History deletion and private-mode changes forget the recent plays used by these rules.

- “Only women” uses known lead singers. Live versions require a live edition label. No remixes, covers or remasters skips marked versions. Unmarked covers can pass. The Christmas filter checks the title and album.
- Duration, Danish and non-explicit requests require a known duration, a Danish language fact and a provider-supplied false explicit badge respectively. Missing facts fail the corresponding rule. A provider badge cannot guarantee safe lyrics. Spotify offers no Danish language evidence here.
- Familiarity is limited to recent plays and likes that Juju can see. It cannot establish everything someone has ever heard. Excluding a recording applies to other IDs of that song by the same lead artist.

## Integration

Apply [orchestrator.patch](orchestrator.patch), [provider.patch](provider.patch) and [bridge.patch](bridge.patch) from the project root. [contract.patch](contract.patch) mirrors the source change in the reference contract. Regenerate the project so the target includes ListeningLimits.swift. Changes to the lead’s files are only in these patches. The approved optional isExplicit field is already in Track. Apply both provider and bridge changes together so a clean-only request can find eligible recordings.

The patched simulator build passed 162 tests in 14 focused suites. The tests include real artist-only estimates, silent Spotify evidence, a stalled playlist, duration plus clean labels through nine skips, session changes and a named song exclusion. The bridge passed 14 tests covering the badge, playlist and mood paths. No physical phone, Apple language model or signed-in Spotify call was needed for the survey.

On this shared Mac, optimized planning against frozen guest data measured 10.5 ms median and 30.6 ms at the 90th percentile before and 8.4 ms median and 15.0 ms at the 90th percentile after. The artist-only path took longer at the median, from 8.4 ms to 10.2 ms, while its 90th percentile fell from 50.9 ms to 16.6 ms. That path now searches beyond its first three artists. The local timing starts after parsing and ends when the first set returns. The shared Mac was under variable load. I could not verify the phone’s 5% planning budget.

[Twenty request texts](live.tsv) against a new guest bridge returned eight songs 20/20 times at 1.45 s median and 2.45 s at the 90th percentile. Repeating them immediately returned eight 20/20 times at 0.01 s median and 0.88 s at the 90th percentile. These are elapsed times through the planner and local bridge, excluding playback. A separate unoptimized cold run measured 1.87 s median and 3.06 s at the 90th percentile. Server load and catalogue timing vary. A stalled list can now be covered by a fourth artist using a freed search slot, maintaining at most four concurrent requests.

## Repeating the measurement

Use a disposable project copy on this Mac, with the patches applied. The existing lab at `/tmp/juju-lab-mind/join` has the frozen responses and the pre-change binary. Public catalogue metadata stays there. The shared tree has summaries only.

```sh
zsh research/dj/mind/join/compile.zsh
.lab/swift/refill refill
.lab/swift/refill spotify refill
.lab/swift/refill extra refill
```

For a new freeze, create `.lab/frozen` and put a private loopback guest port above 10000 in `.lab/port`. The scripts check that the bridge has no account. Run `python3 research/dj/mind/join/survey.py` for the first artist searches, then each probe. After each probe, fetch only missing public queries with `python3 research/dj/mind/join/survey.py .lab/missing` and repeat until the missing file is empty. The `live` argument runs 20 request texts directly against that guest bridge.
