#!/bin/zsh
# What does a world really cost, however busy the Mac is?     cost.sh [world …]     no names: all of them
# A reference picture that takes 0.348 ms on the quiet Mac is drawn in turn with every layer, 36 times. Only the ratio counts, so it repeats within about 3%.
# Two seconds for a world, --again in front measures one that hasn't changed.
here=${0:a:h}; worlds=${here:h:h:h:h}/Mai/UI/Space/Shaders; out=/tmp/space-check; mkdir -p $out
[[ -x $out/check ]] || $here/check.sh --build || exit 1
again=(); [[ $1 == --again ]] && { again=(--again); shift }
names=(${@:t:r}); [[ -z $names ]] && names=($(grep -l "^SPACE_WORLD(" $worlds/*.metal)) && names=(${names:t:r})
nice -n 10 $out/check cost $names $again
