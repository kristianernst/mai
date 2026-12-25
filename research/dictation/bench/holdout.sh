#!/bin/bash
set -euo pipefail
swift research/dictation/bench/check.swift
case "${1:?base or candidate}" in
    base) hints=old ;;
    candidate) hints=new ;;
    *) exit 2 ;;
esac
out=work/hidden-$1.tsv
test ! -e "$out"
shasum -c research/dictation/bench/frozen.sha256
shasum -c work/audio.sha256 > /dev/null
# First 24 clips are paced. Never rerun them as accelerated clips.
for range in '0 24 paced' '24 120' '120 216' '216 312' '312 408'; do
    /usr/bin/time -l nice -n 20 "work/$1" hidden "work/$hints.txt" $range >> "$out" 2>> "work/$1.time"
done
test "$(wc -l < "$out")" -eq 408
