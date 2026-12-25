"""Reproduce the two blind readings, paired comparisons and timing tables offline."""
from collections import Counter
import math
from statistics import median, mean
from blind import answer, arms, cases, here, order, songs

def marks(n):
    rows = (here / f"pass{n}.txt").read_text().split()
    if len(rows) != len(cases)*3:
        raise ValueError(f"Incomplete sheet {n}, got {len(rows)} answers")
    results = {}
    for i, (text,(arm,case)) in enumerate(zip(rows,order(n)),1):
        queue = songs(answer(arm,case))
        if text == "-":
            text = ""
        if len(text) != len(queue) or any(not "a" <= letter <= "x" for letter in text):
            raise ValueError(f"sheet {n}, row {i} has {text}, expected {len(queue)}")
        def unpack(letter):
            v = ord(letter) - 97
            return v//8,(v>>2)&1,(v>>1)&1,v&1
        results[arm,case["id"]] = list(map(unpack,text.ljust(8,"a")))
    return results

def total(sheet):
    return sum(2*f+t+c+flow for f,t,c,flow in sheet)

def wilson(p,n):
    z = 1.959964
    center = (p+z*z/2)/(n+z*z)
    half = z*math.sqrt(p*(1-p/n)+z*z/4)/(n+z*z)
    return f"{100*(center-half):.0f}–{100*(center+half):.0f}%"

def paired(rows, baseline):
    diff = [scores["new",r["id"]]-scores[baseline,r["id"]] for r in rows]
    w,t = sum(d>0 for d in diff),diff.count(0)
    return f"{w}/{t}/{len(diff)-w-t} ({wilson(w,len(diff))})"

def table(subsets):
    print("| Requests | n | Mai | Search | Shelf | vs Mai | vs search |")
    print("|---|---:|---:|---:|---:|---|---|")
    for title,rows in subsets:
        averages = " | ".join(f"{mean(scores[a,r['id']] for r in rows):.1f}" for a in arms)
        print(f"| {title} | {len(rows)} | {averages} | {paired(rows,'old')} | {paired(rows,'plain')} |")

def groups(rows, by):
    return [(v, [r for r in rows if r[by]==v]) for v in sorted(set(r[by] for r in rows))]

def times(rows):
    for a in arms:
        results = [answer(a,r) for r in rows]
        measured = [d["seconds"] for d in results if songs(d)]
        p95 = sorted(measured)[math.ceil(len(measured)*.95)-1]
        print(f"| {a} | {len(measured)}/{len(results)} | {median(measured):.2f} | {p95:.2f} | {mean(len(d['asked']) for d in results):.2f} | {sum(len(songs(d)) for d in results)} |")

if __name__=="__main__":
    one,two = marks(1),marks(2)
    assert len(one)==len(two)==240
    scores = {k:(total(one[k])+total(two[k]))/2 for k in one}
    test = [r for r in cases if r["split"]=="test"]
    table([("all",cases)]+groups(cases,"split")+groups(cases,"category")+groups(cases,"language"))
    print()
    table(groups(test,"category")+groups(test,"language"))
    rated = [(x,y) for row in cases for a in arms for k in [(a,row["id"])] for x,y in list(zip(one[k],two[k]))[:len(songs(answer(a,row)))]]
    print("Agreement, real choices only",len(rated),sum(x==y for x,y in rated),[sum(x[i]==y[i] for x,y in rated) for i in range(4)])
    print("Agreement, paired outcome")
    for baseline in ("old","plain"):
        def sign(i): return (i>0)-(i<0)
        def decisions(s): return [sign(total(s["new",r["id"]])-total(s[baseline,r["id"]])) for r in cases]
        x,y=decisions(one),decisions(two)
        print(baseline,sum(a==b for a,b in zip(x,y)), Counter(x), Counter(y))
    print("| Arm | Answered | Median s | p95 s | Calls | Choices |\n|---|---:|---:|---:|---:|---:|")
    times(cases)
    for name,rows in [("prior fast", [r for r in cases if answer("old",r)["seconds"]<=1.5]), ("prior slower", [r for r in cases if answer("old",r)["seconds"]>1.5]), ("existing shelves", [r for r in cases if r["id"] in {"01","03","22","53"}]), ("test",test),
                      ("prior score >= 42", [r for r in cases if scores["old",r["id"]] >= 42]),
                      ("prior score < 42", [r for r in cases if scores["old",r["id"]] < 42])]:
        print(name)
        times(rows)
        diffs = [(round(answer("new",r)["seconds"] - answer("old",r)["seconds"],3),r["id"]) for r in rows if all(songs(answer(a,r)) for a in ("old","new"))]
        print("slower",sum(d>0 for d,i in diffs),"beyond 1s",[(i,d) for d,i in diffs if d>1],"max",max(diffs))
    for a in arms:
        queues = {tuple(songs(answer(a,r))) for r in cases}
        ratings = [t for sheet in (one,two) for r in cases for t in sheet[a,r["id"]]]
        print(a, len(queues), "unique queues, means including missing slots", [mean(t[i] for t in ratings) for i in range(4)])
    print("Cases including ties and losses")
    for row in cases:
        vals=[scores[a,row["id"]] for a in arms]
        print(row["id"],*vals)
