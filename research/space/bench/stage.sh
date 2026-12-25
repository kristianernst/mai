#!/bin/zsh
# Builds stage.swift from the files the app uses, into /tmp/juju-space-bench/app.
set -eo pipefail
here=${0:a:h}; app=$here/../../../Mai; out=/tmp/juju-space-bench/app; S=$app/UI/Space; mkdir -p $out/src
cp $here/stage.swift $out/src/main.swift
echo 'enum SpaceDirector { enum Flight: Int, Sendable { case passage = 0, liftOff = 1, landing = 3 } }' > $out/src/Director.swift
nice -n 15 xcrun -sdk macosx metal -O2 -I $S/Shaders $S/SpaceEngine.metal $S/Shaders/*.metal -o $out/space.metallib &
nice -n 15 xcrun swiftc -j 4 -O -swift-version 6 -target arm64-apple-macos26.0 $S/{SpaceWorld,SpaceWorlds,SpaceTint,SpaceFrame,SpaceRenderer,SpaceSenses}.swift \
    $app/Services/Motion/BodyPose.swift $out/src/{Director,main}.swift -o $out/stage
wait
echo "$out/stage $out/space.metallib …"
