#!/bin/bash
set -euo pipefail
s=research/dictation/second
shasum -c "$s/frozen.sha256"
test "$(osascript -e 'output muted of (get volume settings)')" = true
for d in "$@"; do
   nice -n 20 work/synthesize "${d}parts"
   PYTHONPATH=work/vendor nice -n 20 python3 "$s/render.py" "$d"
   PYTHONPATH=work/r2/py OPENBLAS_NUM_THREADS=1 nice -n 20 python3 "$s/samples.py" work/"$d"-*.wav
   shasum -a 256 work/"$d"-*.wav work/r2/"$d"-*.f32 >work/r2/"$d".sha256
   rm work/"$d"-*.raw
done
