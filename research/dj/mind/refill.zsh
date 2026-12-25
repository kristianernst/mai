#!/bin/zsh
set -eo pipefail
[[ "$PWD" -ef /tmp/juju-lab-mind && -s .lab/open.tsv && -d .lab/frozen ]]
mkdir -p .lab/swift
cp research/dj/mind/RefillProbe.swift.in .lab/swift/Refill.swift
cp Mai/Resources/Songs/SongLibrary.bin .lab/swift/
{ echo 'import Foundation'
  sed -n '/^private struct YTMTrackDTO:/,/^}/p; /^private struct YTMTrackListResponse:/,/^}/p' Mai/Services/Music/YouTubeMusicProvider.swift | sed 's/^private struct/struct/'
} > .lab/swift/DTO.swift
sed -n '1,8p' Mai/Core/Memory/TasteMemory.swift > .lab/swift/Signals.swift
sed -n '1,86p' Mai/Core/Protocols/EngineProtocols.swift > .lab/swift/Agents.swift
sed -n "1,39p" Mai/Services/Music/SpotifyAccount.swift >> .lab/swift/Signals.swift
echo "extension Track {" >> .lab/swift/Signals.swift; sed -n "/^    var playerTitle:/,/^}/p" Mai/UI/Components/SongStageCardView.swift >> .lab/swift/Signals.swift
sed -n "1,312p" Mai/Services/Agent/SongClue.swift >> .lab/swift/Signals.swift
taskpolicy -b nice -n 20 swiftc -parse-as-library -o .lab/swift/refill .lab/swift/Refill.swift .lab/swift/DTO.swift -whole-module-optimization -swift-version 6 -strict-concurrency=complete -target arm64-apple-macos26.0 -module-name Mai Mai/Core/Songs/*.swift Mai/Core/Ranking/*.swift Mai/Core/Models/DomainModels.swift Mai/Services/Agent/{DJLine,Direction,Crate,FollowUp,RecordShop,SongRequest,MoodShelf,TimedSet,PlayerCommand,Understanding,OnDeviceFoundationAgent}.swift .lab/swift/{Signals,Agents}.swift > .lab/mac.log 2>&1 || { head -50 .lab/mac.log; exit 1; }
taskpolicy -b nice -n 20 .lab/swift/refill
