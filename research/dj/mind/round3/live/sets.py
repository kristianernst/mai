import json,os,sys
p=sys.argv[1] if len(sys.argv)>1 else '/tmp/mai-probe/cases/partial.json'
d=json.load(open(p)) if os.path.exists(p) else []
print(len(d))
def key(c):
    n=''.join(x for x in c['id'] if x.isdigit()); return int(n or 0)
for c in sorted(d,key=key): print('%-4s%-34s %2d songs %4.1fs | %s | %s'%(c['id'],c['said'][:33],(1 if c['now'] else 0)+len(c['queue']),c['seconds'],(c['now'] or '–')[:44],'; '.join(q.split(' — ')[1][:16] if ' — ' in q else q[:16] for q in c['queue'][:7])))
