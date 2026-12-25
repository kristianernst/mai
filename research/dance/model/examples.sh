#!/bin/zsh
set -eo pipefail
here=${0:a:h}
motion=$here/../../../Mai/Services/Motion
out=$1
mkdir -p "$out"
swiftc -O -swift-version 6 -D DEBUG "$motion"/{BodyPose,DanceMove,LeadReader,ScriptedDancer,MotionWindow}.swift "$here/examples.swift" -o "$out/examples"
"$out/examples" 725 2600 "$out/train.bin"
"$out/examples" 891 360 "$out/validation.bin"
