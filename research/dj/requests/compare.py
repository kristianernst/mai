import json, sys
a={c['id']:c for c in json.load(open(sys.argv[1]))}
b=json.load(open(sys.argv[2]))
start,end=int(sys.argv[3]),int(sys.argv[4])
def songs(c): return ([c['now']] if c['now'] else [])+c['queue']
def short(s):
    return s.replace(' (feat','(ft')[:38]
for n,c in enumerate(b):
    if not start<=n<end: continue
    o=a.get(c['id'])
    new,old=songs(c),songs(o) if o else []
    same=len(set(new)&set(old))
    print(f"{c['id']} {c['said'][:95]}  [{c['wanted'][:60]}] {c['seconds']:.0f}s same {same}/{len(new)}")
    r=' / '.join(c['reply'])[:200]; q=' / '.join(o['reply'])[:200] if o else ''
    print('   “'+r+'”'+('' if r==q else '   WAS “'+q+'”'))
    print('   '+' | '.join(short(s) for s in new[:7]))
    if new[:4]!=old[:4]: print('   WAS '+' | '.join(short(s) for s in old[:5]))
