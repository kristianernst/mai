# The listeners

Read [BRIEF.md](BRIEF.md) first. The judge, the ear and the mind are working on choosing the right music. You look at everything else people could say to Juju, and at how it finds out what they mean.

## What the owner said, 23 December 2026

> Uses can have all kinds of requests - get astra to help out here and also u on the questions side of things but not the ml side of things. I have a few in mind I want to test if u get too

So two of us think up requests on our own: you and the lead. The owner has some in mind too and will check whether we thought of them. **Don't open anything called `lead` in `research/dj/requests/`.** Two lists that know nothing of each other find each other's blind spots.

## Part one: what do people say?

- Think as many different people in many different moments: a child, a grandmother, a DJ, someone crying, someone cooking with flour on their hands, someone who has never talked to a machine, a music professor, a room full of guests. By voice and typed, sober and not, in English, Danish and a mix, now and then in other languages.
- Look for evidence too. There is published research on what people ask music assistants and smart speakers, on conversational recommendation, and on songs people can't name. Use what is open and free of personal data, and say where it's from.
- Everything counts, not only styles: half-remembered songs, questions about the music, control, follow-ups, corrections, several wishes in one sentence, things Juju can't do, things it shouldn't do, and things nobody would think of testing.
- Sort them by what Juju has to do, not by topic. For each kind write down what a right answer looks like and how often you'd expect it, with your reason.
- At least 300 requests in 30 kinds. Put them in `research/dj/requests/astra.tsv` with the columns `id`, `kind`, `playing` (what's on, may be empty), `say`, `right`. Deliver this **within the first 45 minutes**.

## Part two: what do they mean?

This is the machine learning side, and it's yours alone.

Today a request runs down a chain of about fifteen hand-written checks in `MaiOrchestrator.submitSteeringUtterance`: dance, `PlayerCommand`, `TimedRequest`, `SongQuestion`, `PastSongs`, `RecallIntent`, `SongClue`, titles with two meanings, `FollowUp`, the fast path, plain genres, `NamedMusic` in four forms, and at last Apple's on-device language model, which takes three to six seconds. The chain is fast and exact for sentences we thought of. For all others it guesses or waits.

- Run your list through the frozen 0.6.0 and find out where it fails and why: not understood, understood but wrong, can't do it, or shouldn't.
- Then design something that generalizes. It has to tell what kind of request it hears, find the parts that matter, and know when it isn't sure. A small model on the phone, trained on requests you generate, is one way. There may be better ones. Whatever has an exact answer today must stay exact.
- Limits: 20 ms on the phone, 5 MB in the app, offline, nothing the listener says is stored or sent.
- Prove it on requests that neither the training nor you have seen, and compare it with the chain and with Apple's model. Show the confusions, not just the average.
- If the chain turns out to be good enough with a few repairs, say so. That's a result too.

You own `research/dj/requests/astra*` and new files in `Mai/Services/Agent/Router/**` with their tests. The rest of the app belongs to others, so give me patches. The mind owns what happens to a wish for music once it's known to be one, so talk about the border between you in your handover.
