# Personal mixes · 23 December 2026

**Keep the new learner off by default.** The frozen replay strongly favours song-level taste, especially for different situations and blends. Random feedback moved in both directions. The original 128-listener comparison fell slightly. The planning ceiling is unverified. Supplying no knowledge keeps the existing fit for comparison. No UI, storage or permission changes were made.

## What changes with song knowledge

- A first mix starts with a qualifying core pick from a liked artist, then recent artists, then the best core candidate if the library is empty. A different artist sharing the recording's musical cues can follow. A song with common ground and a known change can come third. With no evidence the usual arc continues. New feedback influences the next plan. Nothing rewrites a queued choice.
- Pinning a request still goes first after bans. With an anchor, a nearby recording gets first chance at the next slot even if the provider returned a novelty song first. Radio uses the current track on refill. Neither path pulls a cooled-down recording out of reserve. This can only improve the supplied pool.
- The last three deliberate discovery outcomes all being skips within a day reduces the exploration target to two in eight, with ordinary backfill when supply is thin. A heart on a discovery ends the streak. An explicit discovery request retains its own quota.
- A fitted model exposes at most three musical patterns backed by at least two hearts, with counts of labelled plays, hearts and early skips. A finish is counted for evidence only in the song-aware arm. Repeated deliberate votes on a recording are collapsed to the last one in the pattern counts. A detected reversal displays the newer evidence. These counts describe the fitted sample, not the complete play journal.

## Wiring for the lead

1. **Play start.** In MaiOrchestrator.setActiveTrack, capture TasteMoment(multimodalContext.currentSnapshot()) only for eligible learning sessions. Pass it through TasteMemoryStore.recordPlayStart into an optional Codable field on PlayedTrackRecord, for example JSON encoded Data. When absent, decode to TasteMoment(). Use the situation at the time of playback. Never fill gaps from the current route or activity at fit time. No raw motion, brightness, route name or location enters the model.
2. **Fit.** In TasteMemoryStore.fitIfCurrent, add moment to LocalTasteModel.Example. Preserve the existing oldest-first order, off-main fitting, revision check and expiry. Filter disallowed or unknown provenance before constructing examples. PlayedTrackRecord.trainingTrack currently hardcodes YouTube Music, so restore the true provider before passing a track to song knowledge. The model also checks allowsLearning on input, prediction and neighbour lookups. Keep the same immutable offline knowledge snapshot for fitting and serving. Invalidate the cached fit after changes to permissions, facts, corrections, account, unheart or deletion.
3. **Serve.** Carry knowledge on DJContext or inject it at each call. Pass knowledge to DJCandidateRanker.rankAndMix in OnDeviceFoundationAgent.swift at the two autonomous planners, planMoodSet, handleDirectRequest and radioTracks, and in LocalCatalog.openingTrack. CloudAPIAgent.resolvePlan also calls the local ranker. Keep all taste data and facts outside cloud prompts and tools. Keep pinDirectRequestFirst true for exact requests. Pass firstMix true only on the initial undirected autonomous mix, not on refill. If the fast path starts one track before ranking more, supply that seed as context.currentTrack on refill. The first-mix three-track arc needs a pool of at least three. Pass a real indexed implementation of SongKnowledge when available. CrateKnowledge is only an artist fallback and does a linear scan on every lookup.
4. **Review and correct.** Show model.insights with row.title and row.evidence. Show saved corrections separately by pattern.name, with undo. Copy the model into the next snapshot after editing. Persist only the explicit corrections dictionary for that local learning scope if the listener chooses to keep it. Pass it back to every refit. A wrong pattern zeroes the learned adjustment of matching songs, including overlapping cues. Only boosts matching songs in the named situation and zeroes that adjustment elsewhere, including missing context. These are preference controls. Existing artist scores, a direct request or limited supply can still choose the song. Use bans for hard exclusions.

~~~swift
let example = LocalTasteModel.Example(track: track, kind: kind, discovery: discovery,
                                      date: playedAt, moment: savedMoment)
var model = LocalTasteModel.fit(examples, now: now, knowledge: knowledge,
                                corrections: savedCorrections)
