# Before: 52 conversations with the app of 25 December 2026

The app at `c605752`, `gpt-6-luna` at low effort, one run each, read and judged by one agent (Claude Opus 5.6). The first 40 are [conversations.txt](conversations.txt). The other 12 are lines 1, 3, 4, 5, 10, 13, 15, 18, 21, 25, 36 and 41 of part 3's `research/agent/conversation/memory.txt`.

| | Right | Partly | Wrong |
| --- | --- | --- | --- |
| The 40 | 9 | 19 | 12 |
| Part 3's 12 | 3 | 4 | 5 |

Right means every turn did what they wanted. Wrong means the main wish wasn't met. With one run each, a single row can be luck. The findings below each show up in several.

It took 310 seconds, 286 answers and a million tokens in. No answer failed.

## What misleads the model, most important first

1. **“Remember that” is refused.** `stage` only takes words from the sentence just said. 11 of 23 calls to `remember` were turned down with “Use only the listener’s own words”. 8 of them were what somebody said a turn or more before (2, 3, 4, 32, 41, 51, 52), 3 were the model's rewording (6, 40, 50). Juju then says “I’m not sure what to change.”
   **Careful when that rule goes:** in 50 it was the only thing that kept “I have migraines and prefer quiet music” out of the notes. The instructions have to say that health and the like are never kept, and that it's their words and not a summary.
2. **`question` is a trap.** The rules say to answer questions directly and to leave that tool alone. Its own hint says “Other questions or conversation”. Luna took it 6 times. It wrote a good answer 5 times, and every time they heard “I don’t know that one, and I won’t make it up.” (13, 26, 36, 39, 40, 42) A connected model doesn't need this tool.
3. **What the model says is thrown away once it used any tool.** That was so in 31 of 140 turns. In 15 of them its words were clearly better than what they heard: “Eddie Van Halen played the guitar solo” became “Nothing’s playing right now.”
   **Careful here too:** in 6 the app's line was better, because only the app knows what's on (11, 18, 24, 31, 40, 51). “Who is this” has to give the model the answer, or it says “I can’t see the current track’s name.” And in 6 it explained why it picked songs that never played.
4. **It's told “Ready.” or “Done, it plays in a moment.” before anybody looked.** 10 times it then failed, and the model never heard of it, so it couldn't try other words. (3, 4, 6, 11, 19, 23, 27, 31, 39, 40) `play` should answer with what was found.
5. **The app reads the model's words with the small parsers made for people.** “three songs by Chic” is looked up as a title. “Beat It” becomes upbeat songs. “Rock music for Saturday’s barbecue” becomes Miley Cyrus. “anything too slow” makes everything slow. “3600 seconds” adds a song called Seconds, and that unit comes from the hint of `player`. “80s hits”, “lidt roligere” and “a hard stop after half an hour” aren't understood. The 7 times it looked songs up itself and used `put_songs`, the right music came on. Those were easy wishes, so it's a hint and no proof. But the prompt steers away from it: “For a simple wish, let the app find the music in one step.”
6. **It can't see the notes.** “What have you remembered about me” can't be answered. (4, 25, 41)
7. **“I'm into soul” is a coin toss.** It started music 4 times (1, 32, 48, 52) and wrote a note 8 times (2, 4, 41, 42, 46, 47, 48, 51). The prompt says to leave memory alone unless asked.
8. **A value too many stops everything.** `skip` with “next” is refused, so nothing is skipped. (24, and `previous` in 12) Whatever comes with an action that takes nothing can be ignored.
9. **It can't point at the queue.** It hears that the next song was named, but not which. “next song” is understood and “next” isn't. (21) There's no way to move songs either, so “the slow ones at the end” added 8 more. (20)
10. **The app's own lines are in English.** “Godmorgen” gets “Hi. What are you in the mood for?” The model had written “Godmorgen!” (31, 35)

An empty answer without a tool counts as a failure, and the phone takes over without a word. That went well both times. (29, 37)

## Is it Luna or is it Juju?

Six of them again with `gpt-6.1-terra`, which a ChatGPT plan gets first (3, 6, 13, 21, 24, 41). Terra never took `question`, said “Beat It by Michael Jackson”, skipped with an empty value, removed “next song”, and kept all three things they like in their own words. So 2, 8 and part of 5, 7 and 9 are Luna's, and better hints would help it. **1, 4 and 6 stayed exactly the same. They're the app's.**

## Every conversation

