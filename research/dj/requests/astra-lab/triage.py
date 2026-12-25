from format import path
import csv,json,collections
from pathlib import Path
src=list(csv.DictReader(open('astra.tsv'),delimiter='\t'))
labels={}
for line in open('review.txt'):
    k, *cs=line.split()
    cs=''.join(cs).replace('?','E')
    assert len(cs)==8,(k,cs)
    labels[k]=list(cs)
rows=[]
for r,x in zip(src,json.load(open('base.json'))):
    assert x['id']==r['id']
    code=labels[r['kind']].pop(0)
    rows.append([x['id'],r['kind'],code,path(x['route']),len(x['asked']),x['asked'][0] if x['asked'] else '',x['now'],int(x['sounding']),int(x['priv']),','.join(x['banned'])])
assert len(rows)==440
with open('astra-baseline.tsv','w') as f:
    w=csv.writer(f,delimiter='\t',lineterminator='\n'); w.writerow('id kind triage path providerCalls firstCall now playing private bans'.split())
    w.writerows(rows)
print(collections.Counter(r[2] for r in rows))
print('pure fallback',collections.Counter(r[2] for r in rows if r[3].startswith('fallback')))
for code in ['R','W']:
    print(code,[(r[0],r[3]) for r in rows if r[2]==code])
