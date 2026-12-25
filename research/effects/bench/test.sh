#!/bin/zsh
# Runs EffectsTests natively on the Mac, without a simulator.
set -eo pipefail
app=${0:a:h}/../../..; out=/tmp/juju-effects-bench/tests; mkdir -p $out/Effects.xctest/Contents/MacOS
flags=(-Onone -g -D DEBUG -swift-version 6 -target arm64-apple-macos26.0); C=$app/Mai/UI/Companion
echo 'enum AgentState: Equatable, Sendable { case idle, playing, paused, listening, thinking, speaking }' > $out/AgentState.swift
nice -n 20 swiftc $flags -O -enable-testing -emit-module -emit-library -static -module-name Mai -emit-module-path $out/Mai.swiftmodule -o $out/libMai.a $out/AgentState.swift \
    $app/Mai/Services/Motion/{BodyPose,OneEuroFilter,DanceMove,DancerReader,LeadReader}.swift $app/Mai/UI/Dance/DanceSpot.swift $app/Mai/UI/Components/CompanionMotion.swift \
    $C/{CompanionLook,CompanionFrame,CompanionRig,CompanionPartner,CompanionRenderer,DanceMoment}.swift $C/Moves/*.swift $C/Effects/{DanceEffects,TrunkShape,DancerLight,EffectsPicture,EffectsRenderer}.swift
F=$(xcrun --sdk macosx --show-sdk-platform-path)/Developer
nice -n 20 swiftc $flags -module-name EffectsTests -emit-library -Xlinker -bundle -I $out -L $out -lMai -F $F/Library/Frameworks -I $F/usr/lib -L $F/usr/lib \
    -Xlinker -rpath -Xlinker $F/Library/Frameworks -Xlinker -rpath -Xlinker $F/usr/lib $app/MaiTests/EffectsTests.swift -o $out/Effects.xctest/Contents/MacOS/Effects
/usr/libexec/PlistBuddy -c "Clear dict" -c "Add :CFBundleExecutable string Effects" -c "Add :CFBundleIdentifier string com.mai.effects.tests" -c "Add :CFBundlePackageType string BNDL" $out/Effects.xctest/Contents/Info.plist >/dev/null
nice -n 20 xcrun xctest $out/Effects.xctest 2>&1 | grep -E "error:|Executed|failed" | sort -u
