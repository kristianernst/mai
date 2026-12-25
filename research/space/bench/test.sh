#!/bin/zsh
# Runs SpaceTests natively on the Mac, without a simulator. The shaders come from stage.sh.
set -eo pipefail
app=${0:a:h}/../../..; out=/tmp/juju-space-bench/tests; mkdir -p $out/Space.xctest/Contents/MacOS; S=$app/Mai/UI/Space
flags=(-Onone -g -D DEBUG -swift-version 6 -target arm64-apple-macos26.0)
echo 'enum EffectsBudget { enum Warmth: Sendable { case cool, fair, serious, critical } }' > $out/Warmth.swift
echo 'enum SpaceDirector { enum Flight: Int, Sendable { case passage = 0, liftOff = 1, landing = 3 } }' >> $out/Warmth.swift
nice -n 15 swiftc $flags -O -enable-testing -emit-module -emit-library -static -module-name Mai -emit-module-path $out/Mai.swiftmodule -o $out/libMai.a $out/Warmth.swift \
    $app/Mai/Services/Motion/BodyPose.swift $S/{SpaceWorld,SpaceWorlds,SpaceTint,SpaceFrame,SpaceBudget,SpaceSenses,SpaceRenderer}.swift
F=$(xcrun --sdk macosx --show-sdk-platform-path)/Developer
nice -n 15 swiftc $flags -module-name SpaceTests -emit-library -Xlinker -bundle -I $out -L $out -lMai -F $F/Library/Frameworks -I $F/usr/lib -L $F/usr/lib \
    -Xlinker -rpath -Xlinker $F/Library/Frameworks -Xlinker -rpath -Xlinker $F/usr/lib $app/MaiTests/SpaceTests.swift -o $out/Space.xctest/Contents/MacOS/Space
/usr/libexec/PlistBuddy -c "Clear dict" -c "Add :CFBundleExecutable string Space" -c "Add :CFBundleIdentifier string com.mai.space.tests" -c "Add :CFBundlePackageType string BNDL" $out/Space.xctest/Contents/Info.plist >/dev/null
SPACE_LIBRARY=${1:-/tmp/juju-space-bench/app/space.metallib} nice -n 15 xcrun xctest $out/Space.xctest 2>&1 | grep -E "error:|Executed|failed|Fatal" | sort -u | head -30
