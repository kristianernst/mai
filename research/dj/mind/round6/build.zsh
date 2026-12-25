#!/bin/zsh
# Run from a disposable copy with the candidate sources and the evaluation files.
set -eu
name=${1:?original or revised}
case "$name" in
    original) flags=(-D EARLIER) ;;
    revised) flags=() ;;
    *) exit 2 ;;
esac
sourceRoot=${2:-.}
src=$sourceRoot/Mai
dir=research/dj/mind/round6
tmp=.lab/$name-bin
mkdir -p $tmp .lab/frozen
cp $dir/Probe.swift.in $tmp/Probe.swift
cp $src/Resources/Songs/*.bin $tmp/
# Keep only the real DTOs and the declarations used by the planner. The
# MusicTool placeholder is never constructed and the probe cannot call find.
{ echo 'import Foundation'
  sed -n '/^private struct YTMTrackDTO:/,/^}/p; /^private struct YTMTrackListResponse:/,/^}/p' $src/Services/Music/YouTubeMusicProvider.swift | sed 's/^private struct/struct/'
} >$tmp/DTO.swift
awk '/MARK: - Voice Output Protocol/ {exit} !/fetchCredits/ {print}' $src/Core/Protocols/EngineProtocols.swift >$tmp/Agents.swift
echo 'struct MusicTool: Sendable {}' >>$tmp/Agents.swift
{
  sed -n '1,8p' $src/Core/Memory/TasteMemory.swift
  sed -n '1,39p' $src/Services/Music/SpotifyAccount.swift
  echo 'extension Track {'
  sed -n '/^    var playerTitle:/,/^}/p' $src/UI/Components/SongStageCardView.swift
  awk '/^struct PastSongs/ {exit} {print}' $src/Services/Agent/SongClue.swift
} >$tmp/Signals.swift
sed -n "/^struct RecallPlay:/,/^}/p" $src/Core/Recall/ListeningJournal.swift >>$tmp/Signals.swift
mix=($src/Services/Agent/Mix/*.swift(N))
nice -n 15 swiftc "${flags[@]}" -parse-as-library -o "$tmp/probe" $tmp/{Probe,DTO,Signals,Agents}.swift \
    "${mix[@]}" -whole-module-optimization -swift-version 6 -strict-concurrency=complete -target arm64-apple-macos26.0 -module-name Mai \
    $src/Core/Songs/*.swift $src/Core/Ranking/*.swift $src/Core/Models/DomainModels.swift \
    $src/Services/Agent/{MoodShelf,Years,Crowd,DJLine,Question,Direction,Sequence,Occasion,Topic,Crate,FollowUp,RecordShop,SongRequest,TimedSet,PlayerCommand,Understanding,OnDeviceFoundationAgent}.swift
