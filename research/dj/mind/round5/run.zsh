#!/bin/zsh
set -eu
name=${1:?original or revised}
[[ "$name" = original || "$name" = revised ]] || exit 2
dir=research/dj/mind/round5
mode=${2:-replay}
exe=.lab/$name-bin/probe
case "$mode" in
    live)
        round=${3:?round number}
        nice -n 10 "$exe" live >.lab/$name-$round-live.tsv
        cp .lab/events .lab/$name-$round-events.tsv ;;
    delayed)
        nice -n 10 "$exe" delayed >.lab/$name-delayed.tsv
        [[ ! -s .lab/missing ]] ;;
    replay)
        nice -n 10 "$exe" >.lab/$name.tsv
        cp .lab/missing .lab/$name.missing
        if [[ -s .lab/missing ]]; then
            python3 "$dir/capture.py" .lab/missing
            echo "Extra results captured. Repeat $name until no requests are missing."
        else
            echo "$name completed with the frozen results."
        fi ;;
    *) exit 2 ;;
esac
