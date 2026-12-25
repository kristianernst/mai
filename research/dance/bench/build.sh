#!/bin/zsh
# Builds the Mac benches from the files the app uses. Usage: build.sh [read|vision|film|moves|count|turns]…
set -eo pipefail; setopt extendedglob
here=${0:a:h}; app=$here/../../..; out=${DANCE_BENCH_OUT:-/tmp/mai-dance-bench}
mkdir -p $out
xcrun coremlcompiler compile "$app/Mai/Resources/DanceMotion.mlmodel" $out >/dev/null
flags=(-O -D DEBUG -swift-version 6 -target arm64-apple-macos26.0)
motion=($app/Mai/Services/Motion/{BodyPose,OneEuroFilter,PulseFinder,BeatClock,DanceMove,DancerReader,LeadReader,DanceGroup,MotionWindow,MotionClassifier,ScriptedDancer}.swift)
companion=($app/Mai/UI/Companion/{CompanionLook,CompanionFrame,CompanionRig,CompanionPartner,CompanionRenderer,DanceMoment}.swift $app/Mai/UI/Companion/Moves/*.swift $app/Mai/UI/Components/CompanionMotion.swift $app/Mai/UI/Companion/Effects/^EffectsCanvas.swift~*.metal)
floor=($app/Mai/UI/Dance/Dance{Spot,Floor,Turns}.swift)
names=($@); (( $#names )) || names=(read vision film)
jobs=()
for name in $names; do
    mkdir -p $out/$name.src; rm -f $out/$name; cp $here/$name.swift $out/$name.src/main.swift
    case $name in
        read) more=($floor $companion) ;;
        count|turns) more=($floor $companion) ;;
        vision) more=($app/Mai/Services/Motion/PoseEstimator.swift) ;;
        film|moves) more=($companion $floor)
            metal=($app/Mai/UI/Companion/{*,Effects/*}.metal); [[ $(ls -t $metal $out/companion.metallib 2>/dev/null | head -1) != $out/companion.metallib ]] && xcrun -sdk macosx metal -std=metal3.2 -O2 -I $app/Mai/UI/Companion $metal -o $out/companion.metallib 2>/dev/null & ;;
    esac
    nice -n 20 swiftc $flags $motion $more $out/$name.src/main.swift -o $out/$name & jobs+=($!)
done
for job in $jobs; do wait $job; done
wait
