#!/bin/bash
# Optional online rebuild in a scratch copy. check.sh is offline and uses the frozen reduction.
set -euo pipefail
cd "$(dirname "$0")/../../../.."
dir=research/dj/ear/homes
mkdir -p base/extra
export SSL_CERT_FILE=${SSL_CERT_FILE:-/etc/ssl/cert.pem}
python3 -B research/dj/ear/extra.py base/extra
python3 -B research/dj/ear/supplement.py base/extra
run_query() {
    local script="$1"
    shift
    python3 -B -u "$dir/$script.py" "$@"
}
run_query wd
run_query collect songs
run_query collect index
run_query collect home
run_query styles
run_query discover 0 1 dj 2 3 4 rapper producer group2 5 6 vocal musician
run_query more tags index home style
run_query multilingual band dj 0 1 2 3 4 5 6 lookup rap vocal index home style
run_query markets
run_query disputes
run_query stage
printf 'struct Track { var artist: String }\n' >base/Track.swift
taskpolicy -b nice -n 20 swiftc -swift-version 6 -j 1 -O -parse-as-library base/Track.swift \
    Mai/Core/Songs/SongTitle.swift "$dir"/Fold.swift -o base/fold
run_query reach
run_query reconcile
"$dir"/check.sh fresh
