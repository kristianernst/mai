"""Compare the median of each run's benchmark median and p95 in milliseconds."""
from collections import defaultdict
import json
from pathlib import Path
from statistics import median

def summary(name):
    rows = defaultdict(list)
    file = Path(__file__).with_name(name + ".jsonl")
    for result in map(json.loads, file.open()):
        rows[result["scenario"]].append(result["timing_ms"])
    assert len(rows) == 9
    assert all(len(series) == (3 if name.startswith("matched") else 1) for series in rows.values())
    return {key: [median(r[stat] for r in series) for stat in ("median", "p95")] for key, series in rows.items()}

for study in ("planning", "matched"):
    before = summary(study + "-before")
    after = summary(study + "-after")
    assert before.keys() == after.keys()
    print(study)
    print("| Scenario | Mai ms | Shelf ms | Change | Mai p95 | Shelf p95 | Change |")
    print("|---|---:|---:|---:|---:|---:|---:|")
    for key in before:
        cells = [f"{a:.3f} | {b:.3f} | {100*(b/a-1):+.1f}%" for a,b in zip(before[key],after[key])]
        print(f"| {key} | {' | '.join(cells)} |")

print("Integration run against three-run original baseline")
before = summary("matched-before")
integrated = summary("integration-planning")
print("| Scenario | Mai ms | Updated ms | Change | Mai p95 | Updated p95 | Change |")
print("|---|---:|---:|---:|---:|---:|---:|")
for key,old in before.items():
    cells = [f"{a:.3f} | {b:.3f} | {100*(b/a-1):+.1f}%" for a,b in zip(old,integrated[key])]
    print(f"| {key} | {' | '.join(cells)} |")
