#!/bin/zsh
set -eu
cd "${0:a:h}/../../.."
dir=$(mktemp -d)
trap 'rm -f "$dir/check"; rmdir "$dir"' EXIT
xcrun swiftc -swift-version 6 -O Mai/UI/Components/CompanionMotion.swift \
    Mai/UI/Companion/{CompanionLook,CompanionFrame,CompanionRig,CompanionPartner,DanceMoment}.swift Mai/UI/Companion/Moves/*.swift assets/companion/checks/main.swift -o "$dir/check"
"$dir/check"
