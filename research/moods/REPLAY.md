# Repeating the measurements

## Exact replay, no network

From the repository root, run

```sh
cd research/moods
shasum -a 256 -c FREEZE.sha256
shasum -a 256 -c DATA.sha256
python3 check.py
python3 report.py
python3 planning.py
python3 integration.py
python3 blind.py 1 1 240
python3 blind.py 2 1 240
```

The report reads only the frozen cases, answers and two score sheets. The last two commands print the anonymous answers in the order they were scored. A new judge can replace the two text files in a private copy using SCORE.md. The display suppresses featured credits and common video and remaster suffixes. The full titles and credits remain in answers.jsonl. There is no model request, login, build or live call in this replay. Each JSONL row in catalog.jsonl is a response keyed by the exact path and query, with HTTP status and elapsed time. Artwork is omitted. Each answer has the original request ID, the ranked choices, call trace and seconds. A missing first track means no new playback choice.

## Running the app probe

These steps are for a **fresh separate lab** under /tmp/mai-lab-moods on a compatible Mac with Xcode 27.2, XcodeGen, the Metal toolchain, Apple Intelligence enabled, and a dedicated test simulator. The generator writes a disposable XCTest file in that lab. Never run the generator in the project root. Copy the project without build, .git, or bridge. Copy only server.py, test_server.py, mp4_header.py, stream_window.py and requirements.txt into the lab's bridge directory. Do not copy credentials, .env, cookies or a music account. Use a fresh Python 3.12 environment with the bridge requirements and pytest. The recording used ytmusicapi 1.12.4. Start from a saved 0.5.0 checkout matching BASE.sha256. The initial song library had SHA-256 a4fa64d75a89105dee742b974e55f8542f841a1a69aee43c52a8f688ebd2af8e. Apply patches/frozen.patch on top of these original sources for the new arm only. It adds the exact evaluated MoodShelf.swift. Do not mix the later ranker, song table or patches/agent.patch into this experiment. The bridge patch is backward compatible with existing searches. To check the exact benchmark sources after patching, run `shasum -a 256 -c research/moods/LOCK.sha256`. A later integration with the lead's work can change these hashes.

Use the original sources for the frozen arm, including the matching reader. The shared tree is being edited in parallel and the baseline was uncommitted, so use the captured answers for exact replay if the old sources are unavailable. In the fresh lab, the recorder starts offline by default. In a separate shell run

```sh
env -i HOME="$PWD/bridge" PATH="$PATH" MAI_WARM_NEW_RELEASES=0 bridge/.venv/bin/python research/moods/catalog.py
```

It listens on loopback 18777, delays hits by the frozen response time, and prints MISS and returns 503 for unseen calls. The bridge sees only song search, related and new-release routes. To collect an entirely new sample in a fresh copy without the catalog and answers JSONL files, use --live. Use the same recorder across all arms. The scripts use one case at a time, a four-connection ephemeral session, a four-request server gate and only metadata. Count all calls, including shared hits and setup, against the 1,500-call project cap. Do not run multiple live probes at once.

In the test shell, run the following for each arm, removing only the generated MaiTests/BlindProbe.swift between runs. For old use the original app without the new MoodShelfTests or DirectionFit tests and pass old to probe.py. For new use patches/frozen.patch and leave out the later unit tests. The server needs patches/bridge.patch for live playlist requests. Use the assigned destination UUID in MOODS_DEVICE_ID.

```sh
python3 research/moods/probe.py new
/opt/homebrew/bin/xcodegen generate
taskpolicy -b nice -n 20 xcodebuild -jobs 4 -project Mai.xcodeproj -scheme Mai -derivedDataPath "$PWD/DerivedData" \
  -destination "id=$MOODS_DEVICE_ID" -parallel-testing-enabled NO test \
  -only-testing:MaiTests/BlindProbe -only-testing:MaiTests/PlanningBenchmarks
```

BlindProbe.swift.in preserves the silent test adapted from the original UseCaseProbe. It is installed in its own file for replay so later changes to UseCaseProbe cannot change the port, speech settings or lyrics mock. It uses a fresh in-memory profile, 14 catalog matches, four likes, no account, mocked speech, mocked lyrics and a silent provider that records the instant the app calls playSet. Setup for a current song finishes before measurement. Use `python3 research/moods/plain.py` for direct search. Only in a fresh run without answers.jsonl, run `python3 research/moods/pack.py` to pack the three scratch directories. Stop only the recorder you started.

The exact replay is the ranked output plus judgments. Rerunning the planner is a different experiment. Crate shuffles, Foundation Models, cold starts, the date, scheduling, and network races can change choices and cause missing requests in a closed catalog. The app probe gives elapsed time through selection on the simulator, excluding media resolution, buffers, speech and sound. It does not measure phone playback onset.

