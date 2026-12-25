#!/bin/bash
set -euo pipefail
s=research/dictation/second
r=work/r2
shasum -c "$s/frozen.sha256" >/dev/null
shasum -c "$r/test2.sha256" >/dev/null
for m in original first whisper qwenauto para; do test "$(wc -l < "$r/test2-$m.tsv")" -eq 456; done
shasum -a 256 "$s"/{mlxbench.py,Probe.swift,Replay.swift,combine.py,search.py,freeze.py} Mai/Services/Voice/{SpeechTranscription,VoiceInputEngines,Names/SpokenName}.swift >"$r/decision.sha256"
python3 "$s/combine.py" test2 second whisper qwenauto para
python3 "$s/search.py" test2 second whisperslot qwenautoslot paraslot
python3 "$s/combine.py" test2 service
python3 "$s/search.py" test2 service
