#!/bin/zsh
# Render concepts side by side, one Blender per direction, then tile them.
# Usage: sheet.sh <out dir> [names|all] [size] [samples] [light,dark] [jobs]
set -u
here=${0:a:h}
out=$1; names=${2:-all}; size=${3:-300}; samples=${4:-24}; modes=${5:-light,dark}; jobs=${6:-3}
blender=${BLENDER:-/opt/homebrew/bin/blender}
mkdir -p $out/log
[[ $names == all ]] && names=bloom,fortyfive,squeeze,tempo,plectrum,lyre,stack,chime
print -l ${(s:,:)names} | xargs -P $jobs -I{} zsh -c \
  "$blender --background --factory-startup --python $here/concepts.py -- $out {} $size $samples $modes > $out/log/{}.txt 2>&1"
for name in ${(s:,:)names}; do
  grep -HE "^(Traceback|[A-Za-z]*Error)" $out/log/$name.txt | sed "s|$out/log/||"
done
exit 0
