"""Summarize a paired size sweep. Numbers in CSV are percentages or milliseconds."""
import csv
import hashlib
import json
from pathlib import Path
import re
import statistics
import sys


def percent(n, d):
    return round(100 * n / d, 4) if d else None


def describe(work, name, model, labels):
    if name == "DanceMotion":
        width, seed = 48, None
        file = Path(__file__).resolve().parents[3] / "Mai/Resources/DanceMotion.mlmodel"
    else:
        width, seed = map(int, re.fullmatch(r"w(\d+)-s(\d+)", name).groups())
        file = work / "candidates" / (name + ".mlmodel")
    clean, stress, films = model["validation"], model["stress"], model["rendered"]
    groups = [f for k, f in films["files"].items() if k in {"two", "three", "three-small", "small"}]
    row = {
        "model": name, "width": width, "seed": seed, "bytes": file.stat().st_size,
        "sha256": hashlib.sha256(file.read_bytes()).hexdigest(),
        "validation": percent(clean["correct"], clean["total"]),
        "stress": percent(stress["correct"], stress["total"]),
        "stress_accepted_correct": percent(stress["confidentCorrect"], stress["total"]),
        "stress_accepted_wrong": percent(stress["confident"] - stress["confidentCorrect"], stress["total"]),
        "films": percent(films["correct"], films["total"]),
        "groups": percent(sum(f["correct"] for f in groups), sum(f["total"] for f in groups)),
        "false_cues": films["falseCues"],
        "impulses_found": sum(e["matched"] for e in films["events"].values()),
        "impulses_expected": sum(e["expected"] for e in films["events"].values()),
    }
    for key in ["reader1", "reader4"]:
        for percentile in ["p50ms", "p95ms"]:
            row[f"{key}_{percentile}"] = model[key][percentile]
    for i, key in enumerate(["front", "middle", "wide"]):
        row[key] = percent(stress["angleCorrect"][i], stress["total"] / 3)
    for i, label in enumerate(labels):
        counts = stress["matrix"][i]
        row[f"stress_{label}"] = percent(counts[i], sum(counts))
    return row


def main(work):
    results = json.loads((work / "scores.json").read_text())
    rows = [describe(work, name, model, results["labels"]) for name, model in results["models"].items() if name != "joints"]
    rows.sort(key=lambda r: (r["seed"] is not None, r["width"], r["seed"]))
    with (work / "comparison.csv").open("w", newline="") as out:
        writer = csv.DictWriter(out, fieldnames=rows[0].keys())
        writer.writeheader()
        writer.writerows(rows)

    print("Width   KiB  Runs   Validation   Stress (min–max)   Wide    Groups   False cues   4-person p95 ms")
    for width in [None] + sorted({r["width"] for r in rows if r["seed"] is not None}):
        group = [r for r in rows if (r["width"] if r["seed"] is not None else None) == width]

        def values(key):
            return [r[key] for r in group]

        def mean(key):
            data = values(key)
            return f"{statistics.mean(data):.2f}" if None not in data else "—"

        spread = f'{min(values("stress")):.1f}–{max(values("stress")):.1f}'
        print(f'{width or "app":>5} {group[0]["bytes"]/1024:5.0f} {len(group):>5} {mean("validation"):>12} '
              f'{mean("stress"):>8} ({spread}) {mean("wide"):>6} {mean("groups"):>8} {mean("false_cues"):>10} '
              f'{statistics.median(values("reader4_p95ms")):>15.3f}')


if __name__ == "__main__":
    main(Path(sys.argv[1]))
