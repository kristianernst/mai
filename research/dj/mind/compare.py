"""Descriptive comparison of the two silent app runs. No audio or hidden labels."""
import csv
from pathlib import Path
import re
import sys
import unicodedata

import report


def normalized(text):
    return re.sub(r"[^a-z0-9]", "", unicodedata.normalize("NFKD", text.lower()))


def summary(data, cases):
    adjacent = versions = changes = filled = 0
    for row in data.values():
        if row["now"] in ("", "(same)"):
            continue
        changes += 1
        songs = [row["now"]] + row["queue"][:5]
        filled += len(songs)
        names = [track.split(" — ")[-1].split(", ")[0].lower() for track in songs]
        adjacent += sum(a == b for a, b in zip(names, names[1:]))
        titles = [normalized(re.split(r"\s+[([–-]", track.split(" — ")[0])[0]) for track in songs]
        versions += len(titles) - len(set(titles))
    print("changed / first six filled / adjacent artists / repeated title stems", changes, filled, adjacent, versions)
    # Where the open request explicitly names a style, can we see that name in a playlist search?
    named = [case for case in cases if case["kind"] == "style"]
    searched = [case["id"] for case in named if any(
        query.startswith("playlists ") and normalized(case["must"].split(",")[0]) in normalized(query)
        for query in data[case["id"]]["asked"])]
    print("specific playlist searches on style requests", len(searched), "/", len(named))
    voice = [x["id"] for x in cases if "lofi-beats" in x["must"]]
    for key in voice:
        row = data[key]
        print(key, row["now"], len(row["queue"][:5]))
    print("lofi opener with featured credit", sum("feat." in data[key]["now"].lower() for key in voice), "/", len(voice))
    print("under six", [key for key, row in data.items() if not row["now"] or row["now"] == "(same)" or len(row["queue"]) < 5])


if __name__ == "__main__":
    with Path(sys.argv[1]).open() as source:
        cases = list(csv.DictReader(source, delimiter="\t"))
    for name in sys.argv[2:]:
        data = report.summarize(name)
        assert list(data) == [row["id"] for row in cases]
        summary(data, cases)
