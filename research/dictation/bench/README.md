# Replaying the names test

Run from a fresh isolated copy on a muted Mac with Xcode 27.2 and Python 3.12. Exclude build, .git and bridge when copying. Do not start a bridge, play the clips, or use microphone input. Apple English (US) and Danish Dictation and the conversational English model were already installed when the comparison ran. The archived original contains its historical download behavior. The shell scripts check for installed Dictation first and stop if a language is missing. Do not add a language or model without the listener's consent.

The two legs must use the exact same WAV files. The label files are separate. The runner receives only the clip identifier, audio and a fixed hint list. Only synthetic requests and synthetic identification data are in the results. Adjust the test size by selecting a shorter **open** range for quick investigations. Do not tune on the published hidden half.

```sh
mkdir -p work
b=research/dictation/bench
swift "$b/check.swift"
uv pip install --target work/vendor --only-binary=:all: espeakng-loader==0.2.4 numpy==2.3.5
bash "$b/synthesize.sh"
bash "$b/build.sh"
work/cancel
# Once per leg in a fresh lab. Run sequentially. Budget several minutes for 816 trials.
bash "$b/holdout.sh" base
bash "$b/holdout.sh" candidate
python3 "$b/score.py" hidden work/hidden-base.tsv work/hidden-candidate.tsv > work/report.txt
python3 "$b/cleanup.py"
```

The held-out audio recipe was frozen before tuning. [The manifest hashes](frozen.sha256) must match. The [audio digest](../results/audio-digest.sha256) fingerprints the sorted list of WAV hashes on this machine. Apple voices and system model versions can change between machines. `holdout.sh` verifies every WAV against the local list before each leg and refuses to overwrite results. Any restart requires preserving the failed run separately. Cleanup removes only the generated file names under work. Keep synthetic clips only as long as needed for the comparison.

To check the archived tables without audio, run `python3 "$b/index.py"`, then `swiftc -swift-version 6 -parse-as-library "$b/Find.swift" work/LocalCatalog.swift work/Track.swift -o work/find`, `python3 "$b/corpus.py"`, and pass the two TSV paths from [results](../results/) to the scorer. For an independent new decision, use new names and controls.

## Open trials

```sh
# After synthesis and build, before cleanup
python3 "$b/variants.py"
swiftc -swift-version 6 -O -parse-as-library "$b/Run.swift" work/Variant.swift -o work/probe
swiftc -parse-as-library "$b/Customize.swift" -o work/custom
# Optional custom language model preparation failed on our Mac. Skip it on failure.
work/custom || echo "Custom model unavailable"
bash "$b/trials.sh"
python3 "$b/general.py"
swiftc -swift-version 6 -O -parse-as-library "$b/Run.swift" work/General.swift -o work/general
nice -n 20 work/general open work/40.txt 0 64 > work/open-general.tsv
nice -n 20 work/base open work/old.txt 0 64 > work/open-old.tsv
nice -n 20 work/candidate open work/new.txt 0 64 > work/open-final.tsv
python3 "$b/score.py" open work/open-{old,none,12,40,100,far,da,general,final}.tsv
```

## Interpretation

- Apple Samantha, Daniel, Karen and Sara were rendered using AVSpeechSynthesizer.write. The second engine is the eSpeak NG rule synthesizer in synchronous callback mode. Numbers 145/172/198/218 are requested words per minute for eSpeak, and map to slower through faster AVSpeech rates. Several stylized names have approximate spoken forms. These are synthetic stress cases, especially eSpeak in Danish and foreign names pronounced by a monolingual voice. No speakers are cloned.
- Clips are mono 22.05 kHz. Trim speech to 0.8% of its peak. Add 80 ms before and 180 ms after. For room conditions add six attenuated reflections from 19 to 160 ms. Mixed cases add a synthesized chord and kick or three overlapping synthesized speakers at 8, 12 or 16 dB speech-to-interference RMS. These are approximations, not measured acoustic rooms.
- The [fixed profile](corpus.py) supplies five near, twelve loved and thirteen recent/library tracks, plus the app's familiar artists. The initial caller orders all artists ahead of titles. The proposed caller interleaves nearby titles, then adds more artists and titles. A profile containing a name isn't evidence that someone asked for it.
- TSV columns in order are ID, clip duration, startup time, first update or -1, elapsed time after submitting the last buffer, final time relative to the trimmed endpoint, and the final text. Durations are seconds. Use only the first 24 shuffled hidden rows for timing in each version. The endpoint column for accelerated clips is meaningless. No live UI or app process was timed.
- [index.py](index.py) copies the app's unchanged search into the disposable lab, omits the unrelated opening-track DJ function and extracts the track fields and existing spelling-distance function. It never gives search results or test labels back to the recognizer. Search is a controlled comparison with every requested entity present. It cannot establish the quality of public search or the recording selected.
- [Source hashes](../results/source.sha256) refer to the scored recognizer. The [post-score diff](../results/after-scoring.patch) adds an empty-feed exit and cancels all readers on the existing timeout. To reproduce the scored code exactly, apply that diff in reverse only in a separate lab before rebuilding. Skip the empty-feed test in that historical variant, which can hang. No recognition setting or scoring logic changed.
