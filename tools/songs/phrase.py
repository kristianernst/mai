"""Small synthetic test of remembering a phrase with incorrect words. No recordings or text."""
import math
import random
from statistics import median


def relative(events):
    # Times span successive syllable starts. The length of the last held note
    # is intentionally unused because the listener may trail off or stop early.
    durations = [dt for _, dt in events[:-1]]
    center = median(durations)
    return [(word, math.log2(dt / center) if i+1 < len(events) else None)
            for i, (word, dt) in enumerate(events)]


def distance(query, target, timing):
    # Edit distance over short sequences. An insertion/deletion also disturbs
    # the neighboring interval. Clip its contribution instead of forbidding it.
    prev = [0.7*i for i in range(len(target)+1)]
    for i, (a,x) in enumerate(query, 1):
        curr = [0.7*i]
        for j, (b,y) in enumerate(target, 1):
            cost = float(a != b)
            if timing and x is not None and y is not None:
                cost = 0.5*cost + 0.5*min(abs(x-y),1)
            curr.append(min(prev[j]+0.7, curr[-1]+0.7, prev[j-1]+cost))
        prev = curr
    return prev[-1] / max(len(query),len(target))


def trial(condition):
    rng = random.Random(5748)
    for _ in range(100):
        # One close text rival with the mistaken word, and ten nearby phrases.
        # All are invented integer IDs. The source of the query is indexed at 0.
        words = rng.sample(range(100),8)
        def cadence():
            return [rng.choice([1,1,2,2,3,4]) for _ in words]
        times = cadence()
        bank = [list(zip(words,times))]
        for i in range(11):
            other = words.copy()
            other[5] = 100+i
            if i:
                other[rng.randrange(5)] = 150+i
            beat = times if condition=="shared timing" and i==0 else cadence()
            bank.append(list(zip(other,beat)))
        if condition != "correct words":
            words[5] = 100
        scale = rng.uniform(0.6,1.8)
        q = [(word,scale*dt*rng.uniform(0.88,1.12)) for word,dt in zip(words,times)]
        q[-1] = (q[-1][0],q[-1][1]*3)
        if condition == "dropped syllable":
            k = rng.randrange(1,5)
            q[k-1] = (q[k-1][0],q[k-1][1]+q[k][1])
            del q[k]
        if condition == "wrong timing":
            q = list(zip(words,cadence()))
        yield relative(q), [relative(b) for b in bank]


if __name__ == "__main__":
    print("# Phrase timing experiment\n")
    print("Invented events only. Each of 100 trials per row compares 12 short phrases. "
          "Each cell counts a win only when the true phrase is strictly first.\n")
    print("| Condition | Words | Words and timing | Rival first after removing true phrase, with margin ≥0.1 |")
    print("|---|---:|---:|---:|")
    for condition in ["correct words","one wrong word","dropped syllable","shared timing","wrong timing"]:
        wins = [0,0]
        wrong = 0
        for query,bank in trial(condition):
            for mode in [0,1]:
                costs = [distance(query,candidate,mode) for candidate in bank]
                wins[mode] += costs[0] < min(costs[1:])
            first,second = sorted(costs[1:])[:2]
            wrong += second-first >= 0.1
        print(f"| {condition} | {wins[0]} | {wins[1]} | {wrong} |")
    print("""
Each phrase has eight invented token IDs and their inter-onset intervals.
The listener goes at 0.6–1.8 times the original duration with ±12% jitter and holds
the last sound three times as long. Ignore the final duration, scale by the median
interval and compare the log ratios. Edit distance permits both skipped syllables
and changed tokens. In the error cases the remembered word matches a deliberately
misleading rival. The dropped case also loses one interior syllable. Two negative
controls give the rival identical timing or supply unrelated timing. The last column
removes the answer altogether and checks a deliberately naive separation rule.

This is a stress test of a mechanism, with no estimate of real voice performance.
Strong timing can rescue otherwise misleading matches and can also be wrong.
A recording's overall pace gives no reference for individual syllables. There is
no phrase index in the song table. Only consider a permitted phrase reference,
with separate word and timing evidence, an explicit unknown option and confirmation.
A margin alone cannot authorize a guess. Nothing here listens or starts playback.""")
