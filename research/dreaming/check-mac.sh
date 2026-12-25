#!/bin/bash
set -eu
# Compile the unchanged engine and XCTest files against the app declarations they use.
# Exclude the unrelated player title formatter and the live sensor initializer.
if [ "$(pwd -P)" != "$(cd /tmp/juju-lab-dreams && pwd -P)" ]; then
    echo "Run inside /tmp/juju-lab-dreams after refreshing the lab." >&2
    exit 1
fi
mkdir -p Mac/Sources/Mai Mac/Tests/MaiTests
cat > Mac/Package.swift <<'SWIFT'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "DreamChecks", platforms: [.macOS(.v15)], targets: [
    .target(name: "Mai"), .testTarget(name: "MaiTests", dependencies: ["Mai"])
])
SWIFT
cp Mai/Core/Memory/Dream/*.swift Mai/Core/Songs/{SongTitle,SongLibrary,StyleBook,StyleData,SongEarContract}.swift Mac/Sources/Mai/
cp MaiTests/Dream*.swift Mac/Tests/MaiTests/
{
    echo 'import Foundation'
    echo 'import Synchronization'
    sed -n '/^enum MusicProviderKind:/,/^}/p; /^struct Track:/,/^}/p' Mai/Core/Models/DomainModels.swift
    sed -n '/^struct RecallPlay:/,/^}/p; /^struct RecallHeart:/,/^}/p' Mai/Core/Recall/ListeningJournal.swift
    sed -n '/^struct SongFacts:/,/^}/p; /^protocol SongKnowledge:/,/^}/p' Mai/Core/Songs/SongFacts.swift
    sed -n '/^struct TasteMoment:/,/^}/p; /^enum TasteCorrection:/,/^}/p; /^enum TastePattern:/,/^}/p; /^struct TasteCues:/,/^}/p' Mai/Core/Ranking/LocalTasteModel.swift | sed '/    init(_ context: MultimodalContext/,/^    }/d'
    sed -n '/^struct RecallAsk:/,/^}/p' Mai/Core/Recall/RecallAsk.swift
    echo 'enum Direction {'
    sed -n '/^    enum Quality:/,/^        case instrumental,/p' Mai/Services/Agent/Direction.swift
    echo '}}'
    sed -n '/^enum Crate {/,/^    }/p; /^    private static let entries:/,/^    }/p; /^    static func entry(for artist:/,/^}/p' Mai/Services/Agent/Crate.swift
    echo 'enum DJCandidateRanker {'
    sed -n '/^    struct BanFilter {/,/^    }/p; /^    private static func compileBanRegexes/,/^    }/p' Mai/Core/Ranking/DJCandidateRanker.swift | sed '/static func term(for track:/d'
    echo '}'
} > Mac/Sources/Mai/Dependencies.swift
if [ "${1:-}" = "--prepare" ]; then exit 0; fi
cd Mac
taskpolicy -b nice -n 20 swift test -j 4
