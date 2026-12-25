import json
a=json.load(open('final.json'))
b=json.load(open('checked.json'))
assert len(b)==len(a)+4
assert [(r['id'],r['route']) for r in a]==[(r['id'],r['route']) for r in b[:-4]]
for r in b[-4:]:
    print(r['id'],r['route'],r['now'],r['sounding'],r['banned'])
    assert r['route'][0].startswith('timed:') and r['route'][1].startswith('router:') and len(r['route'])==2
    assert r['now']=='(same)' and r['sounding'] and not r['banned']
