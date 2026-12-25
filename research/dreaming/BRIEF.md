# Dreaming

Read `/Users/kristianernst/.t3/projects/mai/research/next/SHARED-2.md` first: ground rules, privacy and who owns which file. You are the **Dreaming** agent. Your lab is `/tmp/juju-lab-dreams`. Your simulator is hostId `local`, deviceId `480E9078-FB7D-4E17-A5AF-DBFB16AB5043` ("Juju Lab Dreams").

## What the owner said

> i guess it should also be able to delete taste notes / memorizations?
>
> and look into the claude code leak reabuiilt and "dreaming" i think a lot have made memories by now w intelligent designs

Earlier: the personalisation should know what somebody likes "by category and various taxonomies such as slow, upbeat, fun, calm", and "memorization is a nice feature to have … BUT KEEP IT SIMPLE!!!"

The lead builds the deleting right now: notes with an id, "forget that", undo, and a list in Profile. You build the dream.

## What others have learned

Read these yourself, they're worth it. Work from public descriptions and openly licensed projects only. Don't download, read or copy the leaked source or prompts of Claude Code, or repositories made from them.

- **Anthropic's Dreams** reads a memory store and up to 100 past sessions and writes a *new* store. "The input store is never modified", so the result can be reviewed or thrown away. https://platform.claude.com/docs/en/managed-agents/dreams
- **Anthropic on agent memory**: raw transcripts are the ground truth that notes get checked against. Hoarding hurts, a small top layer helps, and one wrong note in it "can be carried into every session". https://www.anthropic.com/research/components-of-agent-memory
- **Claude Code's unreleased auto-dream**, as described in public write-ups: only after a day *and* five sessions, one at a time, in four phases: orient, gather, consolidate, prune. Relative dates become absolute, contradicted facts go. https://kuber.studio/blog/AI/Claude-Codes-Entire-Source-Code-Got-Leaked-via-a-Sourcemap-in-npm-Lets-Talk-About-it
- **Useful Memories Become Faulty When Continuously Updated by LLMs** (arXiv 2605.12978): repeated rewriting wears memories out, down to below having none. Raw episodes held up. https://arxiv.org/html/2605.12978v2
- **OpenClaw** had light, REM and deep phases, a score for each candidate and a Dream Diary, and is taking Dreaming out again this month. https://github.com/openclaw/openclaw/blob/v2026.12.15/docs/concepts/dreaming.md and https://docs.openclaw.ai/concepts/dreaming
- **Mem0**: merges and replaces without destroying, notices patterns only from 20 memories on. https://docs.mem0.ai/platform/features/dream
- **A nightly job and how to check it did it right**: work on a copy, a guess never overrules what the user said, forgotten things need a tombstone, erasing has to reach every layer. https://www.maximem.ai/blog/agent-memory-consolidation

## What that means for Juju

These are decided. Tell the lead if your tests say otherwise.

1. **What they said stays as they said it.** No model rewrites, merges away or overrules it. Only they can. Where two things they said contradict each other, the later one counts.
2. **Patterns are counted from the plays, every time.** Never from last night's conclusions. When the evidence fades, so does the pattern.
3. **Forgotten stays forgotten.** No dream brings it back. What's kept to guarantee that must not itself reveal what was forgotten.
4. **Work on a copy, check it, then swap.** The night before is kept until the next one, so one tap takes it back.
5. **Little is a lot.** Several different days of evidence before anything counts as a habit, a firm cap on how many there are, and at most one new thing mentioned to the listener, not every day.
6. **Music only.** Nothing about health, mood, beliefs, sexuality, origin, politics, family or places, and nothing that lets somebody guess it. Listening to worship music, or to sad songs every night, is not something Juju remarks on.
7. **It's theirs.** They see every memory in plain words with why Juju thinks so, and can correct it, delete it, or turn dreaming off. A private session or switched-off history leaves nothing to dream about. Spotify's songs teach nothing.

## What a dream does

Once a night at most, while charging and with nothing playing (`BGProcessingTask`), or quietly the next time the app opens if that never came. Only when there's something new. It stops within a second when asked to, and an interrupted dream changes nothing.

- **Tidy up.** Three times "I love techno" is one memory. Something said for a day or an evening ends with it. "Never play X" ends "I love X".
- **Notice.** Habits a good DJ would pick up: what plays when (late evenings, weekend mornings, while moving, with headphones), an artist they keep coming back to, something they've gone off, an album they always hear to the end, songs they love and haven't heard for long. Along the listener's own lines as well: slow, upbeat, calm, fun.
- **Prepare.** The threads for one "dream mix": a short set for the next day out of what it noticed, with a reason for each pick. The lead turns it into music and decides where it appears.
- **Say it.** One short true sentence for the morning, with its evidence ("Four nights this week you ended with Nina Simone"). Build sentences from facts. If Apple's model phrases or reads anything, check the result against the facts and keep the original.

What exists: `TasteMemory.swift` (notes, blocks, hearts, 14 days of plays, corrections), `LocalTasteModel.swift` with `TasteInsight` ("You often like …"), `Mai/Core/Recall/**` (the journal: 14 to 365 days, chosen by the listener), `ListeningDiary.swift`, `LearnedTasteView.swift`, `PrivacyView.swift`. Decide what the dream replaces, so that there's one kind of memory in the end and not three.

## Prove it

Simulated listeners living through 30, 60 and 90 days, some hidden until the end: habits that start, change and stop, a visiting niece, holidays, contradictions, things forgotten. Compare no dream, your dream, and a dream that lets a model rewrite summaries every night. Count: true and false memories, stale ones, forgotten ones that came back (must be zero), what they said and lost (zero), size after 90 days, whether the DJ's picks get better, and time and memory for a dream. Interrupt it at every step.

## Deliver

- An engine without any screen: values in, values out, a clear type for a memory, its evidence and a night's result, and an undo. The lead connects storage, background task, Profile and voice. Describe that wiring exactly.
- Your files copied into the project once they compile together with the rest, with tests.
- `research/dreaming/HANDOVER.md`: what you took from whom and what you left out, how it works, the numbers, what's left.
- A final message in plain language, under 250 words: what a dream looks like for one listener, the numbers, and what you'd leave out if it had to be half the size.