model.corrections[row.id] = .wrong
model.corrections[row.id] = .only(.running)
model.corrections[row.id] = nil  // undo
context.taste.localModel = model
let mix = DJCandidateRanker.rankAndMix(candidates: candidates, context: context,
                                       reason: .autonomous, knowledge: knowledge, firstMix: true)
~~~

5. **Deletion.** Clearing a correction removes that entry. Forgetting the underlying choices requires deletion from the ledger and a fresh fit. Clear saved corrections and replace the in-memory model with LocalTasteModel() on reset, withdrawal and account removal. Keep evidence, corrections and candidate facts local. No new durable state is written here. Avoid learning or surfacing callbacks in a private session.
6. **Other sources of feedback.** In TasteMemoryStore.snapshot, remove the completed-to-artist bonus in the new arm. In recordSignal remove discovery warming on completion, make a later heart the full single +0.06, and exclude disallowed plays from all preference and curiosity updates. Keep exposure cooldowns separate. The old profile may already include finish-driven warming, so reset or recompute it on transition. Update the old curiosity tests alongside that store change. Keep the existing provider guard before any fabricated trainingTrack and scope recordSignal by provider and occurrence. An interruption is not a deliberate skip. These upstream effects are outside this patch and outside the controlled replay.

## Evidence

All data are original synthetic fixtures. No media or external listener data were used. The frozen generator, metric and thresholds are in FREEZE.md. The two versions use identical candidate metadata, order, retrieval scores and source buckets. The challenger additionally sees the supplied song facts. Each row uses 128 listeners, the same seeds across rows, and 40 held-out recordings by new artists. Higher NDCG@8 puts more relevant recordings near the beginning. Global uses the challenger without situation data. SE is the paired standard error against the incumbent. Top one counts a relevant opener.

| History | Incumbent | Global | Proposed | Change ± SE | Wins / losses | Top one old → proposed |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Stable | .5102 | .8671 | .8687 | +.3584 ± .0194 | 121 / 5 | 70 → 126 |
| Situation | .5045 | .5013 | .7499 | +.2454 ± .0190 | 108 / 13 | 61 → 109 |
| Reversal | .4948 | .7266 | .6944 | +.1997 ± .0217 | 100 / 24 | 64 → 95 |
| Four-song detour | .5238 | .7808 | .8041 | +.2803 ± .0206 | 110 / 14 | 67 → 113 |
| Random | .5138 | .5080 | .5008 | −.0130 ± .0194 | 54 / 61 | 76 → 65 |
| Passive | .5017 | .5017 | .5017 | 0 | 0 / 0 | 66 → 66 |
| Three plays | .5039 | .5517 | .5517 | +.0478 ± .0093 | 71 / 23 | 67 → 78 |
| Two-genre blend | .2381 | .7670 | .7411 | +.5029 ± .0168 | 127 / 0 | 29 → 120 |

**Random feedback remains inconclusive.** The initial drop is within the earlier research margin of .02 on point estimates. It misses literal no loss and 83 of 128 queues changed from neutral. After that result, I fixed a separate replication of 1,024 random listeners and changed no scoring. It went from .49317 to .51108, +.01791 ± .00620 SE. Do not interpret that as learning real preferences from noise. Passive queues were identical to neutral in all 128 cases. Every queue had eight distinct artists by construction. Discovery totals and change counts are in results.txt.

The result depends on facts being available and predictive. In this generator 8% of facts are absent, about 15% of training situations are absent, a single situation axis matters at once, and deliberate feedback is unusually frequent. The simulator does not model retrieval quality, real attention, correlated sensors, dynamic exposure feedback or private sessions. Situations helped substantially in their target population but cost .032 on reversal and .026 on blends versus global. With no song facts at all, an additional direct-fit diagnostic using the old 64-seed generator and empty song knowledge gave .890 stable, .610 reversed, .835 detour and .518 random, against .917, .701, .899 and .477 for the old fit. Do not switch a poorly covered library to this model. This diagnostic bypassed SwiftData. The unchanged default in the full Mac ledger replay reproduced all 14 original development and regression output rows exactly.

## Why this model

