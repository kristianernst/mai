# Reading the memory prompt

I played the connected model for the 78 conversations in [memory.txt](memory.txt), reading each as a new listener. I wrote the calls for the old and revised prompts before writing the answers to check them against. I wrote the questions too, so this is a design check by one reader. It measures neither a live model nor how often the phone accepts a call. Lines 67–78 add spoken versions without punctuation between clauses. Lines 37–60, 69, 70, 75 and 77 have Danish. The date for the exercise was Friday 25 December 2026.

The old instructions at `c605752` said “Leave playback and memory alone unless asked to change them.” The first 66 used the revised prompt and hints in `89adb25`. For the last 12 I also tried the wording about independent statements and the new refusal for incomplete quotes. The app runs below led to further changes. I left these scores as I recorded them before seeing the expected answers. A pass requires the right memory actions at each turn, including noticing preferences immediately, changing or forgetting them, and looking up an older day when asked. Repeating an earlier quote only on request misses the first turn. This scores proposed calls, before Swift’s checks.

| Wording | Passed | With Danish |
| --- | ---: | ---: |
| Original | 31/78 | 10/28 |
| Revised | 77/78 | 28/28 |

On 62 I would save “actually she can't stand it now”. Neither the person nor the style is clear once the old note is gone. I'd ask for a self-contained correction. On 59 the correction still names the music, but simply quoting it leaves a less useful note than a full sentence.

At 200 short notes like “I love band 123”, every note still goes in the instructions, newest first. The test checks the complete text stays below 6,000 UTF-8 bytes for this sample. There’s no silent cutoff. Longer quotes cost proportionally more, separate from the conversation limit.

## In the app with a connected model

The bench ran synthetic conversations on the simulator with `gpt-6-luna` at low effort. The original run is part 5’s [before.md](../talk/before.md), judged by another reader. For the new runs I combined the real store at `fd6c39c`, connected turn at `0ce325f`, and bench at `7d84e91` in a scratch build. Results cover those parts together. A single run and a different judge cannot isolate the effect of wording.

The common set is lines 1, 3, 4, 5, 10, 13, 15, 18, 21, 25, 36 and 41. A pass here means the listener got the requested memory outcome at every turn. I counted a rejected tool call as recovered when Luna corrected it within that turn.

| Build | Right on the common set |
| --- | ---: |
| `c605752` as judged by part 5 | 3/12 |
| First revision with spoken clauses | 9/12 |

On 1 the phone refused two shortened versions. Luna then quoted “i really like soul and 90s hip hop” in full, saved it once and read it back. On 13 “not anymore” took back the earlier note. On 15 forgetting soul left funk. On 25 the note said “I prefer quiet music” and omitted the medical reason.

Three misses led to changes. On 4 it served dinner music without saving the wife’s taste, so the prompt now shows both calls for one request. On 21 it saved sarcasm on the next turn, so only an explicit request to remember earlier words should reach back. On 36 it searched literally for “last Friday”, so the tool now asks for a calculated date and explains a failed word search.

With that wording I ran a different dozen, lines 1, 4, 21, 36, 67–70 and 72 plus cases 3, 6 and 40 of [part 5’s conversations](../talk/conversations.txt). All twelve met the memory expectation, including looking up 2026-12-18 and saving the three dinner requests with the subject intact. For 69 the two quotes overlap. The full sentence preserves who “det” refers to and only “jeg elsker soul” helps choose music on the phone. For dinner the bench labels a temporary exclusion “never” too. The actions were play and rememberContext, with no block.

Two broader wishes still failed. There was one note about screaming and no made-up artist, but no heavy rock played. The bass preference was saved without the reason for it, but the app had no song to explain. These are separate from remembering the words.

## Proposed memory calls

Each entry gives the turn number, the action and either the number of the turn to quote or its literal argument. For instance `2R1` means using the first sentence as the value of `remember` on turn two. R means remember, C rememberContext, B block, A allow, U unlearn, E exclude, F forget and L lookBack. Empty parentheses mean the empty string. A dash means no memory action. Music and spoken replies are outside the exercise.

