"""Find controls that the display gate would allow even with an exact repeated result.
Only bare, synthetic terms passing that gate may be looked up."""
from combine import *
d='test2'
texts=read(d,'second')
controls=[r['id']for r in json.load(open(f'work/{d}.json'))if not r['name']]
def check(i):
    t=texts[i]
    q=query(t)
    v=q[:1]+'-'+q[1:]
    return [[t,q],[v,v],[v,v]]
gate=replay([check(i)for i in controls],True)
allowed={i:query(texts[i])for i,t in zip(controls,gate)if t!=texts[i] and query(texts[i]).casefold()!='en sang'}
print(len(controls),allowed)
if '--run' in sys.argv:
    for q in set(allowed.values()):fetch(q)
    result=replay([[[texts[i],allowed.get(i,'')],*tracks(allowed.get(i,''))] for i in controls],True)
    with open('research/dictation/results/second/control-check.tsv','w') as f:
        print('id','before','term','after',file=f,sep='\t')
        for i,t in zip(controls,result):print(i,texts[i],allowed.get(i,''),t,file=f,sep='\t')
    print('Changed',[(i,t)for i,t in zip(controls,result)if t!=texts[i]])
