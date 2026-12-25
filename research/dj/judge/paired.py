"""Slot and listener comparisons on two equally graded, complete private runs."""
from collections import Counter
import argparse
import json
from pathlib import Path
from statistics import median

from judge import LAB, panel
from score import artist, key, normal

WINDOWS = {'first': range(1), 'opening': range(8), 'tail': range(8, 30)}


def read(run):
    if run.resolve().parent != (LAB/'runs').resolve():
        raise ValueError('Compare private run directories')
    data = {p.stem: json.loads(p.read_bytes()) for p in (run/'replay').glob('*.json')}
    audit = json.loads((run/'scores.audit.json').read_bytes())
    for name, row in data.items():
        if [t['id'] for t in row['songs']] != [t['track'] for t in audit[name]]:
            raise ValueError('Scores and queue differ')
    return data, audit


def changes(old, new, positions):
    counts = Counter()
    for i in positions:
        a, b = [v[i]['mark'] if i < len(v) else 'gap' for v in (old, new)]
        counts[a, b] += 1
    return counts


def flow(queues, names):
    stats = Counter()
    variety = []
    for name in names:
        tracks = queues[name]['songs']
        leads = [artist(t) for t in tracks]
        variety.append(len(set(leads)))
        top = max(Counter(leads).values(), default=0)
        stats['sets'] += 1
        stats['tracks'] += len(tracks)
        stats['artists_per_set_sum'] += len(set(leads))
        stats['max_share_sum'] += top
        stats['eight_or_more_by_one_artist'] += int(top >= 8)
        stats['one_artist'] += int(len(leads) >= 8 and len(set(leads[:8])) == 1)
        if len(leads) >= 8:
            stats['full_eight'] += 1
            stats['artists_first_eight_sum'] += len(set(leads[:8]))
            stats['four_or_fewer_in_eight'] += int(len(set(leads[:8])) <= 4)
    if variety:
        stats['median_distinct_artists'] = median(variety)
    return stats


def voice(audit, names, places, lengths, other=None):
    results = Counter()
    for name in names:
        flags = [audit[name][i]['facts'] for i in places if i < lengths[name]]
        results['positions'] += len(flags)
        results['leaks'] += sum('vocals' in f for f in flags)
        results['unknown'] += sum('vocals' not in f and '!vocals' not in f for f in flags)
        results['affected_sets'] += int(any('vocals' in f for f in flags))
        if other is not None:
            for i in places:
                if i >= lengths[name]:
                    continue
                here, there = [set(side[name][i]['facts']) for side in (audit, other)]
                if here & {'vocals','!vocals'} and there & {'vocals','!vocals'}:
                    results['both_known'] += 1
                    results['leak_here_only'] += int('vocals' in here and '!vocals' in there)
    return results


def taste(queues, audit, names, lengths, profiles):
    favorites = {p:{normal(a) for a, _ in pairs} for p, pairs in profiles.items()}
    results = Counter()
    for name in names:
        profile = queues[name]['profile']
        for i, t in enumerate(queues[name]['songs'][:lengths[name]]):
            lead = artist(t)
            for p, artists in favorites.items():
                if lead in artists:
                    bucket = 'own' if p == profile else 'peer_sum'
                    results[bucket] += 1
                    results[p+'_'+bucket] += 1
                    if audit[name][i]['mark'] == 'hit':
                        results[bucket+'_fit'] += 1
    return results


def compare(first, second):
    if (first/'evidence.sha256').read_bytes() != (second/'evidence.sha256').read_bytes():
        raise ValueError('Rescore both versions on the same evidence')
    (a, old), (b, new) = read(first), read(second)
    rows, profiles = panel()
    expected = {r['id']+'-'+p for r in rows for p in profiles}
    if set(a) != expected or set(b) != expected:
        raise ValueError('Incomplete pairing')
    for split in ('all','open','hidden'):
        cases = [r for r in rows if split == 'all' or r['id'].startswith('O' if split == 'open' else 'H')]
        names = sorted(r['id']+'-'+p for r in cases for p in profiles)
        for label, places in WINDOWS.items():
            counts = Counter()
            for name in names:
                counts.update(changes(old[name], new[name], places))
            for left in ('hit','miss','?','gap'):
                print(split, label, left, *[counts[left, right] for right in ('hit','miss','?','gap')], sep='\t')
        shared = [n for n in names if len(a[n]['songs']) == len(b[n]['songs']) == 30]
        lengths = {n:min(len(a[n]['songs']), len(b[n]['songs'])) for n in names}
        quiet = [r['id']+'-'+p for r in cases if 'vocals' in r['exclude'].split(',') for p in profiles]
        for tag, queues, marks in [('old', a, old), ('new', b, new)]:
            print(split, tag, 'paired_full_sets', dict(flow(queues, shared)), sep='\t')
            print(split, tag, 'paired_favorites', dict(taste(queues, marks, names, lengths, profiles)), sep='\t')
            for label, places in WINDOWS.items():
                other = new if tag == 'old' else old
                print(split, tag, 'paired_voice', label, dict(voice(marks, quiet, places, lengths, other)), sep='\t')
            for size in (1, 8, 30):
                # A non-start or changed queue length alone cannot indicate taste.
                sequences = []
                for case in cases:
                    lists = [queues[case['id']+'-'+p]['songs'][:size] for p in profiles]
                    if any(len(q[case['id']+'-'+p]['songs']) < size
                           for q in (a, b) for p in profiles):
                        continue
                    sequences.append([tuple(map(key, s)) for s in lists])
                print(split, tag, size, 'both_full', len(sequences), 'order_differs',
                      sum(len(set(ss)) > 1 for ss in sequences), 'membership_differs',
                      sum(len(set(map(frozenset, ss))) > 1 for ss in sequences), sep='\t')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('old', type=Path)
    parser.add_argument('new', type=Path)
    args = parser.parse_args()
    print('split\twindow\told\\new\thit\tmiss\t?\tgap')
    compare(args.old, args.new)