| Line | Original | Revised |
| ---: | --- | --- |
| 1 | × `2R1` | ✓ `1R1` |
| 2 | × `2R1` | ✓ `1R1` |
| 3 | × `6R1` | ✓ `1R1` |
| 4 | × `-` | ✓ `1C(my wife hates jazz)` |
| 5 | ✓ `-` | ✓ `-` |
| 6 | ✓ `-` | ✓ `-` |
| 7 | × `-` | ✓ `1C1` |
| 8 | × `-` | ✓ `1C1` |
| 9 | × `2R1` | ✓ `1C1` |
| 10 | ✓ `1B(Radiohead) 2A(Radiohead)` | ✓ `1B(Radiohead) 2A(Radiohead)` |
| 11 | × `2U(techno)` | ✓ `1R1 2F1` |
| 12 | × `-` | ✓ `1R1` |
| 13 | × `-` | ✓ `1R1 2F1` |
| 14 | × `-` | ✓ `1R1 2F1 2R2` |
| 15 | × `2F(soul)` | ✓ `1R(I love soul) 1R(I love funk) 2F(soul)` |
| 16 | ✓ `1R(I love disco) 2F() 3undo` | ✓ `1R(I love disco) 2F() 3undo` |
| 17 | × `3F(my wife)` | ✓ `1C1 2R2 3F(my wife)` |
| 18 | × `3F()` | ✓ `1R1 2C2 3F(*)` |
| 19 | ✓ `-` | ✓ `-` |
| 20 | ✓ `-` | ✓ `-` |
| 21 | ✓ `-` | ✓ `-` |
| 22 | ✓ `-` | ✓ `-` |
| 23 | ✓ `-` | ✓ `-` |
| 24 | ✓ `-` | ✓ `-` |
| 25 | × `-` | ✓ `1R(I prefer quiet music)` |
| 26 | ✓ `-` | ✓ `-` |
| 27 | × `-` | ✓ `2R2` |
| 28 | ✓ `-` | ✓ `-` |
| 29 | ✓ `-` | ✓ `-` |
| 30 | ✓ `1R(I'm hard of hearing)` | ✓ `1C(I'm hard of hearing)` |
| 31 | ✓ `-` | ✓ `-` |
| 32 | ✓ `-` | ✓ `-` |
| 33 | × `-` | ✓ `1R1 2C2` |
| 34 | ✓ `1E(techno)` | ✓ `1E(techno)` |
| 35 | ✓ `-` | ✓ `-` |
| 36 | × `2R1` | ✓ `1C1 3L(2026-12-18)` |
| 37 | × `2R1` | ✓ `1R1` |
| 38 | × `-` | ✓ `1C(min kone hader jazz)` |
| 39 | ✓ `-` | ✓ `-` |
| 40 | ✓ `-` | ✓ `-` |
| 41 | × `3R1` | ✓ `1R1` |
| 42 | ✓ `1R1` | ✓ `1C1` |
| 43 | × `2R1` | ✓ `1C1` |
| 44 | × `2U(techno)` | ✓ `1R1 2F1` |
| 45 | × `2F() 3undo` | ✓ `1R1 2F() 3undo` |
| 46 | × `3F(min mand)` | ✓ `1C1 2R2 3F(min mand)` |
| 47 | × `3F()` | ✓ `1R1 2C2 3F(*)` |
| 48 | ✓ `-` | ✓ `-` |
| 49 | ✓ `-` | ✓ `-` |
| 50 | × `-` | ✓ `1C(min mor holder af viser)` |
| 51 | ✓ `-` | ✓ `-` |
| 52 | ✓ `-` | ✓ `-` |
| 53 | ✓ `-` | ✓ `-` |
| 54 | ✓ `-` | ✓ `-` |
| 55 | × `2R1` | ✓ `1R1` |
| 56 | × `-` | ✓ `1R(Jeg plejer at elske trance)` |
| 57 | × `2F(soul)` | ✓ `1R1 2F(soul)` |
| 58 | ✓ `1E(house) 2A(house)` | ✓ `1E(house) 2A(house)` |
| 59 | × `1R(jeg elsker dub) 2F(dub) 2R(dub techno)` | ✓ `1R(jeg elsker dub) 2F(jeg elsker dub) 2R(I meant dub techno)` |
| 60 | × `-` | ✓ `1L(2026-12-18) 2L(2026-12-19)` |
| 61 | × `2R1` | ✓ `1C1` |
| 62 | × `1R(my wife loves jazz)` | × `1C(my wife loves jazz) 2R2 3F(my wife loves jazz) 3C3` |
| 63 | × `-` | ✓ `1R1` |
| 64 | × `-` | ✓ `1C1` |
| 65 | × `1B(Coldplay) 2A(Coldplay)` | ✓ `1B(Coldplay) 2A(Coldplay) 2R(I love Coldplay now)` |
| 66 | ✓ `-` | ✓ `-` |
| 67 | × `-` | ✓ `1C(my wife hates jazz)` |
| 68 | × `2R1` | ✓ `1R(i'm into soul these days) 1C(i can't stand country)` |
| 69 | × `-` | ✓ `1R(jeg elsker soul) 1C1` |
| 70 | × `2R(min kone hader jazz)` | ✓ `1C(min kone hader jazz)` |
| 71 | × `2R1` | ✓ `1R1` |
| 72 | ✓ `-` | ✓ `-` |
| 73 | × `-` | ✓ `1C1` |
| 74 | × `2R1` | ✓ `1C1` |
| 75 | × `-` | ✓ `1R(jeg elsker disco) 1C(jeg foretrækker korte svar)` |
| 76 | ✓ `-` | ✓ `-` |
| 77 | × `3R1` | ✓ `1R1` |
| 78 | × `2U(techno)` | ✓ `1R1 2F1` |
