#!/bin/zsh
# usage: live4.sh cases.txt result.json   like live3.sh, from a copy of the tree, so it can build next to dev2.sh
setopt NULL_GLOB; P=/Users/kristianernst/.t3/projects/mai; L=/tmp/mai-live; C=/tmp/mai-probe/cases; mkdir -p $L; rm -f $C/part-0.* $C/part-1.* $C/part-2.*
rsync -a --delete --exclude Mai.xcodeproj $P/Mai $P/MaiTests $P/project.yml $P/benchmarks $L/ && rm -f $L/MaiTests/Scratch.swift && cp /tmp/mai-probe/hold/UseCaseProbe.swift $L/MaiTests/; cd $L; /opt/homebrew/bin/xcodegen generate > /dev/null
python3 /tmp/mai-probe/parts.py split $1
sims=($(cat /tmp/mai-probe/dev-sim) A94404D4-A27F-4D47-8E0C-17A2320ACA90 6A297237-DB33-4E8B-A0D4-E67056BDC548)
for s in $sims; do xcrun simctl boot $s 2>/dev/null & done
X=(xcodebuild -project Mai.xcodeproj -scheme Mai -derivedDataPath $P/build/DerivedDataLive)
nice -n 5 $X -destination id=$sims[1] -jobs 8 -configuration Debug build-for-testing > /tmp/mai-probe/live-build.txt 2>&1; grep -E "error:|\*\* " /tmp/mai-probe/live-build.txt | sort -u | head -12
grep -q "TEST BUILD SUCCEEDED" /tmp/mai-probe/live-build.txt || exit 1
pids=()
for i in 0 1 2; do
  TEST_RUNNER_CASES_FILE=$C/part-$i.txt TEST_RUNNER_CASES_OUT=$C/part-$i.json $X -destination id=${sims[$((i+1))]} test-without-building -only-testing:MaiTests/UseCaseProbe > $C/run-$i.txt 2>&1 & pids+=$!
done
wait $pids
grep -hE "\*\* TEST EXECUTE|error:" $C/run-[012].txt | sort | uniq -c
python3 /tmp/mai-probe/parts.py join $1 $2; date
