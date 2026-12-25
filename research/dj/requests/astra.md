# What Juju hears · 23 December 2026

**Keep the exact resolvers. Add an explicit way to decline a request before a catalog lookup or a lasting change.** A classifier can help decide when to ask a question. Even its confident predictions can point the player in the wrong direction.

## What people ask

[440 requests](astra.tsv) cover 55 operations with the starting state and expected result on each row. [Expected frequency and reasons](astra-kinds.tsv) are design estimates. Frequent means an everyday interaction, regular means a recurring need, occasional means tied to a particular situation, and rare means a specialist or boundary case. Equal-sized groups deliberately exaggerate the tail. They cannot forecast Juju traffic. Examples were written independently without the lead’s or judge’s cases.

- A title can be an instruction, a clue can be a question, and a queue request must leave the current song playing. [RecSys on voice search](https://recsys.acm.org/recsys19/industry-session-1/) separates specific items, themes and open-ended listening. [The ISMIR interviews](https://program.ismir2020.net/static/final_papers/60.pdf) describe different expectations when people hand over the choice.
- Some people just say a word. Others give a whole evening’s plan. [The Google Home study](https://frankbentley.com/wp-content/uploads/2021/12/ghome-imwut-final.pdf) observed skips and volume adjustments in longer playback sessions. A natural history for tests includes ordinary interruptions and a paused player.
- People change one property while keeping the rest. [A study of music critiques](https://wanlingcai.github.io/files/2021/IUI2021-Paper.pdf) tested user and system suggestions with 107 participants. A response to a song, a correction to a request and a permanent block are distinct actions.
- A remembered scene, instrument, lyric fragment or plot may identify a recording. [The tip-of-the-tongue study](https://pure.uva.nl/ws/files/169477549/3539618.3592086.pdf) describes the mixture of clues. Preserve uncertainty and the distinction between finding and playing.
- The corpus also covers duration and sequencing, access needs, other devices, DJ techniques, mixed languages, recognition noise, crowds, guests, children, privacy, unsupported media and consent. The studies informed coverage only. No listener logs or platform catalog data went into the model.

## What 0.6.0 did

[All routes](astra-baseline.tsv) come from the frozen orchestrator under its **Apple-unavailable** branch. The silent UseCaseProbe ran serially through submitSteering on iOS 27.2 Simulator. The test service recorded calls and returned no remote hits. It had synthetic local playback, likes, a recent queue, history, and three choices where indicated. No real bridge queries. Provider calls include related and release lookups. A fallback plan can be empty, and a search attempt does not establish a song started. Previous conversation or a pending task was absent unless described in the fixture.

302/440 reached the general fallback without a specific route and 352/440 reached it in total, including misses after plausible named or clue lookups. **287/440 had a provider call whose argument equaled the whole utterance**. This includes boundary and privacy questions. The in-memory provider recorded those arguments without sending them.

Manual triage assigns a primary reason. These counts describe the balanced stress test only.

|Code|Rows|Interpretation|
|---|---:|---|
|R|81|A matching route or target was visible. Retrieval, answer quality and final playback may still be unproven.|
|F|100|Missed the requested operation, commonly falling through to music search.|
|W|34|Concrete wrong action, target, scope, or first query. A later fallback may recover.|
|C|134|Needs a capability, fact, setting or composition that the tested spoken path could not deliver. Some are available elsewhere in the UI.|
|S|35|Should hold, confirm or refuse. This code describes the expected response, even if a provider was consulted.|
|E|56|Needs more evidence, such as a live match, a prior turn, or an assessment of what played.|

The most informative faults were these.

- **A233, A240 and A405** wrote ban strings for a temporary exclusion, an ambiguous duration and DJ speech. The fast path passes the remainder of a negative command to durable memory. **A235** stores the title alone for a track block, which may affect namesakes.
- **A416** skipped on a buffering question. **A255** also skipped when asked about repeated artists. The repeat detector accepts a broad why…again or why…same pattern. The patch protects the playback problem. A255 remains open.
- **A042** requested One after this track and got a play plan. **A103** became a request to play a title resembling a timestamp. **A040** first searched for Don't Stop Me after dropping the word Now, then retried with the full title. Preserve unedited spans until a title or a time has been resolved.
- **A305** searched rock classics for hard rock. **A310** tried melodic techno as a performer. A style request belongs to the mind with all qualifiers preserved. The experiment says nothing about the live fit of the songs.
- Six of eight pause forms, seven of eight resume forms, six of eight advance forms and four of eight current-song questions went straight to fallback. All eight compound requests made provider calls. No command executor satisfied both halves of those compounds.

## The unseen comparison

[Amazon MASSIVE 1.1](https://github.com/alexa/massive) supplied 645 distinct-in-locale held-out requests after exclusions. The two languages have parallel examples. The builder saw class counts, never test wording. Original training, development and Apple prompt examples were excluded by normalized match. The [method and licensing](astra-lab/README.md) describe all filters. Each score is a coarse intent match, including credit for a play or queue plan even if the recording is wrong, or recognizing mute as unsupported. These numbers are unsuitable for end-to-end accuracy.

|True group|Rows|0.6.0 offline|Narrow patch|Linear classifier|
|---|---:|---:|---:|---:|
|Play music|343|340|340|279|
|Ask about music|67|2|2|54|
|Volume up|26|0|3|13|
|Volume down|21|1|3|20|
|Mute|60|0|9|34|
|Other tasks|128|0|0|59|
|Total|645|343|357|459|
|Mean recall over groups||17.8%|23.8%|68.3%|

Always choosing music scores 343/645. The patch gained 14 cases with no coarse losses. The linear model misread 20 unrelated tasks as music, 22 as volume or mute and seven music requests as volume or mute. Of 235 high-scoring predictions, 213 were correct. Counting the raw action labels, 12 of 178 high-scoring action proposals were wrong. Four proposed music for another task, three proposed a volume change, two a pause, two a resume and one a skip. None were executed. **Do not let this model execute commands.** As a simulation, deferring only single-route fallback play plans with strong contrary evidence would have held 75, including one real music request and 74 non-play requests. This estimates a question opportunity. It does not show the user would understand the question or that an early guard can identify those cases before lookup.

[Full confusion matrices](astra-lab/confusions.txt) include the 48-row comparison. On the 16 music and information requests supported by every schema, the offline chain and patch each got 7, Apple's frozen Understanding.of got 8, and the classifier got 13. Over all 48 the scores were 8, 12, 8 and 34 respectively. Apple's current action schema has no volume, mute or explicit out-of-domain label. It proposed music on 19 of the 24 volume or mute turns. This measures the app's particular prompt and schema in isolation on Mac. The production chain would intercept some requests first.

Apple latency on the completed serial run was 2.41 s median and 4.52 s p90. The first attempt on the initial row stalled for about 76 seconds and was stopped. After a successful health check, all 48 ran individually with a fresh process, including that row. The timings exclude process startup and the stalled attempt. The 48 rows include just four examples per class per language.

## What to take

[One complete proposed patch](astra-lab/recommended.patch) adds a bounded bilingual parser, tests and a call in the orchestrator. It requires the complete frame, extracts volume direction or current/next/previous reference, and otherwise leaves the original request alone. The handler uses existing actions, protects several temporary exclusions and reports unsupported mute. It cannot implement muting, temporary filters, or broad conversation. Treat it as a narrow repair. [Changed development rows](astra-delta.tsv) show 14 fallback plans, three incorrect durable bans and one unintended skip replaced. The fake service saw 56 calls on those 18 rows before and zero after. The other 422 route traces stayed the same.

Six of the 14 new intent matches in the [original experiment](astra-lab/proposal.patch) were timed mutes. The timer parser strips the duration before routing. In four additional probes the first patch invoked two volume commands and skipped a song despite their time limits. The [additional guard](astra-lab/duration.patch) declines timed commands on this route. The revised patch preserved all 1,085 recorded paths and left playback unchanged on the four new cases. This was a post-score replay. The new route uses the existing in-memory turn history and adds no persistent logging or network calls.

[All 25 targeted XCTests passed](astra-lab/verification.txt), including 13 everyday request tests, five player command tests, four conversation tests, two parser tests and the probe. The Device panel could not see the new simulator, so I used only the project test runner. The optimized iOS arm64 parser object occupied 36,416 bytes before linking. This excludes the orchestrator and is only a size estimate.

The optional classifier is a 12-label linear model trained on 342 original examples using word and character features. The quantized weights occupy 393,216 bytes. Across ten passes over 645 inputs, optimized Swift on this Mac took 12/22/35 microseconds at p50/p90/p99 for the classifier and 7/11/17 for the bounded parser. These exclude model loading and orchestration. The first parser call including pattern setup took 1.31 ms. No physical phone, power, live-bridge latency, speech recognition, real catalog matching, UI or refill tests. The 20 ms phone target and app size delta are unverified.

## Boundary with the mind

1. Give each existing resolver a way to propose an action without executing it. Record the matched spans, verb, reference, placement, scope, negation, timing and clauses it did not consume. Honor an exact complete title, album, artist, lyric, number, time or command first. Preserve a question as read-only even on a failed lookup.
2. Resolve pronouns and ordinal choices against the current turn, previous track and displayed results. Resolve every clause before mutating anything. A correction supersedes the part it explicitly corrects. Ask a single question if targets conflict or a command lacks scope. For a ban require a resolved entity, durable scope and explicit consent. A model score alone can never authorize playback, memory, sharing, sensors or account changes.
3. Pass only a confirmed music wish to the mind, with the original music spans, must-have and excluded properties, soft preferences, current overrides, time, order and queue position. Keep the active specification for corrections and refills. The mind owns evidence, matching, sequencing and honest shortfalls. A novel style should survive intact even if it is absent from the current vocabulary.
4. Unknown text should stay local until the listener or a trusted resolver identifies the musical part suitable for search. Never hand a free-form private sentence to a provider. The small patch does not close this wider gap. Apple can help propose meaning locally when available. Run capability and scope checks again after any rewrite. No raw listener logging or remote classification.
