#!/bin/bash
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1
cd "$(dirname "$0")/../../.."
ear=research/dj/ear
work=$(mktemp -d /tmp/ear-check.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
python3 "$ear/pack.py" "$work"
cmp "$work/SongEar.bin" Mai/Resources/Songs/SongEar.bin
cmp "$work/StyleData.swift" Mai/Core/Songs/StyleData.swift
mkdir -p "$work/Sources" "$work/Tests"
cp Mai/Core/Songs/*.swift Mai/Services/Agent/{Crate,Direction}.swift "$work/Sources/"
awk '/^struct LyricLine:/ {exit} {print}' Mai/Core/Models/DomainModels.swift > "$work/Sources/Track.swift"
cp MaiTests/{SongFactsTests,SongIdentityTests,SongLibraryTests,SongEarTests}.swift "$work/Tests/"
cp Mai/Resources/Songs/SongLibrary.bin "$work/"
{ echo 'import Foundation'; echo '@testable import Mai'; sed -n '/^extension Track {/,/^}/p' MaiTests/TestHelpers.swift; } > "$work/Tests/Fixture.swift"
developer="$(xcrun --sdk macosx --show-sdk-platform-path)/Developer"
bundle="$work/MaiTests.xctest"
mkdir -p "$bundle/Contents/MacOS"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MaiTests</string>
<key>CFBundleIdentifier</key><string>local.mai.song-tests</string>
<key>CFBundlePackageType</key><string>BNDL</string>
</dict></plist>
PLIST
swiftc -swift-version 6 -j 1 -whole-module-optimization -parse-as-library -enable-testing \
    -module-name Mai -emit-module -emit-module-path "$work/Mai.swiftmodule" \
    -emit-object "$work"/Sources/*.swift -o "$work/Mai.o"
swiftc -swift-version 6 -j 1 -whole-module-optimization -parse-as-library -module-name MaiTests \
    -I "$work" -I "$developer/usr/lib" -F "$developer/Library/Frameworks" -L "$developer/usr/lib" \
    -Xlinker -rpath -Xlinker "$developer/usr/lib" -Xlinker -rpath -Xlinker "$developer/Library/Frameworks" \
    -Xlinker -bundle \
    "$work"/Tests/*.swift "$work/Mai.o" -o "$bundle/Contents/MacOS/MaiTests"
xcrun xctest "$bundle"
swiftc -swift-version 6 -j 1 -O -whole-module-optimization -parse-as-library \
    "$work"/Sources/*.swift "$ear/probe.swift" -o "$work/probe"
python3 "$ear/report.py" "$work/probe"
