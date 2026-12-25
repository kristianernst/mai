"""Summarise matched, previously frozen listeners. Input files are output from main.swift."""
import math
import statistics
import sys
from pathlib import Path

def read(path):
    data = {}
    for line in Path(path).read_text().splitlines():
        case, seed, score, neutral, top, count, changed = line.split()
        key = (case, int(seed))
        assert key not in data
        data[key] = (float(score), float(neutral), int(top), int(count), int(changed))
    return data

control, global_fit, proposed = map(read, sys.argv[1:])
cases = "stable situation reversal detour random passive sparse blend".split()
expected = {(case, seed) for case in cases for seed in range(85100, 85228)}
assert control.keys() == global_fit.keys() == proposed.keys() == expected
assert all(control[k][1] == proposed[k][1] == global_fit[k][1] for k in expected)
mean = statistics.mean
print("history neutral incumbent global proposed delta se wins losses top1_old top1_new changed discoveries")
for case in cases:
    keys = sorted(k for k in expected if k[0] == case)
    def average(data, column=0):
        return mean(data[k][column] for k in keys)
    delta = [proposed[k][0] - control[k][0] for k in keys]
    print(case, *(f"{v:.5f}" for v in [average(control, 1), average(control), average(global_fit), average(proposed),
                                     mean(delta), statistics.stdev(delta) / math.sqrt(len(delta))]),
          sum(d > 1e-8 for d in delta), sum(d < -1e-8 for d in delta),
          *(sum(data[k][i] for k in keys) for data, i in [(control, 2), (proposed, 2), (proposed, 4), (proposed, 3)]))
