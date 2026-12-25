"""Named requests only. Query a bare catalogue term from each synthetic transcription."""
import csv, json, os, re, sys, time, urllib.parse, urllib.request, concurrent.futures
from pathlib import Path
w=Path("work/r2")
cache=w/"service"
cache.mkdir(exist_ok=True)
import hashlib
def file(q):return cache/(hashlib.sha256(q.casefold().encode()).hexdigest()+".json")
# Frozen adapter for these command frames. Never substitute the intended name or use it to crop.
frames=re.compile(r"^(?:(?:please )?(?:play something by|play the song|spil noget med|spil sangen|noget med|something like|more by|no,? i said|nej,? jeg sagde|who sings|hvem synger|put on|queue|play|spil|q|cue))\b[\s.,:]*",re.I)
def query(text):
    text=text.strip(' .,:;?!…"“”')
    q=frames.sub("",text).strip(' .,:;?!…"“”')
    if not 2<=len(q)<=60 or not 1<=len(q.split())<=6 or not any(c.isalpha() for c in q):return ""
    if not frames.match(text) and (len(q.split())>4 or q.split()[0].casefold() in "something with no i what where who can is could we hey nej jeg du hvem it det hvad".split()):return ""
    if re.search(r"(?i)\b(juju|mai|my|me at|street|address|phone|call|password|http|email)\b|[@/\\]|[0-9]{5}",q):return ""
    return q
def tracks(q):
    if not q:return []
    data=json.loads(file(q).read_text())
    return data['top']
def fetch(q):
    dest=file(q)
    if dest.exists():return
    url="http://127.0.0.1:18766/search?"+urllib.parse.urlencode(dict(q=q))
    # No redirect, cookies, external proxy or account. Save the two metadata fields we score.
    class Local(urllib.request.HTTPRedirectHandler):
        def redirect_request(self,*a):raise RuntimeError('Unexpected redirect')
    op=urllib.request.build_opener(urllib.request.ProxyHandler({}),Local())
    for attempt in range(3):
        t=time.monotonic()
        try:
            with op.open(url,timeout=12) as r:data=json.load(r)
            pairs=[[x["artist"],x["title"]] for x in data["tracks"][:5]]
            dest.write_text(json.dumps(dict(query=q,top=pairs,seconds=time.monotonic()-t),ensure_ascii=False))
            time.sleep(.14)
            return
        except Exception as e:
            if attempt==2:raise
            time.sleep(2**attempt)
def read(d,kind):
    return {r[0]:r[-2] if kind=='plain' else r[-1] for r in csv.reader(open(w/f'{d}-{"para" if kind=="plain" else kind}.tsv'),delimiter='\t',quoting=csv.QUOTE_NONE)}
if __name__=="__main__":
    d=sys.argv[1]
    ids=[r['id'] for r in json.load(open(f'work/{d}.json'))if r['name']]
    unique={}
    for m in sys.argv[2:]:
        data=read(d,m)
        for i in ids:
            q=query(data.get(i,''))
            if q and not file(q).exists():unique.setdefault(q.casefold(),q)
    print('New queries',len(unique),flush=True)
    with concurrent.futures.ThreadPoolExecutor(2) as pool:list(pool.map(fetch,unique.values()))
    print('Done')
