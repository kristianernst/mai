# Reproducing the second dictation test

Use an isolated copy on a muted Apple silicon Mac. The synthetic audio is temporary. Do not copy recordings, keys, real libraries or account data into this lab. Do not run these commands against the phone. The original measurements used macOS 27.2, Swift 6, Python 3.12.10, NumPy 2.3.5, Transformers 4.57.1, tokenizers 0.22.1, PyTorch 2.9.1, huggingface-hub 0.36.0, safetensors 0.6.2 and eSpeak NG loader 0.2.4. The small Python overlays and FluidAudio source revision are in [setup.sh](setup.sh). Leave English and Danish dictation enabled. The installed voices included Sara, Daniel, Moira, Samantha, Mónica, Jacques, Anna and Alva.

## Preparation

Run from the root of a fresh lab copy with an empty work directory. Write the new score files in that copy only. The setup command requires explicit permission for 1,912,031,110 bytes of model files. It verifies pinned Hub objects, uses the ASR portion of FluidAudio without its optional text normalizer, TTS or diarization, and builds the two comparison executables. The extra packages, models and compilation products stay out of the app. A cold Swift build can take several minutes. The MLX tools run offline and the Swift models load from disk. The guest search must be running on the loopback address in [search.py](search.py).

```bash
set -euo pipefail
s=research/dictation/second
r=work/r2
test "$(osascript -e 'output muted of (get volume settings)')" = true
mkdir -p "$r"
uv pip install --target work/vendor --python "$(command -v python3)" --only-binary=:all: espeakng-loader==0.2.4
bash "$s/setup.sh" --download-for-local-test
bash "$s/audio.sh" dev2 test2
```

[freeze.py](freeze.py) writes two deterministic 456-row manifests, split within language and type before synthesis. Their checksums and those of both fixed hint lists are in [frozen.sha256](frozen.sha256). No target is shared between halves or carried over from round one. The control inventory includes earlier phrases and new ones. Controls in one half are disjoint from the other half. Synthesis has duplicate variants by design. Each name has one clean spliced take with a locally appropriate voice for the name and a 65 ms gap, one clean single-voice take, one room take and one room take over music or chatter. A spliced take is a diagnostic. Two different voices are an artificial discontinuity. Neither the pronunciation nor intelligibility was verified by a native listener. The other three use a single voice, including English voices saying Danish names and vice versa. A new macOS voice release can change the samples.

## Development and one held-out evaluation

Development used the first 144 shuffled dev2 clips. The initial Parakeet probe used FluidAudio's default thresholds. To reproduce it, omit the thresholds argument from the local scratch probe, rebuild, and use the dev2 command only. Restore the checked-in probe and rebuild for the stricter trial on the first 58 and for test2. Qwen with the prompt is called qwen. The unprompted version is qwenauto. Never send these words to cloud speech recognition. All searches below are separate synthetic music catalogue lookups through the guest copy. Search results can change.

```bash
bash "$s/apple.sh" first dev2 144
bash "$s/run.sh" dev2 144 whisper qwen qwenauto para
python3 "$s/search.py" dev2 first whisper qwenauto
python3 "$s/combine.py" dev2 second service whisper qwenauto para

bash "$s/apple.sh" original test2 456
bash "$s/apple.sh" first test2 456
bash "$s/run.sh" test2 456 whisper qwenauto para
python3 "$s/search.py" test2 original first whisper qwenauto plain para
bash "$s/blind.sh"
mkdir -p "$r/published"
mv research/dictation/results/second "$r/published/"
python3 "$s/score_once.py"
python3 "$s/check_controls.py" --run
```

Run long model and online batches only when the machine is free. The first 16 Apple items per arm are paced. The others run accelerated. The original recognizer and its 100 original-style hints are independent of round one's recognizer. The latter logs both final Apple readings with their alternatives and confidence **in the synthetic tester only**. The second version replays those observations, which keeps the input identical and isolates the decision. There is no utterance logging in the app. The output files refuse overwrite. Keep a new run separate from the published results.

The per-clip music search adapter strips the frozen command prefixes, accepts short bare candidates, and skips absent or unsafe terms. A missing term or an empty result is a miss. It never uses the target to cut a term, add an artist or choose a result. It deduplicates identical terms across systems and retains the first five artist/title pairs in the scratch cache. The first result is scored literally against the requested artist or title, with punctuation, case, artist credits and remaster suffix normalization. An artist request is independent of the recording. A title request can match another recording of that title. This is a real search ranking test with a fixed query adapter, not execution of every branch in the DJ. The app wiring only reads results the DJ already requested. A separate challenge checks all controls with synthetic repeated exact spellings, skips the app's generic pointer “en sang” and checks the remaining eligible bare terms against guest search. It must not be used to send unfiltered controls anywhere.

## Earlier misses

The 60-row review is an audit of old errors. To reproduce the recordings, use the first test's [corpus and synthesis](../bench/synthesize.sh) and the original published [Apple outputs](../results/hidden-candidate.tsv). Recreate the entire original half in order, as eSpeak output is stateful. Verify the WAV hashes against the first run when available. Run with the models still present and the Mac muted.

```bash
cp research/dictation/results/hidden-candidate.tsv work/hidden-candidate.tsv
python3 "$s/audit.py"
PYTHONPATH=work/vendor python3 "$s/phones.py" > "$r/phones.tsv"
PYTHONPATH="$r/py" python3 "$s/samples.py" $(sed 's/^/work\//;s/$/.wav/' "$r/audit.ids")
for m in qwen whisper; do
    PYTHONPATH="$r/py" HF_HOME="$PWD/$r/hf" TOKENIZERS_PARALLELISM=false nice -n 20 python3 "$s/mlxbench.py" "$m" none $(cat "$r/audit.ids") > "$r/audit-$m.tsv"
done
if pgrep -x LeagueofLegends; then exit 2; fi
nice -n 20 "$r/probe/.build/release/Probe" $(cat "$r/audit.ids") > "$r/audit-para.tsv"
python3 "$s/review.py"
```

The annotations in [review.py](review.py) are manual readings of the original evidence. Reassess them if the clips or transcripts differ. The layout preserves what each model wrote independently. No listener or recognizer was told the answer.

## Cleanup

Discard the scratch copy including model weights, audio, derived samples, its temporary caches and dependencies. Keep only the written results. When working in a shared lab remove only the files this run produced. The phone needs no third-party package or new model.
