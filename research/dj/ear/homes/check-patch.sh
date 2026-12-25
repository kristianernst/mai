#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../../.."
dir=research/dj/ear/homes
mkdir -p base/optional/Mai/Core/Songs
cp Mai/Core/Songs/StyleBook.swift base/optional/Mai/Core/Songs/
patch -s -d base/optional -p1 < "$dir/new-beat.patch"
taskpolicy -b nice -n 20 swiftc -swift-version 6 -j 1 -O -whole-module-optimization -parse-as-library \
    base/Track.swift Mai/Core/Songs/{SongEarContract,SongTitle,ArtistHomes,StyleData}.swift \
    base/optional/Mai/Core/Songs/StyleBook.swift "$dir"/Probe.swift -o base/optional-test
base/optional-test --new-beat
