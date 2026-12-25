from pathlib import Path
import json,sys,collections
db={}
queries={}
for p in Path('.lab/frozen').glob('*.json'):
 d=json.loads(p.read_bytes());qs=d['query'];queries[qs]=d['tracks'];db.update({r['id']:r for r in d['tracks']})
def rows(path):
 for x in Path(path).read_text().splitlines():
  f=x.split('\t')
  if len(f)<4:continue
  yield f[0],int(f[1]),[db[v] for v in f[3].split(',') if v in db]
if __name__=='__main__':
 for k,p,s in rows(sys.argv[1]):
  if p==0 and (not sys.argv[2:] or k in sys.argv[2:]):
   print(k,len(s),' ; '.join(r['artist']+' — '+r['title'] for r in s[:(6 if sys.argv[2:] else 1)])[:202])
