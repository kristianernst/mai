"""Also freeze exact lead credits, including band, live billing and accent variants."""
from freeze import *
a=json.load(open('.lab/music.json'))
queries=set()
for side in ('open','blind'):
    for p in json.load(open('.lab/'+side+'/panel.json')):
        for s in p['likes']+[row['song'] for row in p['plays']]+[p['request']]:
            queries.add(s['artist'].split(', ')[0])
with ThreadPoolExecutor(max_workers=3) as pool:
    missing=sorted(queries-set(a))
    more=dict(zip(missing,pool.map(get,missing)))
Path('.lab/credits.json').write_text(json.dumps(more,ensure_ascii=False,sort_keys=True))
print(len(more),'supplementary searches')
