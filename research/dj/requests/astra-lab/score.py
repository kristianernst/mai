"""Aggregate only, joins by key, never prints test utterances."""
import statistics as st,json,collections as cc,sys
from pathlib import Path
C='music info up down mute other'.split()
def action(row):
    # Coarse routing only. Music includes play or queue plans, not proof of fit or success.
    trace=row['route']
    for t in reversed(trace):
        if t.startswith(('router:volume','cmd:volume')):
            return 'up' if 'true' in t else 'down'
        if t=='router:muteUnavailable':return 'mute'
        if t.startswith(('identify','facts:','router:identify','follow:name')):return 'info'
        if t.startswith(('fallback:play','fallback:queue','style:','song:','past','radio','explore','follow:steer','follow:more','follow:replay')):return 'music'
        if t.startswith(('skip','pause','resume','heart','ban','cmd:','recall:','follow:','router:')):return 'different'
    return 'different'
def collapse(label):
    if label in ['music','queue']:return 'music'
    if label in ['info','nextInfo']:return 'info'
    return label if label in C else 'different'
def readFile(name):return {r['id']:r for r in json.load(open(name)) if not r['id'].startswith('A')}
def table(name,guess,ids):
    M=cc.Counter((gold[i],guess[i]) for i in ids)
    ok=sum(M[c,c] for c in C)
    print(name,ok,'/',len(ids),'macro recall %.1f%%'%(100*st.mean(M[c,c]/sum(gold[i]==c for i in ids) for c in C)))
    print('expected',*C,'diff')
    for c in C: print(c,*[M[c,y] for y in C+['different']])
    for loc in ['da','en']:
        sub=[i for i in ids if i.startswith(loc)]
        print(loc,sum(gold[i]==guess[i] for i in sub),'/',len(sub))
def guesses():
    base=readFile('base.json')
    test=readFile('final.json')
    gold={i:r['wanted'] for i,r in base.items()}
    assert len(gold)==645 and gold=={i:r['wanted'] for i,r in test.items()}
    model={};conf={}
    for line in open('hints.txt'):
        i,v,m,s=line.split('|')
        model[i]=collapse(v); conf[i]=float(m)>=3 and float(s)>=4
    assert model.keys()==gold.keys()
    return gold,{'chain':{i:action(r) for i,r in base.items()},'patch':{i:action(r) for i,r in test.items()},'linear':model},conf
gold,methods,conf=guesses()
for name,guess in methods.items():table(name,guess,list(gold))
base,test,hint=methods.values()
for threshold in [True]:
    ids=[i for i in gold if conf[i]]
    print('linear selected',len(ids),'correct',sum(gold[i]==hint[i] for i in ids))
    print('selected by class',dict(cc.Counter(hint[i] for i in ids)),'wrong',dict(cc.Counter((gold[i],hint[i]) for i in ids if gold[i]!=hint[i])))
    print('selected potentially effectful false positives',sum(hint[i] in ('up','down','mute','music') and gold[i]!=hint[i] for i in ids))
changed=[i for i in gold if base[i]!=test[i]]
print('changed',len(changed),'gained',sum(test[i]==gold[i] for i in changed),'lost',sum(base[i]==gold[i] for i in changed))
print('changes',dict(cc.Counter((gold[i],base[i],test[i]) for i in changed)))
if Path('apple-out').exists():
    ids=[line.split('|')[0] for line in open('sample.txt')]
    subset={};times=[]
    for line in open('apple-out'):
        key,v,t=line.strip().split('|')
        if v!='error':
            subset[key]=collapse(v if v!='other' else 'different')
            times.append(float(t.split()[0]))
    print('Apple timing',len(times),'median',st.median(times),'p90',sorted(times)[int(.90*len(times))])
    assert subset.keys()==set(ids)
    for name,guess in {**methods,'Apple':subset}.items():table(name+' sample',guess,ids)
