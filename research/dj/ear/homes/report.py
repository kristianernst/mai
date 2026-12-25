"""Write the random holdout audit, country coverage and marked first-15 lists."""

import csv
import json
import random
from collections import Counter

from collect import BASE, HERE, profiles
from expect import CASES
from geography import adjectives, groups


def audit(ranked, dest):
    sample = random.Random(20261223).sample(sorted(profiles), 200)
    frozen = (HERE / "sample.tsv").read_text().splitlines()[1:]
    assert frozen == [k + "\t" + profiles[k][0] for k in sample]
    judged = dict(csv.reader((HERE / "manual.tsv").read_text().splitlines()[1:], delimiter="\t"))
    assert list(judged) == sample
    bykey = {r[0]: r for r in ranked}
    totals = Counter()
    with (dest / "audit.tsv").open("w") as f:
        print("name", "reference", "lookup", "countries", "method", "Wikidata", "result", sep="\t", file=f)
        for k in sample:
            reference = judged[k]
            name = profiles[k][0]
            row = bykey.get(k)
            got = [] if not row else row[4]
            national = [c for c in (row[3] if row else []) if adjectives[c] not in groups]
            if not national:
                status = "missing"
            elif reference == "?":
                status = "unverified"
            elif set(national) <= set(reference.split("/")):
                status = "right"
            else:
                status = "wrong"
            totals[status] += 1
            print(
                name,
                reference,
                ",".join(got),
                "/".join(national),
                row[7] if row else "",
                row[6] if row else "",
                status,
                sep="\t",
                file=f,
            )
    print("sample", dict(totals))
    counts = Counter(c for r in ranked for c in r[4])
    known = Counter(c for r in ranked if r[0] in profiles for c in r[4])
    print("market coverage", min(counts.items(), key=lambda x: x[1]))
    assert set(counts) == set(adjectives.values()) | set(groups)
    with (dest / "coverage.tsv").open("w") as f:
        print("origin", "artists", "existing profiles", "additional", sep="\t", file=f)
        for c, n in sorted(counts.items()):
            print(c, n, known[c], n - known[c], sep="\t", file=f)
    print("evidence paths", dict(Counter(r[7] for r in ranked)))
    print(
        "regional memberships only",
        sum(set(r[4]) <= groups.keys() for r in ranked),
        "profiles",
        sum(set(r[4]) <= groups.keys() and r[0] in profiles for r in ranked),
    )


def panels(dest):
    lists = (BASE / "first.tsv").read_text().splitlines()
    assert [r.split("\t")[0] for r in lists] == CASES
    notes = {}
    for case, artist, flag, note in csv.reader(
        (HERE / "review.tsv").read_text().splitlines()[1:], delimiter="\t"
    ):
        notes[(case, artist)] = (flag, note)
    lines = [
        "# The first 15 artists returned by the Swift lookup",
        "",
        "The ranking combines Wikidata sitelinks with the number of credited works. A **×** marks a poor fit. A **?** marks a borderline or unverified fit. The review does not change the stored rankings.",
        "",
    ]
    flagged = Counter()
    count = 0
    for line in lists:
        case, n, *artists = line.split("\t")
        assert len(artists) == min(15, int(n))
        count += len(artists)
        lines.extend([f"## {case} ({n} available)", ""])
        numbered = []
        for i, a in enumerate(artists, 1):
            flag, note = notes.pop((case, a), ("", ""))
            marked = f" **{flag}** {note}" if flag else ""
            if flag:
                flagged[flag] += 1
            numbered.append(f"{i}. {a}{marked}")
        lines.extend(numbered + [""])
    print("slots", count, "review", dict(flagged))
    assert not notes, notes
    (dest / "lists.md").write_text("\n".join(lines) + "\n")


if __name__ == "__main__":
    ranked = json.loads((BASE / "ranked.json").read_text())
    audit(ranked, BASE)
    if (HERE / "review.tsv").exists():
        panels(BASE)
