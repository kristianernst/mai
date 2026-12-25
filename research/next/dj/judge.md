# The judge

You decide whether Juju got better, so you build nothing in the app and don't look at what the others build until you score it.

1. **Freeze the requests.** At least 160, in English and Danish, the way people talk: “hard rock”, “noget lofi uden sang”, “lofi beats to study to”, “some bebop”, “90s boom bap”, “tung techno”, “yacht rock for a sunday”. Cover fine styles, styles with a defining trait, a style plus a mood, an era or a language, exclusions (“metal but no screaming”), and follow-ups in the middle of a set (“harder”, “that's not hard rock”, “more like the first one”). Half is for the builders, half stays hidden. Put the open half in `research/dj/judge/open.tsv` **within the first half hour**, because the others are waiting for it. Keep the hidden half outside the project, in `/tmp/juju-judge`, and only write its hash into the project.
2. **Decide what's right without asking the builders or the app's own table.** For each request write down what must be true of every song, before you see any result. Then find evidence for each returned song that doesn't come from Juju: published genres, credits, lyrics databases, reference lists made for that style. Where only your own ear for music decides, say so and score it twice, blind.
3. **Score what the owner feels.**
   - Is the first song right? Are the first eight? Songs 9 to 30, after refills?
   - Asked for no vocals: how many have them?
   - Is there anything a fan of the style would laugh at?
   - Does it flow, without repeats, jumps or five songs by one artist?
   - Is it still **their** set? Use at least four listeners with different taste, some of which pull the wrong way: a blues lover who asks for hard rock must get hard rock.
   - How long until the first song?
4. **Measure 0.6.0.** That is the baseline. Record all search results, so that every version sees the same ones, and measure time separately with live searches.
5. **One command** that scores any version of the app from a folder, in a few minutes, and writes one table. The lead will ask you to run it again when the ear and the mind have delivered.

Start with the ten worst failures of 0.6.0 in your report. They're worth more than the average.
