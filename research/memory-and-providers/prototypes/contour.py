"""An optimistic note-only stress test. Audio extraction is deliberately absent."""
from random import Random
from statistics import median
from time import perf_counter

def tune(r):
    return [r.choice((-2,-1,-1,0,0,1,1,2)) for _ in range(20)]

def distance(query, target):
    # Already transposition invariant (intervals). Unknown excerpt offset.
    return min(sum(abs(a-b) for a,b in zip(query,target[j:]))
               for j in range(len(target)-len(query)+1))

r = Random(210)
catalog = [tune(r) for _ in range(500)]
for length in (4,10):
    for errors in (0,2):
        hit,unique,times = 0,0,[]
        for trial in range(50):
            idx = r.randrange(len(catalog))
            start = r.randrange(21-length)
            q = catalog[idx][start:start+length]
            for i in r.sample(range(length),errors):
                q[i] += r.choice((-1,1))
            t = perf_counter()
            scores = [distance(q,c) for c in catalog]
            times.append(1000*(perf_counter()-t))
            best = min(scores)
            unique += scores.count(best)==1
            hit += scores.count(best)==1 and scores[idx]==best
        print(length,'intervals',errors,'edits: unique best, unique correct /50, median ms',
              unique, hit, round(median(times),2))

