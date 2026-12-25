# Juju’s all-agent experiment

**The app kept the local path and adopted [Pi for connected requests](phone/README.md).** Apple’s model missed the targets on all three sets. The shared app received the empty-queue crash fix and passed 925 tests. [The rerun](after/empty-queue.json) kept Imagine playing and added Africa last. The [candidate](candidate.md) can be run separately.

| Requests | Supported matches, original → candidate | Unverified | Median last turn |
| --- | ---: | ---: | ---: |
| [Everyday](after/everyday.tsv) | 149 → 106 of 202 | 31 → 20 | 1.21 → 2.88 s |
| [Queue](after/queue.tsv) | 48 → 20 of 51 | 3 → 1 | 4.54 → 2.14 s |
| [Unfamiliar](after/unseen.tsv) | 46 → 33 of 100 | 4 → 7 | 5.49 → 2.47 s |

These are manual agent judgments of silent simulator runs with Apple’s actual model and catalogue. Only visible outcomes earn credit. The first two lists have 195 and 50 distinct prompts. Duplicate rows share one result. Timing excludes setup turns, waiting for the model lock and the original crash, which happened twice on U063. Seven interrupted cases ran separately. Load and catalogue results vary.

## What changed in the candidate

The top level of `Mai/Services/Agent` shrank from 16,093 to 13,191 Swift lines. Both models use one action list. A connected model can inspect catalogue results and search again. Apple makes one short plan. Giving Apple earlier requests made it repeat them. Removing those requests helped “add 20 more songs” but hurt corrections. It played a song called “Extend” when asked for a longer playlist and picked Nirvana when asked to leave them out.

Every connected request can reach OpenAI, including transport, settings and preferences once handled locally. The model sees the date, player status, queue count, up to four previous listener turns, permitted model replies and permitted search results. The prompt omits current and queued titles. Care and private sessions stay local. Cloud tests used a fake server.

## Reproduce it

**The patch only fits the code from before the cleanup of 25 December 2026.** Unpack `build/before-cleanup-20261225.tar.gz` in a folder of its own and run `research/agent/try-agent` there.

- `research/agent/try-agent` runs the [patch](agent.patch) in a fresh copy. Pass `ask "play some disco >> add 20 more songs"` for a real turn. [All 919 tests passed](after/checks.txt) with the bridge omitted in both copies.
- The comparison predates [guards](after/guards.patch) for transport, memory and rejected picks. Reverse them in the temporary copy with `git apply -R research/agent/after/guards.patch` to reproduce the measured app. [Eight follow-ups](after/smoke.json) cover the first two changes. [Pi replay](connections.md) covers the last.
- `python3 research/agent/compare.py queue research/agent/after/queue.json --marks research/agent/after/queue.marks` reproduces the score. Replace the marks option with `--detail K4` to see the calls and songs. Other suites are `everyday` and `unseen`.

[Provider options and synthetic traces](connections.md) are ready for a connected-model trial. No provider login, model training, release or phone changed. A phone is still needed for playback, heat, microphone, subscription and library checks.
