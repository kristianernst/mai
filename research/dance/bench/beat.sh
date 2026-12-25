#!/bin/zsh
# The first 50 seconds of known songs from the guest bridge. Nothing is kept. beat.sh "artist title|bpm"…
one() {
    q=$(python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))" "${1%%|*}")
    id=$(curl -s -m 20 "http://127.0.0.1:18765/search?q=$q&limit=1" | python3 -c "import json,sys;print(json.load(sys.stdin)['tracks'][0]['id'])" 2>/dev/null)
    for try in 1 2 3; do
        nice -n 20 ffmpeg -v error -t 50 -i "http://127.0.0.1:18765/stream/$id" -vn -ac 2 -ar 48000 -f f32le - 2>/dev/null | /tmp/mai-dance-bench/beat "${1%%|*}" "${1##*|}" && return
        sleep 2
    done
    echo "${1%%|*}: no sound from the bridge"
}
a=($@); for i in {1..$#a..2}; do one $a[i] & [[ -n $a[i+1] ]] && one $a[i+1] & wait; done
