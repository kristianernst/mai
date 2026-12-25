#!/bin/bash
set -euo pipefail
bench=research/dictation/bench
test "$(osascript -e 'output muted of (get volume settings)')" = true
mkdir -p work
python3 "$bench/corpus.py"
shasum -c "$bench/frozen.sha256"
swiftc -parse-as-library "$bench/Synthesize.swift" -o work/synthesize
for split in open hidden; do
    nice -n 20 work/synthesize "$split"
    PYTHONPATH=work/vendor nice -n 20 python3 "$bench/audio.py" "$split"
done
shasum -a 256 work/{open,hidden}-*.wav >work/audio.sha256
