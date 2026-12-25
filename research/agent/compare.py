"""Review ./verify ask results against the listener's intention.

    python3 research/agent/compare.py queue build/verify/answers-1.json
    python3 research/agent/compare.py queue batch*.json --detail K1 K7
    python3 research/agent/compare.py queue batch*.json --marks review.txt

Each row hides which run came first. Look at the whole queue with --detail before
judging constraints, swaps or long sets. A tool call alone doesn't prove an effect.
Copy the review code to the first line of review.txt. Then group IDs by the marks
for A and B, e.g. "++ K1 K2", "-+ K3", "+? K4". Use + for a complete match, -
for a miss (including an unwanted action), ? if the evidence doesn't tell us.
"""
import argparse
from collections import defaultdict, deque
from hashlib import sha256
import json
from math import isfinite
from pathlib import Path
from statistics import median

HERE = Path(__file__).resolve().parent
LISTS = {"everyday": HERE.parent / "dj/requests/release.txt",
         "queue": HERE.parent / "dj/requests/queue.txt", "unseen": HERE / "unseen.txt"}


def requests(path):
    rows = {}
    for line in path.read_text().splitlines():
        if line.strip() and not line.startswith("#"):
            key, seed, words, goal = map(str.strip, line.split("|"))
            if key in rows:
                raise SystemExit(f"Duplicate ID {key}")
            prefix = "play " + seed.replace(" / ", " by ") + " >> " if seed else ""
            rows[key] = (prefix + words, goal)
    return rows


def read(paths, rows):
    # Some prompts appear twice, with separate rubrics. Keep every occurrence.
    found = defaultdict(deque)
    for path in paths:
        for a in json.loads(path.read_text()):
            if not isinstance(a, dict) or not {"said", "song", "queue", "state", "minutes", "steps", "reply", "seconds"} <= a.keys():
                raise SystemExit(f"Incomplete answer in {path} for {a.get('said') if isinstance(a, dict) else a}")
            if not a["state"] or not isfinite(a["seconds"]) or a["seconds"] < 0:
                raise SystemExit(f"Invalid answer in {path} for {a['said']}")
            found[a["said"]].append(a)
    results = {}
    for key, (words, _) in rows.items():
        if not found[words]:
            raise SystemExit(f"Missing answer for {key} {words}")
        results[key] = found[words].popleft()
    for words, extra in found.items():
        if extra:
            raise SystemExit(f"Unexpected or repeated answer for {words}")
    return results


def show(label, answer, detail):
    queue = answer["queue"]
    print(f"  {label} {answer['state']} {answer['song']} (+{len(queue)}, {answer['minutes']} min) {answer['reply']}")
    if queue:
        sample = queue if detail or len(queue) <= 4 else [*queue[:2], "…", *queue[-2:]]
        print("    " + " / ".join(sample))
    if detail:
        for step in answer["steps"]:
            print("    " + step)


def score(path, code, swaps):
    check, *lines = path.read_text().splitlines() or [""]
    if check.strip() != code:
        raise SystemExit("These marks are for a different pair of runs or different requests.")
    marks = {}
    for line in filter(str.strip, lines):
        pair, *keys = line.split()
        if len(pair) != 2 or set(pair) - set("+-?") or not keys:
            raise SystemExit(f"Invalid marks {line}")
        for key in keys:
            if key not in swaps or key in marks:
                raise SystemExit(f"Unexpected or repeated ID {key}")
            marks[key] = pair[::-1] if swaps[key] else pair
    if missing := swaps.keys() - marks.keys():
        raise SystemExit("Missing marks for " + " ".join(sorted(missing)))
    for i, label in enumerate(["Before", "After"]):
        grades = [pair[i] for pair in marks.values()]
        print(f"{label} {grades.count('+')}/{len(marks)} right, {grades.count('-')} wrong, {grades.count('?')} unverified")
    for pair, label in [("-+", "Improved"), ("+-", "Regressed"), ("?", "Unverified on either run")]:
        keys = [key for key, grade in marks.items() if pair in grade]
        print(label, len(keys), *keys)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("suite", choices=LISTS)
    parser.add_argument("after", type=Path, nargs="+")
    parser.add_argument("--before", type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--detail", nargs="*", metavar="ID")
    mode.add_argument("--marks", type=Path)
    args = parser.parse_args()
    rows = requests(LISTS[args.suite])
    before = read([args.before or HERE / "before" / f"{args.suite}.json"], rows)
    after = read(args.after, rows)
    code = sha256(json.dumps([rows, before, after], sort_keys=True).encode()).hexdigest()[:16]
    swaps = {key: sha256((code + key).encode()).digest()[0] % 2 for key in rows}
    print(code)
    times = [[a["seconds"] for a in run.values() if a["state"] != "crash"] for run in (before, after)]
    print(f"{len(rows)} cases, {len({w for w, _ in rows.values()})} distinct prompts, "
          f"non-crashing turns {len(times[0])} → {len(times[1])}")
    if all(times):
        old, new = map(median, times)
        print(f"Last turn median {old:.2f}s → {new:.2f}s ({new-old:+.2f}s)")
    if args.marks:
        return score(args.marks, code, swaps)
    for key in args.detail or rows:
        if key not in rows:
            raise SystemExit(f"Unknown ID {key}")
        words, goal = rows[key]
        print(f"{key} {words} → {goal}")
        pair = [before[key], after[key]]
        if swaps[key]:
            pair.reverse()
        for label, answer in zip("AB", pair):
            show(label, answer, args.detail is not None)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, TypeError) as error:
        raise SystemExit(str(error))
