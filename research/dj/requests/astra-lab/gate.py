"""Offline counterfactual only. Refuse to auto-play a sole fallback on contrary evidence."""
import json,collections as cc
def read(n):return {x['id']:x for x in json.load(open(n))}
rows=read('final.json')
hints={r[0]:(r[1],float(r[2]),float(r[3])) for r in (line.split('|') for f in ['hints.txt','dev-hints'] for line in open(f))}
def block(i):
    y,m,s=hints[i]
    return rows[i]['route']==['fallback:play('] and m>=3 and s>=4 and y not in ('music','queue')
for astra in [False,True]:
    ids=[i for i in rows if i.startswith('A')==astra and block(i)]
    if not astra:
        print('Blind deferrals by true label',len(ids),dict(cc.Counter(rows[i]['wanted'] for i in ids)))
    else:
        print('Development deferrals',len(ids),ids)
