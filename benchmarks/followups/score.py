import json,re,sys
C=json.load(open(sys.argv[2])); R=json.load(open(sys.argv[1])); K={'play':'request','queue':'request','repeatSong':'replay','undo':'undo','nameEarlierSong':'name_last','sayWhatIsNext':'up_next','skip':'skip','thanks':'thanks'}
ok=0; by={}
for c,r in zip(C,R):
    k=K.get(r['kind'],r['kind']); t=(r['request']+(' queue' if r['kind']=='queue' else '')).lower()
    good=k==c['kind'] and (k!='request' or (all(re.search(h,t) for h in c['has']) and not any(re.search(h,t) for h in c['hasnt'])))
    ok+=good; b=by.setdefault(r.get('by','?'),[0,0]); b[0]+=good; b[1]+=1
    if (not good or '-v' in sys.argv) and '-q' not in sys.argv: print('ok ' if good else 'NO ',f"[{r.get('by')}] {c['history'][-1]['said']!r} -> {c['said']!r}: {r['kind']} {r['request']!r}  wanted {c['kind']} {c['has']} {'not '+str(c['hasnt']) if c['hasnt'] else ''}")
print(ok,'of',len(C),{k:f'{a}/{b}' for k,(a,b) in by.items()})
