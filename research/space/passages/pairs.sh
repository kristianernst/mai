#!/bin/zsh
# Every world into every other one, in about a minute: brightness, grey, flashes and the face, and a sheet of the ten worst.
#   pairs.sh [folder of worlds]      KIT=folder tests another Change.metal      the pictures land in /tmp/juju-space-pairs
set -eo pipefail
here=${0:a:h}; space=$here/..; out=/tmp/juju-space-pairs; mkdir -p $out; shaders=${space:a:h:h}/Mai/UI/Space/Shaders; worlds=${1:-$shaders}
if [[ ! -x $out/pairs || $space/bench/space.swift -nt $out/pairs || $here/pairs.swift -nt $out/pairs ]]; then
  /usr/bin/python3 - $space/bench/space.swift $here/pairs.swift $out/space.swift <<'PY'
import sys
bench, mine, out = sys.argv[1:]; s = open(bench).read(); line = 'guard let out = option("out")'
if s.count(line) != 1: sys.exit('the bench has changed: pairs.sh looks for the line ' + line)
open(out, 'w').write(s.replace(line, open(mine).read() + line))
PY
  xcrun swiftc -O -swift-version 5 -target arm64-apple-macos26.0 $out/space.swift -o $out/new 2>&1 | grep error: || true; mv $out/new $out/pairs
fi
export KIT=${KIT:-$shaders}; first=($(grep -l "^SPACE_WORLD(" $worlds/*.metal)); go=(nice $out/pairs $first[1] --pairs $worlds --size 180x320 --from ${FROM:-14} --at 6 --veil 1)
$go --out $out/all.bin; python3 -I $here/pairs.py $out/all.bin ${LIST:-10}; $go --out $out/worst.png --pick "$(<$out/all.bin.worst)"; echo $out/worst.png
