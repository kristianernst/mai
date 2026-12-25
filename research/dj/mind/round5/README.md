# How the queues were compared

The original is the 0.8.0 source copy from 15:10 CET on 23 December. The revision includes the lead’s updated direction type and the proposed list calls. The [source checksums](files.tsv) cover the files delivered by the mind. No private judge cases, streaming, user history or accounts were used.

## What was measured

[The panel](panel.tsv) has 80 open requests (O), 20 fresh requests (F), 20 published list probes (L) and six fresh lists (P). The last group probes list selection directly, including phrases the app could normally route to a named style. Each runs with four synthetic sets of six favorite artists, in the order blues, rock, pop and beats. All have the same location setting and no recent history before setup. For a follow-up, first select two songs, mark them heard, set the second as current and apply the correction or change. The probe does not test speech or a conversational model.

Both planners used the same saved guest answers. The planner makes its own calls, chooses the opening and adds more until it reaches 30, five consecutive empty pages or 24 batches. Only music inside the request counts. The retry budget is identical on both builds to separate supply from the lead’s changes. No fallback to a nearby style, warnings, player, transition or radio graph is simulated. The list branch uses the corresponding selection code with no banned artists or other restrictions. It fixes source order for years and supplies the whole pool to test membership. It does not simulate list timeouts. The original sometimes chooses among its first four and concurrent source completion can also change individual results.

[Results](results.tsv) contains one row per set. [The timing data](timing.tsv) and [the fixed-delay control](fixed-delay.tsv) are separate. One row of results covers one request and listener. First and later mean position one and positions 9–30. Four listeners can hear the same song. The figures count positions unless marked distinct.

## How to read evidence

An exact artist and title join after folding case, accents and punctuation can earn support for the requested style from the pre-existing withheld [editorial check](../../ear/challenge.psv) or the recording tags in [the Wikidata extract](../../ear/inputs/wiki.gz). A documented subgenre supports its parent. Jazz alone never establishes bebop. For blends and qualifiers this measures one requested style only. No credit comes from search rank, a playlist, an artist profile or the planner’s probability. A different edition often goes uncounted. No title-only duration inference is made. The independent editorial set is small. The Wikidata facts overlap with the ear’s inputs, so this is a check on the evidence the planner selected, not an independent accuracy score.

In the table, reference and wiki are the two sources. Union counts either once. Catalogue adds direct local genre labels. Release records a Discogs master join. Any includes all four, even release-level context that can mislead on a varied album. Flags are regression probes for the public examples, including Sigur Rós as an ambient lead, Miles Davis’s modal recording, and the two vocal cautions. They are neither exhaustive nor blind. The public report describes the source for each correction in [items 3, 4 and 7 and the voice section](../../judge/RESULT-2.md). Timed words and sampled dialogue are cautions. No assumption is made that every word flag is a full vocal.

The judge’s public table has counts by request and build. It has no ordered recording pairs with the 352 historical unknown decisions. Its hidden half was out of scope. An eight-song spot check of the guest credits for two no-voice requests gave names and writers but no usable vocal roles, so no additional credit came from those calls. A precise count for the historical 352 would require the judge to join its own decisions to additional evidence. The [matched comparison](../HANDOVER.md) uses a new, directly identifiable set of positions.

## Repeat in a disposable copy

Use a Mac with Swift 6, the app dependencies and the guest service on port 18766. Run from a fresh project copy, with the original 0.8.0 source tree at the supplied path. The probe compiles the production planner and public metadata decoder. It includes the protocol declarations it needs and an inert replacement for an unrelated tool type.

```zsh
dir=research/dj/mind/round5
zsh "$dir/build.zsh" original /path/to/0.8.0
zsh "$dir/build.zsh" revised .
zsh "$dir/run.zsh" original
zsh "$dir/run.zsh" revised
```

Replay each command until both missing files are empty. Capture adds missing searches to the same local pool using at most four workers. Public catalogue results change. The small reports are included here and the guest snapshots stay in the lab. Do not run probes concurrently in one directory.

```zsh
zsh "$dir/run.zsh" original delayed
zsh "$dir/run.zsh" revised delayed
python3 "$dir/audit.py" original revised
python3 "$dir/matched.py"
```

For service timing run the live mode followed by the round number, e.g. `zsh "$dir/run.zsh" revised live 1`. Run the other build on the same round. Reverse order on round two. Then start with the original and reverse again for rounds three and four. Summarize with `python3 "$dir/timing.py" 1 2 3 4`. Requests are serial. Each has up to four HTTP connections. Time runs from entry to the opening plan until the selected songs return. It includes local ranking, excludes streaming and excludes late results retained for refills. The reported slowest network call can finish after the plan returns. The separate controlled run gives all artist lookups 490 ms and public playlists 3.2 s, in parallel without a connection cap. These delays are illustrative. No live result was used as the fixed-delay number.

## Native verification

All 212 selected tests passed on a new iOS 27.2 simulator with the shared project refreshed and the lead patch applied in the disposable build copy. The first run exposed a weak favorite beating a better-supported release and a short Christmas list falling through to a different subject. Both received fixes and passed. The simulator was removed afterwards. The unpatched caller still needs the lead patch to retain that short list. The simulator did not exercise the owner’s phone or audio output.

For a fresh integration test start in a disposable copy, apply the patch there, supply the ID of an owned simulator and check that the Mac is muted.

```zsh
git apply --no-index research/dj/mind/round5/lead.patch
/opt/homebrew/bin/xcodegen generate
suites=()
for suite in RoundThreeTests RequestedSetTests DJCandidateRankerTests MoodShelfTests SongEarTests WordingTests TalkingTests SetEvidenceTests EarProviderTests LocalCatalogTests ListeningLimitsTests SongIdentityTests SongLibraryTests SongFactsTests LocalTasteModelTests
do
  suites+=("-only-testing:MaiTests/$suite")
done
taskpolicy -b nice -n 20 xcodebuild -jobs 4 -project Mai.xcodeproj -scheme Mai \
  -destination "id=$DEVICE_ID" -derivedDataPath "$PWD/DerivedData" \
  -parallel-testing-enabled NO test "${suites[@]}"
```
