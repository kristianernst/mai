#!/bin/zsh
# CPU only. Run from here with taskpolicy -b nice -n 20 zsh check.sh [test|ios|measure]
set -eu
cd "${0:A:h}"
root="${PWD:h:h}"
scratch=$(mktemp -d "${TMPDIR:-/tmp}/recall-check.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
core=$root/Mai/Core
agent=$root/Mai/Services/Agent
shasum -c frozen.sha256
case "${1:-measure}" in
  ios)
    files=("${(@f)$(find "$root/Mai" -name '*.swift' ! -path '*/UI/Player/Turntable/*')}")
    swiftc -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" -target arm64-apple-ios26.0-simulator \
      -module-name Mai -swift-version 6 -strict-concurrency=complete -j 1 -num-threads 1 -D DEBUG -D PERSONAL \
      -parse-as-library -typecheck -whole-module-optimization "${files[@]}"
    exit ;;
  test|measure) ;;
  *) exit 2 ;;
esac
# Extract two cross-platform declarations to avoid linking UIKit or starting a service on macOS.
{
  echo 'import Foundation'
  sed -n '/^enum SpotifyProblem:/,/^}/p' "$root/Mai/Services/Music/SpotifyAccount.swift"
  echo 'extension Track {'
  sed -n '/^    var playerTitle: String {/,/^}/p' "$root/Mai/UI/Components/SongStageCardView.swift"
} > "$scratch/Declarations.swift"
sources=("$scratch/Declarations.swift" "$core"/Recall/*.swift "$core"/{Models/DomainModels,Memory/TasteMemory,Songs/SongFacts,Ranking/LocalTasteModel,Ranking/DJCandidateRanker}.swift
         "$agent"/{Direction,Crate,FollowUp}.swift)
if [[ "${1:-measure}" = test ]]; then
  cd "$scratch"
  mkdir Module Tests
  for source in "${sources[@]}"; do ln -s "$source" Module/; done
  for source in "$root"/MaiTests/Recall*.swift; do ln -s "$source" Tests/; done
  cat > Package.swift <<'SWIFT'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "RecallCheck", platforms: [.macOS(.v15)], targets: [
    .target(name: "Mai", path: "Module"),
    .testTarget(name: "MaiTests", dependencies: ["Mai"], path: "Tests")
])
SWIFT
  swift test -j 2
else
  python3 weeks.py > "$scratch/weeks.json"
  swiftc -swift-version 6 -strict-concurrency=complete -j 2 -num-threads 1 -O -parse-as-library \
    "${sources[@]}" Measure.swift -o "$scratch/measure"
  "$scratch/measure" "$scratch/weeks.json" "$scratch/year.sqlite"
fi
