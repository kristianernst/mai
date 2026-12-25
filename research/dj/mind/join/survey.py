"""Freeze guest search responses in the lab. Only style phrases and published artists."""
import concurrent.futures, hashlib, json, sys, time, urllib.parse, urllib.request
from pathlib import Path
cache = Path(".lab/frozen")
cache.mkdir(exist_ok=True, parents=True)
port = int(Path(".lab/port").read_text())
assert 10000 < port < 65536
bridge = f"http://127.0.0.1:{port}"
assert json.load(urllib.request.urlopen(bridge+"/health"))["authenticated"] is False
def get(q):
    key = hashlib.sha256(q.encode()).hexdigest()
    f = cache/(key+".json")
    if f.exists(): return
    url = bridge + "/search?" + urllib.parse.urlencode(dict(q=q,limit=15))
    for i in range(2):
        try:
            begin = time.monotonic()
            with urllib.request.urlopen(url,timeout=18) as response:
                data = json.load(response)
            f.write_text(json.dumps(dict(query=q, seconds=time.monotonic()-begin, tracks=data['tracks'])))
            return
        except (ValueError, KeyError, OSError):
            time.sleep(2)
    print("Unavailable",q,flush=True)
lines = Path("Mai/Core/Songs/StyleData.swift").read_text().splitlines()
styles = [s.split("|") for s in lines if s.count("|")==5]
assert len(styles)==367,len(styles)
if len(sys.argv)>1:
    queries = Path(sys.argv[1]).read_text().splitlines()
else:
    queries=[a for fields in styles for a in fields[5].split('\t')[:4]]
queries = list(dict.fromkeys(q for q in queries if q))
print(len(queries),"queries",flush=True)
with concurrent.futures.ThreadPoolExecutor(max_workers=4) as executor:
    for i,_ in enumerate(executor.map(get,queries),1):
        if i%100==0 or i==len(queries): print(i,flush=True)
