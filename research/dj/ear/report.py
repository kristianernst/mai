"""Score actual Swift predictions on a held-out metadata check and prior blind level assessments."""

from fit import challenge, hashcode
from reduce import HERE, ROOT, aliases, fold, items
from statistics import mean
import subprocess, sys
import audit
from collections import defaultdict


def scored():
    group = []
    # One positive, one fixed cross-family foil. Include blues rock vs hard rock.
    related = {
        "garage rock": "hard rock",
        "blues rock": "hard rock",
        "blues": "hard rock",
        "hard rock": "blues",
        "vocal jazz": "bebop",
        "bebop": "vocal jazz",
        "lo-fi": "drill",
        "drill": "lo-fi",
        "thrash metal": "soft rock",
        "yacht rock": "thrash metal",
        "hip hop": "lo-fi",
        "instrumental hip hop": "drill",
        "jazz": "drill",
        "pop": "hard rock",
        "rock": "drill",
    }
    # Demonstration tracks probed during development stay out of the report.
    fixtures = {
        ("AC/DC", "Back in Black"),
        ("AC/DC", "Thunderstruck"),
        ("B.B. King", "The Thrill Is Gone"),
        ("Nujabes", "Feather"),
        ("ABBA", "Dancing Queen"),
    }
    for k, a, t, lang, s, vocal in challenge(keys_needed=False):
        if (a, t) in fixtures:
            continue
        other = related.get(s, "heavy metal" if s not in ("metal", "heavy metal") else "jazz")
        group.append((a, t, lang, s, other, [1, 0, vocal, None, None]))
    for r in audit.references():
        if "blind" not in r or "prior" in r or hashcode(r["key"]) % 3 != 0:
            continue
        s = next((aliases.get(fold(t)) for t in items(r["genres"]) if fold(t) in aliases), "unknown")
        group.append(
            (
                r["artist"],
                r["title"],
                r["language"] or "unknown",
                s,
                "jazz",
                [None, None, None, *r["blind"][:2]],
            )
        )
    text = "".join(
        "\t".join([a, t, s if s != "unknown" else "jazz", other]) + "\n" for a, t, l, s, other, y in group
    )
    proc = subprocess.run(
        [sys.argv[1], ROOT / "Mai/Resources/Songs"], input=text, text=True, capture_output=True, check=True
    )
    print(proc.stderr.strip())
    values = defaultdict(list)
    for (a, t, lang, s, other, ys), row in zip(group, proc.stdout.splitlines(), strict=True):
        for i, (y, v) in enumerate(zip(ys + ys[:3], row.split("\t"), strict=True)):
            if y is None:
                continue
            fact = [
                "style",
                "style",
                "voice",
                "pace",
                "energy",
                "artist style",
                "artist style",
                "artist voice",
            ][i]
            result = None
            if v != "-":
                p, confidence = map(float, v.split(","))
                pred = (1 if p <= 0.35 else 3 if p >= 0.65 else 2) if i in (3, 4) else int(p >= 0.5)
                result = (pred == y, confidence)
            for axis, key in [("all", "all"), ("language", lang), ("style", s)]:
                values[fact, axis, key].append(result)
            if i not in (3, 4):
                values[fact, "class", str(y)].append(result)
            if i in (0, 1, 5, 6):
                values[fact, "named" if y else "foil", s].append(result)
            if result:
                values[fact, "confidence", str(int(confidence * 10) / 10)].append(result)
    with (HERE / "scores.tsv").open("w") as f:
        print(
            "fact",
            "group",
            "label",
            "total",
            "answered",
            "correct",
            "accuracy",
            "mean certainty",
            sep="\t",
            file=f,
        )
        for (fact, axis, key), entries in sorted(values.items()):
            pairs = [r for r in entries if r]
            yes = sum(int(r[0]) for r in pairs)
            cols = [
                fact,
                axis,
                key,
                len(entries),
                len(pairs),
                yes,
                round(yes / len(pairs), 4) if pairs else "-",
                round(mean(r[1] for r in pairs), 4) if pairs else "-",
            ]
            print(*cols, sep="\t", file=f)
            if axis in ("all", "class", "confidence"):
                print(*cols)


if __name__ == "__main__":
    scored()
