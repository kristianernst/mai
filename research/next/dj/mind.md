# The mind

You turn what someone said into a queue they'd be proud of.

1. **Make the design first.** One page in `research/dj/mind/DESIGN.md` within the first half hour: how a request becomes a specification, where candidates come from, how evidence is weighed, when a song is turned down, how a set is put together, and how it stays true through refills. Name at least one other design you considered and why you left it. Then build.
2. **The request.** Keep the listener's own words. Must, must not, and would be nice are three different things. “Hard rock” is a must. “For cooking” is not. Whatever isn't understood in code can go to the phone's language model, but nobody waits five seconds for “bebop”.
3. **The choice.** Relevance before taste. A song that isn't what was asked for can't win because its artist is loved or it came out this year. Taste then chooses among the songs that are right, and it should be felt: two listeners get different hard rock, and both get hard rock.
4. **The set as a whole.** The opener is the surest hit. After that comes a sequence with a shape: energy, tempo, familiar and new, no artist twice in a row, no three versions of one song. Look at the whole queue and not at one slot at a time, if that's better. Show that it is.
5. **It keeps its promise.** Refills follow the specification, not the last song's neighbourhood. After an early skip it moves within the style. After “harder” or “not so poppy” the specification changes and the rest of the queue with it. “That's not hard rock” takes the song out, looks at the others again and is remembered as the listener's own evidence.
6. **When there isn't enough**, use the closest styles and say so, or play fewer songs.
7. **A better-read friend, later.** Another agent is adding a sign-in with ChatGPT. A strong model could then suggest songs for a specification, which still have to pass your checks. Leave one clean place for such a source, and don't depend on it.

You inherit `DJCandidateRanker` with its buckets, quotas and arcs, `LocalTasteModel`, `Crate`, `Direction` and `MoodShelf`. Replace what your design makes unnecessary. Less code that everyone can follow beats another layer on top. Until the ear delivers, use a stub of [CONTRACT.swift](../../dj/CONTRACT.swift) with the facts that exist today.

The judge puts the open half of the requests in `research/dj/judge/open.tsv` within half an hour. Measure yourself with it, on frozen search results, and never ask for the hidden half.
