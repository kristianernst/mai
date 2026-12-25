# Juju request benchmark

Run this as the judge on the original Mac, from the project root. Supply the root of the version to measure.

```sh
python3 -B research/dj/judge/judge.py /tmp/juju-base-0.6.0
```

The default run is offline. It creates a disposable **Juju Lab Judge** simulator, runs the test target only, deletes that simulator, then prints the location of one private TSV. Never run this against a source tree that is not trusted with the holdout. The private panel, guest metadata, votes and audit files must remain under `/tmp/juju-judge`. The open cases and rubric are checksummed. The hidden file is bound to the hash alongside them. No holdout text, search queries or per-case results belong in the repository.

For a version that can issue new queries, add `--extend` on the first run. It records unseen keys on guest port 18766, then performs an offline replay. Share the cache only when both versions use the same bridge implementation. For a changed bridge supply a fresh `--bridge-id` on capture and repeat that ID on replay. The guest service must run the matching bridge. Candidate 1 uses the following command.

```sh
python3 -B research/dj/judge/judge.py --bridge-id candidate1 --extend /tmp/juju-candidate-1
```

For 0.7.1 use a separate bridge ID and the optional playlist controls. For a completely offline repeat use the first command below. Run `routes.py` with the three private output folders in version order, substituting the latest folder for a new build.

```sh
python3 -B research/dj/judge/judge.py --bridge-id candidate2 --list-probes /tmp/juju-candidate-2
cd /tmp/juju-judge/runs
python3 -B /Users/kristianernst/.t3/projects/mai/research/dj/judge/routes.py 20261223-083600-598797 candidate1 candidate2
```

By default online runs expect a **guest**, metadata-only service at port 18766. When running a private copy of the release bridge on a different loopback port, add `--guest-port "$PORT"` and choose a new bridge ID. The runner checks the guest API for search and, on releases that use it, topic lookup. A 404 on the latter would silently produce empty lists in the native client. Check the code in the running process as well. A matching API cannot guarantee an identical implementation.

### Public playlists and taste

The lab observes the path that opened playback in the 0.7.1 orchestrator. A **list** gets its opening order from a topic or year plan. The **mind** handles a steering request that proceeds past the initial lists and does not play a topic plan. DJ searches for tracks in public playlists still count as mind starts. **Other** covers paths outside those two hooks. A **silent** trial never hands off a new queue. A request with different paths across listeners is **mixed**. These labels concern the final turn. A later refill cannot change the opening route. Warning markers record queue and transition events. Speech is disabled.

`routes.py` groups the same requests on every build by their newest route. For each request, compare favorites up to the shortest returned length across all four listeners and all versions in the comparison. Sequence and membership counts require full windows for everyone. Divide peer sums by three. The optional [20 extra requests](list-probes.tsv) cover plain moods, occasions, decades, single years, charts and Christmas. They use the same four listeners and one seed per request. Their recordings and results are separate. They measure personalization only and never enter the 160-request grades.

Each key records the operation, literal query or seed ID, requested limit, ordered decoded metadata and failure status. The cache has a four-request ceiling and coalesces identical requests. On versions with playlist votes it also records the exact counts assigned to each style. Each trial has a separate catalogue instance. Both coalesced and replayed responses apply the same counts through the native `observe` method. The baseline hashes are checked before and after the test.

A replay miss invalidates the run. A backup artist search can depend on the order in which the first responses arrive, even with a warm cache. With `--extend` the runner archives that attempt, verifies and fetches the exact missing artist, playlist, related and topic lookups, captures affected trials and retries the entire panel up to ten times. Only a complete, offline XCTest replay earns a score. A recorded failure returned by the guest service stays in the tape and counts as a response. Rescoring checks the version's own response hashes. Corrections to reference data require rescoring all versions.

Add `--live` for the separate 24-request open latency sample. Normal app routing is enabled for this sample only. One request at a time, no local result cache. Check the shared model is responsive before starting, discard a congested run, and compare the number routed to the model and errors. Timing starts at submit and ends when the silent player receives the set. This omits the connection health check, playback network, decoder, audio and speech. The guest service may have a warm cache.

## What runs

