#!/bin/zsh
set -eo pipefail
here=${0:a:h}
app=$here/../../../Mai
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun coremlcompiler compile "$app/Resources/DanceMotion.mlmodel" "$out" >/dev/null
swiftc -O -swift-version 6 -target arm64-apple-macos26.0 \
    "$app"/Services/Motion/{BodyPose,DanceMove,DancerReader,LeadReader,OneEuroFilter,MotionWindow,MotionClassifier,DanceGroup,PulseFinder,BeatClock}.swift \
    "$app"/UI/Dance/Dance{Spot,Floor,Turns}.swift "$app"/UI/Components/CompanionMotion.swift \
    "$app"/UI/Companion/{CompanionLook,CompanionFrame,CompanionRig,CompanionPartner,DanceMoment}.swift "$app"/UI/Companion/Moves/*.swift \
    "$here/replay.swift" -o "$out/replay"
"$out/replay" "$@"
