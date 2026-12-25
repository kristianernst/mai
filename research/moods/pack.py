"""Pack per-request scratch outputs in a fresh lab. Never replace a frozen run."""
from blind import cases, arms, here, answer
import json

rows = []
for r in cases:
    for arm in arms:
        output = answer(arm,r)
        assert output["id"] == r["id"]
        rows.append({"arm":arm, **{k:output[k] for k in ("id","now","queue","asked","seconds")}})
with (here / "answers.jsonl").open("x") as f:
    for row in rows:
        print(json.dumps(row,ensure_ascii=False,separators=(",",":")),file=f)
