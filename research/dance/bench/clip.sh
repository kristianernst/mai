#!/bin/zsh
# clip.sh <name> <WxH> <character> <from> <to> <script|show> <room|-> [genre] [bpm]
export MAI=${0:a:h}/../../..; cd /tmp/mai-dance-bench
nice -n 20 ./film companion.metallib ${@:2} 2>$1.cues.txt | nice -n 20 ffmpeg -threads 3 -v error -y -f rawvideo -pix_fmt bgra -s $2 -r 60 -i - -c:v libx264 -crf 17 -preset veryfast -pix_fmt yuv420p $1.mp4
