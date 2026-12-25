#!/bin/zsh
# Rebuild every disc from scratch into Mai/Resources/Player. About a minute.
# Pass "turntable" to rebuild the unused record player as well, which bakes light on the GPU.
set -e
cd ${0:a:h}
blender=(${BLENDER:-/opt/homebrew/bin/blender} --background --factory-startup -t 8 --python export.py --)
quiet='Error|Traceback|line |MB'
for name in margherita southerly raked caustics; do python3 paint.py $name & done; wait
for name in long-player brilliant margherita deep-end southerly raked; do $blender $name 2>&1 | grep -E $quiet & done; wait
if [[ $1 == turntable ]]; then
  python3 decals.py
  for name in shelf plainsong; do $blender $name 2>&1 | grep -E $quiet; done
fi
