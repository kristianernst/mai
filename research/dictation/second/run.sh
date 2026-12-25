#!/bin/bash
set -euo pipefail
s=research/dictation/second
r=work/r2
d=$1; end=$2; shift 2
test "$(osascript -e 'output muted of (get volume settings)')" = true
shasum -c "$s/frozen.sha256" >/dev/null
shasum -c "$r/$d.sha256" >/dev/null
export TOKENIZERS_PARALLELISM=false PYTHONPATH=$r/py OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=2 HF_HOME=$PWD/$r/hf
for m in "$@"; do
    if pgrep -x LeagueofLegends; then exit 2; fi
    path=$r/$d-$m
    test ! -e "$path.tsv"
    args=( $(printf "$d-%03d\n" $(seq 0 $((end-1)))) )
    if [ "$m" = para ]; then
        runner=("$r/probe/.build/out/Products/Release/Probe")
    else
        runner=(python3 "$s/mlxbench.py" "$m" near.txt)
    fi
    /usr/bin/time -l nice -n 20 "${runner[@]}" "${args[@]}" >"$path.tsv" 2>"$path.log"
    test "$(wc -l < "$path.tsv")" -eq "$end"
done
