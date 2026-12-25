#!/bin/bash
# Run only in a scratch lab with explicit authorization for the four model downloads.
set -euo pipefail
s=research/dictation/second
r=work/r2
test "${1:-}" = --download-for-local-test || { echo 'No models requested.'; exit 1; }
mkdir -p "$r"/{probe,fluid}
swift research/dictation/bench/check.swift
python3 "$s/freeze.py" >"$r/manifests.sha256"
shasum -c "$s/frozen.sha256"
uv pip install --target "$r/py" --python "$(command -v python3)" --no-deps --only-binary=:all: \
    mlx==0.33.0 mlx-metal==0.33.0 mlx-audio==0.6.13 mlx-whisper==0.4.3 \
    tiktoken==0.14.0 soundfile==0.14.0 scipy==1.18.1 soxr==1.2.0 more-itertools==11.2.1 \
    numba==0.68.1 llvmlite==0.50.0
python3 "$s/download.py"
curl -fsSL https://codeload.github.com/FluidInference/FluidAudio/tar.gz/7e73ea3099706a21cf06e478c4440d1e9cdd0830 -o "$r/pkg.tgz"
echo "ffe0f22fdb5d30c05f1b740c16a976a11fffd2d2dcb5ccbbed4b3d5cfefa6b3c  $r/pkg.tgz" |shasum -c -
tar xzf "$r/pkg.tgz" --strip-components=1 -C "$r/fluid"
cp "$s/ASROnly.swift" "$r/fluid/Package@swift-6.2.swift"
cp "$s"/{Package,Probe}.swift "$r/probe/"
taskpolicy -b nice -n 20 swift build -j 4 -c release --package-path "$r/probe"
swiftc -parse-as-library research/dictation/bench/Synthesize.swift -o work/synthesize
python3 research/dictation/bench/index.py
nice -n 20 swiftc -swift-version 6 -O -parse-as-library research/dictation/bench/{Run,Original}.swift -o work/base
bash "$s/apple.sh" build
bash "$s/replay.sh"
