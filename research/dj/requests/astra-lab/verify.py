from format import path
import csv,json,collections as cc
def read(name):return {x['id']:x for x in json.load(open(name)) if x['id'].startswith('A')}
base=read('base.json')
trial=read('final.json')
assert len(base)==len(trial)==440 and base.keys()==trial.keys()
changed=[]
for i,x in base.items():
    y=trial[i]
    if x['route']!=y['route']:
        assert any(z.startswith('router:') for z in y['route']),i
        changed.append([i,path(x['route']),path(y['route']),x['now'],y['now'],int(x['sounding']),int(y['sounding']),','.join(x['banned']),','.join(y['banned']),len(x['asked']),len(y['asked'])])
    if i in ['A001','A002','A017','A033','A034','A035','A036','A037','A038','A039','A040','A097','A098','A099','A100','A121','A122','A123','A169','A170','A172','A177','A217','A236','A241','A273','A393','A394','A397']:
        assert x['route']==y['route'] and x['asked'][:1]==y['asked'][:1],i
with open('astra-delta.tsv','w') as f:
    w=csv.writer(f,delimiter='\t',lineterminator='\n');w.writerow('id before after trackBefore trackAfter playingBefore playingAfter bansBefore bansAfter callsBefore callsAfter'.split());w.writerows(changed)
print('Rows changed',len(changed))
print('Before',cc.Counter(r[1] for r in changed))
print('After',cc.Counter(r[2] for r in changed))
print('Calls made',sum(r[-2] for r in changed),'to', sum(r[-1] for r in changed))
for r in changed:
    print(*r)
for n in (68,69,72):
    y=trial[f'A{n:03}'];assert y['now']=='(same)' and not y['sounding'] and not y['asked']
for n in (74,75,76):
    y=trial[f'A{n:03}'];assert y['now']=='(same)' and y['sounding'] and not y['asked']
assert trial['A083']['now'].startswith('Dreams') and trial['A083']['sounding']
for n in (58,109,139,141,142,233,240,361,380,405,416):
    y=trial[f'A{n:03}'];assert y['now']=='(same)' and y['sounding'] and not y['banned'] and not y['asked'] and not y['loved'],n
