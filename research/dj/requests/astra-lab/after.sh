set -eu
test "$(pwd -P)" = "$(cd /tmp/juju-lab-listeners/work && pwd -P)"
cat dev.txt blind.txt timed.txt > cases.txt
bash candidate.sh
cp out.json before-duration.json
(
    cd ../frozen
    patch -p1 < ../work/duration.patch
)
bash candidate.sh
cp out.json checked.json
python3 confirm.py