The lab copies only the supplied app and project specification. The test target uses a mock session and in-memory secret store from the frozen tests. It substitutes a silent player, silent voice, empty lyrics, in-memory taste and an isolated settings suite. Each profile has six synthetic favorite recordings. No account, Spotify data, microphone, owner history or audio is used. Artist searches are ordinary catalog queries. No synthetic track ID is sent to related search.

The primary reproducible benchmark uses the Swift heuristic engine throughout. The original 0.6.0 run forced this engine. The revised lab leaves `forceAgentOverride` nil and makes the Apple model unavailable outside live timing. This preserves the app's choice of engine, including named styles and session limits. Cloud calls are blocked. Unexpected model calls fail the main panel. The real orchestrator handles typed steering, follow-ups, selection, queue sanitization and refills. A test extension accelerates song endings, triggers proactive refill with one or zero songs queued, waits for it, then calls the native advance handler. It stops at exhaustion or 30 songs. The lab seeds the existing random artist tie breaks identically across profiles. It does not simulate wall time between songs, the monitor's retry delay, a locked phone, or time spent listening. Songs 9–30 measure position. The actual refill offsets and additions are logged separately.

The TSV groups all trials by split, language, category, profile and case. A case row covers all four profiles. Counts ending in `_n` are returned tracks or actual transitions. The three windows overlap at song one. For each, hit + miss + unknown = n. Divide by the requested capacity for fill. `vocal_n` includes explicit no-vocals slots. `vocal_unknown` lacks voice evidence. `five_in_eight` counts sets with five appearances within any eight. `changed_first` and `changed_eight` count prompts, across the four profiles. Compare own favorites with `peer_sum / 3` over exactly the same returned songs. Matched-only versions end in `_fit` and `_fit_sum`. See RULES.md for judgments. The private JSON audit records decision, unresolved or contradicted terms and references for every slot.

## Evidence

Wikidata [structured facts](https://www.wikidata.org/wiki/Wikidata:Licensing) use title and performer, recording or song type, style, language and earliest cited publication. Album rows are excluded. The [LRCLIB v2 metadata endpoint](https://lrclib.net/docs) supplies instrumental or lyrics-presence flags. A match requires title, artist and duration within two seconds. Only a synchronized lyric flag counts as positive vocal evidence from this source. An unsynced text flag on a Bill Evans piano-trio title raised a false-positive concern in the pilot. Plain text alone is counted under unresolved and shown separately. No lyrics or streams are fetched. A database flag can miss samples, backing voices or miscredited versions. The named track sources in references.tsv supplement that cache. The other annotations are two passes by the same judge on shuffled artist/title lists with prompt, profile, position and build concealed. Only intersecting labels count. These are judgments from musical knowledge, never a claim of independent human raters or listening to these recordings.

These references belong to the test only. The scorer does not consult the app's facts or use its search provenance to decide a match. If expanding evidence, collect it for the union of both versions, retain the two randomized annotations and rescore both. Missing coverage remains unknown. Preserve the private directory through the comparison. A machine reboot or cleanup of /tmp may remove it.

Run the scorer tests with `python3 -B research/dj/judge/test_judge.py`.

## Repeatability

A judge with the T3 panel already bound to this exact disposable device can pass `--device "$JUDGE_UDID"` and must close and delete their own simulator afterward. No other simulator name is accepted. The one-command path creates and cleans up its own XCTest destination. For the later paired comparison use `python3 -B research/dj/judge/rescore.py /tmp/juju-judge/runs/BASE /tmp/juju-judge/runs/CANDIDATE` after any evidence update. Both evidence hashes must agree. Each run also has the source hash and the hashes of all search keys actually used. Exclude an incomplete run. The score sheet is produced only after a complete app run and checks of the common response manifest.

Run `paired.py` with the same two directories as `rescore.py` to print the matched slot counts, separating missing positions from undecided recordings. Flow uses pairs that reached 30 songs on both builds. Taste variation by membership excludes mere changes to sequence and requires all four profiles to fill the window on both builds. Matched vocal and favorite counts use only positions occupied on both. Divide the peer sums by three. A profile-specific peer sum counts how often the three other profiles heard that listener's favorites.

Only `--extend` or `--live` can contact the guest bridge through the test provider. The metadata helper is a separate collection step. It requests titles, matches artists locally and limits requests. Use the same evidence snapshot for all versions. It cannot resolve every title. Keep all private files on this host.
