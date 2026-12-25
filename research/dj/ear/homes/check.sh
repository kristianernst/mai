#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../../.."
mkdir -p base
dir=research/dj/ear/homes
printf 'struct Track { var artist: String }\n' >base/Track.swift
sources=(base/Track.swift Mai/Core/Songs/{SongEarContract,SongTitle,ArtistHomes,StyleBook,StyleData}.swift)
speed=(taskpolicy -b nice -n 20 swiftc -swift-version 6 -j 1 -O -whole-module-optimization -parse-as-library)
"${speed[@]}" base/Track.swift Mai/Core/Songs/SongTitle.swift "$dir"/Fold.swift -o base/fold
python3 -B "$dir"/pack.py "$@"
python3 -B "$dir"/expect.py
"${speed[@]}" "${sources[@]}" "$dir"/Probe.swift -o base/check
cp Mai/Resources/Songs/ArtistHomes.bin base/
base/check
mkdir -p base/empty
cp base/check base/empty/
rm -f base/empty/ArtistHomes.bin
base/empty/check --empty
head -c 11 base/ArtistHomes.bin >base/empty/ArtistHomes.bin
base/empty/check --empty
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
taskpolicy -b nice -n 20 xcrun swiftc -swift-version 6 -j 1 -target arm64-apple-ios26.0 -sdk "$sdk" -typecheck "${sources[@]}"
python3 -B "$dir"/test_rules.py
if [[ $# -eq 0 ]]; then
    python3 -B "$dir"/report.py
    for report in audit.tsv coverage.tsv lists.md; do
        cmp "$dir/$report" "base/$report"
    done
    shasum -a 256 -c "$dir"/SHA256SUMS
fi
