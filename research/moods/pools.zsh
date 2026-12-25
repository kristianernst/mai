set -eu
p=$(mktemp -d /tmp/mai-mood-pools.XXXXXXXX)
trap 'rm -rf "$p"' EXIT
base="$PWD/research"
cp Mai/Core/Ranking/*.swift Mai/Core/Songs/*.swift Mai/Services/Agent/{Crate,Direction,RecordShop}.swift "$p/"
cp Mai/Resources/Songs/SongLibrary.bin "$p/"
sed '/^enum DJPromptHelpers/,$d' Mai/Core/Models/DomainModels.swift > "$p/Models.swift"
sed -n '/^enum ListeningSignalKind/,/^}/p' Mai/Core/Memory/TasteMemory.swift >> "$p/Models.swift"
sed '/    \/\/\/ The last few turns/,$d' Mai/Services/Agent/FollowUp.swift > "$p/History.swift"
echo '}' >> "$p/History.swift"
{ echo 'import Foundation'; sed -n '/^extension Track {/,/^}/p' MaiTests/TestHelpers.swift; } > "$p/Fixture.swift"
cp "$base/moods/MacPools.swift.in" "$p/main.swift"
cd "$p"
taskpolicy -b nice -n 20 swiftc -swift-version 6 -j 1 -whole-module-optimization -Onone *.swift -o pools
taskpolicy -b nice -n 20 ./pools "$base"
