#!/bin/bash
set -eu
bench=research/dictation/bench
swift "$bench/check.swift"
python3 "$bench/index.py"
python3 "$bench/hints.py"
cp "$bench/Original.swift" work/SpeechTranscription.swift
flags=(-swift-version 6 -O -parse-as-library)
nice -n 20 swiftc "${flags[@]}" "$bench/Run.swift" work/SpeechTranscription.swift -o work/base
nice -n 20 swiftc "${flags[@]}" "$bench/Find.swift" work/LocalCatalog.swift work/Track.swift -o work/find
nice -n 20 swiftc "${flags[@]}" -D CANDIDATE "$bench/Run.swift" Mai/Services/Voice/SpeechTranscription.swift \
    Mai/Services/Voice/Names/SpokenName.swift Mai/Core/Songs/{SongEarArtists,StyleData,SongTitle}.swift work/Track.swift work/Likeness.swift work/SongLibrary.swift work/SongFacts.swift -o work/candidate
nice -n 20 swiftc "${flags[@]}" "$bench/Cancel.swift" Mai/Services/Voice/SpeechTranscription.swift \
    Mai/Services/Voice/Names/SpokenName.swift Mai/Core/Songs/{SongEarArtists,StyleData,SongTitle}.swift work/Track.swift work/Likeness.swift work/SongLibrary.swift work/SongFacts.swift -o work/cancel
