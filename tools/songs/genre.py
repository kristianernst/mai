"""Reproducible genre-only control. Do not ship this table."""
import collections
import csv
from pathlib import Path
import struct
import sys

from build import write_table
from annotations import LEVELS

HERE = Path(__file__).resolve().parents[2] / "research/song-knowledge"


def read_table(path):
    data = Path(path).read_bytes()
    magic, n = struct.unpack_from("<4sI", data)
    assert magic == b"SNG1"
    offsets = struct.unpack_from(f"<{n+1}I", data, 8)
    assert offsets[0] == 12 + 4*n and offsets[-1] == len(data)
    result = {}
    for start, end in zip(offsets, offsets[1:]):
        key, *row = data[start:end].decode().split("\t")
        assert len(row) == 9 and key not in result
        result[key] = row
    return result


def level(field):
    return 1 if int(field) <= 35 else 3 if int(field) >= 65 else 2


def main(source, output):
    rows = read_table(source)
    exclude = set()
    for name in ["frozen", "tempo"]:
        with (HERE / f"{name}.tsv").open(encoding="utf-8") as file:
            exclude.update(r["key"] for r in csv.DictReader(file, delimiter="\t"))
    counts = collections.defaultdict(lambda: [collections.Counter() for _ in range(3)])
    for key, row in rows.items():
        if key in exclude or not row[2] or not all(row[3:6]):
            continue
        for genre in row[2].split(","):
            for count, value in zip(counts[genre], (level(row[3]), level(row[4]), row[5].split(",")[0])):
                count[value] += 1
    for row in rows.values():
        votes = [counts[g] for g in row[2].split(",") if counts[g][0].total() >= 5]
        row[3:6] = ["", "", ""]
        if votes:
            def mode(i):
                values = sorted({v for vote in votes for v in vote[i]})
                return max(values, key=lambda v: sum(vote[i][v] / vote[i].total() for vote in votes))
            row[3:6] = [LEVELS[str(mode(0))], LEVELS[str(mode(1))], mode(2)]
        if row[8] == "m":
            row[8] = "s"
    write_table(Path(output), rows)


if __name__ == "__main__":
    main(*sys.argv[1:])
