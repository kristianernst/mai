"""Score the actual Swift lookup results, including abstentions."""
import collections
import csv
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parents[2] / "research/song-knowledge"
AXES = ("year", "language", "genres", "pace", "energy", "feel", "sound")


def score(row, data):
    tests = {}
    if not data:
        return tests
    for axis in AXES:
        result = data.get({"feel": "feels", "sound": "sounds"}.get(axis, axis))
        if not result:
            continue
        if isinstance(result, list):
            got = [x["name"] for x in result]
        elif isinstance(result, dict):
            v = result["value"]
            bins = ("slow", "mid", "fast") if axis == "pace" else ("low", "mid", "high")
            got = [bins[0 if v <= .35 else 2 if v >= .65 else 1]]
        else:
            got = [str(result)]
        tests[axis] = bool(set(row[axis].split(",")) & set(got))
    return tests


def line(label, group):
    tested = [result for tests in group for result in tests.values()]
    hits = sum(bool(tests) for tests in group)
    richer = sum(any(key in t for key in ["genres", "feel", "sound", "pace", "energy"]) for t in group)
    accuracy = f"{sum(tested)}/{len(tested)}" if tested else "—"
    print(f"| {label} | {hits}/{len(group)} | {richer} | {accuracy} |")


def report(title, sample, file):
    print(f"\n## {title}\n")
    rows = list(csv.DictReader((HERE / sample).open(), delimiter="|"))
    values = [json.loads(line) for line in Path(file).read_text().splitlines()]
    result = [score(row, data) for row, data in zip(rows, values, strict=True)]
    print("| Group | Found | With musical labels or levels | Passed / attempted |")
    print("|---|---:|---:|---:|")
    line("All", result)
    line("2023 onward", [tests for r, tests in zip(rows, result) if int(r["year"]) > 2022])
    for key in ["year", "genres", "language"]:
        groups = collections.defaultdict(list)
        for row, tests in zip(rows, result):
            bucket = row[key].split(",")[0]
            if key == "year":
                bucket = bucket[:3] + "0s"
            groups[bucket].append(tests)
        for label in sorted(groups):
            line(label, groups[label])
    print("\n| Fact | Passed / attempted | Missing |\n|---|---:|---:|")
    for axis in AXES:
        tests = [t[axis] for t in result if axis in t]
        print(f"| {axis} | {sum(tests)}/{len(tests)} | {len(result)-len(tests)} |")
    print("\n**Misses** · " + ", ".join(r["title"] for r,t in zip(rows, result) if not t))
    print("\n**Disagreements** · " + ", ".join(r["title"] + " (" + ", ".join(k for k in t if not t[k]) + ")"
          for r,t in zip(rows, result) if False in t.values()))


if __name__ == "__main__":
    print("# Song audit\n\nSee HANDOVER.md for sampling, limitations and the scoring rules.")
    report("Before editorial selections", "sample.psv", sys.argv[1])
    report("With selections, before specific corrections", "sample.psv", sys.argv[2])
    report("Bundled table on the original sample, including corrections", "sample.psv", sys.argv[3])
    report("Bundled table on a second set without editorial entries", "holdout.psv", sys.argv[4])
