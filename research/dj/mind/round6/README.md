# Listening test, 23 December 2026

I made two panels of eight. Each pair covers the same habits with different music. A random split picked the open member. The blind member was withheld until the source lock. These are synthetic histories and the signed-out guest service’s public catalogue. Nobody's library, voice or phone was used.

The histories span 19–35 days. Each listening day has four plays. The two-taste listener plays one group in the evening and the other earlier. The likes-only listener supplies hearts without plays, the skips-only listener supplies no positive evidence and the empty listener has neither. The returners stopped 21 days ago. Their journal is still present, as it would be with a longer retention setting. A deleted or expired journal cannot support this result. The ordinary 14-day ledger alone misses these plays.

## Replay

In a **disposable project copy without a .lab directory**, run the following command on the Mac.

```sh
python3 research/dj/mind/round6/replay.py --restore --run
```

This checks [the frozen inputs and scoring rules](frozen.sha256), restores the original outputs, compiles the new Swift planner from the copy, and repeats both panels offline. Omitting `--run` scores the saved outputs alone. I ran both panels again in a clean copy. Every selected ID and its position matched. The on-device baseline requires the old source and an available Apple model to generate afresh. Model generations can change. The archive keeps the original measured responses so the comparison does not have to regenerate them.

[Freeze](freeze.py) and [lead credits](expand.py) created 444 service responses plus 14 alternate artist credits before tuning. [The probe](Probe.swift.in) used the actual Swift agent code, provider DTOs, song tables and recording rules. The two previous planners also made queries outside this pool, including model-generated names, second hops and new releases. Each such answer was saved on its first lookup during baseline capture. The archive keeps their selected songs and timings. The replacement's clean offline replay needed no additional responses. Apple's 80 daily plans all came from the model. The hour tests use the old radio path when it yields at least three songs, then the model or the old local fallback as appropriate. The comparison starts at the planner with an empty playback queue, without the shortcut through an already populated local catalogue.

[The lock](locked.sha256) preceded the first blind evaluation. One separate iOS test then exposed a missed “I prefer” prefix for notes. [This diff](notes.patch) is the only change to the locked source. The frozen panels contain no such note. Both reruns reproduced all 128 original queues. The other iOS checks include a note with private words, bans, cancellations, skips, Spotify, and a requested list.

## How to read the results

- A positive listener's song needs an exact leading artist from a heart, a completed play or the requested recording, or a recording ID in a direct service response to one of them. A possible cover of a known title does not count. A cold choice needs membership of a frozen public starter list. This tests provenance. It cannot certify taste, a musical transition, an authentic recording or whether somebody already knows a song outside the app.
- A right daily opener is by an artist in the positive history. For the empty and skip-only listeners, it comes from a starter list. The separate “follows ask” count checks the same artist or an immediate service link to the request. The regular opener measure is too strict for “surprise me” and irrelevant to a shift toward another artist.
- “New” means absent from that synthetic history after normalising title and leading artist. Prompt hits count seven named example artists even if their appearance could be legitimate. Cover risk means matching an existing title under another artist. Title counts strip bracketed information aggressively. Common titles can be false positives. A collapsed artist name or unlabelled cover can escape.
- Overlap is common recordings divided by the smaller set. Compare pairs of listeners on the same day, all pairs of days per listener, then adjacent days. The principal five starts age the same history without assuming that proposed songs played. A second check adds previous days' playback dates to the ledger. All 64 successive-day comparisons on that check had zero repeated IDs.
- The two hour tests ask for complete pages until at least 60 minutes have been proposed. A skip removes the skipped song and seeks a new opening. Both old and new systems started beside the request on all 16 trials. The open request was Nina Simone’s *Feeling Good*, the blind one Stevie Wonder’s *I Just Called to Say I Love You*. This is a narrow test of requests. Queue order and skipping within a list have a separate iOS test.
- Times cover planning, excluding startup, library sync, spoken introductions, streaming and playback. Apple and the old fallback used a mix of saved answers and first lookups. The replacement's 80 daily offline runs took 18.5 ms median and 23 ms at p90. On a separate live pass through the guest service, 16 full plans took 430 ms median, 831 ms p90 and 1,527 ms at worst. Longest from first nonempty answer to completed queue was 422 ms. The guest service caches answers. An earlier live pass returned six songs for the jazz listener. These are Mac timings with no phone test.

## Reading whole sets

I read the complete opening queues from both panels, as well as both pages after the split listener’s request and early skip. These are the ten I would show somebody. The [archive](guest.json.gz) has every track and reason.

| Listener | What I heard in the order on paper |
| --- | --- |
| Open piano jazz | Oscar Peterson Trio to Dave Brubeck, Bill Evans and Erroll Garner makes sense. *Caravan* picks things up before *Blue Rondo à la Turk*. Several trio credits are the same player. |
| Open soul and techno | *Inner City Blues*, Diana Ross, Marvin Gaye and Sade stay in the evening habit. Aretha and Stevie carry the second half. |
| Open Danish | Seven local picks, including Seebach, Medina and Nephew. Sia’s *Unstoppable* sticks out. |
| Open shared phone | I would redo the move from *Bohemian Rhapsody* to Taylor Swift. ABBA, DNCE and Dua Lipa work better together. |
| Open hearts only | *No Ordinary Love* and *On & On* belong together. The live Lauryn Hill between them is more of a gamble. |
| Open skip-only | Eight excellent disco records, but this is the same idea and almost the same order as the empty listener. A skip alone tells us little about what they want instead. |
| Blind soul | Sam Cooke into Ben E. King and back to Cooke is convincing. The Temptations, Ray Charles, Solomon Burke, Otis Redding and Marvin Gaye sustain it. |
| Blind return | Zero 7, Thievery Corporation and Massive Attack land well after the break. Two Portishead records close together are a little heavy. |
| Blind Danish | I would pull Smokie from second position. *Papirsklip*, Danseorkestret, *Langebro* and Poul Krebs make a better run. A seasonal closer slips past the title check. |
| Blind first start | Two Danish singles, then disco for the remaining six. I would soften the cut into the Bee Gees. |

The most awkward hour was the open split listener after a skip. The first eight now hold techno together. The second page goes straight into Marvin Gaye and jumps again from Aretha Franklin to Yotam Avni. Even a direct service link says little about how a transition will feel. I would not promise seamless changes between distant styles.
