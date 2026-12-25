#!/bin/zsh
# Proves that Mai's own dancing is untouched. Usage: same.sh <folder with the previous Companion sources>
set -eo pipefail
here=${0:a:h}; app=$here/../../..; old=${1:a}; o=$(mktemp -d); cp $here/same.swift $o/main.swift
swiftc -O -swift-version 6 -target arm64-apple-macos26.0 $app/Mai/UI/Components/CompanionMotion.swift $old/Companion{Look,Frame,Rig}.swift $o/main.swift -o $o/old &
swiftc -O -swift-version 6 -target arm64-apple-macos26.0 $app/Mai/UI/Components/CompanionMotion.swift $app/Mai/UI/Companion/{CompanionLook,CompanionFrame,CompanionRig,CompanionPartner,DanceMoment}.swift $app/Mai/UI/Companion/Moves/*.swift $o/main.swift -o $o/new &
wait; $o/old > $o/old.txt & $o/new > $o/new.txt & wait
echo "before $(cat $o/old.txt)"; echo "after  $(cat $o/new.txt)"; cmp $o/old.txt $o/new.txt && echo "identical"
