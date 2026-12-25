#!/bin/zsh
# Rebuild every disc from scratch into Mai/Resources/Player. Half a minute.
set -e
cd ${0:a:h}
export PYTHONDONTWRITEBYTECODE=1
mkdir -p textures
for name in margherita southerly raked caustics; do python3 paint.py $name & done; wait
for name in long-player brilliant margherita deep-end southerly raked; do
  ${BLENDER:-/opt/homebrew/bin/blender} --background --factory-startup -t 8 --python-exit-code 1 --python export.py -- $name 2>&1 | grep -E 'Error|Traceback|line |MB' &
done; wait
rm -r textures
