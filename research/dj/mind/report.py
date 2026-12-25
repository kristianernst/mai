"""Summarize the silent probe's chosen sets. Empty requests contribute zero songs."""
import json
import math
import statistics
import sys
from pathlib import Path


def summarize(name):
    rows = json.loads(Path(name).read_text())
    times = sorted(x['seconds'] for x in rows)
    choices = [[row['now']] + row['queue'][:7] if row['now'] not in ('', '(same)') else [] for row in rows]
    print(name, len(rows), 'requests,', sum(map(bool, choices)), 'changes')
    if any(len(x) > 6 for x in choices):
        print('full sets of eight', sum(len(x) == 8 for x in choices))
    print('median / p90 / max', *(round(n, 3) for n in (statistics.median(times), times[math.ceil(0.9*len(rows))-1], times[-1])))
    print('metadata calls per request', round(statistics.mean(len(x['asked']) for x in rows), 2))
    names = [[track.split(" — ")[-1].split(", ")[0].lower() for track in choice] for choice in choices]
    print('same primary artist in a row', sum(a == b for queue in names for a, b in zip(queue, queue[1:])))
    return {row['id']: row for row in rows}


if __name__ == '__main__':
    runs = [summarize(path) for path in sys.argv[1:]]
    if len(runs) == 2:
        assert runs[0].keys() == runs[1].keys()
        for key in runs[0]:
            print(key, *(run[key]['now'] for run in runs), sep='\t')
