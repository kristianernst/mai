# After the judge's second round

Read `/Users/kristianernst/.t3/projects/mai/research/next/SHARED-2.md` first: ground rules and who owns which file. It changed since you last worked. You are **the mind**. Start with a fresh copy in `/tmp/juju-lab-mind-5`. You don't need a simulator with a screen. For unit tests make your own and delete it afterwards.

The judge compared 0.7.1 with 0.7.0 and 0.6.0: `research/dj/judge/RESULT-2.md`, with `result-2-open.tsv` for the open requests. Sets are longer and more varied and voices come up less, but some lose the request. The owner's words still stand:

> i feel like when i ask for hard rock fx i get blues right now. when i ask for lofi i get vocals and calm... so i feel its not good at selecting from the hit results and curating the queue right now

## Yours

1. **Openers.** Wrong first songs went from 28 to 38 of 640, and six right ones turned wrong. English requests went from 8 to 22. The first song decides whether somebody trusts the DJ. Take the safest of the good ones to open, and let taste choose only among songs that surely fit.
2. **Lists that are really yours.** For moods, occasions, years and charts, 18 of 20 requests gave everybody the same 30 songs in a different order, and the listener who loves beats never got a favourite. `Topic.arrange` moves a favourite up ten places at most. Bring more to choose from (several lists, more of each) and let taste decide what's *in* the set, without losing the point of the list: a Christmas set stays Christmas, and "songs everyone knows" stays known. A new listener with no history gets the crowd's favourites.
3. **Narrow requests stay narrow.** Bebop became modal jazz at five, "quiet ambient for sleep" opened with a rock band, "sweven" by Idealism has synced lyrics and was taken for an instrumental. One artist written "saib." and "Saib" counted as two and got six places out of eight.
4. **Later songs you can stand behind.** From song nine on, 352 of 379 old errors became "undecided", not right. Find out how many of them really fit, with evidence the frozen judge doesn't have, and don't let the queue fill up with songs nobody can vouch for while better ones exist.
5. **The slow end.** The slowest tenth went from 2.3 to 3.6 seconds, with 13 requests to the music service failing or cancelled. Find out what it waits for. The first song may come before the rest of the set is settled.

## The lead's, right now

Refills in `MaiOrchestrator.swift`: keeping the language, voice and decade someone asked for, related songs only with the same checks, and a warning before the direction changes. If you need something there, write a patch.

## Prove it

Against 0.8.0, on fresh requests as well as the judge's open ones. Don't open its hidden half. Say plainly what got worse. A gain in one number that costs another isn't a gain until you've said so.

## Deliver

Your files copied into the project once they compile together with the rest, with tests, `research/dj/mind/HANDOVER.md` brought up to date, and a final message in plain language, under 250 words: before and after for the five points, three examples a listener would notice, and what's still weak.
