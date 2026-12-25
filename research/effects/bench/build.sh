#!/bin/zsh
# Builds party.swift from the files the app uses, into /tmp/juju-effects-bench.
set -eo pipefail
here=${0:a:h}; app=$here/../../../Mai; out=/tmp/juju-effects-bench; C=$app/UI/Companion; mkdir -p $out/src
cp $here/party.swift $out/src/main.swift
nice -n 20 xcrun -sdk macosx metal -O2 $C/{Companion,Aura,Effects/Effects}.metal -o $out/juju.metallib &
nice -n 20 xcrun swiftc -j 4 -O -D DEBUG -swift-version 6 -target arm64-apple-macos26.0 $app/UI/Components/CompanionMotion.swift \
    $C/{CompanionLook,CompanionFrame,CompanionRig,CompanionPartner,DanceMoment,CompanionRenderer}.swift $C/Moves/*.swift \
    $C/Effects/{DanceEffects,TrunkShape,DancerLight,EffectsPicture,EffectsRenderer}.swift $app/UI/Dance/{DanceFloor,DanceSpot,DanceTurns}.swift \
    $app/Services/Motion/{BodyPose,OneEuroFilter,PulseFinder,BeatClock,DanceMove,DancerReader,LeadReader,DanceGroup,MotionWindow,MotionClassifier,ScriptedDancer}.swift $out/src/main.swift -o $out/party
wait
echo "$out/party $out/juju.metallib $app/Resources/Companion …"
