#!/bin/zsh
set -eo pipefail
setopt extendedglob
[[ -d .lab/frozen && -d Mai/Core/Songs ]] || { echo "Run in a lab copy with frozen guest results"; exit 1; }
mkdir -p .lab/swift
cp research/dj/mind/join/Survey.swift.in .lab/swift/Refill.swift
python3 research/dj/mind/join/instrument.py
cp Mai/Resources/Songs/*.bin .lab/swift/
{ echo 'import Foundation'
  sed -n '/^private struct YTMTrackDTO:/,/^}/p; /^private struct YTMTrackListResponse:/,/^}/p' Mai/Services/Music/YouTubeMusicProvider.swift | sed 's/^private struct/struct/'
} > .lab/swift/DTO.swift
sed -n '1,8p' Mai/Core/Memory/TasteMemory.swift > .lab/swift/Signals.swift
sed -n '1,88{ /fetchCredits/!p; }' Mai/Core/Protocols/EngineProtocols.swift > .lab/swift/Agents.swift
sed -n "1,39p" Mai/Services/Music/SpotifyAccount.swift >> .lab/swift/Signals.swift
echo "extension Track {" >> .lab/swift/Signals.swift; sed -n "/^    var playerTitle:/,/^}/p" Mai/UI/Components/SongStageCardView.swift >> .lab/swift/Signals.swift
sed -n "1,312p" Mai/Services/Agent/SongClue.swift >> .lab/swift/Signals.swift
taskpolicy -b nice -n 20 swiftc -O -parse-as-library -o .lab/swift/refill .lab/swift/Refill.swift .lab/swift/DTO.swift -whole-module-optimization -swift-version 6 -strict-concurrency=complete -target arm64-apple-macos26.0 -module-name Mai Mai/Core/Songs/*.swift Mai/Core/Ranking/*.swift~*/RequestedSet.swift .lab/swift/{RequestedSet,MoodShelf}.swift Mai/Core/Models/DomainModels.swift Mai/Services/Agent/{DJLine,Direction,Crate,FollowUp,RecordShop,SongRequest,TimedSet,PlayerCommand,Understanding,OnDeviceFoundationAgent}.swift .lab/swift/{Signals,Agents}.swift > .lab/mac.log 2>&1 || { head -50 .lab/mac.log; exit 1; }
