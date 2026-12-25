import json,sys
d=json.load(open(sys.argv[2] if len(sys.argv)>2 else '/tmp/mai-probe/cases/out.json')); print(len(d),'cases')
for r in d:
    if r['id'][0] not in sys.argv[1]: continue
    print(f"{r['id']:4}{(('['+r['playing'][:14]+'] ') if r['playing'] else '')+r['said'][:78]}   WANT {r['wanted'][:34]}")
    extra=(' FOUND '+'; '.join(x[:34] for x in r['found'])) if r['found'] else ''
    print(f"     → {r['now'][:58]}{'' if r['sounding'] else ' [silent]'} | {'; '.join(x[:34] for x in r['queue'][:4])}{extra}")
    print(f"     “{' / '.join(r['reply'])[:150]}” {r['seconds']}s asked: {'; '.join(r['asked'])[:120]}")
