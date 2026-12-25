#!/bin/bash
set -euo pipefail
s=research/dictation/second
r=work/r2
nice -n 20 swiftc -swift-version 6 -O -parse-as-library "$s/Replay.swift" Mai/Services/Voice/Names/SpokenName.swift Mai/Core/Songs/{SongEarArtists,StyleData,SongTitle}.swift work/{Track,Likeness,SongLibrary,SongFacts}.swift -o "$r/replay"
test -f "$r/four.log" || cp research/dictation/results/second/regressions.txt "$r/four.log"
grep '^\[{' "$r/four.log" | "$r/replay" work/new.txt
