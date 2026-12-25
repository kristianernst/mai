from urllib.request import urlopen
from urllib.parse import urlencode
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import json,sys,hashlib,time
root='http://127.0.0.1:18766/'
assert json.load(urlopen(root+'health',timeout=5))['authenticated'] is False
keys=[]
for f in sys.argv[1:]:
 keys+=Path(f).read_text().splitlines()
def filename(q):return Path('.lab/frozen')/(hashlib.sha256(q.encode()).hexdigest()[:20]+'.json')
def save(key):
 topic=key.startswith('#')
 url=root+('topic' if topic else 'search')+'?'+urlencode({'q':key[1:] if topic else key,'limit':60 if topic else 15})
 try: tracks=json.load(urlopen(url, timeout=14))['tracks']
 except Exception as e:
  print(type(e).__name__,key,flush=True)
  return False
 filename(key).write_text(json.dumps({'query':key,'tracks':tracks},ensure_ascii=False));return True
keys=list(dict.fromkeys(q for q in keys if q and not filename(q).exists())); print('guest requests',len(keys),flush=True)
with ThreadPoolExecutor(4) as pool:
 for i,ok in enumerate(pool.map(save,keys),1):
  if i%100==0:print(i,flush=True)
