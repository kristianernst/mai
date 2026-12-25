#!/bin/zsh
# Is a world safe, quick and free of flaws?
#   check.sh supernova        one world, about 15 seconds
#   check.sh                  all of them. Worlds that haven't changed keep their result, --again checks them too
# Prints a table and what to do. Pictures and numbers are in /tmp/space-check/NAME/.
set -o pipefail; here=${0:a:h}; worlds=${here:h:h:h:h}/Mai/UI/Space/Shaders; out=/tmp/space-check; mkdir -p $out
again=(); [[ $1 == --again ]] && { again=(--again); shift }
# Whoever changes the check builds it, so that nobody waits for a compiler: check.sh --build
if [[ $1 == --build || ! -x $out/check ]]; then
  xcrun swiftc -O -wmo -swift-version 5 -target arm64-apple-macos26.0 $here/{main,stage,measure,selftest}.swift -o $out/check.$$ && $out/check.$$ self && $out/check.$$ step && mv $out/check.$$ $out/check || { rm -f $out/check.$$; exit 1 }
  [[ $1 == --build ]] && exit 0
fi
names=(${@:t:r}); [[ -z $names ]] && names=($(grep -l "^SPACE_WORLD(" $worlds/*.metal)) && names=(${names:t:r})
for n in $names; do [[ -f $worlds/$n.metal ]] || { echo "There’s no world called $n."; exit 1 } done
quiet=(); pgrep -xq LeagueofLegends && { quiet=(--quiet); echo "Somebody plays League of Legends, so films are left out and only stills are checked." }
nice -n 10 $out/check run $names $again $quiet && $out/check table $names
