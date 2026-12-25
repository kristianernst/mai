#!/bin/zsh
# Runs the dance tests that need no simulator, natively on the Mac. test.sh [Class or Class/test]…
set -eo pipefail
here=${0:a:h}; app=$here/../../..; out=${DANCE_TEST_OUT:-/tmp/mai-dance-bench/tests}; mkdir -p $out/Dance.xctest/Contents/MacOS
mkdir -p $out/Dance.xctest/Contents/Resources
xcrun coremlcompiler compile "$app/Mai/Resources/DanceMotion.mlmodel" $out/Dance.xctest/Contents/Resources >/dev/null
flags=(-Onone -g -D DEBUG -swift-version 6 -target arm64-apple-macos26.0)
echo 'enum AgentState: Equatable, Sendable { case idle, playing, paused, listening, thinking, speaking }' > $out/AgentState.swift
nice -n 20 swiftc $flags -O -enable-testing -emit-module -emit-library -static -module-name Mai -emit-module-path $out/Mai.swiftmodule -o $out/libMai.a $out/AgentState.swift \
    $app/Mai/Services/Motion/{BodyPose,OneEuroFilter,PulseFinder,BeatClock,DanceMove,DancerReader,LeadReader,DanceGroup,MotionWindow,MotionClassifier,MotionPace,ScriptedDancer}.swift $app/Mai/UI/Dance/Dance{Spot,Floor,Turns}.swift \
    $app/Mai/UI/Companion/{CompanionLook,CompanionFrame,CompanionRig,CompanionPartner,DanceMoment}.swift $app/Mai/UI/Companion/Moves/*.swift $app/Mai/UI/Components/CompanionMotion.swift
F=$(xcrun --sdk macosx --show-sdk-platform-path)/Developer
nice -n 20 swiftc $flags -module-name DanceTests -emit-library -Xlinker -bundle -I $out -L $out -lMai -F $F/Library/Frameworks -I $F/usr/lib -L $F/usr/lib \
    -Xlinker -rpath -Xlinker $F/Library/Frameworks -Xlinker -rpath -Xlinker $F/usr/lib $app/MaiTests/Dance{Rehearsal,{Reader,Beat,Floor,Turns,Steps,Group,Limbo}Tests}.swift -o $out/Dance.xctest/Contents/MacOS/Dance
/usr/libexec/PlistBuddy -c "Clear dict" -c "Add :CFBundleExecutable string Dance" -c "Add :CFBundleIdentifier string com.mai.dance.tests" -c "Add :CFBundlePackageType string BNDL" $out/Dance.xctest/Contents/Info.plist >/dev/null
names=($@); (( $#names )) || names=(Dance{Reader,Beat,Floor,Turns,Steps,Group,Limbo}Tests)
rm -f $out/*.txt(N); jobs=()
for name in $names; do nice -n 20 xcrun xctest -XCTest DanceTests.$name $out/Dance.xctest > $out/${name//\//.}.txt 2>&1 & jobs+=($!); done
code=0; for job in $jobs; do wait $job || code=1; done
for name in $names; do grep -E "error:|^DANCE|Executed" $out/${name//\//.}.txt | sed -E 's/.*DanceTests\.//' | awk '{k=$1" "$2} seen[k]++ < 9' | cut -c1-300; done
grep -L "Executed [1-9]" $out/*Tests*.txt | grep . && { echo "nothing ran"; code=1; }
exit $code
