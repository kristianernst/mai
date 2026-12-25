#!/bin/zsh
O=/tmp/mai-dance-bench; mkdir -p $O/songs.src; cp ${0:a:h}/songs.swift $O/songs.src/main.swift
nice -n 20 swiftc -O -swift-version 6 -target arm64-apple-macos26.0 ${0:a:h}/../../../Mai/Services/Motion/{PulseFinder,BeatClock}.swift $O/songs.src/main.swift -o $O/songs 2>&1 | grep error -A3; $O/songs $O/levels