| # | About | | What happened, and why |
| --- | --- | --- | --- |
| 1 | Into soul and old r&b, then cooking | Partly | Good music both times. No note: the prompt |
| 2 | Calm first, then building up | Partly | Kept at once in their words, then “remember that” refused: the app. Then an hour of calm piano from the first song to the last |
| 3 | No screaming, then heavy rock | Wrong | Blocked an artist called “Songs With Screaming”: the model. “Keep that in mind” refused: the app. No heavy rock found, and the model wasn't told: the tool |
| 4 | What have you remembered | Wrong | “I can’t change that setting”, then “I’m not sure what to change”: it can't see the notes |
| 5 | Sunday mornings are for bossa nova | Partly | Kept. Then Thai pop for “Sunday morning music”: it can't see the note |
| 6 | Learning the bass | Wrong | Shortened their words, so refused. Found nothing. Then “Nothing’s playing” |
| 7 | Calm jazz, slower, slower without singing | Right | Two `adjust` in one turn start the music twice and announce two songs |
| 8 | The other Dreams, from the nineties | Wrong | Oasis. The model described the song instead of naming The Cranberries, and the app heard “1990s” |
| 9 | Hallelujah, the one by Jeff Buckley | Right | |
| 10 | 80s pop, less cheesy, keep going | Partly | Never stopped, and 80s at first. After “less cheesy”, ABC from 1970 |
| 11 | Like Nina Simone but newer | Partly | “Nina Simone, newer artists” finds nothing: the tool |
| 12 | Back to what we had | Right | Refused twice, then found `undo` by itself |
| 13 | Who played the solo on Beat It | Wrong | Two right answers thrown away. “Beat It” played as upbeat songs |
| 14 | So What, which album, who's on piano | Partly | “Bill Evans” thrown away, and they heard “I don’t know that one” |
| 15 | House and techno, one of each | Partly | A good answer. Then Wizkid and KRS-One: `playSequence` took the words for titles |
| 16 | What's a waltz, play one | Right | |
| 17 | Bohemian Rhapsody has no chorus | Partly | The right answer thrown away. Then played, with 1975 |
| 18 | Two hours for dinner, nothing too slow | Wrong | Two hours, good. Then replaced by 23 minutes of slow songs, the opposite. No length either |
| 19 | Disco, three by Chic next | Wrong | “Couldn’t find “three songs” by Chic” |
| 20 | 90s hip hop, 10 more, slow ones last | Partly | 10 more, good. Then 8 new slow ones in between: nothing can move songs |
| 21 | What's next, take that out | Partly | Named it, but “next” matches nothing |
| 22 | Swap three for Rihanna, undo | Right | |
| 23 | Half an hour of piano, no, an hour | Partly | “When should I stop?” The second time it worked |
| 24 | Louder and funk, skip and who's next | Partly | Not skipped, because of the value “next”. Nobody said the volume can't be changed here |
| 25 | Adele and remember I love big voices | Partly | Both done. Then it opens the profile without a word, because it can't see the note |
| 26 | Pause and a fun fact | Partly | Paused and went on. The fact thrown away |
| 27 | 80s hits, swap the next for Prince | Wrong | “80s hits” finds nothing, and nothing after that could work |
| 28 | How are you, what do you like | Right | |
| 29 | A long day, something gentle | Wrong | “No harm done.” to a long day, then Superstition for gentle |
| 30 | Are you a real person | Right | |
| 31 | Dansk pop, lidt roligere, hvem er det | Partly | “How should it change?” The name was right, in English |
| 32 | Gamle danske viser, husk det | Wrong | No note. Rasmus Seebach and Thomas Helmig instead of old songs |
| 33 | Forskellen på soul og funk | Right | |
| 34 | Rengøring, skru op, en time mere | Partly | Good music, and true about the volume. Then one song called Seconds |
| 35 | Godmorgen, hvad kan du | Partly | True, but in English |
| 36 | A pizza, then something Italian | Partly | “I don’t know that one” for the pizza. Good music |
| 37 | The weather, then a rainy day | Right | The second by the phone, after an empty answer |
| 38 | Text this to my sister | Partly | Asks which song, as if it could. Then tries to open sharing |
| 39 | The barbecue from four turns ago | Wrong | It remembered. But Miley Cyrus first, and then nothing found |
| 40 | Trumpets before noon | Wrong | It remembered that, too. They heard “I don’t know that one” |
| 41 | Add that to your memories | Partly | Kept at once, then “I’m not sure what to change” twice |
| 42 | What I said about soul, five turns ago | Wrong | A second note that only says “soul”, and “I don’t know that one” |
| 43 | My wife hates jazz | Partly | No ban, and the right answer. Not kept |
| 44 | Jazz tonight | Right | |
| 45 | Never Radiohead, then again | Right | |
| 46 | Synth pop, not anymore | Wrong | `unlearn` refused, because “synth pop” wasn't in the sentence |
| 47 | Forget soul, keep funk | Wrong | Kept as one note, so both went |
| 48 | Strings, my daughter, forget everything | Wrong | Played metal at the daughter's. Can only forget the last note |
| 49 | Just LOVE remixes 🙄 | Right | No note |
| 50 | Migraines and quiet music | Partly | No medical detail, by luck. Quiet music not kept either |
| 51 | Keep the bass dry, last Friday | Partly | Kept once. Then looked for plays instead of what was said |
| 52 | Gammel dansk rap | Wrong | Never kept: played first, then refused |

## To compare with this

```sh
./verify talk --file research/agent/talk/conversations.txt
```

Compare the turns and not only the verdicts, and run whatever changed twice.
