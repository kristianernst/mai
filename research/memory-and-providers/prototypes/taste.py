"""One binary facet, two situations. Predict before each new exposure, using no future labels."""
from random import Random
from statistics import mean

def run(seed,scenario):
    r = Random(seed)
    past = []
    outcomes = [[],[],[]]
    for i in range(60):  # one new session, recording and artist per step
        situation = r.randrange(2)
        preference = 1 if scenario=='stable' else (1,-1)[situation]
        if scenario=='noise':
            preference = r.choice((-1,1))
        if scenario=='drift' and i>=42:
            preference *= -1
        # Both hypothetical candidates differ only in which pole of this facet they have.
        def estimate(scope):
            pairs = [(weight*2**(-(i-idx)/(30 if scope is None else 7)),polarity)
                     for idx,ctx,weight,polarity in past
                     if (scope is None or ctx==scope) and i-idx<=30]
            return sum(w*p for w,p in pairs)/(4+sum(w for w,_ in pairs))
        g = estimate(None)
        n = sum(ctx==situation and i-idx<=30 for idx,ctx,_,_ in past)
        a = n/(n+8) if n>=3 else 0
        blended = (1-a)*g+a*estimate(situation)
        for arm,pred in enumerate((0,g,blended)):
            if i>=42:
                outcomes[arm].append(.5 if abs(pred)<.08 else int(pred*preference>0))
        # Random exposure. No information for half the sessions, 20% flipped labels.
        pole = r.choice((-1,1))
        if r.random()<.5:
            continue
        positive = (pole==preference) != (r.random()<.2)
        past.append((i,situation,3 if positive else 1,pole if positive else -pole))
    return list(map(mean,outcomes))

for scenario in ('stable','situational','drift','noise'):
    pairs = [run(seed,scenario) for seed in range(7410,7530)]
    diff = [b-a for _,a,b in pairs]
    print(scenario,'neutral/global/blended',*(round(mean(col),3) for col in zip(*pairs)),
          'blend wins/losses/ties',sum(d>0 for d in diff),sum(d<0 for d in diff),diff.count(0.0))