## Planning and integration checks

The matched runs used the original and candidate test runners from separate DerivedData directories. Run them sequentially, with the old runner first. Set RUNNER to the corresponding Mai simulator .xctestrun in Build/Products and use the same test destination for both.

```sh
taskpolicy -b nice -n 20 xcodebuild -jobs 4 -xctestrun "$RUNNER" -destination "id=$MOODS_DEVICE_ID" \
  -parallel-testing-enabled NO test-without-building -only-testing:MaiTests/PlanningBenchmarks \
  -test-iterations 3 > matched.log 2>&1
grep 'MAI_PLANNING_BENCHMARK_JSON ' matched.log | cut -d' ' -f2- > fresh-results.jsonl
```

A complete run has 27 rows per arm. See planning.py for the summary. Keep new runs separate from the archived files. For the integration smoke, leave out BlindProbe and use the same build command as above with only MoodShelfTests, ConversationTests, SongClueTests and PlanningBenchmarks. Run the bridge tests from a disposable guest bridge directory with pytest-asyncio installed as well as pytest and the bridge dependencies.

```sh
env -i HOME="$PWD" PATH="$PATH" MAI_WARM_NEW_RELEASES=0 PYTEST_DISABLE_PLUGIN_AUTOLOAD=1 \
  .venv/bin/python -m pytest -p pytest_asyncio.plugin -q test_moods.py test_server.py \
  -k 'playlist or votes or bad_lists or search or catalog or token_auth_enforced or access_logs'
```

## Checking the later integration

Use the delivered ranker, Swift files, new library and reader together with patches/agent.patch and patches/bridge.patch. The recheck uses the same silent test with a URLProtocol fixture in place of HTTP. It serves only exact matches in catalog.jsonl. Unseen requests return an error and print FIXTURE MISS. Do not compare elapsed time from this pass against the delayed responses in the blind experiment. The extra MoodPools test takes the first song from each group of 20 in the song team's pools.tsv, twice. It uses the real ranker with an empty history, then adds RecordShop and leaves everything else alone. It joins fit labels only after both choices. These pool labels come from a different model evaluation and are not user feedback.

In a fresh /tmp/mai-lab-moods with the integrated app under merged, research/moods and research/song-knowledge/pools.tsv at the lab root, run

```sh
python3 research/moods/recheck.py
cd merged
/opt/homebrew/bin/xcodegen generate
taskpolicy -b nice -n 20 xcodebuild -jobs 4 -project Mai.xcodeproj -scheme Mai -derivedDataPath "$PWD/DerivedData" \
  -destination "id=$MOODS_DEVICE_ID" -parallel-testing-enabled NO test \
  -only-testing:MaiTests/BlindProbe -only-testing:MaiTests/MoodPools
cd ..
python3 research/moods/recheck.py pack
python3 research/moods/integration.py
```

Use a copy without an existing ranked.tsv or integration.jsonl for that regeneration. The last command also works on the archived results without any build.

### Repeating only the ranker study on a Mac

From an integrated lab copy, the following commands need no simulator or live service.

```sh
zsh research/moods/pools.zsh > fresh.tsv
cmp fresh.tsv research/moods/mac-results.tsv
python3 research/moods/integration.py
```

The script takes the app's complete ranker, taste model, song sources, Crate, Direction, RecordShop and table. It extracts the required model declarations and test track helper, omitting unused conversation rendering, SwiftData persistence and UI. The Mac version of Crate does not launch iOS playlist retrieval. All 1,100 pool positions are already specified. It checks the bundled count of 29,057 keys at startup. The table contains 12,625 songs with all three new cues.


The final integrated suite combined the two replay tests with MoodShelfTests, DJCandidateRankerTests, SongLibraryTests, ConversationTests, LocalDJIntegrationTests, LocalAgentEvaluationTests, RecommendationSafetyTests, LocalTasteModelTests, PlanningBenchmarks, SongClueTests, RecallTests, SongFactsTests and SongIdentityTests. The isolated rerun used the existing test products and no source changes.

```sh
taskpolicy -b nice -n 20 xcodebuild -jobs 4 -project Mai.xcodeproj -scheme Mai -derivedDataPath "$PWD/DerivedData" \
  -destination "id=$MOODS_DEVICE_ID" -parallel-testing-enabled NO -collect-test-diagnostics never \
  test-without-building -only-testing:MaiTests/LocalAgentEvaluationTests/testFallbackRecoveryOnSparseCatalogAndSlowNewReleasesLatencyBound \
  -test-iterations 3
```
