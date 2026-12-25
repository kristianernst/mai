#!/bin/bash
set -eu
swift research/dictation/bench/check.swift
for trial in 40 da none 100 far 12 custom; do
    case $trial in
        da|far|custom) hints=40 ;;
        *) hints=$trial ;;
    esac
    if [[ $trial = custom && ! -f work/lm.bin ]]; then continue; fi
    TRIAL="$trial" nice -n 20 work/probe open "work/$hints.txt" 0 64 > "work/open-$trial.tsv" 2> "work/$trial.log"
done
