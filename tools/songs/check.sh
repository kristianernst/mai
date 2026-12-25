#!/bin/bash
# Rebuilds the song table from its pinned inputs and compares it with the one in the app. `./verify` runs its tests.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d /tmp/songs-check.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
python3 -B tools/songs/build.py "$work/SongLibrary.bin"
cmp "$work/SongLibrary.bin" Mai/Resources/Songs/SongLibrary.bin && echo "The same as in the app"
