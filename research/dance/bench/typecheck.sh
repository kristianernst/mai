#!/bin/zsh
# Checks the whole app against the iOS SDK without a build, up to the point where
# unset properties and data races show.
cd ${0:a:h}/../../..
nice -n 20 xcrun -sdk iphonesimulator swiftc -emit-sil -wmo -Onone -module-name Mai -o /dev/null -swift-version 6 -strict-concurrency=complete -D DEBUG -D PERSONAL -target arm64-apple-ios26.0-simulator \
    $(find Mai -name '*.swift' -not -path '*Turntable*') 2>&1 | grep -E "(error|warning):" | sort -u | head -40
