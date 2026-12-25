#!/bin/zsh
# Train matched width variants one at a time. Set PYTHON to the model environment.
set -eu
here=${0:a:h}
work=${1:?Usage: sweep.sh directory-with-train-and-validation-bins [cpu|mps]}
device=${2:-mps}
out="$work/candidates"
mkdir -p "$out"
for seed in 73 179 419; do
    for width in 24 48 96 192 384 768; do
        name="w${width}-s${seed}"
        echo "$(date +%T) $name"
        "${PYTHON:-python3}" -u "$here/train.py" "$work" --device "$device" --paired --seed "$seed" --width "$width" \
            --output "$out/$name.mlmodel" > "$out/$name.log" 2>&1 || { tail -30 "$out/$name.log"; exit 1; }
        grep -E '^Width|Epoch 22' "$out/$name.log"
    done
done
