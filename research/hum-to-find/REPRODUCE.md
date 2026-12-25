# Reproduction and provenance

The two Swift files needed to try the offline matcher are Hum.swift and Tests.swift. In this directory on a Swift 6 Mac, with a fresh temporary directory and no playback or device access, run the following. All commands here are CPU only. During gaming use a background shell as below and defer model downloads. These commands reproduce the local checks. Nothing in the app target needs to change.

```sh
taskpolicy -b nice -n 20 /bin/zsh -f
export TMPDIR="$(mktemp -d /tmp/humlab.XXXXXXXX)"
export HOME="$TMPDIR" CLANG_MODULE_CACHE_PATH="$TMPDIR/clang" SWIFT_MODULECACHE_PATH="$TMPDIR/swift"
export OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MKL_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1
export PYTHONDONTWRITEBYTECODE=1 TOKENIZERS_PARALLELISM=false RAYON_NUM_THREADS=1
shasum -c FREEZE.sha256
swiftc -swift-version 6 -O -whole-module-optimization -num-threads 1 -j 1 Hum.swift Tests.swift -o "$TMPDIR/tests"
"$TMPDIR/tests"
swiftc -swift-version 6 -O -whole-module-optimization -num-threads 1 -j 1 Hum.swift Bench.swift -o "$TMPDIR/bench"
python3 evaluate.py dev
python3 evaluate.py test
python3 evaluate.py text
```

The Python scripts use Python 3.12 and NumPy 2.3.5. Input to the Swift harness is a local pipe of floats, never a microphone. The development command compares confidence settings on seed 99 only. Final seed 8753 was run once per method. Do not select settings on the reported results. Benchmark latency includes computation, excludes serializing the diagnostic reply, and omits capture and loading. Background contention varies. The shell should be outside the temporary directory when it is cleaned up.

## Prototype boundary

Move only Hum.swift for a later experiment. The caller supplies mono floats, holds confirmed templates in RAM and owns permissions, capture, cancellation and deletion. This example assumes at least two previously confirmed, distinct template IDs. It does not record, play, store or transmit anything.

```swift
func proposedSong(samples: [Float], confirmed: [String: Hum]) -> String? {
    guard let query = Hum(samples: samples) else { return nil }
    return query.search(confirmed).suggestion
}
```

For teaching, construct a Hum from a separately authorized phrase and only insert a non-nil result in the dictionary after confirming the song ID. Discard samples after extraction. Clear the dictionary on reset. The code has no persistence or automatic microphone lifecycle. A production integration needs to own those explicitly and keep diagnostic ranks out of logs.

## Optional research checks

For a personal, noncommercial replication only, check the dataset and model licences again before any requests. Do not bundle the assets or outputs. No account, external inference, remote Python code, sound player or full audio archive is needed.

