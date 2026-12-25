#!/bin/bash
# From the repository root, supply a scratch directory with base/ containing the two frozen Swift files.
set -eu
scratch=$1
arm=$2
mkdir -p "$scratch"
# Keep the real domain types, Crate and song protocol. No conversation or storage is needed.
sed -n '1,/^enum DJPromptHelpers {/p' Mai/Core/Models/DomainModels.swift | sed '$d' > "$scratch/Domain.swift"
sed -n '/^enum ListeningSignalKind/,/^}/p' Mai/Core/Memory/TasteMemory.swift >> "$scratch/Domain.swift"
echo 'struct ConversationHistory: Sendable {}' >> "$scratch/Domain.swift"
if [ "$arm" = base ]; then
    files=(-D INCUMBENT "$scratch"/base/*.swift)
else
    source=${3:-Mai/Core}
    files=("$source"/Ranking/{LocalTasteModel,DJCandidateRanker}.swift)
fi
swiftc -swift-version 6 -j 1 -O -whole-module-optimization "$scratch/Domain.swift" \
    Mai/Services/Agent/{Crate,Direction}.swift Mai/Core/Songs/SongFacts.swift \
    "${files[@]}" research/taste/{Listeners,main}.swift -o "$scratch/$arm-replay"
