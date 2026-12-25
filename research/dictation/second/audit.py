"""Reproduce the original hidden clips for transcription only. Select the misses by fixed seed."""
import csv,json,random
from pathlib import Path
import sys
sys.path.insert(0,"research/dictation/bench")
from score import named
rows=json.loads(Path("work/hidden.json").read_text())
asr={r[0]:r[-1] for r in csv.reader(open("work/hidden-candidate.tsv"),delimiter="\t",quoting=csv.QUOTE_NONE)}
miss=[r for r in rows if r["name"] and not named(r,asr[r["id"]])]
sample=random.Random(96817).sample(miss,60)
with open("work/r2/audit.json","w") as f:json.dump(sample,f,ensure_ascii=False)
ids=[r["id"] for r in sample]+["hidden-061","hidden-096","hidden-237","hidden-383"]
Path("work/r2/audit.ids").write_text("\n".join(dict.fromkeys(ids))+"\n")
