"""Measure the same listeners and requests by the path that opened the new queue."""
import argparse
from collections import Counter, defaultdict
import json
from statistics import median
from pathlib import Path

from judge import digest, list_probes, panel, tape_for
from paired import read, taste
from score import artist, key


def by_route(queues, profiles):
    """Route comes from the chosen plan. Keep mixed paths and silence visible."""
    groups = defaultdict(list)
    for case in sorted({r['id'] for r in queues.values()}):
        group = [queues[case+'-'+p] for p in profiles]
        paths = {r['route'] for r in group}
        groups[paths.pop() if len(paths) == 1 else 'mixed'].append(case)
    return dict(groups)


def alternate(leads):
    return any(leads[i] != leads[i+1] and leads[i:i+6] == leads[i:i+2]*3
               for i in range(len(leads)-5))


def structure(queues, names):
    variety = []
    results = Counter()
    for name in names:
        leads = [artist(t) for t in queues[name]['songs']]
        variety.append(len(set(leads)))
        results['sets'] += 1
        results['artists'] += variety[-1]
        results['eight_by_one'] += int(max(Counter(leads).values(), default=0) >= 8)
        results['alternating'] += int(alternate(leads))
        results['five_leads_opening'] += int(len(leads) >= 8 and len(set(leads[:8])) >= 5)
    if variety:
        results['median'] = median(variety)
    return results


def variation(queues, cases, profiles, size):
    counts = Counter()
    for case in cases:
        choices = [tuple(key(t) for t in queues[case+'-'+p]['songs'][:size]) for p in profiles]
        if all(len(row) == size for row in choices):
            counts['filled'] += 1
            counts['membership'] += int(len(set(map(frozenset, choices))) > 1)
            counts['sequence'] += int(len(set(choices)) > 1)
    return counts


def summarize(versions, cases, profiles, size):
    """Match depth across all builds AND listeners for each request."""
    names = [c+'-'+p for c in cases for p in profiles]
    depths = {c:min([size]+[len(q[c+'-'+p]['songs']) for q, _ in versions for p in profiles])
              for c in cases}
    lengths = {c+'-'+p:depths[c] for c in cases for p in profiles}
    filled = [c for c in cases if depths[c] == size]
    results = []
    for queues, scores in versions:
        row = dict(opportunities=sum(lengths.values()), **variation(queues, filled, profiles, size))
        row.update(taste(queues, scores, names, lengths, profiles))
        results.append(row)
    return results


def probes(run):
    folder = run/'list-probes'
    log = (folder/'replay.log').read_text(errors='replace')
    if ('** TEST EXECUTE SUCCEEDED **' not in log and '** TEST SUCCEEDED **' not in log
            or 'Missing searches' in log or (folder/'replay/missing-searches').exists()):
        raise ValueError('List probe replay failed')
    tape = tape_for(run).with_name(tape_for(run).name+'-lists')
    jobs = list_probes()
    expected = {r['id']+'-'+r['profile'] for r in jobs}
    queues = {p.stem:json.loads(p.read_bytes()) for p in (folder/'replay').glob('*.json')}
    if set(queues) != expected or any(r['modelCalls'] or name != r['id']+'-'+r['profile']
                                      for name, r in queues.items()):
        raise ValueError('Incomplete list control')
    used = sorted({k for r in queues.values() for k in r['calls']})
    if (folder/'used.sha256').read_text() != ''.join(f"{digest(tape/(k+'.json'))} {k}.json\n" for k in used):
        raise ValueError('Changed list recordings')
    # No correctness labels for these extra prompts. Only listener variation is measured.
    return queues, {n:[dict(mark='?') for _ in r['songs']] for n,r in queues.items()}


def show(versions, profiles):
    groups = by_route(versions[-1][0], profiles)
    for label, cases in groups.items():
        print('route', label, len(cases))
        for size in (1, 8, 30):
            for i, row in enumerate(summarize(versions, cases, profiles, size)):
                print(i, size, row)
    names = list(versions[0][0])
    full = [n for n in names if all(len(q[n]['songs']) == 30 for q,_ in versions)]
    for i, (q, _) in enumerate(versions):
        print(i, 'all', dict(structure(q, names)), 'all full', dict(structure(q, full)))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('runs', type=Path, nargs='+')
    args = parser.parse_args()
    if len({(r/'evidence.sha256').read_text() for r in args.runs}) != 1:
        raise ValueError('Unequal evidence')
    _, profiles = panel()
    show([read(r) for r in args.runs], profiles)
    if (args.runs[-1]/'list-probes').exists():
        print('Supplement only')
        show([probes(args.runs[-1])], profiles)
