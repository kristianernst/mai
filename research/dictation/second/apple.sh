#!/bin/bash
set -euo pipefail
s=research/dictation/second
r=work/r2
case "$1" in
  build)
    swift research/dictation/bench/check.swift
    python3 - <<'PY'
from pathlib import Path
w=Path('work/r2')
root=Path('Mai/Services/Voice')
src=(root/'SpeechTranscription.swift').read_text()
line='        return names.resolve(english, danish: danishFirst ? main : other, previous: previous)'
assert line in src
src=src.replace(line,'''        let dk = danishFirst ? main : other
        let observation = [english, dk ?? SpeechGuess(text: "")]
        let data = try! JSONEncoder().encode(observation)
        FileHandle.standardError.write(data + Data([10]))
'''+line)
(w/'observe.swift').write_text(src)
(w/'r1.swift').write_text(Path('research/dictation/second/First.swift').read_text().replace('struct SpeechGuess: Sendable','struct SpeechGuess: Sendable, Codable'))
PY
    nice -n 20 swiftc -swift-version 6 -O -parse-as-library -D CANDIDATE research/dictation/bench/Run.swift "$r"/{observe,r1}.swift Mai/Core/Songs/{SongEarArtists,StyleData,SongTitle}.swift work/{Track,Likeness}.swift -o "$r"/first
    exit ;;
  first) hints=near; binary=$r/first ;;
  original) hints=old; binary=work/base ;;
  *) exit 2 ;;
esac
d=$2; end=$3; path=$r/$d-$1
test "$(osascript -e 'output muted of (get volume settings)')" = true
shasum -c "$s/frozen.sha256" >/dev/null
shasum -c "$r/$d.sha256" >/dev/null
test ! -e "$path.tsv"
for chunk in "0 16 paced" "16 $end"; do
    /usr/bin/time -l nice -n 20 "$binary" "$d" "$r/$hints.txt" $chunk >> "$path.tsv" 2>> "$path.log"
done
test "$(wc -l < "$path.tsv")" -eq "$end"
