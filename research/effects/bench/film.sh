#!/bin/zsh
# film.sh <out.mp4> <s|c> <genre 1-11> <from> <to> [WxH]: the duet next to the rendered dancer.
# ROOM is a folder with the pictures of mannequin.py, POSES the joints vision.swift found in them.
out=/tmp/juju-effects-bench; size=${6:-720x1280}; packs=${0:a:h}/../../../Mai/Resources/Companion
nice -n 15 $out/party $out/juju.metallib $packs duet - $size $2 $3 120 show ${ROOM:-/tmp/mai-dance-bench/show} $4 $5 |
    nice -n 15 ffmpeg -y -v error -threads 2 -f rawvideo -pix_fmt bgra -s $size -r 60 -i - -an -c:v h264_videotoolbox -b:v 9M -pix_fmt yuv420p $1