* [HumTrans from dadinghh2](https://huggingface.co/datasets/dadinghh2/HumTrans/tree/c3c8504280cbdef0f00bb8119f16f034bea2bd9f) is marked [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/). Use only for noncommercial research with attribution. This experiment takes short prefixes, resamples, extracts pitch or computes temporary vectors and discards the clips. The source labels 500 works, 1,000 segments and 14,614 recordings. The filename codes separate performances. No MIDI, names, demographics, original commercial recordings or listening history are needed. Do not infer consent for a product library. The card for [MTG-QBH](https://www.upf.edu/web/mtg/mtg-qbh?p=DOWNLOAD) points to licence terms inside its archive. The [MLEnd sample page](https://mlenddatasets.github.io/hums_whistles/) did not establish a clear recording grant for this use. Neither was downloaded.
* [CREPE](https://github.com/marl/crepe) is a music pitch estimator. The [torchcrepe conversion](https://github.com/maxrmorrison/torchcrepe) is [MIT](https://github.com/maxrmorrison/torchcrepe/blob/master/LICENSE). The tiny.pth weight file is 1,962,363 bytes, Git blob 18d881163b9f7ddf8daf0709c75cf204f5570da5. Verify the blob ID before deserialization. evaluate.py checks this and uses PyTorch 2.9.1 CPU, weights_only=True. The NumPy forward pass uses the published convolution, pooling and normalization layout and a local weighted pitch estimate. Its pitch differed by at most 0.000012 semitone from the matching PyTorch operations on the first development hum at the same 20 ms hop. For testing we economized to a 100 ms hop, repeating each estimate five times. This comparison measures that configuration, not every possible decoder or hardware backend.
* [Google DeepMind EmbeddingGemma 2](https://huggingface.co/google/embeddinggemma-2/tree/f9972ac22e696a105c482202646979e33e4b5a1e) is public under [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0). The script uses Transformers locally with model code from the package, no repository code. The optional audio test requests the same bounded public prefixes again, never uploading any clip. Text alone needs no dataset. The checkpoint must be present in the scratch directory first.

Download only when the game is absent. A full ZIP would be 14.7 GB. The following requests only its central directory and checks its byte count. Real audio retrieval refuses a non-range response. Use a valid CA bundle as needed, for example the one from certifi. Do not bypass certificate checks.

```sh
export SSL_CERT_FILE="$(python3 -m certifi)"
curl -qfsSL --max-filesize 1900000 --range $((0x36b38cdd7))-14685583594 'https://huggingface.co/datasets/dadinghh2/HumTrans/resolve/c3c8504280cbdef0f00bb8119f16f034bea2bd9f/all_wav.zip' -o "$TMPDIR/index"
test "$(wc -c < "$TMPDIR/index" | tr -d ' ')" = 1796884
curl -qfsSL --max-filesize 2050000 https://raw.githubusercontent.com/maxrmorrison/torchcrepe/master/torchcrepe/assets/tiny.pth -o "$TMPDIR/tiny.pth"
python3 evaluate.py neural
python3 evaluate.py real
```

Use a temporary Python environment with the listed dependencies. Keep all caches in the scratch directory. The following is for the separate large model check, when the Mac is clear. Stop if the game starts during downloads.

```sh
base=https://huggingface.co/google/embeddinggemma-2/resolve/f9972ac22e696a105c482202646979e33e4b5a1e
mkdir -p "$TMPDIR/gemma"
for name in config.json processor_config.json preprocessor_config.json tokenizer_config.json chat_template.jinja tokenizer.json model.safetensors
do
  if pgrep -x LeagueofLegends >/dev/null; then break; fi
  curl -qfsSL --max-filesize 1490000000 "$base/$name" -o "$TMPDIR/gemma/$name" || break
done
echo "197a32965d4b1105faf060417baa899e193fb73cd401f42ec9295234d5553d79  $TMPDIR/gemma/model.safetensors" | shasum -a 256 -c -
export HF_HUB_OFFLINE=1 HF_HUB_DISABLE_TELEMETRY=1
python3 gemma.py check
python3 gemma.py text real arranged
```

Inspect the scratch directory and remove only that run's downloads, caches and binaries after use. The original run checked the game at each 4 MiB during the large model download, and used no GPU. Repeating the work is optional.

## Reproducibility limits

The hashes in FREEZE.sha256 cover the protocol and fixtures fixed before development, the matcher locked before final runs, and the later Gemma extension fixed before Gemma rankings. They are integrity checks, not independent timestamps. The first public fetch required setting the CA bundle. A partial WAV read then ended on an odd byte before the first score. The final harness ignores the trailing half sample and allows up to three attempts for transport errors. The pre-repair evaluate.py SHA-256 was b28d7a0c2371c7fc31826cf6e65739e17cf8aaa20206ce486287fe37dc5e7b03. No ranking or selection rule changed. ZIP prefixes cannot verify a whole member's CRC. We checked response range, local header, name, sample format and rate. The same 448 KiB limit applies with or without the game. All audio stays in temporary process memory. No claims of secure memory erasure.

## Environment and licences

Original generated fixtures and prompts live in fixtures.py and gemma.py. No music sample pack or third-party lyrics were used. Swift 6.4.2 and Foundation came from the existing Apple toolchain. Python (PSF), [NumPy](https://numpy.org/doc/stable/license.html) (BSD), [PyTorch](https://github.com/pytorch/pytorch/blob/main/LICENSE) (BSD-style), curl and certifi (MPL 2.0 CA bundle) were already available. Dependencies fetched for local evaluation came from [PyPI](https://pypi.org/), isolated under the scratch directory. Package metadata and upstream licences give the following inventory. No wheels are distributed.

| Licence | Downloaded packages |
|---|---|
| Apache 2.0 | transformers 5.27.1, huggingface-hub 2.8.0, safetensors 0.8.0, kernels 0.19.3, [tokenizers](https://github.com/huggingface/tokenizers) 0.23.3 (1.0.0 also fetched, superseded before inference) |
| Apache 2.0 and CNRI-Python | regex 2026.12.19 |
| BSD 3-Clause | httpx2 and httpcore2 2.18.1, click 8.5.1, idna 3.22 |
| MIT | truststore 0.10.5, h11 0.16.0, anyio 4.16.0 |
| PSF 2.0 | typing-extensions 4.16.0 |
