"""Report a disjoint replication with the locked model, without pooling it into the original."""
import math
import statistics
import sys
from pathlib import Path

def read(path):
    rows = [line.split() for line in Path(path).read_text().splitlines()]
    assert all(row[0] == "random" for row in rows)
    assert [int(r[1]) for r in rows] == list(range(212000, 213024))
    return [float(r[2]) for r in rows]

old, new = map(read, sys.argv[1:])
diff = [b - a for a, b in zip(old, new)]
print("n", len(old), "incumbent", statistics.mean(old), "proposed", statistics.mean(new),
      "delta", statistics.mean(diff), "SE", statistics.stdev(diff) / math.sqrt(len(old)))
