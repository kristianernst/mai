set -eu
cd /tmp/juju-lab-listeners/frozen
taskpolicy -b nice -n 20 xcodebuild -jobs 4 test -project Mai.xcodeproj -scheme Mai -destination "id=$(cat ../work/udid)" -derivedDataPath ../DerivedData -parallel-testing-enabled NO -only-testing:MaiTests/UseCaseProbe/testEverythingPeopleSay > ../work/buildlog 2>&1 || { grep -E 'error:|failed|Fatal error' ../work/buildlog | head -15; exit 1; }
tail -10 ../work/buildlog
