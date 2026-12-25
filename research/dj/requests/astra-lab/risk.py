"""Count high-confidence wrong action proposals before the coarse scorer groups labels."""
import json,collections
gold={x['id']:x['wanted'] for x in json.load(open('base.json')) if not x['id'].startswith('A')}
picked=[]
for line in open('hints.txt'):
    i,v,m,s=line.split('|')
    if float(m)<3 or float(s)<4 or v in ('info','nextInfo','other'):continue
    picked.append((v,gold[i]))
wrong=collections.Counter((v,k) for v,k in picked if v!=k and (v,k)!=('queue','music'))
print('Proposed controls, queue or playback',len(picked),'wrong',sum(wrong.values()),dict(wrong))
