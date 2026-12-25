#!/bin/bash
# Reconstruct the frozen control in a new scratch folder. Never patch the checkout.
set -eu
scratch=$1
source=${2:-Mai/Core}
mkdir "$scratch/base"
cp "$source/Ranking/DJCandidateRanker.swift" "$scratch/base/"
sed '/^\/\/ MARK: - Listening situations and corrections/,$d' "$source/Ranking/LocalTasteModel.swift" | sed '$d' > "$scratch/base/LocalTasteModel.swift"
patch --batch -d "$scratch/base" -p0 < research/taste/incumbent.patch
(cd "$scratch/base"; shasum -a 256 -c - <<'CHECK'
5d7e58801dbb941a6aad90c630fc10ecea85f193cc241fa68bada47b2ec5ba49  DJCandidateRanker.swift
36be7bfad86f8130d27e11c2a80d878e2967ba5da8cc4da6c4686ef63f7f0c72  LocalTasteModel.swift
CHECK
)
