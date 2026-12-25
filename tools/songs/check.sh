#!/bin/bash
# Mac only. Run at background priority. No device, app project or network.
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1
cd "$(dirname "$0")/../.."
work=$(mktemp -d /tmp/songs-check.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
mkdir "$work/Sources" "$work/Tests"
cp Mai/Core/Songs/*.swift Mai/Services/Agent/{Crate,Direction}.swift "$work/Sources/"
awk '/^struct LyricLine:/ {exit} {print}' Mai/Core/Models/DomainModels.swift > "$work/Sources/Track.swift"
cp MaiTests/{SongFactsTests,SongIdentityTests,SongLibraryTests}.swift "$work/Tests/"
python3 tools/songs/build.py "$work/After.bin"
cmp "$work/After.bin" Mai/Resources/Songs/SongLibrary.bin
cp "$work/After.bin" "$work/SongLibrary.bin"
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
python3 tools/songs/build.py --baseline "$work/Before.bin"
python3 tools/songs/genre.py "$work/After.bin" "$work/Genre.bin"
swiftc -swift-version 6 -j 1 -O -whole-module-optimization "$work"/Sources/*.swift \
    Mai/Core/Recall/Recall{Intent,Clues}.swift tools/songs/probe.swift -o "$work/probe"
fixtures=research/song-knowledge
for method in Before Genre After; do
    for sample in frozen tempo; do
        timing=
        if [[ "$method-$sample" == After-frozen ]]; then timing=benchmark; fi
        "$work/probe" "$work/$method.bin" "$fixtures/$sample.tsv" "$fixtures/requests.psv" \
            $timing > "$work/$method-$sample.jsonl"
    done
done
python3 tools/songs/audit.py "$work" > "$work/COVERAGE.md"
python3 tools/songs/phrase.py > "$work/PHRASE.md"
for report in COVERAGE.md pools.tsv misses.tsv PHRASE.md; do
    diff -u "$fixtures/$report" "$work/$report"
done
