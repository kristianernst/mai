"""Fictional 7-day recall tasks. Explicit assumptions, no music, no real users."""
from random import Random
from statistics import mean

# 120 independent weeks. Target is a known crossover played in the selected week.
# "Really liked" may have left no action. About 1/5 of distractors are crossovers.
def week(seed):
    r = Random(97000+seed)
    tracks = []
    for i in range(140):
        styles = r.choice([(0,0),(0,0),(1,0),(0,1),(1,1)]) if i else (1,1)
        heart = r.random() < (.05 if i else .55)
        repeat = r.random() < (.09 if i else .55)
        observed = [v if r.random()<.8 else 0 for v in styles]
        tracks.append((i, heart*3+repeat*2, sum(observed), r.random()))
    return tracks

for mask in ('full', 'no actions', 'no tags'):
    scores = [[],[],[],[]]
    for trial in range(120):
        tracks = week(trial)
        for arm,(actions,tags) in enumerate(((0,0),(1,0),(0,1),(1,1))):
            def score(t):
                _, a, g, recent = t
                return (actions*a*(mask!='no actions') + tags*2*g*(mask!='no tags'),recent)
            order = sorted(tracks,key=score,reverse=True)
            scores[arm].append(order.index(tracks[0])+1)
    print(mask,'top3 count /120, MRR')
    for name,ranks in zip(('recency','actions','tags','both'),scores):
        print(name,sum(x<=3 for x in ranks),round(mean(1/x for x in ranks),3))

