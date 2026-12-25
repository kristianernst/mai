#!/bin/zsh
# Builds the bench into /tmp/juju-space-bench. Only needed once, the shaders are read when it runs.
set -eo pipefail; here=${0:a:h}; out=/tmp/juju-space-bench; mkdir -p $out
xcrun swiftc -O -swift-version 5 -target arm64-apple-macos26.0 $here/space.swift -o $out/space.new && mv $out/space.new $out/space
[ -x $out/matte ] || xcrun swiftc -O -swift-version 5 -target arm64-apple-macos26.0 $here/matte.swift -o $out/matte
echo $out/space
