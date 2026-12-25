#!/bin/zsh
# Compile the exported networks in isolation. No model is added to the app.
set -euo pipefail
here=${0:a:h}
app=$here/../../../Mai
motion=$app/Services/Motion
work=${1:?Usage: compare.sh work-dir poses.json ...}
shift
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -O -swift-version 6 -D DEBUG "$motion"/{BodyPose,DanceMove,LeadReader,ScriptedDancer,MotionWindow}.swift \
    "$here/stress.swift" -o "$tmp/stress"
"$tmp/stress" "$work/stress.bin"
for model in "$app/Resources/DanceMotion.mlmodel" "$work"/candidates/*.mlmodel; do
    xcrun coremlcompiler compile "$model" "$tmp" >/dev/null
done
swiftc -O -swift-version 6 -D DEBUG -target arm64-apple-macos26.0 \
    "$motion"/{BodyPose,DanceMove,DancerReader,LeadReader,OneEuroFilter,MotionWindow,MotionClassifier,DanceGroup,ScriptedDancer}.swift \
    "$here"/{rendered,compare}.swift -o "$tmp/compare"
"$tmp/compare" "$work" "$work/scores.json" "$tmp" "$@"
python3 "$here/report.py" "$work"
