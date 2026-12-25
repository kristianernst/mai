# Hearing names in Juju

**Keep this as a phone trial.** On the held-out Mac test, the right name appeared on 77 of 192 requests, up from 71. Almost all the benefit was in Danish. English and song titles each slipped by one. We missed the goal of nine out of ten clean names, and a conservative reading of the controls misses the damage goal too. No phone was changed.

## What to integrate

Apply [lead.patch](lead.patch) from the project root and regenerate the project with XcodeGen. It has two independent hunks. The first uses `SpokenHints.make` to pair artists with titles from the first five near and twelve loved tracks, then include other artists and titles, then familiar artists, up to 100. It excludes Spotify tracks before reading names. The second asks for echo cancellation when [Apple reports support](https://developer.apple.com/documentation/avfaudio/avaudiosession/setprefersechocancelledinput%28_%3A%29) in the existing default-mode play-and-record session. It preserves ducking, headset routing and haptics. Both edits belong to the lead and are left unapplied.

With the old caller, the new recognizer still works, but the list passed into its local spelling check can include Spotify and run out of space before titles. No catalogue strings go to any speech model. Apply the patch before shipping. The lab used the proposed list order with a fixed, fictional, entirely non-Spotify profile. Neither microphone echo nor live-provider effects are in the scores.

## How it works

- One audio conversion, one Apple analyzer. Run English and Danish Dictation together when [both are installed](https://developer.apple.com/documentation/speech/dictationtranscriber/installedlocales). Prefer the system variety for live text. If just one is available, use it. If neither is installed, explain how to add one and keep the keyboard available. No silent asset installation on app foreground or on the first request.
- Only one stream supplies volatile words. At the end, favor a Danish request opening, with a confidence margin when both readings look grammatical. Keep alternatives aligned with their settled segments. Apple's general English transcriber supplies one more alternative if already installed and compatible. It never writes to the screen. The finished string goes once to the existing conversation view and DJ. The view already interpolates changed words. Apple can still revise its own partial text.
- The spelling check looks only at a complete name following a request such as “play”, “who sings”, “more by”, “no, I said” or “spil noget med”. It preserves the surrounding words. Exact matches come first, then a few spoken forms of stylized names. With low confidence it can use a close, unambiguous alternative or a phonetic match backed by spelling similarity. It checks the listener's list first, then the app's public StyleData and SongEarArtists names. Short guesses, conflicting alternatives and everyday commands usually pass through unchanged. It has no new network path. The existing DJ can still use the music service's search downstream. Its answer never rewrites the displayed request again.
- Audio is streamed and discarded. Only when spelling changes, the microphone input keeps the old and new **name** in RAM for one retry or 30 seconds. A repeated “no, I said…” can reject the correction. No audio, profile, transcript history, or identifier is logged by the feature.
- No changes to silence detection or the microphone format converter. The normal orchestration, typed input and provider choices remain the lead's.

## Frozen comparison

Synthetic audio only. Two 408-request halves were [frozen](bench/frozen.sha256) before tuning. The 48 names in each half are disjoint, including across spoken sentences. Every name occurs four times. Each half includes 216 nameless requests drawn from 54 phrases. The fictional profile was fixed before splitting, common to every request, and independent of the requested target. Names from the brief and some stylized spellings were known in advance. This tests unseen requests against a partly familiar catalogue, not discovery of unknown artists.

The first 24 shuffled clips per version were fed at wall-clock speed in 512-frame buffers. The rest were accelerated, with the same audio bytes in both arms. One scoring pass after locking the rules. See the [score report](results/summary.txt), [baseline](results/hidden-base.tsv), [candidate](results/hidden-candidate.tsv) and [input hashes](results/source.sha256).

| Hidden measure | Before | After |
| --- | ---: | ---: |
| Correct final name | 71/192 (37.0%) | 77/192 (40.1%) |
| Clean | 38/96 (39.6%) | 43/96 (44.8%) |
| Room reflections | 19/48 | 20/48 |
| Music | 8/24 | 7/24 |
| Chatter | 6/24 | 7/24 |
| English request | 63/128 | 62/128 |
| Danish request | 8/64 | 15/64 |
| Artist | 43/128 | 50/128 |
| Song | 28/64 | 27/64 |
| Right artist or title first in local search | 79/192 | 90/192 |
| Nameless requests transcribed exactly | 98/216 | 141/216 |
| Previously exact controls made wrong | — | 0/98 |
| Median first nonempty update from feed start | 824 ms | 825 ms |
| 90th percentile first update | 829 ms | 1,064 ms |
| Median end of last word to final text | 206 ms | 237 ms |
| 90th percentile end to final | 275 ms | 316 ms |
| Peak Mac runner RSS | 20.6 MiB | 24.8 MiB |
| Extra model download in app | 0 on equipped devices | 0 |

**Controls need a second look.** No newly inserted test target was detected. In a review of every changed control, two other requests became “Spil Morten” (096 and 383) and “talk less please” became “Call Lele” (237). Those baselines were already wrong. Count all three as possible new names and the rate is 3/216 (1.39%), above the requested 0.5%. These are final transcripts, not proof the DJ acted on them. “Call Lele” has no name slot in our correction rules. The held-out results were not used to add fixes.

**Scoring limits.** A final name counts as a contiguous whole-word match, ignoring case and punctuation, treating ampersand and “and” alike, retaining accents. A wrong surrounding command can still score. The search check strips a recognized request opening and calls the app's real in-memory `LocalCatalog.search` on 96 target fields with synthetic companion fields and 1,000 distractors sampled from the bundled song library. It checks the first result's artist or title. It does not test the live service, whole DJ, version of a recording, or playback. No private catalogue or guest account was needed.

First-update medians use 22/24 with nonempty updates in each arm. The end metric is measured from the trimmed speech endpoint, including 180 ms of tail before simulated release. The median change was +31 ms. The largest paired increase was 74 ms. All 22 observed first updates in each arm arrived before simulated release. This excludes the tap-to-end pause, opening hardware, SwiftUI rendering and app scheduling. Mac runner RSS is the largest of five process maxima and excludes Apple's service processes and accelerator memory. This was a shared Mac. Treat times as estimates. The Mac's approved Danish asset install had two ASR entries totaling 293,640,192 bytes of advertised download size in Apple's local asset catalogue. Actual transfer and iPhone asset size are unknown.

## Five examples from the hidden set

| Asked for | Before | After |
| --- | --- | --- |
| Agnes Obel | Night yeah I say I miss open | Nej jeg sagde Agnes Obel |
| Lukas Graham | Play Lucas Graham | Play Lukas Graham |
| Purple Rain | Who sings purple | Who sings Purple Rain |
| AC/DC | New ADC | Noget med AC/DC |
| Houdini | Spell Houdini | Spil Hot ni |

## Choosing the recognizer

The first 64 open clips contained 32 names and 32 controls. Today's configuration scored 10 names. The open trials with 0, 12, 40 and 100 reordered hints and far-field with 40 all scored 10. The hint-count comparison kept alternatives and confidence enabled. There was no observed accuracy threshold in this small sample. Feeding 12 hints into both languages took a median 408 ms after the accelerated feed versus 128 ms without, with 12 names right either way. Those are throughput probes only. Keep the list for matching and leave it out of the models. Separate analyzers with 100 hints often missed the second result within a 210 ms wait. The shared analyzer with an installed conversational English alternative scored 13/32, 11/32 local hits and 20/32 exact controls versus 10, 9 and 17. Using that conversational recognizer alone lost three previously exact controls.

The [custom language experiment](bench/Customize.swift) exported public example patterns and pronunciations. Apple's preparation failed with `SFSpeechErrorDomain Code=1`. The local speech service reported “Caller lacks write access to outDirectory” even in a signed test bundle. No accuracy claim or dependency. The model was not trained on a listener or Spotify.

**Skip a model download for now.** The multilingual [WhisperKit Core ML small package](https://huggingface.co/argmaxinc/whisperkit-coreml/tree/main/openai_whisper-small) is 486 MB, marked MIT, and OpenAI's [tokenizer](https://github.com/openai/whisper/blob/main/whisper/tokenizer.py) supports Danish. The separate [Transformers card](https://huggingface.co/openai/whisper-small) lists Apache 2.0. In [Argmax's published iPhone 16 run](https://huggingface.co/datasets/argmaxinc/whisperkit-evals-dataset/blob/main/benchmark_data/2026-12-18T010315_a2e6e62/iPhone17,3_openai_whisper-small_2026-12-18T012240Z_librispeech-10mins_0_84CDB2FE-A341-4A90-84E1-7B0881470B55.json) the 101 LibriSpeech clips ran at 14.6× real time, with 110 MB maximum sampled process memory and 24.8 s reported model loading including prewarming. Fourteen clips up to three seconds took a median 247 ms for inference. These are vendor measurements, not Juju, Danish names or total system memory. A second pass could use almost the entire extra time budget without proven gains. No third-party model was downloaded or tested. Require opt-in and a fresh unseen comparison before reconsidering.

## Verification and next gate

After scoring, an independent interruption probe found that releasing before a single buffer could hang indefinitely. The analyzer finished without closing the result streams. The [only post-score recognition-file change](results/after-scoring.patch) returns empty on an empty feed and cancels all readers on timeout. A Mac probe then completed all five cases, including empty finish, late buffers after cancellation, and a 1,024-frame finish. Seven focused XCTest cases passed on the Mac. The benchmark executables rebuilt from the delivered sources. The hidden half was not run again after this lifecycle fix. The generated synthetic audio has been removed.


A fresh XcodeGen project in the names lab built the app and test bundle with Swift 6 against the shared project as copied at 15:44 CET. [All 16 focused tests passed](results/simulator.txt) on the assigned iOS 27.2 simulator, seven new and nine existing conversation cases. The simulator was shut down. These checks cover matching, hint filtering, language selection, input lifecycle, format conversion and the fake-microphone orchestration. The live microphone, rendered correction and real music search remain unverified. The lead patch applies cleanly and the API signatures type-check for iOS 26. The app build did not apply that patch. Two unrelated lead files arrived after the lab refresh.

Phone checks need the owner's permission and device. Confirm both system languages are available, first-word and release timing under music, tap versus hold, actual speaker echo cancellation after activation, headset route changes, interruptions, memory pressure and whether the owner can see and correct the final name. Try real speech, especially Danish introductions to English titles. Do not retain audio. A fresh set is needed before tuning further.

See [the rerun instructions](bench/README.md) for reproduction and interpretation.
