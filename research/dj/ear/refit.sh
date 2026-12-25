#!/bin/bash
# Compile the original Swift normalizer, rebuild the measured-pace control, then retrain offline.
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1 OPENBLAS_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1
root=$(cd "$(dirname "$0")/../../.." && pwd)
ear="$root/research/dj/ear"
work=$(mktemp -d /tmp/ear-fit.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
cd "$work"
mkdir base
cp "$ear"/inputs/*.gz base/
awk '/^struct LyricLine:/ {exit} {print}' "$root/Mai/Core/Models/DomainModels.swift" >base/WithTrack.swift
cat "$root/Mai/Core/Songs/SongTitle.swift" >>base/WithTrack.swift
swiftc -j 1 -O -swift-version 6 base/WithTrack.swift "$root/tools/songs/main.swift" -o base/normalize
python3 "$root/tools/songs/build.py" --baseline --normalizer base/WithTrack.swift base/Baseline.bin
python3 "$ear/fit.py"
cmp base/SongEar.bin "$root/Mai/Resources/Songs/SongEar.bin"
cmp base/StyleData.swift "$root/Mai/Core/Songs/StyleData.swift"
cmp base/artists.tsv "$ear/artists.tsv"
