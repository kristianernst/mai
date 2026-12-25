#!/bin/bash
# Work only inside the private scratch copy described in README.md.
set -euo pipefail
test "$(pwd -P)" = "$(cd /tmp/juju-lab-listeners/work && pwd -P)"
test -z "$(find ../frozen -maxdepth 1 -name .git -print)"
test "$(shasum -a 256 ../frozen/Mai/Services/Agent/MaiOrchestrator.swift | cut -d' ' -f1)" = f1e2f0f095e338b2516fc06fe0b401c4fa1ffbcb3758d2d24ab4c43d553a84ff
test -s udid
xcrun simctl list -j devices | python3 -c 'import json,sys; u=open("udid").read().strip(); assert any(d["udid"]==u and d["name"]=="Juju Lab Listeners" for ds in json.load(sys.stdin)["devices"].values() for d in ds)'
umask 077
export VECLIB_MAXIMUM_THREADS=1
python3 train.py
python3 holdout.py
awk -F'\t' 'NR>1 {print $1"|"$3"|"$4"|"$5}' astra.tsv > dev.txt
cat dev.txt blind.txt > cases.txt
taskpolicy -b nice -n 20 swiftc -O -swift-version 6 -parse-as-library RequestHints.swift Bench.swift -o bench
./bench blind.txt > hints.txt
./bench dev.txt > dev-hints
(
    cd ../frozen
    python3 ../work/instrument.py
    python3 ../work/fixtures.py
    /opt/homebrew/bin/xcodegen generate
)
bash probe.sh
cp out.json base.json
cp buildlog baseline-log
python3 triage.py
(
    cd ../frozen
    patch -p1 < ../work/proposal.patch
    python3 - <<'PY'
from pathlib import Path
src=Path('Mai/Services/Agent/MaiOrchestrator.swift')
s=src.read_text()
needle='            await respond(to: intent, said: trimmed, gen: gen)'
assert s.count(needle)==1
src.write_text(s.replace(needle,r'''            listenerTrace.append("router:\(intent)")
'''+needle))
PY
    /opt/homebrew/bin/xcodegen generate
)
cp ../frozen/Mai/Services/Agent/Router/ListenerRouter.swift ../frozen/MaiTests/ListenerRouterTests.swift .
shasum -c lock.txt
bash check.sh
./check blind.txt
bash candidate.sh
cp out.json final.json
python3 verify.py
python3 score.py
python3 gate.py
python3 risk.py
# For a free Apple model slot only, see README.md.
# Additional counterexample and replay after freezing, not another blind test.
bash after.sh