The challenger counts hearts and early skips by weighted genres, feel, sound, pace, energy, a genre pair and pace plus genre. Artist guesses carry less weight. It shrinks towards neutral, compares a pattern with this listener's usual heart rate and uses a short confidence ramp. A situation needs at least four deliberate votes and opposing evidence elsewhere. A recent reversal requires sustained disagreement between predicted and observed rankings. Weak long histories can abstain. A song without matching facts can fall back to the existing metadata model trained on active choices only. The total adjustment stays within ±0.35. No embeddings, network fetch, background service or persisted model were added.

A development trial using only global choices scored .463 on situational listeners versus .807 with context. A blanket rule requiring good earlier prediction accuracy discarded too many situational preferences, reducing that score to .564. The final support check looks for evidence within individual situations as well. These are development observations on 16 seeds. The predeclared comparison above is separate.

## Verification and reproduction

- Swift 6 strict concurrency on the iOS simulator SDK, app module and test source type-check in an isolated copy. The two ranking files already belong to the app target. New helper types are grouped in LocalTasteModel.swift so installing them does not require the project to change mid-build. Regenerate the project with XcodeGen for the new test file.
- Mac SwiftPM fixture with the actual domain, ranking, song protocol, Crate, Direction, in-memory SwiftData store and XCTest. 33 tests passed, including 8 new tests, 11 original model tests, 12 original ranker tests and both original replay tests. Omitted the iOS-only route and monitoring checks and the test requiring the whole radio agent. The duration part of the mixed route test ran. ConversationHistory was an unused stub. The new tests cover evidence, context, correction, undo, reset, invalid data, Spotify exclusion, blends, active plus passive history, requests, bans, cooldown, opening, radio and discovery fatigue.
- **Open** simulator execution, timing and integration. League of Legends was running during verification. The isolated simulator named Mai Taste was created while the game was absent, never booted and deleted. The build guard skipped xcodebuild after the game resumed. No GPU work, audio, phone, owner history, API or bridge use. No device or human-listener claim. Existing timing numbers do not clear the 5% gate. After wiring, compare PlanningBenchmarks on the frozen control and the integrated arm on the same quiet machine at normal priority, including ordinary, stressed, radio and populated knowledge. Run TasteReplayBenchmarks separately for cold fits. Repeat with feedback and using identical snapshots and prepared facts. Reject a repeatable increase above 5%. An unmodified benchmark with empty knowledge cannot clear that gate.

From the repository root, use a fresh scratch directory. The control patch applies only to scratch copies and verifies both original SHA-256 values. The pure Swift driver reads the real domain types and substitutes an empty conversation. There is no SwiftData or retrieval in the new held-out comparison. The script prints raw per-listener rows to the scratch files. The two outcome scripts verify sample identities before summarising. Background these commands if gaming and run one at a time.

~~~sh
scratch=$(mktemp -d)
bash research/taste/restore.sh "$scratch"
bash research/taste/build.sh "$scratch" base
bash research/taste/build.sh "$scratch" new
"$scratch/base-replay" --held-out > "$scratch/old"
"$scratch/new-replay" --held-out --global > "$scratch/global"
"$scratch/new-replay" --held-out > "$scratch/new"
python3 research/taste/compare.py "$scratch/old" "$scratch/global" "$scratch/new"
"$scratch/base-replay" --random-check > "$scratch/old-random"
"$scratch/new-replay" --random-check > "$scratch/new-random"
python3 research/taste/random_check.py "$scratch/old-random" "$scratch/new-random"
~~~

The final combined model file reproduced the same 1,024 held-out rows in each of the proposed and global arms byte for byte. SHA-256 of the delivered sources follows.

    fd8b30191e4a75c96b68eaa3b1082efa138e6a5c30fe9986a9199f8c7f225a4b  Mai/Core/Ranking/DJCandidateRanker.swift
    c1e24cfcff653aef4f4b8915ffb5517352ca01a2994f35558091eeb7b558d15a  Mai/Core/Ranking/LocalTasteModel.swift
    c29b9996fec1dee5889fce4f8766acfbd78c2f85c893f5f68e504873bb99ffae  MaiTests/TastePersonalizationTests.swift
